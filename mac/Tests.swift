// Built only by build.sh test. Draws to files and checks the settings, without touching the desktop.
#if TESTING
import AppKit
import SwiftUI

private var failed = 0
private func check(_ ok: Bool, _ what: String) { print(ok ? "ok    \(what)" : "FAIL  \(what)"); if !ok { failed += 1 } }
private func png(_ i: CGImage, _ name: String) { try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: name)) }

func runTests() {
    MainActor.assumeIsolated {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("pw-\(UUID().uuidString)")
        let prefs = UserDefaults(suiteName: "pw-test-\(UUID().uuidString)")!
        func fresh() -> Store { Store(folder: tmp, prefs: prefs) }
        var s = fresh()
        let W = 1204, H = 753
        sim_init(Int32(W), Int32(H))
        // ---- settings ----
        check(s[.reach] == 60 && s[.pull] == 300 && s.v.colors[0] == 0x21D6FF && s.v.colors[8] == 0x090C1A && s.v.rules[0] == 0.62 && s.v.rules[63] == 0.39, "built-in values read from the default file")
        check(s.current() == 0, "fresh start: slot 1 is on screen")
        for i in rows.indices {
            let old = s.v.rows[i], new = old == rows[i].high ? rows[i].low : rows[i].high
            s.set(i, new); s.save(i)
            check(s.current() == nil && abs(fresh().v.rows[i] - new) < 0.0004, "\(rows[i].name): saved, and no longer slot 1")
            s.reset(i)
        }
        check(s.current() == 0, "all reset: slot 1 again")
        for i in 0..<9 { let c = s.v.colors[i]; s.setColor(i, c ^ 0x010000); check(s.current() == nil && fresh().v.colors[i] == c ^ 0x010000, "color \(i + 1)"); s.setColor(i, c) }
        for i in 0..<4 { s.toggle(i); check(s.current() == nil && fresh().v.switches[i] == s.v.switches[i], switchNames[i]); s.toggle(i) }
        for m in [Store.Mode.drift, .evolve, .random] { s.setMode(m); check(s.current() == nil && fresh().mode == m, "mode \(m): no slot") }
        sim_new_rules(); sim_shape_rules(); s.look(); let wild = s.live
        s.saveSlot(1); s.loadSlot(1)
        check(s.mode == .custom && s.current() == 1 && zip(s.v.rules, wild).allSatisfy { abs($0 - $1) < 0.0051 }, "random rules saved to slot 2 and loaded")
        s.loadSlot(0); check(s.current() == 0, "slot 1 loaded")
        s.setRule(3, -0.25); s.saveRules(); check(s.current() == nil && fresh().v.rules[3] == -0.25, "one rule changed")
        s.saveSlot(4); check(s.current() == 4 && s.used == [0, 1, 4], "saved to slot 5")
        var ini = Ini(file: s.file)!; let n = ini.lines.count; ini["physics", "reach"] = "75"; _ = ini.write(s.file)
        try? FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(5)], ofItemAtPath: s.file.path)
        s.poll(); check(s[.reach] == 75 && Ini(file: s.file)!.lines.count == n, "edited in a text editor")
        try? "[physics]\r\nreach = 5000\r\nglide = banana\r\n[colors]\r\n1 = #ff0000\r\n".write(to: s.file, atomically: true, encoding: .utf8)
        s = fresh(); check(s[.reach] == 150 && s[.glide] == 0.85 && s.v.colors[0] == 0xFF0000 && s.v.rules[1] == -0.99, "nonsense in the file")
        try? FileManager.default.removeItem(at: s.file); s = fresh(); s.loadSlot(0)

        // ---- pictures ----
        guard let r = Renderer() else { check(false, "graphics"); exit(1) }
        let k = 2
        r.resize(CGSize(width: W, height: H), scale: CGFloat(k))
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Renderer.format, width: W * k, height: H * k, mipmapped: false)
        d.usage = [.renderTarget]; d.storageMode = .shared
        let t = r.device.makeTexture(descriptor: d)!
        func shot(_ name: String) {
            for _ in 0..<20 { usleep(33000); sim_step(); r.draw(to: t, look: s.shared, back: 0, moved: true, wait: true) }
            var px = [UInt8](repeating: 0, count: W * H * k * k * 4)
            t.getBytes(&px, bytesPerRow: W * k * 4, from: MTLRegionMake2D(0, 0, W * k, H * k), mipmapLevel: 0)
            let c = CGContext(data: &px, width: W * k, height: H * k, bitsPerComponent: 8, bytesPerRow: W * k * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            let bright = px.enumerated().reduce(0) { $0 + ($1.offset % 4 != 3 && $1.element > 120 ? 1 : 0) }
            check(bright > 20000, "\(name): something is drawn (\(bright))")
            png(c.makeImage()!, name); print("      graphics: \(String(format: "%.2f", r.gpuTime * 1000)) ms")
        }
        rng_state = 12345; sim_init(Int32(W), Int32(H)); sim_snap_rules()
        for _ in 0..<900 { sim_step() }
        let a = CFAbsoluteTimeGetCurrent(); for _ in 0..<200 { sim_step() }
        print(String(format: "physics: %d particles, %.2f ms a step", npart, (CFAbsoluteTimeGetCurrent() - a) * 5))
        shot("look-plain.png")
        s.toggle(0); s.toggle(2); shot("look-membranes.png"); s.toggle(0); s.toggle(2)
        s.toggle(3); shot("look-dim.png"); s.toggle(3)
        for p in 0..<5 {
            let v = ImageRenderer(content: Panel(store: s, page: p) {}); v.scale = 2
            if let i = v.cgImage { png(i, "panel-\(p).png") } else { check(false, "panel \(p)") }
        }
        print(failed == 0 ? "ALL OK" : "\(failed) FAILED"); exit(failed == 0 ? 0 : 1)
    }
}
#endif
