import Foundation

/// A dip-buying bot that trades pretend money. It has no connection to any account.
/// Buys when an hourly candle closes back above the 20 EMA within a day of RSI being under 30; up to 3 safety buys, each 2% lower and 1.5x bigger;
/// takes profit 3% above the average cost after fees; stops 20% below the first entry.
public struct PaperBot: Codable, Sendable {
    public struct Fill: Codable, Sendable, Identifiable { public var id = UUID(); public var t: Double, pair: String, buy: Bool, price, qty, fee: Double; public var cost: Double { price * qty } }
    public struct Position: Codable, Sendable, Identifiable { public var id: String { pair }; public var pair: String, opened: Double, fills: [Fill], stop: Double
        public var qty: Double { fills.reduce(0) { $0 + $1.qty } }; public var cost: Double { fills.reduce(0) { $0 + $1.cost } }; public var average: Double { cost / qty }
        public var goal: Double { average * (1 + PaperBot.fee) * (1 + PaperBot.takeProfit) / (1 - PaperBot.fee) }
        public func profit(at p: Double) -> Double { qty * p * (1 - PaperBot.fee) - cost * (1 + PaperBot.fee) } }
    public struct Closed: Codable, Sendable, Identifiable { public var id = UUID(); public var pair: String, opened, closed, average, exit, profit, ratio: Double, buys: Int, reason: String }
    public static let fee = 0.001, takeProfit = 0.03, stopLoss = 0.20, step = 0.02, scale = 1.5, parts = 1 + 1.5 + 2.25 + 3.375, pairs = ["BTC-USDT", "ETH-USDT", "SOL-USDT"]
    public var cash = 5000.0, open: [Position] = [], closed: [Closed] = [], fills: [Fill] = [], lastSignal: [String: Int] = [:], started = Date().timeIntervalSince1970, paused = false
    public init() {}

    /// Whether each closed candle is an entry signal.
    public static func entries(_ d: [Candle]) -> [Bool] { let c = d.map(\.c), e = TA.ema(c, 20), r = TA.rsi(c, 14)
        return d.indices.map { i in i > 200 && c[i] > e[i] && c[i - 1] <= e[i - 1] && r[(i - 23)...i].contains { $0 < 30 } && d[i].v > 0 } }
    mutating func buy(_ pair: String, _ p: Double, _ usd: Double, _ t: Double) { let q = usd / p, f = Fill(t: t, pair: pair, buy: true, price: p, qty: q, fee: usd * Self.fee); cash -= usd * (1 + Self.fee); fills.append(f)
        if let i = open.firstIndex(where: { $0.pair == pair }) { open[i].fills.append(f) } else { open.append(Position(pair: pair, opened: t, fills: [f], stop: p * (1 - Self.stopLoss))) } }
    mutating func sell(_ i: Int, _ p: Double, _ t: Double, _ why: String) { let x = open.remove(at: i), g = x.profit(at: p); cash += x.qty * p * (1 - Self.fee); fills.append(Fill(t: t, pair: x.pair, buy: false, price: p, qty: x.qty, fee: x.qty * p * Self.fee)); closed.append(Closed(pair: x.pair, opened: x.opened, closed: t, average: x.average, exit: p, profit: g, ratio: g / (x.cost * (1 + Self.fee)), buys: x.fills.count, reason: why)) }
    var firstStake: Double { let total = cash + open.reduce(0) { $0 + $1.cost }; return max(0, min(total * 0.99 / 3, cash * 0.99)) / Self.parts }
    mutating func safety(_ i: Int, _ p: Double, _ t: Double) { let x = open[i], l = x.fills.last!; if x.fills.count <= 3, p <= l.price * (1 - Self.step) { let u = min(l.cost * Self.scale, cash * 0.99); if u > 5 { buy(x.pair, p, u, t) } } }

    /// One live check: `prices` now, and each pair's closed hourly candles.
    public mutating func check(prices: [String: Double], candles: [String: [Candle]], now: Double = Date().timeIntervalSince1970) {
        for i in open.indices.reversed() { guard let p = prices[open[i].pair] else { continue }
            if p <= open[i].stop { sell(i, p, now, "stop") } else if p >= open[i].goal { sell(i, p, now, "take profit") } else { safety(i, p, now) } }
        for pair in Self.pairs { guard let d = candles[pair], let l = d.last, lastSignal[pair] != l.t else { continue }; let fresh = now - Double(l.t) < 7200; lastSignal[pair] = l.t
            if fresh, !paused, !open.contains(where: { $0.pair == pair }), Self.entries(d).last == true, let p = prices[pair], firstStake > 5 { buy(pair, p, firstStake, now) } }
    }
    public func value(_ prices: [String: Double]) -> Double { cash + open.reduce(0) { $0 + $1.qty * (prices[$1.pair] ?? $1.average) } }

    public struct Backtest: Codable, Sendable { public var from, to, trades, wins: Int, profit, drawdown, market: Double, worst: Closed?, curve: [Trend.Point] }
    public static func backtest(_ all: [String: [Candle]], from: Int) -> (result: Backtest, bot: PaperBot) {
        var b = PaperBot(), E: [String: [Bool]] = [:], ix: [String: [Int: Int]] = [:]; for (k, d) in all { E[k] = entries(d); ix[k] = Dictionary(uniqueKeysWithValues: d.enumerated().map { ($1.t, $0) }) }
        let ts = Set(all.values.flatMap { $0.map(\.t) }).filter { $0 >= from }.sorted(); var peak = 5000.0, dd = 0.0, curve: [Trend.Point] = [], last: [String: Double] = [:]
        for t in ts { for pair in pairs { guard let d = all[pair], let i = ix[pair]?[t], i > 0 else { continue }; let x = d[i], T = Double(t); last[pair] = x.c
            if !b.open.contains(where: { $0.pair == pair }) { if E[pair]![i - 1], b.firstStake > 5 { b.buy(pair, x.o, b.firstStake, T) } else { continue } } else if let k = b.open.firstIndex(where: { $0.pair == pair }) { b.safety(k, x.o, T) }
            guard let k = b.open.firstIndex(where: { $0.pair == pair }) else { continue }; let s = b.open[k].stop, g = b.open[k].goal
            if x.l <= s { b.sell(k, min(x.o, s), T, "stop") } else if x.h >= g { b.sell(k, max(x.o, g), T, "take profit") } }
            let done = 5000 + b.closed.reduce(0) { $0 + $1.profit }; let worth = b.value(last); peak = max(peak, worth); dd = min(dd, worth / peak - 1);      // open positions count towards the worst drop
            if t % 86400 == 0 { curve.append(.init(t: t, a: done, b: 0)) } }
        let end = ts.last ?? from; for k in b.open.indices.reversed() { b.sell(k, all[b.open[k].pair]!.last!.c, Double(end), "end of test") }
        let mk = pairs.compactMap { p in all[p].flatMap { d in d.first { $0.t >= from }.map { d.last!.c / $0.o - 1 } } }, fin = b.closed.reduce(0) { $0 + $1.profit }; curve.append(.init(t: end, a: 5000 + fin, b: 0))
        return (Backtest(from: from, to: end, trades: b.closed.count, wins: b.closed.filter { $0.profit > 0 }.count, profit: fin / 5000, drawdown: min(dd, (5000 + fin) / peak - 1), market: mk.reduce(0, +) / Double(max(mk.count, 1)), worst: b.closed.min { $0.profit < $1.profit }, curve: curve), b) }
}
