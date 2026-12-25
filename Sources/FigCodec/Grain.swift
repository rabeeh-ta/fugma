import Foundation
import CoreGraphics

/// The one pattern behind noise and texture: smooth hills and valleys, one per grain, that start from the middle of the layer.
/// Measured on pictures of the format's own app: the hills sit on a square grid as wide as the grain size, layers with other seeds and sizes show the same pattern,
/// half density covers 15.5% and full density half. Which way each hill leans is not known, so the specks have the right look but not the same places.
enum Grain {
  static let cells = 128, fine = 12, side = cells * fine
  /// How deep a valley has to be to be painted: `cut` times what density leaves over.
  static let cut: Float = 0.49
  /// Hills of one size with smaller ones on them: twice as many, 0.4 as high. That gives specks of the sizes seen on the pictures.
  private static let made: (field: [Float], sorted: [Float]) = {
    var f = hills(1, fine, 1); let small = hills(2, fine / 2, 2); for i in f.indices { f[i] += small[i] * 0.4 }
    return (f, stride(from: 0, to: f.count, by: 37).map { f[$0] }.sorted()) }()
  private static func hills(_ times: Int, _ fine: Int, _ seed: UInt64) -> [Float] {
    let cells = cells * times, ways: [SIMD2<Float>] = (0..<cells * cells).map { let a = Float(Painter.scramble(Int64($0 % cells), Int64($0 / cells), seed) & 0xFFFF) / 65536 * 2 * .pi; return SIMD2(cos(a), sin(a)) }
    func ease(_ t: Float) -> Float { t * t * t * (t * (t * 6 - 15) + 10) }
    let at = (0..<fine).map { Float($0) / Float(fine) }, soft = at.map(ease); var f = [Float](repeating: 0, count: side * side)
    f.withUnsafeMutableBufferPointer { f in ways.withUnsafeBufferPointer { g in
      for y in 0..<side { let j = y / fine, t = at[y % fine], v = soft[y % fine], a = j * cells, b = (j + 1) % cells * cells
        for i in 0..<cells { let k = (i + 1) % cells, p = g[a + i], q = g[a + k], r = g[b + i], s = g[b + k]
          for x in 0..<fine { let u = at[x], w = soft[x], m = p.x * u + p.y * t, n = q.x * (u - 1) + q.y * t, o = r.x * u + r.y * (t - 1), e = s.x * (u - 1) + s.y * (t - 1), c = m + (n - m) * w, d = o + (e - o) * w
            f[y * side + i * fine + x] = c + (d - c) * v } } } } }
    return f }
  static func field<T>(_ f: (UnsafePointer<Float>) -> T) -> T { made.field.withUnsafeBufferPointer { f($0.baseAddress!) } }
  /// The height at a place, in grains from the middle.
  @inline(__always) static func at(_ f: UnsafePointer<Float>, _ x: Double, _ y: Double) -> Float {
    let x = x * Double(fine), y = y * Double(fine), i = x.rounded(.down), j = y.rounded(.down), u = Float(x - i), v = Float(y - j)
    let a = wrap(Int(i)), b = wrap(Int(j)) * side, c = a + 1 == side ? 0 : a + 1, d = b + side == side * side ? 0 : b + side
    let m = f[b + a] + (f[b + c] - f[b + a]) * u, n = f[d + a] + (f[d + c] - f[d + a]) * u; return m + (n - m) * v }
  @inline(__always) private static func wrap(_ i: Int) -> Int { let r = i % side; return r < 0 ? r + side : r }
  /// Share of the surface that lies below a height.
  static func below(_ h: CGFloat) -> CGFloat { let l = made.sorted, c = Float(h); var a = 0, b = l.count; while a < b { let m = (a + b) / 2; if l[m] < c { a = m + 1 } else { b = m } }; return CGFloat(a) / CGFloat(l.count) }
  static func share(_ density: CGFloat) -> CGFloat { below(-CGFloat(cut) * (1 - min(max(density, 0), 1))) }
  /// Specks of many colours fade over `soft` heights around this one. Fitted to the average colour at 70% and 100% density.
  static let soft: CGFloat = 0.4
  static func middle(_ density: CGFloat) -> CGFloat { -0.11 - 0.3 * (1 - min(max(density, 0), 1)) }
  static func faded(_ density: CGFloat) -> CGFloat { (0..<9).reduce(0) { $0 + below(middle(density) + soft * (CGFloat($1) / 8 - 0.5)) } / 9 }
}

extension Painter {
  func noise(_ n: Node, _ c: CGContext, _ e: Effect, _ px: CGFloat, _ within: CGPath? = nil) {
    if within == nil, n.p.type == "TEXT" || n.p.type == "TEXT_PATH" { return noise(text: n, c, e, px) }
    guard let x = e.extra, let s = within ?? shape(n), x.density > 0 else { return }
    let gx = max(x.grain.x, 0.1), gy = max(x.grain.y, 0.1), cell = min(gx, gy) * px, many = x.noise == 0
    c.saveGState(); let open = plain; defer { c.restoreGState(); plain = open }; plain = nil; c.addPath(s); c.clip(using: rule(n))
    if max(gx, gy) * px < 0.6 {   // finer than the screen: what is left is an even tint
      let all = c.boundingBoxOfClipPath, share = many ? Grain.faded(x.density) : Grain.share(x.density); if many { tint(c, [0.06, 0.06, 0.06, 1], x.opacity * share, all) } else { tint(c, e.color, x.noise == 2 ? min(share / max(1 - share * x.second[3], 0.001), 1) : share, all) }     // the second colour lies beside the first, not over it
      if x.noise == 2 { tint(c, x.second, share, all) }
      return
    }
    // Each pixel asks how high the pattern is there, so a tile never depends on where it starts.
    let r = reachable(c); guard !r.isEmpty, let to = surface(r), let d = to.data else { return }; let z = n.p.size ?? .zero
    let back = c.ctm.inverted(), low = -Grain.cut * Float(1 - min(x.density, 1)), sharp = 1 / min(max(0.9 / Float(cell), 0.004), 0.35), two = x.noise == 2, middle = Float(Grain.middle(x.density)), fade = 1 / Float(Grain.soft)
    func ink(_ q: [CGFloat]) -> SIMD4<Float> { let a = Float(min(max(q[3], 0), 1)) * 255; return SIMD4(Float(min(max(q[2], 0), 1)) * a, Float(min(max(q[1], 0), 1)) * a, Float(min(max(q[0], 0), 1)) * a, a) }
    // With two colours the second lies in the valleys and the first on the hills.
    let valley = two ? ink(x.second) : ink(e.color), hill = ink(e.color), strong = Float(min(max(x.opacity, 0), 1)) * 255, half = SIMD4<Float>(repeating: 0.5)
    let sx = Double(back.a / gx), sy = Double(back.b / gy)
    // Grains finer than the screen on one side only are streaks: each pixel is the middle of what lies under it on that side.
    let looks = cell < 0.6 ? min(Int((1 / cell).rounded(.up)), 8) : 1, thin = gx < gy
    let spots: [(Double, Double)] = (0..<looks).map { let d = ((Double($0) + 0.5) / Double(looks) - 0.5) / Double(cell); return thin ? (d, 0) : (0, d) }
    Grain.field { f in for row in 0..<to.height {
      let line = (d + row * to.bytesPerRow).assumingMemoryBound(to: SIMD4<UInt8>.self), p = CGPoint(x: r.minX + 0.5, y: r.maxY - CGFloat(row) - 0.5).applying(back), px = Double((p.x - z.width / 2) / gx), py = Double((p.y - z.height / 2) / gy)
      func paint(_ u: Double, _ v: Double) -> SIMD4<Float> { let h = Grain.at(f, u, v), a = many ? min((middle - h) * fade + 0.5, 1) : min((low - h) * sharp + 0.5, 1); var o = SIMD4<Float>.zero
        if a > 0 {
          // Many colours are all dark, change faster than the specks do, and fade out softly.
          if many { o = SIMD4(0.7 * max(Grain.at(f, u * 2 + 41, v * 2 + 17), 0), 0.7 * max(Grain.at(f, u * 2 + 73, v * 2 + 59), 0), 0.7 * max(Grain.at(f, u * 2 + 11, v * 2 + 97), 0), 1) * (strong * a) } else { o = valley * a } }
        if two { let b = min((h + low) * sharp + 0.5, 1); if b > 0 { o += hill * b } }
        return o }
      for i in 0..<to.width { let u = px + sx * Double(i), v = py + sy * Double(i); var o = SIMD4<Float>.zero
        if looks == 1 { o = paint(u, v) } else { for s in spots { o += paint(u + s.0, v + s.1) }; o /= Float(looks) }
        if o.w > 0 { line[i] = SIMD4<UInt8>(truncatingIfNeeded: SIMD4<Int32>(o + half)) } } } }
    if let im = to.makeImage() { onDevice(c) { c.draw(im, in: r) } }
  }
}
