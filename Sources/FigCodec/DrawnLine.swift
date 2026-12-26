import Foundation
import CoreGraphics

/// A line of the pencil or the brush with everything that takes long already done: its outline, and the bytes of that. Can be made on any thread.
/// Only what has to know the file is left for the moment it is put there, see `Scene.draw`.
public struct DrawnLine: @unchecked Sendable {
  public let settled: Settled, look: PenLook
  /// The points are in the coordinates of the layer the line goes into. `sketch` is how it is painted, see `Scene.sketch`.
  public init(_ net: Network, look: PenLook, sketch: StrokeLook) { var s = Shape(); s.net = net; s.look = sketch; if !(0...2).contains(sketch.cap) { s.look.cap = 0 }; settled = Settled(s, recorded: true); self.look = look }
}
extension Scene {
  /// Puts such a line in the file. It comes out as if it was drawn first and got its look afterwards.
  public func draw(_ d: DrawnLine, in parent: Node, ink: [CGFloat], seed: UInt64) throws -> Node {
    let l = d.look, q = d.settled; guard (0...2).contains(l.cap), l.join != 0 || l.miter == 4 else { return try draw(q, in: parent, look: l, ink: ink, seed: seed) }
    var pen = l; if pen.color == nil { pen.color = ink }; let n = try create(q, in: parent, pen: pen); var ch: [String: Data?] = [:]
    if let v = l.drawn, v.count == 3 { ch = try fields(n, .drawn((frequency: v[0], wiggle: v[1], smoothen: v[2]))) } else if let c = try laid(l, seed) { ch = try fields(n, c) }
    else { if !l.dash.isEmpty { ch["dashPattern"] = encoded(l.dash.count) + l.dash.reduce(into: Data()) { $0.append(encoded($1)) } }; if !l.stops.isEmpty, l.stops.allSatisfy({ $0.count == 3 }), !q.shape.net.forks { ch.merge(try fields(n, .widths(l.stops.map { .init(at: $0[0], up: $0[1], down: $0[2]) }))) { $1 } } }
    if ch["strokeSeed"] != nil { ch.merge(try fields(n, .seed(seed))) { $1 } }; guard !ch.isEmpty else { return n }
    let z = n.p.size; try patch(n.index, ch); n.p = try load(n.index); n.p.size = z; try centre(n); n.dirty(); return n }
  /// A layer that was only just made in a frame with auto layout stays where it is, before that frame puts its layers in order again.
  public func leaveAlone(_ n: Node) throws { guard n.parent?.arranges == true, n.p.absolute != true else { return }; try patch(n.index, ["stackPositioning": enumeration("StackPositioning", "ABSOLUTE")]); n.p.absolute = true; n.dirty() }
  /// The brush of a look with all that belongs to it. One of our own is put in the file first. nil when the look has none.
  func laid(_ l: PenLook, _ seed: UInt64?) throws -> RoughChange? {
    guard let b = brush(for: l) else { return nil }; let g = try b.own.map { k -> GUID in var id: GUID = 0; _ = try step { s in id = try addBrush(k, s) }; return id } ?? b.id!; var t: Rough.Scatter?
    if let m = l.marks, m.count == 5 { var x = Rough.Scatter(); (x.gap, x.wiggle, x.turn, x.rotation, x.sizes) = (m[0], m[1], m[2], m[3], m[4]); t = x }; return .laid(brush: g, scatter: t, backward: l.backward, seed: seed) }
  /// For tests: what differs between two layers, apart from who they are. Places and outlines may differ by what gets lost when numbers are rounded.
  public func differForTests(_ a: Node, _ b: Node) throws -> [String] {
    let x = try fields("NodeChange", doc.bytes(a.index)), y = try fields("NodeChange", doc.bytes(b.index)); var out = Set(x.keys).union(y.keys).subtracting(["guid", "parentIndex", "fillGeometry", "strokeGeometry", "vectorData", "size", "transform"]).filter { x[$0] != y[$0] }
    let r = a.pageFrame, q = b.pageFrame; if abs(r.minX - q.minX) + abs(r.minY - q.minY) + abs(r.width - q.width) + abs(r.height - q.height) > 0.01 { out.insert("place") }
    let l = [a, b].map { outlines($0.p.strokeGeo ?? [], $0.p.geoScale ?? 1) }, all = Self.inkArea(l[0]); if all < 1 || Self.inkArea(l[0].symmetricDifference(l[1], using: .winding)) / all > 0.002 { out.insert("outline") }
    if try shape(a.index)?.net.pieces != shape(b.index)?.net.pieces { out.insert("lines") }; return out.sorted() }
  static func inkArea(_ p: CGPath) -> CGFloat { var s: CGFloat = 0; for w in Way.all(p.normalized(using: .winding)) { for i in 1..<w.p.count { s += w.p[i - 1].x * w.p[i].y - w.p[i].x * w.p[i - 1].y } }; return abs(s / 2) }
}
extension Painter {
  /// A line painted with a gradient, for showing it while it is drawn. `p` and `size` are those of the layer it will be, `t` leads from there to the pixels. Uses nothing of the file, so any thread can do it with a painter of its own.
  public func ink(_ p: CGPath, _ paint: Paint, size: CGSize, _ t: CGAffineTransform, pixels: CGSize) -> CGImage? {
    let w = Int(pixels.width), h = Int(pixels.height); guard w > 0, h > 0, w * h < 40_000_000, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }     // the order the screen takes without another copy
    c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: 1, y: -1); c.concatenate(t); var q = paint; q.blend = 1; fill(c, p, false, [q], size); return c.makeImage() }
}
