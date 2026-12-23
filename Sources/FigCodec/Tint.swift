import Foundation
import CoreGraphics

/// Core Graphics (seen on macOS 15.4) uses memory that all threads share when it paints a see-through or blended colour along edges that cover part of a pixel.
/// Two threads doing so at once, even on canvases of their own, spoil each other's edges. Opaque colours, pictures, gradients and clips are not affected.
/// Squares are drawn on several threads, and the window draws on yet another, so see-through colours are painted here as a picture of one pixel instead.
/// `figtool threads` shows the fault and checks that what is used here is free of it.
extension Painter {
  /// Tests compare with the plain way. Only for drawing on one thread.
  nonisolated(unsafe) public static var exactTints = false

  /// Paints everything not clipped away, inside `area`. `alpha` says how strong.
  /// With `exactly`, the area itself is painted. That is quicker for small ones; the edges of large ones would be moved a little.
  func tint(_ c: CGContext, _ q: [CGFloat], _ alpha: CGFloat, _ area: CGRect, exactly: Bool = false) {
    let a = min(max(q[3] * alpha, 0), 1); guard a > 0, !area.isNull, !area.isEmpty else { return }
    func part(_ v: CGFloat) -> UInt32 { UInt32((min(max(v, 0), 1) * 255).rounded()) }
    // Full strength in the pixel and faded when drawn, so that a faint colour keeps its fine steps.
    let ink = part(q[2]) | part(q[1]) << 8 | part(q[0]) << 16 | 255 << 24
    guard let one = dot(ink) else { return }
    c.setAlpha(a * veil); c.interpolationQuality = .none; if exactly { c.draw(one, in: area); return }
    // Reaches past the area on all sides, so that only the clip decides where the edges are.
    let m = c.ctm, k = max(sqrt(abs(m.a * m.d - m.b * m.c)), 1e-6), far = 3 / k
    c.draw(one, in: area.insetBy(dx: -far, dy: -far))
  }
  /// A picture of one opaque pixel.
  func dot(_ ink: UInt32) -> CGImage? {
    if let i = dots[ink] { return i }; var v = ink; let d = Data(bytes: &v, count: 4)
    guard let from = CGDataProvider(data: d as CFData), let i = CGImage(width: 1, height: 1, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 4, space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: from, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
    if dots.count > 1000 { dots = [:] }; dots[ink] = i; return i
  }
  static let smallTint: CGFloat = 32
  /// Fills a shape with one colour. Changes the canvas's clip, so the caller saves and restores its state.
  func paint(_ c: CGContext, _ s: CGPath, _ rule: CGPathFillRule, _ q: [CGFloat], _ alpha: CGFloat, blended: Bool) {
    if Self.exactTints || !blended && veil == 1 && q[3] * alpha >= 1 { c.addPath(s); c.setFillColor(color(q, alpha)); c.fillPath(using: rule); return }
    if !blended, wash(c, s, q, alpha) { return }
    var r = CGRect.zero; let m = c.ctm
    if s.isRect(&r), Self.straight(m) {
      // Thinner than a pixel, a picture would be moved to the nearest one.
      let k = max(abs(m.a), abs(m.b)); if max(r.width, r.height) * k < Self.smallTint, min(r.width, r.height) * k >= 1 { return tint(c, q, alpha, r, exactly: true) }
      c.clip(to: r); return tint(c, q, alpha, c.boundingBoxOfClipPath)
    }
    c.addPath(s); if c.isPathEmpty { return }; c.clip(using: rule)
    tint(c, q, alpha, c.boundingBoxOfClipPath)
  }
  /// Draws a shadow whose colour is see-through. `body` draws with the opaque colour it is given, and `area` holds everything it paints.
  func faded(_ c: CGContext, _ q: [CGFloat], _ alpha: CGFloat, _ area: CGRect, _ body: (CGContext, CGColor) -> Void) {
    let a = min(max(q[3] * alpha, 0), 1); if Self.exactTints || a >= 1 { return body(c, color(q, alpha)) }
    if glazed(c, a, area, { body($0, color([q[0], q[1], q[2], 1])) }) { return }
    c.saveGState(); c.setAlpha(a); c.beginTransparencyLayer(in: area, auxiliaryInfo: nil); body(c, color([q[0], q[1], q[2], 1])); c.endTransparencyLayer(); c.restoreGState()
  }
}
