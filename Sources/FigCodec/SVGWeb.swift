import Foundation
import CoreGraphics

/// What SVG has no words for but web pages do: colors that turn around a point or spread as a diamond, and blurring what lies behind. They go in as a small piece of a web page.
/// "When you apply an angular or diamond gradient or a background blur to an object in Figma, you will now be able to export (or copy) that object with the effects applied as an SVG …
/// Note that ultimate web rendering is dependent on a viewer's browser": Figma's release notes, 12 February 2025. Programs that only know plain SVG leave these pieces out, there as here.
extension SVGPen {
  /// A gradient of kind 3 or 4 in a shape. `t` turns gradient coordinates, 0 to 1, into those of the layer.
  func around(_ p: CGPath, _ r: CGPathFillRule, _ g: Paint, _ t: CGAffineTransform) -> Bool {
    let d = abs(t.a * t.d - t.b * t.c), a = p.boundingBoxOfPath.applying(t.inverted()), far = [a.minX, a.maxX, a.minY, a.maxY].map { abs($0 - 0.5) }.max()! + 0.02; guard d > 1e-9, d.isFinite, far.isFinite, far < 1e5, !g.stops.isEmpty else { return false }
    // The piece is about as large as the shape, so it is drawn as sharp as everything else.
    let u = max(d.squareRoot(), 1), half = far * u
    // Web pages mix colors by how solid they are, designs don't. Where that differs some steps in between say the same.
    var stops: [([CGFloat], CGFloat)] = []; for (c, at) in g.stops { if let (b, from) = stops.last, abs(b[3] - c[3]) > 0.004, at > from { for i in 1..<12 { let k = CGFloat(i) / 12; stops.append(((0..<4).map { b[$0] + (c[$0] - b[$0]) * k }, from + (at - from) * k)) } }; stops.append((c, at)) }
    // Colors that are all as see-through are written solid, and the whole piece is made see-through.
    let faint = stops[0].0[3] * g.opacity, even = g.type == 4 && faint < 0.999 && stops.allSatisfy { abs($0.0[3] * g.opacity - faint) < 0.0005 }, solid = even || stops.allSatisfy { $0.0[3] * g.opacity > 0.999 }
    func strong(_ q: [CGFloat]) -> CGFloat { even ? 1 : q[3] * g.opacity }
    func list(_ f: ([CGFloat]) -> String, _ k: CGFloat) -> String { stops.map { "\(f($0.0)) \(num($0.1 * k, 4))%" }.joined(separator: ",") }
    func ground(_ f: ([CGFloat]) -> String) -> String {
      if g.type == 3 { return "background:conic-gradient(from 90deg,\(list(f, 100)))" }
      // One gradient for each quarter, from the middle to the corner. The last color is reached where the diamond ends, half a side from the middle.
      // Solid ones overlap a little, or thin lines would show between them.
      let l = list(f, 25 / far); return "background:" + [("bottom right", "100% 100%"), ("bottom left", "0 100%"), ("top left", "0 0"), ("top right", "100% 0")].map { "linear-gradient(to \($0.0),\(l)) \($0.1)/\(solid ? "calc(50% + .5px) calc(50% + .5px)" : "50% 50%") no-repeat" }.joined(separator: ",") }
    func plain(_ q: [CGFloat]) -> String { let c = profiles.from.turned(q, into: .srgb); return "rgba(" + c.prefix(3).map { num(min(max($0, 0), 1) * 255, 0) }.joined(separator: ",") + "," + num(strong(q), 4) + ")" }
    func wide(_ q: [CGFloat]) -> String { let c = profiles.from.turned(q, into: .p3); return "color(display-p3 " + c.prefix(3).map { num(min(max($0, 0), 1), 4) }.joined(separator: " ") + " / " + num(strong(q), 4) + ")" }
    let css = ground(plain) + (profiles.to == .p3 ? ";" + ground(wide) : "") + (even ? ";opacity:\(num(faint, 4))" : "")
    clipped(p, r) { moved(CGAffineTransform(scaleX: 1 / u, y: 1 / u).concatenating(CGAffineTransform(translationX: 0.5, y: 0.5)).concatenating(t)) { page(CGRect(x: -half, y: -half, width: half * 2, height: half * 2), css) } }; return true }
  /// Blurs what lies behind a shape. The outline has to be on the piece itself: a group that is cut off would only see what is in it.
  func behind(_ p: CGPath, _ r: CGPathFillRule, _ sigma: CGFloat) -> Bool {
    let b = p.boundingBoxOfPath; guard !b.isNull, b.width > 0, b.height > 0, b.width.isFinite, b.height.isFinite, sigma.isFinite else { return false }; let i = id("behind")
    defs.append("<clipPath id=\"\(i)\" transform=\"translate(\(num(-b.minX)) \(num(-b.minY)))\"><path d=\"\(data(p))\"\(r == .evenOdd ? " clip-rule=\"evenodd\"" : "")/></clipPath>")
    page(b, "-webkit-backdrop-filter:blur(\(num(sigma))px);backdrop-filter:blur(\(num(sigma))px);clip-path:url(#\(i))"); return true }
  private func page(_ r: CGRect, _ css: String) {
    out.append("<foreignObject x=\"\(num(r.minX))\" y=\"\(num(r.minY))\" width=\"\(num(r.width))\" height=\"\(num(r.height))\"><div xmlns=\"http://www.w3.org/1999/xhtml\" style=\"\(css);width:100%;height:100%\"></div></foreignObject>") }
}

/// The same read again, also as other programs write it: one empty box with a gradient around its middle, or one that blurs what is behind it.
struct SVGWeb {
  enum Found { case shade(SVGDrawing.Shade, first: [CGFloat]), blur(CGFloat) }
  /// What the box shows, or nil when it is anything else. `r` is where it stands.
  static func read(_ e: SVGElement, _ r: CGRect, _ color: [CGFloat]) -> Found? {
    if let f = e["backdrop-filter"] ?? e["-webkit-backdrop-filter"], let v = inside(f, "blur"), let n = SVGValue.length(v, font: 16, whole: 0), n > 0 { return .blur(n) }
    guard let b = e["background"] ?? e["background-image"] else { return nil }; let l = parts(b), m = CGPoint(x: r.midX, y: r.midY)
    func stops(_ l: ArraySlice<String>, _ whole: CGFloat) -> [([CGFloat], CGFloat)]? {
      var out: [([CGFloat], CGFloat?)] = []
      for s in l { let t = s.trimmingCharacters(in: .whitespaces), cut = t.hasSuffix(")") ? nil : t.lastIndex(of: " "); guard let c = SVGValue.color(String(cut.map { t[..<$0] } ?? t[...]), color) else { return nil }
        let at = cut.map { t[t.index(after: $0)...] }.map(String.init); if let at { guard let v = Double(at.trimmingCharacters(in: CharacterSet(charactersIn: "0123456789.-+e").inverted)) else { return nil }; out.append((c, CGFloat(v) / (at.hasSuffix("deg") ? 360 : 100))) } else { out.append((c, nil)) } }
      let all = e["opacity"].flatMap(Double.init).map { CGFloat(min(max($0, 0), 1)) } ?? 1; for i in out.indices where out[i].0.count > 3 { out[i].0[3] *= all }
      guard out.count > 1 else { return nil }; let n = CGFloat(out.count - 1); return out.enumerated().map { ($1.0, ($1.1 ?? CGFloat($0) / n) * whole) } }
    if l.count == 1, let v = inside(l[0], "conic-gradient") {
      var q = parts(v)[...], angle: CGFloat = 0; if let f = q.first?.trimmingCharacters(in: .whitespaces), f.hasPrefix("from ") || f.hasPrefix("at ") { q = q.dropFirst(); if let w = f.split(separator: " ").dropFirst().first, f.hasPrefix("from "), w.hasSuffix("deg"), let d = Double(w.dropLast(3)) { angle = CGFloat(d) }; if f.contains("at "), !f.contains("50% 50%"), !f.contains("center") { return nil } }
      guard let s = stops(q, 1) else { return nil }; let a = (angle - 90) * .pi / 180, k = min(r.width, r.height) / 2, d = CGPoint(x: cos(a) * k, y: sin(a) * k)
      return .shade(.init(radial: true, stops: s, from: m, to: CGPoint(x: m.x + d.x, y: m.y + d.y), side: CGPoint(x: m.x - d.y, y: m.y + d.x), kind: 3), first: s[0].0) }
    // Four quarters that say the same, each from the middle to its corner.
    if l.count == 4 { let q = l.compactMap { inside($0, "linear-gradient") }.map(parts); guard q.count == 4, Set(q.map { $0[0].trimmingCharacters(in: .whitespaces) }) == ["to bottom right", "to bottom left", "to top left", "to top right"], Set(q.map { $0.dropFirst().joined(separator: ",") }).count == 1, var s = stops(q[0].dropFirst(), 1), let far = s.map(\.1).max(), far > 0 else { return nil }
      s = s.map { ($0.0, $0.1 / far) }; let x = r.width * far, y = r.height * far; return .shade(.init(radial: true, stops: s, from: m, to: CGPoint(x: m.x + x, y: m.y), side: CGPoint(x: m.x, y: m.y + y), kind: 4), first: s[0].0) }
    return nil }
  /// What stands between the brackets of a function with this name, at the start of `s`.
  private static func inside(_ s: String, _ name: String) -> String? {
    let t = s.trimmingCharacters(in: .whitespaces); guard t.hasPrefix(name + "(") else { return nil }; var deep = 0, i = t.index(t.startIndex, offsetBy: name.count); let from = t.index(after: i)
    while i < t.endIndex { if t[i] == "(" { deep += 1 } else if t[i] == ")" { deep -= 1; if deep == 0 { return String(t[from..<i]) } }; i = t.index(after: i) }; return nil }
  /// Cut at the commas that aren't in brackets.
  private static func parts(_ s: String) -> [String] { var out = [""], deep = 0; for c in s { if c == "(" { deep += 1 } else if c == ")" { deep -= 1 }; if c == ",", deep == 0 { out.append("") } else { out[out.count - 1].append(c) } }; return out }
}
