import GroatCore
import AppKit
import SwiftUI
import UserNotifications

enum Page: String, CaseIterable, Identifiable { case dashboard, markets, chart, flow, signals, bot, scanner, lab, research, screener, backtests, reports, alerts, settings
    var id: String { rawValue }
    var title: String { switch self { case .dashboard: "Dashboard"; case .markets: "Markets"; case .chart: "Charts"; case .flow: "Order flow"; case .signals: "Signals"; case .bot: "Paper bot"; case .scanner: "Scanner"; case .lab: "Strategy lab"; case .research: "Research"; case .screener: "Screener"; case .backtests: "Backtests"; case .reports: "Reports"; case .alerts: "Alerts"; case .settings: "Settings" } }
    var code: String { switch self { case .dashboard: "HOME"; case .markets: "MKT"; case .chart: "GP"; case .flow: "FLOW"; case .signals: "SIG"; case .bot: "BOT"; case .scanner: "SCAN"; case .lab: "LAB"; case .research: "FA"; case .screener: "EQS"; case .backtests: "BT"; case .reports: "RPT"; case .alerts: "ALRT"; case .settings: "SET" } }
    var icon: String { switch self { case .dashboard: "rectangle.3.group"; case .markets: "globe"; case .chart: "chart.xyaxis.line"; case .flow: "square.stack.3d.up"; case .signals: "dot.radiowaves.left.and.right"; case .bot: "cpu"; case .scanner: "list.number"; case .lab: "ruler"; case .research: "building.columns"; case .screener: "line.3.horizontal.decrease"; case .backtests: "clock.arrow.circlepath"; case .reports: "doc.text"; case .alerts: "bell"; case .settings: "gearshape" } }
    var about: String { switch self { case .dashboard: "Your own layout of widgets"; case .markets: "World markets, news and a BTC forecast"; case .chart: "Two years of daily candles for any ticker"; case .flow: "BTC order book, open interest, liquidations"; case .signals: "BTC signals with their track record"; case .bot: "A bot trading pretend money"; case .scanner: "Daily S&P 500 ranking"; case .lab: "Trendlines, patterns, strategy test"; case .research: "Company financials"; case .screener: "US stock screener and market map"; case .backtests: "QuantConnect's engine on this Mac"; case .reports: "AI-written stock reports"; case .alerts: "Your price alerts, and everything that was flagged"; case .settings: "Models, keys, watchlists" } }
    static let groups: [(String, [Page])] = [("Markets", [.dashboard, .markets, .chart]), ("Crypto", [.flow, .signals, .bot]), ("Stocks", [.scanner, .lab, .research, .screener]), ("Studies", [.backtests, .reports]), ("App", [.alerts, .settings])] }

struct Prefs: Codable, Equatable {
    var stocks = ["NVDA", "TSLA", "PLTR", "AMD", "AAPL", "MSFT", "META", "GOOGL", "AMZN", "AVGO", "MSTR", "COIN"], lab = ["SPY", "QQQ", "NVDA", "TSLA", "AAPL", "BTC-USD"], research = ["NVDA", "MSFT", "AAPL", "AMZN", "META"]
    var debater: ModelRef?, writer: ModelRef?, customURL = "", contact = "", notify = false, menuBar = true, forecast = true, welcomed = false, sidebar = true, page = "dashboard"
    init() {}
    init(from d: Decoder) throws { let c = try d.container(keyedBy: CodingKeys.self); self.init(); func g<V: Decodable>(_ k: CodingKeys, _ v: inout V) { if let x = try? c.decode(V.self, forKey: k) { v = x } }; g(.stocks, &stocks); g(.lab, &lab); g(.research, &research); debater = try? c.decode(ModelRef.self, forKey: .debater); writer = try? c.decode(ModelRef.self, forKey: .writer); g(.customURL, &customURL); g(.contact, &contact); g(.notify, &notify); g(.menuBar, &menuBar); g(.forecast, &forecast); g(.welcomed, &welcomed); g(.sidebar, &sidebar); g(.page, &page) } }

struct Work: Equatable { var text = "", part: Double? }
struct HeatData { var cols: [Flow.Column] = [], top: Float = 1 }

@MainActor @Observable final class Desk {
    var prefs = Paths.load(Prefs.self, "settings.json") ?? Prefs() { didSet { if prefs != oldValue { Paths.save(prefs, "settings.json") } } }
    var page = Page.markets { didSet { prefs.page = page.rawValue } }
    var welcome = false
    /// Live prices, and the slower-moving details (day range, market value) that only Yahoo has.
    var quotes: [String: Quote] = [:]
    var details: [String: Quote] = [:]
    let boards = Boards()
    let library = Library()
    var priceAlerts = Paths.load([PriceAlert].self, "price-alerts.json") ?? [] { didSet { if priceAlerts != oldValue { Paths.save(priceAlerts, "price-alerts.json") } } }
    var holdings = Paths.load([Holding].self, "portfolio.json") ?? [] { didSet { if holdings != oldValue { Paths.save(holdings, "portfolio.json") } } }
    /// The ticker to make a price alert for, while that sheet is open.
    var alertFor: String?
    var tick: [String: (dir: Int, at: Double)] = [:]
    var world: [String: Quote] = [:]
    var stories: [Story] = []
    var problems: [String: String] = [:]
    var work: [String: Work] = [:]
    var failed: [String: String] = [:]
    var btcRange = "1D"
    var btc: [String: [Candle]] = [:]
    var forecast: Forecaster.Result?
    var flow = Flow.State()
    var heat = HeatData()
    var flowStep = 60
    var signals: Signals.Report?
    var signalCandles: [String: [Candle]] = [:]
    var rates: [Signals.Rate] = []
    var bot = Paths.load(PaperBot.self, "bot.json") ?? PaperBot() { didSet { Paths.save(bot, "bot.json") } }
    var botPrices: [String: Double] = [:]
    var botTest: PaperBot.Backtest?
    var scan: Ranking.Output?
    var labCharts: [Trend.Chart] = []
    var labAt = 0.0
    var labTests: [String: Trend.Test] = [:]
    var companies: [String: Research.Company] = [:]
    var researchPick: String?
    var rows: [Screener.Row] = []
    var rowsAt = 0.0
    var saved = Paths.load([Screener.Saved].self, "screens.json") ?? [] { didSet { Paths.save(saved, "screens.json") } }
    var studies: [String: Lean.Result] = [:]
    var reports: [StockReport] = []
    var reportPick: String?
    var ranking: [RankRow] = Paths.load([RankRow].self, "reports/ranking.json") ?? []
    var alerts: [Alert] = []
    var unseen = 0
    var toasts: [Alert] = []
    var models: Set<String> = []
    var pulling: [String: Work] = [:]
    var focus = 0
    var symbol = "NVDA"
    var chart: (candles: [Candle], rebuilt: [Int], name: String)?
    var chartNews: [Story] = []
    private let engine = Flow()
    private var jobs: [String: Task<Void, Never>] = [:]
    private var forecaster: Forecaster?
    private var activity: NSObjectProtocol?
    private var hourly: [String: [Candle]] = [:]
    private var started = false
    private var observer: NSObjectProtocol?
    static let yahooRows = Markets.indices + Markets.macro

    // MARK: Running things
    func start() { guard !started else { return }; started = true
        page = Page(rawValue: prefs.page) ?? .dashboard; welcome = !prefs.welcomed; alerts = Store.shared.alerts(); reports = Reports.saved(); models = LocalAI.shared.onDisk(); scan = Paths.load(Ranking.Output.self, "scanner.json"); botTest = Paths.load(PaperBot.Backtest.self, "bot-test.json"); rates = Paths.load([Signals.Rate].self, "rates.json") ?? []; forecast = Paths.load(Forecaster.Result.self, "forecast.json"); labCharts = Paths.load([Trend.Chart].self, "lab.json") ?? []; labAt = Date().timeIntervalSince1970 - Paths.age("lab.json"); rows = Paths.load([Screener.Row].self, "screen.json") ?? []; rowsAt = Date().timeIntervalSince1970 - Paths.age("screen.json")
        for s in prefs.research { if let c = Paths.load(Research.Company.self, "research/\(s).json"), c.currency != nil { companies[s] = c } }; for s in prefs.lab { labTests[s] = Paths.load(Trend.Test.self, "lab/\(s).json") }; for s in Lean.strategies { studies[s.id] = Paths.load(Lean.Result.self, "backtests/\(s.id)-BTC-USDT.json") }
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Recording market data and running the paper bot")
        observer = NotificationCenter.default.addObserver(forName: Store.posted, object: nil, queue: .main) { [weak self] n in guard let a = n.object as? Alert else { return }; MainActor.assumeIsolated { self?.received(a) } }
        Task { await engine.start() }
        every("crypto", 5) { d in let q = try await Exchanges.krakenQuotes(); d.put(q); d.checkPriceAlerts(); d.problems["Kraken"] = q.count < 4 ? "some prices are missing" : nil }
        every("yahoo", 30) { d in try await d.loadQuotes() }
        every("news", 120) { d in let r = await News.latest(d.prefs.stocks); if !r.stories.isEmpty { d.stories = r.stories }; d.problems["News"] = r.down.count >= 3 ? "no answer from \(r.down.joined(separator: ", "))" : nil }
        every("btc", 45) { d in try await d.loadBTC() }
        every("flow", 2) { d in d.flow = await d.engine.state() }
        every("heat", 10) { d in if d.page == .flow || d.heat.cols.isEmpty || d.boards.shows(.orderflow) { await d.loadHeat() } }
        every("signals", 30) { d in try await d.loadSignals() }
        every("bot", 15) { d in try await d.runBot() }
        every("forecast", 60) { d in try await d.runForecast() }
        every("clock", 20) { d in d.schedule() } }
    func stop() async { boards.flush(); if let observer { NotificationCenter.default.removeObserver(observer) }; await engine.stop(); await LocalAI.shared.stop() }
    private func every(_ n: String, _ s: Double, _ f: @escaping @MainActor (Desk) async throws -> Void) { jobs["loop." + n] = Task { [weak self] in let names = ["crypto": "Kraken", "yahoo": "Yahoo", "btc": "BTC chart", "signals": "OKX", "bot": "Bot prices", "forecast": "Forecast"]; while !Task.isCancelled { guard let self else { return }; do { try await f(self); if let k = names[n], n != "crypto", n != "yahoo" { self.problems[k] = nil } } catch is CancellationError { } catch { if let k = names[n] { self.problems[k] = error.localizedDescription } }; try? await Task.sleep(for: .seconds(s)) } } }
    /// One run at a time per job, with progress and errors the pages can show.
    func run(_ n: String, _ text: String, _ f: @escaping @MainActor () async throws -> Void) { guard work[n] == nil else { return }; work[n] = Work(text: text); failed[n] = nil; jobs[n] = Task { do { try await f() } catch is CancellationError { } catch let e as URLError where e.code == .cancelled { } catch { failed[n] = error.localizedDescription }; work[n] = nil; jobs[n] = nil } }
    func cancel(_ n: String) { jobs[n]?.cancel() }
    private func note(_ n: String, _ t: String, _ p: Double? = nil) { if work[n] != nil { work[n] = Work(text: t, part: p) } }
    private func received(_ a: Alert) { alerts.insert(a, at: 0); if alerts.count > 200 { alerts.removeLast() }; if page != .alerts { unseen += 1 }; toasts.append(a); if toasts.count > 3 { toasts.removeFirst() }; Task { try? await Task.sleep(for: .seconds(9)); toasts.removeAll { $0.id == a.id } }
        if Self.canNotify, prefs.notify || a.kind == Self.priceAlert, !NSApp.isActive { let c = UNMutableNotificationContent(); c.title = a.kind.capitalized; c.body = a.text; c.sound = .default; UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "\(a.id)", content: c, trigger: nil)) } }
    func askNotifications() { UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { ok, _ in Task { @MainActor in self.prefs.notify = ok } } }

    /// Things that happen at set times, New York time.
    private func schedule() { let n = Day.newYork(), now = Date().timeIntervalSince1970, open = n.weekday && (570...965).contains(n.minute)
        let made = scan.map { Day.newYork(Date(timeIntervalSince1970: $0.listing.made)) }; if scan == nil || (n.weekday && ((n.minute >= 540 && made!.day != n.day) || (n.minute >= 985 && (made!.day != n.day || made!.minute < 970)))) { if failed["scanner"] == nil || Int(now) % 1800 < 25 { runScan() } }
        if now - labAt > 3600 { runLab() }; if now - rowsAt > (open ? 900 : 43200) { runScreen() }
        for s in prefs.research where now - (companies[s]?.made ?? 0) > 72000 { loadCompany(s, quiet: true); break }
        if Paths.age("rates.json") > 7 * 86400 || Paths.age("bot-test.json") > 7 * 86400 { runHistory() }
        if n.minute >= 1200 { let day = Day.newYorkMidnight(), f = bot.fills.filter { $0.t >= day }, g = bot.closed.filter { $0.closed >= day }.reduce(0) { $0 + $1.profit }; Store.shared.alert("bot", "Evening summary", "\(f.count) fills today, fees $\(Fmt.num(f.reduce(0) { $0 + $1.fee })), closed profit \(g < 0 ? "-" : "+")$\(Fmt.num(abs(g))), account worth $\(Fmt.num(bot.value(botPrices)))", key: "evening" + n.day) } }

    // MARK: Data
    /// Takes new prices in one go, and only if something on screen would change: every assignment makes SwiftUI redraw.
    private func put(_ q: [String: Quote]) {
        let now = Date().timeIntervalSince1970; var next = quotes, flashes = tick, changed = false
        for (k, v) in q {
            if let o = next[k] {
                if o.last == v.last, o.chg == v.chg, o.pct == v.pct, o.name == v.name, Int(o.ts / 60) == Int(v.ts / 60) { continue }
                if o.last != v.last { flashes[k] = (v.last > o.last ? 1 : -1, now) }
            }
            next[k] = v; changed = true
        }
        if changed { tick = flashes; quotes = next }
    }
    /// Tickers beyond the fixed lists that something on screen, an alert or the portfolio needs.
    var extras: [String] { boards.wanted.union(priceAlerts.filter { $0.armed || $0.repeats }.map(\.ticker)).union(holdings.map(\.ticker)).union(holdings.compactMap { pair(details[$0.ticker]?.currency) }).sorted() }
    /// The exchange rate needed to show an amount in dollars, or nil for dollars.
    private func pair(_ currency: String?) -> String? { let c = Research.major(currency ?? "USD").0; return c == "USD" ? nil : Markets.ticker(c + "USD=X") }
    /// An amount in a ticker's own currency, in dollars. Nil until the exchange rate has arrived.
    func dollars(_ amount: Double, _ ticker: String) -> Double? {
        guard let c = details[ticker]?.currency, let p = pair(c) else { return amount }
        return quotes[p].map { amount * Research.major(c).1 * $0.last }
    }
    /// Fetches prices now if something just asked for a ticker that has none.
    func wantPrices() { if extras.contains(where: { details[$0] == nil }) { Task { try? await loadQuotes() } } }
    func loadQuotes() async throws { let S = prefs.stocks, more = extras, want = Array(Set(Self.yahooRows.map(\.feed) + S + Markets.countries.values + more.map(Markets.feed)))
        do { let r = try await Yahoo.shared.quotes(want); var o: [String: Quote] = [:]; for i in Self.yahooRows { o[i.ticker] = r[i.feed] }; for s in S { o[s] = r[s] }
            var full = details; for s in more { full[s] = r[Markets.feed(s)]; if !Markets.crypto.contains(where: { $0.ticker == s }), let q = r[Markets.feed(s)] { o[s] = q } }; for (s, q) in o { full[s] = q }; if full != details { details = full }      // Kraken's prices for the four main coins are fresher
            if let k = Keychain.get("finnhub") { let f = await Markets.finnhub(S, k); for (s, q) in f { var q = q; q.name = o[s]?.name ?? s; o[s] = q }; problems["Finnhub"] = f.isEmpty ? "no prices; check the key in Settings" : nil } else { problems["Finnhub"] = nil }
            if let k = Keychain.get("fred") { do { o["USGG10YR"] = try await Markets.fred(k); problems["FRED"] = nil } catch { problems["FRED"] = error.localizedDescription } } else { problems["FRED"] = nil }
            put(o); checkPriceAlerts(); let now = Date().timeIntervalSince1970; world = Markets.countries.compactMapValues { r[$0] }.filter { now - $0.value.ts < 5 * 86400 }; let miss = (Self.yahooRows.map(\.ticker) + S).filter { o[$0] == nil }; problems["Yahoo"] = miss.isEmpty ? nil : "no price for \(miss.joined(separator: ", "))"
        } catch { problems["Yahoo"] = error.localizedDescription } }
    static let ranges: [(String, Int, Int)] = [("1D", 5, 288), ("5D", 15, 480), ("1M", 60, 720), ("6M", 1440, 182), ("1Y", 1440, 365)]
    func loadBTC() async throws { let r = btcRange, x = Self.ranges.first { $0.0 == r }!; btc[r] = Array(try await Exchanges.kraken(x.1).suffix(x.2)) }
    func setRange(_ r: String) { btcRange = r; Task { do { try await loadBTC(); problems["BTC chart"] = nil } catch { problems["BTC chart"] = error.localizedDescription } } }
    private func runForecast() async throws { guard prefs.forecast, Date().timeIntervalSince1970 - (forecast?.made ?? 0) > 600 else { return }; let c = try await Exchanges.kraken(5).closed(step: 300); if forecaster == nil { forecaster = try await Task.detached { try Forecaster(file: Paths.resources.appendingPathComponent("forecast.bin")) }.value }; let f = forecaster!; if let r = await Task.detached(priority: .utility, operation: { f.run(c) }).value { forecast = r; Paths.save(r, "forecast.json") } }
    func loadHeat() async { let s = flowStep, e = engine, c = await Task.detached { e.heat(step: s, count: s == 60 ? 240 : 400) }.value; guard s == flowStep else { return }; let v = c.flatMap { $0.cells.map { abs($0.size) } }.sorted(); heat = HeatData(cols: c, top: v.isEmpty ? 1 : max(v[Int(Double(v.count - 1) * 0.985)], 0.5)) }
    private func loadSignals() async throws { async let a = Exchanges.okx("BTC-USDT", step: 300, count: 400), b = Exchanges.okx("BTC-USDT", step: 3600, count: 600), c = Exchanges.okx("BTC-USDT", step: 86400, count: 300); let (m, h, d) = try await (a, b, c); signalCandles = ["5m": m, "1h": h, "1d": d]
        guard let r = await Task.detached(operation: { Signals.build(m5: m.closed(step: 300), h1: h.closed(step: 3600), d1: d.closed(step: 86400)) }).value else { return }; signals = r
        if let s = r.agree { Store.shared.alert("signals", "All 3 agree", "All 3 indicators say \(s.rawValue) with BTC at \(Fmt.num(r.close, 0))", key: "agree" + r.parts.map { "\($0.candle ?? 0)" }.joined(separator: "-")) }; if let l = r.scores.last, l.score == 3, r.scores.dropLast().last?.score != 3 { Store.shared.alert("signals", "Score 3", "Score 3 \(l.side > 0 ? "long" : "short") at \(Fmt.num(r.close, 0)), stop \(Fmt.num(r.stop, 0))", key: "score\(l.t)") } }
    private func runBot() async throws { let p = try await Exchanges.okxTickers(); botPrices = p; let now = Int(Date().timeIntervalSince1970); for x in PaperBot.pairs where (hourly[x]?.last?.t ?? 0) + 7200 <= now { hourly[x] = try await Exchanges.okx(x, step: 3600, count: 600).closed(step: 3600) }; var b = bot; let was = b.fills.count; b.check(prices: p, candles: hourly); if b.fills.count != was || b.lastSignal != bot.lastSignal { bot = b }; for f in b.fills.dropFirst(was) { Store.shared.alert("bot", f.buy ? "Paper buy" : "Paper sell", "\(f.pair.replacingOccurrences(of: "-", with: "/")): \(f.buy ? "bought" : "sold") $\(Fmt.num(f.cost)) at \(Fmt.price(f.price)) with pretend money") } }
    func resetBot() { bot = PaperBot() }
    func runHistory() { run("history", "Testing 2 years of candles") { [self] in var all: [String: [Candle]] = [:]; for (i, x) in PaperBot.pairs.enumerated() { note("history", "Downloading 2 years of \(x) candles", Double(i) / 3); all[x] = try await Exchanges.hourly(x, days: 745) }; let A = all, from = Int(Date().timeIntervalSince1970) / 86400 * 86400 - 730 * 86400; let r = await Task.detached { (Signals.hitRates(A["BTC-USDT"]!.filter { $0.t >= from }), PaperBot.backtest(A, from: from).result) }.value; rates = r.0; botTest = r.1; Paths.save(r.0, "rates.json"); Paths.save(r.1, "bot-test.json") } }
    func runScan() { run("scanner", "Getting S&P 500 prices") { [self] in let n = Double(Screener.sp500.count); scan = try await Ranking.run { k in if k % 10 == 0 { Task { @MainActor in self.note("scanner", "Getting S&P 500 prices", Double(k) / n) } } }; if let r = scan?.rsi { for i in rows.indices { rows[i].rsi = r[rows[i].s] ?? rows[i].rsi } } } }
    func runLab() { run("lab", "Scanning the watchlist") { [self] in labAt = Date().timeIntervalSince1970; var out: [Trend.Chart] = []; let from = Int(labAt) - 900 * 86400
        for s in prefs.lab { let c = s.hasSuffix("-USD"); if let d = try? await Yahoo.shared.daily(s, from: from, repair: !c).candles, let x = Trend.analyse(Day.settled(d, crypto: c), symbol: s, tf: "1d") { out.append(x) }; if let h = try? await Yahoo.shared.chart(s, range: "60d", interval: "1h"), let x = Trend.analyse(h.candles.closed(step: 3600), symbol: s, tf: "1h") { out.append(x) } }
        guard !out.isEmpty else { throw FeedError("No prices arrived") }; labCharts = out; Paths.save(out, "lab.json"); for c in out { for f in c.signals where f.age == 0 { Store.shared.alert("lab", f.signal, "\(c.symbol) \(c.tf): \(f.signal) at \(Fmt.price(f.level))", key: "lab\(c.symbol)\(c.tf)\(f.signal)\(f.t)") } } } }
    func testLab(_ s: String) { run("test \(s)", "Testing 240 settings") { [self] in let c = s.hasSuffix("-USD"), d = try await Yahoo.shared.daily(s, from: Int(Date().timeIntervalSince1970) - (365 * 5 + 200) * 86400, repair: !c).candles; guard let t = await Task.detached(operation: { Trend.test(Day.settled(d, crypto: c), symbol: s) }).value else { throw FeedError("\(s) needs at least 5 years of prices") }; labTests[s] = t; Paths.save(t, "lab/\(s).json") } }
    func loadCompany(_ s: String, quiet: Bool = false) { let who = prefs.contact; run(quiet ? "company" : "company \(s)", "Loading \(s)") { [self] in companies[s] = try await Research.company(s, contact: who.isEmpty ? nil : who) } }
    func runScreen() { run("screener", "Getting \(Screener.universe.count) prices") { [self] in let r = try await Screener.rows(rsi: scan?.rsi ?? [:]); rows = r; rowsAt = Date().timeIntervalSince1970; Paths.save(r, "screen.json")
        for i in saved.indices { let now = Set(Screener.apply(saved[i].filter, r).map(\.s)), old = Set(saved[i].members); for (w, x) in [("entered", now.subtracting(old)), ("left", old.subtracting(now))] where !x.isEmpty { Store.shared.alert("screener", "Screen \(w)", "\(saved[i].name): \(x.sorted().prefix(12).joined(separator: ", "))\(x.count > 12 ? " and \(x.count - 12) more" : "") \(w)") }; saved[i].members = now.sorted() } } }
    func study(_ s: Lean.Strategy) { run("study", "Preparing candles") { [self] in studies[s.id] = try await Lean.study(s, pair: "BTC-USDT") { k, n in Task { @MainActor in self.note("study", "Backtest \(k) of \(n)", Double(k) / Double(n)) } } } }
    var model: ModelRef? { prefs.debater }
    func report(_ list: [String]) { guard let a = prefs.debater else { page = .settings; return }; let b = prefs.writer ?? a, who = prefs.contact, url = prefs.customURL
        run("report", "Starting") { [self] in for s in list { let r = try await Reports.write(s, debater: a, writer: b, contact: who.isEmpty ? nil : who, customURL: url) { t in Task { @MainActor in self.note("report", "\(s): \(t)") } }; reports.removeAll { $0.symbol == s }; reports.insert(r, at: 0); Store.shared.alert("reports", "Report ready", "\(r.name): rated \(r.rating) by the model") }
            if reports.count > 1 { note("report", "Ranking the reports"); ranking = try await Reports.rank(Array(reports.prefix(5)), model: b, customURL: url) } } }
    func deleteReport(_ s: String) { try? FileManager.default.removeItem(at: Paths.file("reports/\(s).json")); reports.removeAll { $0.symbol == s }; ranking.removeAll { $0.symbol == s }; Paths.save(ranking, "reports/ranking.json"); reportPick = nil }

    // MARK: Models
    func pull(_ n: String, use: Bool = true) { guard pulling[n] == nil else { return }; pulling[n] = Work(text: "Starting", part: 0); failed["model"] = nil; jobs["pull " + n] = Task { do { try await LocalAI.shared.pull(n) { p, t in Task { @MainActor in if self.pulling[n] != nil { self.pulling[n] = Work(text: t, part: p) } } }; models = LocalAI.shared.onDisk(); if use, prefs.debater == nil { prefs.debater = ModelRef(.local, n) } } catch { if !Task.isCancelled { failed["model"] = error.localizedDescription } }; pulling[n] = nil } }
    func stopPull(_ n: String) { jobs["pull " + n]?.cancel(); pulling[n] = nil }
    func remove(_ n: String) { Task { do { try await LocalAI.shared.remove(n); models = LocalAI.shared.onDisk(); if prefs.debater == ModelRef(.local, n) { prefs.debater = nil }; if prefs.writer == ModelRef(.local, n) { prefs.writer = nil } } catch { failed["model"] = error.localizedDescription } } }

    // MARK: Going places
    /// From the sidebar. Choosing the dashboard again closes a widget shown on its own.
    func visit(_ p: Page) { if p == .dashboard { boards.spotlight = nil }; page = p }
    func open(_ s: String) { let t = s.uppercased(); symbol = t; page = .chart; chart = nil; chartNews = []; failed["chart"] = nil; jobs["chart"]?.cancel(); work["chart"] = nil; let feed = Markets.feed(t)
        run("chart", "Loading \(t)") { [self] in do { let now = Int(Date().timeIntervalSince1970), d = try await Yahoo.shared.daily(feed, from: now - (730 + 320) * 86400, repair: !feed.hasSuffix("-USD")); guard symbol == t else { return }; chart = (d.candles, d.rebuilt, Screener.universe.first { $0.s == t }?.name ?? quotes[t]?.name ?? t) } catch { if symbol == t { throw FeedError("No prices were found for \(t). Check the ticker.") } }
            if let n = try? await Yahoo.shared.headlines(feed, 8), symbol == t { chartNews = n } } }
    /// Opens the page an alert came from. "chart:NVDA" is a chart.
    func go(_ p: String) { if p.hasPrefix("chart:") { open(String(p.dropFirst(6))) } else if let x = Page(rawValue: p) { page = x } }

    // MARK: Price alerts
    static let priceAlert = "Price alert"
    /// macOS only lets a packaged app show notifications. During development there is no package.
    private static let canNotify = Bundle.main.bundleIdentifier != nil
    private func checkPriceAlerts() {
        guard !priceAlerts.isEmpty else { return }
        let r = PriceAlerts.check(priceAlerts, quotes); if r.alerts != priceAlerts { priceAlerts = r.alerts }
        for (a, q) in r.fired { Store.shared.alert("chart:" + a.ticker, Self.priceAlert, PriceAlerts.message(a, q)) }
    }
    /// Adds an alert, and asks macOS once whether it may show notifications.
    func add(_ a: PriceAlert) {
        priceAlerts.append(a); wantPrices(); guard Self.canNotify else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }
    /// "NVDA GP", "NVDA OMON", "NVDA ALRT 130", or a page or widget code such as "FLOW" or "ECO".
    /// Returns what to tell the user when it makes no sense.
    func command(_ s: String) -> String? {
        let p = s.uppercased().split(separator: " ").map(String.init); guard let a = p.first else { return nil }
        if p.count == 1 {
            if let g = Page.allCases.first(where: { ($0.code == a || $0.title.uppercased() == a) && $0 != .chart }) { page = g; return nil }
            if !Screener.universe.contains(where: { $0.s == a }), let k = WidgetKind.named(a) { spot(k, nil); return nil }
        }
        guard a.count <= 12, a.allSatisfy({ $0.isLetter || $0.isNumber || "-.^=".contains($0) }) else { return "Type a ticker and a code, like NVDA GP" }
        guard p.count > 1 else { if page == .dashboard { boards.pick(Markets.ticker(a), .gold); wantPrices() } else { open(a) }; return nil }
        if p[1] == "ALRT" || p[1] == "ALERT" { return alertCommand(Markets.ticker(a), p.dropFirst(2).joined()) }
        guard p.count == 2 else { return "Type a ticker and a code, like NVDA GP" }
        switch p[1] {
        case "GP": open(a)
        case "FA": researchPick = a; page = .research; if companies[a] == nil { loadCompany(a) }
        case "RPT": page = .reports; if reports.contains(where: { $0.symbol == a }) { reportPick = a } else if prefs.debater != nil { report([a]) }
        default:
            guard let k = WidgetKind.named(p[1]), k.info.shows != nil else { return "Unknown code. Try GP, DES, ANR, ERN, OMON or CN" }
            spot(k, Markets.ticker(a))
        }
        return nil
    }
    /// Shows one widget on the whole page, without adding it to the dashboard.
    func spot(_ k: WidgetKind, _ ticker: String?) { page = .dashboard; boards.show(k, ticker); wantPrices() }
    private func alertCommand(_ ticker: String, _ level: String) -> String? {
        if level.isEmpty { alertFor = ticker; return nil }
        guard let a = PriceAlerts.parse(level, ticker: ticker, now: (quotes[ticker] ?? details[ticker])?.last) else { return quotes[ticker] == nil ? "Type NVDA ALRT > 130, or open its chart first" : "Type a price or a change, like NVDA ALRT 130 or NVDA ALRT -5%" }
        add(a); Store.shared.alert("alerts", "Alert set", a.title); return nil
    }
}
