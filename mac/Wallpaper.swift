// The window between the wallpaper and the desktop icons: runs the physics, feeds it the mouse, draws.
//
// Two threads, like on Windows. The main one has the menu, the settings window and a check twice a second.
// The other tells the graphics chip what to do, at low priority so that the battery-saving cores can take it.
// Whoever touches the physics or the variables marked "shared" holds `world`.
import AppKit
import QuartzCore

final class Wallpaper: NSObject {
    let store: Store, renderer: Renderer
    private let window: NSWindow, view = NSView(), layer = CAMetalLayer()
    private var timer: Timer?, scale: CGFloat = 0, locked = false, ticks = 0, sleeping = false, builtTypes: Int32 = 0
    // shared
    private var size = CGSize.zero, windows: [CGRect] = [], frozen = false
    // only the working thread
    private var link: CADisplayLink!, loop: CFRunLoop?
    private var last = 0.0, due = 0.0, age = 0.0
    private var lastMouse: CGPoint?, velocity = CGPoint.zero, pulling = false, burst = 0.0

    init?(_ s: Store) {
        guard let r = Renderer() else { return nil }
        store = s; renderer = r
        window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        super.init()
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.ignoresMouseEvents = true; window.hasShadow = false; window.canHide = false
        window.isReleasedWhenClosed = false; window.isOpaque = true; window.backgroundColor = .black
        window.animationBehavior = .none
        layer.device = r.device; layer.pixelFormat = Renderer.format; layer.isOpaque = true
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        view.layer = layer; view.wantsLayer = true
        window.contentView = view
        poll()
        link = view.displayLink(target: self, selector: #selector(wake(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 30, preferred: 30)
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [self] in
            loop = CFRunLoopGetCurrent()
            link.add(to: .current, forMode: .default)
            ready.signal()
            while true { RunLoop.current.run(mode: .default, before: .distantFuture) }
        }
        thread.name = "particles"; thread.qualityOfService = .utility; thread.start(); ready.wait()
        timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.poll() }
        timer!.tolerance = 0.1
        s.onChange = { [weak self] in DispatchQueue.main.async { self?.poll() } }
        RunLoop.main.add(timer!, forMode: .common)
        let center = DistributedNotificationCenter.default()
        center.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.locked = true }
        center.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in self?.locked = false }
    }

    /// A few times a second: other screen? edited file? anything left to see?
    func poll() {
        store.poll(); if store.watched { store.look() }
        guard let screen = NSScreen.screens.first else { return }       // the one with the menu bar
        let f = screen.frame, usable = screen.visibleFrame              // without the menu bar and the dock
        ticks += 1
        let seen = ticks % 2 == 1 ? Self.windowsInFront() : windows     // once a second: it's the costliest part
        world.lock()
        if f.size != size || screen.backingScaleFactor != scale {
            let resized = f.size != size
            size = f.size; scale = screen.backingScaleFactor
            if resized { sim_init(Int32(f.width), Int32(f.height)); builtTypes = s_types }
            renderer.resize(f.size, scale: scale)
            CATransaction.begin(); CATransaction.setDisableActions(true)
            layer.contentsScale = scale; layer.drawableSize = CGSize(width: f.width * scale, height: f.height * scale)
            CATransaction.commit()
            renderer.upload(); store.changed = true
        }
        if window.frame != f { window.setFrame(f, display: true) }
        if !window.isVisible { window.orderFront(nil) }
        if store.particlesChanged {
            store.particlesChanged = false
            let want = store[.count] > 0 ? min(max(Int32(store[.count]), 16), 65536) : max(Int32(f.width) * Int32(f.height) / 164, 16)
            if want != npart || s_types != builtTypes { sim_init(Int32(f.width), Int32(f.height)); builtTypes = s_types; renderer.upload(); store.changed = true }
        }
        windows = seen
        // less than a tenth of the desktop left to see: not worth the battery
        let hidden = (0..<160).filter { i in
            let p = CGPoint(x: usable.minX - f.minX + (CGFloat(i % 16) + 0.5) * usable.width / 16, y: f.maxY - usable.maxY + (CGFloat(i / 16) + 0.5) * usable.height / 10)
            return seen.contains { $0.contains(p) }
        }.count
        let covered = hidden > 144
        frozen = store.paused
        let sleep = covered || locked || (frozen && !store.changed && !store.wantRestart && !store.wantRules)   // changes show even while paused
        world.unlock()
        guard let loop, sleep != sleeping else { return }
        sleeping = sleep
        CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue) { [self] in
            link.isPaused = sleep; last = 0; lastMouse = nil; pulling = false
        }
        CFRunLoopWakeUp(loop)
    }

    /// Where ordinary windows are, from the top left. System overlays cover the screen without hiding it.
    static func windowsInFront() -> [CGRect] {
        let skip: Set<String> = ["Dock", "Window Server", "WindowManager", "Control Center", "Notification Center", "Spotlight", "Wallpaper"]
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { w in
            guard let level = w[kCGWindowLayer as String] as? Int, (0..<20).contains(level),
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.05, !skip.contains(w[kCGWindowOwnerName as String] as? String ?? ""),
                  let b = w[kCGWindowBounds as String] else { return nil }
            return CGRect(dictionaryRepresentation: b as! CFDictionary)
        }
    }

    // ---- the working thread ----
    /// 30 times a second: one physics step, and two pictures for 60 a second. The first is halfway through the
    /// step, the second is its end.
    @objc private func wake(_ l: CADisplayLink) {
        let now = l.targetTimestamp
        world.lock()
        let smooth = store.shared.switches[1], still = frozen && !store.changed && !store.wantRestart && !store.wantRules
        world.unlock()
        let dt = last > 0 ? min(max(now - last, 0), 0.1) : 1.0 / 30
        last = now
        due = abs(dt * 30 - 1) < 0.2 ? 1 : due + dt * 30        // a screen that can't do 30 a second: as many as have come due
        if still || due < 0.999 { return }
        guard let a = layer.nextDrawable(), let b = smooth && !frozen ? layer.nextDrawable() : a else { return }     // may wait: not while holding the lock

        world.lock(); defer { world.unlock() }
        if store.wantRestart { store.wantRestart = false; sim_scatter(); renderer.upload(); store.changed = true }
        if store.wantRules || (!frozen && store.sharedMode == .evolve && age > Double(store.sharedMinutes) * 60) {
            store.wantRules = false; age = 0
            sim_new_rules(); use_custom = 0; sim_shape_rules()
        }
        var steps: [SimStep] = []
        if !frozen {
            age += dt
            mouse(dt)
            while due >= 0.999 {
                due -= 1
                if steps.count < 2 { if store.sharedMode == .drift { sim_walk() }; var s = SimStep(); sim_next(&s); steps.append(s) }
            }
        }
        due = max(due, 0)
        let two = a !== b
        renderer.draw(to: two ? [a.texture, b.texture] : [a.texture], look: store.shared, steps: steps, lags: two ? [s_dt / 2, 0] : [0], fresh: store.changed) { cmd in
            if two { cmd.present(a, atTime: now); cmd.present(b, atTime: now + 1.0 / 60) } else { cmd.present(a) }
        }
        store.changed = false
    }

    /// Only acts where the bare desktop is under the cursor. Reading the mouse this way needs no permission.
    private func mouse(_ dt: Double) {
        guard let p = CGEvent(source: nil)?.location else { return }
        let k = CGFloat(1 / max(dt * 60, 0.25)), was = lastMouse ?? p, v = store.shared; lastMouse = p
        let f = CGFloat(1 - pow(0.65, dt * 60))
        velocity.x += ((p.x - was.x) * k - velocity.x) * f; velocity.y += ((p.y - was.y) * k - velocity.y) * f
        let inside = CGRect(origin: .zero, size: size).contains(p) && !windows.contains { $0.contains(p) }
        var par: [Float] = [v[.hoverSize], v[.hoverPush], 0, v[.hoverDrag]]
        burst -= dt
        if !inside { pulling = false }
        else if CGEventSource.buttonState(.combinedSessionState, button: .left) { pulling = true; par = [v[.pullSize], -v[.pull], v[.swirl], 10] }
        else {
            if pulling { pulling = false; burst = 14.0 / 60 }
            if burst > 0 { par = [v[.burstSize], v[.burst], 0, 0] }
        }
        sim_mouse(inside ? 1 : 0, Float(p.x), Float(p.y), Float(velocity.x), Float(velocity.y), par)
    }
}
