import Foundation

/// BTC order flow. Book and trades: Kraken spot, live. Hourly delta and open interest: OKX perpetual.
public actor Flow {
    public static let row = 50, limit = 3.25
    public struct Wall: Codable, Sendable { public var bid: Bool, row: Int, size, peak, since: Double; public var price: Int { row * Flow.row } }
    public struct Hour: Codable, Sendable { public var t: Int, delta, vol: Double, oiUsd, deltaX, volX, oiX: Double?, score: Int, side: Side }
    public struct Level: Codable, Sendable { public var day: String, kind: String, price: Double }
    public struct Column: Sendable { public var t: Int, cells: [(price: Int, size: Float)] }           // positive = bids, negative = asks
    public struct LiqLevel: Sendable, Identifiable { public var id: String { "\(price)\(side)" }; public var price: Int, side: Side, usd: Double }
    public struct State: Sendable { public var mid: Double?, age = Double.infinity, walls: [Wall] = [], minutes: [Candle] = [], hours: [Candle] = [], flow: [Hour] = [], levels: [Level] = [], funding: [Exchanges.Funding] = [], tape: [Exchanges.Liquidation] = [], day: [Side: Double] = [:], liqMap: [LiqLevel] = [], since: Int?, down: [String] = []; public init() {} }

    private var bids: [Double: Double] = [:], asks: [Double: Double] = [:], bidWall: Wall?, askWall: Wall?, seen = 0.0, bookAt = 0.0, S = State(), errs: [String: String] = [:], warned: [Side: Double] = [:]
    private let store: Store, settle: Double
    /// `settle`: how long a wall must have stood, in seconds, before losing it is worth an alert.
    public init(store: Store = .shared, settle: Double = 180) { self.store = store; self.settle = settle }
    public func state() -> State { S.age = Date().timeIntervalSince1970 - bookAt; S.walls = [bidWall, askWall].compactMap { $0 }; S.down = errs.keys.sorted(); return S }
    private func say(_ kind: String, _ text: String, _ key: String? = nil) { store.alert("flow", kind, text, key: key) }

    static func rows(_ d: [Double: Double]) -> [Int: Double] { var o: [Int: Double] = [:]; for (p, q) in d { o[Int(p) / row, default: 0] += q }; return o }
    private func trim() { if bids.count > 1000 { for p in bids.keys.sorted(by: >).dropFirst(1000) { bids[p] = nil } }; if asks.count > 1000 { for p in asks.keys.sorted().dropFirst(1000) { asks[p] = nil } } }

    /// Follows the biggest buy and sell row. PULLED: under 30% of its peak while price is still 0.1% away. EATEN: price traded through it.
    public func watch(_ price: Double) {
        let R = Double(Self.row)
        for isBid in [true, false] {
            let d = isBid ? bids : asks; guard let edge = isBid ? d.keys.min() : d.keys.max() else { continue }
            let r = Self.rows(d), inside = { (k: Int) in isBid ? Double(k) * R >= edge : Double(k + 1) * R <= edge }; var w = isBid ? bidWall : askWall, gone = false
            if var x = w {
                let near = Double(isBid ? x.row + 1 : x.row) * R, far = Double(isBid ? x.row : x.row + 1) * R; x.size = r[x.row] ?? 0; x.peak = max(x.peak, x.size); w = x; var what: String?
                if isBid ? price < far : price > far { what = "EATEN" } else if !inside(x.row) { w = nil; gone = true } else if x.size < 0.3 * x.peak, abs(price - near) / price >= 0.001 { what = "PULLED" }
                if let what { if Date().timeIntervalSince1970 - x.since >= settle { say("Wall \(what.lowercased())", "\(isBid ? "Buy" : "Sell") wall at $\(Fmt.num(Double(x.price), 0)) was \(what == "PULLED" ? "pulled (cancelled)" : "eaten (traded through)"): \(Fmt.num(x.peak, 0)) BTC at its peak, \(Fmt.num(x.size, 0)) now. BTC is at $\(Fmt.num(price, 0)).") }; w = nil }
            }
            if !gone, let best = r.filter({ inside($0.key) && abs((Double($0.key) + 0.5) * R - price) / price > 0.0015 }).max(by: { $0.value < $1.value }), w == nil || (best.key != w!.row && best.value > 1.5 * w!.size) { w = Wall(bid: isBid, row: best.key, size: best.value, peak: best.value, since: Date().timeIntervalSince1970) }
            if isBid { bidWall = w } else { askWall = w }
        }
    }
    public func setBook(_ b: [Double: Double], _ a: [Double: Double]) { bids = b; asks = a }
    public func wall(bid: Bool) -> Wall? { bid ? bidWall : askWall }

    private func apply(_ j: JSON) throws {
        let now = Date().timeIntervalSince1970
        if j["channel"].string == "book" {
            if j["type"].string == "snapshot" { bids = [:]; asks = [:] }; let d = j["data"][0]
            for l in d["bids"].array { if let p = l["price"].double, let q = l["qty"].double { bids[p] = q > 0 ? q : nil } }; for l in d["asks"].array { if let p = l["price"].double, let q = l["qty"].double { asks[p] = q > 0 ? q : nil } }
            bookAt = now; if now - seen > 0.4 { seen = now; trim(); if let b = bids.keys.max(), let a = asks.keys.min() { if b >= a { throw FeedError("book out of step") }; S.mid = (a + b) / 2; watch(S.mid!) } }
        } else if j["channel"].string == "trade", S.mid != nil, let p = j["data"].array.last?["price"].double { S.mid = S.mid.map { ($0 + p) / 2 }; if let w = bidWall, p < Double(w.price) { watch(p) } else if let w = askWall, p > Double(w.price + Self.row) { watch(p) } }
    }
    private func socket() async {
        while !Task.isCancelled {
            let ws = Net.session.webSocketTask(with: URL(string: "wss://ws.kraken.com/v2")!); ws.maximumMessageSize = 32 << 20; ws.resume()
            do {
                bids = [:]; asks = [:]; bidWall = nil; askWall = nil; let born = Date()
                try await ws.send(.string(#"{"method":"subscribe","params":{"channel":"book","symbol":["BTC/USD"],"depth":1000}}"#)); try await ws.send(.string(#"{"method":"subscribe","params":{"channel":"trade","symbol":["BTC/USD"],"snapshot":false}}"#))
                while !Task.isCancelled, -born.timeIntervalSinceNow < 3600 { if case .string(let s) = try await ws.receive() { try apply(JSON(data: Data(s.utf8))); errs["Kraken book"] = nil } }
            } catch { if !Task.isCancelled { errs["Kraken book"] = error.localizedDescription; try? await Task.sleep(for: .seconds(3)) } }
            ws.cancel(with: .goingAway, reason: nil) } }
    private func snapshot() { guard !bids.isEmpty, !asks.isEmpty, Date().timeIntervalSince1970 - bookAt < 15 else { return }
        let b = Self.rows(bids), a = Self.rows(asks), lo = b.keys.min()!, n = a.keys.max()! - lo + 1; guard n > 0, n < 4000 else { return }; var B = [Float](repeating: 0, count: n), A = B
        for (k, q) in b where k - lo < n { B[k - lo] = Float(q) }; for (k, q) in a where k >= lo { A[k - lo] = Float(q) }; store.save(.init(ts: Int(Date().timeIntervalSince1970), base: lo, bids: B, asks: A)) }

    /// Each value divided by the median size of the 48 closed hours before it. OKX volume rows are [sell, buy].
    public static func score(_ vol: [Int: [Double]], _ oi: [Int: [Double]], now: Double = Date().timeIntervalSince1970) -> [Hour] {
        let t = vol.keys.filter { Double($0 + 3600) <= now }.sorted(), dl = t.map { vol[$0]![1] - vol[$0]![0] }, vv = t.map { vol[$0]![0] + vol[$0]![1] }
        let od: [Double?] = t.map { k in oi[k].flatMap { a in oi[k + 3600].map { $0[1] - a[1] } } }, ou: [Double?] = t.map { k in oi[k].flatMap { a in oi[k + 3600].map { $0[2] - a[2] } } }
        func x(_ a: [Double?], _ i: Int) -> Double? { let w = a[max(0, i - 48)..<i].compactMap { $0.map(abs) }, m = w.count >= 24 ? median(w) : 0; return m > 0 ? a[i].map { $0 / m } : nil }
        return t.indices.map { i in let d = x(dl, i), v = x(vv, i), o = x(od, i), n = [d, o, v].filter { abs($0 ?? 0) >= limit }.count; return Hour(t: t[i], delta: dl[i], vol: vv[i], oiUsd: ou[i], deltaX: d, volX: v, oiX: o, score: abs(d ?? 0) >= limit && n >= 2 ? n : 0, side: dl[i] > 0 ? .long : .short) } }
    private func pages(_ path: String, _ n: Int, _ q: [String: String]) async throws -> [Int: [Double]] { var o: [Int: [Double]] = [:], end: String?
        for _ in 0..<n { var q = q; if let end { q["end"] = end }; let d = try await Net.json("https://www.okx.com/api/v5/rubik/stat/" + path, q)["data"].array; if d.isEmpty { break }
            for r in d { let v = r.array.compactMap(\.double); if v.count > 2 { o[Int(v[0] / 1000)] = Array(v.dropFirst()) } }; end = d.compactMap { $0[0].int }.min().map(String.init); try await Task.sleep(for: .milliseconds(450)) }
        return o }
    private func hourly() async { var vol: [Int: [Double]] = [:], oi: [Int: [Double]] = [:]
        while !Task.isCancelled {
            do { let n = vol.isEmpty ? 4 : 1; let v = try await pages("taker-volume-contract", n, ["instId": "BTC-USDT-SWAP", "period": "1H", "limit": "100", "unit": "0"]), o = try await pages("contracts/open-interest-history", n, ["instId": "BTC-USDT-SWAP", "period": "1H", "limit": "100"]); vol.merge(v) { $1 }; oi.merge(o) { $1 }
                S.flow = Array(Self.score(vol, oi).suffix(400)); errs["OKX hourly"] = nil
                if let l = S.flow.last, l.score > 0, Date().timeIntervalSince1970 - Double(l.t) < 10800 { say("\(l.side == .long ? "BUY" : "SELL") \(l.score)/3", String(format: "%@ flow %d/3 on the %@ candle: delta %+.1fx, open interest %+.1fx, volume %.1fx", l.side == .long ? "Buy" : "Sell", l.score, Fmt.clock(l.t), l.deltaX ?? 0, l.oiX ?? 0, l.volX ?? 0), "flow\(l.t)") }
            } catch { errs["OKX hourly"] = error.localizedDescription }
            updateMap(); try? await Task.sleep(for: .seconds(60)) } }

    /// Each past day's busiest price, high and low, kept until a later candle touches it.
    public static func naked(_ c: [Candle]) -> [Level] { let g = Dictionary(grouping: c) { $0.t / 86400 }, ks = g.keys.sorted(); guard ks.count > 2 else { return [] }
        return ks[1..<(ks.count - 1)].flatMap { k -> [Level] in var p: [Int: Double] = [:]
            for b in g[k]! { let i = Int(b.l) / row, j = Int(b.h) / row; for q in i...j { p[q, default: 0] += b.v / Double(j - i + 1) } }
            let later = c.filter { $0.t / 86400 > k }, day = Fmt.day(k * 86400)
            return [("Busiest price", (Double(p.max { $0.value < $1.value }!.key) + 0.5) * Double(row)), ("High", g[k]!.map(\.h).max()!), ("Low", g[k]!.map(\.l).min()!)].filter { x in !later.contains { $0.l <= x.1 && x.1 <= $0.h } }.map { Level(day: day, kind: $0.0, price: $0.1) } } }
    private func candles() async { while !Task.isCancelled { do { S.minutes = try await Exchanges.kraken(1); try await Task.sleep(for: .seconds(1)); S.hours = try await Exchanges.kraken(60); try await Task.sleep(for: .seconds(1)); S.levels = Self.naked(try await Exchanges.kraken(15)); errs["Kraken candles"] = nil } catch { errs["Kraken candles"] = error.localizedDescription }; try? await Task.sleep(for: .seconds(12)) } }
    private func funding() async { while !Task.isCancelled { let r = await Exchanges.funding(); S.funding = r.rows; for k in errs.keys where k.hasSuffix("funding") { errs[k] = nil }; for d in r.down { errs[d + " funding"] = "no answer" }; try? await Task.sleep(for: .seconds(30)) } }
    private func liquidations() async { while !Task.isCancelled { let r = await Exchanges.liquidations(); store.save(r.rows); for k in errs.keys where k.hasSuffix("liquidations") { errs[k] = nil }; for d in r.down { errs[d + " liquidations"] = "no answer" }
        let now = Date().timeIntervalSince1970; for (s, u) in store.liquidated(last: 60) where u > 5e6 && now - (warned[s] ?? 0) > 60 { warned[s] = now; say("LIQUIDATIONS", String(format: "$%.1fM of %@s liquidated in one minute", u / 1e6, s.rawValue)) }
        S.tape = store.liquidations(); S.day = store.liquidated(last: 86400); S.since = store.bookSince(); try? await Task.sleep(for: .seconds(6)) } }
    /// An estimate: new open interest is assumed half long, half short, spread evenly over 10x to 100x. Levels vanish once price trades through them.
    private func updateMap() { let c = Dictionary(S.hours.map { ($0.t, $0) }) { $1 }; var o: [String: LiqLevel] = [:]
        for h in S.flow { guard let b = c[h.t], let u = h.oiUsd, u > 0 else { continue }; let p = (b.h + b.l + b.c) / 3, later = S.hours.filter { $0.t > h.t }, mn = later.map(\.l).min() ?? p, mx = later.map(\.h).max() ?? p
            for L in [10.0, 25, 50, 100] { for (s, q) in [(Side.long, p * (1 - 1 / L)), (.short, p * (1 + 1 / L))] where s == .long ? mn > q : mx < q { let k = Int(q / 100) * 100; o["\(k)\(s)", default: LiqLevel(price: k, side: s, usd: 0)].usd += u / 8 } } }
        S.liqMap = o.values.sorted { $0.price > $1.price } }
    /// Average resting size per $50 row and candle.
    public nonisolated func heat(step: Int, count: Int) -> [Column] { let t0 = Int(Date().timeIntervalSince1970) - step * count, g = Dictionary(grouping: store.snaps(since: t0, thin: step > 60)) { $0.ts / step * step }
        return g.map { t, ss in var m: [Int: Float] = [:]; for s in ss { for (i, q) in s.bids.enumerated() where q > 0.3 { m[(s.base + i) * 2, default: 0] += q }; for (i, q) in s.asks.enumerated() where q > 0.3 { m[(s.base + i) * 2 + 1, default: 0] += q } }
            return Column(t: t, cells: m.map { k, q in ((k >> 1) * Self.row, (k & 1 == 0 ? q : -q) / Float(ss.count)) }) }.sorted { $0.t < $1.t } }

    private var job: Task<Void, Never>?
    public func start() { guard job == nil else { return }; job = Task { await withTaskGroup(of: Void.self) { g in g.addTask { await self.socket() }; g.addTask { await self.hourly() }; g.addTask { await self.candles() }; g.addTask { await self.funding() }; g.addTask { await self.liquidations() }
        g.addTask { while !Task.isCancelled { try? await Task.sleep(for: .seconds(10)); await self.snapshot() } } } } }
    public func stop() { job?.cancel(); job = nil }
}

public enum Fmt {
    static func f(_ p: String) -> DateFormatter { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = p; return f }
    static let hm = f("HH:mm"), d = f("d MMM"), dhm = f("d MMM HH:mm"), my = f("MMM yy"), hms = f("HH:mm:ss"), full = f("d MMM yyyy")
    public static func clock(_ t: Int) -> String { hm.string(from: Date(timeIntervalSince1970: Double(t))) }
    public static func seconds(_ t: Double) -> String { hms.string(from: Date(timeIntervalSince1970: t)) }
    public static func day(_ t: Int) -> String { d.string(from: Date(timeIntervalSince1970: Double(t))) }
    public static func stamp(_ t: Int) -> String { dhm.string(from: Date(timeIntervalSince1970: Double(t))) }
    public static func month(_ t: Int) -> String { my.string(from: Date(timeIntervalSince1970: Double(t))) }
    public static func date(_ t: Int) -> String { full.string(from: Date(timeIntervalSince1970: Double(t))) }
    public static func num(_ x: Double?, _ n: Int = 2) -> String { guard var x, x.isFinite else { return "–" }; if abs(x) <= 0.5 * pow(10, -Double(n)) { x = 0 }; return x.formatted(.number.precision(.fractionLength(n)).locale(Locale(identifier: "en_US"))) }
    public static func price(_ x: Double?) -> String { guard let x else { return "–" }; return num(x, abs(x) < 10 ? 4 : 2) }
    public static func pct(_ x: Double?, _ n: Int = 1) -> String { guard let x, x.isFinite else { return "–" }; return (x > 0 ? "+" : "") + num(x * 100, n) + "%" }
    public static func share(_ x: Double?, _ n: Int = 1) -> String { guard let x, x.isFinite else { return "–" }; return num(x * 100, n) + "%" }
    /// "$1,250" or "TWD 1,250": other currencies are always named, so they cannot be taken for dollars.
    public static func cash(_ x: Double?, _ currency: String?) -> String { guard let x, x.isFinite else { return "–" }; return sign(currency, x < 0) + num(abs(x)) }
    static func sign(_ currency: String?, _ negative: Bool) -> String { let c = currency ?? "USD"; return c == "USD" ? (negative ? "-$" : "$") : c + (negative ? " -" : " ") }
    public static func money(_ x: Double?, _ currency: String? = nil) -> String { guard let x, x.isFinite else { return "–" }; let a = abs(x), s = sign(currency, x < 0); return a >= 1e12 ? s + num(a / 1e12) + "T" : a >= 1e9 ? s + num(a / 1e9, 1) + "B" : a >= 1e6 ? s + num(a / 1e6, a >= 1e8 ? 0 : 1) + "M" : s + num(a, 0) }
}
