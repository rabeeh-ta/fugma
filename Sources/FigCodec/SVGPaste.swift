import Foundation
import CoreGraphics

/// A drawing in SVG, such as an icon copied from a browser or an editor, as shapes that can be put in a design.
/// Shapes, groups, transforms, colours, strokes and opacity are read. Pictures, text, filters and masks in it are left out; a gradient becomes its first colour.
public final class SVGDrawing: NSObject, XMLParserDelegate {
  public struct Piece { public var path: CGPath, name: String, fill: [CGFloat]?, stroke: [CGFloat]?, weight: CGFloat, cap: Int, join: Int, evenOdd: Bool }
  public private(set) var pieces: [Piece] = [], size = CGSize.zero, skipped = Set<String>()
  private struct Pen { var fill: [CGFloat]? = [0, 0, 0, 1], stroke: [CGFloat]?, color: [CGFloat] = [0, 0, 0, 1], weight: CGFloat = 1, cap = 0, join = 0, evenOdd = false, faint: CGFloat = 1, fillFaint: CGFloat = 1, strokeFaint: CGFloat = 1, at = CGAffineTransform.identity, hidden = false }
  private var stack: [Pen] = [], deep = 0, off = 0, box: CGRect?, gradient: String?, wrong = false
  private static let known: Set<String> = ["path", "rect", "circle", "ellipse", "line", "polyline", "polygon"], most = 2000

  /// Whether text looks like a drawing at all. Quick, so that a menu can ask.
  public static func isLikely(_ s: String) -> Bool { let t = s.prefix(4000); return t.range(of: "<svg", options: .caseInsensitive) != nil && s.range(of: "</svg>", options: [.caseInsensitive, .backwards]) != nil }
  public init(_ text: String) throws {
    super.init(); guard text.utf8.count < 8_000_000, let from = text.range(of: "<svg", options: .caseInsensitive), let to = text.range(of: "</svg>", options: [.caseInsensitive, .backwards]), from.lowerBound < to.lowerBound else { throw Refusal(message: "This is not an SVG drawing") }
    let body = Data(text[from.lowerBound..<to.upperBound].utf8)
    // Colours of gradients can stand after the shapes that use them, so those are read first.
    for first in [true, false] { looking = first; stack = [Pen()]; deep = 0; off = 0; box = nil; pieces = []; let p = XMLParser(data: body); p.shouldResolveExternalEntities = false; p.delegate = self; if !p.parse(), pieces.isEmpty, !first || shades.isEmpty && deep == 0 { throw Refusal(message: "This SVG can't be read") } }
    guard !pieces.isEmpty else { throw Refusal(message: "There are no shapes in this SVG") } }
  private var looking = true, shades: [String: [CGFloat]] = [:]

  public func parser(_ p: XMLParser, didStartElement tag: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
    deep += 1; guard deep < 200, pieces.count < Self.most else { p.abortParsing(); return }; let tag = tag.split(separator: ":").last.map(String.init) ?? tag; var v = a
    for part in (a["style"] ?? "").split(separator: ";") { let q = part.split(separator: ":", maxSplits: 1); if q.count == 2 { v[q[0].trimmingCharacters(in: .whitespaces)] = q[1].trimmingCharacters(in: .whitespaces) } }
    if looking { if tag == "linearGradient" || tag == "radialGradient" { gradient = a["id"]; if let g = gradient, let h = a["href"] ?? a["xlink:href"], let c = shades[String(h.dropFirst())] { shades[g] = c } } else if tag == "stop", let g = gradient, shades[g] == nil { shades[g] = Self.color(v["stop-color"] ?? "black", [0, 0, 0, 1]) }; return }
    var pen = stack.last ?? Pen(); defer { stack.append(pen) }
    if off > 0 { off += 1; return }; if ["defs", "clipPath", "mask", "symbol", "pattern", "linearGradient", "radialGradient", "filter", "marker", "style", "title", "desc", "metadata"].contains(tag) { off = 1; return }
    if tag == "svg" {
      let w = Self.length(v["width"]), h = Self.length(v["height"]), b = (v["viewBox"] ?? "").split { " ,\n\t".contains($0) }.compactMap { Double($0).map { CGFloat($0) } }
      if box == nil { if b.count == 4, b[2] > 0, b[3] > 0 { box = CGRect(x: b[0], y: b[1], width: b[2], height: b[3]); let z = CGSize(width: w ?? (h.map { $0 * b[2] / b[3] } ?? b[2]), height: h ?? (w.map { $0 * b[3] / b[2] } ?? b[3])), k = min(z.width / b[2], z.height / b[3])
          size = z; pen.at = CGAffineTransform(translationX: -b[0], y: -b[1]).concatenating(CGAffineTransform(scaleX: k, y: k)).concatenating(CGAffineTransform(translationX: (z.width - b[2] * k) / 2, y: (z.height - b[3] * k) / 2)) }
        else { box = CGRect(x: 0, y: 0, width: w ?? 0, height: h ?? 0); size = box!.size } } }
    if let c = v["color"] { pen.color = Self.color(c, pen.color) ?? pen.color }
    if let c = v["fill"] { pen.fill = paint(c, pen) }; if let c = v["stroke"] { pen.stroke = paint(c, pen) }
    if let w = Self.length(v["stroke-width"]) { pen.weight = max(w, 0) }; if let c = v["stroke-linecap"] { pen.cap = ["round": 1, "square": 2][c] ?? 0 }; if let j = v["stroke-linejoin"] { pen.join = ["bevel": 1, "round": 2][j] ?? 0 }
    if let r = v["fill-rule"] { pen.evenOdd = r == "evenodd" }; if let o = Self.part(v["opacity"]) { pen.faint *= o }; if let o = Self.part(v["fill-opacity"]) { pen.fillFaint = o }; if let o = Self.part(v["stroke-opacity"]) { pen.strokeFaint = o }
    if v["display"] == "none" { pen.hidden = true }; if let t = v["transform"] { pen.at = Self.transform(t).concatenating(pen.at) }
    guard Self.known.contains(tag) else { if !["svg", "g", "a", "switch"].contains(tag) { skipped.insert(tag) }; return }
    guard !pen.hidden, v["visibility"] != "hidden", let shape = Self.shape(tag, v), !shape.isEmpty else { return }
    let k = sqrt(abs(pen.at.a * pen.at.d - pen.at.b * pen.at.c)), fill = tag == "line" ? nil : pen.fill.map { [$0[0], $0[1], $0[2], $0[3] * pen.faint * pen.fillFaint] }, stroke = pen.weight > 0 ? pen.stroke.map { [$0[0], $0[1], $0[2], $0[3] * pen.faint * pen.strokeFaint] } : nil
    guard fill != nil || stroke != nil else { return }; var at = pen.at; guard let placed = shape.copy(using: &at), placed.boundingBoxOfPath.minX.isFinite, placed.boundingBoxOfPath.width.isFinite else { return }
    pieces.append(Piece(path: placed, name: v["id"].flatMap { $0.isEmpty ? nil : $0 } ?? "Vector", fill: fill, stroke: stroke, weight: pen.weight * k, cap: pen.cap, join: pen.join, evenOdd: pen.evenOdd)) }
  public func parser(_ p: XMLParser, didEndElement tag: String, namespaceURI: String?, qualifiedName: String?) { deep -= 1; if looking { if tag.hasSuffix("Gradient") { gradient = nil }; return }; if off > 0 { off -= 1 }; if stack.count > 1 { stack.removeLast() } }

  private func paint(_ s: String, _ pen: Pen) -> [CGFloat]? {
    let t = s.trimmingCharacters(in: .whitespaces); if t == "none" || t == "transparent" { return nil }; if t.lowercased() == "currentcolor" { return pen.color }
    if t.hasPrefix("url("), let a = t.firstIndex(of: "#"), let b = t.firstIndex(of: ")"), a < b { return shades[t[t.index(after: a)..<b].trimmingCharacters(in: CharacterSet(charactersIn: "'\""))] ?? [0.5, 0.5, 0.5, 1] }
    return Self.color(t, pen.color) }
  /// #rgb, #rrggbb with or without opacity, rgb(), and the names people use most.
  static func color(_ s: String, _ now: [CGFloat]) -> [CGFloat]? {
    let t = s.trimmingCharacters(in: .whitespaces).lowercased(); if t == "currentcolor" || t == "inherit" { return now }
    if t.hasPrefix("#") { var h = String(t.dropFirst()); if h.count == 3 || h.count == 4 { h = h.map { "\($0)\($0)" }.joined() }; guard h.count == 6 || h.count == 8, let v = UInt64(h, radix: 16) else { return [0, 0, 0, 1] }; let w = h.count == 6 ? v << 8 | 255 : v
      return [24, 16, 8, 0].map { CGFloat(w >> UInt64($0) & 255) / 255 } }
    if t.hasPrefix("rgb"), let a = t.firstIndex(of: "("), let b = t.lastIndex(of: ")"), a < b { let p = t[t.index(after: a)..<b].split { " ,/".contains($0) }.map(String.init); guard p.count >= 3 else { return [0, 0, 0, 1] }
      return (0..<3).map { i in min(max((Double(p[i].replacingOccurrences(of: "%", with: "")).map { CGFloat($0) } ?? 0) / (p[i].hasSuffix("%") ? 100 : 255), 0), 1) } + [p.count > 3 ? part(p[3]) ?? 1 : 1] }
    let names: [String: Int] = ["black": 0, "white": 0xffffff, "red": 0xff0000, "green": 0x008000, "blue": 0x0000ff, "gray": 0x808080, "grey": 0x808080, "silver": 0xc0c0c0, "orange": 0xffa500, "purple": 0x800080, "yellow": 0xffff00, "navy": 0x000080, "teal": 0x008080, "pink": 0xffc0cb, "brown": 0xa52a2a, "lime": 0x00ff00, "cyan": 0x00ffff, "magenta": 0xff00ff]
    let v = names[t] ?? 0; return [CGFloat(v >> 16 & 255) / 255, CGFloat(v >> 8 & 255) / 255, CGFloat(v & 255) / 255, 1] }
  private static func length(_ s: String?) -> CGFloat? { guard let s, !s.hasSuffix("%"), let v = Double(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "px", with: "")), v.isFinite, abs(v) < 1e7 else { return nil }; return CGFloat(v) }
  private static func part(_ s: String?) -> CGFloat? { guard let s, let v = Double(s.replacingOccurrences(of: "%", with: "")), v.isFinite else { return nil }; return CGFloat(min(max(s.hasSuffix("%") ? v / 100 : v, 0), 1)) }
  private static func numbers(_ s: String) -> [CGFloat] { s.split { " ,\n\t\r".contains($0) }.compactMap { Double($0).flatMap { $0.isFinite ? CGFloat($0) : nil } } }
  public static func transform(_ s: String) -> CGAffineTransform {
    var out = CGAffineTransform.identity
    for part in s.split(separator: ")") { let q = part.split(separator: "(", maxSplits: 1); guard q.count == 2 else { continue }; let v = numbers(String(q[1])), name = q[0].trimmingCharacters(in: CharacterSet(charactersIn: " ,\n\t\r")); var t = CGAffineTransform.identity
      switch name {
      case "matrix" where v.count == 6: t = CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5])
      case "translate" where !v.isEmpty: t = CGAffineTransform(translationX: v[0], y: v.count > 1 ? v[1] : 0)
      case "scale" where !v.isEmpty: t = CGAffineTransform(scaleX: v[0], y: v.count > 1 ? v[1] : v[0])
      case "rotate" where !v.isEmpty: t = CGAffineTransform(rotationAngle: v[0] * .pi / 180); if v.count == 3 { t = CGAffineTransform(translationX: -v[1], y: -v[2]).concatenating(t).concatenating(CGAffineTransform(translationX: v[1], y: v[2])) }
      case "skewX" where !v.isEmpty: t = CGAffineTransform(a: 1, b: 0, c: tan(v[0] * .pi / 180), d: 1, tx: 0, ty: 0)
      case "skewY" where !v.isEmpty: t = CGAffineTransform(a: 1, b: tan(v[0] * .pi / 180), c: 0, d: 1, tx: 0, ty: 0)
      default: break }
      out = t.concatenating(out) }
    return out }
  private static func shape(_ tag: String, _ a: [String: String]) -> CGPath? {
    func n(_ k: String) -> CGFloat { length(a[k]) ?? 0 }
    switch tag {
    case "path": return a["d"].flatMap { try? SVGPath.read($0) }
    case "rect": let w = n("width"), h = n("height"); guard w > 0, h > 0 else { return nil }; let x = min(length(a["rx"]) ?? n("ry"), w / 2), y = min(length(a["ry"]) ?? n("rx"), h / 2); return CGPath(roundedRect: CGRect(x: n("x"), y: n("y"), width: w, height: h), cornerWidth: max(x, 0), cornerHeight: max(y, 0), transform: nil)
    case "circle", "ellipse": let x = tag == "circle" ? n("r") : n("rx"), y = tag == "circle" ? x : n("ry"); guard x > 0, y > 0 else { return nil }; return CGPath(ellipseIn: CGRect(x: n("cx") - x, y: n("cy") - y, width: 2 * x, height: 2 * y), transform: nil)
    case "line": let p = CGMutablePath(); p.move(to: CGPoint(x: n("x1"), y: n("y1"))); p.addLine(to: CGPoint(x: n("x2"), y: n("y2"))); return p
    default: let v = numbers(a["points"] ?? ""); guard v.count > 3 else { return nil }; let p = CGMutablePath(); p.addLines(between: stride(from: 0, to: v.count - 1, by: 2).map { CGPoint(x: v[$0], y: v[$0 + 1]) }); if tag == "polygon" { p.closeSubpath() }; return p } }
}

extension Scene {
  /// Puts a drawing in a frame of its own size, with its middle at a point of the page.
  public func place(_ d: SVGDrawing, at c: CGPoint, in parent: Node) throws -> (Step, Node) {
    var frame: Node!; let name = numbered("Drawing", near: parent)
    let s = try recorded {
      var z = d.size; if z.width < 1 || z.height < 1 { let b = d.pieces.reduce(CGRect.null) { $0.union($1.path.boundingBoxOfPath) }; z = CGSize(width: max(b.maxX, 1), height: max(b.maxY, 1)) }
      let q = c.applying(parent.toPage.inverted()); frame = try create("FRAME", name: name, in: parent, frame: CGRect(x: (q.x - z.width / 2).rounded(), y: (q.y - z.height / 2).rounded(), width: z.width, height: z.height)); try setClip(frame, true)
      if let f = frame.p.fills { for i in f.indices.reversed() { try edit(frame, .paint(.fills, .remove(i))) } }
      for p in d.pieces { _ = try createVector(p.path, evenOdd: p.evenOdd, fill: p.fill, stroke: p.stroke, weight: p.weight, cap: p.cap, join: p.join, name: p.name, in: frame, at: .zero) } }
    return (s, frame) }
}
