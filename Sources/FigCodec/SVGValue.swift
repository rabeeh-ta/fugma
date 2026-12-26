import Foundation
import CoreGraphics
import ImageIO

/// The small things attributes say: numbers, lengths, colours, transforms.
enum SVGValue {
  /// Without what a page would fill in: `var(--name, red)` is red.
  static func plain(_ s: String) -> String {
    var t = s.trimmingCharacters(in: .whitespacesAndNewlines), n = 0
    while n < 8, t.hasPrefix("var("), t.hasSuffix(")") { n += 1; guard let c = t.firstIndex(of: ",") else { return "none" }; t = t[t.index(after: c)...].dropLast().trimmingCharacters(in: .whitespacesAndNewlines) }; return t }
  /// The id in "url(#id)". One in another file doesn't count.
  static func link(_ s: String) -> String? { let t = s.trimmingCharacters(in: .whitespaces); guard t.hasPrefix("url("), let b = t.firstIndex(of: ")"), let a = t[..<b].firstIndex(of: "#"), t[t.index(t.startIndex, offsetBy: 4)..<a].allSatisfy({ " '\"".contains($0) }) else { return nil }; return t[t.index(after: a)..<b].trimmingCharacters(in: CharacterSet(charactersIn: "'\" ")) }
  /// Numbers as SVG writes them, also glued together: "4-2", ".5.5".
  static func numbers(_ s: some StringProtocol, _ most: Int = .max) -> [CGFloat] {
    let b = Array(s.utf8); var out: [CGFloat] = [], i = 0; func digits() { while i < b.count, (48...57).contains(b[i]) { i += 1 } }
    while i < b.count, out.count < most { let c = b[i]; guard c == 43 || c == 45 || c == 46 || (48...57).contains(c) else { i += 1; continue }
      let from = i; if c == 43 || c == 45 { i += 1 }; digits(); if i < b.count, b[i] == 46 { i += 1; digits() }
      if i + 1 < b.count, b[i] == 101 || b[i] == 69, (48...57).contains(b[i + 1]) || i + 2 < b.count && (b[i + 1] == 45 || b[i + 1] == 43) && (48...57).contains(b[i + 2]) { i += 2; digits() }
      if let v = Double(String(decoding: b[from..<i], as: UTF8.self)), v.isFinite, abs(v) < 1e12 { out.append(v) }; if i == from { i += 1 } }
    return out }
  private static let units: [(String, CGFloat)] = [("px", 1), ("pt", 4 / 3), ("pc", 16), ("mm", 96 / 25.4), ("cm", 96 / 2.54), ("in", 96), ("rem", 16)]
  /// A length. Parts in percent are of `whole`; without one they mean nothing.
  static func length(_ s: String?, font: CGFloat = 16, whole: CGFloat? = nil) -> CGFloat? {
    guard let s else { return nil }; let t = plain(s).lowercased(); func num(_ n: Int, _ k: CGFloat) -> CGFloat? { guard let v = Double(t.dropLast(n).trimmingCharacters(in: .whitespaces)), v.isFinite, abs(v) < 1e7 else { return nil }; let r = CGFloat(v) * k; return abs(r) < 1e8 ? r : nil }
    if let c = t.utf8.last, (48...57).contains(c) || c == 46 { return num(0, 1) }; if t.hasSuffix("%") { return whole.flatMap { num(1, $0 / 100) } }
    for (u, k) in units where t.hasSuffix(u) { return num(u.count, k) }; if t.hasSuffix("em") { return num(2, font) }; if t.hasSuffix("ex") { return num(2, font / 2) }; return nil }
  /// The size a drawing gives itself. Paper sizes don't count next to a box in its own units.
  static func pixels(_ s: String?) -> CGFloat? { guard let s, !s.hasSuffix("%"), let v = Double(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "px", with: "")), v.isFinite, abs(v) < 1e7 else { return nil }; return CGFloat(v) }
  static func part(_ s: String?) -> CGFloat? { guard let s, let v = Double(plain(s).replacingOccurrences(of: "%", with: "")), v.isFinite else { return nil }; return CGFloat(min(max(s.hasSuffix("%") ? v / 100 : v, 0), 1)) }
  static func box(_ s: String?) -> CGRect? { guard let s else { return nil }; let b = numbers(s, 5); guard b.count == 4, b[2] > 0, b[3] > 0, b.allSatisfy({ abs($0) < 1e8 }) else { return nil }; return CGRect(x: b[0], y: b[1], width: b[2], height: b[3]) }

  // MARK: Boxes in boxes

  /// Where a box goes in one of another shape: how far to the right and down, and whether it covers it or is stretched to it.
  static func ratio(_ s: String?) -> (x: CGFloat, y: CGFloat, slice: Bool, stretch: Bool) {
    let l = (s ?? "").split(separator: " ").map(String.init).filter { $0 != "defer" }, a = l.first ?? "xMidYMid"; if a == "none" { return (0.5, 0.5, false, true) }
    return (a.hasPrefix("xMin") ? 0 : a.hasPrefix("xMax") ? 1 : 0.5, a.hasSuffix("YMin") ? 0 : a.hasSuffix("YMax") ? 1 : 0.5, l.contains("slice"), false) }
  /// From a drawing's own box to the one it is shown in.
  static func fit(_ b: CGRect, _ r: CGRect, _ s: String?) -> CGAffineTransform {
    let (x, y, slice, stretch) = ratio(s); var sx = r.width / b.width, sy = r.height / b.height; if !stretch { sx = slice ? max(sx, sy) : min(sx, sy); sy = sx }
    return CGAffineTransform(a: sx, b: 0, c: 0, d: sy, tx: r.minX + (r.width - b.width * sx) * x - b.minX * sx, ty: r.minY + (r.height - b.height * sy) * y - b.minY * sy) }
  /// How a layer is turned that is drawn with this transform. Sizes, slants and mirrors go into its points, as they do in Figma, so then it is upright.
  static func turn(_ m: CGAffineTransform) -> CGAffineTransform {
    let x = hypot(m.a, m.b), y = hypot(m.c, m.d); guard x > 0, y > 0, abs(x - y) < x * 1e-4, abs(m.a * m.c + m.b * m.d) < x * y * 1e-4, m.a * m.d - m.b * m.c > 0, abs(m.b) > x * 1e-4 || m.a < 0 else { return .identity }
    return CGAffineTransform(a: m.a / x, b: m.b / x, c: -m.b / x, d: m.a / x, tx: 0, ty: 0) }
  static func transform(_ s: String, about o: CGPoint? = nil) -> CGAffineTransform {
    var out = CGAffineTransform.identity, n = 0
    for part in s.split(separator: ")") { let q = part.split(separator: "(", maxSplits: 1); guard q.count == 2, n < 1000 else { continue }; n += 1; var v = numbers(q[1], 7); let name = q[0].trimmingCharacters(in: CharacterSet(charactersIn: " ,\n\t\r")).lowercased(); var t = CGAffineTransform.identity
      if name.hasPrefix("rotate") || name.hasPrefix("skew"), let a = v.first { v[0] = q[1].contains("rad") ? a : q[1].contains("turn") ? a * 2 * .pi : a * .pi / 180 }
      switch name {
      case "matrix" where v.count == 6: t = CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5])
      case "translate" where !v.isEmpty: t = CGAffineTransform(translationX: v[0], y: v.count > 1 ? v[1] : 0)
      case "translatex" where !v.isEmpty: t = CGAffineTransform(translationX: v[0], y: 0)
      case "translatey" where !v.isEmpty: t = CGAffineTransform(translationX: 0, y: v[0])
      case "scale" where !v.isEmpty: t = CGAffineTransform(scaleX: v[0], y: v.count > 1 ? v[1] : v[0])
      case "scalex" where !v.isEmpty: t = CGAffineTransform(scaleX: v[0], y: 1)
      case "scaley" where !v.isEmpty: t = CGAffineTransform(scaleX: 1, y: v[0])
      case "rotate" where !v.isEmpty: t = CGAffineTransform(rotationAngle: v[0]); if v.count == 3 { t = CGAffineTransform(translationX: -v[1], y: -v[2]).concatenating(t).concatenating(CGAffineTransform(translationX: v[1], y: v[2])) }
      case "skewx" where !v.isEmpty: t = CGAffineTransform(a: 1, b: 0, c: tan(v[0]), d: 1, tx: 0, ty: 0)
      case "skewy" where !v.isEmpty: t = CGAffineTransform(a: 1, b: tan(v[0]), c: 0, d: 1, tx: 0, ty: 0)
      default: break }
      out = t.concatenating(out) }
    guard let o, o != .zero else { return out }; return CGAffineTransform(translationX: -o.x, y: -o.y).concatenating(out).concatenating(CGAffineTransform(translationX: o.x, y: o.y)) }

  // MARK: Shapes

  static func shape(_ e: SVGElement, _ view: CGSize, _ font: CGFloat) -> CGPath? {
    let w = view.width, h = view.height, d = hypot(w, h) / 2.0.squareRoot(); func l(_ k: String, _ whole: CGFloat) -> CGFloat? { length(e[k], font: font, whole: whole) }; func n(_ k: String, _ whole: CGFloat) -> CGFloat { l(k, whole) ?? 0 }
    switch e.tag {
    case "path": return e.a["d"].flatMap { try? SVGPath.read($0) }
    case "rect": let a = n("width", w), b = n("height", h); guard a > 0, b > 0 else { return nil }; let x = min(l("rx", w) ?? n("ry", h), a / 2), y = min(l("ry", h) ?? n("rx", w), b / 2); return CGPath(roundedRect: CGRect(x: n("x", w), y: n("y", h), width: a, height: b), cornerWidth: max(x, 0), cornerHeight: max(y, 0), transform: nil)
    case "circle", "ellipse": let x = e.tag == "circle" ? n("r", d) : l("rx", w) ?? n("ry", h), y = e.tag == "circle" ? x : l("ry", h) ?? n("rx", w); guard x > 0, y > 0 else { return nil }; return CGPath(ellipseIn: CGRect(x: n("cx", w) - x, y: n("cy", h) - y, width: 2 * x, height: 2 * y), transform: nil)
    case "line": let p = CGMutablePath(); p.move(to: CGPoint(x: n("x1", w), y: n("y1", h))); p.addLine(to: CGPoint(x: n("x2", w), y: n("y2", h))); return p
    default: let v = numbers(e.a["points"] ?? ""); guard v.count > 3 else { return nil }; let p = CGMutablePath(); p.addLines(between: stride(from: 0, to: v.count - 1, by: 2).map { CGPoint(x: v[$0], y: v[$0 + 1]) }); if e.tag == "polygon" { p.closeSubpath() }; return p } }

  // MARK: Colours

  /// #rgb, #rrggbb with or without opacity, rgb(), hsl() and every name.
  static func color(_ s: String, _ now: [CGFloat]) -> [CGFloat]? {
    let t = plain(s).lowercased(); if t == "currentcolor" || t == "inherit" { return now }; if t == "transparent" { return [0, 0, 0, 0] }
    if t.hasPrefix("#") { var h = String(t.dropFirst()); if h.count == 3 || h.count == 4 { h = h.map { "\($0)\($0)" }.joined() }; guard h.count == 6 || h.count == 8, let v = UInt64(h, radix: 16) else { return [0, 0, 0, 1] }; let w = h.count == 6 ? v << 8 | 255 : v
      return [24, 16, 8, 0].map { CGFloat(w >> UInt64($0) & 255) / 255 } }
    if t.hasPrefix("rgb") || t.hasPrefix("hsl"), let a = t.firstIndex(of: "("), let b = t.lastIndex(of: ")"), a < b { let p = t[t.index(after: a)..<b].split { " ,/".contains($0) }.map(String.init); guard p.count >= 3 else { return [0, 0, 0, 1] }
      let alpha = p.count > 3 ? part(p[3]) ?? 1 : 1; func n(_ i: Int) -> CGFloat { Double(p[i].replacingOccurrences(of: "%", with: "").replacingOccurrences(of: "deg", with: "")).flatMap { $0.isFinite ? CGFloat($0) : nil } ?? 0 }
      if t.hasPrefix("rgb") { return (0..<3).map { i in min(max(n(i) / (p[i].hasSuffix("%") ? 100 : 255), 0), 1) } + [alpha] }
      let hue = (n(0).truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 30, sat = min(max(n(1) / 100, 0), 1), light = min(max(n(2) / 100, 0), 1), m = sat * min(light, 1 - light)
      return [0, 8, 4].map { let k = (CGFloat($0) + hue).truncatingRemainder(dividingBy: 12); return light - m * max(-1, min(k - 3, 9 - k, 1)) } + [alpha] }
    // Colors beyond sRGB, as Fugma and others write them for Display P3.
    if t.hasPrefix("color("), let b = t.lastIndex(of: ")") { let p = t[t.index(t.startIndex, offsetBy: 6)..<b].split { " ,/".contains($0) }.map(String.init); guard p.count >= 4, let of = ["display-p3": ColorProfile.p3, "srgb": .srgb][p[0]] else { return [0, 0, 0, 1] }
      let c = p[1...3].map { s in min(max((Double(s.replacingOccurrences(of: "%", with: "")).map { CGFloat($0) } ?? 0) / (s.hasSuffix("%") ? 100 : 1), 0), 1) }; return Array(of.turned(c + [1], into: .srgb).prefix(3)).map { min(max($0, 0), 1) } + [p.count > 4 ? part(p[4]) ?? 1 : 1] }
    let v = names[t] ?? 0; return [CGFloat(v >> 16 & 255) / 255, CGFloat(v >> 8 & 255) / 255, CGFloat(v & 255) / 255, 1] }
  private static let names: [String: Int] = Dictionary(uniqueKeysWithValues: """
    aliceblue f0f8ff antiquewhite faebd7 aqua 00ffff aquamarine 7fffd4 azure f0ffff beige f5f5dc bisque ffe4c4 black 000000 blanchedalmond ffebcd blue 0000ff blueviolet 8a2be2 brown a52a2a burlywood deb887 cadetblue 5f9ea0 chartreuse 7fff00 chocolate d2691e coral ff7f50 cornflowerblue 6495ed cornsilk fff8dc crimson dc143c cyan 00ffff darkblue 00008b darkcyan 008b8b darkgoldenrod b8860b darkgray a9a9a9 darkgreen 006400 darkgrey a9a9a9 darkkhaki bdb76b darkmagenta 8b008b darkolivegreen 556b2f darkorange ff8c00 darkorchid 9932cc darkred 8b0000 darksalmon e9967a darkseagreen 8fbc8f darkslateblue 483d8b darkslategray 2f4f4f darkslategrey 2f4f4f darkturquoise 00ced1 darkviolet 9400d3 deeppink ff1493 deepskyblue 00bfff dimgray 696969 dimgrey 696969 dodgerblue 1e90ff firebrick b22222 floralwhite fffaf0 forestgreen 228b22 fuchsia ff00ff gainsboro dcdcdc ghostwhite f8f8ff gold ffd700 goldenrod daa520 gray 808080 green 008000 greenyellow adff2f grey 808080 honeydew f0fff0 hotpink ff69b4 indianred cd5c5c indigo 4b0082 ivory fffff0 khaki f0e68c lavender e6e6fa lavenderblush fff0f5 lawngreen 7cfc00 lemonchiffon fffacd lightblue add8e6 lightcoral f08080 lightcyan e0ffff lightgoldenrodyellow fafad2 lightgray d3d3d3 lightgreen 90ee90 lightgrey d3d3d3 lightpink ffb6c1 lightsalmon ffa07a lightseagreen 20b2aa lightskyblue 87cefa lightslategray 778899 lightslategrey 778899 lightsteelblue b0c4de lightyellow ffffe0 lime 00ff00 limegreen 32cd32 linen faf0e6 magenta ff00ff maroon 800000 mediumaquamarine 66cdaa mediumblue 0000cd mediumorchid ba55d3 mediumpurple 9370db mediumseagreen 3cb371 mediumslateblue 7b68ee mediumspringgreen 00fa9a mediumturquoise 48d1cc mediumvioletred c71585 midnightblue 191970 mintcream f5fffa mistyrose ffe4e1 moccasin ffe4b5 navajowhite ffdead navy 000080 oldlace fdf5e6 olive 808000 olivedrab 6b8e23 orange ffa500 orangered ff4500 orchid da70d6 palegoldenrod eee8aa palegreen 98fb98 paleturquoise afeeee palevioletred db7093 papayawhip ffefd5 peachpuff ffdab9 peru cd853f pink ffc0cb plum dda0dd powderblue b0e0e6 purple 800080 rebeccapurple 663399 red ff0000 rosybrown bc8f8f royalblue 4169e1 saddlebrown 8b4513 salmon fa8072 sandybrown f4a460 seagreen 2e8b57 seashell fff5ee sienna a0522d silver c0c0c0 skyblue 87ceeb slateblue 6a5acd slategray 708090 slategrey 708090 snow fffafa springgreen 00ff7f steelblue 4682b4 tan d2b48c teal 008080 thistle d8bfd8 tomato ff6347 turquoise 40e0d0 violet ee82ee wheat f5deb3 white ffffff whitesmoke f5f5f5 yellow ffff00 yellowgreen 9acd32
    """.split(whereSeparator: \.isWhitespace).map(String.init).pairs.map { ($0, Int($1, radix: 16)!) })
}
private extension Array { var pairs: [(Element, Element)] { stride(from: 0, to: count - 1, by: 2).map { (self[$0], self[$0 + 1]) } } }

extension SVGDrawing {
  /// What a `transform` attribute does, for anyone else who reads one.
  public static func transform(_ s: String) -> CGAffineTransform { SVGValue.transform(s) }
}
extension Photo {
  /// How large a picture is, read from its start, before anything is made of it.
  static func dots(_ d: Data) -> CGSize? {
    guard let s = CGImageSourceCreateWithData(d as CFData, [kCGImageSourceShouldCache: false] as CFDictionary), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any], let w = p[kCGImagePropertyPixelWidth] as? NSNumber, let h = p[kCGImagePropertyPixelHeight] as? NSNumber else { return nil }
    return CGSize(width: w.doubleValue, height: h.doubleValue) }
}
