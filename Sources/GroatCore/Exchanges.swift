import Foundation

/// Public crypto market data. No keys, and no way to place an order.
public enum Exchanges {
    public static let okxPairs = ["BTC-USDT", "ETH-USDT", "SOL-USDT", "XRP-USDT"]
    static let bar = [60: "1m", 300: "5m", 900: "15m", 3600: "1H", 14400: "4H", 86400: "1Dutc"]
    /// OKX spot candles, oldest first, including the one still forming.
    public static func okx(_ pair: String, step: Int, count: Int) async throws -> [Candle] {
        var got: [Int: Candle] = [:], after: String?, path = "candles"; let need = count + 1
        while got.count < need { var q = ["instId": pair, "bar": bar[step]!, "limit": path == "candles" ? "300" : "100"]; if let after { q["after"] = after }
            let d = try await Net.json("https://www.okx.com/api/v5/market/\(path)", q)["data"].array
            if d.isEmpty { if path == "candles" { path = "history-candles"; continue }; break }
            for r in d { let x = r.array.compactMap(\.double); if x.count >= 6 { let t = Int(x[0] / 1000), b = Candle(t: t, o: x[1], h: x[2], l: x[3], c: x[4], v: x[5]); if b.sane { got[t] = b } } }
            after = d.last![0].string; if path == "candles", got.count >= 1200 { path = "history-candles" }; if path != "candles" { try await Task.sleep(for: .milliseconds(110)) } }
        let s = got.values.sorted { $0.t < $1.t }; for (a, b) in zip(s, s.dropFirst()) where b.t - a.t != step { throw FeedError("\(pair) candles have a gap") }
        return Array(s.suffix(need)) }
    /// Long hourly history kept on disk, so only new candles are fetched next time.
    public static func hourly(_ pair: String, days: Int) async throws -> [Candle] {
        let f = "candles/\(pair)-1h.json", old = Paths.load([Candle].self, f) ?? [], now = Int(Date().timeIntervalSince1970), from = (now / 3600 - days * 24) * 3600
        let need = old.first.map { $0.t <= from + 7200 } == true ? (now - old.last!.t) / 3600 + 2 : days * 24; let new = try await okx(pair, step: 3600, count: max(need, 2)).closed(step: 3600)
        guard let a = new.first?.t else { throw FeedError("No candles for \(pair)") }; let all = (old.filter { $0.t < a && $0.t >= from } + new).filter { $0.t >= from }; for (x, y) in zip(all, all.dropFirst()) where y.t - x.t != 3600 { try? FileManager.default.removeItem(at: Paths.file(f)); throw FeedError("\(pair) history had a gap; it will be downloaded again") }
        Paths.save(all, f); return all }
    public static func okxTickers() async throws -> [String: Double] { var o: [String: Double] = [:]; for r in try await Net.json("https://www.okx.com/api/v5/market/tickers", ["instType": "SPOT"])["data"].array { if let i = r["instId"].string, okxPairs.contains(i) { o[i] = r["last"].double } }; return o }
    public static func kraken(_ minutes: Int) async throws -> [Candle] {
        let j = try await Net.json("https://api.kraken.com/0/public/OHLC", ["pair": "XBTUSD", "interval": "\(minutes)"]); if let e = j["error"][0].string { throw FeedError("Kraken: \(e)") }
        return (j["result"].dict.first { $0.key != "last" }?.value.array ?? []).compactMap { r in let x = r.array.compactMap(\.double); return x.count >= 7 ? Candle(t: Int(x[0]), o: x[1], h: x[2], l: x[3], c: x[4], v: x[6]) : nil }.filter(\.sane) }
    public static func krakenQuotes() async throws -> [String: Quote] {
        let j = try await Net.json("https://api.kraken.com/0/public/Ticker", ["pair": "XBTUSD,ETHUSD,SOLUSD,XRPUSD"]); if let e = j["error"][0].string { throw FeedError("Kraken: \(e)") }; let now = Date().timeIntervalSince1970; var o: [String: Quote] = [:]
        for (k, n, l) in [("BTCUSD", "Bitcoin (USD)", "XBT"), ("ETHUSD", "Ethereum (USD)", "ETH"), ("SOLUSD", "Solana (USD)", "SOL"), ("XRPUSD", "XRP (USD)", "XRP")] { if let r = j["result"].dict.first(where: { $0.key.contains(l) })?.value, let p = r["c"][0].double, let op = r["o"].double { o[k] = Quote(symbol: k, name: n, last: p, chg: p - op, pct: (p / op - 1) * 100, ts: now, source: "Kraken") } }
        return o }

    public struct Funding: Codable, Sendable, Identifiable { public var id: String { exchange }; public var exchange: String, rate8h: Double, next: Double?, oi: Double }
    public static func funding() async -> (rows: [Funding], down: [String]) {
        let now = Date().timeIntervalSince1970, hour = (now / 3600).rounded(.down) * 3600 + 3600
        let jobs: [(String, @Sendable () async throws -> Funding?)] = [
            ("OKX", { let f = try await Net.json("https://www.okx.com/api/v5/public/funding-rate", ["instId": "BTC-USDT-SWAP"])["data"][0], o = try await Net.json("https://www.okx.com/api/v5/public/open-interest", ["instType": "SWAP", "instId": "BTC-USDT-SWAP"])["data"][0]; guard let r = f["fundingRate"].double, let a = f["fundingTime"].double, let b = f["nextFundingTime"].double, let i = o["oiUsd"].double, b > a else { return nil }; return Funding(exchange: "OKX", rate8h: r / ((b - a) / 3.6e6) * 8, next: a / 1000, oi: i) }),
            ("Gate", { let c = try await Net.json("https://api.gateio.ws/api/v4/futures/usdt/contracts/BTC_USDT"); guard let r = c["funding_rate"].double, let iv = c["funding_interval"].double, let p = c["position_size"].double, let q = c["quanto_multiplier"].double, let m = c["mark_price"].double else { return nil }; return Funding(exchange: "Gate", rate8h: r / iv * 28800, next: c["funding_next_apply"].double, oi: p * q * m) }),
            ("Deribit", { let t = try await Net.json("https://www.deribit.com/api/v2/public/ticker", ["instrument_name": "BTC-PERPETUAL"])["result"]; guard let r = t["funding_8h"].double, let o = t["open_interest"].double else { return nil }; return Funding(exchange: "Deribit", rate8h: r, next: nil, oi: o) }),
            ("Kraken Futures", { let t = try await Net.json("https://futures.kraken.com/derivatives/api/v3/tickers/PF_XBTUSD")["ticker"]; guard let r = t["fundingRate"].double, let m = t["markPrice"].double, let o = t["openInterest"].double else { return nil }; return Funding(exchange: "Kraken Futures", rate8h: r / m * 8, next: hour, oi: o * m) }),
            ("Hyperliquid", { let j = try await Net.json("https://api.hyperliquid.xyz/info", body: ["type": "metaAndAssetCtxs"]); guard let i = j[0]["universe"].array.firstIndex(where: { $0["name"].string == "BTC" }) else { return nil }; let c = j[1][i]; guard let r = c["funding"].double, let o = c["openInterest"].double, let m = c["markPx"].double else { return nil }; return Funding(exchange: "Hyperliquid", rate8h: r * 8, next: hour, oi: o * m) })]
        let r = await withTaskGroup(of: (Int, Funding?).self) { g in for (i, j) in jobs.enumerated() { g.addTask { (i, (try? await j.1()) ?? nil) } }; var o = [Funding?](repeating: nil, count: jobs.count); for await (i, f) in g { o[i] = f }; return o }
        return (r.compactMap { $0 }, zip(jobs, r).filter { $1 == nil }.map(\.0.0)) }

    public struct Liquidation: Codable, Sendable, Identifiable { public var id: String; public var ts: Double, exchange: String, side: Side, price, usd: Double }
    public static func liquidations() async -> (rows: [Liquidation], down: [String]) {
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; nonisolated(unsafe) let isoF = iso
        let jobs: [(String, @Sendable () async throws -> [Liquidation])] = [
            ("OKX", { try await Net.json("https://www.okx.com/api/v5/public/liquidation-orders", ["instType": "SWAP", "uly": "BTC-USDT", "state": "filled", "limit": "100"])["data"].array.flatMap { $0["details"].array }.compactMap { x in guard let t = x["ts"].double, let p = x["bkPx"].double, let s = x["sz"].double else { return nil }; return Liquidation(id: "okx\(x["ts"].string!)\(s)\(p)", ts: t / 1000, exchange: "OKX", side: x["side"].string == "sell" ? .long : .short, price: p, usd: s * 0.01 * p) } }),
            ("Gate", { try await Net.json("https://api.gateio.ws/api/v4/futures/usdt/liq_orders", ["contract": "BTC_USDT", "limit": "100"]).array.compactMap { x in guard let t = x["time"].double, let p = x["fill_price"].double, p > 0, let s = x["order_size"].double else { return nil }; return Liquidation(id: "gate\(Int(t))\(s)\(p)\(x["order_price"].string ?? "")", ts: t, exchange: "Gate", side: s < 0 ? .long : .short, price: p, usd: abs(s) * 0.0001 * p) } }),
            ("Deribit", { try await Net.json("https://www.deribit.com/api/v2/public/get_last_trades_by_instrument", ["instrument_name": "BTC-PERPETUAL", "count": "1000"])["result"]["trades"].array.compactMap { x in guard let l = x["liquidation"].string, let t = x["timestamp"].double, let p = x["price"].double, let a = x["amount"].double else { return nil }; let sell = (x["direction"].string == "sell") == l.contains("T"); return Liquidation(id: "der\(x["trade_id"].string ?? "")", ts: t / 1000, exchange: "Deribit", side: sell ? .long : .short, price: p, usd: a) } }),
            ("Kraken Futures", { try await Net.json("https://futures.kraken.com/derivatives/api/v3/history", ["symbol": "PF_XBTUSD"])["history"].array.compactMap { x in guard x["type"].string == "liquidation", let ts = x["time"].string, let t = isoF.date(from: ts)?.timeIntervalSince1970, let p = x["price"].double, let s = x["size"].double else { return nil }; return Liquidation(id: "krk\(x["uid"].string ?? "\(t)\(s)")", ts: t, exchange: "Kraken Futures", side: x["side"].string == "sell" ? .long : .short, price: p, usd: s * p) } })]
        let r = await withTaskGroup(of: (String, [Liquidation]?).self) { g in for j in jobs { g.addTask { (j.0, try? await j.1()) } }; var o: [(String, [Liquidation]?)] = []; for await x in g { o.append(x) }; return o }
        return (r.flatMap { $0.1 ?? [] }, r.filter { $0.1 == nil }.map(\.0).sorted()) }
}
