import Foundation
import CoreGraphics

/// Outlines worked out here when the file holds none, which is the case for boxes that were edited in Tern.
extension Painter {
  func box(_ n: Node) -> CGPath {
    let s = n.p.size ?? .zero
    if n.p.type == "ELLIPSE" { return Self.oval(s, n.p.arc ?? []) }
    return Self.box(CGRect(origin: .zero, size: s), n.p.radii ?? [0, 0, 0, 0], CGFloat(n.p.smoothing ?? 0))
  }
  static func oval(_ s: CGSize, _ arc: [CGFloat]) -> CGPath {
    guard arc.count == 3 else { return CGPath(ellipseIn: CGRect(origin: .zero, size: s), transform: nil) }
    let p = CGMutablePath(), t = CGAffineTransform(a: s.width / 2, b: 0, c: 0, d: s.height / 2, tx: s.width / 2, ty: s.height / 2), turn = arc[1] - arc[0], full = abs(abs(turn) - 2 * .pi) < 1e-4
    p.addRelativeArc(center: .zero, radius: 1, startAngle: arc[0], delta: turn, transform: t)
    if full { p.closeSubpath(); p.move(to: CGPoint(x: arc[2] * cos(arc[1]), y: arc[2] * sin(arc[1])), transform: t) }
    if arc[2] > 0 { p.addRelativeArc(center: .zero, radius: arc[2], startAngle: arc[1], delta: -turn, transform: t) } else { p.addLine(to: .zero, transform: t) }
    p.closeSubpath(); return p
  }
  /// A box with its own radius per corner (clockwise from top left). `smooth` eases each corner into its sides.
  static func box(_ f: CGRect, _ radii: [CGFloat], _ smooth: CGFloat = 0) -> CGPath {
    let m = min(f.width, f.height) / 2, r = radii.map { min(max($0, 0), m) }, p = CGMutablePath()
    if r.allSatisfy({ $0 == 0 }) { p.addRect(f); return p }
    // Each corner is drawn as if it were the top right one, then turned into place.
    for (i, k) in [1, 2, 3, 0].enumerated() {
      let at = [CGPoint(x: f.maxX, y: f.minY), CGPoint(x: f.maxX, y: f.maxY), CGPoint(x: f.minX, y: f.maxY), CGPoint(x: f.minX, y: f.minY)][i]
      let t = CGAffineTransform(translationX: at.x, y: at.y).rotated(by: CGFloat(i) * .pi / 2), r = r[k]
      func go(_ q: CGPoint) { if p.isEmpty { p.move(to: q, transform: t) } else { p.addLine(to: q, transform: t) } }
      if r == 0 { go(.zero); continue }
      let z = min(max(smooth, 0), max(m / r - 1, 0)), reach = min((1 + z) * r, m)
      let turn = .pi / 2 * (1 - z), chord = sin(turn / 2) * r * 2.squareRoot(), lean = .pi / 4 * z
      let c = r * tan((.pi / 2 - turn) / 4) * cos(lean), d = c * tan(lean), b = (reach - chord - c - d) / 3, a = 2 * b
      let s = CGPoint(x: -reach, y: 0), p3 = CGPoint(x: s.x + a + b + c, y: d), p4 = CGPoint(x: p3.x + chord, y: d + chord), h = 4 / 3 * tan(turn / 4) * r
      go(s)
      if z > 0 { p.addCurve(to: p3, control1: CGPoint(x: s.x + a, y: 0), control2: CGPoint(x: s.x + a + b, y: 0), transform: t) }
      p.addCurve(to: p4, control1: CGPoint(x: p3.x + h * cos(lean), y: p3.y + h * sin(lean)), control2: CGPoint(x: p4.x - h * sin(lean), y: p4.y - h * cos(lean)), transform: t)
      if z > 0 { p.addCurve(to: CGPoint(x: 0, y: reach), control1: CGPoint(x: 0, y: reach - a - b), control2: CGPoint(x: 0, y: reach - a), transform: t) }
    }
    p.closeSubpath(); return p
  }
  /// The outline a layer's fill covers. Boxes that gained a fill inside an instance carry an empty outline, so those are worked out too.
  func shape(_ n: Node) -> CGPath? {
    guard let g = fillGeometry(n) else { return Self.boxes.contains(n.p.type ?? "") ? box(n) : nil }
    if g.count == 1 { return path(n, g[0]) }
    let m = CGMutablePath(); for q in g { if let p = path(n, q) { m.addPath(p) } }; return m
  }
  public func outlineBox(_ n: Node) -> CGRect? { shape(n)?.boundingBoxOfPath }
  func fillGeometry(_ n: Node) -> [PathRef]? { guard let g = n.p.fillGeo, !g.isEmpty else { return nil }; return g }
  func rule(_ n: Node) -> CGPathFillRule { n.p.fillGeo?.contains(where: \.evenOdd) == true ? .evenOdd : .winding }

  /// Border of a box without a stored outline.
  func border(_ n: Node) -> (path: CGPath, inside: Bool, outside: Bool)? {
    let p = n.p, b = box(n), align = p.strokeSide ?? 1, f = CGRect(origin: .zero, size: p.size ?? .zero)
    if p.sided == true, let s = p.sides, p.type != "ELLIPSE" {
      let w = s.map { $0.isNaN ? 0 : max($0, 0) }; guard w.contains(where: { $0 > 0 }) else { return nil }
      if let l = Self.dashedSides(p) { return (l, align == 1, align == 2) }
      func grown(_ k: CGFloat) -> CGPath {   // positive grows, negative shrinks
        let q = CGRect(x: f.minX - w[3] * k, y: f.minY - w[0] * k, width: max(f.width + (w[1] + w[3]) * k, 0), height: max(f.height + (w[0] + w[2]) * k, 0))
        let r = p.radii ?? [0, 0, 0, 0], near = [max(w[0], w[3]), max(w[0], w[1]), max(w[2], w[1]), max(w[2], w[3])]
        return Self.box(q, (0..<4).map { r[$0] > 0 ? max(r[$0] + near[$0] * k, 0) : 0 }, CGFloat(p.smoothing ?? 0)) }
      let out = CGMutablePath(); out.addPath(align == 1 ? b : grown(align == 2 ? 1 : 0.5)); out.addPath(align == 2 ? b : grown(align == 1 ? -1 : -0.5))
      return (out, false, false)
    }
    guard let w = p.strokeWeight, w > 0 else { return nil }
    let cap: CGLineCap = p.strokeCap == 1 ? .round : p.strokeCap == 2 ? .square : .butt, join: CGLineJoin = p.strokeJoin == 2 ? .round : p.strokeJoin == 1 ? .bevel : .miter
    var line = b; if let d = p.dash, d.contains(where: { $0 > 0 }), b.reach / d.reduce(0, +) < 50_000 { line = Network.dashed(b, d.count % 2 == 1 ? d + d : d) }
    if let r = p.rough, r.counts { let d = (p.dash ?? []).contains { $0 > 0 } ? p.dash! : []
      return (r.outline(b, align == 0 ? w : w * 2, unit: w, cap: cap, join: join, miter: p.miter ?? 4) { d.isEmpty ? $0 : Network.dashed($0, d.count % 2 == 1 ? d + d : d) }, align == 1, align == 2) }
    return (line.copy(strokingWithWidth: align == 0 ? w : w * 2, lineCap: cap, lineJoin: join, miterLimit: p.miter ?? 4), align == 1, align == 2)
  }
  /// Borders on single sides of a box with square corners, when they are dashed: each side is a line of its own. nil for all others.
  static func dashedSides(_ p: Props) -> CGPath? {
    guard p.isDashed, p.sided == true, let s = p.sides, s.count == 4, p.type != "ELLIPSE", !(p.radii ?? []).contains(where: { $0 > 0 }), let d = p.dash, let z = p.size else { return nil }
    let out = CGMutablePath(), k: CGFloat = p.strokeSide ?? 1 == 0 ? 1 : 2, on = d.count % 2 == 1 ? d + d : d, q = [CGPoint.zero, CGPoint(x: z.width, y: 0), CGPoint(x: z.width, y: z.height), CGPoint(x: 0, y: z.height)]
    for i in 0..<4 where s[i] > 0 && max(z.width, z.height) / on.reduce(0, +) < 50_000 { let l = CGMutablePath(); l.move(to: q[i]); l.addLine(to: q[(i + 1) % 4]); out.addPath(Network.dashed(l, on).copy(strokingWithWidth: s[i] * k, lineCap: p.dashCap == 1 ? .round : p.dashCap == 2 ? .square : .butt, lineJoin: .miter, miterLimit: 4)) }
    return out }
  func drawBorder(_ n: Node, _ c: CGContext) {
    guard !(n.p.strokes ?? []).isEmpty, let b = border(n) else { return }
    c.saveGState(); defer { c.restoreGState() }
    let open = plain; defer { plain = open }; if b.inside { clip(c, box(n), .winding) }
    if b.outside { let m = CGMutablePath(); m.addRect(b.path.boundingBox.insetBy(dx: -8, dy: -8)); m.addPath(box(n)); clip(c, m, .evenOdd) }
    fill(c, b.path, n.p.sided == true && n.p.type != "ELLIPSE" && (!n.p.isDashed || Self.dashedSides(n.p) == nil), n.p.strokes ?? [], n.p.size ?? .zero)
  }
}

private extension CGPath {
  /// About how long the line is. A pattern far finer than the line is long would make millions of dashes, and looks solid anyway.
  var reach: CGFloat {
    var sum: CGFloat = 0, at = CGPoint.zero, from = CGPoint.zero
    applyWithBlock { e in let n = e.pointee.type == .addCurveToPoint ? 3 : e.pointee.type == .addQuadCurveToPoint ? 2 : e.pointee.type == .closeSubpath ? 0 : 1
      if e.pointee.type == .moveToPoint { at = e.pointee.points[0]; from = at } else if n == 0 { sum += hypot(from.x - at.x, from.y - at.y); at = from } else { for k in 0..<n { let q = e.pointee.points[k]; sum += hypot(q.x - at.x, q.y - at.y); at = q } } }
    return sum }
}
