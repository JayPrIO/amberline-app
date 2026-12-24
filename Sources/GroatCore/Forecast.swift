import Accelerate
import Foundation

/// Kronos-small (MIT, shiyu-coder) in plain Swift. The 400-candle history is read once and shared by all 100 paths,
/// so only the 44 new steps are worked out per path.
public final class Forecaster: @unchecked Sendable {
    public struct Result: Codable, Sendable { public var made: Double, lastTime: Int, lastPrice: Double, times: [Int], paths: [[Double]], seconds: Double }
    struct Mat { var r, c: Int, d: [Float] }
    private var W: [String: Mat] = [:]
    public static let lookback = 400, ahead = 44

    public init(file: URL) throws {
        let raw = try Data(contentsOf: file, options: .mappedIfSafe); let n = Int(raw.prefix(4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
        guard let idx = try JSONSerialization.jsonObject(with: raw[4..<(4 + n)]) as? [String: [Any]] else { throw CocoaError(.fileReadCorruptFile) }
        raw.withUnsafeBytes { p in
            for (k, v) in idx { let off = 4 + n + (v[0] as! Int), sh = v[1] as! [Int], count = sh.reduce(1, *); var o = [Float](repeating: 0, count: count)
                for i in 0..<count { o[i] = Float(Float16(bitPattern: p.loadUnaligned(fromByteOffset: off + i * 2, as: UInt16.self))) }
                W[k] = sh.count == 2 ? Mat(r: sh[0], c: sh[1], d: o) : Mat(r: 1, c: count, d: o) }
        }
    }
    private func w(_ k: String) -> Mat { guard let m = W[k] else { fatalError("missing weight \(k)") }; return m }
    static func mul(_ a: UnsafePointer<Float>, _ ar: Int, _ ac: Int, _ b: UnsafePointer<Float>, _ bc: Int, _ o: UnsafeMutablePointer<Float>, add: Bool = false, bT: Bool = false) {
        cblas_sgemm(CblasRowMajor, CblasNoTrans, bT ? CblasTrans : CblasNoTrans, Int32(ar), Int32(bc), Int32(ac), 1, a, Int32(ac), b, Int32(bT ? ac : bc), add ? 1 : 0, o, Int32(bc)) }
    /// y = x W^T + b
    func linear(_ x: [Float], _ name: String) -> [Float] {
        let m = w(name + ".weight"), n = x.count / m.c; var o = [Float](repeating: 0, count: n * m.r); Self.mul(x, n, m.c, m.d, m.r, &o, bT: true)
        if let b = W[name + ".bias"] { for i in 0..<n { for j in 0..<m.r { o[i * m.r + j] += b.d[j] } } }
        return o }
    func rms(_ x: [Float], _ name: String) -> [Float] {
        let g = w(name + ".weight").d, d = g.count; var o = x
        for i in stride(from: 0, to: x.count, by: d) { var s: Float = 0; for j in 0..<d { s += x[i + j] * x[i + j] }; let k = 1 / (s / Float(d) + 1e-5).squareRoot(); for j in 0..<d { o[i + j] = x[i + j] * k * g[j] } }
        return o }
    static func rope(_ x: inout [Float], heads: Int, dim: Int, pos: (Int) -> Int) {
        let hd = dim / heads, hf = hd / 2, inv = (0..<hf).map { 1 / pow(10000, Float(2 * $0) / Float(hd)) }
        for i in 0..<(x.count / dim) { let p = Float(pos(i)); for f in 0..<hf { let c = cos(p * inv[f]), s = sin(p * inv[f]); for h in 0..<heads { let a = i * dim + h * hd + f, b = a + hf, u = x[a], v = x[b]; x[a] = u * c - v * s; x[b] = v * c + u * s } } } }

    /// Keys and values: one shared history plus each path's own steps.
    struct Cache { var P = 0, k: [Float] = [], v: [Float] = [], own: Int = 0, ok: [Float] = [], ov: [Float] = [] }
    /// Attention for the shared history (one sequence, causal).
    func attendPrompt(_ x: [Float], _ n: String, heads: Int, _ c: inout Cache) -> [Float] {
        let d = w(n + ".q_proj.weight").r, T = x.count / d, hd = d / heads; var q = linear(x, n + ".q_proj"), k = linear(x, n + ".k_proj"); let v = linear(x, n + ".v_proj")
        Self.rope(&q, heads: heads, dim: d) { $0 }; Self.rope(&k, heads: heads, dim: d) { $0 }; c = Cache(P: T, k: k, v: v); var o = [Float](repeating: 0, count: x.count), s = [Float](repeating: 0, count: T * T); let sc = 1 / Float(hd).squareRoot()
        for h in 0..<heads {
            q.withUnsafeBufferPointer { qp in k.withUnsafeBufferPointer { kp in cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasTrans, Int32(T), Int32(T), Int32(hd), sc, qp.baseAddress! + h * hd, Int32(d), kp.baseAddress! + h * hd, Int32(d), 0, &s, Int32(T)) } }
            for i in 0..<T { var m = -Float.infinity; for j in 0...i { m = max(m, s[i * T + j]) }; var z: Float = 0; for j in 0...i { let e = exp(s[i * T + j] - m); s[i * T + j] = e; z += e }; for j in 0..<T { s[i * T + j] = j <= i ? s[i * T + j] / z : 0 } }
            v.withUnsafeBufferPointer { vp in o.withUnsafeMutableBufferPointer { op in cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasNoTrans, Int32(T), Int32(hd), Int32(T), 1, s, Int32(T), vp.baseAddress! + h * hd, Int32(d), 0, op.baseAddress! + h * hd, Int32(d)) } }
        }
        return linear(o, n + ".out_proj") }
    /// Attention for one new step of every path. `rotary` is off for the cross layer, as in the original's one-token call.
    func attendStep(_ qx: [Float], kv: [Float]?, _ n: String, heads: Int, _ c: inout Cache, rotary: Bool, maxOwn: Int) -> [Float] {
        let d = w(n + ".q_proj.weight").r, B = qx.count / d, hd = d / heads, P = c.P; var q = linear(qx, n + ".q_proj"); let pos = P + c.own
        if rotary { Self.rope(&q, heads: heads, dim: d) { _ in pos } }
        if let kv { var k = linear(kv, n + ".k_proj"); let v = linear(kv, n + ".v_proj"); if rotary { Self.rope(&k, heads: heads, dim: d) { _ in pos } }
            if c.ok.isEmpty { c.ok = [Float](repeating: 0, count: B * maxOwn * d); c.ov = c.ok }
            for b in 0..<B { let at = (b * maxOwn + c.own) * d; for j in 0..<d { c.ok[at + j] = k[b * d + j]; c.ov[at + j] = v[b * d + j] } }
            c.own += 1 }
        let own = c.own; var o = [Float](repeating: 0, count: qx.count), s = [Float](repeating: 0, count: B * P), r = [Float](repeating: 0, count: B * max(own, 1)); let sc = 1 / Float(hd).squareRoot()
        for h in 0..<heads {
            q.withUnsafeBufferPointer { qp in c.k.withUnsafeBufferPointer { kp in cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasTrans, Int32(B), Int32(P), Int32(hd), sc, qp.baseAddress! + h * hd, Int32(d), kp.baseAddress! + h * hd, Int32(d), 0, &s, Int32(P)) } }
            for b in 0..<B {
                var m = -Float.infinity; for j in 0..<P { m = max(m, s[b * P + j]) }
                for t in 0..<own { var u: Float = 0; let ka = (b * maxOwn + t) * d + h * hd; for j in 0..<hd { u += q[b * d + h * hd + j] * c.ok[ka + j] }; r[b * own + t] = u * sc; m = max(m, u * sc) }
                var z: Float = 0; for j in 0..<P { let e = exp(s[b * P + j] - m); s[b * P + j] = e; z += e }; for t in 0..<own { let e = exp(r[b * own + t] - m); r[b * own + t] = e; z += e }
                for j in 0..<P { s[b * P + j] /= z }; for t in 0..<own { r[b * own + t] /= z } }
            c.v.withUnsafeBufferPointer { vp in o.withUnsafeMutableBufferPointer { op in cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasNoTrans, Int32(B), Int32(hd), Int32(P), 1, s, Int32(P), vp.baseAddress! + h * hd, Int32(d), 0, op.baseAddress! + h * hd, Int32(d)) } }
            for b in 0..<B { for t in 0..<own { let va = (b * maxOwn + t) * d + h * hd, p = r[b * own + t]; for j in 0..<hd { o[b * d + h * hd + j] += p * c.ov[va + j] } } }
        }
        return linear(o, n + ".out_proj") }
    func ffn(_ x: [Float], _ n: String) -> [Float] { var a = linear(x, n + ".w1"); let b = linear(x, n + ".w3"); for i in a.indices { a[i] = a[i] / (1 + exp(-a[i])) * b[i] }; return linear(a, n + ".w2") }
    func plus(_ a: [Float], _ b: [Float]) -> [Float] { vDSP.add(a, b) }
    func prompt(_ x: [Float], _ pre: String, layers: Int, heads: Int, _ cs: inout [Cache]) -> [Float] { var x = x; cs = []
        for i in 0..<layers { let n = "\(pre).\(i)"; var c = Cache(); x = plus(x, attendPrompt(rms(x, n + ".norm1"), n + ".self_attn", heads: heads, &c)); x = plus(x, ffn(rms(x, n + ".norm2"), n + ".ffn")); cs.append(c) }
        return x }
    func step(_ x: [Float], _ pre: String, layers: Int, heads: Int, _ cs: inout [Cache], maxOwn: Int) -> [Float] { var x = x
        for i in 0..<layers { let n = "\(pre).\(i)", a = rms(x, n + ".norm1"); x = plus(x, attendStep(a, kv: a, n + ".self_attn", heads: heads, &cs[i], rotary: true, maxOwn: maxOwn)); x = plus(x, ffn(rms(x, n + ".norm2"), n + ".ffn")) }
        return x }

    // MARK: Tokens
    static func stamp(_ t: Int) -> [Int] { let c = Trend.utc.dateComponents([.minute, .hour, .weekday, .day, .month], from: Date(timeIntervalSince1970: Double(t))); return [c.minute!, c.hour!, (c.weekday! + 5) % 7, c.day!, c.month!] }
    func embed(_ s1: [Int], _ s2: [Int], _ ts: [Int]) -> [Float] {
        let a = w("m.embedding.emb_s1.weight"), b = w("m.embedding.emb_s2.weight"), d = a.c, k = Float(d).squareRoot(); var x = [Float](repeating: 0, count: s1.count * 2 * d)
        for i in s1.indices { for j in 0..<d { x[i * 2 * d + j] = a.d[s1[i] * d + j] * k; x[(i * 2 + 1) * d + j] = b.d[s2[i] * d + j] * k } }
        var o = linear(x, "m.embedding.fusion_proj")
        for (f, name) in ["minute", "hour", "weekday", "day", "month"].enumerated() { let e = w("m.time_emb.\(name)_embed.weight"); for i in ts.indices { let r = Self.stamp(ts[i])[f] * d; for j in 0..<d { o[i * d + j] += e.d[r + j] } } }
        return o }
    func tokens(_ x: [Float]) -> (s1: [Int], s2: [Int]) {
        var c: [Cache] = []; let z = linear(prompt(linear(x, "t.embed"), "t.encoder", layers: 3, heads: 4, &c), "t.quant_embed"), n = z.count / 20; var a = [Int](repeating: 0, count: n), b = a
        for i in 0..<n { for k in 0..<10 { if z[i * 20 + k] > 0 { a[i] |= 1 << k }; if z[i * 20 + 10 + k] > 0 { b[i] |= 1 << k } } }
        return (a, b) }
    func bits(_ a: [Int], _ b: [Int]) -> [Float] { let q = 1 / Float(20).squareRoot(); return a.indices.flatMap { i in (0..<10).map { a[i] >> $0 & 1 == 1 ? q : -q } + (0..<10).map { b[i] >> $0 & 1 == 1 ? q : -q } } }
    /// Nucleus sampling at temperature 1, top-p 0.9.
    static func sample(_ l: ArraySlice<Float>, _ g: inout some RandomNumberGenerator) -> Int {
        let m = l.max()!, e = l.map { exp($0 - m) }, z = e.reduce(0, +), ord = e.indices.sorted { e[$0] > e[$1] }; var cum: Float = 0, keep: [Int] = []
        for i in ord { keep.append(i); cum += e[i] / z; if cum > 0.9 { break } }
        var u = Float.random(in: 0..<1, using: &g) * keep.reduce(0) { $0 + e[$1] }; for i in keep { u -= e[i]; if u < 0 { return i } }; return keep.last! }

    static func normal(_ d: [Candle]) -> (x: [Float], mean: [Float], std: [Float]) {
        let rows = d.map { [Float($0.o), Float($0.h), Float($0.l), Float($0.c), Float($0.v), Float($0.v * ($0.o + $0.h + $0.l + $0.c) / 4)] }, n = Float(rows.count)
        let m = (0..<6).map { j in Float(rows.reduce(0.0) { $0 + Double($1[j]) } / Double(n)) }, s = (0..<6).map { j in Float((rows.reduce(0.0) { $0 + pow(Double($1[j]) - Double(m[j]), 2) } / Double(n)).squareRoot()) }
        return (rows.flatMap { r in (0..<6).map { min(max((r[$0] - m[$0]) / (s[$0] + 1e-5), -5), 5) } }, m, s) }

    /// `candles` are closed five-minute bars, oldest first. Returns closes for every path.
    public func run(_ candles: [Candle], paths B: Int = 100, seed: UInt64? = nil) -> Result? {
        let d = Array(candles.suffix(Self.lookback)); guard d.count == Self.lookback else { return nil }
        let t0 = Date(), A = Self.ahead, (x, mean, std) = Self.normal(d), (p1, p2) = tokens(x), last = d.last!.t; var g = Seeded(seed ?? UInt64.random(in: 1...UInt64.max))
        var cs: [Cache] = []; let ctx = rms(prompt(embed(p1, p2, d.map(\.t)), "m.transformer", layers: 8, heads: 8, &cs), "m.norm"), D = 512
        var dep = Cache(P: d.count, k: linear(ctx, "m.dep_layer.cross_attn.k_proj"), v: linear(ctx, "m.dep_layer.cross_attn.v_proj")), h = [Float](); for _ in 0..<B { h += ctx.suffix(D) }
        var S1: [[Int]] = [], S2: [[Int]] = []; let e1 = w("m.embedding.emb_s1.weight")
        for k in 0..<A {
            let l1 = linear(h, "m.head.proj_s1"), a = (0..<B).map { Self.sample(l1[($0 * 1024)..<(($0 + 1) * 1024)].enumeratedSlice, &g) }
            let sib = a.flatMap { Array(e1.d[($0 * D)..<(($0 + 1) * D)]) }, at = attendStep(sib, kv: k == 0 ? nil : h, "m.dep_layer.cross_attn", heads: 4, &dep, rotary: false, maxOwn: A)
            let l2 = linear(rms(plus(h, at), "m.dep_layer.norm"), "m.head.proj_s2"), b = (0..<B).map { Self.sample(l2[($0 * 1024)..<(($0 + 1) * 1024)].enumeratedSlice, &g) }
            S1.append(a); S2.append(b); if k < A - 1 { h = rms(step(embed(a, b, [Int](repeating: last + 300 * (k + 1), count: B)), "m.transformer", layers: 8, heads: 8, &cs, maxOwn: A), "m.norm") }
        }
        var dc: [Cache] = []; _ = prompt(linear(bits(p1, p2), "t.post_quant_embed"), "t.decoder", layers: 3, heads: 4, &dc); var out = [[Double]](repeating: [], count: B)
        for k in 0..<A { let z = linear(step(linear(bits(S1[k], S2[k]), "t.post_quant_embed"), "t.decoder", layers: 3, heads: 4, &dc, maxOwn: A), "t.head"); for b in 0..<B { out[b].append(Double(z[b * 6 + 3] * (std[3] + 1e-5) + mean[3])) } }
        return Result(made: Date().timeIntervalSince1970, lastTime: last + 300, lastPrice: d.last!.c, times: (1...A).map { last + 300 + 300 * $0 }, paths: out, seconds: Date().timeIntervalSince(t0)) }

    /// For the parity test: tokens, next-token scores and a decode, all without randomness.
    public func probe(_ d: [Candle], pick: Int) -> (s1: [Int], s2: [Int], l1: [Float], l2: [Float], dec: [Float]) {
        let (x, _, _) = Self.normal(d), (a, b) = tokens(x); var cs: [Cache] = []; let ctx = rms(prompt(embed(a, b, d.map(\.t)), "m.transformer", layers: 8, heads: 8, &cs), "m.norm"), h = Array(ctx.suffix(512))
        var dep = Cache(P: d.count, k: linear(ctx, "m.dep_layer.cross_attn.k_proj"), v: linear(ctx, "m.dep_layer.cross_attn.v_proj")); let e = w("m.embedding.emb_s1.weight")
        let at = attendStep(Array(e.d[(pick * 512)..<((pick + 1) * 512)]), kv: nil, "m.dep_layer.cross_attn", heads: 4, &dep, rotary: false, maxOwn: 1); var dc: [Cache] = []
        // Last five history steps go through the per-path code, so the cached route is checked too.
        let n = d.count - 5; _ = prompt(linear(bits(Array(a[..<n]), Array(b[..<n])), "t.post_quant_embed"), "t.decoder", layers: 3, heads: 4, &dc); var dec: [Float] = []
        for i in n..<d.count { dec += linear(step(linear(bits([a[i]], [b[i]]), "t.post_quant_embed"), "t.decoder", layers: 3, heads: 4, &dc, maxOwn: 5), "t.head") }
        return (a, b, linear(h, "m.head.proj_s1"), linear(rms(plus(h, at), "m.dep_layer.norm"), "m.head.proj_s2"), dec) }
}
extension ArraySlice where Element == Float { var enumeratedSlice: ArraySlice<Float> { ArraySlice(Array(self)) } }
struct Seeded: RandomNumberGenerator { var s: UInt64; init(_ s: UInt64) { self.s = s }
    mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) } }
