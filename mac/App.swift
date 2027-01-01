// The menu by the clock, the settings window and the first start.
import AppKit
import ServiceManagement
import SwiftUI

let appFolder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Particle Wallpaper")

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private var store: Store!, wallpaper: Wallpaper?, item: NSStatusItem!, panel: NSWindow?

    func applicationDidFinishLaunching(_ n: Notification) {
        rng_state ^= UInt64.random(in: 1...UInt64.max)
        if rng_state == 0 { rng_state = 1 }
        store = Store(folder: appFolder, prefs: .standard)
        wallpaper = Wallpaper(store)
        if wallpaper == nil { tell("This Mac can't show the wallpaper.", "It needs a graphics chip with Metal."); NSApp.terminate(nil); return }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = NSImage(systemSymbolName: "circle.hexagongrid.fill", accessibilityDescription: "Particle Wallpaper")
        image?.isTemplate = true
        item.button?.image = image
        item.button?.toolTip = "Particle Wallpaper"
        let menu = NSMenu(); menu.delegate = self; menu.autoenablesItems = false
        item.menu = menu
        let bar = NSMenu(), app = NSMenuItem(), sub = NSMenu()          // so that Command-W closes the settings window
        sub.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        app.submenu = sub; bar.addItem(app); NSApp.mainMenu = bar
        if !UserDefaults.standard.bool(forKey: "Welcomed") { DispatchQueue.main.async { self.welcome() } }
    }
    /// Opening the app again while it runs, for when the icon by the clock can't be found.
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows: Bool) -> Bool { openPanel(); return false }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { false }

    private func tell(_ title: String, _ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert(); a.messageText = title; a.informativeText = text; a.runModal()
    }
    private var installed: Bool { Bundle.main.bundlePath.contains("/Applications/") }
    private func welcome() {
        let a = NSAlert()
        a.messageText = "Your wallpaper is alive!"
        a.informativeText = "Move the mouse over the desktop to push the particles. Press and hold to pull them in, then let go.\n\nSettings are in the little dots icon at the top right of your screen."
            + (installed ? "" : "\n\nTip: quit, drag Particle Wallpaper into your Applications folder, and open it from there. Then it can start by itself.")
        a.addButton(withTitle: "Show me")
        a.showsSuppressionButton = installed
        a.suppressionButton?.title = "Start it every time I turn on my Mac"
        a.suppressionButton?.state = .off
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
        UserDefaults.standard.set(true, forKey: "Welcomed")
        if a.suppressionButton?.state == .on && installed { setLogin(true) }
        NSWorkspace.shared.hideOtherApplications()
    }

    // ---- the menu ----
    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems(); store.findSlots()
        func add(_ to: NSMenu, _ title: String, _ tag: Int, on: Bool = false, enabled: Bool = true) {
            let i = NSMenuItem(title: title, action: #selector(pick(_:)), keyEquivalent: "")
            i.target = self; i.tag = tag; i.state = on ? .on : .off; i.isEnabled = enabled; to.addItem(i)
        }
        func sub(_ title: String, _ build: (NSMenu) -> Void) {
            let s = NSMenu(), i = NSMenuItem(title: title, action: nil, keyEquivalent: ""); s.autoenablesItems = false; build(s); i.submenu = s; m.addItem(i)
        }
        add(m, "Restart particles", 1)
        m.addItem(.separator())
        for (i, t) in ["Rules: drift slowly", "Rules: new rules every few minutes", "Rules: random (click again for others)", "Rules: custom"].enumerated() { add(m, t, 10 + i, on: store.mode.rawValue == i) }
        m.addItem(.separator())
        let now = store.current()
        sub("Load slot") { s in for n in 0..<5 { let u = store.used.contains(n); add(s, "Slot \(n + 1)" + (u ? "" : " (empty)"), 24 + n, on: now == n, enabled: u) } }
        sub("Save to slot") { s in for n in 0..<5 { add(s, "Slot \(n + 1)" + (n == 0 ? " (locked)" : store.used.contains(n) ? " (replace)" : " (empty)"), 34 + n, enabled: n > 0) } }
        m.addItem(.separator())
        for i in 0..<4 { add(m, switchNames[i], 6 + i, on: store.v.switches[i]) }
        m.addItem(.separator())
        add(m, "Settings...", 22)
        add(m, "Pause", 3, on: store.paused)
        add(m, "Start when I turn on my Mac", 4, on: SMAppService.mainApp.status == .enabled)
        m.addItem(.separator())
        add(m, "Quit", 5)
    }
    @objc private func pick(_ i: NSMenuItem) {
        switch i.tag {
        case 1: store.restart()
        case 3: store.paused.toggle()
        case 4: setLogin(SMAppService.mainApp.status != .enabled)
        case 5: NSApp.terminate(nil)
        case 6...9: store.toggle(i.tag - 6)
        case 10...13: store.setMode(Store.Mode(rawValue: i.tag - 10)!)
        case 22: openPanel()
        case 24...28: store.loadSlot(i.tag - 24)
        case 34...38: store.saveSlot(i.tag - 34)
        default: break
        }
        wallpaper?.poll()
    }
    func windowWillClose(_ n: Notification) { store.watched = false; panel?.contentView = nil; panel = nil }      // nothing left to keep up to date
    private func setLogin(_ on: Bool) {
        if on && !installed { tell("Move it first", "Quit, drag Particle Wallpaper into your Applications folder, open it from there, and try again."); return }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            tell("That didn't work", "You can add Particle Wallpaper yourself in System Settings > General > Login Items.")
            return
        }
        if on && SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }
    private func openPanel() {
        if panel == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 590), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            w.title = "Particle Wallpaper"; w.isReleasedWhenClosed = false; w.appearance = NSAppearance(named: .darkAqua)
            w.contentView = NSHostingView(rootView: Panel(store: store) { [store] in
                store!.makeFile(); NSWorkspace.shared.activateFileViewerSelecting([store!.file])
            })
            w.delegate = self; w.center(); panel = w
        }
        store.watched = true; store.findSlots(); store.look()
        NSApp.activate(ignoringOtherApps: true); panel!.makeKeyAndOrderFront(nil)
    }
}
