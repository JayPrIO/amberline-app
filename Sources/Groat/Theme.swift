import GroatCore
import SwiftUI

extension Color { init(_ h: UInt32, _ a: Double = 1) { self.init(.sRGB, red: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255, opacity: a) } }
/// Black, amber and red, in the tradition of trading terminals.
enum T {
    static let bg = Color(0x000000), panel = Color(0x0B0D0D), head = Color(0x15191A), line = Color(0x272C2D), amber = Color(0xE2B07A), gold = Color(0xF0A93C), red = Color(0x6E1A1E), redHi = Color(0x8C262B), white = Color(0xECECEC), dim = Color(0x969B9B), blue = Color(0x86B4F5), mark = Color(0x2F62E0), up = Color(0x8FD68C), down = Color(0xF0736C), upFill = Color(0x4FB84C), downFill = Color(0xDD5A55), field = Color(0x0D1428)
    static func mono(_ s: CGFloat = 12, _ w: Font.Weight = .regular) -> Font { .system(size: s, weight: w, design: .monospaced) }
    static func sign(_ x: Double?) -> Color { guard let x, x != 0 else { return amber }; return x > 0 ? up : down }
    static func heat(_ p: Double?, _ full: Double) -> Color { guard let p else { return Color(0x33383A) }; let t = min(abs(p) / full, 1); let a: (Double, Double, Double) = (0.23, 0.245, 0.24), b: (Double, Double, Double) = p >= 0 ? (0.13, 0.56, 0.2) : (0.76, 0.17, 0.15); return Color(.sRGB, red: a.0 + (b.0 - a.0) * t, green: a.1 + (b.1 - a.1) * t, blue: a.2 + (b.2 - a.2) * t) }
}

/// Content is type-erased on purpose: deeply nested generic views overflow the stack of SwiftUI's render thread.
struct BareKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues { /// Set inside dashboard widgets, which have a frame of their own.
    var bare: Bool { get { self[BareKey.self] } set { self[BareKey.self] = newValue } } }
struct Panel: View {
    @Environment(\.bare) private var bare
    let title: String, sub: String, pad: Bool, actions: AnyView?, content: AnyView
    init(title: String, sub: String = "", pad: Bool = false, @ViewBuilder actions: () -> some View, @ViewBuilder content: () -> some View) { self.title = title; self.sub = sub; self.pad = pad; self.actions = AnyView(actions()); self.content = AnyView(content()) }
    init(_ t: String, sub: String = "", pad: Bool = false, @ViewBuilder content: () -> some View) { title = t; self.sub = sub; self.pad = pad; actions = nil; self.content = AnyView(content()) }
    var body: some View { if bare { VStack(spacing: 0) { if let actions { HStack { Spacer(); actions }.padding(4) }; content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading) } } else { framed } }
    private var framed: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) { Rectangle().fill(T.mark).frame(width: 8, height: 8); Text(title.uppercased()).font(T.mono(12, .semibold)).foregroundStyle(T.white).lineLimit(1).layoutPriority(1).accessibilityAddTraits(.isHeader); Text(sub).font(T.mono(11)).foregroundStyle(T.dim).lineLimit(1).truncationMode(.tail); Spacer(minLength: 4); actions }.padding(.horizontal, 9).frame(minHeight: 27).background(T.head)
            content.padding(pad ? 10 : 0).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }.background(T.panel).overlay(Rectangle().strokeBorder(T.line, lineWidth: 1)).clipped()
    }
}

extension View { /// Takes only the height it needs.
    func hug() -> some View { fixedSize(horizontal: false, vertical: true) } }
func many(_ n: Int, _ w: String) -> String { "\(n) \(w)\(n == 1 ? "" : "s")" }

struct GroatButton: ButtonStyle { var on = false, big = false; @Environment(\.isEnabled) private var enabled; @Local private var hover = false
    func makeBody(configuration c: Configuration) -> some View { c.label.font(T.mono(big ? 13 : 11, on || big ? .semibold : .regular)).foregroundStyle(on ? .black : T.white).padding(.horizontal, big ? 14 : 8).padding(.vertical, big ? 7 : 3).background(on ? T.gold : c.isPressed ? T.redHi : hover ? Color(0x262C2E) : Color(0x1A1F20)).overlay(Rectangle().strokeBorder(on ? T.gold : hover ? T.gold.opacity(0.7) : Color(0x3C4345), lineWidth: 1)).opacity(enabled ? 1 : 0.45).contentShape(Rectangle()).onHover { hover = $0 } } }
struct Tabs<V: Hashable>: View { let items: [(V, String)]; @Binding var sel: V
    var body: some View { HStack(spacing: 4) { ForEach(items, id: \.0) { v, n in Button(n) { sel = v }.buttonStyle(GroatButton(on: v == sel)).accessibilityAddTraits(v == sel ? .isSelected : []) } } } }
struct Note: View { let text: String; var bad = false; init(_ t: String, bad: Bool = false) { text = t; self.bad = bad }
    var body: some View { Text((try? AttributedString(markdown: text)) ?? AttributedString(text)).font(T.mono(12)).foregroundStyle(Color(0xF2E2CB)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 8).background(bad ? Color(0x2A0F0F) : Color(0x17130B)).overlay(alignment: .leading) { Rectangle().fill(bad ? T.down : T.gold).frame(width: 3) }.fixedSize(horizontal: false, vertical: true) } }
struct Stat: View { let name, value: String; var color = T.white; init(_ n: String, _ v: String, _ c: Color = T.white) { name = n; value = v; color = c }
    var body: some View { VStack(alignment: .leading, spacing: 2) { Text(name).font(T.mono(10.5)).foregroundStyle(T.dim).lineLimit(1); Text(value).font(T.mono(17, .semibold)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6) }.accessibilityElement(children: .combine) } }
struct Stats: View { let items: [Stat]; init(_ i: [Stat]) { items = i }
    var body: some View { LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 14, alignment: .leading)], alignment: .leading, spacing: 10) { ForEach(items.indices, id: \.self) { items[$0] } }.padding(10) } }
struct Caption: View { let t: String; init(_ s: String) { t = s }; var body: some View { Text(t).font(T.mono(11)).foregroundStyle(T.dim).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 10).padding(.vertical, 7) } }
struct Busy: View { let t: String; var part: Double?; init(_ s: String, _ p: Double? = nil) { t = s; part = p }
    var body: some View { VStack(spacing: 10) { if let part { ProgressView(value: part).tint(T.gold).frame(maxWidth: 260) } else { ProgressView().controlSize(.small) }; Text(t).font(T.mono(12)).foregroundStyle(T.dim).multilineTextAlignment(.center) }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(20) } }

// MARK: Tables
struct Col { var title: String, w: CGFloat?, left = false; init(_ t: String, _ w: CGFloat? = nil, left: Bool = false) { title = t; self.w = w; self.left = left } }
struct Cell { var s: String, c: Color, bg: Color?, bold = false; init(_ s: String, _ c: Color = T.amber, bg: Color? = nil, bold: Bool = false) { self.s = s; self.c = c; self.bg = bg; self.bold = bold } }
struct Row: Identifiable { var id: String, cells: [Cell], tap: (() -> Void)?, on = false; init(_ id: String, _ c: [Cell], on: Bool = false, tap: (() -> Void)? = nil) { self.id = id; cells = c; self.tap = tap; self.on = on } }
struct DataTable: View { let cols: [Col]; let rows: [Row]; var empty = "Nothing here yet."; var scroll = true; var height: CGFloat = 21
    /// The row to bring into view when the table appears.
    var focus: String?
    var body: some View { VStack(spacing: 0) {
        HStack(spacing: 0) { ForEach(cols.indices, id: \.self) { i in cell(Cell(cols[i].title, T.dim), i) } }.frame(height: 20).accessibilityHidden(true)
        if rows.isEmpty { Caption(empty).frame(maxWidth: .infinity, alignment: .leading) } else if scroll { ScrollViewReader { p in ScrollView { list }.scrollIndicators(.never).onAppear { if let focus { p.scrollTo(focus, anchor: .center) } } } } else { list } } }
    var list: some View { LazyVStack(spacing: 0) { ForEach(rows) { r in RowView(row: r, table: self) } } }
    func cell(_ c: Cell, _ i: Int) -> some View { let k = cols[i]; return Text(c.s).font(T.mono(11.5, c.bold ? .semibold : .regular)).monospacedDigit().foregroundStyle(c.c).lineLimit(1).truncationMode(.tail).padding(.horizontal, 6).frame(minWidth: k.w ?? 60, maxWidth: k.w ?? .infinity, maxHeight: .infinity, alignment: k.left ? .leading : .trailing).background(c.bg ?? .clear) }
    struct RowView: View { let row: Row, table: DataTable; @Local private var hover = false
        var body: some View { let v = HStack(spacing: 0) { ForEach(row.cells.indices, id: \.self) { table.cell(row.cells[$0], $0) } }.frame(height: table.height).background(row.on ? Color(0x33260F) : hover && row.tap != nil ? Color(0x1F1B12) : .clear).overlay(alignment: .top) { Rectangle().fill(Color(0x181C1D)).frame(height: 1) }.contentShape(Rectangle())
            return Group { if let tap = row.tap { Button(action: tap) { v }.buttonStyle(.plain).onHover { hover = $0 } } else { v } }.accessibilityElement(children: .combine) } } }
/// SwiftUI's state wrapper by another name, so the app builds with the Command Line Tools alone.
typealias Local<V> = SwiftUI.State<V>
typealias Alert = GroatCore.Alert
