import Foundation
import CoreText

/// How the line under letters looks, beyond being there.
public struct Underline: Equatable {
  /// 0 solid, 1 dotted, 2 wavy.
  public var kind = 0
  /// How thick, and how far below its usual place: in pixels (1) or in per cent of the font size (2). nil is what the font says.
  public var thickness: TextStyle.Measure?, offset: TextStyle.Measure?
  /// Leaves gaps where a letter crosses it.
  public var skips = false
  /// Red, green, blue and opacity. nil is the color of the letters.
  public var color: [CGFloat]?
  public init() {}
  public var isPlain: Bool { kind == 0 && thickness == nil && offset == nil && color == nil }

  static func length(_ m: TextStyle.Measure, _ size: CGFloat) -> CGFloat { m.units == 2 ? m.value / 100 * size : m.value }
  /// Where the line begins below the baseline, and its thickness, from what the font says about both.
  func place(_ font: (y: CGFloat, height: CGFloat), _ size: CGFloat) -> (y: CGFloat, height: CGFloat) {
    (font.y + (offset.map { Self.length($0, size) } ?? 0), max(thickness.map { Self.length($0, size) } ?? font.height, 0)) }

  /// Dots or waves along flat areas.
  static func path(_ rects: [CGRect], _ kind: Int) -> CGPath {
    let out = CGMutablePath()
    for r in rects where r.width > 0 && r.height > 0 { let h = r.height
      if kind == 1 { let n = max(Int(((r.width - h) / (h * 2)).rounded()) + 1, 1), step = n > 1 ? (r.width - h) / CGFloat(n - 1) : 0; for k in 0..<min(n, 20_000) { out.addEllipse(in: CGRect(x: r.minX + CGFloat(k) * step, y: r.minY, width: h, height: h)) } }
      else {
        // Whole waves from one end to the other, each about six times as long as the line is thick.
        let n = max(Int((r.width / (h * 6)).rounded()), 1), long = r.width / CGFloat(n), high = h * 1.5, y = r.midY, w = CGMutablePath(); w.move(to: CGPoint(x: r.minX, y: y))
        for k in 0..<min(n, 20_000) { let x = r.minX + CGFloat(k) * long; w.addCurve(to: CGPoint(x: x + long, y: y), control1: CGPoint(x: x + long / 2, y: y - high * 2), control2: CGPoint(x: x + long / 2, y: y + high * 2)) }
        out.addPath(w.copy(strokingWithWidth: h, lineCap: .butt, lineJoin: .round, miterLimit: 4)) } }
    return out }
}

/// The lines of one paragraph, broken in another way than "as many words as fit".
struct LineBreaks {
  /// A word with the space behind it: how wide it is with that space, and without.
  struct Part { let range: Range<Int>, all: CGFloat, ink: CGFloat }
  let parts: [Part], wide: CGFloat, indent: CGFloat
  /// As many words as fit on every line. nil when a word is wider than a line.
  private func greedy(_ w: CGFloat) -> [Range<Int>]? {
    var out: [Range<Int>] = [], a = 0, x = indent
    for (i, p) in parts.enumerated() { if x + p.ink > w + 0.02 { guard i > a else { return nil }; out.append(a..<i); a = i; x = 0; if p.ink > w + 0.02 { return nil } }; x += p.all }
    out.append(a..<parts.count); return out }
  private func ranges(_ l: [Range<Int>]) -> [Range<Int>] { l.map { parts[$0.lowerBound].range.lowerBound..<parts[$0.upperBound - 1].range.upperBound } }
  func set(_ usual: [Range<Int>], _ style: Int) -> [Range<Int>] {
    guard let now = greedy(wide), now.count == usual.count else { return usual }
    if style == 1 {
      // The narrowest box that still gives the same number of lines.
      var lo = max(parts.map(\.ink).max() ?? 0, 0), hi = wide, best = now; if let l = greedy(lo), l.count == now.count { return ranges(l) }
      while hi - lo > 0.5 { let mid = (lo + hi) / 2; if let l = greedy(mid), l.count <= now.count { best = l; hi = mid } else { lo = mid } }
      return ranges(best) }
    // Only a single word on the last line makes the last four lines change. They stay as full as they can.
    guard let last = now.last, last.count == 1 else { return usual }; let k = min(now.count, 4), from = now[now.count - k].lowerBound, n = parts.count, first = now.count == k
    func room(_ a: Int, _ b: Int, _ line: Int) -> CGFloat? { var x: CGFloat = first && line == 0 ? indent : 0; for i in a..<(b - 1) { x += parts[i].all }; x += parts[b - 1].ink; return x <= wide + 0.02 ? wide - x : nil }
    // cost[j]: the least empty room, squared, with the lines so far ending before word j.
    var cost: [Int: CGFloat] = [from: 0], back: [[Int: Int]] = []
    for line in 0..<(k - 1) { var next: [Int: CGFloat] = [:], way: [Int: Int] = [:]
      for (a, c) in cost { var b = a + 1; while b <= n - 2, let r = room(a, b, line) { let v = c + r * r; if v < next[b] ?? .infinity { next[b] = v; way[b] = a }; b += 1 } }
      cost = next; back.append(way) }
    guard let end = cost.filter({ room($0.key, n, k - 1) != nil }).min(by: { $0.value < $1.value })?.key else { return usual }
    var cuts = [n, end], at = end; for way in back.reversed() { at = way[at]!; cuts.append(at) }; cuts.reverse()
    return ranges(Array(now[..<(now.count - k)]) + zip(cuts, cuts.dropFirst()).map { $0..<$1 }) }
}

extension TextLayout {
  /// Where letters cross a flat area of the text, from left to right.
  func inked(_ band: CGRect) -> [ClosedRange<CGFloat>] {
    struct Key: Hashable { let font: ObjectIdentifier, glyph: CGGlyph, size, y: CGFloat }; var seen: [Key: [ClosedRange<CGFloat>]] = [:], out: [ClosedRange<CGFloat>] = []
    for g in marks { guard let s = g.shape, g.emoji.isEmpty, abs(g.at.y - band.midY) < g.size * 3, g.at.x < band.maxX + g.size, g.at.x + g.advance * g.size > band.minX - g.size else { continue }
      let key = Key(font: ObjectIdentifier(s.font), glyph: s.glyph, size: g.size, y: g.at.y)
      if seen[key] == nil { seen[key] = Self.crossed(s, g.size, band.minY - g.at.y, band.height) }
      for q in seen[key]! { let a = q.lowerBound + g.at.x, b = q.upperBound + g.at.x; if b > band.minX, a < band.maxX { out.append(a...b) } } }
    return out.sorted { $0.lowerBound < $1.lowerBound }
  }
  private static func crossed(_ s: Shape, _ size: CGFloat, _ y: CGFloat, _ height: CGFloat) -> [ClosedRange<CGFloat>] {
    let k = size / CTFontGetSize(s.font); var t = CGAffineTransform(a: k, b: 0, c: 0, d: -k, tx: 0, ty: 0); guard let p = CTFontCreatePathForGlyph(s.font, s.glyph, &t) else { return [] }
    let b = p.boundingBoxOfPath; guard b.maxY > y, b.minY < y + height else { return [] }
    let q = p.intersection(CGPath(rect: CGRect(x: b.minX - 1, y: y, width: b.width + 2, height: height), transform: nil), using: .winding)
    return q.isEmpty ? [] : q.componentsSeparated(using: .winding).map(\.boundingBoxOfPath).filter { $0.width > 0 }.map { $0.minX...$0.maxX } }
  /// The parts of a line that stay when it keeps clear of the letters, by its own thickness. The letters count as standing on the whole pixel the line is measured from: files made by Figma have the same gaps to a few hundredths of a pixel.
  func gaps(_ r: CGRect, _ l: Line) -> [CGRect] {
    guard r.height > 0, r.width > 0 else { return [r] }; var out: [CGRect] = [], x = r.minX; let clear = r.height
    for q in inked(r.offsetBy(dx: 0, dy: l.baseline - l.baseline.rounded())) { let a = q.lowerBound - clear, b = q.upperBound + clear; if a > x { out.append(CGRect(x: x, y: r.minY, width: a - x, height: r.height)) }; x = max(x, b) }
    if x < r.maxX { out.append(CGRect(x: x, y: r.minY, width: r.maxX - x, height: r.height)) }; return out }
}

extension Scene {
  /// Changes to the line under letters. They are the text's own: a shared text style knows nothing of them, and stays.
  func underline(_ m: inout TextModel, _ r: Range<Int>?, _ c: TextChange) throws -> Bool {
    func measure(_ v: TextStyle.Measure?) -> Data? { v.map { encoded($0.value) + encoded($0.units) } }
    let field: String, bytes: Data?, set: (inout Underline) -> Void, get: (Underline) -> TextChange
    switch c {
    case .lineKind(let v): field = "textDecorationStyle"; bytes = encoded(v); set = { $0.kind = v }; get = { .lineKind($0.kind) }
    case .lineThickness(let v): field = "textDecorationThickness"; bytes = measure(v); set = { $0.thickness = v }; get = { .lineThickness($0.thickness) }
    case .lineOffset(let v): field = "textUnderlineOffset"; bytes = measure(v); set = { $0.offset = v }; get = { .lineOffset($0.offset) }
    case .lineSkips(let v): field = "textDecorationSkipInk"; bytes = Data([v ? 1 : 0]); set = { $0.skips = v }; get = { .lineSkips($0.skips) }
    case .lineColor(let v): field = "textDecorationFillPaints"; bytes = try v.map { encoded(list: [try lineInk($0)]) }; set = { $0.color = v.map { $0 + ($0.count < 4 ? [1] : []) } }; get = { .lineColor($0.color) }
    default: return false }
    guard (try? fieldID("NodeChange", field)) != nil else { throw Refusal(message: "This file is too old for these underline settings") }
    guard let r, !r.isEmpty, r != 0..<m.chars.count else {
      set(&m.base.under); m.layer[field] = .some(bytes)
      for (k, d) in m.raw { if var s = m.styles[k] { set(&s.under); m.styles[k] = s }; if try fields("NodeChange", d)[field] != nil { m.raw[k] = try rewrite("NodeChange", d, [field: nil as Data?]) } }
      return true }
    // The format has no word for "what the font says" on top of a text that says something else. So the text lets go of its value, and the other letters get it as their own.
    if bytes == nil, try merged(field, m) { let old = m.base.under, was = get(old)
      for q in [0..<r.lowerBound, r.upperBound..<m.chars.count] where !q.isEmpty { try hold(&m, q, was, field) }
      set(&m.base.under); m.layer[field] = .some(nil) }
    try cover(&m, r) { _, s, _ in set(&s.under); return [field: bytes] }; return true
  }
  /// True when the whole text has a value for a field, as it was read or as it was changed since.
  private func merged(_ field: String, _ m: TextModel) throws -> Bool {
    switch field { case "textDecorationThickness": return m.base.under.thickness != nil; case "textUnderlineOffset": return m.base.under.offset != nil; case "textDecorationFillPaints": return m.base.under.color != nil; default: return false } }
  /// Letters without a value of their own get the one the whole text had.
  private func hold(_ m: inout TextModel, _ r: Range<Int>, _ c: TextChange, _ field: String) throws {
    var a = r.lowerBound
    while a < r.upperBound { let id = m.ids[a]; var b = a; while b < r.upperBound, m.ids[b] == id { b += 1 }
      if try m.raw[id].map({ try fields("NodeChange", $0)[field] == nil }) ?? true { _ = try underline(&m, a..<b, c) }; a = b } }

  /// Turns paragraphs the other way, or lets their letters decide again.
  func turn(_ m: inout TextModel, _ r: Range<Int>?, _ v: Int) { for i in m.paragraphs(r) where m.paras[i].side != v { m.paras[i].side = v; m.paras[i].raw = nil } }
}

extension TextModel {
  /// Which way the paragraphs of a stretch run: 1 left to right, 2 right to left, nil for both.
  public func side(_ r: Range<Int>?) -> Int? {
    let l = paragraphs(r); var at = 0, seen = Set<Int>(); for (i, p) in chars.split(separator: "\n", omittingEmptySubsequences: false).enumerated() { if l.contains(i) { let s = para(i).side; if s > 0 || !p.isEmpty { seen.insert(s > 0 ? s : TextLayout.rightToLeft(String(String.UnicodeScalarView(p))) ? 2 : 1) } }; at += 1 }
    return seen.count > 1 ? nil : seen.first ?? 1 }
  /// Any letter that is read from right to left.
  public var hasRTL: Bool { chars.contains { $0.properties.isAlphabetic && TextLayout.isRTL($0) } }
}

extension Props {
  /// How the line of one stretch is drawn. A line through letters is always plain.
  func ruled(_ id: Int) -> (kind: Int, paints: [Paint]?) {
    guard var l = self.lineLook ?? self.lineLooks?[id] else { return (0, nil) }; if let o = self.lineLooks?[id] { l.merge(o) }
    return l.line == 2 ? (0, nil) : (min(l.kind ?? 0, 2), l.paints?.isEmpty == false ? l.paints : nil) }
}
