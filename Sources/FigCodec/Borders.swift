import Foundation
import CoreGraphics

/// The format stores the outline of an inside or outside border at twice its thickness, half to each side of the edge.
/// Only the half on the right side may show.
extension Painter {
  /// The part of the layer's surroundings its stored border may cover. Nothing for centred borders.
  func borderSide(_ n: Node) -> (path: CGPath, rule: CGPathFillRule)? {
    guard let a = n.p.strokeSide, a == 1 || a == 2 else { return nil }
    var edge = shape(n), way = rule(n)
    if n.p.type == "TEXT" || n.p.type == "TEXT_PATH" { let m = CGMutablePath(); for s in runs(n).values { m.addPath(s) }; edge = m; way = .winding }
    guard let edge, !edge.isEmpty else { return nil }
    if a == 1 { return (edge, way) }
    let all = edge.boundingBoxOfPath.insetBy(dx: -100_000, dy: -100_000), m = CGMutablePath(); m.addRect(all)
    m.addPath(way == .evenOdd || Self.boxes.contains(n.p.type ?? "") ? edge : edge.normalized(using: .winding)); return (m, .evenOdd)
  }
  func storedBorder(_ n: Node, _ c: CGContext) {
    guard let g = scene.lineGeo(n), !g.isEmpty, let l = n.p.strokes, l.contains(where: { $0.visible && $0.opacity > 0 }) else { return }
    c.saveGState(); defer { c.restoreGState() }
    let open = plain; defer { plain = open }; if let s = borderSide(n) { clip(c, s.path, s.rule) }
    for q in g { if let s = lean(q, n, c) { fill(c, s, q.evenOdd, l, n.p.size ?? .zero) } }
  }
  /// The same as an outline, for the shadow it casts.
  func borderShape(_ n: Node, _ s: CGPath) -> CGPath { borderSide(n).map { s.intersection($0.path, using: $0.rule) } ?? s }
}
