import CoreGraphics

/// Blurs are kept as small pictures. Core Graphics enlarges those in visible steps, so this does it evenly.
extension Painter {
  /// Draws `im`, whose pixels are the units of the canvas, into `r`.
  func enlarge(_ c: CGContext, _ im: CGImage, _ r: CGRect) {
    let m = c.ctm, scale = abs(m.a * m.d - m.b * m.c).squareRoot()
    func plainly() { c.interpolationQuality = .high; c.draw(im, in: r) }
    guard scale > 2.5, c.data != nil else { return plainly() }
    let d = visible(c, r); guard !d.isNull, d.width >= 1, d.height >= 1 else { return }
    let back = m.inverted(), part = d.applying(back).insetBy(dx: -2, dy: -2).integral.intersection(r)
    guard let small = surface(part), let big = surface(d) else { return plainly() }
    small.interpolationQuality = .none; small.draw(im, in: r)
    guard let p = small.data?.assumingMemoryBound(to: SIMD4<UInt8>.self), let o = big.data?.assumingMemoryBound(to: SIMD4<UInt8>.self) else { return plainly() }
    let w = small.width, h = small.height, row = small.bytesPerRow / 4, out = big.bytesPerRow / 4, wide = big.width, half = SIMD4<Float>(repeating: 0.5)
    @inline(__always) func at(_ x: Int, _ y: Int) -> SIMD4<Float> { SIMD4<Float>(p[y * row + x]) }
    @inline(__always) func split(_ v: Float, _ n: Int) -> (Int, Int, Float) { let v = min(max(v, 0), Float(n - 1)), i = Int(v); return (i, min(i + 1, n - 1), v - Float(i)) }
    func from(_ y: Int) -> (Float, Float) { let q = CGPoint(x: d.minX + 0.5, y: d.maxY - CGFloat(y) - 0.5).applying(back); return (Float(q.x - part.minX - 0.5), Float(part.maxY - q.y - 0.5)) }
    let dx = Float(back.a), dy = -Float(back.b)
    if abs(back.b) < 1e-9, abs(back.c) < 1e-9 {
      var line = [SIMD4<Float>](repeating: .zero, count: w)
      line.withUnsafeMutableBufferPointer { l in for y in 0..<big.height {
        let (x0, v) = from(y), (a, b, f) = split(v, h); for x in 0..<w { let s = at(x, a); l[x] = s + (at(x, b) - s) * f }
        let to = o + y * out; for x in 0..<wide { let (i, j, g) = split(x0 + dx * Float(x), w), s = l[i]; to[x] = SIMD4<UInt8>(truncatingIfNeeded: SIMD4<Int32>(s + (l[j] - s) * g + half)) } } }
    } else { for y in 0..<big.height { let (x0, y0) = from(y), to = o + y * out; for x in 0..<wide {
      let (i, j, g) = split(x0 + dx * Float(x), w), (a, b, f) = split(y0 + dy * Float(x), h), s = at(i, a), t = at(i, b), top = s + (at(j, a) - s) * g, low = t + (at(j, b) - t) * g
      to[x] = SIMD4<UInt8>(truncatingIfNeeded: SIMD4<Int32>(top + (low - top) * f + half)) } } }
    guard let made = big.makeImage() else { return plainly() }
    onDevice(c) { c.draw(made, in: d) }
  }
}
