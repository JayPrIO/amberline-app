import GroatCore
import SwiftUI

extension WidgetKind {
    var icon: String {
        switch self {
        case .quote: "dollarsign.square"; case .chart: "chart.xyaxis.line"; case .about: "text.alignleft"; case .news: "newspaper"
        case .financials: "tablecells"; case .earnings: "chart.bar"; case .analysts: "person.2"; case .dividends: "banknote"
        case .options: "arrow.left.arrow.right"; case .holders: "building.columns"; case .fund: "chart.pie"; case .peers: "square.grid.2x2"
        case .technicals: "gauge.with.needle"; case .seasonality: "calendar"; case .volatility: "waveform.path.ecg"; case .risk: "exclamationmark.triangle"
        case .book: "list.bullet.indent"; case .trades: "arrow.up.arrow.down"; case .watchlist: "star"; case .compare: "chart.line.uptrend.xyaxis"
        case .correlation: "circle.grid.3x3"; case .movers: "flame"; case .sectors: "chart.bar.xaxis"; case .heatmap: "square.grid.3x3.fill"
        case .world: "globe"; case .indices: "flag"; case .currencies: "eurosign.circle"; case .yields: "point.topleft.down.to.point.bottomright.curvepath"
        case .commodities: "drop"; case .coins: "bitcoinsign.circle"; case .economy: "calendar.badge.clock"; case .results: "calendar.badge.exclamationmark"
        case .listings: "sparkles"; case .forecast: "wand.and.rays"; case .orderflow: "square.stack.3d.up"; case .funding: "percent"
        case .liquidations: "bolt"; case .signals: "dot.radiowaves.left.and.right"; case .bot: "cpu"; case .portfolio: "briefcase"
        case .alerts: "bell"; case .log: "list.bullet.rectangle"; case .reports: "doc.text"; case .scanner: "list.number"
        case .notes: "note.text"; case .clocks: "clock"; case .converter: "arrow.2.squarepath"
        }
    }
}

/// Every widget there is, by group, with a search box.
struct Gallery: View {
    @Environment(Desk.self) var d
    @Local private var text = ""
    @Local private var added: [WidgetKind: Int] = [:]
    @FocusState private var on: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text("Add widgets").font(T.mono(16, .bold)).foregroundStyle(T.white)
                TextField("Search by name or code", text: $text).textFieldStyle(.plain).font(T.mono(13)).padding(.horizontal, 9)
                    .frame(width: 280, height: 27).background(T.field).overlay(Rectangle().strokeBorder(on ? T.mark : T.line)).focused($on)
                    .onSubmit { if let k = matches(nil).first, !text.isEmpty { add(k) } }
                Spacer()
                Button("Done") { d.boards.gallery = false }.buttonStyle(GroatButton(on: true, big: true)).keyboardShortcut(.cancelAction)
            }
            .padding(14).background(T.head)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(WidgetKind.Group.allCases, id: \.self) { g in
                        let k = matches(g)
                        if !k.isEmpty {
                            Text(g.rawValue.uppercased()).font(T.mono(11, .semibold)).foregroundStyle(T.dim).padding(.top, 8).accessibilityAddTraits(.isHeader)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 8)], spacing: 8) { ForEach(k) { card($0) } }
                        }
                    }
                    if matches(nil).isEmpty { Caption("No widget matches \"\(text)\".") }
                }
                .padding(14)
            }
        }
        .frame(width: 930, height: 660).background(T.bg).onAppear { on = true }
    }
    func matches(_ g: WidgetKind.Group?) -> [WidgetKind] {
        let q = text.trimmingCharacters(in: .whitespaces).lowercased()
        return WidgetKind.allCases.filter { k in
            let i = k.info
            guard g == nil || i.group == g else { return false }
            return q.isEmpty || i.title.lowercased().contains(q) || i.code.lowercased().hasPrefix(q) || i.about.lowercased().contains(q)
        }
    }
    func add(_ k: WidgetKind) { d.boards.add(k); added[k, default: 0] += 1; d.wantPrices() }
    func card(_ k: WidgetKind) -> some View { GalleryCard(kind: k, added: added[k] ?? 0, there: d.boards.board.widgets.contains { $0.kind == k }) { add(k) } }
}

struct GalleryCard: View {
    let kind: WidgetKind, added: Int, there: Bool, add: () -> Void
    @Local private var hover = false
    var body: some View {
        let i = kind.info
        Button(action: add) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: kind.icon).font(.system(size: 15)).foregroundStyle(T.gold).frame(width: 24, height: 22)
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(i.title).font(T.mono(12.5, .semibold)).foregroundStyle(T.white)
                        Spacer(minLength: 4)
                        Text(added > 0 ? "Added  \(i.code)" : there ? "✓ \(i.code)" : i.code).font(T.mono(10)).foregroundStyle(added > 0 ? T.up : T.dim)
                    }
                    Text(i.about).font(T.mono(11)).foregroundStyle(T.dim).multilineTextAlignment(.leading).lineLimit(2, reservesSpace: true)
                }
            }
            .padding(10).background(hover ? Color(0x171C1D) : T.panel).overlay(Rectangle().strokeBorder(hover ? T.gold.opacity(0.7) : T.line)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }.help(there ? "Already on this page. Click to add another." : "").accessibilityLabel("Add \(i.title). \(i.about)")
    }
}
