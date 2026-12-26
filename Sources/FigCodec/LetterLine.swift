import Foundation
import CoreGraphics

/// Strokes on text. The line goes around every letter by itself, as in Figma: https://help.figma.com/hc/en-us/articles/360039956434
/// A file can hold the finished outline of it. Where it doesn't, which is so for every text that was changed here, the line is made from the letters.
extension Node {
  /// Made of letters, along lines or along a path.
  public var isWords: Bool { p.type == "TEXT" || p.type == "TEXT_PATH" }
  /// Text that runs along a line. It is shown as it is stored: how its letters find their places when the words, the font or the line change isn't known yet.
  public var isPathText: Bool { p.type == "TEXT_PATH" }
  /// Where the line around this layer lies: 0 on the edge, 1 inside, 2 outside. Text has it outside when nothing is said, everything else inside.
  public var strokeSpot: Int { Int(p.strokeSide ?? (isWords ? 2 : 1)) }
}

/// The line around the letters of one text, in the layer's own coordinates. Inside and outside lines are twice as thick as they show and still have to be cut.
struct LetterLine {
  let side: Int, line: CGPath, letters: CGPath
  /// The letters again, shared out so that no two in the same part touch each other. Each part can be left out of a drawing by itself.
  let parts: [CGPath]
}

/// Lines that were made already. A text is drawn many times before it changes.
final class LetterLines: @unchecked Sendable {
  struct Key: Equatable { let stamp: Int, weight: CGFloat, side: Int, join: UInt8, cap: UInt8, miter: CGFloat, dash: [CGFloat], count: Int, first: CGPoint, last: CGPoint, size: CGFloat, rough: Rough? }
  private let door = NSLock(); private var known: [UInt64: (Key, LetterLine)] = [:]
  func line(_ id: UInt64, _ k: Key, _ make: () -> LetterLine) -> LetterLine {
    door.lock(); if let v = known[id], v.0 == k { door.unlock(); return v.1 }; door.unlock(); let v = make()
    door.lock(); if known.count > 300 { known = [:] }; known[id] = (k, v); door.unlock(); return v }
}

extension Scene {
  /// The line around a text, or nil if it has none or the file holds its outline.
  func letterLine(_ n: Node) -> LetterLine? {
    let p = n.p; guard let l = p.strokes, !l.isEmpty, n.isWords, p.strokeGeo?.isEmpty ?? true, l.contains(where: { $0.visible && $0.opacity > 0 }), let g = p.glyphs, let a = g.first, let b = g.last else { return nil }
    let w = p.strokeWeight ?? 1; guard w > 0 else { return nil }
    let k = LetterLines.Key(stamp: n.stamp, weight: w, side: n.strokeSpot, join: p.strokeJoin ?? 0, cap: p.strokeCap ?? 0, miter: p.miter ?? 4, dash: p.isDashed ? p.dash ?? [] : [], count: g.count, first: a.position, last: b.position, size: a.size, rough: p.rough)
    return letterLines.line(n.serial, k) { outlined(p, k) } }

  private func outlined(_ p: Props, _ k: LetterLines.Key) -> LetterLine {
    struct Shape: Hashable { let blob: Int, size: CGFloat }
    let wide = k.side == 0 ? k.weight : k.weight * 2, cap: CGLineCap = k.cap == 1 ? .round : k.cap == 2 ? .square : .butt, join: CGLineJoin = k.join == 2 ? .round : k.join == 1 ? .bevel : .miter, dash = k.dash.count % 2 == 1 ? k.dash + k.dash : k.dash
    func around(_ s: CGPath) -> CGPath {
      let box = s.boundingBoxOfPath, some = !dash.isEmpty && (box.width + box.height) * 8 / dash.reduce(0, +) < 50_000, cut: (CGPath) -> CGPath = { some ? Network.dashed($0, dash) : $0 }
      if let r = k.rough, r.counts, !k.rough!.centred { return r.outline(s, wide, unit: k.weight, cap: cap, join: join, miter: k.miter, dashed: cut) }
      return cut(s).copy(strokingWithWidth: wide, lineCap: cap, lineJoin: join, miterLimit: k.miter) }
    let line = CGMutablePath(), letters = CGMutablePath(); var made: [Shape: (CGPath, CGPath)] = [:], parts: [(CGMutablePath, [CGRect])] = []
    func put(_ s: CGPath, _ l: CGPath, _ t: CGAffineTransform) {
      line.addPath(l, transform: t); letters.addPath(s, transform: t); let b = s.boundingBoxOfPath.applying(t)
      let i = parts.firstIndex { !$0.1.reversed().contains { $0.intersects(b) } } ?? parts.count; if i == parts.count { parts.append((CGMutablePath(), [])) }
      parts[i].0.addPath(s, transform: t); parts[i].1.append(b) }
    for g in p.glyphs ?? [] where g.emoji.isEmpty {
      let id = Shape(blob: g.blob, size: g.size)
      // Letters of some fonts are drawn from pieces that lie over each other. The line goes around the whole.
      if made[id] == nil, let s = outline(g.blob) { var t = CGAffineTransform(scaleX: g.size, y: -g.size); let one = (s.copy(using: &t) ?? s).normalized(using: .winding); made[id] = (one, one.isEmpty ? one : around(one)) }
      guard let (s, l) = made[id], !s.isEmpty else { continue }; put(s, l, CGAffineTransform(translationX: g.position.x, y: g.position.y).rotated(by: g.rotation)) }
    for d in p.decorations ?? [] { for r in d.rects where r.width > 0 && r.height > 0 { let s = CGPath(rect: r, transform: nil); put(s, around(s), .identity) } }
    return LetterLine(side: k.side, line: line, letters: letters, parts: parts.map(\.0)) }
  /// The line around a text as an area, cut to the side it is on.
  func lettered(_ n: Node) -> CGPath? {
    guard let l = letterLine(n), !l.line.isEmpty else { return nil }
    return l.side == 0 ? l.line.normalized(using: .winding) : l.side == 1 ? l.line.intersection(l.letters, using: .winding) : l.line.subtracting(l.letters, using: .winding) }
}

extension Painter {
  /// Whether the letters hide everything under them. An outside line can then be painted first and needs no cutting, which leaves no seam between the two.
  func hides(_ n: Node) -> Bool { (n.p.fills ?? []).contains(where: \.solid) && (n.p.styleTable ?? [:]).values.allSatisfy { $0.contains(where: \.solid) } && n.p.blend ?? 0 <= 1 && !(n.p.effects ?? []).contains { $0.visible && $0.type > 2 } }
  /// A text with the line around its letters.
  func words(_ n: Node, _ c: CGContext, _ size: CGSize, _ between: () -> Void = {}) {
    let l = scene.letterLine(n), ink = n.p.strokes ?? [], under = l.map { $0.side == 2 && hides(n) } ?? false, m = c.ctm
    // Letters that are drawn as bars have a line only while it can still be seen.
    let shown = l != nil && (n.p.strokeWeight ?? 1) * sqrt(abs(m.a * m.d - m.b * m.c)) > 0.05
    if let l, under, shown { fill(c, l.line, false, ink, size) }
    text(n, c, size); between()
    if let l, !under, shown { c.saveGState(); let open = plain; around(l, c); fill(c, l.line, false, ink, size); plain = open; c.restoreGState() } }
  /// Leaves only the side of the letters where their line belongs.
  private func around(_ l: LetterLine, _ c: CGContext) {
    if l.side == 1 { clip(c, l.letters, .winding) }; guard l.side == 2 else { return }
    for q in l.parts { clip(c, Self.outside(q, l.line), .evenOdd) } }
  /// Everything around a shape, for as far as a line reaches.
  static func outside(_ q: CGPath, _ line: CGPath) -> CGPath { let m = CGMutablePath(); m.addRect(line.boundingBox.union(q.boundingBox).insetBy(dx: -8, dy: -8)); m.addPath(q); return m }
}
extension Scene { public func letterLineForTests(_ n: Node) -> Int { letterLine(n)?.parts.count ?? 0 } }
