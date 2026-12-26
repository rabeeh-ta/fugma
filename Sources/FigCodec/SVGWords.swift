import Foundation
import CoreGraphics

/// Words that stay words in an SVG file, and strokes that stay strokes: what "Outline text" and "Simplify stroke" leave alone when they are switched off.
/// https://help.figma.com/hc/en-us/articles/13402894554519 and https://developers.figma.com/docs/plugins/api/ExportSettings/

/// Words in one look, line by line. `at`: where the first letter of a piece stands, on the baseline.
struct Saying { var pieces: [(at: CGPoint, words: String)], style: TextStyle, size: CGFloat, spacing: CGFloat, paints: [Paint], stroke: (paint: Paint, weight: CGFloat)? }

extension VectorWalk {
  /// The words of a text as they are arranged, or nil when some of it can only be shown by its outlines: another font would have to be there, or SVG has nothing like it.
  func sayings(_ n: Node) -> [Saying]? {
    let p = n.p; guard p.type == "TEXT", let gs = p.glyphs, !gs.isEmpty, gs.allSatisfy({ $0.rotation == 0 }), (p.decorations ?? []).allSatisfy({ let l = p.ruled($0.style); return l.kind == 0 && l.paints == nil }), let text = p.text, let m = try? n.isScaled ? painter.scene.drawnModel(n) : painter.scene.textModel(n), m.text == text, !m.hasLists,
      m.paragraphs(nil).allSatisfy({ m.para($0).kind == 0 }), !m.chars.contains(where: TextLayout.isRTL), !m.truncates || painter.scene.laid(m).map({ $0.shown < 0 }) == true else { return nil }
    let inks = (p.strokes ?? []).filter { $0.visible && $0.opacity > 0 }; guard inks.isEmpty || inks.count == 1 && inks[0].type == 0 && (p.strokeSide ?? 1) == 0 && (p.dash ?? []).isEmpty else { return nil }
    // A line is what stands at the same height. Letters come in the order of the text.
    var lines: [[Glyph]] = []; for g in gs.sorted(by: { ($0.char, $0.position.x) < ($1.char, $1.position.x) }) { if let l = lines.last?.last, abs(l.position.y - g.position.y) < 0.01 { lines[lines.count - 1].append(g) } else { lines.append([g]) } }
    var out: [Int: Saying] = [:], order: [Int] = []; let ids = m.ids, table = p.styleTable ?? [:]
    func id(_ c: Int) -> Int { ids.indices.contains(c) ? ids[c] : 0 }
    for (k, l) in lines.enumerated() { let end = k + 1 < lines.count ? lines[k + 1][0].char : m.chars.count; var i = 0
      while i < l.count { let s = id(l[i].char); var j = i + 1; while j < l.count, id(l[j].char) == s { j += 1 }
        let from = l[i].char, to = j < l.count ? l[j].char : end, look = m.style(s); guard from < to, to <= m.chars.count, look.position == 0 else { return nil }
        var words = Self.cased(m, from..<to, look.textCase); while let c = words.last, j == l.count, c == " " || c.isNewline { words.removeLast() }
        if out[s] == nil { order.append(s); out[s] = Saying(pieces: [], style: look, size: l[i].size, spacing: look.spacing.units == 1 ? look.spacing.value : look.spacing.value / 100 * look.size, paints: (table[s] ?? p.fills ?? []).filter { $0.visible && $0.opacity > 0 }, stroke: inks.first.map { ($0, p.strokeWeight ?? 1) }) }
        if !words.isEmpty { out[s]!.pieces.append((l[i].position, words)) }; i = j } }
    let all = order.compactMap { out[$0] }.filter { !$0.pieces.isEmpty }; return all.allSatisfy { $0.paints.allSatisfy { $0.type < 3 && ($0.blend ?? 0) < 2 } } ? all : nil }
  /// Letters in capitals and the like are written out: not every program knows how to ask for them.
  private static func cased(_ m: TextModel, _ r: Range<Int>, _ how: Int) -> String {
    var out = String.UnicodeScalarView(); for i in r { let c = m.chars[i], t = String(c), first = i == 0 || !(CharacterSet.alphanumerics.contains(m.chars[i - 1]) || m.chars[i - 1] == "'" || m.chars[i - 1] == "\u{2019}")
      out.append(contentsOf: (how == 1 || how == 3 && first ? t.uppercased() : how == 2 ? t.lowercased() : t).unicodeScalars) }; return String(out) }

  /// A stroke inside or outside as a stroke of twice the width of which a mask leaves half. false when it has to be drawn the other way.
  func masked(_ n: Node, _ size: CGSize) -> Bool {
    let p = n.p; guard !spec.simple, let side = p.strokeSide, side == 1 || side == 2, p.sided != true, p.type != "TEXT", p.type != "TEXT_PATH", p.type != "LINE", !(p.rough?.counts ?? false), let s = painter.shape(n), !s.isEmpty, let w = p.strokeWeight, w > 0 else { return false }
    let l = (p.strokes ?? []).filter { $0.visible && $0.opacity > 0 }; guard !l.isEmpty, l.allSatisfy({ $0.type < 3 }) else { return false }
    let look = painter.scene.look(n), z = CGAffineTransform(scaleX: max(size.width, 0.001), y: max(size.height, 0.001))
    for q in l { guard pen.edge(s, painter.rule(n), inside: side == 1, .init(weight: w * 2, cap: look.cap, join: Painter.boxes.contains(p.type ?? "") && p.fillGeo == nil ? 0 : look.join, miter: look.miter, dash: p.dash ?? []), q, q.transform.inverted().concatenating(z)) else { return false } }; return true }
}
struct Edge { var weight: CGFloat, cap: Int, join: Int, miter: CGFloat, dash: [CGFloat] }

extension Pen {
  // Only SVG has these. Everything else draws them another way.
  func say(_ s: Saying, _ size: CGSize) -> Bool { false }
  func edge(_ p: CGPath, _ r: CGPathFillRule, inside: Bool, _ e: Edge, _ g: Paint, _ t: CGAffineTransform) -> Bool { false }
  func around(_ p: CGPath, _ r: CGPathFillRule, _ g: Paint, _ t: CGAffineTransform) -> Bool { false }
  func behind(_ p: CGPath, _ r: CGPathFillRule, _ sigma: CGFloat) -> Bool { false }
}
extension SVGPen {
  /// The color or gradient of a paint as attributes, and what goes into the style beside them. An element has only one style.
  private func ink(_ word: String, _ g: Paint, _ t: CGAffineTransform) -> (attributes: String, css: String?) {
    if g.type == 0 { let a = g.color[3] * g.opacity; return ("\(word)=\"\(hex(g.color))\"" + (a < 0.9995 ? " \(word)-opacity=\"\(num(a))\"" : ""), wide(word, g.color)) }
    return ("\(word)=\"url(#\(shade(g, t)))\"", nil) }
  static func plain(_ s: String) -> String { var s = s.unicodeScalars.filter { $0.value >= 32 && !(0xFFFE...0xFFFF).contains($0.value) }.reduce(into: "") { $0.unicodeScalars.append($1) }; for (a, b) in [("&", "&amp;"), ("<", "&lt;"), (">", "&gt;"), ("\"", "&quot;")] { s = s.replacingOccurrences(of: a, with: b) }; return s }
  func say(_ s: Saying, _ size: CGSize) -> Bool {
    let weight = Specs.weight(s.style.style), slanted = ["italic", "oblique"].contains { s.style.style.lowercased().contains($0) }; var css = "white-space:pre"
    if !s.style.features.isEmpty { css += ";font-feature-settings:" + s.style.features.sorted { $0.key < $1.key }.map { "'\($0.key)' \($0.value)" }.joined(separator: ",") }
    if !s.style.variations.isEmpty { css += ";font-variation-settings:" + s.style.variations.map { a in "'" + String((0..<4).map { Character(Unicode.Scalar(UInt8(a.tag >> (24 - 8 * $0) & 255))) }) + "' \(num(a.value))" }.joined(separator: ",") }
    let lines = s.pieces.map { "<tspan x=\"\(num($0.at.x))\" y=\"\(num($0.at.y))\">\(Self.plain($0.words))</tspan>" }.joined()
    let font = "font-family=\"\(Self.plain(s.style.family))\" font-size=\"\(num(s.size))\" font-weight=\"\(weight)\"" + (slanted ? " font-style=\"italic\"" : "") + " letter-spacing=\"\(num(s.spacing))\"" + ([1: " text-decoration=\"underline\"", 2: " text-decoration=\"line-through\""][s.style.decoration] ?? "")
    let line = s.stroke.map { (ink("stroke", $0.paint, .identity), " stroke-width=\"\(num($0.weight))\"") }, z = CGAffineTransform(scaleX: max(size.width, 0.001), y: max(size.height, 0.001))
    for (k, g) in (s.paints.isEmpty ? [nil] : s.paints.map { Optional($0) }).enumerated() {
      let fill = g.map { ink("fill", $0, $0.transform.inverted().concatenating(z)) }, edge = k >= s.paints.count - 1 ? line : nil
      out.append("<text \(fill?.attributes ?? "fill=\"none\"")" + (edge.map { " " + $0.0.attributes + $0.1 } ?? "") + " xml:space=\"preserve\" style=\"" + [fill?.css, edge?.0.css, css].compactMap { $0 }.joined(separator: ";") + "\" \(font)>\(lines)</text>") }
    return true }
  func edge(_ p: CGPath, _ r: CGPathFillRule, inside: Bool, _ e: Edge, _ g: Paint, _ t: CGAffineTransform) -> Bool {
    let d = data(p), odd = r == .evenOdd ? " fill-rule=\"evenodd\"" : "", i = id(inside ? "inside" : "outside"), b = p.boundingBoxOfPath.insetBy(dx: -e.weight * max(e.miter, 1), dy: -e.weight * max(e.miter, 1)); guard b.width.isFinite, b.height.isFinite else { return false }
    let area = "x=\"\(num(b.minX))\" y=\"\(num(b.minY))\" width=\"\(num(b.width))\" height=\"\(num(b.height))\""
    defs.append("<mask id=\"\(i)\" maskUnits=\"userSpaceOnUse\" \(area)>" + (inside ? "<path d=\"\(d)\"\(odd) fill=\"#fff\"/>" : "<rect \(area) fill=\"#fff\"/><path d=\"\(d)\"\(odd) fill=\"#000\"/>") + "</mask>")
    let q = ink("stroke", g, t); out.append("<path d=\"\(d)\" \(q.attributes)" + (q.css.map { " style=\"\($0)\"" } ?? "") + " stroke-width=\"\(num(e.weight))\"" + ([1: " stroke-linecap=\"round\"", 2: " stroke-linecap=\"square\""][e.cap] ?? "") + ([1: " stroke-linejoin=\"bevel\"", 2: " stroke-linejoin=\"round\""][e.join] ?? (e.miter == 4 ? "" : " stroke-miterlimit=\"\(num(e.miter))\"")) + (e.dash.isEmpty ? "" : " stroke-dasharray=\"\(e.dash.map { num($0) }.joined(separator: " "))\"") + " mask=\"url(#\(i))\"/>"); return true }
}
