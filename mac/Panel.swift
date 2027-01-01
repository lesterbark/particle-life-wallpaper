// The settings window: the same five pages as on Windows.
import SwiftUI

extension Color {
    init(_ c: UInt32) { self.init(.sRGB, red: Double(c >> 16 & 255) / 255, green: Double(c >> 8 & 255) / 255, blue: Double(c & 255) / 255) }
    static let back = Color(0x0F1322), card = Color(0x1C2440), hot = Color(0x2B3660), accent = Color(0x1689B8), warn = Color(0xB8354C)
    static let line = Color(0x36406A), text = Color(0xE8EDFF), muted = Color(0x9AA4C8)
}

struct Chip: View {
    let label: String; var on = false, color: Color? = nil, action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Text(label).foregroundColor(.text).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 8).fill(color ?? (on ? .accent : hover ? .hot : .card)))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 }
    }
}

struct SliderRow: View {
    @ObservedObject var store: Store
    let i: Int
    private let width: CGFloat = 392, knob: CGFloat = 14
    private var off: String? {
        switch K(rawValue: i)! {
        case .agree, .chase, .own, .variety: return store.mode == .custom ? "Inactive while custom rules are in use" : nil
        case .drift: return store.mode == .drift ? nil : "Requires \"Drift slowly\""
        case .minutes: return store.mode == .evolve ? nil : "Requires \"New rules every few minutes\""
        case .edge, .rim, .fill: return store.v.switches[0] ? nil : "Requires Membranes"
        case .loner: return store.v.switches[3] ? nil : "Requires Dim lone particles"
        default: return nil
        }
    }
    var body: some View {
        let r = rows[i], x = store.v.rows[i]
        var t = CGFloat(min(max((x - r.low) / (r.high - r.low), 0), 1)); for _ in 0..<r.curve { t = t.squareRoot() }
        let at = t * (width - knob)
        return VStack(spacing: 0) {
            HStack { Text(r.name); Spacer(); Text(i == 0 && x == 0 ? "auto" : r.text(x)).bold() }.foregroundColor(.text)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.line).frame(height: 4)
                Capsule().fill(off == nil ? Color.accent : .line).frame(width: at + knob / 2, height: 4)
                Circle().fill(off == nil ? Color.text : .muted).frame(width: knob, height: knob).offset(x: at)
            }.frame(width: width, height: knob)
            HStack {
                if let o = off { Text(o); Spacer() } else { Text(r.left); Spacer(); Text(r.right) }
            }.font(.system(size: 10)).foregroundColor(.muted)
        }
        .frame(width: width, height: 41).contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { g in
            var t = Float(min(max((g.location.x - knob / 2) / (width - knob), 0), 1)); for _ in 0..<r.curve { t *= t }
            store.set(i, min(max(((r.low + t * (r.high - r.low)) / r.step).rounded() * r.step, r.low), r.high))
        }.onEnded { _ in store.save(i) })
        .simultaneousGesture(TapGesture(count: 2).onEnded { store.reset(i) })
        .accessibilityElement().accessibilityLabel(r.name).accessibilityValue(r.text(x))
        .accessibilityAdjustableAction { store.set(i, min(max(x + ($0 == .increment ? r.step : -r.step), r.low), r.high)); store.save(i) }
    }
}

struct RuleGrid: View {
    @ObservedObject var store: Store
    @State private var start: Float?
    @State private var hover: Int?
    private func dot(_ i: Int) -> some View { Circle().fill(Color(store.v.colors[i])).frame(width: 14, height: 14) }
    private func cell(_ i: Int) -> some View {
        let x = store.live[i], c = x < 0 ? Color(0xC93550) : Color(0x1F9E5A)
        return Text(String(format: "%.2f", x)).font(.system(size: 12)).foregroundColor(.text).frame(width: 42, height: 33)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.card).overlay(RoundedRectangle(cornerRadius: 6).fill(c.opacity(Double(min(abs(x), 1))))))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.text, lineWidth: hover == i ? 2 : 0))
            .contentShape(Rectangle()).onHover { if $0 { hover = i } else if hover == i { hover = nil } }
            .gesture(DragGesture(minimumDistance: 2).onChanged { g in
                if start == nil { start = x }
                store.setRule(i, min(max(((start! - Float(g.translation.height) * 0.01) * 100).rounded() / 100, -1), 1))
            }.onEnded { _ in start = nil; store.saveRules() })
            .simultaneousGesture(TapGesture(count: 2).onEnded { store.setRule(i, 0); store.saveRules() })
    }
    var body: some View {
        let n = Int(store[.species])
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) { Color.clear.frame(width: 28, height: 14); ForEach(0..<n, id: \.self) { dot($0).frame(width: 42) } }
            ForEach(0..<n, id: \.self) { a in
                HStack(spacing: 4) { dot(a).frame(width: 28); ForEach(0..<n, id: \.self) { cell(a * 8 + $0) } }
            }
            Spacer()
            HStack(spacing: 8) {
                if let h = hover, h / 8 < n {
                    dot(h / 8); Text(store.live[h] >= 0.05 ? "is attracted to" : store.live[h] <= -0.05 ? "is repelled by" : "ignores").foregroundColor(.text); dot(h % 8)
                } else { Text("Drag a square up to attract, down to repel. Double-click for 0").font(.system(size: 11)).foregroundColor(.muted) }
            }.frame(maxWidth: .infinity).frame(height: 24)
        }
    }
}

struct Panel: View {
    @ObservedObject var store: Store
    @State var page = 0
    let openFiles: () -> Void
    private let pages = ["Particles", "Rules", "Random", "Mouse", "Look"], modes = ["Drift slowly", "New rules every few minutes", "Random rules", "Custom"]
    private func small(_ s: String) -> some View { Text(s).font(.system(size: 11)).foregroundColor(.muted) }
    private func toggle(_ i: Int) -> some View {
        let on = store.v.switches[i]
        return Button { store.toggle(i) } label: {
            HStack {
                Text(switchNames[i]).foregroundColor(.text); Spacer()
                Capsule().fill(on ? Color.accent : .line).frame(width: 36, height: 18).overlay(alignment: on ? .trailing : .leading) { Circle().fill(Color.text).padding(2) }
            }.padding(.horizontal, 12).frame(maxHeight: .infinity).background(RoundedRectangle(cornerRadius: 8).fill(Color.card)).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private func color(_ i: Int) -> Binding<Color> {
        Binding(get: { Color(store.v.colors[i]) }, set: { c in
            guard let n = NSColor(c).usingColorSpace(.sRGB) else { return }
            func b(_ x: CGFloat) -> UInt32 { UInt32((min(max(x, 0), 1) * 255).rounded()) }
            store.setColor(i, b(n.redComponent) << 16 | b(n.greenComponent) << 8 | b(n.blueComponent))
        })
    }
    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) { ForEach(0..<5, id: \.self) { p in Chip(label: pages[p], on: page == p) { page = p } } }.frame(height: 30)
            if page == 1 {
                VStack(spacing: 4) {
                    ForEach([0, 2], id: \.self) { m in
                        HStack(spacing: 4) { ForEach([m, m + 1], id: \.self) { k in Chip(label: modes[k], on: store.mode.rawValue == k) { store.setMode(Store.Mode(rawValue: k)!) } } }.frame(height: 34)
                    }
                }
                small("Each row: how that color reacts to the others").frame(maxWidth: .infinity, alignment: .leading)
                RuleGrid(store: store)
            } else {
                if page == 4 {
                    ForEach([0, 2], id: \.self) { s in HStack(spacing: 4) { toggle(s); toggle(s + 1) }.frame(height: 38) }
                }
                VStack(spacing: 1) { ForEach(rows.indices.filter { rows[$0].page == page }, id: \.self) { SliderRow(store: store, i: $0) } }
                if page == 4 {
                    small("Colors (the last one is the background)").frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 0) { ForEach(0..<9, id: \.self) { i in ColorPicker("", selection: color(i), supportsOpacity: false).labelsHidden().frame(width: 38).frame(maxWidth: .infinity) } }
                }
                Spacer(minLength: 0)
                small("Double-click a slider to reset it")
            }
            HStack(spacing: 4) {
                if page == 1 { Chip(label: "Restart particles") { store.restart() } } else { Chip(label: "Reset this page") { store.resetPage(page) } }
                Chip(label: "Show my files", action: openFiles)
            }.frame(height: 30)
            HStack(spacing: 4) {
                ForEach(0..<5, id: \.self) { n in
                    Chip(label: "\(n + 1)", on: store.slot == n) { store.slot = n }.frame(width: 34)
                        .overlay(alignment: .bottom) { if store.used.contains(n) { Circle().fill(Color.text).frame(width: 4, height: 4).padding(.bottom, 3) } }
                }
                Chip(label: "Load slot \(store.slot + 1)") { store.loadSlot(store.slot) }.disabled(!store.used.contains(store.slot)).opacity(store.used.contains(store.slot) ? 1 : 0.4)
                Chip(label: store.slot == 0 ? "Slot 1 is locked" : store.armed ? "Replace slot \(store.slot + 1)?" : "Save to slot \(store.slot + 1)", color: store.armed ? .warn : nil) {
                    if store.used.contains(store.slot) && !store.armed { store.armed = true } else { store.saveSlot(store.slot) }
                }.disabled(store.slot == 0).opacity(store.slot == 0 ? 0.4 : 1)
            }.frame(height: 30)
        }
        .font(.system(size: 13)).padding(.horizontal, 16).padding(.vertical, 12).frame(width: 440, height: 590).background(Color.back)
        .overlay(alignment: .bottom) {
            if let n = store.notice { Text(n).font(.system(size: 12)).foregroundColor(.text).frame(maxWidth: .infinity).frame(height: 22).background(Color.accent).padding(.bottom, 86) }
        }
    }
}
