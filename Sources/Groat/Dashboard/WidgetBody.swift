import GroatCore
import SwiftUI

/// Picks the view for a widget. Equatable, so dragging one widget does not redraw the others.
struct WidgetBody: View, Equatable {
    @Environment(Desk.self) var d
    let w: BoardWidget, t: String
    nonisolated static func == (a: WidgetBody, b: WidgetBody) -> Bool { a.w.kind == b.w.kind && a.w.choices == b.w.choices && a.w.link == b.w.link && a.w.id == b.w.id && a.t == b.t }

    var body: some View { if let why = misfit { Message(why) } else { content } }

    /// Why this widget cannot show this ticker, in words, or nil when it can.
    var misfit: String? {
        guard let shows = w.kind.info.shows, !(w.kind == .news) else { return nil }
        let a = Markets.asset(t), kind = d.details[t]?.kind, fund = kind == "ETF" || kind == "MUTUALFUND"
        let names: [Markets.Asset: String] = [.index: "an index", .crypto: "a coin", .currency: "a currency", .future: "a futures contract"]
        if !shows.contains(a) {
            if shows == [.crypto] { return "\(t) is not a coin. Pick one such as BTCUSD." }
            return "\(t) is \(names[a] ?? "not a company"), so it has no \(w.kind.info.title.lowercased())."
        }
        if fund, [.financials, .earnings, .analysts, .holders, .peers].contains(w.kind) { return "\(t) is a fund, so it has no \(w.kind.info.title.lowercased()). Fund holdings shows what it owns." }
        if w.kind == .fund, let kind, !fund { return kind == "EQUITY" ? "\(t) is a company, not a fund. Try SPY or QQQ." : "\(t) is not a fund." }
        return nil
    }

    var content: AnyView {
        switch w.kind {
        case .quote: AnyView(QuoteWidget(t: t))
        case .chart: AnyView(ChartWidget(w: w, t: t))
        case .about: AnyView(AboutWidget(t: t))
        case .news: AnyView(NewsWidget(w: w, t: t))
        case .financials: AnyView(FinancialsWidget(t: t))
        case .earnings: AnyView(EarningsWidget(t: t))
        case .analysts: AnyView(AnalystsWidget(t: t))
        case .dividends: AnyView(DividendsWidget(t: t))
        case .options: AnyView(OptionsWidget(t: t))
        case .holders: AnyView(HoldersWidget(w: w, t: t))
        case .fund: AnyView(FundWidget(w: w, t: t))
        case .peers: AnyView(PeersWidget(w: w, t: t))
        case .technicals: AnyView(TechnicalsWidget(t: t))
        case .seasonality: AnyView(SeasonalityWidget(t: t))
        case .volatility: AnyView(VolatilityWidget(t: t))
        case .risk: AnyView(RiskWidget(t: t))
        case .book: AnyView(BookWidget(t: t))
        case .trades: AnyView(TradesWidget(t: t))
        case .watchlist, .coins, .commodities: AnyView(PriceList(w: w, tickers: w.choices.tickers ?? w.kind.starters))
        case .indices: AnyView(PriceList(w: w, tickers: Markets.indices.map(\.ticker)))
        case .compare: AnyView(CompareWidget(w: w))
        case .correlation: AnyView(CorrelationWidget(w: w))
        case .movers: AnyView(MoversWidget(w: w))
        case .sectors: AnyView(SectorsWidget(w: w))
        case .heatmap: AnyView(HeatmapWidget(w: w))
        case .world: AnyView(WorldMap())
        case .currencies: AnyView(CurrenciesWidget(w: w))
        case .yields: AnyView(YieldsWidget())
        case .economy: AnyView(EconomyWidget(w: w))
        case .results: AnyView(ResultsWidget(w: w))
        case .listings: AnyView(ListingsWidget())
        case .forecast: AnyView(BTCPanel())
        case .orderflow: AnyView(OrderFlowWidget())
        case .funding: AnyView(FundingWidget())
        case .liquidations: AnyView(LiquidationsWidget())
        case .signals: AnyView(SignalsWidget())
        case .bot: AnyView(BotWidget())
        case .portfolio: AnyView(PortfolioWidget(w: w))
        case .alerts: AnyView(PriceAlertList())
        case .log: AnyView(LogWidget())
        case .reports: AnyView(ReportsWidget())
        case .scanner: AnyView(ScannerWidget(w: w))
        case .notes: AnyView(NotesWidget(w: w))
        case .clocks: AnyView(ClocksWidget())
        case .converter: AnyView(ConverterWidget())
        }
    }
}

extension Desk {
    /// What clicking a ticker in a widget does: its colour group shows it, or without a colour its chart opens.
    func choose(_ ticker: String, from w: BoardWidget) {
        guard let c = w.link else {
            open(ticker)
            return
        }
        boards.pick(ticker, c)
        wantPrices()
    }
    /// Price alerts as lines on a chart.
    func alertLevels(_ ticker: String) -> [Level] {
        let t = Markets.ticker(ticker)
        return priceAlerts.filter { $0.ticker == t && $0.armed && !$0.test.isPercent }.map { Level(v: $0.level, color: T.gold, text: "Alert \($0.levelText)") }
    }
    func quote(_ t: String) -> Quote? { quotes[t] ?? details[t] }
}

// MARK: Shared pieces

/// Names and values in as many columns as fit.
struct Facts: View {
    struct Fact { let name, value: String; var color = T.amber }
    let items: [Fact]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 16)], spacing: 0) {
            ForEach(items.indices, id: \.self) { i in
                HStack(spacing: 6) {
                    Text(items[i].name).foregroundStyle(T.dim)
                    Spacer(minLength: 2)
                    Text(items[i].value).foregroundStyle(items[i].color).layoutPriority(1)
                }
                .font(T.mono(11.5)).lineLimit(1).frame(height: 20)
                .overlay(alignment: .bottom) { Rectangle().fill(Color(0x181C1D)).frame(height: 1) }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 10)
    }
}

/// Where a value sits between a low and a high.
struct Span: View {
    let name: String, low, high, now: Double, text: (Double) -> String
    var body: some View {
        let share = high > low ? min(max((now - low) / (high - low), 0), 1) : 0.5
        VStack(spacing: 3) {
            HStack { Text(text(low)); Spacer(); Text(name).foregroundStyle(T.dim); Spacer(); Text(text(high)) }.font(T.mono(10.5)).foregroundStyle(T.amber).lineLimit(1)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color(0x2A3032)).frame(height: 3)
                    Rectangle().fill(T.gold).frame(width: 3, height: 9).offset(x: (g.size.width - 3) * share)
                }
                .frame(height: 9)
            }
            .frame(height: 9)
        }
        .padding(.horizontal, 10)
        .accessibilityElement(children: .ignore).accessibilityLabel("\(name): \(text(now)), between \(text(low)) and \(text(high))")
    }
}

extension DataTable {
    /// A table that drops its less important columns when it is narrow. Each column says how wide the table must be to include it.
    static func fit(_ width: CGFloat, _ cols: [(Col, CGFloat)], _ rows: [Row], empty: String = "Nothing here yet.", scroll: Bool = true, focus: String? = nil) -> DataTable {
        let keep = cols.indices.filter { cols[$0].1 <= width }
        let kept = rows.map { r in
            var r = r
            r.cells = keep.compactMap { r.cells.indices.contains($0) ? r.cells[$0] : nil }
            return r
        }
        var shown = keep.map { cols[$0].0 }
        if !shown.isEmpty, !shown.contains(where: { $0.w == nil }) { shown[0].w = nil }      // something has to fill the width
        return DataTable(cols: shown, rows: kept, empty: empty, scroll: scroll, focus: focus)
    }
}

/// A plain line, for watchlist rows.
struct Spark: View {
    let points: [Double], before: Double
    var body: some View {
        Canvas { c, s in
            guard points.count > 1, let a = (points + [before]).min(), let b = (points + [before]).max(), b > a else { return }
            func y(_ v: Double) -> CGFloat { 2 + (s.height - 4) * (1 - (v - a) / (b - a)) }
            var p = Path()
            for (i, v) in points.enumerated() {
                let q = CGPoint(x: s.width * CGFloat(i) / CGFloat(points.count - 1), y: y(v))
                if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
            }
            c.stroke(Path { $0.move(to: CGPoint(x: 0, y: y(before))); $0.addLine(to: CGPoint(x: s.width, y: y(before))) }, with: .color(T.dim.opacity(0.4)), style: .init(dash: [2, 3]))
            c.stroke(p, with: .color(points.last! >= before ? T.up : T.down), lineWidth: 1.1)
        }
        .accessibilityHidden(true)
    }
}

/// Upright bars with labels, for a handful of values.
struct MiniBars: View {
    struct Bar { let label: String, value: Double, color: Color }
    let bars: [Bar], text: (Double) -> String
    var body: some View {
        Canvas { c, s in
            guard !bars.isEmpty else { return }
            let top = max(bars.map(\.value).max() ?? 0, 0), low = min(bars.map(\.value).min() ?? 0, 0), span = max(top - low, 1e-9)
            let h = s.height - 34, zero = 16 + h * CGFloat(top / span), step = s.width / CGFloat(bars.count), wide = min(step * 0.62, 54)
            for (i, b) in bars.enumerated() {
                let x = step * (CGFloat(i) + 0.5), tall = h * CGFloat(abs(b.value) / span), y = b.value >= 0 ? zero - tall : zero
                c.fill(Path(CGRect(x: x - wide / 2, y: y, width: wide, height: max(tall, 1))), with: .color(b.color))
                if step > 34 { c.draw(Text(text(b.value)).font(T.mono(9.5)).foregroundStyle(T.white), at: CGPoint(x: x, y: b.value >= 0 ? y - 7 : y + tall + 7)) }
                if step > 26 || i % 4 == 0 { c.draw(Text(b.label).font(T.mono(9.5)).foregroundStyle(T.dim), at: CGPoint(x: x, y: s.height - 6)) }
            }
        }
        .accessibilityElement().accessibilityLabel(bars.map { "\($0.label): \(text($0.value))" }.joined(separator: ", "))
    }
}

/// "1.2B" without a currency.
func amount(_ x: Double?) -> String { x == nil ? "–" : Fmt.money(x).replacingOccurrences(of: "$", with: "") }
/// Opens a web page, and only a web page.
@MainActor func browse(_ link: String) { if let u = URL(string: link), u.scheme == "https" || u.scheme == "http" { NSWorkspace.shared.open(u) } }
