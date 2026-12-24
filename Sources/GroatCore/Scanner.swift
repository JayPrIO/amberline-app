import Foundation

/// Alpha158 features (Microsoft qlib's formulas) and the trained gradient-boosted trees, both in plain Swift.
public enum Alpha158 {
    static let W = [5, 10, 20, 30, 60]
    /// Features for the last candle, in the model's order. Volume-weighted price is approximated by (h+l+c)/3, as in training.
    public static func last(_ d: [Candle]) -> [Double] {
        let e = 1e-12, n = d.count, x = d[n - 1], (o, h, l, c) = (x.o, x.h, x.l, x.c), top = max(o, c), bot = min(o, c), rg = h - l + e
        var f = [(c - o) / o, (h - l) / o, (c - o) / rg, (h - top) / o, (h - top) / rg, (bot - l) / o, (bot - l) / rg, (2 * c - h - l) / o, (2 * c - h - l) / rg, o / c, h / c, l / c, (h + l + c) / 3 / c]
        func win(_ w: Int, _ g: (Int) -> Double) -> [Double] { ((max(0, n - w))..<n).map(g) }
        func mean(_ a: [Double]) -> Double { a.reduce(0, +) / Double(a.count) }
        func std(_ a: [Double]) -> Double { guard a.count > 1 else { return .nan }; let m = mean(a); return (a.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(a.count - 1)).squareRoot() }
        func corr(_ a: [Double], _ b: [Double]) -> Double {
            let p = zip(a, b).filter { $0.isFinite && $1.isFinite }; guard p.count > 1 else { return .nan }; let ma = mean(p.map(\.0)), mb = mean(p.map(\.1)); var sab = 0.0, sa = 0.0, sb = 0.0
            for (u, v) in p { sab += (u - ma) * (v - mb); sa += (u - ma) * (u - ma); sb += (v - mb) * (v - mb) }
            return sa * sb > 0 ? sab / (sa * sb).squareRoot() : .nan }
        func reg(_ y: [Double]) -> (slope: Double, r2: Double, resi: Double) {
            let N = Double(y.count), mx = (N + 1) / 2, my = mean(y); var xy = 0.0, xx = 0.0, yy = 0.0
            for (i, v) in y.enumerated() { let q = Double(i + 1) - mx; xy += q * (v - my); xx += q * q; yy += (v - my) * (v - my) }
            let s = xy / xx; return (s, yy > 0 ? xy * xy / (xx * yy) : .nan, y.last! - (my + s * (N - mx))) }
        func quant(_ a: [Double], _ q: Double) -> Double { let s = a.sorted(), p = q * Double(s.count - 1), i = Int(p); return i + 1 < s.count ? s[i] + (s[i + 1] - s[i]) * (p - Double(i)) : s[i] }
        let C = { (i: Int) in d[i].c }, dC = { (i: Int) in i > 0 ? d[i].c - d[i - 1].c : .nan }, dV = { (i: Int) in i > 0 ? d[i].v - d[i - 1].v : .nan }
        let wv = { (i: Int) in i > 0 ? abs(d[i].c / d[i - 1].c - 1) * d[i].v : .nan }
        func each(_ g: (Int) -> Double) { for w in W { f.append(g(w)) } }
        func fin(_ a: [Double]) -> [Double] { a.filter(\.isFinite) }
        each { n > $0 ? d[n - 1 - $0].c / c : .nan }
        each { mean(win($0, C)) / c }; each { std(win($0, C)) / c }; each { reg(win($0, C)).slope / c }; each { reg(win($0, C)).r2 }; each { reg(win($0, C)).resi / c }
        each { win($0) { d[$0].h }.max()! / c }; each { win($0) { d[$0].l }.min()! / c }; each { quant(win($0, C), 0.8) / c }; each { quant(win($0, C), 0.2) / c }
        each { let a = win($0, C); return (Double(a.filter { $0 < c }.count) + (Double(a.filter { $0 == c }.count) + 1) / 2) / Double(a.count) }
        each { let mn = win($0) { d[$0].l }.min()!, mx = win($0) { d[$0].h }.max()!; return (c - mn) / (mx - mn + e) }
        func imax(_ w: Int) -> Double { let a = win(w) { d[$0].h }; return Double(a.firstIndex(of: a.max()!)! + 1) }
        func imin(_ w: Int) -> Double { let a = win(w) { d[$0].l }; return Double(a.firstIndex(of: a.min()!)! + 1) }
        each { imax($0) / Double($0) }; each { imin($0) / Double($0) }; each { (imax($0) - imin($0)) / Double($0) }
        each { corr(win($0, C), win($0) { log(d[$0].v + 1) }) }
        each { corr(win($0) { $0 > 0 ? d[$0].c / d[$0 - 1].c : .nan }, win($0) { $0 > 0 ? log(d[$0].v / d[$0 - 1].v + 1) : .nan }) }
        let up = { (w: Int) in mean(win(w) { $0 > 0 && d[$0].c > d[$0 - 1].c ? 1 : 0 }) }, dn = { (w: Int) in mean(win(w) { $0 > 0 && d[$0].c < d[$0 - 1].c ? 1 : 0 }) }
        each(up); each(dn); each { up($0) - dn($0) }
        func share(_ g: @escaping (Int) -> Double, _ w: Int) -> (Double, Double, Double) { let a = fin(win(w, g)), p = a.reduce(0) { $0 + max($1, 0) }, q = a.reduce(0) { $0 + max(-$1, 0) }; return (p / (p + q + e), q / (p + q + e), (p - q) / (p + q + e)) }
        each { share(dC, $0).0 }; each { share(dC, $0).1 }; each { share(dC, $0).2 }
        each { mean(win($0) { d[$0].v }) / (x.v + e) }; each { std(win($0) { d[$0].v }) / (x.v + e) }; each { let a = fin(win($0, wv)); return std(a) / (mean(a) + e) }
        each { share(dV, $0).0 }; each { share(dV, $0).1 }; each { share(dV, $0).2 }
        return f
    }
    static let base: [String: String] = ["KMID": "today's candle body", "KLEN": "today's trading range", "KMID2": "body share of range", "KUP": "upper wick", "KUP2": "upper wick share", "KLOW": "lower wick", "KLOW2": "lower wick share", "KSFT": "close position in range", "KSFT2": "close position in range", "OPEN": "open vs close", "HIGH": "high vs close", "LOW": "low vs close", "VWAP": "average price vs close", "ROC": "earlier price vs now", "MA": "average price vs now", "STD": "volatility", "BETA": "trend slope", "RSQR": "trend steadiness", "RESI": "distance from trend", "MAX": "recent high vs now", "MIN": "recent low vs now", "QTLU": "upper price zone vs now", "QTLD": "lower price zone vs now", "RANK": "price rank", "RSV": "place in range", "IMAX": "how recent the high is", "IMIN": "how recent the low is", "IMXD": "high vs low timing", "CORR": "price and volume link", "CORD": "price and volume change link", "CNTP": "share of up days", "CNTN": "share of down days", "CNTD": "up minus down days", "SUMP": "gain share", "SUMN": "loss share", "SUMD": "gains minus losses", "VMA": "average volume vs today", "VSTD": "volume swings", "WVMA": "volume-weighted volatility", "VSUMP": "volume gain share", "VSUMN": "volume loss share", "VSUMD": "volume trend"]
    public static func words(_ f: String) -> String {
        if let w = base[f] { return w }; let b = f.trimmingCharacters(in: .decimalDigits), n = f.dropFirst(b.count)
        return (base[b] ?? b) + (n.isEmpty || n == "0" ? "" : ", \(n) days")
    }
}

/// Reads LightGBM's text model, predicts, and explains each prediction with exact path-dependent SHAP values.
public struct TreeModel: Sendable {
    struct Tree { var feature, left, right, dtype: [Int], threshold, leaf, leafN, nodeN: [Double] }
    public let names: [String]; let trees: [Tree]
    public init?(text: String) {
        var names: [String] = [], trees: [Tree] = [], cur: [String: String] = [:]
        func flush() { guard let f = cur["split_feature"] else { cur = [:]; return }
            func I(_ k: String) -> [Int] { (cur[k] ?? "").split(separator: " ").compactMap { Int($0) } }; func D(_ k: String) -> [Double] { (cur[k] ?? "").split(separator: " ").compactMap { Double($0) } }
            trees.append(Tree(feature: f.split(separator: " ").compactMap { Int($0) }, left: I("left_child"), right: I("right_child"), dtype: I("decision_type"), threshold: D("threshold"), leaf: D("leaf_value"), leafN: D("leaf_count"), nodeN: D("internal_count"))); cur = [:] }
        for raw in text.split(separator: "\n", omittingEmptySubsequences: true) {
            if raw.hasPrefix("Tree=") || raw.hasPrefix("end of trees") { flush(); if raw.hasPrefix("end") { break }; continue }
            guard let q = raw.firstIndex(of: "=") else { continue }; let k = String(raw[..<q]), v = String(raw[raw.index(after: q)...])
            if k == "feature_names" { names = v.split(separator: " ").map(String.init) } else { cur[k] = v }
        }
        guard !trees.isEmpty, !names.isEmpty else { return nil }; self.names = names; self.trees = trees
    }
    static func goLeft(_ t: Tree, _ n: Int, _ x: [Double]) -> Bool {
        var v = x[t.feature[n]]; let miss = (t.dtype[n] >> 2) & 3
        if v.isNaN { if miss == 2 { return t.dtype[n] & 2 != 0 }; v = 0 }
        if miss == 1, abs(v) <= 1e-35 { return t.dtype[n] & 2 != 0 }
        return v <= t.threshold[n]
    }
    public func predict(_ x: [Double]) -> Double { trees.reduce(0) { s, t in var n = 0; while n >= 0 { n = Self.goLeft(t, n, x) ? t.left[n] : t.right[n] }; return s + t.leaf[~n] } }

    struct Path { var f: Int, z, o, w: Double }
    public func contributions(_ x: [Double]) -> [Double] {
        var phi = [Double](repeating: 0, count: names.count)
        for t in trees {
            func count(_ n: Int) -> Double { n >= 0 ? t.nodeN[n] : t.leafN[~n] }
            func extend(_ m: [Path], _ z: Double, _ o: Double, _ f: Int) -> [Path] {
                var m = m; let l = m.count; m.append(Path(f: f, z: z, o: o, w: l == 0 ? 1 : 0))
                for i in stride(from: l - 1, through: 0, by: -1) { m[i + 1].w += o * m[i].w * Double(i + 1) / Double(l + 1); m[i].w = z * m[i].w * Double(l - i) / Double(l + 1) }
                return m }
            func unwound(_ m: [Path], _ i: Int) -> [Path] {
                var m = m; let l = m.count - 1, o = m[i].o, z = m[i].z; var n = m[l].w
                for j in stride(from: l - 1, through: 0, by: -1) {
                    if o != 0 { let q = m[j].w; m[j].w = n * Double(l + 1) / (Double(j + 1) * o); n = q - m[j].w * z * Double(l - j) / Double(l + 1) } else { m[j].w = m[j].w * Double(l + 1) / (z * Double(l - j)) } }
                for j in i..<l { m[j].f = m[j + 1].f; m[j].z = m[j + 1].z; m[j].o = m[j + 1].o }
                m.removeLast(); return m }
            func go(_ n: Int, _ m0: [Path], _ z: Double, _ o: Double, _ f: Int) {
                var m = extend(m0, z, o, f)
                if n < 0 { for i in 1..<max(m.count, 1) { let w = unwound(m, i).reduce(0) { $0 + $1.w }; phi[m[i].f] += w * (m[i].o - m[i].z) * t.leaf[~n] }; return }
                let hot = Self.goLeft(t, n, x) ? t.left[n] : t.right[n], cold = hot == t.left[n] ? t.right[n] : t.left[n]; var iz = 1.0, io = 1.0
                if let k = m.indices.dropFirst().first(where: { m[$0].f == t.feature[n] }) { iz = m[k].z; io = m[k].o; m = unwound(m, k) }
                go(hot, m, iz * count(hot) / count(n), io, t.feature[n]); go(cold, m, iz * count(cold) / count(n), 0, t.feature[n])
            }
            go(0, [], 1, 1, -1)
        }
        return phi
    }
}
