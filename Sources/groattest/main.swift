import GroatCore
import Foundation

/// Compares the Swift engines with results saved from the original Python tools.
var fails = 0
func ok(_ name: String, _ pass: Bool, _ note: String = "") { print(pass ? "  ok   " : "  FAIL ", name, note); if !pass { fails += 1 } }
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
func J(_ n: String) -> [String: Any] { try! JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("Tests/Fixtures/\(n).json"))) as! [String: Any] }
func D(_ x: Any?) -> Double { (x as? NSNumber)?.doubleValue ?? .nan }
func rows(_ x: Any?) -> [Candle] { (x as! [[Any]]).compactMap { Candle(row: $0.map(D)) } }
func near(_ a: Double, _ b: Double, _ tol: Double = 1e-6) -> Bool { (a.isNaN && b.isNaN) || abs(a - b) <= tol * max(1, abs(b)) }
func I(_ x: Any?) -> Int? { (x as? NSNumber)?.intValue }
let only = CommandLine.arguments.dropFirst().first
func section(_ n: String, _ f: () -> Void) { if only == nil || only == n { print(n); f() } }

let btc = { () -> [Candle] in rows(try! JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("Tests/Fixtures/btc1h.json")))) }()

section("indicators") {
    let j = J("ta"), d = Array(btc.prefix(400)), c = d.map(\.c), b = TA.bands(c, 20, 2)
    for (n, a) in [("atr14", TA.atr(d, 14)), ("ema20", TA.ema(c, 20)), ("rsi14", TA.rsi(c, 14)), ("bbu", b.upper), ("bbl", b.lower)] { ok(n, zip(a, j[n] as! [Any]).allSatisfy { near($0, D($1)) }) }
}
section("signals") {
    let j = J("signals"), i = j["in"] as! [String: Any], o = j["out"] as! [String: Any]; let r = Signals.build(m5: rows(i["5m"]), h1: rows(i["1h"]), d1: rows(i["1d"]))!
    let w = o["waves"] as! [String: Any], wt = w["trades"] as! [[String: Any]]
    ok("wave trades", r.waves.trades.count == wt.count && zip(r.waves.trades, wt).allSatisfy { a, b in a.t == I(b["t"]) && a.side.rawValue == b["side"] as? String && near(a.stop, D(b["stop"])) && zip(a.targets, b["targets"] as! [Any]).allSatisfy { near($0, D($1)) } && zip(a.hit, b["hit"] as! [Any]).allSatisfy { $0 == I($1) } && a.status == b["status"] as? String })
    ok("wave band", zip(r.waves.band, w["band"] as! [[Any]]).allSatisfy { near($0.value, D($1[1])) && $0.side == I($1[2]) })
    let l = o["liquidity"] as! [String: Any], lp = l["pools"] as! [[String: Any]], lr = l["reversals"] as! [[String: Any]]
    ok("pools", r.liquidity.pools.count == lp.count && zip(r.liquidity.pools, lp).allSatisfy { a, b in a.t == I(b["t"]) && near(a.price, D(b["price"])) && near(a.vol, D(b["vol"])) && a.swept == I(b["swept"]) && a.reversal == I(b["reversal"]) }, "\(r.liquidity.pools.count) vs \(lp.count)")
    if ProcessInfo.processInfo.environment["V"] != nil { for (a, b) in zip(r.liquidity.pools, lp) where a.reversal != I(b["reversal"]) || a.t != I(b["t"]) || !near(a.vol, D(b["vol"])) || a.swept != I(b["swept"]) { print(a, b) } }
    ok("reversals", r.liquidity.reversals.count == lr.count && zip(r.liquidity.reversals, lr).allSatisfy { a, b in a.t == I(b["t"]) && near(a.stop, D(b["stop"])) && near(a.entry, D(b["entry"])) }, "\(r.liquidity.reversals.count) vs \(lr.count)")
    let h = o["hologram"] as! [String: Any], hp = h["profiles"] as! [[String: Any]]
    ok("hologram", r.hologram.trend == h["trend"] as? String && r.hologram.since == I(h["since"]) && zip(r.hologram.profiles, hp).allSatisfy { a, b in a.from == I(b["from"]) && a.to == I(b["to"]) && zip(a.bins, b["bins"] as! [Any]).allSatisfy { near($0, D($1), 2e-3) } })
    let sc = o["score"] as! [[String: Any]]; ok("scores", r.scores.count == sc.count && zip(r.scores, sc).allSatisfy { $0.score == I($1["score"]) && $0.side == I($1["side"]) && $0.why == $1["why"] as! [String] })
    let rt = J("rates")["rates"] as! [[String: Any]], mine = Signals.hitRates(btc); ok("2-year hit rates", zip(mine, rt).allSatisfy { $0.wins == I($1["win"]) && $0.losses == I($1["loss"]) && $0.neither == I($1["neither"]) }, mine.map { "\($0.wins)/\($0.count)" }.joined(separator: " "))
    // Nothing already shown may change as later candles arrive: run on ever longer histories and compare.
    let long = Array(btc.prefix(1500)), whole = Signals.confluence(long), wholeWaves = Signals.waves(long).trades; var changed = 0, compared = 0
    for n in stride(from: 700, to: 1500, by: 40) {
        let part = Array(long.prefix(n)), k = Signals.confluence(part), w = Signals.waves(part).trades; compared += n
        for j in 0..<n {
            let score = k.score[j] == whole.score[j], side = k.side[j] == whole.side[j]
            let squeeze = k.squeeze[j] == whole.squeeze[j], div = k.div[j] == whole.div[j]
            if !(score && side && squeeze && div) { changed += 1 }
        }
        for (a, b) in zip(w, wholeWaves) {
            let start = a.t == b.t && a.side == b.side, prices = a.entry == b.entry && a.stop == b.stop
            if !(start && prices && a.targets == b.targets) { changed += 1 }
        }
    }
    ok("signals never change later", changed == 0 && compared > 20000, "\(changed) changed of \(compared) candles compared")
    // And a candle that is still forming, however wild, must not reach them.
    let m5 = rows(i["5m"]), now = Double(m5.last!.t + 300), exact = { () -> JSONEncoder in let e = JSONEncoder(); e.outputFormatting = .sortedKeys; return e }(), plain = try! exact.encode(r)
    ok("a forming candle is ignored", [0.8, 1.25].allSatisfy { k in let c = m5.last!.c, wild = Candle(t: m5.last!.t + 300, o: c, h: c * max(k, 1), l: c * min(k, 1), c: c * k, v: 9); let x = Signals.build(m5: (m5 + [wild]).closed(step: 300, now: now), h1: rows(i["1h"]), d1: rows(i["1d"]))!; return try! exact.encode(x) == plain })
}
section("trend") {
    for s in ["NVDA", "BTC-USD"] {
        let j = J("trend-" + s), d = rows(j["in"]), a = j["analyse"] as! [String: Any], t = j["test"] as! [String: Any]; let m = Trend.analyse(d, symbol: s, tf: "1d")!, sg = a["signals"] as! [[String: Any]]
        ok("\(s) lines and patterns", m.signals.count == sg.count && zip(m.signals, sg).allSatisfy { $0.signal == $1["signal"] as? String && $0.t == I($1["t"]) && near($0.level, D($1["level"])) && $0.candles == ($1["candles"] as! [Any]).map { I($0)! } } && zip(m.lines, a["lines"] as! [[String: Any]]).allSatisfy { near($0.p1, D(($1["b"] as! [Any])[1])) }, "\(m.signals.count) vs \(sg.count)")
        let r = Trend.test(d, symbol: s)!; var bad = 0, worst = 0.0, by: [Trend.Setting: Double] = [:]; r.cells.forEach { by[$0.setting] = $0.total }
        for z in t["heat"] as! [[String: Any]] { for row in z["rows"] as! [[Any]] { for (k, v) in (row[1] as! [Any]).enumerated() { let x = by[Trend.Setting(window: I(row[0])!, stop: D(z["stop"]), target: Trend.targets[k])]!; let e = abs(x - D(v)); worst = max(worst, e); if e > 1e-6 { bad += 1 } } } }
        ok("\(s) 240 backtests vs vectorbt", bad == 0, "different: \(bad), worst gap \(worst)")
        ok("\(s) refuses less than 5 years", Trend.test(Array(d.suffix(1000)), symbol: s) == nil)
        ok("\(s) unseen record", near(r.unseen, D(t["unseen"]), 1e-6) && near(r.unseenHold, D(t["unseen_hold"]), 1e-6), "\(r.unseen) vs \(D(t["unseen"])); hold \(r.unseenHold) vs \(D(t["unseen_hold"]))")
    }
}
section("scanner") {
    let j = J("scanner"), names = j["names"] as! [String], m = TreeModel(text: try! String(contentsOf: root.appendingPathComponent("Resources/scanner-model.txt"), encoding: .utf8))!; var worst: (String, Double) = ("", 0), pw = 0.0, cw = 0.0
    for (s, r) in j["px"] as! [String: Any] {
        let f = Alpha158.last(rows(r)), x = ((j["x"] as! [String: Any])[s] as! [Any]).map(D); if f.count != x.count { ok("feature count", false, "\(f.count)"); continue }
        for (i, (a, b)) in zip(f, x).enumerated() { let e = a.isNaN && b.isNaN ? 0 : abs(a - b) / max(abs(b), 0.05); if !(e <= worst.1) { worst = ("\(s) \(names[i]) \(a) vs \(b)", e.isNaN ? .infinity : e) } }
        pw = max(pw, abs(m.predict(f) - D((j["pred"] as! [String: Any])[s]))); let c = ((j["contrib"] as! [String: Any])[s] as! [Any]).map(D); cw = max(cw, zip(m.contributions(x), c).map { abs($0 - $1) }.max()!)
    }
    ok("158 features vs qlib", worst.1 < 2e-3, "worst \(worst)"); ok("predictions vs LightGBM", pw < 1e-9, "worst \(pw)"); ok("reasons vs LightGBM SHAP", cw < 1e-9, "worst \(cw)")
}
section("forecast") {
    let j = J("kronos"), d = rows(j["rows"]), f = try! Forecaster(file: root.appendingPathComponent("Resources/forecast.bin")), p = f.probe(d, pick: I(j["pick"])!)
    let s1 = (j["s1"] as! [Any]).map { I($0)! }, s2 = (j["s2"] as! [Any]).map { I($0)! }; ok("tokens", zip(p.s1, s1).filter { $0 != $1 }.count + zip(p.s2, s2).filter { $0 != $1 }.count <= 4, "different \(zip(p.s1, s1).filter { $0 != $1 }.count + zip(p.s2, s2).filter { $0 != $1 }.count) of 800")
    func gap(_ a: [Float], _ b: Any?) -> Double { zip(a, b as! [Any]).map { abs(Double($0) - D($1)) }.max()! }
    ok("next-step scores", gap(p.l1, j["l1"]) < 0.1 && gap(p.l2, j["l2"]) < 0.1, "gaps \(gap(p.l1, j["l1"])) \(gap(p.l2, j["l2"]))"); ok("decoded candles", gap(p.dec, (j["dec"] as! [[Any]]).flatMap { $0 }) < 0.05, "gap \(gap(p.dec, (j["dec"] as! [[Any]]).flatMap { $0 }))")
    let r = f.run(d, seed: 7)!, e = r.paths.map { $0.last! }.sorted(); ok("100 paths", r.paths.count == 100 && Set(e).count > 90 && r.paths.allSatisfy { $0.count == 44 && $0.allSatisfy(\.isFinite) }, String(format: "%.1fs, last %.0f, ends %.0f / %.0f / %.0f", r.seconds, r.lastPrice, e[0], e[50], e[99]))
}
section("paper bot") {
    let j = J("bot"), c = j["candles"] as! [String: Any], all = Dictionary(uniqueKeysWithValues: c.map { ("\($0)-USDT", rows($1)) }), (r, b) = PaperBot.backtest(all, from: Day.time(String((j["start"] as! String).prefix(10)))), T = j["trades"] as! [[String: Any]]
    let mine = Set(b.closed.map { "\($0.pair)\(Int($0.opened))" }), theirs = Set(T.map { "\(($0["pair"] as! String).replacingOccurrences(of: "/", with: "-"))\(I($0["open_timestamp"])! / 1000)" })
    ok("same trades as freqtrade", mine.intersection(theirs).count >= theirs.count * 95 / 100, "\(r.trades) vs \(T.count), same entries \(mine.intersection(theirs).count)"); ok("same result as freqtrade", abs(r.profit - D(j["profit"])) < 0.02, "\(Fmt.pct(r.profit)) vs \(Fmt.pct(D(j["profit"]))), worst drop \(Fmt.pct(r.drawdown)), market \(Fmt.pct(r.market))")
}
section("flow") { let done = DispatchSemaphore(value: 0)
    Task.detached { let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".sqlite"), st = Store(dir.path), f = Flow(store: st, settle: 0); defer { try? FileManager.default.removeItem(at: dir) }
        let base = Dictionary(uniqueKeysWithValues: (0..<40).map { (49010.0 - 50 * Double($0), 1.0) }), ask = Dictionary(uniqueKeysWithValues: (0..<40).map { (51010.0 + 50 * Double($0), 1.0) }); func with(_ q: Double) -> [Double: Double] { base.merging([48510: q]) { $1 } }; func kinds() -> [String] { st.alerts().map(\.kind) }
        await f.setBook(with(100), ask); await f.watch(50000); ok("finds the biggest wall", await f.wall(bid: true)?.price == 48500); await f.setBook(with(60), ask); await f.watch(50000); ok("60% left is not pulled", kinds().isEmpty); await f.setBook(with(5), ask); await f.watch(50000); ok("pulled", kinds() == ["Wall pulled"], "\(kinds())")
        await f.setBook(with(100), ask); await f.watch(50000); await f.watch(48400); ok("eaten", kinds().first == "Wall eaten", "\(kinds())"); await f.setBook(with(100), ask); await f.watch(50000); let n = kinds().count; await f.setBook([49510: 1, 49010: 2], ask); await f.watch(50000); ok("a wall out of view is not pulled", kinds().count == n)
        st.alert("x", "A", "a", key: "k"); st.alert("x", "A", "a", key: "k"); ok("no duplicate alerts", kinds().filter { $0 == "A" }.count == 1)
        let h = 3600, now = Int(Date().timeIntervalSince1970) / h * h; var v = Dictionary(uniqueKeysWithValues: (1..<80).map { (now - $0 * h, [100.0, 110.0]) }); let oi = Dictionary(uniqueKeysWithValues: (0..<80).map { (now - $0 * h, [0, 1000 + Double($0 % 2) * 5, 1e6]) }); v[now - h] = [100, 1000]; v[now] = [0, 1e9]; let s = Flow.score(v, oi); ok("flow score ignores the forming hour", s.last!.t == now - h && s.last!.score == 2 && s.last!.side == .long)
        done.signal() }; done.wait() }
section("bad data") {
    ok("huge numbers are refused", JSON(NSNumber(value: 1e30)).int == nil && JSON("1e300").double == nil && JSON("12.5").double == 12.5 && JSON(NSNumber(value: 1_798_084_800_000)).int == 1_798_084_800_000)
    func c(_ l: Double, _ h: Double) -> Candle { Candle(t: 0, o: l, h: h, l: l, c: h, v: 1) }; ok("impossible candles are refused", c(10, 11).sane && !c(11, 10).sane && !c(-1, 1).sane && !c(1, 1e12).sane)
    ok("other currencies are named", Fmt.money(3.81e12, "TWD") == "TWD 3.81T" && Fmt.money(-2e9, "EUR") == "EUR -2.0B" && Fmt.money(-2e9) == "-$2.0B" && Fmt.money(5e9, "USD") == "$5.0B" && Fmt.cash(327.35, "TWD") == "TWD 327.35")
}
section("research", researchTests)
section("grid", gridTests)
section("price alerts", priceAlertTests)
section("studies", studyTests)
section("dashboards", dashboardTests)
section("market hours", hoursTests)
section("missing days", rebuildTests)
section("report checks") {
    func f(_ i: String, _ l: String, _ t: String) -> Fact { Fact(id: i, label: l, text: t, source: "", link: nil) }; let F = [f("F1", "Revenue, latest full year to 2026-01-31", "$215.9B"), f("F2", "Gross margin", "71.1%"), f("F3", "Price to earnings", "28.7"), f("F4", "Operating margin", "60.4% (DOWN from 62.4% the year before)"), f("F5", "Analysts expect revenue growth, this fiscal year", "19.4%")]
    let good: [(String, [String])] = [("Revenue reached $215.9 billion.", ["F1"]), ("Revenue was $216B with a 71% margin.", ["F1", "F2"]), ("It trades at 28.7 times earnings.", ["F3"]), ("Margins are high.", ["F2"]), ("Operating margin fell to 60.4%.", ["F4"]), ("Growth of 19.4% this fiscal year.", ["F5"])], bad: [(String, [String])] = [("Revenue reached $300B.", ["F1"]), ("Margin is 75.0%.", ["F2"]), ("Revenue was $215.9B.", ["F2"]), ("It is great.", []), ("Margin is 28.7%.", ["F3"]), ("Growth of 65% helps.", ["F1"]), ("Revenue was $215.9M.", ["F1"]), ("Operating margin expanded to 60.4%.", ["F4"]), ("Growth of 19.4% next fiscal year.", ["F5"])]
    let G = F + [f("F6", "Revenue, latest full year to 2026-01-31", "$215.9B (UP from $130.5B the year before)"), f("F7", "50-day average price", "$140.10; the share price is ABOVE it"), f("F8", "RSI 14 (over 70 is hot, under 30 is weak)", "44"), f("F9", "Net income, year to 2026-01-31", "$120.1B (UP from $72.9B the year before)"), f("F10", "Revenue, latest full year to 2025-12-31", "TWD 3.81T (UP from TWD 2.89T the year before)"), f("F11", "Free cash flow, year to 2026-01-31", "$96.7B (DOWN from $98.0B the year before)"), f("F12", "Price change over 1 year", "DOWN 12.0%")]
    for (t, i) in [("Operating margin fell to 60.4% even as revenue rose to $215.9B.", ["F4", "F6"]), ("Revenue rose to $215.9B in fiscal 2026.", ["F6"]), ("In the year to January 31, 2026 revenue reached $215.9B.", ["F6"]), ("The share price is above its 50-day average of $140.10.", ["F7"]), ("RSI 14 stands at 44, below 70.", ["F8"]), ("Revenue and net income both increased.", ["F6", "F9"]), ("Margins could fall further.", ["F6"]), ("Higher costs pushed operating margin lower to 60.4%.", ["F4"]), ("Revenue reached TWD 3.81T.", ["F10"]), ("Free cash flow slipped to $96.7B while net income climbed to $120.1B.", ["F11", "F9"]), ("The shares fell 12.0% over 1 year.", ["F12"]), ("It is a contract chipmaker with revenue of $215.9B.", ["F6"])] as [(String, [String])] { ok("keeps: \(t)", Reports.check(t, i, G) == nil, Reports.check(t, i, G) ?? "") }
    for (t, i) in [("Operating margin surged to 60.4%.", ["F4"]), ("Operating margin jumped.", ["F4"]), ("Operating margin expanded to 60.4% as revenue reached $215.9B.", ["F4", "F6"]), ("Operating margin, at 60.4%, expanded.", ["F4", "F6"]), ("Net income slipped while revenue rose.", ["F9", "F6"]), ("The company runs 31 factories.", ["F6"]), ("It has 70 products.", ["F8"]), ("It opened 50 stores.", ["F7"]), ("Revenue tripled.", ["F6"]), ("Revenue reached $3.81T.", ["F10"]), ("The shares gained 12.0%.", ["F12"])] as [(String, [String])] { ok("cuts: \(t)", Reports.check(t, i, G) != nil) }
    for (t, i) in good { ok("keeps: \(t)", Reports.check(t, i, F) == nil, Reports.check(t, i, F) ?? "") }; for (t, i) in bad { ok("cuts: \(t)", Reports.check(t, i, F) != nil) }
}
if only == "report" { let a = Array(CommandLine.arguments.dropFirst(2)), m = ModelRef(.local, a.first ?? "gpt-oss:20b"); var R: [StockReport] = []
    for s in a.dropFirst() { do { let r = try await Reports.write(s, debater: m, writer: m, contact: nil) { print("   ..", $0) }; R.append(r); print("\(s) \(r.rating) in \(Int(r.seconds))s, kept \(r.business.count)/\(r.bull.count)/\(r.bear.count)/\(r.change.count), cut \(r.cut.count)\nJUDGE \(r.verdict)"); for (n, l) in [("business", r.business), ("bull", r.bull), ("bear", r.bear), ("change", r.change)] { for x in l { print("  \(n) | \(x.text) \(x.sources)") } }; for c in r.cut { print("  CUT \(c.text) <- \(c.why)") } } catch { ok(s, false, error.localizedDescription) } }
    if R.count > 1 { do { for x in try await Reports.rank(R, model: m) { print(x.symbol, x.places, x.why) } } catch { ok("rank", false, error.localizedDescription) } }; await LocalAI.shared.stop() }
if only == "lean" { do { let t = Date(); for s in Lean.strategies { let r = try await Lean.study(s, pair: "BTC-USDT") { _, _ in }; print("\(s.name): usual \(Fmt.pct(r.base.profit)) (\(r.base.trades) trades) hold \(Fmt.pct(r.baseHold.profit)); profitable \(r.grid.filter { $0.profit > 0 }.count)/\(r.grid.count); best \(r.best.setting) unseen \(Fmt.pct(r.best.profit)) vs hold \(Fmt.pct(r.hold.profit)), \(Int(-t.timeIntervalSinceNow))s") }; ok("three studies", true) } catch { ok("lean", false, error.localizedDescription) } }
if only == "live" {
    func T<X>(_ n: String, _ f: () async throws -> X, _ show: (X) -> (Bool, String)) async { let t = Date(); do { let r = show(try await f()); ok(n, r.0, r.1 + String(format: "  %.1fs", -t.timeIntervalSinceNow)) } catch { ok(n, false, "\(error.localizedDescription)") } }
    let y = Yahoo.shared
    await T("yahoo quotes", { try await y.quotes(["^GSPC", "NVDA", "GC=F", "EURUSD=X", "^HSI", "NOTREAL9"]) }) { ($0.count == 5, $0.values.map { "\($0.symbol) \($0.last) \(String(format: "%+.2f%%", $0.pct))" }.joined(separator: ", ")) }
    await T("yahoo daily + repair", { try await y.daily("NVDA", from: Day.time("2024-01-01")) }) { ($0.candles.count > 700, "\($0.candles.count) candles, last \(Day.string($0.candles.last!.t)) \($0.candles.last!.c), rebuilt \($0.rebuilt.map(Day.string)), splits \($0.splits.count)") }
    await T("yahoo annual", { try await y.annual("NVDA") }) { ($0.count >= 4, $0.map { "\($0.end): \(($0.v["revenue"] ?? 0) / 1e9) eps \($0.v["eps"] ?? 0)" }.joined(separator: ", ")) }
    await T("yahoo profile", { try await y.profile("NVDA") }) { ($0.summary.count > 100 && $0.growth1 != nil, "fwd \($0.forwardPE ?? 0) target \($0.target ?? 0) growth \($0.growth0 ?? 0) \($0.growth1 ?? 0) short \($0.short ?? 0)") }
    await T("headlines", { try await y.headlines("NVDA") }) { ($0.count > 2, $0.first?.title ?? "") }
    await T("news", { await News.latest(["NVDA", "AAPL"]) }) { ($0.stories.count > 60, "\($0.stories.count) stories, down \($0.down), \(Set($0.stories.map(\.source)).count) sources, newest \(Int(Date().timeIntervalSince1970 - $0.stories[0].ts) / 60) min: \($0.stories[0].title)") }
    await T("okx 1d", { try await Exchanges.okx("BTC-USDT", step: 86400, count: 300) }) { ($0.count == 301, "\($0.count), last \(Day.string($0.last!.t))") }
    await T("okx hourly 60 days", { try await Exchanges.hourly("ETH-USDT", days: 60) }) { ($0.count >= 1438, "\($0.count)") }
    await T("kraken quotes", { try await Exchanges.krakenQuotes() }) { ($0.count == 4, "\($0["BTCUSD"]?.last ?? 0)") }
    await T("funding", { await Exchanges.funding() }) { ($0.down.isEmpty, $0.rows.map { "\($0.exchange) \(String(format: "%.4f%%", $0.rate8h * 100)) \(Int($0.oi / 1e6))M" }.joined(separator: ", ")) }
    await T("company", { try await Research.company("MSFT", contact: nil) }) { ($0.years.count >= 4 && !$0.valuation.isEmpty, "\($0.source) rev \(Fmt.money($0.years.last!.v["revenue"])) margin \(Fmt.share($0.years.last!.v["op_m"])) P/E \(Fmt.num($0.valuation.last!.pe))") }
    await T("screener", { try await Screener.rows(rsi: [:]) }) { ($0.count > 4300, "\($0.count) rows, \($0.filter(\.sp).count) S&P") }
    await T("scanner", { try await Ranking.run() }) { ($0.listing.picks.count == 20, "\(Day.string($0.listing.day)) long \($0.listing.picks.prefix(10).map(\.symbol)) short \($0.listing.picks.suffix(10).map(\.symbol)) \($0.listing.picks[0].why)") }
    await T("order flow, 40 s", { () async throws -> (Flow.State, Int) in let f = Flow(); await f.start(); try await Task.sleep(for: .seconds(40)); let s = await f.state(); await f.stop(); return (s, f.heat(step: 60, count: 60).count) }) { s, h in (s.mid != nil && s.down.isEmpty && s.walls.count == 2 && s.flow.count > 300 && h > 0 && !s.liqMap.isEmpty, "mid \(s.mid ?? 0) age \(Fmt.num(s.age)) walls \(s.walls.map { "\($0.price): \(Fmt.num($0.size, 0))" }) hours \(s.flow.count) signals \(s.flow.filter { $0.score > 0 }.count) levels \(s.levels.count) tape \(s.tape.count) map \(s.liqMap.count) down \(s.down)") }
    await T("liquidations", { await Exchanges.liquidations() }) { ($0.down.isEmpty && !$0.rows.isEmpty, "\($0.rows.count)") }
}
if only == "live" || only == "widgets" { await widgetLive() }
print(fails == 0 ? "ALL PASS" : "\(fails) FAILED"); exit(fails == 0 ? 0 : 1)

func researchTests() {
    func E(_ end: String, _ st: String, _ v: Double, _ f: String, _ a: String) -> [String: Any] { ["end": end, "start": st, "val": v, "filed": f, "accn": a, "form": "10-K"] }; func U(_ u: String, _ r: [[String: Any]]) -> [String: Any] { ["units": [u: r]] }; let a = ("2022-12-31", "2022-01-01", "2023-02-01", "0-23-1"), b = ("2023-12-31", "2023-01-01", "2024-02-01", "0-24-1")
    let f: [String: Any] = ["us-gaap": ["Revenues": U("USD", [E(a.0, a.1, 100, a.2, a.3), E(b.0, b.1, 150, b.2, b.3), E(b.0, "2023-10-01", 40, b.2, b.3)]), "NetIncomeLoss": U("USD", [E(a.0, a.1, 10, a.2, a.3), E(b.0, b.1, 30, b.2, b.3)]), "CostOfRevenue": U("USD", [E(b.0, b.1, 60, b.2, b.3)]), "EarningsPerShareDiluted": U("USD/shares", [E(a.0, a.1, 10, a.2, a.3), E(b.0, b.1, 3, b.2, b.3)])]]
    let y = Research.ratios(Research.annual(JSON(f), splits: [(Day.time("2023-06-01"), 10)], cik: 1)); ok("SEC parser: splits, growth, margins", y.count == 2 && y[0].v["eps"] == 1 && y[1].v["eps"] == 3 && y[1].v["growth"] == 0.5 && y[1].v["gross_m"] == 0.6 && y[1].v["revenue"] == 150, y.last?.link ?? "")
    let R = [Screener.Row(s: "A", name: "", sector: "X", sp: true, price: 1, chg: 0.02, cap: 5e9, pe: nil, d50: nil, d200: nil, high: nil, rv: nil, rsi: nil)]; var F = Screener.Filter(); F.min["cap"] = 4; ok("screen: billions", Screener.apply(F, R).count == 1); F.max["pe"] = 20; ok("screen: missing value never passes", Screener.apply(F, R).isEmpty); ok("bundled lists", Screener.universe.count > 4000 && Screener.sp500.count > 490, "\(Screener.universe.count) \(Screener.sp500.count)")
}
