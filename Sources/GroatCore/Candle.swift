import Foundation

/// One price bar. `t` is the open time in seconds since 1970, UTC.
public struct Candle: Codable, Sendable, Equatable {
    public var t: Int, o, h, l, c, v: Double
    public init(t: Int, o: Double, h: Double, l: Double, c: Double, v: Double) { self.t = t; self.o = o; self.h = h; self.l = l; self.c = c; self.v = v }
    /// False for a bar no market could have had, which a broken feed can still send.
    public var sane: Bool { l > 0 && l <= h && h < l * 100 }
    public init?(row: [Double]) { guard row.count >= 6 else { return nil }; self.init(t: Int(row[0]), o: row[1], h: row[2], l: row[3], c: row[4], v: row[5]) }
}

public enum Side: String, Codable, Sendable { case long, short
    public var sign: Double { self == .long ? 1 : -1 }
}

public extension Array where Element == Candle {
    /// Only candles whose period has ended. Signals never look at a bar that is still forming.
    func closed(step: Int, now: Double = Date().timeIntervalSince1970) -> [Candle] { filter { Double($0.t + step) <= now } }
}

/// Textbook indicators, matching TA-Lib's conventions. Values before the warm-up are NaN.
public enum TA {
    public static func sma(_ x: [Double], _ n: Int) -> [Double] {
        var out = [Double](repeating: .nan, count: x.count); guard x.count >= n else { return out }
        var s = x[0..<n].reduce(0, +); out[n - 1] = s / Double(n)
        for i in n..<max(x.count, n) { s += x[i] - x[i - n]; out[i] = s / Double(n) }
        return out
    }
    public static func ema(_ x: [Double], _ n: Int) -> [Double] {
        var out = [Double](repeating: .nan, count: x.count); guard x.count >= n else { return out }
        let k = 2 / Double(n + 1); var e = x[0..<n].reduce(0, +) / Double(n); out[n - 1] = e
        for i in n..<max(x.count, n) { e += (x[i] - e) * k; out[i] = e }
        return out
    }
    public static func atr(_ d: [Candle], _ n: Int) -> [Double] {
        var out = [Double](repeating: .nan, count: d.count); guard d.count > n else { return out }
        func tr(_ i: Int) -> Double { max(d[i].h - d[i].l, abs(d[i].h - d[i - 1].c), abs(d[i].l - d[i - 1].c)) }
        var a = (1...n).map(tr).reduce(0, +) / Double(n); out[n] = a
        for i in (n + 1)..<max(d.count, n + 1) { a = (a * Double(n - 1) + tr(i)) / Double(n); out[i] = a }
        return out
    }
    public static func rsi(_ x: [Double], _ n: Int) -> [Double] {
        var out = [Double](repeating: .nan, count: x.count); guard x.count > n else { return out }
        var up = 0.0, dn = 0.0
        for i in 1...n { let d = x[i] - x[i - 1]; if d > 0 { up += d } else { dn -= d } }
        up /= Double(n); dn /= Double(n); out[n] = up + dn == 0 ? 0 : 100 * up / (up + dn)
        for i in (n + 1)..<max(x.count, n + 1) {
            let d = x[i] - x[i - 1]; up = (up * Double(n - 1) + max(d, 0)) / Double(n); dn = (dn * Double(n - 1) + max(-d, 0)) / Double(n)
            out[i] = up + dn == 0 ? 0 : 100 * up / (up + dn)
        }
        return out
    }
    public static func bands(_ x: [Double], _ n: Int, _ k: Double) -> (upper: [Double], lower: [Double]) {
        let m = sma(x, n); var u = m, l = m
        for i in (n - 1)..<max(x.count, n - 1) where i < x.count {
            let s = (x[(i - n + 1)...i].reduce(0) { $0 + ($1 - m[i]) * ($1 - m[i]) } / Double(n)).squareRoot(); u[i] = m[i] + k * s; l[i] = m[i] - k * s
        }
        return (u, l)
    }
    /// A swing is the extreme of `n` candles on each side, so it is only known `n` candles later.
    public static func swings(_ d: [Candle], _ n: Int = 5) -> (highs: [Int], lows: [Int]) {
        var H: [Int] = [], L: [Int] = []; guard d.count > 2 * n else { return (H, L) }
        for i in n..<(d.count - n) {
            let before = d[(i - n)..<i], all = d[(i - n)...(i + n)]
            if d[i].h == all.map(\.h).max()!, d[i].h > before.map(\.h).max()! { H.append(i) }
            if d[i].l == all.map(\.l).min()!, d[i].l < before.map(\.l).min()! { L.append(i) }
        }
        return (H, L)
    }
}

public func median(_ x: [Double]) -> Double { let s = x.sorted(), n = s.count; return n == 0 ? 0 : n % 2 == 1 ? s[n / 2] : (s[n / 2 - 1] + s[n / 2]) / 2 }
