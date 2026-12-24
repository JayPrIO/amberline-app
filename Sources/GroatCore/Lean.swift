import Foundation

/// Runs QuantConnect's LEAN engine (bundled, Apache-2.0) as a helper process. Backtests only: the bundled settings contain no live mode.
public enum Lean {
    public struct Strategy: Sendable, Identifiable, Hashable { public var id: String, name, rule: String, fast, slow: (label: String, values: [Int], usual: Int), stops: [Double]
        public static func == (a: Self, b: Self) -> Bool { a.id == b.id }; public func hash(into h: inout Hasher) { h.combine(id) } }
    public static let strategies = [
        Strategy(id: "ema", name: "Average cross", rule: "Buys when a fast average of hourly closes crosses above a slow one; sells when it crosses back.", fast: ("Fast average, hours", [10, 15, 20, 30], 20), slow: ("Slow average, hours", [50, 80, 100, 150], 50), stops: [1.5, 2, 3]),
        Strategy(id: "breakout", name: "Breakout", rule: "Buys a close above the highest price of the last hours; sells a close below the recent low.", fast: ("Exit low, hours", [12, 24, 48], 24), slow: ("Entry high, hours", [48, 100, 168, 240], 100), stops: [2, 3, 4]),
        Strategy(id: "dip", name: "Dip recovery", rule: "Buys when RSI climbs back above a low level; sells when it reaches a high one.", fast: ("Buy above RSI", [25, 30, 35], 30), slow: ("Sell above RSI", [55, 60, 65, 70], 60), stops: [2, 3, 4])]
    public struct Setting: Codable, Sendable, Hashable { public var fast, slow: Int, stop: Double; public init(fast: Int, slow: Int, stop: Double) { self.fast = fast; self.slow = slow; self.stop = stop } }
    public struct Trade: Codable, Sendable { public var tIn, tOut: String, entry, exit, qty, pnl: Double }
    public struct Run: Codable, Sendable { public var setting: Setting, from, to: String, profit, sharpe, drawdown, fees: Double, trades: Int, win: Double?, curve: [Trend.Point], stats: [String: String], list: [Trade] }
    public struct Hold: Codable, Sendable { public var profit, drawdown: Double, curve: [Trend.Point] }
    public struct Result: Codable, Sendable { public var made: Double, strategy, pair: String, candles: Int, from, to, cut: String, base: Run, baseHold: Hold, grid: [Run], best, usual: Run, hold: Hold }

    static var engine: URL { let a = Paths.resources.appendingPathComponent("engine"); return FileManager.default.fileExists(atPath: a.path) ? a : Paths.resources.deletingLastPathComponent().appendingPathComponent("build/engine") }
    static func prepare(_ pair: String, _ d: [Candle]) throws -> URL {
        let root = Paths.file("lean/x").deletingLastPathComponent(), fm = FileManager.default
        for n in ["symbol-properties", "market-hours"] { let t = root.appendingPathComponent(n); if !fm.fileExists(atPath: t.path) { try fm.copyItem(at: Paths.resources.appendingPathComponent("lean/\(n)"), to: t) } }
        let dir = root.appendingPathComponent("crypto/binance/hour"), f = DateFormatter(), name = pair.lowercased(); try fm.createDirectory(at: dir, withIntermediateDirectories: true); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyyMMdd HH:mm"
        let csv = dir.appendingPathComponent("\(name).csv"), zip = dir.appendingPathComponent("\(name)_trade.zip"); try? fm.removeItem(at: zip)
        try d.map { "\(f.string(from: Date(timeIntervalSince1970: Double($0.t)))),\($0.o),\($0.h),\($0.l),\($0.c),\($0.v)" }.joined(separator: "\n").write(to: csv, atomically: true, encoding: .utf8)
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/zip"); p.arguments = ["-j", "-q", zip.path, csv.path]; try p.run(); p.waitUntilExit(); try? fm.removeItem(at: csv); guard p.terminationStatus == 0 else { throw FeedError("Could not prepare the candles") }; return root }

    static func one(_ data: URL, _ kind: String, _ pair: String, _ s: Setting, _ from: String, _ to: String, keep: Bool) async throws -> Run {
        let fm = FileManager.default, out = fm.temporaryDirectory.appendingPathComponent("groat-" + UUID().uuidString); try fm.createDirectory(at: out, withIntermediateDirectories: true); defer { try? fm.removeItem(at: out) }
        var c = try JSONSerialization.jsonObject(with: Data(contentsOf: Paths.resources.appendingPathComponent("lean-config.json"))) as! [String: Any]
        c.merge(["environment": "backtesting", "algorithm-language": "CSharp", "algorithm-type-name": "GroatStrategy", "algorithm-location": engine.appendingPathComponent("groat-engine.dll").path, "data-folder": data.path, "results-destination-folder": out.path, "object-store-root": out.appendingPathComponent("store").path, "cache-location": out.appendingPathComponent("cache").path, "close-automatically": true, "parameters": ["kind": kind, "pair": pair, "fast": "\(s.fast)", "slow": "\(s.slow)", "stop": "\(s.stop)", "start": from, "end": to]]) { $1 }
        let cfg = out.appendingPathComponent("config.json"); try JSONSerialization.data(withJSONObject: c).write(to: cfg)
        let p = Process(); p.executableURL = engine.appendingPathComponent("groat-engine"); p.arguments = ["--config", cfg.path]; p.currentDirectoryURL = out; p.environment = ["HOME": out.path, "TMPDIR": out.path, "PATH": "/usr/bin:/bin", "DOTNET_CLI_TELEMETRY_OPTOUT": "1"]; let log = out.appendingPathComponent("log.txt"); fm.createFile(atPath: log.path, contents: nil); let h = try FileHandle(forWritingTo: log); p.standardOutput = h; p.standardError = h; p.standardInput = FileHandle.nullDevice
        try await withTaskCancellationHandler { try await withCheckedThrowingContinuation { (k: CheckedContinuation<Void, Error>) in p.terminationHandler = { _ in k.resume() }; do { try p.run() } catch { p.terminationHandler = nil; k.resume(throwing: error) } } } onCancel: { if p.isRunning { p.terminate() } }
        try Task.checkCancellation(); let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        guard let f = try fm.contentsOfDirectory(at: out, includingPropertiesForKeys: nil).first(where: { u in u.pathExtension == "json" && !["summary", "order-events", "monitor", "report", "config"].contains { u.lastPathComponent.contains($0) } }) else { throw FeedError("The backtest engine stopped: " + (text.split(separator: "\n").last { $0.contains("ERROR") }.map { String($0.suffix(200)) } ?? "no result")) }
        if text.contains("INVALID ORDER") { throw FeedError("The engine rejected an order, so this result was discarded") }
        let j = try JSON(data: Data(contentsOf: f)), st = j["statistics"].dict.compactMapValues(\.string); func n(_ k: String) -> Double { Double((st[k] ?? "0").filter { "0123456789.-".contains($0) }) ?? 0 }
        let tr = j["totalPerformance"]["closedTrades"].array, pnl = tr.map { ($0["profitLoss"].double ?? 0) - ($0["totalFees"].double ?? 0) }; var day: [Int: Double] = [:]
        if keep { for v in j["charts"]["Strategy Equity"]["series"]["Equity"]["values"].array { let a = v.array.compactMap(\.double); if a.count > 1 { day[Int(a[0]) / 86400 * 86400] = a.last! } } }
        let list = keep ? zip(tr, pnl).suffix(80).map { t, g in Trade(tIn: t["entryTime"].string ?? "", tOut: t["exitTime"].string ?? "", entry: t["entryPrice"].double ?? 0, exit: t["exitPrice"].double ?? 0, qty: t["quantity"].double ?? 0, pnl: g) } : []
        return Run(setting: s, from: from, to: to, profit: n("End Equity") / max(n("Start Equity"), 1) - 1, sharpe: n("Sharpe Ratio"), drawdown: n("Drawdown") / 100, fees: n("Total Fees"), trades: tr.count, win: tr.isEmpty ? nil : Double(pnl.filter { $0 > 0 }.count) / Double(tr.count), curve: day.sorted { $0.key < $1.key }.map { .init(t: $0.key, a: $0.value, b: 0) }, stats: keep ? st : [:], list: list) }

    static func hold(_ d: [Candle], _ a: String, _ b: String) -> Hold { let x = d.filter { $0.t >= Day.time(a) && $0.t < Day.time(b) + 86400 }; guard let f = x.first else { return Hold(profit: 0, drawdown: 0, curve: []) }; return Hold(profit: x.last!.c / f.c * 0.998 - 1, drawdown: -Trend.drawdown(x.map(\.c)), curve: x.filter { $0.t % 86400 == 0 }.map { .init(t: $0.t, a: $0.c / f.c * 10000, b: 0) }) }
    /// The usual setting over 2 years, every setting on all but the last 6 months, then the best one on those unseen months.
    public static func study(_ s: Strategy, pair: String, progress: @escaping @Sendable (Int, Int) -> Void) async throws -> Result {
        let d = try await Exchanges.hourly(pair, days: 730), sym = pair.replacingOccurrences(of: "-", with: ""), root = try prepare(sym, d), end = Day.add(Day.string(d.last!.t), -1), start = Day.add(Day.string(d[0].t), 21), cut = Day.string(Trend.shift(Day.time(end), months: -6)), next = Day.add(cut, 1), usual = Setting(fast: s.fast.usual, slow: s.slow.usual, stop: 2)
        let base = try await one(root, s.id, sym, usual, start, end, keep: true), all = s.fast.values.flatMap { f in s.slow.values.flatMap { w in s.stops.map { Setting(fast: f, slow: w, stop: $0) } } }, n = Counter()
        let got = await Net.each(all, width: max(2, min(6, ProcessInfo.processInfo.activeProcessorCount / 2))) { x in let r = try await one(root, s.id, sym, x, start, cut, keep: false); progress(await n.up(), all.count); return r }.sorted { $0.sharpe > $1.sharpe }
        try Task.checkCancellation(); guard got.count >= all.count * 9 / 10, let top = got.first else { throw FeedError("Too many backtests failed to finish") }
        let best = try await one(root, s.id, sym, top.setting, next, end, keep: true), us = try await one(root, s.id, sym, usual, next, end, keep: true)
        let r = Result(made: Date().timeIntervalSince1970, strategy: s.id, pair: pair, candles: d.count, from: start, to: end, cut: cut, base: base, baseHold: hold(d, start, end), grid: got, best: best, usual: us, hold: hold(d, next, end)); Paths.save(r, "backtests/\(s.id)-\(pair).json"); return r }
}
