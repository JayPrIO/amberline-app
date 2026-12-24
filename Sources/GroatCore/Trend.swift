import Foundation

/// Automatic trendlines and chart patterns, plus a breakout tester judged on data it has not seen.
public enum Trend {
    public struct Line: Codable, Sendable { public var kind: String, t0: Int, p0: Double, t1: Int, p1: Double }
    public struct Found: Codable, Sendable, Identifiable { public var id: String { "\(signal)\(t)\(level)" }; public var t: Int, signal: String, side: Side?, level, dist: Double, candles: [Int], age: Int }
    public struct Chart: Codable, Sendable { public var symbol, tf: String, candles: [Candle], lines: [Line], signals: [Found], atr, last: Double }

    public static func analyse(_ all: [Candle], symbol: String, tf: String) -> Chart? {
        let d = Array(all.suffix(400)); guard d.count > 60 else { return nil }
        let a = TA.atr(d, 14), (hi, lo) = TA.swings(d), n = d.count - 1; var lines: [Line] = [], F: [(Int, Found)] = []
        func add(_ i: Int, _ s: String, _ side: Side?, _ level: Double, _ cs: [Int]) { guard i <= n else { return }
            F.append((i, Found(t: d[i].t, signal: s, side: side, level: level, dist: (d[n].c - level) / a[n], candles: cs.map { d[$0].t }, age: n - i))) }
        for up in [true, false] {
            let p = up ? hi : lo, v = { (i: Int) in up ? d[i].h : d[i].l }; guard p.count > 1 else { continue }
            let i = p[p.count - 2], j = p[p.count - 1], k = (v(j) - v(i)) / Double(j - i), at = { (x: Int) in v(j) + k * Double(x - j) }, kind = up ? "resistance" : "support"
            lines.append(Line(kind: kind, t0: d[i].t, p0: v(i), t1: d[n].t, p1: at(n)))
            if j + 5 <= n, let x = ((j + 5)...n).first(where: { up ? d[$0].c > at($0) + 0.5 * a[$0] : d[$0].c < at($0) - 0.5 * a[$0] }) { add(x, "\(kind) line broken", up ? .long : .short, at(x), [i, j, x]) }
        }
        for top in [true, false] {
            let p = top ? hi : lo, v = { (i: Int) in top ? d[i].h : d[i].l }
            for (i, j) in zip(p, p.dropFirst()) {
                if j + 5 < n - 60 || j - i < 8 || abs(v(i) - v(j)) > 0.5 * a[j] { continue }
                let neck = top ? d[i...j].map(\.l).min()! : d[i...j].map(\.h).max()!; if abs(v(j) - neck) < 2 * a[j] { continue }
                if let x = ((j + 1)..<max(min(j + 40, n + 1), j + 1)).first(where: { top ? d[$0].c < neck : d[$0].c > neck }) { add(max(x, j + 5), top ? "double top" : "double bottom", top ? .short : .long, neck, [i, j, x]) }
            }
        }
        if hi.count > 1, lo.count > 2 {
            let h = Array(hi.suffix(2)), l = Array(lo.suffix(3))
            if abs(d[h[0]].h - d[h[1]].h) < 0.5 * a[n], d[l[0]].l < d[l[1]].l, d[l[1]].l < d[l[2]].l { add(max(h[1], l[2]) + 5, "higher lows into flat top", .long, max(d[h[0]].h, d[h[1]].h), l + h) }
        }
        let lv = hi.suffix(4).map { d[$0].h } + lo.suffix(4).map { d[$0].l }
        for x in max(n - 9, 1)...n where d[x].h < d[x - 1].h && d[x].l > d[x - 1].l {
            if let m = lv.min(by: { abs($0 - d[x].c) < abs($1 - d[x].c) }), abs(m - d[x].c) < 0.5 * a[x] { add(x, "inside bar at a level", nil, m, [x - 1, x]) }
        }
        return Chart(symbol: symbol, tf: tf, candles: d, lines: lines, signals: F.enumerated().sorted { ($1.element.0, $0.offset) < ($0.element.0, $1.offset) }.map(\.element.1).filter { $0.age <= 60 }, atr: a[n], last: d[n].c)
    }

    // MARK: Strategy tester. Buy the open after a close above the highest high of `window` days.
    public struct Setting: Codable, Sendable, Hashable { public var window: Int, stop, target: Double; public init(window: Int, stop: Double, target: Double) { self.window = window; self.stop = stop; self.target = target } }
    public struct Trade: Codable, Sendable { public var tIn: Int, pIn: Double, tOut: Int, pOut, ret: Double }
    public struct Run: Sendable { public var total: Double, equity: [Double], trades: [Trade] }
    public struct Fold: Codable, Sendable { public var from, to: Int, setting: Setting, unseen, hold: Double, trades: Int }
    public struct Test: Codable, Sendable { public var symbol: String, made: Double, best: Setting, bestInSample, median, hold5y: Double, cells: [Cell], folds: [Fold], unseen, unseenDD, unseenHold, holdDD: Double, curve: [Point], candles: [Candle], trades: [Trade] }
    public struct Cell: Codable, Sendable { public var setting: Setting, total: Double }
    public struct Point: Codable, Sendable { public var t: Int, a, b: Double }
    public static let windows = [10, 15, 20, 30, 40, 55, 80, 100], stops = [1, 1.5, 2, 2.5, 3], targets = [1.5, 2, 3, 4, 6, 8], fee = 0.0005
    public static var grid: [Setting] { windows.flatMap { w in stops.flatMap { s in targets.map { Setting(window: w, stop: s, target: $0) } } } }

    /// Simulates a[from..<to] with all cash per trade. Stops and targets are measured from the entry day's close, as vectorbt does.
    public static func simulate(_ d: [Candle], _ rel: [Double], _ sig: [Bool], _ s: Setting, _ from: Int, _ to: Int) -> Run {
        var cash = 1.0, qty = 0.0, base = 0.0, gap = 0.0, eq: [Double] = [], tr: [Trade] = [], inAt = 0, inP = 0.0, start = 0.0; eq.reserveCapacity(to - from)
        for i in from..<to {
            let b = d[i]
            if qty > 0 {
                let sl = base * (1 - gap * s.stop), tp = base * (1 + gap * s.target)
                let x: Double? = b.o <= sl ? b.o : b.l <= sl && sl <= b.h ? sl : b.o >= tp ? b.o : b.l <= tp && tp <= b.h ? tp : nil
                if let x { cash = qty * x * (1 - fee); tr.append(Trade(tIn: d[inAt].t, pIn: inP, tOut: b.t, pOut: x, ret: cash / start - 1)); qty = 0 }
            } else if i > 0, sig[i - 1] {
                start = cash; qty = cash / (b.o * (1 + fee)); cash = 0; base = b.c; inAt = i; inP = b.o; gap = rel[i - 1].isFinite ? rel[i - 1] : 0.02
            }
            eq.append(cash + qty * b.c)
        }
        if qty > 0 { let b = d[to - 1]; tr.append(Trade(tIn: d[inAt].t, pIn: inP, tOut: b.t, pOut: b.c, ret: qty * b.c / start - 1)) }
        return Run(total: (eq.last ?? 1) - 1, equity: eq, trades: tr)
    }
    static func drawdown(_ eq: [Double]) -> Double { var m = -Double.infinity, w = 0.0; for e in eq { m = max(m, e); w = min(w, e / m - 1) }; return w }

    static let utc: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    static func shift(_ t: Int, years: Int = 0, months: Int = 0, days: Int = 0) -> Int { Int(utc.date(byAdding: DateComponents(year: years, month: months, day: days), to: Date(timeIntervalSince1970: Double(t)))!.timeIntervalSince1970) }

    public static func test(_ d: [Candle], symbol: String) -> Test? {
        guard d.count > 900, d[0].t <= shift(d.last!.t, years: -5, days: 10) else { return nil }      // the result is called a 5-year test, so it has to be one
        let a = TA.atr(d, 14), rel = zip(a, d).map { $0 / $1.c }
        var S: [Int: [Bool]] = [:]
        for w in windows { S[w] = d.indices.map { i in i >= w && d[i].c > d[(i - w)..<i].map(\.h).max()! } }
        func ix(_ t: Int) -> Int { d.firstIndex { $0.t >= t } ?? d.count }
        func run(_ s: Setting, _ f: Int, _ to: Int) -> Run { simulate(d, rel, S[s.window]!, s, f, to) }
        func best(_ f: Int, _ to: Int) -> (Setting, [Cell]) { let c = grid.map { Cell(setting: $0, total: run($0, f, to).total) }; return (c.enumerated().max { ($0.element.total, -$0.offset) < ($1.element.total, -$1.offset) }!.element.setting, c) }
        let end = d.last!.t, start = shift(end, years: -5), s0 = ix(start), (b, cells) = best(s0, d.count); var folds: [Fold] = [], u: [Double] = [], h: [Double] = [], ts: [Int] = [], t = shift(start, years: 3)
        while shift(t, months: 6) <= end + 5 * 86400 {
            let e = shift(t, months: 6), i = ix(t), j = ix(e), (g, _) = best(ix(shift(t, years: -3)), i); guard i < j else { break }
            let r = run(g, i, j); var prev = 1.0; var fr = 1.0
            for (k, q) in r.equity.enumerated() { u.append(q / prev); prev = q; let m = d[i + k].c / d[i + k - 1].c; h.append(m); fr *= m; ts.append(d[i + k].t) }
            folds.append(Fold(from: t, to: min(shift(e, days: -1), end), setting: g, unseen: r.total, hold: fr - 1, trades: r.trades.count)); t = e
        }
        func cum(_ x: [Double]) -> [Double] { var p = 1.0; return x.map { p *= $0; return p } }
        let U = cum(u), H = cum(h), all = run(b, s0, d.count)
        return Test(symbol: symbol, made: Date().timeIntervalSince1970, best: b, bestInSample: all.total, median: GroatCore.median(cells.map(\.total)), hold5y: d.last!.c / d[s0].c - 1, cells: cells, folds: folds, unseen: (U.last ?? 1) - 1, unseenDD: drawdown(U),
                    unseenHold: (H.last ?? 1) - 1, holdDD: drawdown(H), curve: zip(ts, zip(U, H)).map { Point(t: $0, a: $1.0, b: $1.1) }, candles: Array(d[s0...]), trades: all.trades)
    }
}
