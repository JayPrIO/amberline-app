import GroatCore
import SwiftUI

struct QuoteTable: View { @Environment(Desk.self) var d; let items: [Instrument]; var scroll = false
    var body: some View { GeometryReader { g in table(g.size.width) } }
    func table(_ width: CGFloat) -> some View { let wide = width > 500, flags = items.contains { !$0.flag.isEmpty }; return TimelineView(.periodic(from: .now, by: 5)) { t in let now = t.date.timeIntervalSince1970, today = Int(now) / 86400
        let pick = { (c: [Cell]) in c.enumerated().filter { ($0.offset != 0 || flags) && ($0.offset != 4 || wide) }.map(\.element) }, cols = [Col("", 32, left: true), Col("Ticker", 76, left: true), Col("Name", left: true), Col("Last", 80), Col("Change", 76), Col("%", 62), Col("Time", 60)].enumerated().filter { ($0.offset != 0 || flags) && ($0.offset != 4 || wide) }.map(\.element)
        DataTable(cols: cols, rows: items.map { i in
            guard let q = d.quotes[i.ticker] else { return Row(i.id, pick([Cell(i.flag), Cell(i.ticker, T.white), Cell(i.name), Cell("–", T.dim), Cell(""), Cell(""), Cell("")])) }
            let k = d.tick[i.ticker], hot = k.map { now - $0.at < 6 } ?? false, bg = hot ? (k!.dir > 0 ? Color(0x1E7A35) : Color(0x8A2622)) : q.chg >= 0 ? Color(0x0C2412) : Color(0x2C0D0D), n = abs(q.last) < 10 ? 4 : 2
            return Row(i.id, pick([Cell(i.flag), Cell(i.ticker, T.white), Cell(i.name.isEmpty ? q.name : i.name), Cell(Fmt.num(q.last, n), T.white, bg: bg), Cell((q.chg > 0 ? "+" : "") + Fmt.num(q.chg, n), T.sign(q.chg)), Cell(Fmt.pct(q.pct / 100, 2), T.sign(q.chg)), Cell(Int(q.ts) / 86400 == today ? Fmt.clock(Int(q.ts)) : Fmt.day(Int(q.ts)), T.dim)])) { d.open(i.ticker) } }, scroll: scroll) } } }

struct WorldMap: View { @Environment(Desk.self) var d; @Local private var at: CGPoint?
    var body: some View { GeometryReader { g in let k = min(g.size.width / 360, g.size.height / 142), ox = (g.size.width - 360 * k) / 2, oy = (g.size.height - 142 * k) / 2, P = { (x: Double, y: Double) in CGPoint(x: ox + (x + 180) * k, y: oy + (84 - y) * k) }
        let path = { (c: Markets.Country) in Path { p in for r in c.rings { for (i, q) in r.enumerated() { if i == 0 { p.move(to: P(q.0, q.1)) } else { p.addLine(to: P(q.0, q.1)) } }; p.closeSubpath() } } }
        let over = at.flatMap { a in Markets.world.first { $0.iso != "ATA" && path($0).contains(a) } }
        Canvas { c, s in for w in Markets.world where w.iso != "ATA" { let p = path(w); c.fill(p, with: .color(T.heat(d.world[w.iso]?.pct, 2))); c.stroke(p, with: .color(over?.iso == w.iso ? T.white : .black), lineWidth: over?.iso == w.iso ? 1 : 0.5) } }
            .overlay(alignment: .bottomLeading) { HStack(spacing: 8) { ForEach([("-2%", -2.0), ("0", 0), ("+2%", 2)], id: \.0) { n, v in HStack(spacing: 4) { Rectangle().fill(T.heat(v, 2)).frame(width: 9, height: 9); Text(n) } } }.font(T.mono(10)).foregroundStyle(T.dim).padding(8) }
            .overlay(alignment: .bottomTrailing) { Text(over.map { w in "\(w.name): \(d.world[w.iso].map { Fmt.pct($0.pct / 100, 2) } ?? "no data")" } ?? "Main index, latest session").font(T.mono(10.5)).foregroundStyle(over == nil ? T.dim : T.white).padding(8) }
            .onContinuousHover { if case .active(let p) = $0 { at = p } else { at = nil } } }.background(Color(0x070C10)).accessibilityElement().accessibilityLabel("World map of stock index moves") } }

struct Movers: View { @Environment(Desk.self) var d; let tickers: [String]
    var body: some View { let q = tickers.compactMap { t in d.quotes[t].map { (t, $0.pct) } }.sorted { abs($0.1) > abs($1.1) }, top = max(q.map { abs($0.1) }.max() ?? 1, 0.01)
        ScrollView { VStack(spacing: 3) { ForEach(q, id: \.0) { t, p in HStack(spacing: 8) { Text(t).foregroundStyle(T.white).frame(width: 80, alignment: .leading); Text(Fmt.pct(p / 100, 2)).foregroundStyle(T.sign(p)).frame(width: 64, alignment: .trailing); GeometryReader { g in Rectangle().fill(p > 0 ? T.upFill : T.downFill).frame(width: max(2, g.size.width * abs(p) / top)) }.frame(height: 9) }.font(T.mono(11.5)) } }.padding(10) } } }

struct BTCPanel: View { @Environment(Desk.self) var d
    var body: some View { Panel(title: "Bitcoin", sub: d.btcRange == "1D" && live != nil ? "last 24 hours, then 100 simulated paths" : "", actions: { Tabs(items: Desk.ranges.map { ($0.0, $0.0) }, sel: Binding { d.btcRange } set: { d.setRange($0) }) }) {
        if let c = d.btc[d.btcRange], c.count > 2 { VStack(spacing: 0) { Canvas { g, s in draw(g, s, c) }; if d.btcRange == "1D", let f = live { let e = f.paths.compactMap(\.last).sorted(), m = e[e.count / 2]; Caption("Forecast made \(Fmt.clock(Int(f.made))): middle path \(Fmt.num(m, 0)) (\(Fmt.pct(m / f.lastPrice - 1, 2))) by \(Fmt.clock(f.times.last!)). A model's guess, not a reliable prediction.").frame(maxWidth: .infinity, alignment: .leading) } } } else { Busy(d.problems["BTC chart"] ?? "Loading candles") } } }
    var live: Forecaster.Result? { d.prefs.forecast ? d.forecast.flatMap { Double($0.times.last ?? 0) > Date().timeIntervalSince1970 ? $0 : nil } : nil }
    static let rainbow = [0x9A5FC0, 0x5FA06A, 0xC06A4A, 0x5A88C8, 0xC0A54A, 0xB04A7A, 0x4AAAA6, 0x8AAA4A, 0xD0705A, 0x6A6AD0].map { Color(UInt32($0)) }
    func draw(_ c: GraphicsContext, _ s: CGSize, _ k: [Candle]) {
        let f = d.btcRange == "1D" ? live : nil, step = k[1].t - k[0].t; var h = k.map { (min($0.t + step, Int(Date().timeIntervalSince1970)), $0.c) }; if let q = d.quotes["BTCUSD"] { h.append((Int(q.ts), q.last)) }
        let r = CGRect(x: 0, y: 8, width: s.width - 62, height: s.height - 28), split = f == nil ? r.width : r.width * 0.6, t0 = h[0].0, t1 = f?.lastTime ?? h.last!.0, t2 = f?.times.last ?? t1; guard t1 > t0 else { return }
        let X = { (t: Int) -> CGFloat in t <= t1 ? split * CGFloat(t - t0) / CGFloat(t1 - t0) : split + (r.width - split) * CGFloat(t - t1) / CGFloat(max(t2 - t1, 1)) }; let V = h.map(\.1) + (f?.paths.flatMap { $0 } ?? []); var lo = V.min()!, hi = V.max()!; let m = (hi - lo) * 0.05 + 1; lo -= m; hi += m; let Y = { (v: Double) in r.maxY - (v - lo) / (hi - lo) * r.height }
        for v in PriceChart.ticks(lo, hi, Int(r.height / 36)) { c.stroke(Path { $0.move(to: .init(x: 0, y: Y(v))); $0.addLine(to: .init(x: r.maxX, y: Y(v))) }, with: .color(Color(0x161A1B))); c.draw(Text(Fmt.num(v, 0)).font(T.mono(10)).foregroundStyle(T.dim), at: .init(x: r.maxX + 5, y: Y(v)), anchor: .leading) }
        if let f { for (i, p) in f.paths.enumerated() { c.stroke(Path { q in q.move(to: .init(x: X(f.lastTime), y: Y(f.lastPrice))); for (t, v) in zip(f.times, p) { q.addLine(to: .init(x: X(t), y: Y(v))) } }, with: .color(Self.rainbow[i % 10].opacity(0.42)), lineWidth: 0.8) }; c.stroke(Path { $0.move(to: .init(x: split, y: 0)); $0.addLine(to: .init(x: split, y: r.maxY)) }, with: .color(T.dim.opacity(0.4)), style: .init(dash: [3, 3])) }
        if d.btcRange == "1D", let q = d.quotes["BTCUSD"] { let y = Y(q.last - q.chg); if y > r.minY, y < r.maxY { c.stroke(Path { $0.move(to: .init(x: 0, y: y)); $0.addLine(to: .init(x: split, y: y)) }, with: .color(T.amber.opacity(0.5)), style: .init(dash: [6, 4])) } }
        c.stroke(Path { p in for (i, a) in h.enumerated() { let z = CGPoint(x: X(a.0), y: Y(a.1)); if i == 0 { p.move(to: z) } else { p.addLine(to: z) } } }, with: .color(T.white), style: .init(lineWidth: 1.5, lineJoin: .round))
        let n = max(Int(split / 80), 1); for i in 0..<n { let t = t0 + (t1 - t0) * (2 * i + 1) / (2 * n); c.draw(Text(PriceChart.time(t, step, t1 - t0)).font(T.mono(10)).foregroundStyle(T.dim), at: .init(x: X(t), y: s.height - 8)) }; if let f { for t in [f.times[14], f.times[36]] { c.draw(Text(Fmt.clock(t)).font(T.mono(10)).foregroundStyle(T.amber), at: .init(x: X(t), y: s.height - 8)) } } } }

struct NewsPanel: View { @Environment(Desk.self) var d; @Environment(\.openURL) var go; @Local private var kind = "All"
    var body: some View { let S = d.stories.filter { s in kind == "All" || s.tags.contains { Markets.kind($0) == kind } }.prefix(120)
        Panel(title: "News and market impact", sub: "times in GMT", actions: { Tabs(items: ["All", "Equities", "Macro", "Commodities", "Crypto"].map { ($0, $0) }, sel: $kind) }) {
            DataTable(cols: [Col("Time", 56, left: true), Col("Source", 124, left: true), Col("Headline", left: true), Col("Moves", 138, left: true), Col("Related", 170, left: true)], rows: S.map { s in let q = s.tags.first.flatMap { d.quotes[$0] }
                return Row(s.id, [Cell(Int(s.ts) / 86400 == Int(Date().timeIntervalSince1970) / 86400 ? Fmt.clock(Int(s.ts)) : Fmt.day(Int(s.ts))), Cell(s.source), Cell(s.title, T.white), q.map { Cell("\(s.tags[0]) \(Fmt.pct($0.pct / 100, 2))", T.sign($0.chg)) } ?? Cell(""), Cell(s.tags.joined(separator: " "), T.blue)]) { if let u = URL(string: s.link), u.scheme == "https" || u.scheme == "http" { go(u) } } }, empty: d.problems["News"] ?? "Loading headlines") } } }

struct MarketsPage: View { @Environment(Desk.self) var d; @Local private var tab = "Map"
    var stocks: [Instrument] { d.prefs.stocks.map { s in Instrument(s, Screener.universe.first { $0.s == s }?.name ?? "", s, "") } }
    var body: some View { GeometryReader { g in let wide = g.size.width > 1080, top = CGFloat(Markets.indices.count + 1) * 21 + 31, mid = CGFloat(Markets.crypto.count + Markets.macro.count + 1) * 21 + 31
        ScrollView { VStack(spacing: 8) {
            if wide { let w = (g.size.width - 16) / 3
                HStack(spacing: 8) { idx.frame(width: w); stk.frame(width: w); map.frame(maxWidth: .infinity) }.frame(height: max(top, CGFloat(stocks.count + 1) * 21 + 31).clamped(200, 340)); HStack(spacing: 8) { mac.frame(width: w); BTCPanel().frame(maxWidth: .infinity) }.frame(height: mid)
                NewsPanel().frame(height: max(230, g.size.height - max(top, CGFloat(stocks.count + 1) * 21 + 31).clamped(200, 340) - mid - 16))
            } else { let w = (g.size.width - 8) / 2; HStack(spacing: 8) { idx.frame(width: w); stk.frame(width: w) }.frame(height: 310); HStack(spacing: 8) { mac.frame(width: w); map.frame(width: w) }.frame(height: mid); BTCPanel().frame(height: 300); NewsPanel().frame(height: 340) } } } } }
    var idx: some View { Panel("World indices") { QuoteTable(items: Markets.indices, scroll: true) } }
    var stk: some View { Panel(title: "Your stocks", sub: Keychain.get("finnhub") == nil ? "up to 15 min delayed" : "Finnhub", actions: { Button("Edit") { d.page = .settings }.buttonStyle(GroatButton()) }) { QuoteTable(items: stocks, scroll: true) } }
    var mac: some View { Panel("Crypto, rates, currencies, goods", sub: "crypto change since 00:00 GMT") { QuoteTable(items: Markets.crypto + Markets.macro, scroll: true) } }
    var map: some View { Panel(title: "Market moves", actions: { Tabs(items: ["Map", "Stocks", "Currencies", "Goods"].map { ($0, $0) }, sel: $tab) }) { switch tab { case "Stocks": Movers(tickers: Markets.indices.map(\.ticker).filter { $0 != "VIX" } + d.prefs.stocks); case "Currencies": Movers(tickers: ["DXY", "EURUSD", "USDJPY"] + Markets.crypto.map(\.ticker)); case "Goods": Movers(tickers: ["GC1", "SI1", "CL1"]); default: WorldMap() } } } }
extension Comparable { func clamped(_ a: Self, _ b: Self) -> Self { min(max(self, a), b) } }

struct ChartPage: View { @Environment(Desk.self) var d; @Environment(\.openURL) var go; @Local private var span = 504
    var body: some View { HStack(spacing: 8) {
        Panel(title: d.symbol, sub: d.chart?.name ?? "", actions: { Tabs(items: [(63, "3M"), (126, "6M"), (252, "1Y"), (504, "2Y")], sel: $span) }) {
            if let c = d.chart { let k = c.candles.map(\.c), a = TA.sma(k, 50), b = TA.sma(k, 200), l = c.candles.last!, p = c.candles.count > 1 ? c.candles[c.candles.count - 2].c : l.c
                VStack(alignment: .leading, spacing: 0) { HStack(spacing: 16) { Text(Fmt.price(l.c)).font(T.mono(22, .semibold)).foregroundStyle(T.white); Text("\(Fmt.pct(l.c / p - 1, 2)) on \(Fmt.date(l.t))").foregroundStyle(T.sign(l.c - p)); Text("50-day \(Fmt.price(a.last?.isFinite == true ? a.last : nil))").foregroundStyle(T.gold); Text("200-day \(Fmt.price(b.last?.isFinite == true ? b.last : nil))").foregroundStyle(T.blue); Spacer(); Button("Financials") { _ = d.command("\(d.symbol) FA") }.buttonStyle(GroatButton()); Button("Report") { _ = d.command("\(d.symbol) RPT") }.buttonStyle(GroatButton()) }.font(T.mono(12)).padding(10)
                    PriceChart(candles: c.candles, step: 86400, lines: [ChartLine(pts: pts(c.candles, a), color: T.gold), ChartLine(pts: pts(c.candles, b), color: T.blue)], show: min(span, c.candles.count)).id("\(d.symbol)\(span)")
                    Caption((c.rebuilt.isEmpty ? "" : "Rebuilt from hourly prices because Yahoo left them out: \(c.rebuilt.map(Fmt.date).joined(separator: ", ")). ") + "Today's candle keeps changing until the close. Drag to move, pinch or ⌘-scroll to zoom, double-click to reset.") } } else { Busy(d.failed["chart"] ?? "Loading \(d.symbol)") } }
        Panel("Headlines") { if d.chartNews.isEmpty { Caption(d.work["chart"] == nil ? "No headlines found." : "Loading…") } else { ScrollView { VStack(alignment: .leading, spacing: 0) { ForEach(d.chartNews) { s in Button { if let u = URL(string: s.link) { go(u) } } label: { VStack(alignment: .leading, spacing: 3) { Text(s.title).foregroundStyle(T.white).multilineTextAlignment(.leading); Text("\(s.source), \(Fmt.day(Int(s.ts)))").font(T.mono(10.5)).foregroundStyle(T.dim) }.font(T.mono(12)).padding(9).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain); Divider().overlay(T.line) } } } } }.frame(width: 270) }.onAppear { if d.chart == nil, d.work["chart"] == nil { d.open(d.symbol) } } }
    func pts(_ c: [Candle], _ v: [Double]) -> [(t: Int, v: Double)] { zip(c, v).filter { $1.isFinite }.map { ($0.t, $1) } } }
