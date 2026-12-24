import Foundation
import CoreGraphics

/// A drawing in SVG, such as an icon copied from a browser or an editor, as shapes that can be put in a design.
/// Shapes, words, groups, transforms, colours, gradients, strokes and opacity are read. Pictures, filters and masks in it are left out.
public final class SVGDrawing: NSObject, XMLParserDelegate {
  public struct Piece { public var path: CGPath, name: String, fill: [CGFloat]?, stroke: [CGFloat]?, weight: CGFloat, cap: Int, join: Int, evenOdd: Bool
    /// A gradient that takes the place of the colour, and words that take the place of the outline.
    public var fillShade: Shade?, strokeShade: Shade?, words: Words? }
  /// A gradient with its handles where they are in the drawing.
  public struct Shade { public var radial: Bool, stops: [([CGFloat], CGFloat)], from: CGPoint, to: CGPoint, side: CGPoint }
  /// One line of words. `at` brings its start on the baseline into the drawing.
  public struct Words { public var text: String, families: [String], size: CGFloat, weight: Int, italic: Bool, anchor: Int, spacing: CGFloat, at: CGAffineTransform }
  public private(set) var pieces: [Piece] = [], size = CGSize.zero, skipped = Set<String>()
  private struct Pen { var fill: [CGFloat]? = [0, 0, 0, 1], stroke: [CGFloat]?, color: [CGFloat] = [0, 0, 0, 1], weight: CGFloat = 1, cap = 0, join = 0, evenOdd = false, faint: CGFloat = 1, fillFaint: CGFloat = 1, strokeFaint: CGFloat = 1, at = CGAffineTransform.identity, hidden = false
    var fillLink: String?, strokeLink: String?, families = ["sans-serif"], size: CGFloat = 16, bold = 400, italic = false, anchor = 0, spacing: CGFloat = 0 }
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
  private var looking = true
  private struct Gradient { var a: [String: String], radial: Bool, stops: [([CGFloat], CGFloat)] = [] }
  private var shades: [String: Gradient] = [:]
  /// The line of words being read: what it says so far, where it starts, and how it looks.
  private var line: (text: String, x: CGFloat, y: CGFloat, pen: Pen, name: String)?

  public func parser(_ p: XMLParser, didStartElement tag: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
    deep += 1; guard deep < 200, pieces.count < Self.most else { p.abortParsing(); return }; let tag = tag.split(separator: ":").last.map(String.init) ?? tag; var v = a
    for part in (a["style"] ?? "").split(separator: ";") { let q = part.split(separator: ":", maxSplits: 1); if q.count == 2 { v[q[0].trimmingCharacters(in: .whitespaces)] = q[1].trimmingCharacters(in: .whitespaces) } }
    if looking {
      if tag == "linearGradient" || tag == "radialGradient" { gradient = a["id"]; if let g = gradient { shades[g] = Gradient(a: a, radial: tag == "radialGradient") } }
      else if tag == "stop", let g = gradient { var c = Self.color(v["stop-color"] ?? "black", [0, 0, 0, 1]) ?? [0, 0, 0, 1]; c[3] *= Self.part(v["stop-opacity"]) ?? 1; shades[g]!.stops.append((c, max(Self.part(v["offset"]) ?? 0, shades[g]!.stops.last?.1 ?? 0))) }
      return }
    var pen = stack.last ?? Pen(); defer { stack.append(pen) }
    if off > 0 { off += 1; return }; if ["defs", "clipPath", "mask", "symbol", "pattern", "linearGradient", "radialGradient", "filter", "marker", "style", "title", "desc", "metadata"].contains(tag) { off = 1; return }
    if tag == "svg" {
      let w = Self.length(v["width"]), h = Self.length(v["height"]), b = (v["viewBox"] ?? "").split { " ,\n\t".contains($0) }.compactMap { Double($0).map { CGFloat($0) } }
      if box == nil { if b.count == 4, b[2] > 0, b[3] > 0 { box = CGRect(x: b[0], y: b[1], width: b[2], height: b[3]); let z = CGSize(width: w ?? (h.map { $0 * b[2] / b[3] } ?? b[2]), height: h ?? (w.map { $0 * b[3] / b[2] } ?? b[3])), k = min(z.width / b[2], z.height / b[3])
          size = z; pen.at = CGAffineTransform(translationX: -b[0], y: -b[1]).concatenating(CGAffineTransform(scaleX: k, y: k)).concatenating(CGAffineTransform(translationX: (z.width - b[2] * k) / 2, y: (z.height - b[3] * k) / 2)) }
        else { box = CGRect(x: 0, y: 0, width: w ?? 0, height: h ?? 0); size = box!.size } } }
    if let c = v["color"] { pen.color = Self.color(c, pen.color) ?? pen.color }
    if let c = v["fill"] { pen.fill = paint(c, pen); pen.fillLink = Self.link(c).flatMap { shades[$0] == nil ? nil : $0 } }; if let c = v["stroke"] { pen.stroke = paint(c, pen); pen.strokeLink = Self.link(c).flatMap { shades[$0] == nil ? nil : $0 } }
    if let f = v["font-family"] { pen.families = f.split(separator: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " '\"")) } }; if let z = Self.length(v["font-size"], pen.size), z > 0 { pen.size = z }; if let w = v["font-weight"] { pen.bold = ["normal": 400, "bold": 700, "lighter": 300, "bolder": 700][w] ?? Int(w) ?? 400 }
    if let i = v["font-style"] { pen.italic = i != "normal" }; if let t = v["text-anchor"] { pen.anchor = ["middle": 1, "end": 2][t] ?? 0 }; if let l = Self.length(v["letter-spacing"], pen.size) { pen.spacing = l }
    if let w = Self.length(v["stroke-width"]) { pen.weight = max(w, 0) }; if let c = v["stroke-linecap"] { pen.cap = ["round": 1, "square": 2][c] ?? 0 }; if let j = v["stroke-linejoin"] { pen.join = ["bevel": 1, "round": 2][j] ?? 0 }
    if let r = v["fill-rule"] { pen.evenOdd = r == "evenodd" }; if let o = Self.part(v["opacity"]) { pen.faint *= o }; if let o = Self.part(v["fill-opacity"]) { pen.fillFaint = o }; if let o = Self.part(v["stroke-opacity"]) { pen.strokeFaint = o }
    if v["display"] == "none" { pen.hidden = true }; if let t = v["transform"] { pen.at = Self.transform(t).concatenating(pen.at) }
    if tag == "text" || tag == "tspan" && line != nil {
      let x = Self.length(v["x"], pen.size), y = Self.length(v["y"], pen.size), dx = Self.length(v["dx"], pen.size) ?? 0, dy = Self.length(v["dy"], pen.size) ?? 0, was = line, moves = tag == "text" || x != nil || y != nil || dy != 0
      if moves || line?.text.contains(where: { !$0.isWhitespace }) != true { let text = moves ? "" : line!.text; if moves { endLine() }; line = (text, (x ?? was?.x ?? 0) + dx, (y ?? was?.y ?? 0) + dy, pen, v["id"] ?? was?.name ?? "") }
      return }
    guard Self.known.contains(tag) else { if !["svg", "g", "a", "switch"].contains(tag) { skipped.insert(tag) }; return }
    guard !pen.hidden, v["visibility"] != "hidden", let shape = Self.shape(tag, v), !shape.isEmpty else { return }
    let k = sqrt(abs(pen.at.a * pen.at.d - pen.at.b * pen.at.c)), fill = tag == "line" ? nil : pen.fill.map { [$0[0], $0[1], $0[2], $0[3] * pen.faint * pen.fillFaint] }, stroke = pen.weight > 0 ? pen.stroke.map { [$0[0], $0[1], $0[2], $0[3] * pen.faint * pen.strokeFaint] } : nil
    guard fill != nil || stroke != nil else { return }; var at = pen.at; guard let placed = shape.copy(using: &at), placed.boundingBoxOfPath.minX.isFinite, placed.boundingBoxOfPath.width.isFinite else { return }
    pieces.append(Piece(path: placed, name: v["id"].flatMap { $0.isEmpty ? nil : $0 } ?? "Vector", fill: fill, stroke: stroke, weight: pen.weight * k, cap: pen.cap, join: pen.join, evenOdd: pen.evenOdd,
      fillShade: fill == nil ? nil : pen.fillLink.flatMap { shade($0, shape.boundingBoxOfPath, pen.at) }, strokeShade: stroke == nil ? nil : pen.strokeLink.flatMap { shade($0, shape.boundingBoxOfPath, pen.at) })) }
  public func parser(_ p: XMLParser, foundCharacters s: String) { if !looking, off == 0, line != nil { line!.text += s } }
  private func endLine() {
    guard let l = line else { return }; line = nil; let t = l.text.split(whereSeparator: \.isWhitespace).joined(separator: " "), k = sqrt(abs(l.pen.at.a * l.pen.at.d - l.pen.at.b * l.pen.at.c))
    guard !t.isEmpty, !l.pen.hidden, let c = l.pen.fill ?? l.pen.stroke, k > 1e-4, k.isFinite else { return }; let m = l.pen.at, o = CGPoint(x: l.x, y: l.y).applying(m)
    pieces.append(Piece(path: CGMutablePath(), name: l.name, fill: [c[0], c[1], c[2], c[3] * l.pen.faint * l.pen.fillFaint], stroke: nil, weight: 0, cap: 0, join: 0, evenOdd: false,
      words: Words(text: t, families: l.pen.families, size: l.pen.size * k, weight: l.pen.bold, italic: l.pen.italic, anchor: l.pen.anchor, spacing: l.pen.spacing * k, at: CGAffineTransform(a: m.a / k, b: m.b / k, c: m.c / k, d: m.d / k, tx: o.x, ty: o.y)))) }
  /// A gradient as a shape uses it. `b` is the shape's box before `at` puts it in its place.
  private func shade(_ id: String, _ b: CGRect, _ at: CGAffineTransform) -> Shade? {
    guard var g = shades[id] else { return nil }; var up = g, n = 0       // one gradient can take over what another one says
    while n < 8, let h = up.a["href"] ?? up.a["xlink:href"], let q = shades[String(h.drop { $0 == "#" })] { n += 1; up = q; g.a.merge(q.a.filter { $0.key != "id" }) { a, _ in a }; if g.stops.isEmpty { g.stops = q.stops } }
    guard g.stops.count > 1 else { return nil }; let own = g.a["gradientUnits"] == "userSpaceOnUse", full = own ? box?.size ?? size : CGSize(width: 1, height: 1)
    func num(_ k: String, _ d: CGFloat, _ whole: CGFloat) -> CGFloat { guard let s = g.a[k] else { return d * whole }; return s.hasSuffix("%") ? (Double(s.dropLast()).map { CGFloat($0) / 100 } ?? d) * whole : Self.length(s) ?? d * whole }
    var from: CGPoint, to: CGPoint, side: CGPoint
    if g.radial { let r = num("r", 0.5, own ? hypot(full.width, full.height) / 2.0.squareRoot() : 1); from = CGPoint(x: num("cx", 0.5, full.width), y: num("cy", 0.5, full.height)); to = CGPoint(x: from.x + r, y: from.y); side = CGPoint(x: from.x, y: from.y + r) }
    else { from = CGPoint(x: num("x1", 0, full.width), y: num("y1", 0, full.height)); to = CGPoint(x: num("x2", 1, full.width), y: num("y2", 0, full.height)); side = CGPoint(x: from.x - (to.y - from.y) / 2, y: from.y + (to.x - from.x) / 2) }
    var m = g.a["gradientTransform"].map(Self.transform) ?? .identity; if !own { m = m.concatenating(CGAffineTransform(a: b.width, b: 0, c: 0, d: b.height, tx: b.minX, ty: b.minY)) }; m = m.concatenating(at)
    from = from.applying(m); to = to.applying(m); side = side.applying(m); guard [from.x, from.y, to.x, to.y, side.x, side.y].allSatisfy(\.isFinite) else { return nil }
    return Shade(radial: g.radial, stops: g.stops, from: from, to: to, side: side) }
  public func parser(_ p: XMLParser, didEndElement tag: String, namespaceURI: String?, qualifiedName: String?) { deep -= 1; if looking { if tag.hasSuffix("Gradient") { gradient = nil }; return }; if off > 0 { off -= 1 } else if tag.split(separator: ":").last == "text" { endLine() }; if stack.count > 1 { stack.removeLast() } }

  private func paint(_ s: String, _ pen: Pen) -> [CGFloat]? {
    let t = s.trimmingCharacters(in: .whitespaces); if t == "none" || t == "transparent" { return nil }; if t.lowercased() == "currentcolor" { return pen.color }
    if let id = Self.link(t) { var g = shades[id], n = 0; while n < 8, let q = g, q.stops.isEmpty, let h = q.a["href"] ?? q.a["xlink:href"] { n += 1; g = shades[String(h.drop { $0 == "#" })] }; guard let c = (g?.stops.count == 1 ? g?.stops.last : g?.stops.first)?.0 else { return [0.5, 0.5, 0.5, 1] }; return g!.stops.count > 1 ? [c[0], c[1], c[2], 1] : c }
    return Self.color(t, pen.color) }
  private static func link(_ s: String) -> String? { let t = s.trimmingCharacters(in: .whitespaces); guard t.hasPrefix("url("), let a = t.firstIndex(of: "#"), let b = t.firstIndex(of: ")"), a < b else { return nil }; return t[t.index(after: a)..<b].trimmingCharacters(in: CharacterSet(charactersIn: "'\"")) }
  /// #rgb, #rrggbb with or without opacity, rgb(), and the names people use most.
  static func color(_ s: String, _ now: [CGFloat]) -> [CGFloat]? {
    let t = s.trimmingCharacters(in: .whitespaces).lowercased(); if t == "currentcolor" || t == "inherit" { return now }
    if t.hasPrefix("#") { var h = String(t.dropFirst()); if h.count == 3 || h.count == 4 { h = h.map { "\($0)\($0)" }.joined() }; guard h.count == 6 || h.count == 8, let v = UInt64(h, radix: 16) else { return [0, 0, 0, 1] }; let w = h.count == 6 ? v << 8 | 255 : v
      return [24, 16, 8, 0].map { CGFloat(w >> UInt64($0) & 255) / 255 } }
    if t.hasPrefix("rgb"), let a = t.firstIndex(of: "("), let b = t.lastIndex(of: ")"), a < b { let p = t[t.index(after: a)..<b].split { " ,/".contains($0) }.map(String.init); guard p.count >= 3 else { return [0, 0, 0, 1] }
      return (0..<3).map { i in min(max((Double(p[i].replacingOccurrences(of: "%", with: "")).map { CGFloat($0) } ?? 0) / (p[i].hasSuffix("%") ? 100 : 255), 0), 1) } + [p.count > 3 ? part(p[3]) ?? 1 : 1] }
    let names: [String: Int] = ["black": 0, "white": 0xffffff, "red": 0xff0000, "green": 0x008000, "blue": 0x0000ff, "gray": 0x808080, "grey": 0x808080, "silver": 0xc0c0c0, "orange": 0xffa500, "purple": 0x800080, "yellow": 0xffff00, "navy": 0x000080, "teal": 0x008080, "pink": 0xffc0cb, "brown": 0xa52a2a, "lime": 0x00ff00, "cyan": 0x00ffff, "magenta": 0xff00ff]
    let v = names[t] ?? 0; return [CGFloat(v >> 16 & 255) / 255, CGFloat(v >> 8 & 255) / 255, CGFloat(v & 255) / 255, 1] }
  /// A length that may be in parts of the font size.
  private static func length(_ s: String?, _ font: CGFloat) -> CGFloat? { if let s, s.hasSuffix("em"), let v = Double(s.dropLast(2)), v.isFinite { return CGFloat(v) * font }; return length(s?.split { " ,".contains($0) }.first.map(String.init)) }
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
      for p in d.pieces {
        if let w = p.words { try write(w, p, in: frame); continue }
        let n = try createVector(p.path, evenOdd: p.evenOdd, fill: p.fill, stroke: p.stroke, weight: p.weight, cap: p.cap, join: p.join, name: p.name, in: frame, at: .zero)
        if let g = p.fillShade { try shade(n, .fills, g) }; if let g = p.strokeShade { try shade(n, .strokes, g) } } }
    return (s, frame) }
  /// Gives the only paint of a new shape a gradient. Its handles are measured in the parent.
  private func shade(_ n: Node, _ l: PaintList, _ g: SVGDrawing.Shade) throws {
    let z = n.p.size ?? .zero, back = (n.p.transform ?? .identity).inverted(); guard z.width > 0.01, z.height > 0.01 else { return }
    func part(_ p: CGPoint) -> CGPoint { let q = p.applying(back); return CGPoint(x: q.x / z.width, y: q.y / z.height) }
    var h = GradientLine(Paint()); h.from = part(g.from); h.to = part(g.to); h.side = part(g.side); let type = g.radial ? 2 : 1; guard let t = h.transform(type) else { return }
    for c in [.kind(0, type), .stops(0, g.stops), .transform(0, t)] as [PaintChange] { try edit(n, .paint(l, c)) } }
  /// A line of words with its start on the baseline.
  private func write(_ w: SVGDrawing.Words, _ p: SVGDrawing.Piece, in frame: Node) throws {
    guard let (family, style) = Self.face(w.families, w.weight, w.italic) else { throw Refusal(message: "There is no font for the words in this SVG") }
    var m = TextModel(); m.base.family = family; m.base.style = style; m.base.size = min(max(w.size, 0.5), 4000); m.base.color = p.fill; if w.spacing != 0 { m.base.spacing = .init(w.spacing, 1) }; m.autoSize = 1; m.replace(0..<0, with: w.text, style: 0)
    let n = try createText(m, in: frame, at: .zero), low = n.p.glyphs?.first?.position.y ?? m.base.size, long = n.p.size?.width ?? 0
    try edit(n, .transform(CGAffineTransform(translationX: -long * CGFloat(w.anchor) / 2, y: -low).concatenating(w.at))); if !p.name.isEmpty { try nameText(n, p.name) } }
  /// The first of these families that is there, in the style nearest to a weight.
  static func face(_ families: [String], _ weight: Int, _ italic: Bool) -> (String, String)? {
    let kinds = ["serif": ["Times New Roman", "Georgia"], "monospace": ["Menlo", "Courier New"]], plain = ["Inter", "Helvetica Neue", "Helvetica", "Arial"], list = families.flatMap { f in kinds[f.lowercased()] ?? (["sans-serif", "system-ui", "-apple-system", "ui-sans-serif"].contains(f.lowercased()) ? plain : [f]) } + plain
    let heavy: [CGFloat] = [-0.8, -0.6, -0.4, 0, 0.23, 0.3, 0.4, 0.56, 0.62], want = heavy[min(max(weight / 100, 1), 9) - 1]
    for f in list { let l = Fonts.styles(f); if let s = l.min(by: { abs($0.weight - want) + ($0.italic == italic ? 0 : 2) < abs($1.weight - want) + ($1.italic == italic ? 0 : 2) }) { return (f, s.name) } }; return nil }
}
