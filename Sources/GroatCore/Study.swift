import Foundation

/// Sums over price history that several widgets share.
public enum Study {
    /// Day-to-day changes, as shares.
    public static func returns(_ d: [Candle]) -> [(t: Int, r: Double)] { zip(d, d.dropFirst()).compactMap { a, b in a.c > 0 ? (b.t, b.c / a.c - 1) : nil } }

    static func mean(_ x: [Double]) -> Double { x.reduce(0, +) / Double(max(x.count, 1)) }
    static func deviation(_ x: [Double]) -> Double { guard x.count > 1 else { return 0 }; let m = mean(x); return (x.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(x.count - 1)).squareRoot() }

    /// Changes on the days both traded.
    static func paired(_ a: [Candle], _ b: [Candle]) -> ([Double], [Double]) {
        let other = Dictionary(returns(b).map { ($0.t, $0.r) }) { x, _ in x }
        let both = returns(a).compactMap { x in other[x.t].map { (x.r, $0) } }
        return (both.map(\.0), both.map(\.1))
    }
    public static func correlation(_ a: [Candle], _ b: [Candle]) -> Double? {
        let (x, y) = paired(a, b), sx = deviation(x), sy = deviation(y); guard x.count > 20, sx > 0, sy > 0 else { return nil }
        let mx = mean(x), my = mean(y); return zip(x, y).reduce(0) { $0 + ($1.0 - mx) * ($1.1 - my) } / Double(x.count - 1) / (sx * sy)
    }

    /// Volatility of the last `n` changes, scaled to a year. Coins trade every day, stocks about 252.
    public static func volatility(_ d: [Candle], _ n: Int, days: Double) -> [(t: Int, v: Double)] {
        let r = returns(d); guard r.count >= n else { return [] }
        return (n...r.count).map { i in (r[i - 1].t, deviation(r[(i - n)..<i].map(\.r)) * days.squareRoot()) }
    }

    public struct Risk: Sendable {
        public var beta: Double?, correlation: Double?
        public var volatility: Double, drop: Double, now: Double, best: Double, worst: Double
        /// The share of days it rose.
        public var up: Double
    }
    /// One year of daily changes against the S&P 500.
    public static func risk(_ d: [Candle], market: [Candle], days: Double) -> Risk? {
        let year = Array(d.suffix(Int(days) + 1)), r = returns(year).map(\.r); guard r.count > 40 else { return nil }
        let (x, y) = paired(year, market), c = correlation(year, market), beta = c.map { $0 * deviation(x) / deviation(y) }
        var peak = 0.0, drop = 0.0; for k in year { peak = max(peak, k.c); drop = min(drop, k.c / peak - 1) }
        return Risk(beta: beta, correlation: c, volatility: deviation(r) * days.squareRoot(), drop: drop, now: year.last!.c / year.map(\.c).max()! - 1, best: r.max()!, worst: r.min()!, up: Double(r.filter { $0 > 0 }.count) / Double(r.count))
    }

    /// Change in each calendar month, by year. The running month counts up to now.
    public static func months(_ d: [Candle]) -> [(year: Int, change: [Double?])] {
        var last: [Int: Double] = [:]; for k in d { let p = Trend.utc.dateComponents([.year, .month], from: Date(timeIntervalSince1970: Double(k.t))); last[p.year! * 12 + p.month! - 1] = k.c }
        let years = Set(last.keys.map { $0 / 12 }).sorted()
        return years.map { y in (y, (0..<12).map { m in last[y * 12 + m].flatMap { now in last[y * 12 + m - 1].map { now / $0 - 1 } } }) }.filter { $0.change.contains { $0 != nil } }
    }

    /// Fast minus slow average, its signal line, and the gap between them.
    public static func macd(_ c: [Double]) -> (line: [Double], signal: [Double], gap: [Double]) {
        let a = TA.ema(c, 12), b = TA.ema(c, 26), line = zip(a, b).map { $0 - $1 }, start = line.firstIndex(where: \.isFinite) ?? line.count
        let s = [Double](repeating: .nan, count: start) + TA.ema(Array(line[start...]), 9)
        return (line, s, zip(line, s).map { $0 - $1 })
    }

    public struct Reading: Sendable, Identifiable { public var id: String { name }; public var name, value, says: String, side: Int }
    /// Common indicators in plain words. `side` is 1 for strength, -1 for weakness, 0 for neither.
    public static func readings(_ d: [Candle]) -> [Reading] {
        let c = d.map(\.c); guard c.count > 30, let last = c.last else { return [] }; var out: [Reading] = []
        for n in [20, 50, 200] { if let a = TA.sma(c, n).last, a.isFinite { out.append(.init(name: "\(n)-day average", value: Fmt.price(a), says: last > a ? "price is above" : "price is below", side: last > a ? 1 : -1)) } }
        if let r = TA.rsi(c, 14).last, r.isFinite { out.append(.init(name: "RSI 14", value: Fmt.num(r, 0), says: r > 70 ? "hot" : r < 30 ? "weak" : "normal", side: r > 70 ? 1 : r < 30 ? -1 : 0)) }
        let m = macd(c); if let l = m.line.last, let s = m.signal.last, l.isFinite, s.isFinite { out.append(.init(name: "MACD 12, 26, 9", value: Fmt.num(l, abs(l) < 1 ? 3 : 2), says: l > s ? "above its signal" : "below its signal", side: l > s ? 1 : -1)) }
        let b = TA.bands(c, 20, 2); if let u = b.upper.last, let w = b.lower.last, u > w { let p = (last - w) / (u - w); out.append(.init(name: "Bollinger 20, 2", value: Fmt.num(p * 100, 0) + "%", says: p > 1 ? "above the band" : p < 0 ? "below the band" : "of the way up", side: p > 1 ? 1 : p < 0 ? -1 : 0)) }
        if let a = TA.atr(d, 14).last, a.isFinite { out.append(.init(name: "ATR 14", value: Fmt.num(a, last < 10 ? 4 : 2), says: "\(Fmt.num(a / last * 100, 1))% a day", side: 0)) }
        if let hi = c.suffix(252).max(), let lo = c.suffix(252).min(), hi > lo { let p = (last - lo) / (hi - lo); out.append(.init(name: "Place in 1-year range", value: Fmt.num(p * 100, 0) + "%", says: p > 0.8 ? "near the high" : p < 0.2 ? "near the low" : "in between", side: p > 0.8 ? 1 : p < 0.2 ? -1 : 0)) }
        return out
    }
}
