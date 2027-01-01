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

        // ---- slot 1 is locked ----
        let original = try! Data(contentsOf: s.slotFile(0))
        s.set(4, 0.2); s.save(4); s.saveSlot(0); check(try! Data(contentsOf: s.slotFile(0)) == original, "slot 1 can't be saved over")
        try? FileManager.default.removeItem(at: s.slotFile(0)); s.loadSlot(0)
        check(s.current() == 0 && s[.glide] == 0.85 && (try! Data(contentsOf: s.slotFile(0))) == original, "slot 1 comes back after it was deleted")
        var mine = Ini(file: s.slotFile(0))!; mine["physics", "reach"] = "75"; _ = mine.write(s.slotFile(0))
        s = fresh(); check(Values(Ini(file: s.slotFile(0))!, base: .builtin).same(.builtin) && Values(Ini(file: s.slotFile(2))!, base: .builtin)[.reach] == 75, "an older slot 1 moved to slot 3")
        s.loadSlot(0)

        // ---- pictures ----
        guard let r = Renderer() else { check(false, "graphics"); exit(1) }
        let k = 2
        r.resize(CGSize(width: W, height: H), scale: CGFloat(k))
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Renderer.format, width: W * k, height: H * k, mipmapped: false)
        d.usage = [.renderTarget]; d.storageMode = .shared
        let t = r.device.makeTexture(descriptor: d)!, t2 = r.device.makeTexture(descriptor: d)!
        func next() -> SimStep { var s = SimStep(); sim_next(&s); return s }
        func shot(_ name: String) {
            for _ in 0..<20 { usleep(33000); r.draw(to: [t], look: s.shared, steps: [next()], lags: [0], wait: true) }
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
        // ---- the graphics chip has to do the same as sim_step ----
        func compare(_ w: Int, _ h: Int, _ what: String, warm: Int = 300, mouse: [Float]? = nil) {
            r.resize(CGSize(width: w, height: h), scale: CGFloat(k))
            sim_mouse(0, 0, 0, 0, 0, [1, 0, 0, 0]); sim_init(Int32(w), Int32(h)); sim_snap_rules()
            for _ in 0..<warm { sim_step() }
            if let m = mouse { sim_mouse(1, Float(w) / 2, Float(h) / 2, 5, -3, m) }
            let n = Int(npart); var p = [SimParticle](repeating: SimParticle(), count: n), v = [Float](repeating: 0, count: n * 2)
            r.upload()
            let step = next()                       // the rules are already at their goal, so blending twice changes nothing
            r.run([step]); sim_step(); sim_state(&p, &v)
            let (gp, gv) = r.read()
            func key(_ q: SimParticle) -> UInt64 { UInt64(q.kind & 7) << 60 | UInt64(Int(q.y * 8) & 0xfffff) << 24 | UInt64(Int(q.x * 8) & 0xfffff) }
            var cells: [UInt64: [Int]] = [:]
            for i in 0..<n { cells[key(p[i]), default: []].append(i) }
            var worst: Float = 0, lost = 0, crowd: Float = 0, speed: Float = 0
            for (i, g) in gp.enumerated() {
                var best: Float = 9, at = -1
                for dy: Float in [0, -0.02, 0.02] { for dx: Float in [0, -0.02, 0.02] {
                    var q = g; q.x = max(q.x + dx, 0); q.y = max(q.y + dy, 0)
                    for j in cells[key(q)] ?? [] { let d = hypot(p[j].x - g.x, p[j].y - g.y); if d < best { best = d; at = j } }
                } }
                if at < 0 { lost += 1; continue }
                worst = max(worst, best); crowd = max(crowd, abs(p[at].crowd - g.crowd)); speed = max(speed, hypot(v[at * 2] - gv[i * 2], v[at * 2 + 1] - gv[i * 2 + 1]))
            }
            check(lost == 0 && worst < 0.01 && crowd < 0.01 && speed < 0.1, "\(what): \(n) particles, worst \(worst) px, crowding \(crowd), speed \(speed), lost \(lost)")
        }
        compare(W, H, "graphics chip = sim_step"); compare(W, H, "fresh scatter", warm: 0); compare(W, H, "after 1500 steps", warm: 1500)
        compare(1920, 1080, "1080p"); compare(1080, 1920, "portrait"); compare(3840, 2160, "4K", warm: 60)
        compare(W, H, "hover", mouse: [170, 230, 0, 24]); compare(W, H, "gravity", mouse: [420, -300, 200, 10]); compare(W, H, "burst", mouse: [420, 900, 0, 0])
        for (what, i, x) in [("reach 20", K.reach, Float(20)), ("reach 150", .reach, 150), ("8 colors", .species, 8), ("crowd limit 5", .limit, 5)] {
            s.set(i.rawValue, x); compare(W, H, what); s.reset(i.rawValue)
        }
        r.resize(CGSize(width: W, height: H), scale: CGFloat(k))
        sim_mouse(0, 0, 0, 0, 0, [1, 0, 0, 0]); sim_init(Int32(W), Int32(H)); sim_snap_rules(); r.upload()
        for _ in 0..<60 { r.run((0..<50).map { _ in next() }) }
        print(String(format: "physics on the graphics chip: %.3f ms a step", r.gpuTime * 20))
        check(r.read().0.allSatisfy { $0.x >= 0 && $0.x < Float(W) && $0.y >= 0 && $0.y < Float(H) && $0.crowd.isFinite }, "3000 steps: all on screen")
        // ---- what a picture costs, at the full speed of the chip ----
        func cost(_ r: Renderer, _ parts: Int, _ steps: Int, _ pictures: Int = 1) -> Double {
            r.parts = parts; defer { r.parts = 2 }
            return (0..<80).map { _ in r.draw(to: [t, t2].suffix(pictures), look: s.shared, steps: (0..<steps).map { _ in next() }, lags: [0, 0], wait: true); return r.gpuTime * 1000 }.sorted()[40]
        }
        func batch() -> Double { let v: [Double] = (0..<12).map { _ in r.run((0..<50).map { _ in next() }); return r.gpuTime * 20 }; return v.sorted()[6] }
        func single() -> Double { let v: [Double] = (0..<60).map { _ in r.run([next()]); return r.gpuTime * 1000 }; return v.sorted()[30] }
        func ms(_ x: Double) -> String { String(format: "%.3f", x) }
        let whole = batch(), alone = single()
        var each: [String] = []
        for only in 0..<4 { r.only = only; each.append(ms(batch())); r.only = -1; r.upload(); r.run([next()]) }
        print("cost: step \(ms(whole)) = count \(each[0]), starts \(each[1]), sort \(each[2]), force \(each[3]) ms; one step by itself \(ms(alone))")
        let f = Renderer(floats: true)!; f.resize(CGSize(width: W, height: H), scale: CGFloat(k)); f.upload()
        for name in ["first", "again"] {
            let all = cost(r, 2, 0), step = cost(r, 2, 1) - all
            print(String(format: "cost, %@: nothing %.3f, background %.3f, all %.3f, physics %.3f ms. 32-bit: background %.3f, all %.3f ms", name, cost(r, 0, 0), cost(r, 1, 0), all, step, cost(f, 1, 0), cost(f, 2, 0)))
            print(String(format: "cost, %@: 60 fps with physics %.1f%% of the chip", name, cost(r, 2, 1, 2) * 3))
            print(String(format: "cost, %@: v1.2 drawing at 60 fps %.1f%% of the chip", name, cost(f, 2, 0) * 6))
        }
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
