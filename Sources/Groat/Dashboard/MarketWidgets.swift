import GroatCore
import SwiftUI

/// A list of tickers with live prices. Clicking one sends it to the widgets of the same colour.
struct PriceList: View {
    @Environment(Desk.self) var d
    let w: BoardWidget, tickers: [String]
    var body: some View {
        if tickers.isEmpty { Message("This list is empty. Add tickers in its settings.") } else {
            GeometryReader { g in
                let slot: Slot<[String: (before: Double, points: [Double])]> = d.library.slot(key)
                TimelineView(.periodic(from: .now, by: 6)) { time in
                    ScrollView { LazyVStack(spacing: 0) { ForEach(tickers, id: \.self) { row($0, g.size.width, slot.value?[$0], time.date.timeIntervalSince1970) } } }.scrollIndicators(.never)
                }
                .task(id: g.size.width > 290 ? key : "") {
                    guard g.size.width > 290 else { return }
                    while !Task.isCancelled {
                        await slot.refresh(300) { try await Yahoo.shared.sparks(tickers) }
                        try? await Task.sleep(for: .seconds(slot.error == nil ? 300 : 30))
                    }
                }
            }
        }
    }
    var key: String { "sparks:" + tickers.sorted().joined(separator: ",") }

    /// Lists whose codes mean little to most people show names when there is only room for one.
    var plain: Bool { [.indices, .commodities, .coins].contains(w.kind) }

    func row(_ t: String, _ width: CGFloat, _ s: (before: Double, points: [Double])?, _ now: Double) -> some View {
        let q = d.quotes[t], k = d.tick[t], hot = k.map { now - $0.at < 6 } ?? false, on = w.link.map { d.boards.board.ticker($0) == t } ?? false
        let name = Markets.titles[t] ?? q?.name ?? "", both = width > 420, flash: Color = hot ? (k!.dir > 0 ? Color(0x1E7A35) : Color(0x8A2622)) : .clear
        return PriceRow(on: on) { d.choose(t, from: w) } content: {
            HStack(spacing: 7) {
                if both { Text(t).foregroundStyle(T.white).fontWeight(.semibold).frame(width: 78, alignment: .leading) }
                Text(both || (plain && !name.isEmpty) ? name : t).foregroundStyle(both ? T.amber : T.white).fontWeight(both ? .regular : .semibold).frame(maxWidth: .infinity, alignment: .leading)
                if width > (plain ? 340 : 290) { Group { if let s { Spark(points: s.points, before: s.before) } else { Color.clear } }.frame(width: 50, height: 17) }
                Text(q.map { Fmt.price($0.last) } ?? "–").foregroundStyle(T.white).padding(.horizontal, 3).background(flash).fixedSize()
                    .frame(width: width > 240 ? 76 : nil, alignment: .trailing)
                Text(q.map { Fmt.pct($0.pct / 100, 2) } ?? "").foregroundStyle(T.sign(q?.pct)).frame(width: 54, alignment: .trailing)
            }
        }
        .contextMenu {
            Button("Open chart") { d.open(t) }
            Button("Set a price alert…") { d.alertFor = t }
            if w.kind != .indices { Button("Remove from this list") { d.boards.change(w) { $0.tickers = tickers.filter { $0 != t } } } }
        }
    }
}
struct PriceRow<C: View>: View {
    let on: Bool, tap: () -> Void, content: C
    @Local private var hover = false
    init(on: Bool, tap: @escaping () -> Void, @ViewBuilder content: () -> C) { self.on = on; self.tap = tap; self.content = content() }
    var body: some View {
        Button(action: tap) {
            content.font(T.mono(11.5)).monospacedDigit().lineLimit(1).padding(.horizontal, 8).frame(height: 23)
                .background(on ? Color(0x33260F) : hover ? Color(0x1F1B12) : .clear)
                .overlay(alignment: .bottom) { Rectangle().fill(Color(0x181C1D)).frame(height: 1) }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }.accessibilityElement(children: .combine).accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct CompareWidget: View {
    @Environment(Desk.self) var d
    let w: BoardWidget
    static let colors = [T.gold, T.blue, Color(0x8FD68C), Color(0xE58AC0), Color(0xB08CF0), Color(0xF0736C), Color(0x4FC7C0), T.white]
    static let spans: [(String, Int)] = [("1M", 30), ("6M", 182), ("1Y", 365), ("5Y", 1826), ("10Y", 3652)]
    var body: some View {
        let list = Array((w.choices.tickers ?? w.kind.starters).prefix(8)), range = w.choices.range ?? "1Y"
        Loaded("compare:" + list.joined(separator: ","), every: 1800) { () async throws -> [(ticker: String, candles: [Candle])] in
            let r = await d.library.histories(list)
            guard !r.isEmpty else { throw FeedError("No prices arrived") }
            return r
        } content: { data in
            let lines = series(data, Self.spans.first { $0.0 == range }?.1 ?? 365)
            GeometryReader { g in
                VStack(alignment: .leading, spacing: 0) {
                    HStack { Spacer(minLength: 0); Tabs(items: Self.spans.map { ($0.0, $0.0) }, sel: Binding { range } set: { r in d.boards.change(w) { $0.range = r } }) }.padding(.horizontal, 8).padding(.vertical, 5)
                    CurveChart(series: lines, fmt: { Fmt.pct($0, 0) }).padding(.leading, 6)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 118), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 2) {
                        ForEach(lines, id: \.name) { s in
                            HStack(spacing: 5) { Rectangle().fill(s.color).frame(width: 8, height: 8); Text(s.name).foregroundStyle(T.white); Text(Fmt.pct(s.pts.last?.v)).foregroundStyle(T.sign(s.pts.last?.v)) }.font(T.mono(11)).lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 9).padding(.vertical, 6)
                }
            }
        }
    }
    /// Every line starts at zero on the same day: the first one they all traded.
    func series(_ data: [(ticker: String, candles: [Candle])], _ days: Int) -> [(name: String, color: Color, pts: [(t: Int, v: Double)])] {
        let start = max(Int(Date().timeIntervalSince1970) - days * 86400, data.compactMap { $0.candles.first?.t }.max() ?? 0)
        return data.enumerated().compactMap { i, x in
            let c = x.candles.filter { $0.t >= start }
            guard let a = c.first?.c, a > 0, c.count > 1 else { return nil }
            return (x.ticker, Self.colors[i % Self.colors.count], c.map { ($0.t, $0.c / a - 1) })
        }
    }
}

struct CorrelationWidget: View {
    @Environment(Desk.self) var d
    let w: BoardWidget
    var body: some View {
        let list = Array((w.choices.tickers ?? w.kind.starters).prefix(10))
        Loaded("correlation:" + list.joined(separator: ","), every: 1800) { () async throws -> (names: [String], grid: [[Double?]]) in
            let data = await d.library.histories(list), from = Int(Date().timeIntervalSince1970) - 366 * 86400
            guard data.count > 1 else { throw FeedError("Needs at least two tickers with prices") }
            let year = data.map { $0.candles.filter { $0.t >= from } }
            return (data.map(\.ticker), year.map { a in year.map { Study.correlation(a, $0) } })
        } content: { m in
            GeometryReader { g in
                VStack(alignment: .leading, spacing: 0) {
                    ScrollView {
                        DataTable(cols: [Col("", 70, left: true)] + m.names.map { Col(String($0.prefix(7)), max((g.size.width - 70) / CGFloat(m.names.count), 40)) }, rows: m.names.enumerated().map { i, n in
                            Row(n, [Cell(n, T.white, bold: true)] + m.grid[i].enumerated().map { j, v in Cell(i == j ? "" : Fmt.num(v), T.white, bg: i == j ? Color(0x15191A) : v.map { T.heat($0, 1) }) })
                        }, scroll: false, height: max(21, min(34, (g.size.height - 60) / CGFloat(m.names.count))))
                    }
                    if g.size.height > 170 { Caption("Daily moves over one year. 1: always together. 0: unrelated. -1: opposite.") }
                }
            }
        }
    }
}

struct MoversWidget: View {
    @Environment(Desk.self) var d
    let w: BoardWidget
    var body: some View {
        let side = w.choices.side ?? "up", size = w.choices.sort, pool = d.rows.filter { size == "sp" ? $0.sp : size == "all" || ($0.cap ?? 0) >= 2e9 }
        let rows = pool.sorted { a, b in side == "up" ? a.chg > b.chg : side == "down" ? a.chg < b.chg : (a.rv ?? 0) > (b.rv ?? 0) }.prefix(40)
        GeometryReader { g in
            VStack(spacing: 0) {
                HStack {
                    Tabs(items: [("up", "Up"), ("down", "Down"), ("volume", "Volume")], sel: Binding { side } set: { v in d.boards.change(w) { $0.side = v } })
                    Spacer(minLength: 4)
                    if g.size.width > 330, d.rowsAt > 0 { Text("\(Fmt.clock(Int(d.rowsAt))) GMT").font(T.mono(10.5)).foregroundStyle(T.dim) }
                }
                .padding(.horizontal, 8).padding(.vertical, 5)
                if d.rows.isEmpty { Busy(d.failed["screener"] ?? "Getting prices") } else {
                    DataTable.fit(g.size.width, [(Col("Ticker", 64, left: true), 0), (Col("Name", left: true), 300), (Col("Price", 74), 230), (Col("Today", 74), 0), (Col("Volume", 62), 380)], rows.map { r in
                        Row(r.s, [Cell(r.s, T.white, bold: true), Cell(r.name), Cell(Fmt.num(r.price), T.white), Cell(Fmt.pct(r.chg, 2), T.sign(r.chg)), Cell(r.rv.map { Fmt.num($0, 1) + "x" } ?? "–")]) { d.choose(r.s, from: w) }
                    })
                }
            }
        }
    }
}

struct SectorsWidget: View {
    @Environment(Desk.self) var d
    let w: BoardWidget
    var body: some View {
        let rows = w.kind.starters.compactMap { t in d.quotes[t].map { (t, $0.pct) } }.sorted { $0.1 > $1.1 }, top = max(rows.map { abs($0.1) }.max() ?? 1, 0.2)
        if rows.isEmpty { Busy("Getting prices") } else {
            GeometryReader { g in
                let tall = max(20, min(30, g.size.height / CGFloat(rows.count)))
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(rows, id: \.0) { t, p in
                            PriceRow(on: false) { d.choose(t, from: w) } content: {
                                HStack(spacing: 8) {
                                    Text(g.size.width > 230 ? Markets.titles[t] ?? t : t).foregroundStyle(T.white).frame(width: g.size.width > 230 ? 126 : 42, alignment: .leading)
                                    DivergingBar(share: p / top)
                                    Text(Fmt.pct(p / 100, 2)).foregroundStyle(T.sign(p)).frame(width: 56, alignment: .trailing)
                                }
                            }
                            .frame(height: tall)
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
    }
}
/// A bar that grows left for falls and right for gains.
struct DivergingBar: View {
    let share: Double
    var body: some View {
        GeometryReader { g in
            let half = g.size.width / 2, wide = max(half * abs(share), 1)
            Rectangle().fill(share >= 0 ? T.upFill : T.downFill).frame(width: wide, height: 9).offset(x: share >= 0 ? half : half - wide).frame(maxHeight: .infinity)
            Rectangle().fill(T.line).frame(width: 1).offset(x: half)
        }
        .accessibilityHidden(true)
    }
}

struct HeatmapWidget: View {
    @Environment(Desk.self) var d
    let w: BoardWidget
    var body: some View {
        let rows = d.rows.filter { $0.sp && ($0.cap ?? 0) > 0 }
        if rows.isEmpty { Busy(d.failed["screener"] ?? "Getting prices") } else { Treemap(rows: rows) { d.choose($0, from: w) } }
    }
}

struct CurrenciesWidget: View {
    @Environment(Desk.self) var d
    let w: BoardWidget
    var body: some View {
        let known = Markets.majors.compactMap { m in d.quotes[m.ticker].flatMap { q in q.last > 0 && q.last - q.chg > 0 ? (m.code, m.usd(q.last), m.usd(q.last - q.chg)) : nil } }
        let all = [("USD", 1.0, 1.0)] + known
        if known.isEmpty { Busy("Getting rates") } else {
            GeometryReader { g in
                let shown = Array(all.prefix(max(3, Int((g.size.width - 50) / 62))))
                VStack(alignment: .leading, spacing: 0) {
                    ScrollView {
                        DataTable(cols: [Col("1 of", 50, left: true)] + shown.map { Col($0.0) }, rows: all.map { a in
                            Row(a.0, [Cell(a.0, T.white, bold: true)] + shown.map { b in
                                if a.0 == b.0 { return Cell("", bg: Color(0x15191A)) }
                                let now = a.1 / b.1, was = a.2 / b.2
                                return Cell(Fmt.num(now, now >= 20 ? 2 : 4), T.white, bg: T.heat(now / was - 1, 0.01))
                            })
                        }, scroll: false, height: max(21, min(30, (g.size.height - 52) / CGFloat(all.count))))
                    }
                    if g.size.height > 200 { Caption("Green: the currency on the left rose today against the one on top.") }
                }
            }
        }
    }
}

struct YieldsWidget: View {
    typealias Curves = (now: Economy.Curve, month: Economy.Curve?, year: Economy.Curve?)
    var body: some View {
        Loaded("yields", every: 3600) { try await Economy.yields() } content: { c in
            GeometryReader { g in
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 14) {
                        key("\(Fmt.day(Day.time(c.now.day)))", T.gold)
                        if let m = c.month { key(Fmt.day(Day.time(m.day)), T.blue) }
                        if let y = c.year { key(Fmt.month(Day.time(y.day)), T.dim) }
                        Spacer(minLength: 0)
                        if let s = spread(c.now) { Text("10Y less 2Y \(s > 0 ? "+" : "")\(Fmt.num(s))").foregroundStyle(T.sign(s)) }
                    }
                    .font(T.mono(11)).lineLimit(1).padding(.horizontal, 10).padding(.top, 8)
                    YieldChart(lines: [(c.year, T.dim), (c.month, T.blue), (c.now, T.gold)].compactMap { x, k in x.map { ($0, k) } }, rates: g.size.height > 190)
                }
            }
        }
    }
    func key(_ s: String, _ c: Color) -> some View { HStack(spacing: 4) { Rectangle().fill(c).frame(width: 8, height: 2); Text(s).foregroundStyle(c) } }
    func spread(_ c: Economy.Curve) -> Double? { let r = Dictionary(c.points.map { ($0.label, $0.rate) }) { a, _ in a }; return r["10Y"].flatMap { a in r["2Y"].map { a - $0 } } }
}
struct YieldChart: View {
    let lines: [(curve: Economy.Curve, color: Color)], rates: Bool
    var body: some View {
        Canvas { c, s in
            let all = lines.flatMap { $0.curve.points.map(\.rate) }
            guard let a = all.min(), let b = all.max(), let base = lines.last?.curve.points, base.count > 1 else { return }
            let pad = max((b - a) * 0.12, 0.05), lo = a - pad, hi = b + pad, area = CGRect(x: 18, y: 8, width: s.width - 78, height: s.height - (rates ? 42 : 28))
            let place = Dictionary(base.enumerated().map { ($1.label, area.minX + area.width * CGFloat($0) / CGFloat(base.count - 1)) }) { a, _ in a }
            func y(_ v: Double) -> CGFloat { area.maxY - CGFloat((v - lo) / (hi - lo)) * area.height }
            for v in PriceChart.ticks(lo, hi, max(Int(area.height / 36), 1)) {
                c.stroke(Path { $0.move(to: CGPoint(x: 0, y: y(v))); $0.addLine(to: CGPoint(x: area.maxX, y: y(v))) }, with: .color(Color(0x161A1B)))
                c.draw(Text(Fmt.num(v) + "%").font(T.mono(10)).foregroundStyle(T.dim), at: CGPoint(x: area.maxX + 6, y: y(v)), anchor: .leading)
            }
            for (i, p) in base.enumerated() where area.width > 330 || i % 2 == 0 {
                let x = place[p.label]!
                c.draw(Text(p.label).font(T.mono(10)).foregroundStyle(T.dim), at: CGPoint(x: x, y: s.height - (rates ? 22 : 8)))
                if rates { c.draw(Text(Fmt.num(p.rate)).font(T.mono(10)).foregroundStyle(T.white), at: CGPoint(x: x, y: s.height - 8)) }
            }
            for l in lines {
                var p = Path()
                for q in l.curve.points { if let x = place[q.label] { let at = CGPoint(x: x, y: y(q.rate)); if p.isEmpty { p.move(to: at) } else { p.addLine(to: at) } } }
                c.stroke(p, with: .color(l.color), style: .init(lineWidth: l.curve.day == lines.last?.curve.day ? 2 : 1.2, lineJoin: .round))
            }
        }
        .accessibilityElement().accessibilityLabel("US Treasury yield curve")
    }
}

struct EconomyWidget: View {
    let w: BoardWidget
    var body: some View {
        Loaded("economy", every: 7200) { try await Economy.week() } content: { all in
            GeometryReader { g in
                let least = Int(w.choices.sort ?? "") ?? 0, now = Date().timeIntervalSince1970
                let rows = all.filter { $0.weight >= least && (w.choices.side == nil || $0.place == w.choices.side) }, next = rows.first { $0.t >= now }
                VStack(spacing: 0) {
                    DataTable.fit(g.size.width, [(Col("GMT", 104, left: true), 0), (Col("", 40, left: true), 0), (Col("", 20), 0), (Col("Release", left: true), 0), (Col("Expected", 70), 380), (Col("Before", 66), 460)], rows.map { e in
                        let past = e.t < now
                        return Row(e.id, [Cell(Fmt.stamp(Int(e.t)), past ? T.dim : T.amber), Cell(e.place, T.dim), Cell(["", "·", "●", "●"][e.weight], e.weight == 3 ? T.down : T.gold), Cell(e.title, past ? T.dim : T.white), Cell(e.expected), Cell(e.before, T.dim)], on: e.id == next?.id)
                    }, empty: "Nothing this week that matches.", focus: next?.id)
                }
            }
        }
    }
}

struct ResultsWidget: View {
    @Environment(Desk.self) var d
    let w: BoardWidget
    var body: some View {
        Loaded("results", every: 21600) { try await Economy.reports() } content: { all in
            let least = (Double(w.choices.sort ?? "") ?? 2) * 1e9, rows = all.filter { $0.cap >= least }
            GeometryReader { g in
                DataTable.fit(g.size.width, [(Col("Day", 58, left: true), 0), (Col("Ticker", 62, left: true), 0), (Col("Name", left: true), 300), (Col("When", 92, left: true), 430), (Col("EPS est", 64), 240), (Col("Value", 66), 370)], rows.map { r in
                    Row(r.id, [Cell(Fmt.day(Day.time(r.day))), Cell(r.ticker, T.white, bold: true), Cell(r.name), Cell(r.when, T.dim), Cell(r.expected.isEmpty ? "–" : r.expected), Cell(amount(r.cap))]) { d.choose(r.ticker, from: w) }
                }, empty: "No company of this size reports in the next five trading days.")
            }
        }
    }
}

struct ListingsWidget: View {
    var body: some View {
        Loaded("listings", every: 21600) { try await Economy.listings() } content: { rows in
            GeometryReader { g in
                DataTable.fit(g.size.width, [(Col("Date", 84, left: true), 0), (Col("Ticker", 62, left: true), 330), (Col("Company", left: true), 0), (Col("Price", 90), 290), (Col("Raising", 76), 440)], rows.map { r in
                    Row(r.id, [Cell(r.date), Cell(r.ticker, T.white), Cell(r.name, T.white), Cell(r.price), Cell(amount(Double(r.size.filter(\.isNumber))))])
                }, empty: "No listings this month.")
            }
        }
    }
}
