import Foundation
import CoreGraphics

extension Painter {
  /// Colours turning around the middle, or spreading from it as a diamond. The coordinates are those of the gradient, 0 to 1.
  func turning(_ g: CGGradient, _ c: CGContext) { CGContextDrawConicGradient(c, g, CGPoint(x: 0.5, y: 0.5), 0) }
  func diamond(_ g: CGGradient, _ c: CGContext) {
    // Turned quarters share some dots along their edges. Those are drawn over, not on top of each other, or dark lines would show where light gets through the colors.
    let far: CGFloat = 1000, m = CGPoint(x: 0.5, y: 0.5); c.beginTransparencyLayer(auxiliaryInfo: nil); c.setBlendMode(.copy); defer { c.endTransparencyLayer() }
    for (x, y) in [(1, 1), (-1, 1), (-1, -1), (1, -1)] as [(CGFloat, CGFloat)] {
      c.saveGState(); c.setShouldAntialias(false); c.clip(to: CGRect(x: x > 0 ? m.x : m.x - far, y: y > 0 ? m.y : m.y - far, width: far, height: far))
      // Along the diagonal of a quarter, so that lines of one colour run from one corner of the diamond to the next.
      c.drawLinearGradient(g, start: m, end: CGPoint(x: m.x + x * 0.25, y: m.y + y * 0.25), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]); c.restoreGState()
    }
  }
  /// Applies tint, shadows, highlights, detail, exposure, vignette, temperature, vibrance, contrast, brightness, each from -1 to 1.
  /// Detail and vignette are left out.
  public func adjusted(_ im: CGImage, _ v: [Float]) -> CGImage {
    guard v.count == 10, let c = surface(CGRect(x: 0, y: 0, width: im.width, height: im.height)) else { return im }
    c.draw(im, in: CGRect(x: 0, y: 0, width: im.width, height: im.height))
    guard let d = c.data?.assumingMemoryBound(to: UInt8.self) else { return im }
    Adjust.table(v).apply(d, width: c.width, height: c.height, row: c.bytesPerRow)
    return c.makeImage() ?? im
  }
  /// Detail to ask for. Cropped and tiled images show only part of themselves, so they need more.
  func imagePixels(_ p: Paint, _ size: CGSize, _ c: CGContext) -> CGFloat {
    let q = c.ctm, z = sqrt(abs(q.a * q.d - q.b * q.c)); return p.scaleMode == 3 ? 2048 : max(size.width, size.height, 0.001) * z * (p.scaleMode == 0 ? 2 : 1.5)
  }
}
