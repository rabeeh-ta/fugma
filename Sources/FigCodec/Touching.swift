import Foundation
import CoreGraphics
import simd

extension Node {
  /// Whether a press at a place in the layer's own coordinates picks it: anywhere in its box. `near` is how far beside it a press still counts for what has no width or no height, like a line.
  /// The letters of a text on a path stand on the line, mostly outside the box of that line, and count as well.
  public func takes(_ q: CGPoint, near: CGFloat) -> Bool {
    let z = p.size ?? .zero, line = p.type == "LINE", solid = !line && (hasChildren || Self.holding.contains(p.type ?? "")), x = line || !solid && z.width < 0.01 ? near : 0, y = line || !solid && z.height < 0.01 ? near : 0
    if CGRect(origin: .zero, size: z).insetBy(dx: -x, dy: -y).contains(q) { return true }
    return isPathText && (p.glyphs ?? []).contains { g in let c = cos(g.rotation), s = sin(g.rotation), d = CGPoint(x: q.x - g.position.x, y: q.y - g.position.y); return CGRect(x: -0.1, y: -0.8, width: 0.9, height: 1.1).contains(CGPoint(x: (d.x * c + d.y * s) / max(g.size, 0.01), y: (d.y * c - d.x * s) / max(g.size, 0.01))) } }
  private static let holding: Set<String> = ["FRAME", "SYMBOL", "INSTANCE", "SECTION", "CANVAS"]
}
extension Scene {
  /// Whether a layer shows something at a place in its own coordinates, or has its outline within `reach` of it.
  public func touches(_ n: Node, at p: CGPoint, within reach: CGFloat) -> Bool {
    let q = n.p, z = q.size ?? .zero; guard CGRect(origin: .zero, size: z).insetBy(dx: -reach - (q.strokeWeight ?? 0), dy: -reach - (q.strokeWeight ?? 0)).contains(p) else { return false }
    if (q.fills ?? []).contains(where: \.visible), let f = filled(n), f.contains(p, using: .winding) { return true }
    if (q.strokes ?? []).contains(where: \.visible), let g = lineGeo(n), !g.isEmpty, outlines(g, q.geoScale ?? 1).contains(p, using: .winding) { return true }
    if q.type == "VECTOR", let s = try? shape(n.index) { let k = s.scale(z), least = min(k.width, k.height); guard least > 0 else { return false }
      return s.net.nearest(SIMD2(Float(p.x / k.width), Float(p.y / k.height)), within: Float(reach / least)) != nil }
    guard let f = filled(n) ?? (Painter.boxes.contains(q.type ?? "") ? boxed(n) : nil), reach > 0 else { return false }
    return f.copy(strokingWithWidth: reach * 2, lineCap: .round, lineJoin: .round, miterLimit: 4).contains(p, using: .winding) }
}
extension Scene {
  /// Whether a layer has a visible stroke at a place in its own coordinates, or within `reach` of it. What is only filled there doesn't count.
  public func strokes(_ n: Node, at p: CGPoint, within reach: CGFloat) -> Bool {
    let q = n.p, z = q.size ?? .zero, w = max(q.strokeWeight ?? 1, n.strokeSides.max() ?? 0); guard (q.strokes ?? []).contains(where: \.visible), CGRect(origin: .zero, size: z).insetBy(dx: -reach - w * 2, dy: -reach - w * 2).contains(p) else { return false }
    if q.type == "TEXT" { return CGRect(origin: .zero, size: z).contains(p) }
    if let g = lineGeo(n), !g.isEmpty { let l = outlines(g, q.geoScale ?? 1), r: CGFloat = reach * 0.7, near: [CGVector] = [.zero, CGVector(dx: reach, dy: 0), CGVector(dx: -reach, dy: 0), CGVector(dx: 0, dy: reach), CGVector(dx: 0, dy: -reach), CGVector(dx: r, dy: r), CGVector(dx: -r, dy: r), CGVector(dx: r, dy: -r), CGVector(dx: -r, dy: -r)]
      return near.contains { (v: CGVector) -> Bool in l.contains(CGPoint(x: p.x + v.dx, y: p.y + v.dy), using: .winding) } }
    guard let f = filled(n) ?? (Painter.boxes.contains(q.type ?? "") ? boxed(n) : nil) else { return false }; return f.copy(strokingWithWidth: max(w, reach) * 2, lineCap: .round, lineJoin: .round, miterLimit: 4).contains(p, using: .winding) }
}
