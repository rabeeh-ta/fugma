import Foundation
import CoreGraphics
import simd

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
    if let g = lineGeo(n), !g.isEmpty { let l = outlines(g, q.geoScale ?? 1), r = reach * 0.7; return [(0, 0), (reach, 0), (-reach, 0), (0, reach), (0, -reach), (r, r), (-r, r), (r, -r), (-r, -r)].contains { l.contains(CGPoint(x: p.x + $0.0, y: p.y + $0.1), using: .winding) } }
    guard let f = filled(n) ?? (Painter.boxes.contains(q.type ?? "") ? boxed(n) : nil) else { return false }; return f.copy(strokingWithWidth: max(w, reach) * 2, lineCap: .round, lineJoin: .round, miterLimit: 4).contains(p, using: .winding) }
}
