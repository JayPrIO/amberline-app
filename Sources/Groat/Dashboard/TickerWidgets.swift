import GroatCore
import SwiftUI

struct QuoteWidget: View {
    @Environment(Desk.self) var d
    let t: String
    var body: some View {
        GeometryReader { g in
            if let q = d.quote(t) {
                let x = d.details[t] ?? q, tall = g.size.height
                VStack(alignment: .leading, spacing: 9) {
                    top(q, x, g.size.width)
                    if tall > 118, let a = x.low, let b = x.high, b > a { Span(name: "Today", low: min(a, q.last), high: max(b, q.last), now: q.last) { Fmt.price($0) } }
                    if tall > 150, let a = x.low52, let b = x.high52, b > a { Span(name: "52 weeks", low: min(a, q.last), high: max(b, q.last), now: q.last) { Fmt.price($0) } }
                    if tall > 185 { ScrollView { Facts(items: facts(x)) }.scrollIndicators(.never) }
                }
                .padding(.top, 8)
            } else { Busy("Getting the price of \(t)") }
        }
    }
    func top(_ q: Quote, _ x: Quote, _ width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if width > 170 { Text(x.name.isEmpty ? q.name : x.name).font(T.mono(11)).foregroundStyle(T.dim).lineLimit(1) }
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Text(Fmt.price(q.last)).font(T.mono(24, .semibold)).foregroundStyle(T.white)
                Text("\(q.chg > 0 ? "+" : "")\(Fmt.num(q.chg, abs(q.last) < 10 ? 4 : 2))  \(Fmt.pct(q.pct / 100, 2))").font(T.mono(12.5, .semibold)).foregroundStyle(T.sign(q.chg))
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            if let l = x.later { Text("\(x.early == true ? "Before the open" : "After hours") \(Fmt.price(l)) \(x.laterPct.map { Fmt.pct($0 / 100, 2) } ?? "")").font(T.mono(10.5)).foregroundStyle(T.amber).lineLimit(1) }
        }
        .padding(.horizontal, 10).accessibilityElement(children: .combine)
    }
    func facts(_ q: Quote) -> [Facts.Fact] {
        var f: [Facts.Fact] = []
        func add(_ n: String, _ v: Double?, _ s: (Double) -> String) { if let v { f.append(.init(name: n, value: s(v))) } }
        let price = { (v: Double) in Fmt.price(v) }
        add("Open", q.open, price)
        add("Previous close", q.before, price)
        if let b = q.bid, let a = q.ask { f.append(.init(name: "Bid / ask", value: "\(Fmt.price(b)) / \(Fmt.price(a))")) }
        add("Volume", q.volume.flatMap { $0 > 0 ? $0 : nil }) { amount($0) }
        add("Usual volume", q.avgVolume.flatMap { $0 > 0 ? $0 : nil }) { amount($0) }
        add("Market value", q.cap) { Fmt.money($0, q.currency) }
        add("P/E", q.pe) { Fmt.num($0, 1) }
        add("50-day average", q.d50, price)
        add("200-day average", q.d200, price)
        if let h = q.high52, h > 0 { f.append(.init(name: "From its high", value: Fmt.pct(q.last / h - 1))) }
        f.append(.init(name: q.delay > 0 ? "\(q.delay) min delayed" : "Updated", value: Int(q.ts) / 86400 == Int(Date().timeIntervalSince1970) / 86400 ? Fmt.clock(Int(q.ts)) + " GMT" : Fmt.day(Int(q.ts)), color: T.dim))
        return f
    }
}

struct ChartWidget: View {
    @Environment(Desk.self) var d
    let w: BoardWidget, t: String
    static let ranges = ["1D", "5D", "1M", "6M", "1Y", "5Y", "Max"]
    var range: String { w.choices.range ?? "6M" }
    var intraday: Bool { ["1D", "5D", "1M"].contains(range) }
    var step: Int { range == "1D" ? 300 : range == "5D" ? 900 : range == "1M" ? 3600 : range == "Max" ? 30 * 86400 : 86400 }

    var body: some View {
        GeometryReader { g in
            VStack(spacing: 0) {
                bar(g.size.width)
                Loaded("chart:\(t):\(range)", every: range == "1D" ? 60 : intraday ? 300 : 1800) { try await load() } content: { chart($0, g.size) }
            }
        }
    }
    func bar(_ width: CGFloat) -> some View {
        HStack(spacing: 8) {
            if width > 420, let q = d.quote(t) {
                Text(Fmt.price(q.last)).font(T.mono(13, .semibold)).foregroundStyle(T.white)
                Text(Fmt.pct(q.pct / 100, 2)).font(T.mono(12)).foregroundStyle(T.sign(q.pct))
                if width > 640 { Text(d.details[t]?.name ?? q.name).font(T.mono(11)).foregroundStyle(T.dim) }
            }
            Spacer(minLength: 0)
            if width > 300 {
                Tabs(items: Self.ranges.map { ($0, $0) }, sel: Binding { range } set: { r in d.boards.change(w) { $0.range = r } })
            } else {
                Menu(range) { ForEach(Self.ranges, id: \.self) { r in Button(r) { d.boards.change(w) { $0.range = r } } } }.menuStyle(.button).buttonStyle(GroatButton()).fixedSize()
            }
        }
        .lineLimit(1).padding(.horizontal, 8).padding(.vertical, 5)
    }

    func load() async throws -> [Candle] {
        let f = Markets.feed(t), coin = Markets.asset(t) == .crypto, y = Yahoo.shared
        switch range {
        case "1D":
            let c = try await y.chart(f, range: coin ? "2d" : "1d", interval: "5m").candles, day = Int(Date().timeIntervalSince1970) - 86400
            return coin ? c.filter { $0.t >= day } : c
        case "5D": return try await y.chart(f, range: "5d", interval: "15m").candles
        case "1M": return try await y.chart(f, range: "1mo", interval: "1h").candles
        case "Max": return try await y.chart(f, range: "max", interval: "1mo").candles
        default: return try await d.library.history(t)
        }
    }
    var show: Int {
        let year = Markets.asset(t) == .crypto ? 365 : 252
        return range == "6M" ? year / 2 : range == "1Y" ? year : range == "5Y" ? year * 5 : 100_000
    }
    /// The last candle, brought up to the live price.
    func live(_ c: [Candle]) -> [Candle] {
        guard let q = d.quotes[t], var l = c.last, q.last > 0 else { return c }
        let now = Int(q.ts), same = step >= 86400 ? now / 86400 == l.t / 86400 : now >= l.t && now < l.t + 2 * step
        guard same, abs(q.last / l.c - 1) < 0.2 else { return c }
        l.c = q.last
        l.h = max(l.h, q.last)
        l.l = min(l.l, q.last)
        return c.dropLast() + [l]
    }
    func points(_ c: [Candle], _ v: [Double]) -> [(t: Int, v: Double)] { zip(c, v).filter { $1.isFinite }.map { ($0.t, $1) } }

    func chart(_ raw: [Candle], _ size: CGSize) -> some View {
        let c = live(raw), k = c.map(\.c), colors = [10: Color(0xE58AC0), 20: Color(0x8FD68C), 50: T.gold, 100: Color(0xB08CF0), 200: T.blue]
        var lines: [ChartLine] = [], bars: [Bars] = [], unit = "", zero = false, text: ((Double) -> String)?
        if step == 86400 {
            for n in w.choices.averages ?? [50, 200] where k.count > n { lines.append(ChartLine(pts: points(c, TA.sma(k, n)), color: colors[n] ?? T.amber, width: 1.2)) }
        }
        let lower = size.height > 190 ? w.choices.lower ?? "Volume" : "None"
        if lower == "Volume", c.contains(where: { $0.v > 0 }) {
            bars = c.map { Bars(t: $0.t, v: $0.v, color: ($0.c >= $0.o ? T.upFill : T.downFill).opacity(0.7)) }
            zero = true
            text = { amount($0) }
        } else if lower == "RSI" {
            lines.append(ChartLine(pts: points(c, TA.rsi(k, 14)), color: Color(0xB08CF0), width: 1.2, pane: 1))
            text = { Fmt.num($0, 0) }
        } else if lower == "MACD" {
            let m = Study.macd(k)
            bars = points(c, m.gap).map { Bars(t: $0.t, v: $0.v, color: ($0.v >= 0 ? T.upFill : T.downFill).opacity(0.7)) }
            lines.append(ChartLine(pts: points(c, m.line), color: T.gold, width: 1.1, pane: 1))
            lines.append(ChartLine(pts: points(c, m.signal), color: T.blue, width: 1.1, pane: 1))
            unit = ""
        }
        let alerts = d.alertLevels(t)
        var chart = PriceChart(candles: c, step: step, lines: lines, levels: alerts, bars: bars, show: min(show, c.count), pad: intraday ? 2 : 4, barUnit: unit)
        chart.plain = w.choices.style == "line"
        chart.fromZero = zero
        chart.lowerText = text
        return chart
    }
}

struct AboutWidget: View {
    @Environment(Desk.self) var d
    let t: String
    var body: some View {
        Loaded("about:" + t, every: 3600) { try await d.library.security(t) } content: { s in
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.name).font(T.mono(13.5, .semibold)).foregroundStyle(T.white)
                        Text([s.sector, s.industry].filter { !$0.isEmpty }.joined(separator: " · ")).font(T.mono(11)).foregroundStyle(T.gold)
                    }
                    .padding(.horizontal, 10)
                    Facts(items: facts(s))
                    if !s.summary.isEmpty { Text(s.summary).font(T.mono(11.5)).foregroundStyle(Color(0xCFC6B8)).lineSpacing(2).textSelection(.enabled).padding(.horizontal, 10) }
                    if s.site.hasPrefix("http") { Button(s.site.replacingOccurrences(of: "https://", with: "")) { browse(s.site) }.buttonStyle(.plain).font(T.mono(11.5)).foregroundStyle(T.blue).padding(.horizontal, 10) }
                }
                .padding(.vertical, 9)
            }
            .scrollIndicators(.never)
        }
    }
    func facts(_ s: Security) -> [Facts.Fact] {
        var f: [Facts.Fact] = []
        func add(_ n: String, _ v: String?) { if let v, v != "–", !v.isEmpty { f.append(.init(name: n, value: v)) } }
        let n = s.numbers
        add("Exchange", s.exchange)
        add("Country", s.country)
        add("Employees", s.staff.map { Fmt.num(Double($0), 0) })
        add("Market value", n["cap"].map { Fmt.money($0, s.currency) })
        add("Fund size", s.isFund ? s.assets.map { Fmt.money($0, s.currency) } : nil)
        add("Yearly fee", s.isFund ? s.fee.map { Fmt.share($0, 2) } : nil)
        add("P/E", n["pe"].map { Fmt.num($0, 1) })
        add("P/E, next year", n["forwardPE"].map { Fmt.num($0, 1) })
        add("EV / sales", n["evSales"].map { Fmt.num($0, 1) })
        add("EV / EBITDA", n["evEbitda"].map { Fmt.num($0, 1) })
        add("Price / book", n["pb"].map { Fmt.num($0, 1) })
        add("Gross margin", n["grossMargin"].flatMap { $0 > 0 ? Fmt.share($0) : nil })
        add("Operating margin", n["operatingMargin"].flatMap { $0 != 0 ? Fmt.share($0) : nil })
        add("Return on equity", n["roe"].map { Fmt.share($0) })
        add("Sales growth", n["growth"].map { Fmt.pct($0) })
        add("Dividend yield", n["yield"].flatMap { $0 > 0 ? Fmt.share($0, 2) : nil })
        add("Beta", n["beta"].map { Fmt.num($0) })
        add("Shorted", n["short"].map { Fmt.share($0) })
        add("Coins in use", n["supply"].flatMap { $0 > 0 ? amount($0) : nil })
        add("Most there can be", n["maxSupply"].flatMap { $0 > 0 ? amount($0) : nil })
        return f
    }
}

struct NewsWidget: View {
    @Environment(Desk.self) var d
    let w: BoardWidget, t: String
    var body: some View {
        if let topic = w.choices.topic {
            list(d.stories.filter { s in topic == "All" || s.tags.contains { Markets.kind($0) == topic } }, empty: d.problems["News"] ?? "No headlines right now.")
        } else {
            Loaded("news:" + t, every: 180) { try await Yahoo.shared.headlines(Markets.feed(t), 20) } content: { own in
                let more = d.stories.filter { s in s.tags.contains(t) && !own.contains { $0.title == s.title } }
                list((own + more).sorted { $0.ts > $1.ts }, empty: "No headlines for \(t).")
            }
        }
    }
    func list(_ stories: [Story], empty: String) -> some View {
        GeometryReader { g in
            if stories.isEmpty { Message(empty) } else {
                ScrollView { LazyVStack(spacing: 0) { ForEach(stories.prefix(80)) { Headline(s: $0, wide: g.size.width > 620) } } }.scrollIndicators(.never)
            }
        }
    }
    struct Headline: View {
        let s: Story, wide: Bool
        @Local private var hover = false
        var when: String { Int(s.ts) / 86400 == Int(Date().timeIntervalSince1970) / 86400 ? Fmt.clock(Int(s.ts)) : Fmt.day(Int(s.ts)) }
        var body: some View {
            Button { browse(s.link) } label: {
                Group {
                    if wide {
                        HStack(spacing: 10) {
                            Text(when).foregroundStyle(T.amber).frame(width: 46, alignment: .leading)
                            Text(s.title).foregroundStyle(T.white).lineLimit(1)
                            Spacer(minLength: 6)
                            Text(s.source).foregroundStyle(T.dim).lineLimit(1).frame(width: 100, alignment: .trailing)
                        }
                        .frame(height: 22)
                    } else {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.title).foregroundStyle(T.white).lineLimit(2).multilineTextAlignment(.leading)
                            Text("\(when) · \(s.source)").font(T.mono(10)).foregroundStyle(T.dim).lineLimit(1)
                        }
                        .padding(.vertical, 5)
                    }
                }
                .font(T.mono(11.5)).padding(.horizontal, 9).frame(maxWidth: .infinity, alignment: .leading)
                .background(hover ? Color(0x1F1B12) : .clear).overlay(alignment: .bottom) { Rectangle().fill(Color(0x181C1D)).frame(height: 1) }.contentShape(Rectangle())
            }
            .buttonStyle(.plain).onHover { hover = $0 }.help(s.title)
        }
    }
}

struct FinancialsWidget: View {
    let t: String
    var body: some View {
        Loaded("financials:" + t, every: 43200) { () async throws -> [Year] in
            let y = Research.ratios(try await Yahoo.shared.annual(Markets.feed(t)))
            guard !y.isEmpty else { throw FeedError("Yahoo has no yearly figures for \(t)") }
            return y
        } content: { years in
            GeometryReader { g in
                let show = Array(years.suffix(max(2, min(5, Int((g.size.width - 120) / 72)))))
                VStack(spacing: 0) {
                    if g.size.height > 300 { bars(show).frame(height: min(g.size.height - 250, 130)).padding(.horizontal, 8).padding(.top, 6) }
                    DataTable(cols: [Col(show.last?.currency.map { "In \($0)" } ?? "Year to", 118, left: true)] + show.map { Col(String($0.end.prefix(7))) }, rows: rows(show))
                }
            }
        }
    }
    func bars(_ y: [Year]) -> some View {
        MiniBars(bars: y.flatMap { [MiniBars.Bar(label: "Sales \(String($0.end.prefix(4)))", value: $0.v["revenue"] ?? 0, color: T.gold.opacity(0.85)), MiniBars.Bar(label: "Profit", value: $0.v["net"] ?? 0, color: ($0.v["net"] ?? 0) >= 0 ? T.upFill : T.downFill)] }, text: { amount($0) })
    }
    func rows(_ y: [Year]) -> [Row] {
        func row(_ name: String, _ key: String, signed: Bool = false, _ f: (Double?) -> String) -> Row {
            Row(key, [Cell(name, T.white)] + y.map { x in Cell(f(x.v[key]), signed || (x.v[key] ?? 0) < 0 ? T.sign(x.v[key]) : T.amber) })
        }
        return [row("Sales", "revenue") { amount($0) }, row("Growth", "growth", signed: true) { Fmt.pct($0) }, row("Gross margin", "gross_m") { Fmt.share($0) },
                row("Op. margin", "op_m") { Fmt.share($0) }, row("Net income", "net") { amount($0) }, row("Diluted EPS", "eps") { Fmt.num($0) },
                row("Free cash flow", "fcf") { amount($0) }, row("Cash", "cash") { amount($0) }, row("Debt", "debt") { amount($0) }, row("Return on eq.", "roe") { Fmt.share($0) }]
    }
}

struct EarningsWidget: View {
    @Environment(Desk.self) var d
    let t: String
    var body: some View {
        Loaded("earnings:" + t, every: 3600) { try await d.library.security(t) } content: { s in
            GeometryReader { g in
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(s.earningsIsGuess ? "Next report, estimated" : "Next report").font(T.mono(10.5)).foregroundStyle(T.dim)
                            Text(s.nextEarnings.map { Fmt.date(Int($0)) } ?? "Not announced").font(T.mono(15, .semibold)).foregroundStyle(T.white)
                        }
                        Spacer(minLength: 0)
                        if let e = s.numbers["nextEPS"] {
                            VStack(alignment: .trailing, spacing: 1) { Text("Expected EPS").font(T.mono(10.5)).foregroundStyle(T.dim); Text(Fmt.num(e)).font(T.mono(15, .semibold)).foregroundStyle(T.gold) }
                        }
                    }
                    .lineLimit(1).padding(10)
                    if g.size.height > 215, s.quarters.count > 1 { EarningsDots(q: s.quarters).frame(height: g.size.height - 165).padding(.horizontal, 6) }
                    DataTable.fit(g.size.width, [(Col("Quarter", left: true), 0), (Col("Expected"), 0), (Col("Actual"), 0), (Col("Surprise"), 250)], s.quarters.reversed().map { q in
                        Row("\(q.end)", [Cell(Fmt.month(Int(q.end)), T.white), Cell(Fmt.num(q.expected)), Cell(Fmt.num(q.actual), beat(q) ?? T.amber), Cell(Fmt.pct(q.surprise), T.sign(q.surprise))])
                    }, empty: "No results yet.")
                }
            }
        }
    }
    func beat(_ q: Security.Quarter) -> Color? { q.actual.flatMap { a in q.expected.map { a >= $0 ? T.up : T.down } } }
}
/// Hollow: what analysts expected. Filled: what was reported.
struct EarningsDots: View {
    let q: [Security.Quarter]
    var body: some View {
        Canvas { c, s in
            let all = q.flatMap { [$0.actual, $0.expected].compactMap { $0 } }
            guard let lo = all.min(), let hi = all.max() else { return }
            let span = max(hi - lo, abs(hi) * 0.1, 0.01), step = s.width / CGFloat(q.count)
            func y(_ v: Double) -> CGFloat { 12 + (s.height - 36) * CGFloat(1 - (v - lo) / span) }
            for (i, x) in q.enumerated() {
                let cx = step * (CGFloat(i) + 0.5)
                if let e = x.expected { c.stroke(Path(ellipseIn: CGRect(x: cx - 6, y: y(e) - 6, width: 12, height: 12)), with: .color(T.dim), lineWidth: 1.5) }
                if let a = x.actual {
                    c.fill(Path(ellipseIn: CGRect(x: cx - 6, y: y(a) - 6, width: 12, height: 12)), with: .color(a >= x.expected ?? a ? T.upFill : T.downFill))
                }
                c.draw(Text(Fmt.month(Int(x.end))).font(T.mono(9.5)).foregroundStyle(T.dim), at: CGPoint(x: cx, y: s.height - 6))
            }
        }
        .accessibilityHidden(true)
    }
}

struct AnalystsWidget: View {
    @Environment(Desk.self) var d
    let t: String
    var body: some View {
        Loaded("analysts:" + t, every: 3600) { try await d.library.security(t) } content: { s in
            if s.votes == nil, s.numbers["target"] == nil { Message("No analysts cover \(t).") } else {
                GeometryReader { g in
                    VStack(alignment: .leading, spacing: 10) {
                        if let v = s.votes { votes(v) }
                        if let lo = s.numbers["targetLow"], let m = s.numbers["target"], let hi = s.numbers["targetHigh"] { targets(lo, m, hi, s) }
                        if g.size.height > 200 {
                            DataTable.fit(g.size.width, [(Col("Date", 58, left: true), 0), (Col("Firm", left: true), 0), (Col("Rating", 104, left: true), 0), (Col("Target", 62), 290)], s.ratings.map { r in
                                Row(r.id, [Cell(Fmt.day(Int(r.date)), T.dim), Cell(r.firm, T.white), Cell(r.to, r.action == "up" ? T.up : r.action == "down" ? T.down : T.amber), Cell(r.target.map { Fmt.num($0, 0) } ?? "–")])
                            }, empty: "No recent changes.")
                        }
                    }
                    .padding(.top, 10)
                }
            }
        }
    }
    func votes(_ v: Security.Votes) -> some View {
        let parts: [(String, Int, Color)] = [("Strong buy", v.strongBuy, Color(0x2E9E3B)), ("Buy", v.buy, Color(0x6CBF63)), ("Hold", v.hold, Color(0xB9994A)), ("Sell", v.sell, Color(0xD0694F)), ("Strong sell", v.strongSell, Color(0xB33A33))]
        return VStack(alignment: .leading, spacing: 5) {
            GeometryReader { g in
                HStack(spacing: 1) { ForEach(parts.filter { $0.1 > 0 }, id: \.0) { p in Rectangle().fill(p.2).frame(width: max(g.size.width * CGFloat(p.1) / CGFloat(v.total) - 1, 1)) } }
            }
            .frame(height: 10)
            HStack(spacing: 0) {
                Text("\(v.strongBuy + v.buy) buy").foregroundStyle(T.up)
                Spacer()
                Text("\(v.hold) hold").foregroundStyle(T.amber)
                Spacer()
                Text("\(v.sell + v.strongSell) sell").foregroundStyle(T.down)
            }
            .font(T.mono(11.5))
        }
        .padding(.horizontal, 10).accessibilityElement(children: .combine)
    }
    func targets(_ lo: Double, _ mid: Double, _ hi: Double, _ s: Security) -> some View {
        let now = d.quote(t)?.last ?? mid
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text("Average target \(Fmt.price(mid))").foregroundStyle(T.white)
                Text(Fmt.pct(mid / now - 1)).foregroundStyle(T.sign(mid - now))
            }
            .font(T.mono(12, .semibold)).lineLimit(1).padding(.horizontal, 10)
            Span(name: "price now, between targets", low: min(lo, now), high: max(hi, now), now: now) { Fmt.price($0) }
        }
    }
}

struct DividendsWidget: View {
    @Environment(Desk.self) var d
    let t: String
    struct Pack { let s: Security, paid: [(t: Int, amount: Double)] }
    var body: some View {
        Loaded("dividends:" + t, every: 43200) { () async throws -> Pack in
            let s = try await d.library.security(t)
            return Pack(s: s, paid: (try? await Yahoo.shared.dividends(t)) ?? [])
        } content: { p in
            if p.paid.isEmpty { Message("\(t) has paid no dividend in the last ten years.") } else {
                GeometryReader { g in
                    let years = Dictionary(grouping: p.paid) { String(Day.string($0.t).prefix(4)) }.mapValues { $0.reduce(0) { $0 + $1.amount } }.sorted { $0.key < $1.key }
                    let now = String(Day.string(Int(Date().timeIntervalSince1970)).prefix(4))
                    VStack(spacing: 6) {
                        Facts(items: facts(p.s)).padding(.top, 6)
                        if g.size.height > 150 {
                            MiniBars(bars: years.map { .init(label: $0.key == now ? "so far" : $0.key, value: $0.value, color: $0.key == now ? T.gold.opacity(0.5) : T.gold.opacity(0.85)) }, text: { Fmt.num($0) }).padding(.horizontal, 6)
                        }
                    }
                }
            }
        }
    }
    func facts(_ s: Security) -> [Facts.Fact] {
        var f: [Facts.Fact] = []
        if let y = s.numbers["yield"], y > 0 { f.append(.init(name: "Yield", value: Fmt.share(y, 2))) }
        if let r = s.numbers["dividend"], r > 0 { f.append(.init(name: "Per share, a year", value: Fmt.cash(r, s.currency))) }
        if let p = s.numbers["payout"], p > 0 { f.append(.init(name: "Share of profit", value: Fmt.share(p, 0))) }
        if let e = s.exDividend { f.append(.init(name: "Own it before", value: Fmt.date(Int(e)))) }
        if let e = s.dividendDate { f.append(.init(name: "Paid on", value: Fmt.date(Int(e)))) }
        return f
    }
}

struct OptionsWidget: View {
    @Environment(Desk.self) var d
    let t: String
    @Local private var expiry: Int?
    var body: some View {
        Loaded("options:\(t):\(expiry ?? 0)", every: 300) { try await Yahoo.shared.options(t, expiry: expiry) } content: { c in
            GeometryReader { g in
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Picker("Expiry", selection: Binding { c.expiry } set: { expiry = $0 }) { ForEach(c.expiries, id: \.self) { e in Text("\(Fmt.date(e)), \(days(e))").tag(e) } }.labelsHidden().fixedSize()
                        Spacer(minLength: 4)
                        Text("\(t) \(Fmt.price(c.price))").foregroundStyle(T.white)
                        if g.size.width > 480, let r = ratio(c) { Text("puts per call \(Fmt.num(r))").foregroundStyle(T.dim) }
                    }
                    .font(T.mono(11.5)).lineLimit(1).padding(.horizontal, 8).padding(.vertical, 5)
                    HStack { Text("CALLS").foregroundStyle(T.up); Spacer(); Text("PUTS").foregroundStyle(T.down) }.font(T.mono(10, .semibold)).padding(.horizontal, 12)
                    table(c, g.size.width)
                }
            }
        }
        .onChange(of: t) { expiry = nil }
    }
    func days(_ e: Int) -> String { let n = Int(ceil((Double(e) - Date().timeIntervalSince1970) / 86400)); return n <= 0 ? "today" : many(n, "day") }
    /// Open puts for every open call.
    func ratio(_ c: OptionChain) -> Double? { let a = c.calls.reduce(0) { $0 + $1.open }, b = c.puts.reduce(0) { $0 + $1.open }; return a > 0 ? Double(b) / Double(a) : nil }
    func table(_ c: OptionChain, _ width: CGFloat) -> DataTable {
        let calls = Dictionary(c.calls.map { ($0.strike, $0) }) { a, _ in a }, puts = Dictionary(c.puts.map { ($0.strike, $0) }) { a, _ in a }
        let strikes = Set(calls.keys).union(puts.keys).sorted(), near = strikes.min { abs($0 - c.price) < abs($1 - c.price) }
        func side(_ o: OptionChain.Contract?, _ flip: Bool) -> [Cell] {
            let bg = o?.inMoney == true ? Color(0x1A2130) : nil
            let cells = [Cell(o?.iv.map { Fmt.share($0, 0) } ?? "–", T.dim, bg: bg), Cell(o.map { amount(Double($0.open)) } ?? "–", bg: bg), Cell(o.map { amount(Double($0.volume)) } ?? "–", bg: bg), Cell(Fmt.num(o?.bid), T.white, bg: bg), Cell(Fmt.num(o?.ask), T.white, bg: bg)]
            return flip ? [cells[3], cells[4], cells[2], cells[1], cells[0]] : cells
        }
        let left: [(Col, CGFloat)] = [(Col("IV"), 690), (Col("Open"), 570), (Col("Volume"), 450), (Col("Bid"), 0), (Col("Ask"), 0)]
        let right: [(Col, CGFloat)] = [(Col("Bid"), 0), (Col("Ask"), 0), (Col("Volume"), 450), (Col("Open"), 570), (Col("IV"), 690)]
        return DataTable.fit(width, left + [(Col("Strike", 74), 0)] + right, strikes.map { k in
            Row("\(k)", side(calls[k], false) + [Cell(Fmt.num(k, k == k.rounded() ? 0 : 2), k == near ? .black : T.gold, bg: k == near ? T.gold : Color(0x15191A), bold: true)] + side(puts[k], true))
        }, focus: near.map { "\($0)" })
    }
}

struct HoldersWidget: View {
    @Environment(Desk.self) var d
    let w: BoardWidget, t: String
    var body: some View {
        Loaded("holders:" + t, every: 43200) { try await d.library.security(t) } content: { s in
            GeometryReader { g in
                let inside = w.choices.side == "insiders"
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Tabs(items: [("", "Institutions"), ("insiders", "Insiders")], sel: Binding { w.choices.side ?? "" } set: { v in d.boards.change(w) { $0.side = v.isEmpty ? nil : v } })
                        Spacer(minLength: 4)
                        if g.size.width > 330, let v = s.numbers[inside ? "insiders" : "institutions"] { Text("own \(Fmt.share(v))").font(T.mono(11)).foregroundStyle(T.dim).lineLimit(1) }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    if inside {
                        DataTable.fit(g.size.width, [(Col("Date", 58, left: true), 0), (Col("Who", left: true), 0), (Col("Role", left: true), 520), (Col("What", left: true), 330), (Col("Value", 70), 0)], s.insiders.map { x in
                            Row(x.id, [Cell(Fmt.day(Int(x.date)), T.dim), Cell(x.name, T.white), Cell(x.role, T.dim), Cell(x.text.isEmpty ? "Award or other" : x.text), Cell(x.value.flatMap { $0 > 0 ? amount($0) : nil } ?? "–")])
                        }, empty: "No insider trades reported.")
                    } else {
                        DataTable.fit(g.size.width, [(Col("Holder", left: true), 0), (Col("Owns", 58), 0), (Col("Value", 70), 330), (Col("Change", 66), 250)], s.holders.map { x in
                            Row(x.id, [Cell(x.name, T.white), Cell(Fmt.share(x.share, 2)), Cell(amount(x.value)), Cell(Fmt.pct(x.change), T.sign(x.change))])
                        }, empty: "No holders reported.")
                    }
                }
            }
        }
    }
}

struct FundWidget: View {
    @Environment(Desk.self) var d
    let w: BoardWidget, t: String
    var body: some View {
        Loaded("fund:" + t, every: 43200) { try await d.library.security(t) } content: { s in
            if s.holdings.isEmpty, s.sectors.isEmpty { Message(s.isFund ? "Yahoo does not list what \(t) owns." : "\(t) is not a fund. Try SPY or QQQ.") } else {
                GeometryReader { g in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            VStack(alignment: .leading, spacing: 2) { Text(s.name).font(T.mono(12.5, .semibold)).foregroundStyle(T.white); Text(s.family).font(T.mono(10.5)).foregroundStyle(T.dim) }.lineLimit(1).padding(.horizontal, 10).padding(.top, 8)
                            Facts(items: [.init(name: "Yearly fee", value: s.fee.map { Fmt.share($0, 2) } ?? "–"), .init(name: "Size", value: Fmt.money(s.assets, s.currency)), .init(name: "Yield", value: s.numbers["yield"].map { Fmt.share($0, 2) } ?? "–")])
                            DataTable.fit(g.size.width, [(Col("Ticker", 66, left: true), 0), (Col("Biggest holdings", left: true), 230), (Col("Share", 58), 0)], s.holdings.map { h in
                                Row(h.id, [Cell(h.symbol, T.white), Cell(h.name), Cell(Fmt.share(h.share))]) { if !h.symbol.isEmpty { d.choose(h.symbol, from: w) } }
                            }, scroll: false)
                            if !s.sectors.isEmpty { ShareBars(items: s.sectors.map { ($0.name, $0.share) }) }
                        }
                    }
                    .scrollIndicators(.never)
                }
            }
        }
    }
}
struct ShareBars: View {
    let items: [(String, Double)]
    var body: some View {
        let top = max(items.map(\.1).max() ?? 1, 0.001)
        VStack(spacing: 2) {
            ForEach(items, id: \.0) { n, v in
                HStack(spacing: 8) {
                    Text(n).foregroundStyle(T.amber).frame(width: 128, alignment: .leading)
                    GeometryReader { g in Rectangle().fill(T.gold.opacity(0.75)).frame(width: max(g.size.width * v / top, 1), height: 8).frame(maxHeight: .infinity) }
                    Text(Fmt.share(v)).foregroundStyle(T.white).frame(width: 48, alignment: .trailing)
                }
                .font(T.mono(11)).lineLimit(1).frame(height: 17)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
    }
}

struct PeersWidget: View {
    @Environment(Desk.self) var d
    let w: BoardWidget, t: String
    var body: some View {
        Loaded("peers:" + t, every: 60) { () async throws -> [Quote] in
            let known: Slot<[String]> = d.library.slot("peerlist:" + t)
            await known.refresh(86400) { try await Yahoo.shared.peers(t) }
            guard let p = known.value, !p.isEmpty else { throw FeedError("Yahoo has no peers for \(t)") }
            let all = [t] + p.filter { $0 != t }, q = try await Yahoo.shared.quotes(all.map(Markets.feed))
            return all.compactMap { q[Markets.feed($0)] }
        } content: { rows in
            GeometryReader { g in
                DataTable.fit(g.size.width, [(Col("Ticker", 68, left: true), 0), (Col("Name", left: true), 640), (Col("Price", 78), 0), (Col("Today", 62), 0), (Col("Value", 76), 290), (Col("P/E", 54), 330), (Col("vs 200d", 66), 420), (Col("vs high", 66), 470)], rows.map { q in
                    let s = Markets.ticker(q.symbol)
                    return Row(s, [Cell(s, T.white, bold: s == t), Cell(q.name), Cell(Fmt.price(q.last), T.white), Cell(Fmt.pct(q.pct / 100, 2), T.sign(q.pct)), Cell(Fmt.money(q.cap, q.currency)), Cell(Fmt.num(q.pe, 1)),
                                   Cell(ratio(q, q.d200), T.sign(q.d200.map { q.last - $0 })), Cell(ratio(q, q.high52))], on: s == t) { d.choose(s, from: w) }
                })
            }
        }
    }
    func ratio(_ q: Quote, _ x: Double?) -> String { x.flatMap { $0 > 0 ? Fmt.pct(q.last / $0 - 1) : nil } ?? "–" }
}

struct TechnicalsWidget: View {
    @Environment(Desk.self) var d
    let t: String
    var body: some View {
        Loaded("technicals:" + t, every: 1800) { Study.readings(try await d.library.history(t)) } content: { r in
            if r.isEmpty { Message("\(t) has too little history.") } else {
                let up = r.filter { $0.side > 0 }.count, down = r.filter { $0.side < 0 }.count
                GeometryReader { g in
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 10) {
                            Text("\(up) strong").foregroundStyle(T.up)
                            Text("\(down) weak").foregroundStyle(T.down)
                            Text("\(r.count - up - down) neither").foregroundStyle(T.dim)
                        }
                        .font(T.mono(12, .semibold)).lineLimit(1).padding(.horizontal, 10).padding(.vertical, 8)
                        DataTable.fit(g.size.width, [(Col("Indicator", left: true), 0), (Col("Value", 78), 0), (Col("Meaning", 134, left: true), 330)], r.map { x in
                            Row(x.id, [Cell(x.name, T.white), Cell(x.value, x.side > 0 ? T.up : x.side < 0 ? T.down : T.amber), Cell(x.says, T.dim)])
                        })
                    }
                }
            }
        }
    }
}

struct SeasonalityWidget: View {
    @Environment(Desk.self) var d
    let t: String
    static let names = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    var body: some View {
        Loaded("seasonality:" + t, every: 43200) { Study.months(try await d.library.history(t)) } content: { all in
            GeometryReader { g in
                let years = Array(all.suffix(10).reversed()), wide = g.size.width > 560
                let each = max((g.size.width - 46) / 12, 20), cols = [Col("", 46, left: true)] + Self.names.map { Col(wide ? $0 : String($0.prefix(1)), each) }
                let whole = Array(all.suffix(10).filter { !$0.change.contains { $0 == nil } })
                let mean: [Double?] = (0..<12).map { m in let v = whole.compactMap { $0.change[m] }; return v.isEmpty ? nil : v.reduce(0, +) / Double(v.count) }
                let risen: [Double?] = (0..<12).map { m in let v = whole.compactMap { $0.change[m] }; return v.isEmpty ? nil : Double(v.filter { $0 > 0 }.count) / Double(v.count) }
                VStack(alignment: .leading, spacing: 0) {
                    DataTable(cols: cols, rows: years.map { y in Row("\(y.year)", [Cell("\(y.year)", T.white)] + y.change.map { cell($0, wide) }) }
                              + (whole.count < 2 ? [] : [Row("mean", [Cell("Avg", T.gold, bold: true)] + mean.map { cell($0, wide) }), Row("rose", [Cell("Rose", T.gold, bold: true)] + risen.map { Cell($0.map { Fmt.share($0, 0) } ?? "", T.white) })]))
                    if g.size.height > 250 { Caption("Average and share of months that rose, over \(many(whole.count, "full year")). Few enough that chance plays a big part.") }
                }
            }
        }
    }
    func cell(_ v: Double?, _ wide: Bool) -> Cell { Cell(v.map { wide ? Fmt.num($0 * 100, 1) : Fmt.num($0 * 100, 0) } ?? "", T.white, bg: v.map { T.heat($0, 0.12) }) }
}

struct VolatilityWidget: View {
    @Environment(Desk.self) var d
    let t: String
    var body: some View {
        Loaded("volatility:" + t, every: 1800) { try await d.library.history(t) } content: { c in
            let days: Double = Markets.asset(t) == .crypto ? 365 : 252, month = Study.volatility(c, days > 300 ? 30 : 21, days: days), quarter = Study.volatility(c, days > 300 ? 90 : 63, days: days)
            let shown = Int(days * 2)
            if month.count < 30 { Message("\(t) has too little history.") } else {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 14) {
                        Text("1 month \(Fmt.share(month.last?.v))").foregroundStyle(T.gold)
                        Text("3 months \(Fmt.share(quarter.last?.v))").foregroundStyle(T.blue)
                        Text("2-year middle \(Fmt.share(median(month.suffix(shown).map(\.v))))").foregroundStyle(T.dim)
                    }
                    .font(T.mono(11.5)).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 10).padding(.top, 8)
                    CurveChart(series: [("3 months", T.blue, quarter.suffix(shown).map { ($0.t, $0.v) }), ("1 month", T.gold, month.suffix(shown).map { ($0.t, $0.v) })], fmt: { Fmt.share($0, 0) }).padding(.leading, 6)
                }
            }
        }
    }
}

struct RiskWidget: View {
    @Environment(Desk.self) var d
    let t: String
    var body: some View {
        Loaded("risk:" + t, every: 1800) { () async throws -> Study.Risk in
            async let a = d.library.history(t), m = d.library.history("SPY")
            let (own, market) = try await (a, m)
            guard let r = Study.risk(own, market: market, days: Markets.asset(t) == .crypto ? 365 : 252) else { throw FeedError("\(t) has too little history") }
            return r
        } content: { r in
            ScrollView {
                Facts(items: [.init(name: "Beta to S&P 500", value: Fmt.num(r.beta), color: T.white), .init(name: "Moves with it", value: Fmt.num(r.correlation)), .init(name: "Volatility", value: Fmt.share(r.volatility, 0)),
                              .init(name: "Biggest fall", value: Fmt.pct(r.drop), color: T.down), .init(name: "Below its high", value: Fmt.pct(r.now)), .init(name: "Best day", value: Fmt.pct(r.best), color: T.up),
                              .init(name: "Worst day", value: Fmt.pct(r.worst), color: T.down), .init(name: "Days it rose", value: Fmt.share(r.up, 0))]).padding(.vertical, 6)
                Caption("Over the last year.").frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never)
        }
    }
}

struct BookWidget: View {
    let t: String
    typealias Book = (bids: [CoinBook.Rung], asks: [CoinBook.Rung])
    var body: some View {
        Loaded("book:" + t, every: 3) { try await CoinBook.book(t) } content: { b in
            GeometryReader { g in
                let n = max(Int((g.size.height - 46) / 2 / 18), 2), step = tick(b, n), asks = group(b.asks, step, up: true, n), bids = group(b.bids, step, up: false, n)
                let top = max((asks + bids).map(\.size).max() ?? 1, 1e-9)
                VStack(spacing: 0) {
                    HStack { Text("Price"); Spacer(); Text("Size") }.font(T.mono(10.5)).foregroundStyle(T.dim).padding(.horizontal, 9).frame(height: 18)
                    Spacer(minLength: 0)
                    ForEach(asks.reversed(), id: \.price) { row($0, T.downFill, T.down, top, step) }
                    middle(b).frame(height: 24)
                    ForEach(bids, id: \.price) { row($0, T.upFill, T.up, top, step) }
                    Spacer(minLength: 0)
                }
            }
        }
    }
    /// A round step that spreads what the exchange sent over the rows there are.
    func tick(_ b: Book, _ n: Int) -> Double {
        guard let a = b.asks.first?.price, let z = b.asks.last?.price, let c = b.bids.first?.price, let y = b.bids.last?.price, z > a, c > y else { return 0 }
        let raw = min(z - a, c - y) / Double(n), m = pow(10, floor(log10(raw)))
        return [5, 2, 1].map { $0 * m }.first { $0 <= raw } ?? m
    }
    func group(_ r: [CoinBook.Rung], _ step: Double, up: Bool, _ n: Int) -> [CoinBook.Rung] {
        guard step > 0 else { return Array(r.prefix(n)) }
        let g = Dictionary(grouping: r) { x in up ? (x.price / step).rounded(.up) : (x.price / step).rounded(.down) }
        let k = up ? g.keys.sorted() : g.keys.sorted(by: >)
        return k.prefix(n).map { CoinBook.Rung(price: $0 * step, size: g[$0]!.reduce(0) { $0 + $1.size }) }
    }
    func row(_ r: CoinBook.Rung, _ bar: Color, _ text: Color, _ top: Double, _ step: Double) -> some View {
        HStack { Text(Fmt.num(r.price, step >= 1 ? 0 : min(Int(ceil(-log10(max(step, 1e-8)))), 8))).foregroundStyle(text); Spacer(); Text(Fmt.num(r.size, top < 100 ? 3 : 1)).foregroundStyle(T.white) }
            .font(T.mono(11.5)).lineLimit(1).padding(.horizontal, 9).frame(height: 18)
            .background(alignment: .trailing) { GeometryReader { g in Rectangle().fill(bar.opacity(0.28)).frame(width: g.size.width * r.size / top).frame(maxWidth: .infinity, alignment: .trailing) } }
    }
    func middle(_ b: Book) -> some View {
        let a = b.asks.first?.price ?? 0, z = b.bids.first?.price ?? 0
        return HStack { Text(Fmt.price((a + z) / 2)).foregroundStyle(T.gold).fontWeight(.semibold); Spacer(); Text("gap \(Fmt.price(a - z))").foregroundStyle(T.dim) }.font(T.mono(12)).lineLimit(1).padding(.horizontal, 9).background(Color(0x15191A).frame(height: 22))
    }
}

struct TradesWidget: View {
    let t: String
    var body: some View {
        Loaded("trades:" + t, every: 4) { try await CoinBook.trades(t) } content: { r in
            GeometryReader { g in
                DataTable.fit(g.size.width, [(Col("GMT", 70, left: true), 220), (Col("Price"), 0), (Col("Size"), 0), (Col("Dollars"), 290)], r.map { x in
                    let usd = x.price * x.size
                    return Row(x.id, [Cell(Fmt.seconds(x.t), T.dim), Cell(Fmt.price(x.price), x.buy ? T.up : T.down), Cell(Fmt.num(x.size, x.size < 10 ? 4 : 1), T.white), Cell(amount(usd), usd > 100_000 ? T.gold : T.amber, bold: usd > 100_000)])
                }, empty: "No trades yet.")
            }
        }
    }
}
