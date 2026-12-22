import Foundation
import CoreGraphics

extension Painter {
  /// Colours turning around the middle, or spreading from it as a diamond. The coordinates are those of the gradient, 0 to 1.
  func turning(_ g: CGGradient, _ c: CGContext) { CGContextDrawConicGradient(c, g, CGPoint(x: 0.5, y: 0.5), 0) }
  func diamond(_ g: CGGradient, _ c: CGContext) {
    let far: CGFloat = 1000, m = CGPoint(x: 0.5, y: 0.5)
    for (x, y) in [(1, 1), (-1, 1), (-1, -1), (1, -1)] as [(CGFloat, CGFloat)] {
      c.saveGState(); c.setShouldAntialias(false); c.clip(to: CGRect(x: x > 0 ? m.x : m.x - far, y: y > 0 ? m.y : m.y - far, width: far, height: far))
      // Along the diagonal of a quarter, so that lines of one colour run from one corner of the diamond to the next.
      c.drawLinearGradient(g, start: m, end: CGPoint(x: m.x + x * 0.25, y: m.y + y * 0.25), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]); c.restoreGState()
    }
  }
  /// Applies tint, shadows, highlights, detail, exposure, vignette, temperature, vibrance, contrast, brightness, each from -1 to 1.
  /// The exact curves are not in the file, so these are close rather than identical. Detail and vignette are left out.
  func adjusted(_ im: CGImage, _ v: [Float]) -> CGImage {
    guard v.count == 10, let c = surface(CGRect(x: 0, y: 0, width: im.width, height: im.height)) else { return im }
    c.draw(im, in: CGRect(x: 0, y: 0, width: im.width, height: im.height))
    guard let d = c.data?.assumingMemoryBound(to: UInt8.self) else { return im }
    let gain = powf(2, v[4]), slope = v[8] >= 0 ? 1 + v[8] : 1 + v[8] * 0.7, rich = 1 + v[7]
    // One table per channel for everything that does not mix channels.
    let push: [Float] = [-v[6] * 0.12 + v[0] * 0.05, -v[0] * 0.08, v[6] * 0.12 + v[0] * 0.05]
    let curve = push.map { p in (0..<256).map { i -> Float in
      var x = Float(i) / 255 * gain + v[9] * 0.5; x = (x - 0.5) * slope + 0.5 + p
      let lit = min(max(x, 0), 1); x += v[2] * 0.25 * lit * lit + v[1] * 0.25 * (1 - lit) * (1 - lit); return min(max(x, 0), 1) } }
    for y in 0..<c.height { var p = d + y * c.bytesPerRow
      for _ in 0..<c.width { let a = Int(p[3]); if a > 0 {
        var q = (curve[0][min(Int(p[0]) * 255 / a, 255)], curve[1][min(Int(p[1]) * 255 / a, 255)], curve[2][min(Int(p[2]) * 255 / a, 255)])
        if rich != 1 { let l = q.0 * 0.07 + q.1 * 0.72 + q.2 * 0.21; q = (l + (q.0 - l) * rich, l + (q.1 - l) * rich, l + (q.2 - l) * rich) }
        let f = Float(a); p[0] = UInt8(min(max(q.0, 0), 1) * f); p[1] = UInt8(min(max(q.1, 0), 1) * f); p[2] = UInt8(min(max(q.2, 0), 1) * f) }
        p += 4 } }
    return c.makeImage() ?? im
  }
  /// Detail to ask for. Cropped and tiled images show only part of themselves, so they need more.
  func imagePixels(_ p: Paint, _ size: CGSize, _ c: CGContext) -> CGFloat {
    let q = c.ctm, z = sqrt(abs(q.a * q.d - q.b * q.c)); return p.scaleMode == 3 ? 2048 : max(size.width, size.height, 0.001) * z * (p.scaleMode == 0 ? 2 : 1.5)
  }
}
