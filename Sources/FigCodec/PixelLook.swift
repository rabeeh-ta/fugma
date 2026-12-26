import Foundation
import CoreGraphics

/// The canvas as it looks when it is exported at 1x or 2x: vectors in pixels, which stay visible as squares when zoomed in.
/// https://help.figma.com/hc/en-us/articles/360041065034
extension Wires {
  public static let once = Wires(rawValue: 8), twice = Wires(rawValue: 16)
  /// Pixels for each point of the design, or nil when it is drawn as sharp as the screen allows.
  var dots: CGFloat? { contains(.twice) ? 2 : contains(.once) ? 1 : nil }
  /// Without the pixels: what decides whether only outlines are drawn.
  var lines: Wires { subtracting([.once, .twice, .masks, .fine]) }
  /// Green lines around masks, and that the screen has two pixels for each point.
  public static let masks = Wires(rawValue: 32), fine = Wires(rawValue: 64)
  /// How many pixels wide the line around a mask is. nil when none are shown.
  var rims: CGFloat? { contains(.masks) ? contains(.fine) ? 2 : 1 : nil }
}

public enum PixelLook {
  /// The part of a page to draw for `region`, from whole pixel to whole pixel, so squares side by side fit together.
  public static func area(_ region: CGRect, dots: CGFloat) -> CGRect {
    let x = (region.minX * dots).rounded(.down), y = (region.minY * dots).rounded(.down), r = (region.maxX * dots).rounded(.up), b = (region.maxY * dots).rounded(.up)
    return CGRect(x: x / dots, y: y / dots, width: (r - x) / dots, height: (b - y) / dots) }
  /// Enlarges a picture of `area` to fill the square for `region`. Every pixel stays a sharp square.
  public static func enlarge(_ im: CGImage, of area: CGRect, to region: CGRect, scale: CGFloat, over: (CGContext) -> Void = { _ in }) -> CGImage? {
    let w = Int((region.width * scale).rounded(.up)), h = Int((region.height * scale).rounded(.up))
    guard w > 0, h > 0, w * h < 100_000_000, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: im.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
    c.interpolationQuality = .none; c.setBlendMode(.copy)
    c.draw(im, in: CGRect(x: (area.minX - region.minX) * scale, y: CGFloat(h) - (area.maxY - region.minY) * scale, width: area.width * scale, height: area.height * scale)); over(c); return c.makeImage() }
}
