import GroatCore
import SwiftUI

// MARK: Bitcoin

struct OrderFlowWidget: View {
    @Environment(Desk.self) var d
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(d.flow.walls.map { "\($0.bid ? "Buy" : "Sell") wall \(Fmt.num($0.size, 0)) BTC at \(Fmt.num(Double($0.price), 0))" }.joined(separator: " · ")).font(T.mono(11)).foregroundStyle(T.dim).lineLimit(1)
                Spacer(minLength: 4)
                Tabs(items: [(60, "1 min"), (3600, "1 hour")], sel: Binding { d.flowStep } set: { s in d.flowStep = s; Task { await d.loadHeat() } })
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            FlowChart()
        }
    }
}

struct FundingWidget: View {
    @Environment(Desk.self) var d
    var body: some View {
        GeometryReader { g in
            DataTable.fit(g.size.width, [(Col("Exchange", left: true), 0), (Col("Per 8 h", 78), 0), (Col("Open int.", 80), 240)], d.flow.funding.map { x in
                Row(x.id, [Cell(x.exchange, T.white), Cell(Fmt.pct(x.rate8h, 4), T.sign(x.rate8h)), Cell(Fmt.money(x.oi))])
            }, empty: "Loading")
        }
    }
}

struct LiquidationsWidget: View {
    @Environment(Desk.self) var d
    var body: some View {
        let f = d.flow
        GeometryReader { g in
            VStack(spacing: 0) {
                HStack { Text("Longs \(Fmt.money(f.day[.long] ?? 0))").foregroundStyle(T.down); Text("Shorts \(Fmt.money(f.day[.short] ?? 0))").foregroundStyle(T.up); Spacer(); Text("24 h").foregroundStyle(T.dim) }.font(T.mono(11.5)).lineLimit(1).padding(.horizontal, 9).padding(.vertical, 6)
                DataTable.fit(g.size.width, [(Col("GMT", 74, left: true), 0), (Col("Exchange", left: true), 330), (Col("Side", 50, left: true), 0), (Col("Price"), 280), (Col("Size"), 0)], f.tape.map { x in
                    Row(x.id, [Cell(Fmt.seconds(x.ts), T.dim), Cell(x.exchange), Cell(x.side.rawValue, x.side == .long ? T.down : T.up), Cell(Fmt.num(x.price, 0)), Cell("$" + Fmt.num(x.usd, 0), x.usd > 1e6 ? T.gold : T.white, bold: x.usd > 1e6)])
                }, empty: "None seen yet.")
            }
        }
    }
}

struct SignalsWidget: View {
    @Environment(Desk.self) var d
    var body: some View {
        if let r = d.signals, let s = r.scores.last {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    Facts(items: r.parts.map { p in Facts.Fact(name: p.name, value: p.side?.rawValue ?? "no side", color: p.side.map { $0 == .long ? T.up : T.down } ?? T.dim) }
                          + [.init(name: "All three", value: r.agree.map { $0.rawValue } ?? "no agreement", color: r.agree.map { $0 == .long ? T.up : T.down } ?? T.dim), .init(name: "Score, last hour", value: "\(s.score)/3 \(s.side > 0 ? "long" : "short")", color: s.side > 0 ? T.up : T.down), .init(name: "Stop", value: Fmt.num(r.stop, 0))])
                    if let best = d.rates.first(where: { $0.signal == "Score reaches 3" })?.rate { Caption("The top score was right \(Fmt.share(best, 0)) of the time over 2 years, before fees. A coin flip is 50%.") }
                }
                .padding(.top, 6)
            }
            .scrollIndicators(.never)
        } else { Busy(d.problems["OKX"] ?? "Loading candles") }
    }
}

struct BotWidget: View {
    @Environment(Desk.self) var d
    var body: some View {
        let b = d.bot, open = b.open.reduce(0) { $0 + $1.profit(at: d.botPrices[$1.pair] ?? $1.average) }, done = b.closed.reduce(0) { $0 + $1.profit }
        GeometryReader { g in
            VStack(alignment: .leading, spacing: 4) {
                Facts(items: [.init(name: "Pretend money", value: "$" + Fmt.num(b.value(d.botPrices)), color: T.white), .init(name: b.paused ? "Paused" : "Running", value: many(b.closed.count, "closed trade"), color: b.paused ? T.gold : T.up), .init(name: "Open profit", value: "$" + Fmt.num(open), color: T.sign(open)), .init(name: "Closed profit", value: "$" + Fmt.num(done), color: T.sign(done))]).padding(.top, 6)
                DataTable.fit(g.size.width, [(Col("Pair", 82, left: true), 0), (Col("Average"), 0), (Col("Now"), 250), (Col("Goal"), 390), (Col("Profit"), 0)], b.open.map { x in
                    let n = d.botPrices[x.pair] ?? x.average, p = x.profit(at: n)
                    return Row(x.id, [Cell(x.pair.replacingOccurrences(of: "-", with: "/"), T.white), Cell(Fmt.price(x.average)), Cell(Fmt.price(n), T.white), Cell(Fmt.price(x.goal)), Cell("$" + Fmt.num(p), T.sign(p))]) { d.page = .bot }
                }, empty: "No open positions. It is waiting for a dip.")
            }
        }
    }
}

// MARK: Yours

struct PortfolioWidget: View {
    @Environment(Desk.self) var d
    let w: BoardWidget
    @Local private var editing: Holding?
    @Local private var adding = false

    struct Line { let h: Holding, price, worth, cost, today: Double? }
    /// Everything in dollars, so different currencies can be added up.
    func line(_ h: Holding) -> Line {
        let q = d.quote(h.ticker)
        return Line(h: h, price: q?.last, worth: q.flatMap { d.dollars(h.worth($0.last), h.ticker) }, cost: d.dollars(h.amount * h.cost, h.ticker), today: q.flatMap { d.dollars(h.amount * $0.chg, h.ticker) })
    }
    var body: some View {
        let lines = d.holdings.map(line), worth = lines.compactMap(\.worth).reduce(0, +)
        GeometryReader { g in
            VStack(spacing: 0) {
                head(lines, worth, g.size.width)
                if lines.isEmpty { Message("Add what you own to follow it here. It stays on this Mac, and Groat never connects to your accounts.") } else {
                    DataTable.fit(g.size.width, [(Col("Ticker", 78, left: true), 0), (Col("Amount"), 520), (Col("Cost"), 600), (Col("Price"), 330), (Col("Value"), 0), (Col("Today", 62), 260), (Col("Gain"), 460), (Col("Gain %", 66), 0), (Col("Share", 54), 680)], lines.sorted { ($0.worth ?? 0) > ($1.worth ?? 0) }.map { x in
                        let gain = x.worth.flatMap { v in x.cost.map { v - $0 } }, part = x.cost.flatMap { c in c > 0 ? gain.map { $0 / c } : nil }
                        return Row(x.h.id.uuidString, [Cell(x.h.ticker, T.white, bold: true), Cell(x.h.amount.formatted(.number.precision(.fractionLength(0...6)))), Cell(Fmt.price(x.h.cost)), Cell(Fmt.price(x.price)), Cell(x.worth.map { "$" + Fmt.num($0, 0) } ?? "–", T.white),
                                                       Cell(d.quote(x.h.ticker).map { Fmt.pct($0.pct / 100, 2) } ?? "–", T.sign(x.today)), Cell(gain.map { Fmt.num($0, 0) } ?? "–", T.sign(gain)), Cell(Fmt.pct(part), T.sign(part)), Cell(worth > 0 ? Fmt.share((x.worth ?? 0) / worth, 0) : "–")]) { editing = x.h }
                    })
                }
            }
        }
        .popover(item: $editing) { h in HoldingForm(old: h, show: { d.choose(h.ticker, from: w); editing = nil }) { editing = nil }.environment(d) }
    }
    func head(_ lines: [Line], _ worth: Double, _ width: CGFloat) -> some View {
        let cost = lines.compactMap { $0.worth == nil ? nil : $0.cost }.reduce(0, +), today = lines.compactMap(\.today).reduce(0, +), missing = lines.filter { $0.worth == nil }.count
        return HStack(spacing: 14) {
            if !lines.isEmpty {
                Text("$" + Fmt.num(worth, 0)).font(T.mono(17, .semibold)).foregroundStyle(T.white)
                if width > 300 { Text("\(today > 0 ? "+" : "")\(Fmt.num(today, 0)) today").foregroundStyle(T.sign(today)) }
                if width > 430, cost > 0 { Text("\(Fmt.pct(worth / cost - 1)) overall").foregroundStyle(T.sign(worth - cost)) }
                if missing > 0, width > 540 { Text("\(many(missing, "price")) missing").foregroundStyle(T.gold) }
            }
            Spacer(minLength: 0)
            Button("Add") { adding = true }.buttonStyle(GroatButton(on: lines.isEmpty))
                .popover(isPresented: $adding, arrowEdge: .bottom) { HoldingForm(old: nil, show: nil) { adding = false }.environment(d) }
        }
        .font(T.mono(12)).lineLimit(1).padding(.horizontal, 9).padding(.vertical, 6)
    }
}

/// Adds or changes one holding.
struct HoldingForm: View {
    @Environment(Desk.self) var d
    let old: Holding?, show: (() -> Void)?, close: () -> Void
    @Local private var ticker = ""
    @Local private var amount = ""
    @Local private var cost = ""
    static func number(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "$", with: "").trimmingCharacters(in: .whitespaces)).flatMap { $0.isFinite && $0 >= 0 && $0 < 1e15 ? $0 : nil } }
    var ready: Holding? {
        guard !ticker.isEmpty, let a = Self.number(amount), a > 0, let c = Self.number(cost) else { return nil }
        var h = Holding(ticker, amount: a, cost: c)
        if let old { h.id = old.id }
        return h
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            if ticker.isEmpty { TickerSearch(hint: "What do you own?") { ticker = $0 } } else {
                HStack {
                    Text(ticker).font(T.mono(15, .bold)).foregroundStyle(T.white)
                    Spacer()
                    if let show { Button("Show") { show() }.buttonStyle(GroatButton()) }
                    if old == nil { Button("Change") { ticker = "" }.buttonStyle(GroatButton()) }
                }
                box("How many", "10", $amount)
                box("Average price paid, in \(d.details[ticker]?.currency ?? "its own currency")", "120.50", $cost)
                HStack {
                    if let old { Button("Delete") { d.holdings.removeAll { $0.id == old.id }; close() }.buttonStyle(GroatButton()) }
                    Spacer()
                    Button("Save") { save() }.buttonStyle(GroatButton(on: true)).disabled(ready == nil)
                }
            }
        }
        .padding(12).frame(width: 354).background(T.panel)
        .onAppear { if let old { ticker = old.ticker; amount = "\(old.amount.formatted(.number.grouping(.never)))"; cost = "\(old.cost.formatted(.number.grouping(.never)))" } }
    }
    func box(_ name: String, _ hint: String, _ v: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).font(T.mono(10.5)).foregroundStyle(T.dim)
            TextField(hint, text: v).textFieldStyle(.plain).font(T.mono(13)).padding(.horizontal, 8).frame(height: 27).background(T.field)
                .overlay(Rectangle().strokeBorder(!v.wrappedValue.isEmpty && Self.number(v.wrappedValue) == nil ? T.down : T.line)).onSubmit { save() }.accessibilityLabel(name)
        }
    }
    func save() {
        guard let h = ready else { return }
        if let i = d.holdings.firstIndex(where: { $0.id == h.id }) { d.holdings[i] = h } else { d.holdings.append(h) }
        d.wantPrices()
        close()
    }
}

struct LogWidget: View {
    @Environment(Desk.self) var d
    var body: some View {
        GeometryReader { g in
            DataTable.fit(g.size.width, [(Col("GMT", 104, left: true), 300), (Col("Kind", 128, left: true), 520), (Col("What happened", left: true), 0)], d.alerts.prefix(80).map { a in
                Row("\(a.id)", [Cell(Fmt.stamp(Int(a.ts)), T.dim), Cell(a.kind, T.gold), Cell(a.text, T.white)]) { d.go(a.page) }
            }, empty: "Nothing flagged yet.")
        }
    }
}

struct ReportsWidget: View {
    @Environment(Desk.self) var d
    var body: some View {
        GeometryReader { g in
            DataTable.fit(g.size.width, [(Col("Ticker", 66, left: true), 0), (Col("Company", left: true), 300), (Col("Rating", 98, left: true), 0)], d.reports.map { r in
                Row(r.symbol, [Cell(r.symbol, T.white, bold: true), Cell(r.name), Cell(r.rating, T.gold)]) { d.page = .reports; d.reportPick = r.symbol }
            }, empty: "No reports yet. Open Reports to write one with an AI model.")
        }
    }
}

struct ScannerWidget: View {
    @Environment(Desk.self) var d
    let w: BoardWidget
    var body: some View {
        let long = w.choices.side != "short"
        if let s = d.scan {
            GeometryReader { g in
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Tabs(items: [(true, "Top 10"), (false, "Bottom 10")], sel: Binding { long } set: { v in d.boards.change(w) { $0.side = v ? nil : "short" } })
                        Spacer(minLength: 4)
                        if g.size.width > 300 { Text(Fmt.day(s.listing.day)).font(T.mono(10.5)).foregroundStyle(T.dim) }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    DataTable.fit(g.size.width, [(Col("", 28), 0), (Col("Ticker", 62, left: true), 0), (Col("Name", left: true), 280), (Col("Close", 76), 0), (Col("Why", left: true), 560)], s.listing.picks.filter { $0.long == long }.map { p in
                        Row(p.id, [Cell("\(p.rank)", T.dim), Cell(p.symbol, T.white, bold: true), Cell(p.name), Cell(Fmt.num(p.close), T.white), Cell(p.why.first ?? "", T.dim)]) { d.choose(p.symbol, from: w) }
                    })
                    if g.size.height > 290 { Caption("Its record shows no usable edge after costs. A research tool, not advice.") }
                }
            }
        } else { Busy(d.failed["scanner"] ?? d.work["scanner"]?.text ?? "Starting", d.work["scanner"]?.part) }
    }
}

struct NotesWidget: View {
    @Environment(Desk.self) var d
    let w: BoardWidget
    @Local private var text = ""
    @Local private var loaded = false
    var body: some View {
        TextEditor(text: $text).font(T.mono(12.5)).foregroundStyle(Color(0xF2E2CB)).scrollContentBackground(.hidden).scrollIndicators(.never).padding(6)
            .overlay(alignment: .topLeading) { if text.isEmpty { Text("Write anything").font(T.mono(12.5)).foregroundStyle(T.dim).padding(.horizontal, 11).padding(.vertical, 6).allowsHitTesting(false) } }
            .onAppear { text = w.choices.text ?? ""; loaded = true }
            .onChange(of: text) { if loaded, text != w.choices.text ?? "" { d.boards.change(w) { $0.text = String(text.prefix(20_000)) } } }
            .accessibilityLabel("Notes")
    }
}

struct ClocksWidget: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { time in
            GeometryReader { g in
                let wide = g.size.width > 270
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Markets.venues) { v in
                            let s = v.state(time.date), l = v.local(time.date)
                            HStack(spacing: 8) {
                                Circle().fill(s.open ? T.upFill : Color(0x4A5052)).frame(width: 7, height: 7)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(v.city).font(T.mono(12)).foregroundStyle(T.white)
                                    Text(wide ? "\(v.exchange) · \(s.text)" : s.text).font(T.mono(10)).foregroundStyle(s.open ? T.up : T.dim)
                                }
                                Spacer(minLength: 2)
                                Text(String(format: "%02d:%02d", l.hour, l.minute)).font(T.mono(16, .semibold)).foregroundStyle(T.gold).fixedSize()
                            }
                            .lineLimit(1).padding(.horizontal, 9).frame(height: max(29, min(44, g.size.height / CGFloat(Markets.venues.count))))
                            .overlay(alignment: .bottom) { Rectangle().fill(Color(0x181C1D)).frame(height: 1) }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                .scrollIndicators(.never).help("Public holidays are not taken into account")
            }
        }
    }
}

struct ConverterWidget: View {
    @Environment(Desk.self) var d
    @AppStorage("convert.amount") private var text = "100"
    @AppStorage("convert.from") private var from = "USD"
    @AppStorage("convert.to") private var to = "EUR"

    /// Dollars for one of each.
    var rates: [(name: String, usd: Double)] {
        let money = Markets.majors.compactMap { m in d.quotes[m.ticker].flatMap { $0.last > 0 ? (m.code, m.usd($0.last)) : nil } }
        let more = [("INR", "INRUSD=X"), ("BTC", "BTCUSD"), ("ETH", "ETHUSD"), ("Gold, oz", "GC1")].compactMap { n, t in d.quotes[t].map { (n, $0.last) } }
        return [("USD", 1)] + money + more
    }
    var body: some View {
        let r = Dictionary(rates.map { ($0.name, $0.usd) }) { a, _ in a }, n = Double(text.replacingOccurrences(of: ",", with: ""))
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                TextField("Amount", text: $text).textFieldStyle(.plain).font(T.mono(15, .semibold)).padding(.horizontal, 8).frame(height: 28).background(T.field).overlay(Rectangle().strokeBorder(n == nil ? T.down : T.line))
                pick("From", $from)
            }
            HStack(spacing: 6) {
                Text(result(n, r)).font(T.mono(17, .semibold)).foregroundStyle(T.gold).lineLimit(1).minimumScaleFactor(0.5).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                pick("To", $to)
            }
            HStack {
                if let a = r[from], let b = r[to] { Text("1 \(from) = \(rate(a / b)) \(to)").font(T.mono(10.5)).foregroundStyle(T.dim).lineLimit(1).minimumScaleFactor(0.7) }
                Spacer(minLength: 4)
                Button { swap(&from, &to) } label: { Image(systemName: "arrow.up.arrow.down") }.buttonStyle(GroatButton()).accessibilityLabel("Swap")
            }
        }
        .padding(10)
    }
    func result(_ n: Double?, _ r: [String: Double]) -> String { n.flatMap { n in r[from].flatMap { a in r[to].map { rate(n * a / $0) } } } ?? "–" }
    func rate(_ v: Double) -> String { abs(v) >= 1 ? Fmt.num(v) : v == 0 ? "0" : v.formatted(.number.precision(.significantDigits(4))) }
    func pick(_ name: String, _ v: Binding<String>) -> some View {
        Menu(v.wrappedValue) { ForEach(rates, id: \.name) { r in Button(r.name) { v.wrappedValue = r.name } } }.menuStyle(.button).buttonStyle(GroatButton()).fixedSize().accessibilityLabel(name)
    }
}
