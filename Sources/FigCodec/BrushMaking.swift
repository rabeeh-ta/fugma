import Foundation
import CoreGraphics

/// Brushes made from a shape in the file. They are kept beside the components, so they stay when the shape goes.
extension Scene {
  /// The points of a shape that can be a brush. Refuses everything else.
  private func closed(_ n: Node) throws -> Shape {
    guard ["VECTOR", "STAR", "REGULAR_POLYGON", "ROUNDED_RECTANGLE", "RECTANGLE", "ELLIPSE"].contains(n.p.type ?? ""), !n.hasChildren else { throw Refusal(message: "Select one vector layer to make a brush of") }
    let q = try points(of: n); guard !q.net.areas.isEmpty, q.net.ends.isEmpty else { throw Refusal(message: "Only closed shapes can be a brush. Outline the stroke first") }; return q }
  /// Its filled outline as it lies on the page, moved to 0, 0.
  private func stamp(_ n: Node) throws -> CGPath {
    let q = try closed(n), z = n.p.size ?? q.unit
    let all = CGMutablePath(), t = n.toPage, turn = CGAffineTransform(a: t.a, b: t.b, c: t.c, d: t.d, tx: 0, ty: 0); for f in q.net.fills(q.scale(z), q.look) { all.addPath(f.path.normalized(using: f.evenOdd ? .evenOdd : .winding), transform: turn) }
    let b = all.boundingBoxOfPath; guard !b.isNull, b.width > 0.01, b.height > 0.01 else { throw Refusal(message: "This shape is too flat for a brush") }
    var home = CGAffineTransform(translationX: -b.minX, y: -b.minY); return all.copy(using: &home) ?? all }
  /// Why no brush can be made of a layer. nil when it can.
  public func brushProblem(_ n: Node) -> Refusal? { do { _ = try closed(n); return nil } catch { return error as? Refusal } }
  /// Makes a brush of a closed shape and names it after the layer. It is stretched along a line, or with `scatters` repeated along it.
  public func makeBrush(_ n: Node, scatters: Bool) throws -> (Step, GUID) {
    let p = try stamp(n), names = Set(allBrushes().map(\.name) + Self.ownBrushes), base = (n.p.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines), first = base.isEmpty ? "Brush" : base; var name = first, k = 2; while names.contains(name) { name = "\(first) \(k)"; k += 1 }
    var id: GUID = 0; let s = try step { s in id = try addBrush(name, p, scatter: scatters ? Rough.Scatter() : nil, s) }; return (s, id) }
}
