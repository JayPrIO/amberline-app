import Foundation
import GroatCore

struct Tile: Tiled {
    var id = UUID()
    var rect: GridRect
    var least: (w: Int, h: Int) = (2, 2)
}
struct Dice: RandomNumberGenerator {
    var s: UInt64
    mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s }
}

func gridTests() {
    func tile(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> Tile { Tile(rect: GridRect(x, y, w, h)) }
    func at(_ t: [Tile], _ id: UUID) -> GridRect { t.first { $0.id == id }!.rect }
    /// What must hold after every change.
    func sound(_ t: [Tile]) -> Bool {
        let inside = t.allSatisfy { $0.rect.x >= 0 && $0.rect.x + $0.rect.w <= TileGrid.columns && $0.rect.y >= 0 && $0.rect.w >= $0.least.w && $0.rect.h >= $0.least.h }
        let apart = t.indices.allSatisfy { i in t.indices.allSatisfy { i == $0 || !t[i].rect.overlaps(t[$0].rect) } }
        // nothing could move up a row without bumping into something
        let tight = t.allSatisfy { a in a.rect.y == 0 || t.contains { b in b.id != a.id && b.rect.overlaps(GridRect(a.rect.x, a.rect.y - 1, a.rect.w, a.rect.h)) } }
        return inside && apart && tight
    }

    let a = tile(0, 0, 6, 4), b = tile(6, 0, 6, 4), c = tile(0, 4, 12, 4), start = [a, b, c]
    ok("a settled layout stays as it is", TileGrid.settle(start).map(\.rect) == start.map(\.rect))
    let side = TileGrid.move(start, a.id, x: 6, y: 0); ok("dragging sideways swaps places", at(side, a.id).x == 6 && at(side, a.id).y == 0 && sound(side))
    let small = TileGrid.move(start, a.id, x: 0, y: 1); ok("a small nudge changes nothing", at(small, c.id).y == 4 && at(small, a.id).y == 0)
    let top = tile(0, 0, 12, 4), under = tile(0, 4, 12, 4), down = TileGrid.move([top, under], top.id, x: 0, y: 3)
    ok("past the middle, the one below makes way", at(down, under.id).y == 0 && at(down, top.id).y == 4 && sound(down)); ok("before the middle, it does not", at(TileGrid.move([top, under], top.id, x: 0, y: 1), top.id).y == 0)
    let up = TileGrid.move(start, c.id, x: 0, y: 1); ok("dragging up goes on top", at(up, c.id).y == 0 && sound(up), "\(at(up, c.id))")
    let big = TileGrid.resize(start, a.id, w: 8, h: 6); ok("growing pushes others down", at(big, a.id) == GridRect(0, 0, 8, 6) && at(big, b.id).y >= 6 && sound(big))
    ok("cannot grow past the edge", at(TileGrid.resize(start, b.id, w: 40, h: 3), b.id).w == 6); ok("cannot shrink below its least size", at(TileGrid.resize(start, a.id, w: 0, h: 0), a.id) == GridRect(0, 0, 2, 2))
    let gap = [tile(0, 0, 4, 4), tile(8, 0, 4, 4)]; ok("a new one fills a gap", TileGrid.spot(in: gap, w: 4, h: 3) == GridRect(4, 0, 4, 3)); ok("or goes to the end", TileGrid.spot(in: gap, w: 12, h: 3) == GridRect(0, 4, 12, 3))

    // Thousands of random drags and resizes must never break the rules or lose a tile.
    var dice = Dice(s: 42), bad = 0, unsteady = 0
    for _ in 0..<60 {
        var t: [Tile] = []; for _ in 0..<Int.random(in: 2...16, using: &dice) { let w = Int.random(in: 2...8, using: &dice), h = Int.random(in: 2...9, using: &dice); t.append(Tile(rect: TileGrid.spot(in: t, w: w, h: h))) }
        t = TileGrid.settle(t); let ids = t.map(\.id)
        for _ in 0..<60 {
            let id = ids.randomElement(using: &dice)!
            t = Bool.random(using: &dice) ? TileGrid.move(t, id, x: .random(in: -3...14, using: &dice), y: .random(in: -3...40, using: &dice)) : TileGrid.resize(t, id, w: .random(in: 0...14, using: &dice), h: .random(in: 0...12, using: &dice))
            if !sound(t) || t.map(\.id) != ids { bad += 1 }; if TileGrid.settle(t).map(\.rect) != t.map(\.rect) { unsteady += 1 }
        }
    }
    ok("3,600 random changes keep the rules", bad == 0, "\(bad) broken"); ok("and leave nothing to tidy", unsteady == 0, "\(unsteady)")
}

func dashboardTests() {
    // FA and RPT are pages, and pages come first. Any other clash would make the widget unreachable by its code.
    let tickers = Set(Screener.universe.map(\.s)), pages: Set<String> = ["FA", "RPT"]
    let codes: [String] = WidgetKind.allCases.map(\.info.code), clash = codes.filter { tickers.contains($0) && !pages.contains($0) }
    ok("no widget's code is also a US ticker", clash.isEmpty && !tickers.isEmpty, clash.joined(separator: " "))
    ok("every widget has its own code and a fitting size", Set(WidgetKind.allCases.map(\.info.code)).count == WidgetKind.allCases.count && WidgetKind.allCases.allSatisfy { let i = $0.info; return i.size.w >= i.least.w && i.size.h >= i.least.h && i.size.w <= 12 && !i.about.isEmpty }, "\(WidgetKind.allCases.count) widgets")
    for t in Template.allCases {
        let d = t.make(), r = d.widgets.map(\.rect), apart = r.indices.allSatisfy { i in r.indices.allSatisfy { i == $0 || !r[i].overlaps(r[$0]) } }
        ok("\(t.rawValue): laid out as designed", apart && TileGrid.settle(d.widgets) == d.widgets && d.widgets.allSatisfy { $0.rect.w >= $0.least.w && $0.rect.h >= $0.least.h }, "\(d.widgets.count) widgets, \(d.widgets.map(\.rect.bottom).max() ?? 0) rows")
    }
    var d = Template.overview.make(); let same = try! JSONDecoder().decode(Dashboard.self, from: JSONEncoder().encode(d)); ok("saves and loads unchanged", same == d)
    var j = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(d)) as! [String: Any], w = j["widgets"] as! [[String: Any]]; w[0]["kind"] = "hologram-tv"; w[1]["choices"] = "broken"; w[2]["future"] = 1; j["widgets"] = w
    let survived = try! JSONDecoder().decode(Dashboard.self, from: JSONSerialization.data(withJSONObject: j)); ok("an unknown widget does not cost you the rest", survived.widgets.count == d.widgets.count - 1)
    let n = d.widgets.count, new = d.add(.options); ok("adding finds a place", d.widgets.count == n + 1 && d.widgets.contains { $0.id == new.id } && TileGrid.settle(d.widgets) == d.widgets)
    var later = d; let before = d; later.widgets[1].rect.h = 5; later.widgets[0].choices.text = "new note"; later.tickers["gold"] = "KO"; later.widgets.removeLast()
    let back = before.keeping(later); ok("undo restores the layout, not old notes or tickers", back.widgets.map(\.rect) == before.widgets.map(\.rect) && back.widgets[0].choices.text == "new note" && back.tickers["gold"] == "KO")
    d.tickers["gold"] = "AMD"; var own = BoardWidget(.quote, link: nil, ticker: "KO"); ok("colours share a ticker, others keep their own", d.ticker(for: new) == "AMD" && d.ticker(for: own) == "KO"); own.link = .blue; ok("and can switch", d.ticker(for: own) == "BTCUSD")
    ok("asks for the prices it needs", d.wanted.isSuperset(of: ["AMD", "NVDA", "BTCUSD", "XLK"]) && !d.wanted.contains("ZC=F"))
}

/// Nvidia on 24 December 2026, a half day that Yahoo's daily history left out. The last hourly bar holds after-hours trades.
func rebuildTests() {
    func at(_ s: String) -> Int { Int(ISO8601DateFormatter().date(from: s)!.timeIntervalSince1970) }
    func bar(_ s: String, _ c: Double, _ v: Double = 1) -> Candle { Candle(t: at(s), o: c, h: c + 0.1, l: c - 0.1, c: c, v: v) }
    let daily = [bar("2026-12-22T00:00:00Z", 134.93), bar("2026-12-23T00:00:00Z", 140.81)]
    let hourly = [bar("2026-12-23T20:30:00Z", 140.72), bar("2026-12-24T14:30:00Z", 142.57), bar("2026-12-24T15:30:00Z", 143.18), bar("2026-12-24T16:30:00Z", 142.37), bar("2026-12-24T17:30:00Z", 141.80), bar("2026-12-24T18:00:00Z", 140.85)]
    let r = Yahoo.rebuild(missingFrom: daily, hourly: hourly, tz: -18000, official: (at("2026-12-24T18:00:01Z"), 141.83))
    ok("a missing day gets its official close", r.count == 1 && r[0].t == at("2026-12-24T00:00:00Z") && r[0].c == 141.83 && r[0].o == 142.57, "\(r.first?.c ?? 0)")
    ok("after-hours trades are left out", near(r[0].l, 141.70, 1e-9) && r[0].v == 4, "\(r[0].l)")
    let older = Yahoo.rebuild(missingFrom: daily, hourly: hourly, tz: -18000, official: (at("2026-12-28T15:00:00Z"), 150))
    ok("an older missing day ends with its last regular bar", older.count == 1 && older[0].c == 141.80)
    ok("days that are there are not touched", Yahoo.rebuild(missingFrom: daily + [bar("2026-12-24T00:00:00Z", 1)], hourly: hourly, tz: -18000, official: nil).isEmpty)
}

func hoursTests() {
    func state(_ city: String, _ iso: String) -> (Bool, String) { let s = Markets.venues.first { $0.city == city }!.state(ISO8601DateFormatter().date(from: iso)!); return (s.open, s.text) }
    ok("New York opens at 9:30, winter and summer", state("New York", "2026-01-14T14:29:00Z").1 == "Opens in 1m" && state("New York", "2026-01-14T14:30:00Z") == (true, "Open, 6h 30m left") && state("New York", "2026-07-15T13:30:00Z").0 && !state("New York", "2026-07-15T20:00:00Z").0)
    ok("Tokyo stops for lunch", state("Tokyo", "2026-01-14T02:29:00Z").0 && state("Tokyo", "2026-01-14T02:30:00Z") == (false, "Lunch, back in 1h 0m") && state("Tokyo", "2026-01-14T03:30:00Z").0, state("Tokyo", "2026-01-14T02:30:00Z").1)
    ok("weekends follow local time", state("Tokyo", "2026-01-18T23:59:00Z").1 == "Opens in 1m" && state("New York", "2026-01-18T23:59:00Z").1 == "Closed, weekend")
}

func studyTests() {
    func d(_ c: [Double], from: Int = 0) -> [Candle] { c.enumerated().map { Candle(t: from + $0 * 86400, o: $1, h: $1, l: $1, c: $1, v: 1) } }
    let wave: [Double] = (0..<300).map { (i: Int) -> Double in 100 + 10 * sin(Double(i) / 5) }
    var doubled: [Double] = [100]
    for i in 1..<300 {
        let move: Double = wave[i] / wave[i - 1] - 1
        doubled.append(doubled[i - 1] * (1 + 2 * move))
    }
    let a = d(wave), twice = d(doubled)
    ok("a series correlates fully with itself", near(Study.correlation(a, a) ?? 0, 1, 1e-9)); ok("too little shared history gives no answer", Study.correlation(a, d(wave, from: 900 * 86400)) == nil)
    ok("beta of double moves is 2", near(Study.risk(twice, market: a, days: 252)?.beta ?? 0, 2, 0.01), "\(Study.risk(twice, market: a, days: 252)?.beta ?? 0)")
    let flat = Study.volatility(d([Double](repeating: 5, count: 60)), 20, days: 252); ok("a flat price has no volatility", flat.count == 40 && flat.allSatisfy { $0.v == 0 }, "\(flat.count)")
    let steps = Study.volatility(d((0..<60).map { $0 % 2 == 0 ? 100.0 : 101.0 }), 20, days: 252).last!.v; ok("volatility is yearly", abs(steps - 0.01 * 252.0.squareRoot()) < 0.006, "\(steps)")
    let m = Study.months([Candle(t: Day.time("2025-11-28"), o: 1, h: 1, l: 1, c: 100, v: 0), Candle(t: Day.time("2025-12-31"), o: 1, h: 1, l: 1, c: 110, v: 0), Candle(t: Day.time("2026-01-30"), o: 1, h: 1, l: 1, c: 99, v: 0)])
    ok("monthly changes cross the new year", m.count == 2 && near(m[0].change[11] ?? 0, 0.1) && near(m[1].change[0] ?? 0, -0.1) && m[1].change[1] == nil)
    let c = btc.prefix(400).map(\.c), q = Study.macd(c), i = 399; ok("MACD is the gap between its averages", near(q.line[i], TA.ema(c, 12)[i] - TA.ema(c, 26)[i]) && near(q.gap[i], q.line[i] - q.signal[i]) && q.signal[32].isNaN && q.signal[33].isFinite); ok("no readings from almost no history", Study.readings(Array(btc.prefix(10))).isEmpty && Study.readings(Array(btc.prefix(300))).count == 8, "\(Study.readings(Array(btc.prefix(300))).count)")
    ok("one name per ticker", Markets.ticker("btc") == "BTCUSD" && Markets.ticker("BTC-USD") == "BTCUSD" && Markets.ticker("^gspc") == "SPX" && Markets.ticker("nvda") == "NVDA" && Markets.asset("BTCUSD") == .crypto && Markets.asset("SPX") == .index && Markets.asset("GC1") == .future && Markets.asset("EURUSD") == .currency && Markets.asset("NVDA") == .stock)
}

func priceAlertTests() {
    let now = 1_800_000_000.0
    func q(_ last: Double, pct: Double = 0, age: Double = 5, delay: Int = 0) -> [String: Quote] { ["NVDA": Quote(symbol: "NVDA", last: last, chg: 0, pct: pct, ts: now - age, delay: delay, source: "")] }
    func fires(_ a: PriceAlert, _ q: [String: Quote]) -> Bool { !PriceAlerts.check([a], q, now: now).fired.isEmpty }

    ok("picks the direction itself", PriceAlert("NVDA", level: 150, now: 140).test == .above && PriceAlert("NVDA", level: 130, now: 140).test == .below)
    let up = PriceAlert("NVDA", .above, 150), low = PriceAlert("NVDA", .below, 130)
    ok("above: at or over, not under", fires(up, q(150)) && fires(up, q(151)) && !fires(up, q(149.99))); ok("below: at or under, not over", fires(low, q(130)) && fires(low, q(120)) && !fires(low, q(130.01)))
    ok("daily moves", fires(PriceAlert("NVDA", .upToday, 5), q(1, pct: 5)) && !fires(PriceAlert("NVDA", .upToday, 5), q(1, pct: 4.9)) && fires(PriceAlert("NVDA", .downToday, 5), q(1, pct: -6)) && !fires(PriceAlert("NVDA", .downToday, 5), q(1, pct: 6)))
    ok("old prices cannot set it off", !fires(up, q(200, age: 86400)) && fires(up, q(200, age: 25 * 60, delay: 15)) && !fires(up, q(0)) && !fires(up, [:]))

    var once = [up], count = 0; for p in [140.0, 151, 149, 152, 100, 160] { let r = PriceAlerts.check(once, q(p), now: now); once = r.alerts; count += r.fired.count }; ok("a one-time alert goes off once", count == 1 && !once[0].armed && once[0].fired == now)
    var again = [PriceAlert("NVDA", .above, 150, repeats: true)]; count = 0
    for p in [140.0, 151, 149.9, 150.1, 149.8, 150.2, 148, 151, 155] { let r = PriceAlerts.check(again, q(p), now: now); again = r.alerts; count += r.fired.count }
    ok("a repeating one ignores wobble around the level", count == 2, "\(count)")

    func p(_ s: String) -> String? { PriceAlerts.parse(s, ticker: "NVDA", now: 140)?.title }
    ok("understands what people type", p("150") == "NVDA rises to 150" && p("$1,250.50") == "NVDA rises to 1,250.50" && p("130") == "NVDA falls to 130" && p("> 130") == "NVDA rises to 130" && p("<150") == "NVDA falls to 150" && p("+5%") == "NVDA is up 5.0% today" && p("-3.5%") == "NVDA is down 3.5% today", "\(p("150") ?? "") \(p("$1,250.50") ?? "")")
    ok("and refuses what makes no sense", ["", "abc", "0", "-5", "0%", "500%", "1e40", "nan"].allSatisfy { p($0) == nil })
    let saved = try! JSONDecoder().decode([PriceAlert].self, from: JSONEncoder().encode(again)); ok("survives a restart", saved == again)
}

/// Every source behind the dashboard, live.
func widgetLive() async {
    func T<X>(_ n: String, _ f: () async throws -> X, _ show: (X) -> (Bool, String)) async {
        let t = Date(); do { let r = show(try await f()); ok(n, r.0, r.1 + String(format: "  %.1fs", -t.timeIntervalSinceNow)) } catch { ok(n, false, error.localizedDescription) }
    }
    let y = Yahoo.shared
    await T("company", { try await y.security("NVDA") }) { s in
        let results = s.quarters.count == 4 && s.nextEarnings != nil && s.numbers.count > 40
        let people = s.holders.count > 5 && !s.insiders.isEmpty && s.votes != nil && s.ratings.count > 10
        let votes = s.votes?.total ?? 0, next = Day.string(Int(s.nextEarnings ?? 0)), rating = s.ratings.first.map { "\($0.firm) \($0.to)" } ?? "no rating"
        return (s.type == "EQUITY" && results && people, "\(s.name), \(s.numbers.count) numbers, \(votes) votes, \(rating), next \(next)")
    }
    await T("fund", { try await y.security("SPY") }) { s in (s.isFund && s.holdings.count > 5 && s.sectors.count > 8 && s.fee != nil, "\(s.name) fee \(s.fee ?? 0) \(s.holdings[0].name) \(s.holdings[0].share), assets \(Fmt.money(s.assets))") }
    for (t, k) in [("BTCUSD", "CRYPTOCURRENCY"), ("SPX", "INDEX"), ("EURUSD", "CURRENCY"), ("GC1", "FUTURE")] { await T(t, { try await y.security(t) }) { ($0.type == k && $0.numbers["low52"] != nil, "\($0.name) \($0.exchange) \($0.numbers.count) numbers") } }
    do { _ = try await y.security("NOTREAL9"); ok("a made-up ticker is refused", false) } catch { ok("a made-up ticker is refused", true, error.localizedDescription) }
    await T("options", { try await y.options("NVDA", expiry: nil) }) { ($0.calls.count > 20 && $0.puts.count > 20 && $0.price > 0, "\($0.expiries.count) dates, \($0.calls.count) calls, price \($0.price)") }
    await T("options, later date", { () async throws -> (Int, OptionChain) in
        let a = try await y.options("SPY", expiry: nil), d: Int = a.expiries[5]
        let later = try await y.options("SPY", expiry: d)
        return (d, later)
    }) { (d: Int, c: OptionChain) -> (Bool, String) in
        let day = Day.string(d)
        return (c.expiry == d && !c.calls.isEmpty, "\(day) \(c.calls.count)")
    }
    await T("peers", { try await y.peers("NVDA") }) { ($0.count >= 3, $0.joined(separator: " ")) }
    await T("search", { try await y.find("bitcoin") }) { r in (r.contains { $0.ticker == "BTCUSD" }, r.map { "\($0.ticker) \($0.type)" }.joined(separator: ", ")) }
    await T("dividends", { try await y.dividends("KO") }) { ($0.count > 30, "\($0.count), last \(Day.string($0.last!.t)) \($0.last!.amount)") }
    // The source limits how often it can be read, so after many test runs it may refuse. That is not a fault in the app.
    if let week = try? await Economy.week() { ok("economic calendar", week.count > 10, "\(week.count), \(week[0].place) \(week[0].title)") } else { print("  not tested: economic calendar, its source is busy") }
    await T("yield curve", { try await Economy.yields() }) { c in
        let rates = c.now.points.map { "\($0.label) \($0.rate)" }.joined(separator: " "), month = c.month?.day ?? "-", year = c.year?.day ?? "-"
        return (c.now.points.count == 11 && c.month != nil && c.year != nil, "\(c.now.day) \(rates) | \(month) \(year)")
    }
    await T("earnings calendar", { try await Economy.reports() }) { ($0.count > 3, "\($0.count), \($0.prefix(4).map { "\($0.day) \($0.ticker)" }.joined(separator: ", "))") }
    await T("new listings", { try await Economy.listings() }) { (!$0.isEmpty, "\($0.count), \($0.first?.name ?? "")") }
    for t in ["BTCUSD", "SOLUSD", "DOGE-USD", "ADA-USD"] {
        do {
            let book = try await CoinBook.book(t), trades = try await CoinBook.trades(t), gap = book.asks[0].price - book.bids[0].price
            ok("\(t) order book", book.bids.count > 50 && book.asks.count > 50 && gap > 0 && trades.count > 20, "gap \(Fmt.price(gap)), \(trades.count) trades")
        } catch { ok("\(t) order book", false, error.localizedDescription) }
    }
    do {
        let from = Int(Date().timeIntervalSince1970) - 6 * 365 * 86400
        let nvidia = try await y.chart("NVDA", from: from).candles, market = try await y.chart("SPY", from: from).candles
        let risk = Study.risk(nvidia, market: market, days: 252), beta = risk?.beta ?? 0, together = Study.correlation(nvidia, market) ?? 0
        ok("beta and correlation of a real stock make sense", beta > 0.8 && beta < 4 && together > 0.3, "beta \(Fmt.num(beta)), correlation \(Fmt.num(together)), volatility \(Fmt.pct(risk?.volatility))")
        ok("months and indicators of a real stock", Study.months(nvidia).count >= 6 && Study.readings(nvidia).count >= 7)
    } catch { ok("studies", false, error.localizedDescription) }
}
