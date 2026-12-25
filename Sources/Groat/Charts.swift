import GroatCore
import AppKit
import SwiftUI

struct ChartLine { var pts: [(t: Int, v: Double)], color: Color, width: CGFloat = 1.5, dash: [CGFloat] = [], gap: Set<Int> = [], pane = 0 }       // `gap`: do not draw onward from these times
struct Mark { var t: Int, above: Bool, color: Color, text = "", arrow = true }
struct Level { var v: Double, color: Color, text: String }
struct Bars { var t: Int, v: Double, color: Color }

/// Where things are on screen. Candles sit side by side, so nights and weekends take no space.
struct Geo { let times: [Int], step: Int, first: Double, count: Double, rect: CGRect, lo, hi: Double
    var w: CGFloat { rect.width / count }
    func index(_ t: Int) -> Double { guard let a = times.first, let z = times.last else { return 0 }; if t >= z { return Double(times.count - 1) + Double(t - z) / Double(step) }; if t < a { return Double(t - a) / Double(step) }
        var l = 0, r = times.count - 1; while l < r { let m = (l + r + 1) / 2; if times[m] <= t { l = m } else { r = m - 1 } }; return Double(l) }
    func x(_ i: Double) -> CGFloat { rect.minX + (i - first + 0.5) * w }; func x(t: Int) -> CGFloat { x(index(t)) }
    func y(_ v: Double) -> CGFloat { rect.maxY - (v - lo) / max(hi - lo, 1e-12) * rect.height } }

/// Candles with lines, levels, markers, an optional lower pane, and room for custom layers. Scroll or drag to move, pinch or ⌘-scroll to zoom.
struct PriceChart: View {
    var candles: [Candle], step: Int; var lines: [ChartLine] = [], levels: [Level] = [], marks: [Mark] = [], bars: [Bars] = [], dots: [(t: Int, v: Double)] = [], limit: Double?, show = 160, pad = 6, up = T.upFill, down = T.downFill, barUnit = "x"
    /// A line of closing prices in place of candles; a lower pane that starts at zero; and how to write its numbers.
    var plain = false, fromZero = false, lowerText: ((Double) -> String)?
    var back: ((GraphicsContext, Geo) -> Void)?, front: ((GraphicsContext, Geo) -> Void)?
    @Local private var off = 0.0; @Local private var n = 0.0; @Local private var hover: CGPoint?
    var body: some View { GeometryReader { g in let size = g.size
        Canvas { c, s in draw(c, s) }.overlay(Pointer(move: { hover = $0 }, pan: { d in let k = visible(size); off = min(max(off + d / ((size.width - 66) / k), -Double(pad)), max(Double(candles.count) - 10, 0)) }, zoom: { f in n = min(max(visible(size) * f, 15), Double(max(candles.count, 20) + pad)) }, reset: { off = 0; n = 0 })) }
        .accessibilityElement().accessibilityLabel("Price chart, last \(Fmt.price(candles.last?.c))") }
    func visible(_ s: CGSize) -> Double { n > 0 ? n : Double(min(show, candles.count) + pad) }

    func draw(_ c: GraphicsContext, _ s: CGSize) {
        guard candles.count > 1 else { return }; let lower = !bars.isEmpty || lines.contains { $0.pane == 1 }, axis: CGFloat = 66, foot: CGFloat = 18, lowH: CGFloat = lower ? min(max(s.height * 0.24, 50), 130) : 0, main = CGRect(x: 0, y: 6, width: max(s.width - axis, 20), height: max(s.height - foot - lowH - 10, 20)), k = visible(s), first = Double(candles.count + pad) - k - off
        let a = max(0, Int(first)), b = min(candles.count, Int(first + k) + 1); guard a < b else { return }; let vis = candles[a..<b], T0 = vis.first!.t, T1 = vis.last!.t
        var lo = vis.map(\.l).min()!, hi = vis.map(\.h).max()!; for l in lines where l.pane == 0 { for p in l.pts where p.t >= T0 && p.t <= T1 { lo = min(lo, p.v); hi = max(hi, p.v) } }; let m = max((hi - lo) * 0.06, hi * 1e-5); lo -= m; hi += m
        let g = Geo(times: candles.map(\.t), step: step, first: first, count: k, rect: main, lo: lo, hi: hi); var clip = c; clip.clip(to: Path(main))
        for v in Self.ticks(lo, hi, Int(main.height / 42)) { let y = g.y(v); c.stroke(Path { $0.move(to: .init(x: 0, y: y)); $0.addLine(to: .init(x: main.maxX, y: y)) }, with: .color(Color(0x161A1B))); c.draw(Text(Self.lab(v, hi - lo)).font(T.mono(10)).foregroundStyle(T.dim), at: .init(x: main.maxX + 5, y: y), anchor: .leading) }
        back?(clip, g)
        let w = g.w, bw = max(min(w * 0.72, 14), 1); var U = Path(), D = Path(), UW = Path(), DW = Path()
        for i in a..<b { let x = candles[i], cx = g.x(Double(i)), y0 = g.y(max(x.o, x.c)), y1 = g.y(min(x.o, x.c)), box = CGRect(x: cx - bw / 2, y: y0, width: bw, height: max(y1 - y0, 1)), wick = CGRect(x: cx - 0.5, y: g.y(x.h), width: 1, height: max(g.y(x.l) - g.y(x.h), 1)); if x.c >= x.o { U.addRect(box); UW.addRect(wick) } else { D.addRect(box); DW.addRect(wick) } }
        if plain { stroke(clip, ChartLine(pts: vis.map { ($0.t, $0.c) }, color: T.white, width: 1.6), g) } else { clip.fill(UW, with: .color(up.opacity(0.75))); clip.fill(DW, with: .color(down.opacity(0.75))); clip.fill(U, with: .color(up)); clip.fill(D, with: .color(down)) }
        for l in lines where l.pane == 0 { stroke(clip, l, g) }; front?(clip, g)
        for m in marks where m.t >= T0 - step && m.t <= T1 + step { let i = Int(g.index(m.t)); guard candles.indices.contains(i) else { continue }; let x = g.x(Double(i)), y = m.above ? g.y(candles[i].h) - 9 : g.y(candles[i].l) + 9, q: CGFloat = m.arrow ? 5 : 3; if m.arrow { clip.fill(Path { p in let d: CGFloat = m.above ? 1 : -1; p.move(to: .init(x: x, y: y + q * d)); p.addLine(to: .init(x: x - q, y: y - q * d * 0.7)); p.addLine(to: .init(x: x + q, y: y - q * d * 0.7)) }, with: .color(m.color)) } else { clip.fill(Path(ellipseIn: .init(x: x - q, y: y - q, width: q * 2, height: q * 2)), with: .color(m.color)) }; if !m.text.isEmpty { clip.draw(Text(m.text).font(T.mono(9.5)).foregroundStyle(m.color), at: .init(x: x, y: y + (m.above ? -12 : 12))) } }
        var used: [CGFloat] = []; for l in levels where l.v > lo && l.v < hi { let y = g.y(l.v); clip.stroke(Path { $0.move(to: .init(x: 0, y: y)); $0.addLine(to: .init(x: main.maxX, y: y)) }, with: .color(l.color.opacity(0.65)), style: .init(lineWidth: 1, dash: [3, 4])); var ty = y; while used.contains(where: { abs($0 - ty) < 12 }) { ty += 12 }; used.append(ty); let t = c.resolve(Text(l.text).font(T.mono(9.5)).foregroundStyle(l.color)), z = t.measure(in: s); c.fill(Path(CGRect(x: main.maxX - z.width - 8, y: ty - 6, width: z.width + 6, height: 12)), with: .color(.black.opacity(0.75))); c.draw(t, at: .init(x: main.maxX - 5, y: ty), anchor: .trailing) }
        if off <= 0.5, let q = candles.last { tag(c, Self.lab(q.c, hi - lo), g.y(q.c), main.maxX, q.c >= q.o ? up : down) }
        let each = max(1, Int(74 / w)); for i in stride(from: (a / each + 1) * each, to: b, by: each) { let x = g.x(Double(i)); if x < main.maxX - 24, x > 24 { c.draw(Text(Self.time(candles[i].t, step, Int(k) * step)).font(T.mono(10)).foregroundStyle(T.dim), at: .init(x: x, y: s.height - 8)) } }
        if lower { let r = CGRect(x: 0, y: main.maxY + 8, width: main.width, height: lowH - 8), L = lines.filter { $0.pane == 1 }, vb = bars.filter { $0.t >= T0 && $0.t <= T1 }, pv = L.flatMap { $0.pts.filter { $0.t >= T0 && $0.t <= T1 }.map(\.v) }, top = max(vb.map { abs($0.v) }.max() ?? 0, dots.filter { $0.t >= T0 && $0.t <= T1 }.map { abs($0.v) }.max() ?? 0, (limit ?? 0) * 1.15, bars.isEmpty ? 0 : pv.map(abs).max() ?? 0), g2 = Geo(times: g.times, step: step, first: first, count: k, rect: r, lo: bars.isEmpty ? pv.min() ?? 0 : fromZero ? 0 : -top, hi: bars.isEmpty ? pv.max() ?? 1 : top); var c2 = c; c2.clip(to: Path(r)); c.stroke(Path { $0.move(to: .init(x: 0, y: r.minY - 4)); $0.addLine(to: .init(x: s.width, y: r.minY - 4)) }, with: .color(T.line))
            for v in bars.isEmpty ? [g2.lo, g2.hi] : fromZero ? [top] : [limit ?? top, 0, -(limit ?? top)] { c.draw(Text(lowerText?(v) ?? Fmt.num(v, 1) + barUnit).font(T.mono(9.5)).foregroundStyle(T.dim), at: .init(x: r.maxX + 5, y: min(max(g2.y(v), r.minY + 5), r.maxY - 5)), anchor: .leading); if !bars.isEmpty { c2.stroke(Path { $0.move(to: .init(x: 0, y: g2.y(v))); $0.addLine(to: .init(x: r.maxX, y: g2.y(v))) }, with: .color(T.line), style: .init(dash: v == 0 ? [] : [3, 3])) } }
            for q in vb { let x = g2.x(t: q.t), y = g2.y(q.v), z = g2.y(0); c2.fill(Path(CGRect(x: x - bw / 2, y: min(y, z), width: bw, height: abs(y - z))), with: .color(q.color)) }; for d in dots where d.t >= T0 { c2.fill(Path(ellipseIn: .init(x: g2.x(t: d.t) - 1.8, y: g2.y(d.v) - 1.8, width: 3.6, height: 3.6)), with: .color(Color(0xE8C93C))) }; for l in L { stroke(c2, l, g2) } }
        if let h = hover, h.x < main.maxX { let i = min(max(Int((h.x - main.minX) / w + first), 0), candles.count - 1), q = candles[i], x = g.x(Double(i)); c.stroke(Path { $0.move(to: .init(x: x, y: 0)); $0.addLine(to: .init(x: x, y: s.height - foot)) }, with: .color(T.dim.opacity(0.5)), style: .init(dash: [3, 3])); if h.y < main.maxY { c.stroke(Path { $0.move(to: .init(x: 0, y: h.y)); $0.addLine(to: .init(x: main.maxX, y: h.y)) }, with: .color(T.dim.opacity(0.5)), style: .init(dash: [3, 3])); tag(c, Self.lab(lo + (main.maxY - h.y) / main.height * (hi - lo), hi - lo), h.y, main.maxX, Color(0x454C4E), white: true) }
            let t = c.resolve(Text("\(step >= 86400 ? Fmt.date(q.t) : Fmt.stamp(q.t))  O \(Fmt.price(q.o))  H \(Fmt.price(q.h))  L \(Fmt.price(q.l))  C \(Fmt.price(q.c))").font(T.mono(10.5)).foregroundStyle(q.c >= q.o ? T.up : T.down)), z = t.measure(in: s); c.fill(Path(CGRect(x: 4, y: 3, width: z.width + 10, height: 17)), with: .color(.black.opacity(0.82))); c.draw(t, at: .init(x: 9, y: 11.5), anchor: .leading) }
    }
    func stroke(_ c: GraphicsContext, _ l: ChartLine, _ g: Geo) { var p = Path(), pen = false; for q in l.pts { let i = g.index(q.t); if i < g.first - 2 || i > g.first + g.count + 2 { if i < g.first - 2, l.pts.count > 3 { pen = false; continue } }; let at = CGPoint(x: g.x(i), y: g.y(q.v)); if pen { p.addLine(to: at) } else { p.move(to: at) }; pen = !l.gap.contains(q.t) }; c.stroke(p, with: .color(l.color), style: .init(lineWidth: l.width, lineJoin: .round, dash: l.dash)) }
    func tag(_ c: GraphicsContext, _ s: String, _ y: CGFloat, _ x: CGFloat, _ k: Color, white: Bool = false) { c.fill(Path(CGRect(x: x + 1, y: y - 8, width: 65, height: 16)), with: .color(k)); c.draw(Text(s).font(T.mono(10, .semibold)).foregroundStyle(white ? T.white : .black), at: .init(x: x + 5, y: y), anchor: .leading) }
    static func ticks(_ lo: Double, _ hi: Double, _ n: Int) -> [Double] { let r = (hi - lo) / Double(max(n, 1)); guard r > 0, r.isFinite else { return [] }; let m = pow(10, floor(log10(r))), st = [1, 2, 2.5, 5, 10].map { $0 * m }.first { $0 >= r } ?? r; return Array(stride(from: ceil(lo / st) * st, through: hi, by: st).prefix(40)) }
    static func lab(_ v: Double, _ span: Double) -> String { Fmt.num(v, span > 400 ? 0 : span > 4 ? 2 : span > 0.4 ? 3 : 4) }
    static func time(_ t: Int, _ step: Int, _ span: Int) -> String { step >= 86400 ? (span > 200 * 86400 ? Fmt.month(t) : Fmt.day(t)) : span > 3 * 86400 ? Fmt.day(t) : Fmt.clock(t) }
}

/// Mouse and trackpad input that SwiftUI does not offer.
struct Pointer: NSViewRepresentable { var move: (CGPoint?) -> Void, pan: (Double) -> Void, zoom: (Double) -> Void, reset: () -> Void
    final class V: NSView { var p: Pointer?; override var isFlipped: Bool { true }; private var last: CGPoint = .zero
        override func updateTrackingAreas() { trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)); super.updateTrackingAreas() }
        override func mouseMoved(with e: NSEvent) { p?.move(convert(e.locationInWindow, from: nil)) }; override func mouseExited(with e: NSEvent) { p?.move(nil) }
        override func mouseDown(with e: NSEvent) { last = e.locationInWindow; if e.clickCount == 2 { p?.reset() } }; override func mouseDragged(with e: NSEvent) { let q = e.locationInWindow; p?.pan(q.x - last.x); last = q }
        override func scrollWheel(with e: NSEvent) { if e.modifierFlags.contains(.command) { p?.zoom(1 - e.scrollingDeltaY * 0.01) } else if abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) { p?.pan(e.scrollingDeltaX) } else { nextResponder?.scrollWheel(with: e) } }
        override func magnify(with e: NSEvent) { p?.zoom(1 - e.magnification) } }
    func makeNSView(context: Context) -> V { V() }; func updateNSView(_ v: V, context: Context) { v.p = self } }

/// Lines over time, for equity curves and ratios.
struct CurveChart: View { var series: [(name: String, color: Color, pts: [(t: Int, v: Double)])], fmt: (Double) -> String = { Fmt.num($0) }, fill = false; @Local private var hover: CGPoint?
    var body: some View { Canvas { c, s in
        let all = series.flatMap(\.pts); guard let t0 = all.map(\.t).min(), let t1 = all.map(\.t).max(), t1 > t0 else { return }; let r = CGRect(x: 0, y: 8, width: s.width - 66, height: s.height - 28); var lo = all.map(\.v).min()!, hi = all.map(\.v).max()!; let m = max((hi - lo) * 0.07, abs(hi) * 1e-4 + 1e-9); lo -= m; hi += m
        let X = { (t: Int) in r.width * CGFloat(t - t0) / CGFloat(t1 - t0) }, Y = { (v: Double) in r.maxY - (v - lo) / (hi - lo) * r.height }
        for v in PriceChart.ticks(lo, hi, Int(r.height / 40)) { c.stroke(Path { $0.move(to: .init(x: 0, y: Y(v))); $0.addLine(to: .init(x: r.maxX, y: Y(v))) }, with: .color(Color(0x161A1B))); c.draw(Text(fmt(v)).font(T.mono(10)).foregroundStyle(T.dim), at: .init(x: r.maxX + 5, y: Y(v)), anchor: .leading) }
        let n = max(Int(r.width / 90), 1); for i in 0..<n { let t = t0 + (t1 - t0) * (2 * i + 1) / (2 * n); c.draw(Text(t1 - t0 > 200 * 86400 ? Fmt.month(t) : Fmt.day(t)).font(T.mono(10)).foregroundStyle(T.dim), at: .init(x: X(t), y: s.height - 8)) }
        for q in series { var p = Path(); for (i, a) in q.pts.enumerated() { let z = CGPoint(x: X(a.t), y: Y(a.v)); if i == 0 { p.move(to: z) } else { p.addLine(to: z) } }; if fill, let a = q.pts.first, let b = q.pts.last { var f = p; f.addLine(to: .init(x: X(b.t), y: Y(min(max(0, lo), hi)))); f.addLine(to: .init(x: X(a.t), y: Y(min(max(0, lo), hi)))); c.fill(f, with: .color(q.color.opacity(0.18))) }; c.stroke(p, with: .color(q.color), style: .init(lineWidth: 1.6, lineJoin: .round)) }
        if let h = hover, h.x < r.maxX { let t = t0 + Int(h.x / r.width * CGFloat(t1 - t0)); c.stroke(Path { $0.move(to: .init(x: h.x, y: 0)); $0.addLine(to: .init(x: h.x, y: r.maxY)) }, with: .color(T.dim.opacity(0.5)), style: .init(dash: [3, 3])); let vals = series.compactMap { q in q.pts.last { $0.t <= t }.map { (q.name, q.color, $0.v) } }; var x: CGFloat = 8; let d = c.resolve(Text(Fmt.date(t)).font(T.mono(10.5)).foregroundStyle(T.white)); c.fill(Path(CGRect(x: 3, y: 2, width: min(r.maxX - 3, 480), height: 17)), with: .color(.black.opacity(0.8))); c.draw(d, at: .init(x: x, y: 10.5), anchor: .leading); x += d.measure(in: s).width + 14; for v in vals { let z = c.resolve(Text("\(v.0) \(fmt(v.2))").font(T.mono(10.5)).foregroundStyle(v.1)); c.draw(z, at: .init(x: x, y: 10.5), anchor: .leading); x += z.measure(in: s).width + 14 } } }
        .onContinuousHover { if case .active(let p) = $0 { hover = p } else { hover = nil } }.accessibilityElement().accessibilityLabel(series.map { "\($0.name) \(fmt($0.pts.last?.v ?? 0))" }.joined(separator: ", ")) } }

func squarify(_ v: [Double], _ r: CGRect) -> [CGRect] { var out: [CGRect] = [], a = v[...], x = r.minX, y = r.minY, w = r.width, h = r.height; let tot = v.reduce(0, +); guard tot > 0, w > 0, h > 0 else { return v.map { _ in .zero } }; let k = Double(w * h) / tot
    while let f = a.first { let side = Double(min(w, h)); var row: [Double] = [], s = 0.0, best = Double.infinity, nx = Optional(f); while let q = nx { let z = q * k, S = s + z, th = S / side, worst = (row + [z]).map { max(th * th / $0, $0 / (th * th)) }.max()!; if !row.isEmpty, worst > best { break }; best = worst; s = S; row.append(z); a = a.dropFirst(); nx = a.first }
        let t = CGFloat(s / max(side, 1e-9)); var o: CGFloat = 0; for z in row { let l = CGFloat(z) / max(t, 1e-9); out.append(w >= h ? CGRect(x: x, y: y + o, width: t, height: l) : CGRect(x: x + o, y: y, width: l, height: t)); o += l }; if w >= h { x += t; w -= t } else { y += t; h -= t }; if w <= 0 || h <= 0 { while out.count < v.count { out.append(.zero) }; break } }
    return out }
