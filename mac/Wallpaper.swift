// The window between the wallpaper and the desktop icons: runs the physics, feeds it the mouse, draws.
//
// Two threads, like on Windows. The main one has the menu, the settings window and a check 4 times a
// second. The other does all the work, at low priority so that the battery-saving cores can take it.
// Whoever touches the physics or the variables marked "shared" holds `world`.
import AppKit
import QuartzCore

final class Wallpaper: NSObject, CAMetalDisplayLinkDelegate {
    let store: Store, renderer: Renderer
    private let window: NSWindow, view = NSView(), layer = CAMetalLayer()
    private var timer: Timer?, scale: CGFloat = 0, locked = false, sleeping = false, builtTypes: Int32 = 0
    // shared
    private var size = CGSize.zero, windows: [CGRect] = [], frozen = false, moved = false
    // only the working thread
    private var link: CAMetalDisplayLink?, loop: CFRunLoop?, rate: Float = 60
    private var last = 0.0, phase: Float = 1, age = 0.0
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
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [self] in
            loop = CFRunLoopGetCurrent()
            let l = CAMetalDisplayLink(metalLayer: layer)
            l.delegate = self; l.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            l.add(to: .current, forMode: .default); link = l
            ready.signal()
            while true { RunLoop.current.run(mode: .default, before: .distantFuture) }
        }
        thread.name = "particles"; thread.qualityOfService = .utility; thread.start(); ready.wait()
        timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(timer!, forMode: .common)
        let center = DistributedNotificationCenter.default()
        center.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.locked = true }
        center.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in self?.locked = false }
    }

    /// A few times a second: other screen? edited file? anything left to see?
    private func poll() {
        store.poll(); store.look()
        guard let screen = NSScreen.screens.first else { return }       // the one with the menu bar
        let f = screen.frame, seen = Self.windowsInFront()
        world.lock()
        if f.size != size || screen.backingScaleFactor != scale {
            let resized = f.size != size
            size = f.size; scale = screen.backingScaleFactor
            if resized { sim_init(Int32(f.width), Int32(f.height)); builtTypes = s_types }
            renderer.resize(f.size, scale: scale)
            CATransaction.begin(); CATransaction.setDisableActions(true)
            layer.contentsScale = scale; layer.drawableSize = CGSize(width: f.width * scale, height: f.height * scale)
            CATransaction.commit()
            moved = true; store.changed = true
        }
        if window.frame != f { window.setFrame(f, display: true) }
        if !window.isVisible { window.orderFront(nil) }
        if store.particlesChanged {
            store.particlesChanged = false
            let want = store[.count] > 0 ? min(max(Int32(store[.count]), 16), 65536) : max(Int32(f.width) * Int32(f.height) / 164, 16)
            if want != npart || s_types != builtTypes { sim_init(Int32(f.width), Int32(f.height)); builtTypes = s_types; moved = true; store.changed = true }
        }
        windows = seen
        let covered = (0..<48).allSatisfy { i in
            let p = CGPoint(x: (CGFloat(i % 8) + 0.5) * f.width / 8, y: (CGFloat(i / 8) + 0.5) * f.height / 6)
            return seen.contains { $0.contains(p) }
        }
        frozen = store.paused
        let sleep = covered || locked || (frozen && !store.changed && !store.wantRestart && !store.wantRules)   // changes show even while paused
        let fast: Float = store.shared.switches[1] && !ProcessInfo.processInfo.isLowPowerModeEnabled ? 60 : 30
        world.unlock()
        guard let loop, sleep != sleeping || fast != rate else { return }
        sleeping = sleep
        CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue) { [self] in
            if fast != rate { rate = fast; link?.preferredFrameRateRange = CAFrameRateRange(minimum: fast / 2, maximum: fast, preferred: fast) }
            link?.isPaused = sleep; last = 0; lastMouse = nil; pulling = false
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
    func metalDisplayLink(_ l: CAMetalDisplayLink, needsUpdate u: CAMetalDisplayLink.Update) {
        world.lock(); defer { world.unlock() }
        let now = u.targetPresentationTimestamp, smooth = rate > 30
        var dt = last > 0 ? min(max(now - last, 0), 0.1) : 1 / Double(rate)
        last = now
        if store.wantRestart { store.wantRestart = false; sim_scatter(); phase = 1; moved = true; store.changed = true }
        if store.wantRules || (!frozen && store.sharedMode == .evolve && age > Double(store.sharedMinutes) * 60) {
            store.wantRules = false; age = 0
            sim_new_rules(); use_custom = 0; sim_shape_rules()
        }
        if !frozen {
            age += dt
            mouse(dt)
            if !smooth && abs(dt * 30 - 1) < 0.2 { dt = 1.0 / 30; phase = 0 }       // exactly one step per picture
            phase += Float(dt) * 30             // 30 physics steps a second; drawing slides from one to the next
            var steps = 0
            while phase >= 0.9999 {
                phase = max(phase - 1, 0)
                if steps < 2 { if store.sharedMode == .drift { sim_walk() }; sim_step(); moved = true }
                steps += 1
            }
        }
        guard (smooth && !frozen) || moved || store.changed else { return }
        store.changed = false
        renderer.draw(to: u.drawable.texture, look: store.shared, back: smooth ? 1 - phase : 0, moved: moved, present: u.drawable)
        moved = false
    }

    /// Only acts where the bare desktop is under the cursor. Reading the mouse this way needs no permission.
    private func mouse(_ dt: Double) {
        guard let p = CGEvent(source: nil)?.location else { return }
        let k = CGFloat(1 / max(dt * 60, 0.25)), was = lastMouse ?? p, v = store.shared; lastMouse = p
        velocity.x += ((p.x - was.x) * k - velocity.x) * 0.35; velocity.y += ((p.y - was.y) * k - velocity.y) * 0.35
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
