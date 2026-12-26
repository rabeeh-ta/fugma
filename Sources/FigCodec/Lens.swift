import Foundation
import CoreGraphics

/// Glass that bends what is behind it, rough texture, and blurs that grow along a line.
/// How the format's own apps work these out is not published. The settings are the format's; the sums here give the same kind of picture, not the same pixels:
///  - the edge of glass is `depth` wide; things behind shift inwards by 1.15 times `depth` times `bend` at the very edge, and by less further in, with the power 3.3.
///    Red shifts a tenth more and blue a tenth less when `parting` is 1. Frost blurs a little less than an even blur of that size, and clear glass still softens by half a unit.
///    All of these were fitted to pictures of the format's own app;
///  - light lies as a line about one unit wide on the edge that faces it, and half as strong on the opposite edge. At 0 degrees it comes from the right, at 45 from the top right.
///    Read from the same pictures, but only roughly;
///  - texture moves every point along the diagonal, by the height of the noise pattern times the radius. How far was measured too.
struct Lens {
  static let line: CGFloat = 1.25, opposite: CGFloat = 0.5, most: CGFloat = 1.15, parts: CGFloat = 0.1
  /// How strongly the edge bends, from the middle of the glass outwards.
  static let curve: [Float] = (0...512).map { pow(Float($0) / 512, 3.3) }
  static func frost(_ r: CGFloat) -> CGFloat { hypot(r * 0.42, 0.5) }
  let depth: CGFloat, bend: CGFloat, parting: CGFloat
  /// The furthest anything shifts, in the layer's units.
  var far: CGFloat { depth * bend * Self.most * (1 + parting * Self.parts) }
  init(_ e: Effect, _ px: CGFloat) { let x = e.extra; depth = max(x?.depth ?? 0, 0); bend = min(max(x?.bend ?? 0, 0), 1); parting = min(max(x?.parting ?? 0, 0), 1) }
}

/// How far pixels are from an outline, and which way is in.
private struct Rim {
  var w = 0, h = 0, v: [SIMD3<Float>] = []
  private struct Side { let a: SIMD2<Float>, d: SIMD2<Float>, l: Float, n: SIMD2<Float>; var from: SIMD2<Float>, to: SIMD2<Float> }
  /// nil when no part of the outline is within `width` of `r`. `back` turns device pixels into the layer's units.
  init?(_ s: CGPath, _ rule: CGPathFillRule, _ width: CGFloat, _ r: CGRect, _ back: CGAffineTransform) {
    let near = r.applying(back).insetBy(dx: -width - 1, dy: -width - 1); var sides: [Side] = []
    func unit(_ v: SIMD2<Float>) -> SIMD2<Float> { v / max((v * v).sum().squareRoot(), 1e-9) }
    // A round outline comes as many short sides. Where two meet almost straight, the way in turns evenly from one to the next.
    func join(_ i: Int, _ j: Int) { let a = sides[i], b = sides[j], g = a.a + a.d * a.l - b.a; if (g * g).sum() < 1e-6, (a.n * b.n).sum() > 0.85 { let m = unit(a.n + b.n); sides[i].to = m; sides[j].from = m } }
    for run in Way.flat(s) { guard run.count > 1 else { continue }; let first = sides.count; defer { if sides.count > first + 1 { join(sides.count - 1, first) } }
      for (p, q) in zip(run, run.dropFirst()) where near.intersects(CGRect(x: min(p.x, q.x), y: min(p.y, q.y), width: max(abs(p.x - q.x), 1e-6), height: max(abs(p.y - q.y), 1e-6))) {
        let l = hypot(q.x - p.x, q.y - p.y); guard l > 1e-6 else { continue }; let n = CGPoint(x: -(q.y - p.y) / l, y: (q.x - p.x) / l), m = Curve.mix(p, q, 0.5), e = min(0.05, l / 4), inside = s.contains(CGPoint(x: m.x + n.x * e, y: m.y + n.y * e), using: rule), k: CGFloat = inside ? 1 : -1
        sides.append(Side(a: SIMD2(Float(p.x), Float(p.y)), d: SIMD2(Float((q.x - p.x) / l), Float((q.y - p.y) / l)), l: Float(l), n: SIMD2(Float(n.x * k), Float(n.y * k)), from: SIMD2(Float(n.x * k), Float(n.y * k)), to: SIMD2(Float(n.x * k), Float(n.y * k)))); if sides.count > first + 1 { join(sides.count - 2, sides.count - 1) } } }
    guard !sides.isEmpty else { return nil }
    w = Int(r.width); h = Int(r.height); v = Array(repeating: SIMD3(.infinity, 0, 0), count: w * h); let most = Float(width), block = 16, grow = Float(max(hypot(back.a, back.b), hypot(back.c, back.d))), half = Float(block) * 0.7072 * grow; var any = false
    func spot(_ x: CGFloat, _ y: CGFloat) -> SIMD2<Float> { let q = CGPoint(x: r.minX + x, y: r.maxY - y).applying(back); return SIMD2(Float(q.x), Float(q.y)) }
    @inline(__always) func gap(_ s: Side, _ p: SIMD2<Float>) -> (Float, SIMD2<Float>, Float) { let o = p - s.a, t = min(max((o * s.d).sum(), 0), s.l), g = o - s.d * t; return ((g * g).sum(), g, t) }
    // Small squares first: only the sides that can be nearest somewhere in one are looked at for its pixels.
    for by in stride(from: 0, to: h, by: block) { for bx in stride(from: 0, to: w, by: block) {
      let mid = spot(CGFloat(bx + block / 2), CGFloat(by + block / 2)), d = sides.map { gap($0, mid).0.squareRoot() }, least = d.min()!; if least - half > most { continue }; let few = zip(sides, d).filter { $0.1 <= least + 2 * half }.map(\.0); any = true
      for y in by..<min(by + block, h) { for x in bx..<min(bx + block, w) { let p = spot(CGFloat(x) + 0.5, CGFloat(y) + 0.5); var best = Float.infinity, way = SIMD2<Float>(0, 0)
        for s in few { let (d, g, t) = gap(s, p); if d < best { best = d; way = t > 0 && t < s.l || d < 0.01 ? unit(s.from + (s.to - s.from) * (t / s.l)) : (g * s.n).sum() < 0 ? -g / d.squareRoot() : g / d.squareRoot() } }
        best = best.squareRoot(); if best <= most { v[y * w + x] = SIMD3(best, way.x, way.y) } } } } }
    if !any { return nil }
  }
  @inline(__always) func at(_ x: Int, _ y: Int) -> SIMD3<Float> { v[y * w + x] }
}

extension Painter {
  func visible(_ c: CGContext, _ box: CGRect) -> CGRect { reachable(c).intersection(box.applying(c.ctm).insetBy(dx: -1, dy: -1).integral) }

  // MARK: Glass
  /// Paints the edge of glass over what is seen straight through it. `behind` draws that in device pixels.
  func bend(_ n: Node, _ c: CGContext, _ g: Lens, _ s: CGPath, _ px: CGFloat, _ behind: (CGContext) -> Void) {
    guard g.depth * g.bend * px >= 0.5 else { return }; let r = visible(c, s.boundingBox), m = c.ctm; guard !r.isNull, r.width >= 1, r.height >= 1, let rim = Rim(s, rule(n), g.depth, r, m.inverted()) else { return }
    let far = ceil(g.far * px) + 2, q = r.insetBy(dx: -far, dy: -far); guard let from = surface(q), let to = surface(r) else { return }; from.saveGState(); behind(from); from.restoreGState()
    guard let a = from.data?.assumingMemoryBound(to: UInt8.self), let b = to.data?.assumingMemoryBound(to: UInt8.self) else { return }
    let w = Int(r.width), h = Int(r.height), fw = from.width, fh = from.height, fr = from.bytesPerRow, off = Float(far), depth = Float(g.depth), most = Float(g.depth * g.bend * Lens.most), part = Float(g.parting * Lens.parts), curve = Lens.curve, ma = Float(m.a), mb = Float(m.b), mc = Float(m.c), md = Float(m.d)
    @inline(__always) func pick(_ x: Float, _ y: Float, _ k: Int) -> Float { let x = min(max(x, 0), Float(fw - 1)), y = min(max(y, 0), Float(fh - 1)), i = min(Int(x), fw - 2), j = min(Int(y), fh - 2), u = x - Float(i), t = y - Float(j), o = j * fr + i * 4 + k
      return (Float(a[o]) * (1 - u) + Float(a[o + 4]) * u) * (1 - t) + (Float(a[o + fr]) * (1 - u) + Float(a[o + fr + 4]) * u) * t }
    for y in 0..<h { let row = b + y * to.bytesPerRow; for x in 0..<w { let v = rim.at(x, y); guard v.x < depth else { continue }; let z = 1 - v.x / depth, k = curve[Int(max(z, 0) * 512)] * most
      // Rows run down, device coordinates up.
      let dx = (ma * v.y + mc * v.z) * k, dy = -(mb * v.y + md * v.z) * k, px = Float(x) + off, py = Float(y) + off, o = row + x * 4
      let al = pick(px + dx, py + dy, 3); o[3] = UInt8(al); o[1] = UInt8(min(pick(px + dx, py + dy, 1), al)); o[2] = UInt8(min(pick(px + dx * (1 + part), py + dy * (1 + part), 2), al)); o[0] = UInt8(min(pick(px + dx * (1 - part), py + dy * (1 - part), 0), al)) } }
    guard let im = to.makeImage(), !Self.isFlat(s) else { return }; c.saveGState(); defer { c.restoreGState() }; c.addPath(s); c.clip(using: rule(n)); onDevice(c) { c.draw(im, in: r) }
  }
  /// Light along the edges of glass.
  func shine(_ n: Node, _ c: CGContext, _ e: Effect, _ px: CGFloat) {
    let x = e.extra ?? EffectExtra(), wide = Lens.line; guard x.light > 0.001, wide * px > 0.3, let s = shape(n) else { return }
    let r = visible(c, s.boundingBox), m = c.ctm; guard !r.isNull, r.width >= 1, r.height >= 1, let rim = Rim(s, rule(n), wide, r, m.inverted()), let to = surface(r), let b = to.data else { return }
    let t = x.angle * .pi / 180, lx = Float(cos(t)), ly = Float(-sin(t)), most = Float(min(max(x.light, 0), 1)) * 1.4, w = Int(r.width), wideF = Float(wide)
    for y in 0..<Int(r.height) { let row = (b + y * to.bytesPerRow).assumingMemoryBound(to: UInt32.self); for i in 0..<w { let v = rim.at(i, y); guard v.x < wideF else { continue }
      let to = -(v.y * lx + v.z * ly), lit = to > 0 ? to : -to * Float(Lens.opposite), a = UInt32(max(min(lit * most, 1), 0) * min((wideF - v.x) * 2, 1) * 255); row[i] = a << 24 | a << 16 | a << 8 | a } }
    guard let im = to.makeImage(), !Self.isFlat(s) else { return }; c.saveGState(); defer { c.restoreGState() }; let open = plain; defer { plain = open }; plain = nil; c.addPath(s); c.clip(using: rule(n)); onDevice(c) { c.draw(im, in: r) }
  }

  // MARK: Texture
  @inline(__always) static func scramble(_ u: Int64, _ v: Int64, _ seed: UInt64) -> UInt64 { var h = UInt64(bitPattern: u &* 0x1F123BB5 ^ v &* 0x5D588B65 &+ 0x9E3779B9) ^ seed &* 0x2545F4914F6CDD1D; h = (h ^ h >> 30) &* 0xBF58476D1CE4E5B9; h = (h ^ h >> 27) &* 0x94D049BB133111EB; return h ^ h >> 31 }
  /// Draws a layer with every point of it moved a little. Returns false when that is too little to see.
  func textured(_ n: Node, _ c: CGContext, _ e: Effect, _ px: CGFloat, _ body: (CGContext) -> Void) -> Bool {
    let x = e.extra ?? EffectExtra(), far = e.radius * px; guard far >= 0.5 else { return false }; if job.stop != nil, job.around.contains(where: { $0 === n }) { return false }
    guard ready(n) else { return true }; let whole = n.extent.applying(c.ctm).integral, r = reachable(c).intersection(whole); guard !r.isNull, r.width >= 1, r.height >= 1 else { return true }
    let gx = max(x.grain.x, 0.1), gy = max(x.grain.y, 0.1), fine = max(gx, gy) * px < 0.6, edge = ceil(far) + 2, q = r.insetBy(dx: -edge, dy: -edge)
    guard let from = surface(q) else { return false }; from.saveGState(); from.concatenate(c.ctm); directly(from) { body(from) }; from.restoreGState(); if job.cancelled { return true }
    var im: CGImage?, at = r
    // Grains finer than the screen leave a soft edge.
    if fine, x.clip { im = from.makeImage(); at = q } else if fine { Self.blur(from, far * 0.2); im = from.makeImage(); at = q } else {
      guard let to = surface(r), let a = from.data, let b = to.data else { return false }; let back = c.ctm.inverted(), m = c.ctm, w = to.width, h = to.height, fw = from.width, fh = from.height
      let z = n.p.size ?? .zero, reach = Double(e.radius), mx = Double(m.a + m.c) * reach, my = Double(m.b + m.d) * reach, sx = Double(back.a / gx), sy = Double(back.b / gy), out = Int(edge)
      Grain.field { f in for y in 0..<h { let row = (b + y * to.bytesPerRow).assumingMemoryBound(to: UInt32.self), p = CGPoint(x: r.minX + 0.5, y: r.maxY - CGFloat(y) - 0.5).applying(back), px = Double((p.x - z.width / 2) / gx), py = Double((p.y - z.height / 2) / gy)
        for i in 0..<w { let k = Double(Grain.at(f, px + sx * Double(i), py + sy * Double(i))), u = i + out + Int((mx * k).rounded()), v = y + out - Int((my * k).rounded())
          if u >= 0, v >= 0, u < fw, v < fh { row[i] = (a + v * from.bytesPerRow).assumingMemoryBound(to: UInt32.self)[u] }
          // Kept inside its shape, a layer has the edge it always had: only points that are painted as much as before change.
          if x.clip { let own = (a + (y + out) * from.bytesPerRow).assumingMemoryBound(to: UInt32.self)[i + out]; if own >> 24 != row[i] >> 24 { row[i] = own } } } } }
      im = to.makeImage() }
    guard let im else { return false }; c.saveGState(); defer { c.restoreGState() }; let open = plain; defer { plain = open }; plain = nil
    onDevice(c) { c.draw(im, in: at) }; return true
  }

  // MARK: Blurs that grow
  /// Draws a few blurs of even strength and goes over from one to the next along the line. Only two are held at a time, each as large as the part that is drawn;
  /// the strong ones come from small pictures that are kept.
  func graded(_ n: Node, _ c: CGContext, _ e: Effect, _ x: EffectExtra, _ px: CGFloat, _ box: CGRect, _ draw: (CGContext, Effect) -> Void) -> Bool {
    let r = visible(c, box); guard !r.isNull, r.width >= 1, r.height >= 1 else { return true }
    let z = n.p.size ?? .zero, a = CGPoint(x: x.from.x * z.width, y: x.from.y * z.height), d = CGPoint(x: x.to.x * z.width - a.x, y: x.to.y * z.height - a.y), l = max(d.x * d.x + d.y * d.y, 1e-6), steps = 6
    let line = c.ctm.inverted().concatenating(CGAffineTransform(a: d.x / l, b: 0, c: d.y / l, d: 0, tx: -(a.x * d.x + a.y * d.y) / l, ty: 0)), n4 = CGFloat(steps)
    func place(_ p: CGPoint) -> CGFloat { min(max(p.applying(line).x, 0), 1) * n4 }
    let ends = [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY)].map(place), low = min(Int(ends.min()!), steps - 1), high = min(max(Int(ceil(ends.max()!)), low + 1), steps)
    func step(_ k: Int) -> CGContext? { guard let s = surface(r) else { return nil }; var q = Effect(); q.type = e.type; q.radius = x.startRadius + (e.radius - x.startRadius) * CGFloat(k) / n4; s.concatenate(c.ctm); let open = plain; plain = nil; draw(s, q); plain = open; return job.cancelled ? nil : s }
    guard let to = surface(r), let out = to.data?.assumingMemoryBound(to: UInt8.self), var last = step(low) else { return true }; let w = to.width, h = to.height, row = to.bytesPerRow
    for k in low + 1...high { guard let next = step(k), let p = last.data?.assumingMemoryBound(to: UInt8.self), let q = next.data?.assumingMemoryBound(to: UInt8.self) else { return true }
      for y in 0..<h { var f = CGPoint(x: r.minX + 0.5, y: r.maxY - CGFloat(y) - 0.5).applying(line).x; for i in 0..<w { let v = min(max(f, 0), 1) * n4; f += line.a; guard min(Int(v), steps - 1) == k - 1 else { continue }; let m = Int((v - CGFloat(k - 1)) * 256), o = y * row + i * 4; for j in o..<o + 4 { out[j] = UInt8((Int(p[j]) * (256 - m) + Int(q[j]) * m) >> 8) } } }
      last = next }
    guard let im = to.makeImage() else { return true }; let open = plain; plain = nil; onDevice(c) { c.draw(im, in: r) }; plain = open; return true
  }

  // MARK: Noise on text
  func noise(text n: Node, _ c: CGContext, _ e: Effect, _ px: CGFloat) {
    let r = visible(c, n.extent); guard !r.isNull, r.width >= 1, r.height >= 1, let s = surface(r) else { return }
    s.concatenate(c.ctm); directly(s) { noise(n, s, e, px, CGPath(rect: n.extent, transform: nil)); s.setBlendMode(.destinationIn); s.beginTransparencyLayer(auxiliaryInfo: nil); s.setBlendMode(.normal); text(n, s, n.p.size ?? .zero); s.endTransparencyLayer() }
    guard let im = s.makeImage() else { return }; let open = plain; plain = nil; onDevice(c) { c.draw(im, in: r) }; plain = open }
}
