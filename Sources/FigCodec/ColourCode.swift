import Foundation
import CoreGraphics

/// Colours as people write them: codes, CSS functions and names. Every part is 0...1.
public enum ColourCode {
  public enum Format: Int, CaseIterable, Sendable { case hex, rgb, css, hsl, hsb
    public var title: String { ["Hex", "RGB", "CSS", "HSL", "HSB"][rawValue] } }
  public struct Found: Equatable, Sendable { public let rgb: [CGFloat]; /// nil when the text says nothing about opacity.
    public let alpha: CGFloat? }

  // MARK: Reading

  /// "#abc", "abcd", "22AA66", "22AA6680", "rgb(1 2 3 / 50%)", "hsla(210, 50%, 40%, .5)", "hsb(…)", "oklch(0.6 0.2 30)", "color(display-p3 1 0.2 0.1)", "tomato", each with " 50%" behind it if wanted.
  /// Codes and names are numbers of the design and stay what they are. A color that names its own space is told in the numbers of `p`.
  public static func parse(_ text: String, in p: ColorProfile = .srgb) -> Found? {
    var s = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(); while s.hasSuffix(";") { s = s.dropLast().trimmingCharacters(in: .whitespaces) }
    guard !s.isEmpty, s.count < 160 else { return nil }
    if let f = plain(s, p) { return f }
    // An opacity behind a code or a name.
    guard s.hasSuffix("%"), let gap = s.lastIndex(where: { $0 == " " || $0 == "," }), let a = Double(s[s.index(after: gap)...].dropLast()), a.isFinite, let f = plain(s[..<gap].trimmingCharacters(in: CharacterSet(charactersIn: " ,")), p), f.alpha == nil else { return nil }
    return Found(rgb: f.rgb, alpha: held(a / 100)) }
  private static func plain(_ s: String, _ p: ColorProfile) -> Found? {
    if let open = s.firstIndex(of: "(") { return s.hasSuffix(")") ? function(String(s[..<open]).trimmingCharacters(in: .whitespaces), s[s.index(after: open)...].dropLast(), p) : nil }
    if s == "transparent" { return Found(rgb: [0, 0, 0], alpha: 0) }
    if !s.hasPrefix("#"), let v = names[s] { return Found(rgb: bytes(v), alpha: nil) }
    return digits(s.hasPrefix("#") ? String(s.dropFirst()) : s) }
  private static func digits(_ h: String) -> Found? {
    guard [3, 4, 6, 8].contains(h.count), h.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
    let full = h.count < 5 ? h.map { "\($0)\($0)" }.joined() : h; guard let v = Int(full.prefix(6), radix: 16) else { return nil }
    return Found(rgb: bytes(v), alpha: full.count == 8 ? Int(full.suffix(2), radix: 16).map { CGFloat($0) / 255 } : nil) }
  /// A part of a whole turn, from degrees or another unit.
  static func angle(_ t: String) -> CGFloat? {
    var u = t, k = 360.0; for (end, whole) in [("deg", 360.0), ("grad", 400), ("rad", 2 * Double.pi), ("turn", 1), ("°", 360)] where t.hasSuffix(end) { u = String(t.dropLast(end.count)); k = whole; break }
    guard let v = Double(u), v.isFinite else { return nil }; let r = (v / k).truncatingRemainder(dividingBy: 1); return CGFloat(r < 0 ? r + 1 : r) }
  private static func function(_ name: String, _ body: Substring, _ p: ColorProfile) -> Found? {
    if ["color", "oklab", "oklch"].contains(name) { return wide(name, body, p) }
    let l = body.split { ", /\t".contains($0) }.map(String.init); guard l.count == 3 || l.count == 4 else { return nil }
    /// A share: "50%" or, for `whole`, a number out of it.
    func part(_ t: String, _ whole: Double) -> CGFloat? { let share = t.hasSuffix("%"); guard let v = Double(share ? String(t.dropLast()) : t), v.isFinite else { return nil }; return held(v / (share ? 100 : whole)) }
    var a: CGFloat?; if l.count == 4 { guard let v = part(l[3], 1) else { return nil }; a = v }
    switch name {
    case "rgb", "rgba": guard let r = part(l[0], 255), let g = part(l[1], 255), let b = part(l[2], 255) else { return nil }; return Found(rgb: [r, g, b], alpha: a)
    case "hsl", "hsla": guard let h = angle(l[0]), let s = part(l[1], 100), let v = part(l[2], 100) else { return nil }; let b = v + s * min(v, 1 - v); return Found(rgb: rgb(h, b <= 0 ? 0 : 2 * (1 - v / b), b), alpha: a)
    case "hsb", "hsba", "hsv", "hsva": guard let h = angle(l[0]), let s = part(l[1], 100), let b = part(l[2], 100) else { return nil }; return Found(rgb: rgb(h, s, b), alpha: a)
    default: return nil } }
  static func held(_ v: Double) -> CGFloat { CGFloat(min(max(v, 0), 1)) }
  private static func bytes(_ v: Int) -> [CGFloat] { [CGFloat(v >> 16 & 255) / 255, CGFloat(v >> 8 & 255) / 255, CGFloat(v & 255) / 255] }

  // MARK: Hue, saturation, brightness

  public static func rgb(_ h: CGFloat, _ s: CGFloat, _ b: CGFloat) -> [CGFloat] {
    let k = (h >= 1 || h < 0 ? 0 : h) * 6, i = min(Int(k), 5), f = k - CGFloat(i), p = b * (1 - s), q = b * (1 - s * f), t = b * (1 - s * (1 - f))
    return [[b, t, p], [q, b, p], [p, b, t], [p, q, b], [t, p, b], [b, p, q]][i] }
  /// The hue of a grey is 0.
  public static func hsb(_ c: [CGFloat]) -> (h: CGFloat, s: CGFloat, b: CGFloat) {
    let hi = max(c[0], c[1], c[2]), d = hi - min(c[0], c[1], c[2]); guard d > 1e-6 else { return (0, 0, hi) }
    let t = hi == c[0] ? (c[1] - c[2]) / d : hi == c[1] ? (c[2] - c[0]) / d + 2 : (c[0] - c[1]) / d + 4; return ((t < 0 ? t + 6 : t) / 6, d / hi, hi) }

  // MARK: Writing

  public static func hex(_ c: [CGFloat]) -> String { c.prefix(3).map { String(format: "%02X", Int((min(max($0, 0), 1) * 255).rounded())) }.joined() }
  /// One line that `parse` reads back. Whole numbers, as people expect them.
  public static func text(_ c: [CGFloat], _ alpha: CGFloat, _ f: Format) -> String {
    func n(_ v: CGFloat, _ k: CGFloat) -> Int { Int((v * k).rounded()) }; let clear = alpha < 0.995, a = String(format: "%g", (Double(alpha) * 100).rounded() / 100), q = hsb(c)
    switch f {
    case .hex: return "#" + hex(c) + (clear ? String(format: "%02X", n(alpha, 255)) : "")
    case .rgb, .css: let l = c.prefix(3).map { "\(n($0, 255))" }.joined(separator: ", "); return clear || f == .css ? "rgba(\(l), \(a))" : "rgb(\(l))"     // as CSS the opacity is always said
    case .hsl: let l = q.b * (1 - q.s / 2), s = l <= 0 || l >= 1 ? 0 : (q.b - l) / min(l, 1 - l), t = "\(n(q.h, 360)), \(n(s, 100))%, \(n(l, 100))%"; return clear ? "hsla(\(t), \(a))" : "hsl(\(t))"
    case .hsb: let t = "\(n(q.h, 360)), \(n(q.s, 100))%, \(n(q.b, 100))%"; return clear ? "hsba(\(t), \(a))" : "hsb(\(t))" } }

  /// The colour names of the web.
  static let names: [String: Int] = {
    let l = "aliceblue f0f8ff antiquewhite faebd7 aqua 00ffff aquamarine 7fffd4 azure f0ffff beige f5f5dc bisque ffe4c4 black 000000 blanchedalmond ffebcd blue 0000ff blueviolet 8a2be2 brown a52a2a burlywood deb887 cadetblue 5f9ea0 chartreuse 7fff00 chocolate d2691e coral ff7f50 cornflowerblue 6495ed cornsilk fff8dc crimson dc143c cyan 00ffff darkblue 00008b darkcyan 008b8b darkgoldenrod b8860b darkgray a9a9a9 darkgreen 006400 darkgrey a9a9a9 darkkhaki bdb76b darkmagenta 8b008b darkolivegreen 556b2f darkorange ff8c00 darkorchid 9932cc darkred 8b0000 darksalmon e9967a darkseagreen 8fbc8f darkslateblue 483d8b darkslategray 2f4f4f darkslategrey 2f4f4f darkturquoise 00ced1 darkviolet 9400d3 deeppink ff1493 deepskyblue 00bfff dimgray 696969 dimgrey 696969 dodgerblue 1e90ff firebrick b22222 floralwhite fffaf0 forestgreen 228b22 fuchsia ff00ff gainsboro dcdcdc ghostwhite f8f8ff gold ffd700 goldenrod daa520 gray 808080 green 008000 greenyellow adff2f grey 808080 honeydew f0fff0 hotpink ff69b4 indianred cd5c5c indigo 4b0082 ivory fffff0 khaki f0e68c lavender e6e6fa lavenderblush fff0f5 lawngreen 7cfc00 lemonchiffon fffacd lightblue add8e6 lightcoral f08080 lightcyan e0ffff lightgoldenrodyellow fafad2 lightgray d3d3d3 lightgreen 90ee90 lightgrey d3d3d3 lightpink ffb6c1 lightsalmon ffa07a lightseagreen 20b2aa lightskyblue 87cefa lightslategray 778899 lightslategrey 778899 lightsteelblue b0c4de lightyellow ffffe0 lime 00ff00 limegreen 32cd32 linen faf0e6 magenta ff00ff maroon 800000 mediumaquamarine 66cdaa mediumblue 0000cd mediumorchid ba55d3 mediumpurple 9370db mediumseagreen 3cb371 mediumslateblue 7b68ee mediumspringgreen 00fa9a mediumturquoise 48d1cc mediumvioletred c71585 midnightblue 191970 mintcream f5fffa mistyrose ffe4e1 moccasin ffe4b5 navajowhite ffdead navy 000080 oldlace fdf5e6 olive 808000 olivedrab 6b8e23 orange ffa500 orangered ff4500 orchid da70d6 palegoldenrod eee8aa palegreen 98fb98 paleturquoise afeeee palevioletred db7093 papayawhip ffefd5 peachpuff ffdab9 peru cd853f pink ffc0cb plum dda0dd powderblue b0e0e6 purple 800080 rebeccapurple 663399 red ff0000 rosybrown bc8f8f royalblue 4169e1 saddlebrown 8b4513 salmon fa8072 sandybrown f4a460 seagreen 2e8b57 seashell fff5ee sienna a0522d silver c0c0c0 skyblue 87ceeb slateblue 6a5acd slategray 708090 slategrey 708090 snow fffafa springgreen 00ff7f steelblue 4682b4 tan d2b48c teal 008080 thistle d8bfd8 tomato ff6347 turquoise 40e0d0 violet ee82ee wheat f5deb3 white ffffff whitesmoke f5f5f5 yellow ffff00 yellowgreen 9acd32".split(separator: " ")
    return Dictionary(uniqueKeysWithValues: stride(from: 0, to: l.count, by: 2).map { (String(l[$0]), Int(l[$0 + 1], radix: 16)!) }) }()
}
