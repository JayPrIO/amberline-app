import Foundation

/// BTC signals from closed candles only. They never repaint: a new forming candle cannot change them.
public enum Signals {
    public struct Trade: Codable, Sendable { public var t: Int, side: Side, entry, stop: Double, targets: [Double], hit: [Int?], status: String, exit: Double?, end: Int? }
    public struct BandPoint: Codable, Sendable { public var t: Int, value: Double, side: Int }
    public struct Waves: Codable, Sendable { public var trades: [Trade], band: [BandPoint], side: Int }
    public struct Pool: Codable, Sendable { public var t: Int, high: Bool, price, vol: Double, swept, reversal: Int? }
    public struct Reversal: Codable, Sendable { public var t: Int, side: Side, price, entry, stop: Double }
    public struct Liquidity: Codable, Sendable { public var pools: [Pool], reversals: [Reversal] }
    public struct Profile: Codable, Sendable { public var from, to: Int, bins: [Double] }
    public struct Swing: Codable, Sendable { public var t: Int, price: Double, high: Bool }
    public struct Hologram: Codable, Sendable { public var lo, step: Double, profiles: [Profile], trend: String, swings: [Swing], since: Int }
    public struct Score: Codable, Sendable { public var t, score, side: Int, why: [String] }
    public struct Part: Codable, Sendable { public var name: String, side: Side?, candle: Int? }
    public struct Rate: Codable, Sendable { public var signal: String, wins, losses, neither: Int
        public var count: Int { wins + losses + neither }
        public var rate: Double? { wins + losses > 0 ? Double(wins) / Double(wins + losses) : nil } }
    public struct Report: Codable, Sendable { public var waves: Waves, liquidity: Liquidity, hologram: Hologram, parts: [Part], agree: Side?, scores: [Score], stop, close: Double }

    /// Trailing band. It flips only when a candle closes through it.
    public static func trail(_ d: [Candle], _ mult: Double, _ n: Int) -> (side: [Int], band: [Double], atr: [Double]) {
        let a = TA.atr(d, n); var side = [Int](repeating: 0, count: d.count), band = [Double](repeating: .nan, count: d.count)
        guard d.count > n else { return (side, band, a) }
        for i in n..<d.count {
            let c = d[i].c, up = c - mult * a[i], dn = c + mult * a[i]
            switch side[i - 1] {
            case 0: side[i] = 1; band[i] = up
            case 1: if c < band[i - 1] { side[i] = -1; band[i] = dn } else { side[i] = 1; band[i] = max(band[i - 1], up) }
            default: if c > band[i - 1] { side[i] = 1; band[i] = up } else { side[i] = -1; band[i] = min(band[i - 1], dn) }
            }
        }
        return (side, band, a)
    }

    public static func waves(_ d: [Candle]) -> Waves {
        let (side, band, a) = trail(d, 2.3, 14); var tr: [Trade] = []
        for i in 15..<max(d.count, 15) {
            if side[i] != side[i - 1] {
                if let k = tr.indices.last, tr[k].status == "open" { tr[k].status = "flipped"; tr[k].exit = d[i].c; tr[k].end = d[i].t }
                let s = Double(side[i]), e = d[i].c
                tr.append(Trade(t: d[i].t, side: s > 0 ? .long : .short, entry: e, stop: band[i], targets: [1, 2, 3].map { e + s * 2 * a[i] * $0 }, hit: [nil, nil, nil], status: "open", exit: nil, end: nil))
            } else if let k = tr.indices.last, tr[k].status == "open" {
                for g in 0..<3 where tr[k].hit[g] == nil { if tr[k].side == .long ? d[i].h >= tr[k].targets[g] : d[i].l <= tr[k].targets[g] { tr[k].hit[g] = d[i].t } }
            }
        }
        return Waves(trades: tr, band: d.indices.filter { band[$0].isFinite }.map { BandPoint(t: d[$0].t, value: band[$0], side: side[$0]) }, side: side.last ?? 0)
    }

    /// Alternating swing highs and lows, following the smart-money-concepts library (MIT).
    static func smcSwings(_ d: [Candle], _ n: Int) -> [Int: Int] {
        var mark: [Int: Int] = [:]
        for i in d.indices where i + n < d.count && i >= 2 * n - 1 {
            let w = d[(i + n - 2 * n + 1)...(i + n)]
            if d[i].h == w.map(\.h).max()! { mark[i] = 1 } else if d[i].l == w.map(\.l).min()! { mark[i] = -1 }
        }
        while true {
            let p = mark.keys.sorted(); var drop = Set<Int>(); if p.count < 2 { break }
            for (a, b) in zip(p, p.dropFirst()) where mark[a] == mark[b] {
                if mark[a] == 1 { drop.insert(d[a].h < d[b].h ? a : b) } else { drop.insert(d[a].l > d[b].l ? a : b) }
            }
            if drop.isEmpty { break }; drop.forEach { mark[$0] = nil }
        }
        return mark
    }

    /// Untouched swing highs and lows are liquidity pools. A close back inside within two candles of a sweep is a reversal.
    public static func pools(_ d: [Candle], _ n: Int = 5) -> Liquidity {
        let sw = smcSwings(d, n); var out: [Pool] = [], rev: [Reversal] = []
        guard d.count > 2 * n else { return Liquidity(pools: [], reversals: []) }
        for i in n..<(d.count - n) {
            guard let k = sw[i] else { continue }
            let up = k > 0, p = up ? d[i].h : d[i].l, w = d[max(0, i - 99)...i].map(\.v), m = w.reduce(0, +) / Double(w.count)
            var o = Pool(t: d[i].t, high: up, price: p, vol: w.count >= 10 && m > 0 ? d[i].v / m : 1, swept: nil, reversal: nil)
            if let x = ((i + 1)..<d.count).first(where: { up ? d[$0].h > p : d[$0].l < p }) {
                o.swept = d[x].t; let a = max(x, i + n), b = min(x + 3, d.count)
                if a < b, let y = (a..<b).first(where: { up ? d[$0].c < p : d[$0].c > p }) {
                    o.reversal = d[y].t; let r = d[x...y]
                    rev.append(Reversal(t: d[y].t, side: up ? .short : .long, price: p, entry: d[y].c, stop: up ? r.map(\.h).max()! : r.map(\.l).min()!))
                }
            }
            out.append(o)
        }
        return Liquidity(pools: Array(out.suffix(150)), reversals: Array(rev.enumerated().sorted { ($0.element.t, $0.offset) < ($1.element.t, $1.offset) }.map(\.element).suffix(60)))
    }

    /// Eight overlapping 24-day volume profiles across the last 80 days.
    public static func hologram(_ d: [Candle]) -> Hologram? {
        let x = Array(d.suffix(80)); guard x.count == 80 else { return nil }
        let lo = x.map(\.l).min()!, hi = max(x.map(\.h).max()!, lo * 1.000001), nb = 60, st = (hi - lo) / Double(nb); var P: [Profile] = []
        for k in 0..<8 {
            let s = Int((56.0 * Double(k) / 7).rounded(.toNearestOrEven)), w = x[s..<(s + 24)]; var b = [Double](repeating: 0, count: nb)
            for r in w { let i = min(Int((r.l - lo) / st), nb - 1), j = min(Int((r.h - lo) / st), nb - 1); for q in i...j { b[q] += r.v / Double(j - i + 1) } }
            let m = b.max()!; P.append(Profile(from: w.first!.t, to: w.last!.t, bins: b.map { ($0 / m * 1000).rounded() / 1000 }))
        }
        let q = Array(d.suffix(200)), (H, L) = TA.swings(q); guard H.count > 1, L.count > 1 else { return nil }
        let h1 = q[H[H.count - 1]].h, h0 = q[H[H.count - 2]].h, l1 = q[L[L.count - 1]].l, l0 = q[L[L.count - 2]].l
        return Hologram(lo: lo, step: st, profiles: P, trend: h1 > h0 && l1 > l0 ? "up" : h1 < h0 && l1 < l0 ? "down" : "mixed",
                        swings: H.map { Swing(t: q[$0].t, price: q[$0].h, high: true) } + L.map { Swing(t: q[$0].t, price: q[$0].l, high: false) }, since: q[min(max(H.last!, L.last!) + 5, q.count - 1)].t)
    }

    public struct Confluence { public var side, score, squeeze, div: [Int], band: [Double], parts: [[Int]] }
    /// 0-3 per candle: the trend, plus a squeeze release and an RSI divergence on the same side in the last 12 candles.
    public static func confluence(_ d: [Candle]) -> Confluence {
        let c = d.map(\.c), n = d.count, (side, band, _) = trail(d, 3, 10), bb = TA.bands(c, 20, 2), ke = TA.ema(c, 20), ka = TA.atr(d, 20), sm = TA.sma(c, 20), rsi = TA.rsi(c, 14)
        let on: [Bool] = (0..<n).map { (i: Int) -> Bool in let mid: Double = ke[i], width: Double = 1.5 * ka[i]; return bb.upper[i] < mid + width && bb.lower[i] > mid - width }
        var sq = [Int](repeating: 0, count: n), r = sq
        for i in 1..<max(n, 1) where on[i - 1] && !on[i] { sq[i] = c[i] - sm[i] > 0 ? 1 : -1 }
        let (H, L) = TA.swings(d)
        for (i, j) in zip(H, H.dropFirst()) where d[j].h > d[i].h && rsi[j] < rsi[i] { r[j + 5] = -1 }
        for (i, j) in zip(L, L.dropFirst()) where d[j].l < d[i].l && rsi[j] > rsi[i] { r[j + 5] = 1 }
        func recent(_ a: [Int], _ i: Int) -> Int { for k in stride(from: i, through: max(i - 11, 0), by: -1) where a[k] != 0 { return a[k] }; return 0 }
        let parts = (0..<n).map { [side[$0], recent(sq, $0), recent(r, $0)] }
        return Confluence(side: side, score: parts.map { p in p[0] == 0 ? 0 : p.filter { $0 == p[0] }.count }, squeeze: sq, div: r, band: band, parts: parts)
    }

    /// From each signal's close: did price move 1 ATR its way before 1 ATR against it, within 12 candles? A tie counts as a loss.
    public static func hitRates(_ d: [Candle]) -> [Rate] {
        let k = confluence(d), a = TA.atr(d, 14), n = d.count
        let flip = (0..<n).map { k.side[$0] != ($0 > 0 ? k.side[$0 - 1] : 0) ? k.side[$0] : 0 }, full = (0..<n).map { k.score[$0] == 3 && k.score[$0 > 0 ? $0 - 1 : n - 1] != 3 ? k.side[$0] : 0 }
        return [("Trend flip", flip), ("Squeeze release", k.squeeze), ("RSI divergence", k.div), ("Score reaches 3", full), ("Every candle, with trend", k.side)].map { name, s in
            var o = Rate(signal: name, wins: 0, losses: 0, neither: 0)
            for i in 50..<max(n - 12, 50) where s[i] != 0 {
                var done = false
                for j in (i + 1)...(i + 12) {
                    let up = d[j].h >= d[i].c + a[i], dn = d[j].l <= d[i].c - a[i]
                    if up || dn { if !(up && dn) && (s[i] > 0 ? up : dn) { o.wins += 1 } else { o.losses += 1 }; done = true; break }
                }
                if !done { o.neither += 1 }
            }
            return o
        }
    }

    public static func build(m5: [Candle], h1: [Candle], d1: [Candle]) -> Report? {
        guard h1.count > 60, m5.count > 60, let g = hologram(d1) else { return nil }
        let w = waves(h1), p = pools(m5), k = confluence(h1), lr = p.reversals.last.flatMap { m5.last!.t - $0.t <= 7200 ? $0 : nil }
        let parts = [Part(name: "Waves (1h)", side: w.side > 0 ? .long : .short, candle: w.trades.last?.t), Part(name: "Liquidity (5m)", side: lr?.side, candle: lr?.t),
                     Part(name: "Hologram (1d)", side: ["up": .long, "down": .short][g.trend], candle: g.since)]
        let sides = Set(parts.map(\.side)), names = ["trend", "squeeze release", "RSI divergence"]
        let scores = ((h1.count - min(300, h1.count))..<h1.count).map { i in Score(t: h1[i].t, score: k.score[i], side: k.side[i], why: (0..<3).filter { k.parts[i][$0] != 0 && k.parts[i][$0] == k.side[i] }.map { names[$0] }) }
        return Report(waves: Waves(trades: Array(w.trades.suffix(12)), band: Array(w.band.suffix(300)), side: w.side), liquidity: p, hologram: g, parts: parts, agree: sides.count == 1 ? sides.first! : nil, scores: scores, stop: k.band.last!, close: h1.last!.c)
    }
}
