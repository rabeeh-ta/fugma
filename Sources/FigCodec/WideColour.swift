import Foundation
import CoreGraphics

/// The colors CSS has beyond red, green and blue from 0 to 255: color(srgb …), color(display-p3 …), oklab(…) and oklch(…).
extension ColourCode {
  /// "color(display-p3 1 0.2 0.1 / 80%)", "oklch(62.8% 0.258 29.2deg)", "oklab(0.63 0.22 none)". Parts are parted by spaces, the opacity by a slash. A color the screen can't show becomes the nearest one part by part.
  static func wide(_ name: String, _ body: Substring, _ p: ColorProfile) -> Found? {
    let sides = body.split(separator: "/", omittingEmptySubsequences: false); guard sides.count < 3 else { return nil }; var l = sides[0].split { " ,\t\n".contains($0) }.map(String.init), a: CGFloat?
    if sides.count == 2 { let t = sides[1].trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty, let v = amount(t, 1) else { return nil }; a = held(v) }
    var space = ""; if name == "color" { guard let f = l.first, f == "srgb" || f == "display-p3" else { return nil }; space = f; l.removeFirst() }; guard l.count == 3 else { return nil }
    switch name {
    case "color": let c = l.compactMap { amount($0, 1) }; guard c.count == 3 else { return nil }; return Found(rgb: (space == "srgb") == (p == .srgb) ? c.map(held) : p == .srgb ? p3(toSRGB: c) : srgb(toP3: c), alpha: a)
    case "oklab": guard let z = amount(l[0], 1), let x = amount(l[1], 0.4), let y = amount(l[2], 0.4) else { return nil }; return Found(rgb: oklab(min(max(z, 0), 1), x, y, p), alpha: a)
    case "oklch": guard let z = amount(l[0], 1), let c = amount(l[1], 0.4), let h = l[2] == "none" ? 0 : angle(l[2]) else { return nil }; let t = Double(h) * 2 * .pi, c2 = max(c, 0); return Found(rgb: oklab(min(max(z, 0), 1), c2 * cos(t), c2 * sin(t), p), alpha: a)
    default: return nil } }
  /// A number, a share of `whole`, or "none", which counts as zero.
  private static func amount(_ t: String, _ whole: Double) -> Double? { if t == "none" { return 0 }; let share = t.hasSuffix("%"); guard let v = Double(share ? String(t.dropLast()) : t), v.isFinite else { return nil }; return share ? v / 100 * whole : v }

  // MARK: Between the spaces

  /// The curve of sRGB and Display P3, which are the same. Values below nothing are mirrored.
  static func line(_ v: Double) -> Double { let a = abs(v), r = a <= 0.04045 ? a / 12.92 : pow((a + 0.055) / 1.055, 2.4); return v < 0 ? -r : r }
  static func curve(_ v: Double) -> Double { let a = abs(v), r = a <= 0.0031308 ? a * 12.92 : 1.055 * pow(a, 1 / 2.4) - 0.055; return v < 0 ? -r : r }
  /// The same color in sRGB, held within it.
  static func p3(toSRGB c: [Double]) -> [CGFloat] { let r = line(c[0]), g = line(c[1]), b = line(c[2])
    return [1.2249401762805598 * r - 0.2249401762805600 * g, -0.0420569547096882 * r + 1.0420569547096881 * g, -0.0196375545903344 * r - 0.0786360455506319 * g + 1.0982736001409663 * b].map { held(curve($0)) } }
  /// The same color in Display P3, which holds all of sRGB.
  static func srgb(toP3 c: [Double]) -> [CGFloat] { let r = line(c[0]), g = line(c[1]), b = line(c[2])
    return [0.8224619687143623 * r + 0.1775380312856378 * g, 0.0331941988509616 * r + 0.9668058011490384 * g, 0.0170826312254436 * r + 0.0723974406639635 * g + 0.9105199281105930 * b].map { held(curve($0)) } }
  /// Lightness from 0 to 1 and the two color axes.
  static func oklab(_ z: Double, _ x: Double, _ y: Double, _ p: ColorProfile) -> [CGFloat] {
    let l = pow(z + 0.3963377774 * x + 0.2158037573 * y, 3), m = pow(z - 0.1055613458 * x - 0.0638541728 * y, 3), s = pow(z - 0.0894841775 * x - 1.2914855480 * y, 3)
    let r = 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s, g = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s, b = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
    return p == .p3 ? srgb(toP3: [r, g, b].map(curve)) : [r, g, b].map { held(curve($0)) } }
}
