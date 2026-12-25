import Foundation
import CoreGraphics

/// The canvas as outlines only: where every layer is, also those that are covered or have nothing to see.
/// What a page shows while it is drawn as outlines.
public struct Wires: OptionSet, Hashable, Sendable {
  public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }
  /// Outlines at all, layers that are hidden too, and the box around every layer.
  public static let on = Wires(rawValue: 1), hidden = Wires(rawValue: 2), boxes = Wires(rawValue: 4)
}

extension Painter {
  /// Draws one layer and what is in it as thin lines. Follows `draw`, but nothing is filled and no picture is read.
  func wire(_ n: Node, _ c: CGContext) {
    let p = n.p, page = p.type == "CANVAS", size = p.size ?? .zero, t = p.transform ?? .identity, m = c.ctm, px = sqrt(abs((m.a * m.d - m.b * m.c) * (t.a * t.d - t.b * t.c)))
    let side = max(size.width, size.height) * px
    if !page { if side < 2 || px <= 0 || !c.boundingBoxOfClipPath.intersects(reach(n).applying(t).insetBy(dx: -2 / px, dy: -2 / px)) { return } }
    c.saveGState(); defer { c.restoreGState() }; c.concatenate(t); drawn += 1; job.trail.append(n); defer { job.trail.removeLast() }
    if page { let g = (job.ground?.components ?? [1, 1, 1]).prefix(3).map(Double.init), dark = g.count == 3 && Contrast.light(g) < 0.3
      let ink = dark ? color([0.86, 0.88, 0.87, 0.75]) : color([0.13, 0.16, 0.15, 0.7]); c.setStrokeColor(ink); c.setFillColor(ink) }
    else { c.setLineWidth(1 / px); if !n.isGroup { outline(n, c, px) }
      if job.wires.contains(.boxes), n.isGroup || !["FRAME", "SYMBOL", "INSTANCE", "SECTION", "ROUNDED_RECTANGLE", "RECTANGLE"].contains(p.type ?? "") { c.stroke(CGRect(origin: .zero, size: size)) } }
    guard n.hasChildren, p.type != "BOOLEAN_OPERATION", page || side >= Self.smallest else { return }
    if n.clips, let s = shape(n) { c.addPath(s); c.clip(using: rule(n)) }
    for k in kids(n) { draw(k, c); if job.cancelled { return } }
  }
  /// How far a layer and what is in it goes. With hidden layers shown they count too.
  private func reach(_ n: Node) -> CGRect {
    guard job.wires.contains(.hidden), !n.clips, n.hasChildren else { return n.extent }
    return kids(n).reduce(n.extent) { $0.union(reach($1).applying($1.p.transform ?? .identity)) } }
  private func outline(_ n: Node, _ c: CGContext, _ px: CGFloat) {
    if n.p.type == "TEXT", let gs = n.p.glyphs, let big = gs.map(\.size).max() {
      // Letters too small to read are one line of their height.
      if big * px < 4 { c.stroke(CGRect(origin: .zero, size: n.p.size ?? .zero)); return }
      let l = letters(n); if l.isEmpty { c.stroke(CGRect(origin: .zero, size: n.p.size ?? .zero)); return }
      c.addPath(l); if big * px < 22 { c.fillPath() } else { c.strokePath() }; return }
    if let g = fillGeometry(n) { for q in g { if let s = lean(q, n, c) { c.addPath(s) } }; if !c.isPathEmpty { c.strokePath(); return } }
    if Self.boxes.contains(n.p.type ?? "") { c.addPath(box(n)); c.strokePath(); return }
    // Lines and open shapes are only their stroke.
    if let g = n.p.strokeGeo, !g.isEmpty { for q in g { if let s = lean(q, n, c) { c.addPath(s) } }; c.strokePath(); return }
    c.stroke(CGRect(origin: .zero, size: n.p.size ?? .zero))
  }
}
