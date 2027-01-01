// Everything a user can change, and the files it's kept in. settings.ini and the save slots have the
// same format as on Windows, so they can be swapped between the two.
import Foundation

/// One slider. min/max: what the file may say. low/high: where the slider ends.
struct Row {
    let page: Int, section: String, key: String, min: Float, max: Float
    let name: String, left: String, right: String, low: Float, high: Float, step: Float, decimals: Int, curve: Int
    func text(_ v: Float) -> String { String(format: "%.\(decimals)f", locale: Locale(identifier: "en_US_POSIX"), Double(v)) }
}
private func row(_ p: Int, _ s: String, _ k: String, _ min: Float, _ max: Float, _ n: String, _ l: String, _ r: String,
                 _ lo: Float, _ hi: Float, _ st: Float, _ d: Int, _ c: Int = 0) -> Row {
    Row(page: p, section: s, key: k, min: min, max: max, name: n, left: l, right: r, low: lo, high: hi, step: st, decimals: d, curve: c)
}
enum K: Int {       // rows, in order
    case count, species, size, speed, glide, reach, space, force, limit, softness, agree, chase, own, variety, drift, minutes
    case hoverSize, hoverPush, hoverDrag, pullSize, pull, swirl, burstSize, burst, edge, rim, fill, loner
}
let rows: [Row] = [
    row(0, "particles", "count", 0, 65536, "Particle count", "fewer", "more (higher CPU use)", 0, 25000, 100, 0),
    row(0, "particles", "species", 1, 8, "Number of colors", "1", "8", 1, 8, 1, 0),
    row(0, "particles", "size", 0.3, 2.5, "Particle size", "small", "large", 0.3, 2.5, 0.05, 2),
    row(0, "physics", "speed", 0.1, 3, "Simulation speed", "slow", "fast", 0.1, 3, 0.05, 2),
    row(0, "physics", "glide", 0, 0.99, "Momentum", "stops quickly", "keeps moving", 0, 0.99, 0.01, 2),
    row(0, "physics", "reach", 20, 150, "Interaction range", "short", "long (higher CPU use)", 20, 100, 1, 0),
    row(0, "physics", "personal space", 5, 100, "Minimum spacing", "tight", "wide", 5, 60, 1, 0),
    row(0, "physics", "force", 0, 5, "Interaction strength", "none", "strong", 0, 5, 0.05, 2, 1),
    row(0, "physics", "crowd limit", 1, 1000, "Crowding limit", "loose groups", "dense groups", 5, 300, 1, 0, 1),
    row(0, "physics", "crowd softness", 0.001, 1, "Crowding falloff", "gradual", "sudden", 0.005, 1, 0.005, 3, 2),
    row(2, "random rules", "agree", 0, 5, "Mutual agreement", "low", "high", 0, 3, 0.05, 2),
    row(2, "random rules", "chase", 0, 5, "Chasing", "calm", "chaotic", 0, 3, 0.05, 2),
    row(2, "random rules", "like own kind", -1, 1, "Same-color attraction", "repel", "attract", -1, 1, 0.02, 2),
    row(2, "random rules", "own kind variety", 0, 1, "Same-color variation", "uniform", "varied", 0, 1, 0.05, 2),
    row(2, "random rules", "drift speed", 0, 20, "Drift speed", "none", "fast", 0, 20, 0.1, 1, 1),
    row(2, "random rules", "new universe minutes", 0.05, 1440, "Minutes between new rules", "short", "long", 0.25, 60, 0.25, 2, 1),
    row(3, "mouse", "hover size", 1, 2000, "Hover radius", "small", "large", 20, 800, 5, 0),
    row(3, "mouse", "hover push", -2000, 2000, "Hover force", "attract", "repel", -1000, 1000, 10, 0),
    row(3, "mouse", "hover drag", 0, 200, "Hover drag", "none", "strong", 0, 100, 1, 0),
    row(3, "mouse", "gravity size", 1, 3000, "Gravity radius (press and hold)", "small", "large", 50, 1500, 10, 0),
    row(3, "mouse", "gravity pull", 0, 2000, "Gravity strength", "none", "strong", 0, 1500, 10, 0),
    row(3, "mouse", "gravity swirl", -2000, 2000, "Gravity rotation", "counterclockwise", "clockwise", -800, 800, 10, 0),
    row(3, "mouse", "burst size", 1, 3000, "Burst radius (let go)", "small", "large", 50, 1500, 10, 0),
    row(3, "mouse", "burst push", 0, 5000, "Burst strength", "none", "strong", 0, 3000, 20, 0),
    row(4, "look", "membrane crowding", 1.5, 15, "Membrane threshold", "small groups", "large groups only", 1.5, 12, 0.1, 1),
    row(4, "look", "membrane brightness", 0, 3, "Membrane brightness", "off", "bright", 0, 2, 0.05, 2),
    row(4, "look", "body brightness", 0, 2, "Body brightness", "off", "bright", 0, 1, 0.01, 2),
    row(4, "look", "loner brightness", 0, 1, "Lone particle brightness", "hidden", "full", 0, 1, 0.05, 2),
]
let switchNames = ["Membranes", "Smooth motion", "Mixed sizes", "Dim lone particles"]
let switchDefaults = [false, true, false, false]

/// A settings file as text. Changing one line leaves the others, comments too, as they are.
struct Ini {
    var lines: [String]
    init(_ text: String) {
        lines = text.replacingOccurrences(of: "\u{FEFF}", with: "").replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
    }
    init?(file: URL) {
        guard let data = try? Data(contentsOf: file) else { return nil }
        let wide = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
        self.init(String(data: data, encoding: wide ? .utf16 : .utf8) ?? String(decoding: data, as: UTF8.self))
    }
    private func find(_ section: String, _ key: String) -> (line: Int?, end: Int?) {
        var inside = false, end: Int?
        for (i, raw) in lines.enumerated() {
            let l = raw.trimmingCharacters(in: .whitespaces)
            if l.hasPrefix("[") {
                if inside { break }
                inside = l.lowercased() == "[\(section.lowercased())]"
                if inside { end = i + 1 }
            } else if inside, !l.isEmpty {
                end = i + 1
                if !l.hasPrefix(";"), let eq = l.firstIndex(of: "="),
                   l[..<eq].trimmingCharacters(in: .whitespaces).lowercased() == key.lowercased() { return (i, end) }
            }
        }
        return (nil, end)
    }
    subscript(section: String, key: String) -> String? {
        get {
            guard let i = find(section, key).line, let eq = lines[i].firstIndex(of: "=") else { return nil }
            return lines[i][lines[i].index(after: eq)...].trimmingCharacters(in: .whitespaces)
        }
        set {
            let at = find(section, key), new = "\(key) = \(newValue ?? "")"
            if let i = at.line { lines[i] = new } else if let e = at.end { lines.insert(new, at: e) } else { lines += ["[\(section)]", new] }
        }
    }
    func write(_ file: URL) -> Bool {
        (try? lines.joined(separator: "\r\n").write(to: file, atomically: true, encoding: .utf8)) != nil
    }
}
private func numbers(_ s: String?) -> [Float] {
    (s ?? "").components(separatedBy: CharacterSet(charactersIn: " ,\t")).filter { !$0.isEmpty }.map { Float($0) ?? .nan }
}

/// What a file says, with the built-in value for anything missing or unreadable.
struct Values {
    var rows = [Float](repeating: 0, count: 28), colors = [UInt32](repeating: 0, count: 9)
    var rules = [Float](repeating: 0, count: 64), switches = switchDefaults     // rules: 1 attracts, -1 repels
    static let builtin: Values = {
        let url = Bundle.main.url(forResource: "default", withExtension: "ini")
        return Values(url.flatMap { Ini(file: $0) } ?? Ini(""), base: Values())
    }()
    init() {}
    init(_ ini: Ini, base: Values) {
        self = base
        for (i, r) in main_rows.enumerated() {
            if let v = numbers(ini[r.section, r.key]).first, v.isFinite { rows[i] = Swift.min(Swift.max(v, r.min), r.max) }
        }
        rows[0].round(); rows[1].round()
        for i in 0..<9 {
            let t = (ini["colors", i == 8 ? "background" : "\(i + 1)"] ?? "").replacingOccurrences(of: "#", with: "")
            if t.count >= 6, let c = UInt32(t.prefix(6), radix: 16) { colors[i] = c }
        }
        for a in 0..<8 {
            let n = numbers(ini["custom rules", "\(a + 1)"])
            if let f = n.first, f.isFinite {
                for b in 0..<8 { let v = b < n.count && n[b].isFinite ? n[b] : 0; rules[a * 8 + b] = Swift.min(Swift.max(v, -2), 2) }
            }
        }
        for i in 0..<4 { if let v = ini["switches", switchNames[i]].flatMap({ Int($0) }) { switches[i] = v != 0 } }
    }
    subscript(k: K) -> Float { rows[k.rawValue] }
    func same(_ o: Values) -> Bool {
        func close(_ a: [Float], _ b: [Float]) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) < 0.0004 } }
        return close(rows, o.rows) && close(rules, o.rules) && colors == o.colors && switches == o.switches
    }
}
private let main_rows = rows

/// Held by whoever touches the physics, or the variables below marked "shared".
let world = NSRecursiveLock()

/// The live settings. The window and the menu change them here; the desktop follows at once.
final class Store: ObservableObject {
    enum Mode: Int { case drift, evolve, random, custom }
    @Published var v = Values.builtin { didSet { share() } }
    @Published private(set) var mode = Mode.custom { didSet { share() } }
    @Published var paused = false
    @Published private(set) var used = Set<Int>()           // slots with something in them, 0-4
    @Published var slot = 0 { didSet { armed = false } }    // the one chosen in the window
    @Published var armed = false                            // the next click on Save replaces what is in it
    @Published private(set) var notice: String?
    @Published private(set) var live = [Float](repeating: 0, count: 64)     // the rules on screen, for the grid
    let folder: URL, prefs: UserDefaults
    // shared with the working thread
    private(set) var shared = Values.builtin, sharedMode = Mode.custom
    var sharedMinutes: Float { shared[.minutes] }
    var wantRules = false, wantRestart = false, changed = true, particlesChanged = false
    private func share() { world.lock(); shared = v; sharedMode = mode; changed = true; world.unlock(); if paused { onChange?() } }
    func restart() { world.lock(); wantRestart = true; world.unlock(); if paused { onChange?() } }
    var onChange: (() -> Void)?         // while paused, to draw it
    var watched = false                 // the settings window is open
    private var last = 0, saved: Date?, hide: Timer?
    var file: URL { folder.appendingPathComponent("settings.ini") }
    func slotFile(_ n: Int) -> URL { folder.appendingPathComponent("save slot \(n + 1).ini") }

    init(folder: URL, prefs: UserDefaults) {
        self.folder = folder; self.prefs = prefs
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let m = prefs.object(forKey: "RuleMode") as? Int { mode = Mode(rawValue: m) ?? .custom }
        load()
        for i in 0..<4 { if let on = prefs.object(forKey: switchNames[i]) as? Bool { v.switches[i] = on } }
        // someone saved over slot 1 before it was locked: keep that, in a free slot
        if let old = Ini(file: slotFile(0)), !Values(old, base: .builtin).same(.builtin) {
            let free = (1..<5).map(slotFile).first { !FileManager.default.fileExists(atPath: $0.path) } ?? folder.appendingPathComponent("old save slot 1.ini")
            try? FileManager.default.moveItem(at: slotFile(0), to: free)
        }
        findSlots(); push()
    }
    private static var defaultFile: Ini { Bundle.main.url(forResource: "default", withExtension: "ini").flatMap { Ini(file: $0) } ?? Ini("") }
    subscript(k: K) -> Float { v.rows[k.rawValue] }

    // ---- files ----
    private func load() {
        let keep = v.switches
        v = Values(Ini(file: file) ?? Ini(""), base: .builtin); v.switches = keep
        saved = stamp()
    }
    private func stamp() -> Date? { (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date }
    /// Called a few times a second: picks up changes made in a text editor.
    func poll() { if stamp() != saved { load(); push(particles: true) } }
    private func edit(_ change: (inout Ini) -> Void) {
        var ini = Ini(file: file) ?? Store.defaultFile
        change(&ini)
        if !ini.write(file) { say("Can't save to \(folder.path)") }
        saved = stamp()
    }
    func makeFile() { if !FileManager.default.fileExists(atPath: file.path) { edit { _ in } } }
    private func writeRules(_ ini: inout Ini, _ r: [Float]) {
        for a in 0..<8 {
            ini["custom rules", "\(a + 1)"] = (0..<8).map { String(format: "%5.2f", locale: Locale(identifier: "en_US_POSIX"), Double(r[a * 8 + $0])) }.joined(separator: " ")
        }
    }

    // ---- to the physics ----
    func push(particles: Bool = false) {
        world.lock(); defer { world.unlock() }
        share()
        func g(_ k: K) -> Float { self[k] }
        s_count = Int32(g(.count)); s_types = Int32(g(.species)); s_dt = g(.speed) * 0.0833333333; s_damp = g(.glide)
        s_radius = g(.reach); s_rep = g(.space); s_attr = g(.force); c_lim = g(.limit); c_soft = g(.softness)
        c_mutual = g(.agree); c_chase = g(.chase); c_self0 = g(.own) * -50; c_self1 = g(.variety); c_walk = g(.drift) * 0.74
        for i in 0..<64 { sim_custom()![i] = v.rules[i] * -50 }
        use_custom = mode == .custom ? 1 : 0
        sim_apply(); changed = true
        if particles { particlesChanged = true }
        look()
    }
    /// The rules on screen changed: show them in the grid.
    func look() {
        world.lock()
        let now = mode == .custom ? v.rules : (0..<64).map { sim_goal()![$0] / -50 }
        world.unlock()
        if now != live { live = now }
    }

    // ---- changes ----
    func set(_ i: Int, _ x: Float) { v.rows[i] = x; push() }
    func save(_ i: Int) { edit { $0[rows[i].section, rows[i].key] = rows[i].text(v.rows[i]) }; push(particles: i < 2) }
    func reset(_ i: Int) { v.rows[i] = Values.builtin.rows[i]; save(i) }
    func setColor(_ i: Int, _ c: UInt32, save: Bool = true) {
        v.colors[i] = c
        if save { edit { $0["colors", i == 8 ? "background" : "\(i + 1)"] = String(format: "%06X", c) } }
    }
    func resetPage(_ p: Int) {
        for i in rows.indices where rows[i].page == p { reset(i) }
        if p == 4 { for i in 0..<9 { setColor(i, Values.builtin.colors[i]) } }
    }
    func setMode(_ m: Mode) {
        world.lock(); defer { world.unlock() }
        if m == .random { wantRules = true }
        mode = m; prefs.set(m.rawValue, forKey: "RuleMode"); push()
    }
    func toggle(_ i: Int) { v.switches[i].toggle(); prefs.set(v.switches[i], forKey: switchNames[i]) }
    /// Editing the grid starts from the rules on screen and makes them the custom ones.
    func setRule(_ i: Int, _ x: Float) {
        if mode != .custom { v.rules = live; setMode(.custom) }
        v.rules[i] = x; push()
    }
    func saveRules() { edit { writeRules(&$0, v.rules) } }

    // ---- save slots ----
    /// Slot 1 is locked: always the original rules and settings, to get back to.
    private func keepSlot1() {
        guard !FileManager.default.fileExists(atPath: slotFile(0).path) else { return }
        var ini = Store.defaultFile
        for i in 0..<4 { ini["switches", switchNames[i]] = switchDefaults[i] ? "1" : "0" }
        _ = ini.write(slotFile(0))
    }
    func findSlots() { keepSlot1(); used = Set((0..<5).filter { FileManager.default.fileExists(atPath: slotFile($0).path) }) }
    /// The slot that is on screen: custom rules, and everything as it was saved.
    func current() -> Int? {
        guard mode == .custom else { return nil }
        return (0..<5).map { ($0 + last) % 5 }.first { n in
            used.contains(n) && (Ini(file: slotFile(n)).map { Values($0, base: .builtin).same(v) } ?? false)
        }
    }
    func saveSlot(_ n: Int) {
        guard n > 0 else { return }
        var ini = Ini(file: file) ?? Store.defaultFile
        look(); writeRules(&ini, live)
        for i in 0..<4 { ini["switches", switchNames[i]] = v.switches[i] ? "1" : "0" }
        last = n; armed = false
        say(ini.write(slotFile(n)) ? "Saved to slot \(n + 1): rules, sliders, colors and switches" : "Can't save to \(folder.path)")
        findSlots()
    }
    func loadSlot(_ n: Int) {
        keepSlot1()
        guard let ini = Ini(file: slotFile(n)) else { return }
        v = Values(ini, base: .builtin); last = n
        for i in 0..<4 { prefs.set(v.switches[i], forKey: switchNames[i]) }
        var plain = ini
        if let s = plain.lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).lowercased() == "[switches]" }) {    // those live in the preferences
            let e = plain.lines[(s + 1)...].firstIndex { $0.hasPrefix("[") } ?? plain.lines.count
            plain.lines.removeSubrange(s..<e)
        }
        edit { $0 = plain }
        setMode(.custom); push(particles: true); say("Slot \(n + 1) loaded")
    }
    private func say(_ s: String) {
        notice = s; hide?.invalidate()
        hide = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in self?.notice = nil }
    }
}
