import Foundation
import CoreGraphics

/// A vector shape: its points, the size they were drawn at, and what is special about some of them.
public struct Shape {
  public var net = Network(), unit = CGSize.zero, look = StrokeLook()
  /// The table of exceptions, still encoded, by number.
  var table: [(id: UInt32, data: Data)] = []
  /// Whether the handles of a point move together: 0 free, 1 same angle, 2 same angle and length. By style, with the shape's own first.
  public var mirror = 0, mirrors: [UInt32: Int] = [:]
  public init() {}
  /// From the points' units to the layer's.
  public func scale(_ z: CGSize) -> CGSize { CGSize(width: unit.width > 0 ? z.width / unit.width : 1, height: unit.height > 0 ? z.height / unit.height : 1) }
  public func mirror(of p: Int) -> Int { mirrors[net.points[p].style] ?? mirror }
  public func radius(of p: Int) -> CGFloat { look.radii[net.points[p].style] ?? look.radius }
  public func cap(of p: Int) -> Int { look.caps[net.points[p].style] ?? look.cap }
}
/// What is painted for a shape: one outline for each filled area, and the outline of its lines.
public struct Drawing { public var fills: [(path: CGPath, evenOdd: Bool, style: UInt32)] = [], stroke: CGPath?
  /// The bytes of the stroke for the file, when they were made beforehand.
  var record: Data?
  public init() {}
  public init(_ s: Shape, _ z: CGSize) { let k = s.scale(z); fills = s.net.fills(k, s.look); stroke = s.net.stroke(k, s.look) } }

/// Points put in order for the file: their box starts at zero and gives the layer its size. The outlines come with them, since they take the longest.
/// Can be made on any thread.
public struct Settled: @unchecked Sendable { public let shape: Shape, origin: CGPoint, drawing: Drawing
  /// `recorded` makes the bytes of the stroke here too, which takes a while for a brush with many marks.
  public init(_ q: Shape, recorded: Bool = false) {
    var s = q; let r = s.net.lines(CGSize(width: 1, height: 1), StrokeLook()).boundingBoxOfPath
    let box = r.isNull || !r.minX.isFinite || !r.maxX.isFinite ? CGRect(origin: s.net.points.first.map { CGPoint(x: CGFloat($0.at.x), y: CGFloat($0.at.y)) } ?? .zero, size: .zero) : r
    if box.origin != .zero { s.net.transform(CGAffineTransform(translationX: -box.minX, y: -box.minY)) }; s.unit = box.size; shape = s; origin = box.origin; var d = Drawing(s, box.size); if recorded, let p = d.stroke, !p.isEmpty { d.record = Scene.record(p, 1) }; drawing = d }
  func place(_ t: CGAffineTransform) -> CGAffineTransform { CGAffineTransform(translationX: origin.x, y: origin.y).concatenating(t) }
}
extension Snapshot { public var place: CGAffineTransform? { shown.transform } }
extension Engine {
  /// Shows a layer with new points without keeping them. Whoever asks puts the layer back with the state it had before.
  public func preview(_ n: Node, _ s: Settled, on t: CGAffineTransform) { preview([(n, s, t)]) }
  /// The same for several layers. All that is shown has to be named each time.
  public func preview(_ l: [(node: Node, made: Settled, on: CGAffineTransform)]) {
    sync { for b in previews { painter.stores.keep(CGMutablePath(), b) }; previews = []
      func ref(_ p: CGPath, _ odd: Bool) -> PathRef { lastPreview -= 1; previews.append(lastPreview); painter.stores.keep(p, lastPreview); return PathRef(blob: lastPreview, evenOdd: odd) }
      for (n, s, t) in l { n.p.fillGeo = s.drawing.fills.filter { !$0.path.isEmpty }.map { var q = ref($0.path, $0.evenOdd); q.style = $0.style; return q }; scene.setRegions(n, s.shape); n.p.strokeGeo = s.drawing.stroke.map { [ref($0, false)] } ?? []; n.p.geoScale = nil
        n.p.transform = s.place(t); n.p.size = s.shape.unit; n.dirty() } } }
}
nonisolated(unsafe) private var previews: [Int] = [], lastPreview = -1000     // only used while an engine is held

extension Scene {
  func number(int d: Data?) -> Int? { d.flatMap { try? read($0) { try $0.varuint() } } }
  /// The points of a vector layer. nil for anything else.
  public func shape(_ i: Int) throws -> Shape? {
    let f = try fields("NodeChange", doc.bytes(i)); guard let v = f["vectorData"] else { return nil }
    let q = try fields("VectorData", v); guard let b = number(int: q["vectorNetworkBlob"]), let d = doc.outlineBytes(b), let net = Network(d) else { return nil }
    var s = Shape(); s.net = net; s.look = strokeLook(f); s.mirror = number(int: f["handleMirroring"]) ?? 0
    if let u = q["normalizedSize"] { let p = try read(u) { try $0.point() }; s.unit = CGSize(width: p.x, height: p.y) }
    for e in try items("NodeChange", q["styleOverrideTable"]) { let g = try fields("NodeChange", e), id = UInt32(number(int: g["styleID"]) ?? 0); s.table.append((id, e))
      if let c = number(int: g["strokeCap"]) { s.look.caps[id] = c }; if let r = number(g["cornerRadius"]) { s.look.radii[id] = r }; if let r = number(g["cornerSmoothing"]) { s.look.smooths[id] = r }; if let j = number(int: g["strokeJoin"]) { s.look.joins[id] = j }; if let m = number(int: g["handleMirroring"]) { s.mirrors[id] = m } }
    return s
  }
  func strokeLook(_ f: [String: Data]) -> StrokeLook {
    var l = StrokeLook(); l.weight = number(f["strokeWeight"]) ?? 1; l.align = number(int: f["strokeAlign"]) ?? 0; l.cap = number(int: f["strokeCap"]) ?? 0; l.join = number(int: f["strokeJoin"]) ?? 0
    l.miter = number(f["miterLimit"]) ?? 4; l.radius = number(f["cornerRadius"]) ?? 0; l.smooth = number(f["cornerSmoothing"]) ?? 0; if let d = f["dashPattern"] { l.dash = (try? read(d) { try $0.list { try $0.float() } }) ?? [] }; l.rough = rough(f); if l.rough?.centred == true { l.align = 0 }; return l }
  /// Points that get a value of their own, such as another rounding. Points that share a style also share its next one.
  public func restyle(_ s: inout Shape, _ points: [Int], mirror: Int? = nil, radius: CGFloat? = nil, cap: Int? = nil) throws {
    var new: [UInt32: UInt32] = [:]
    for p in points { let old = s.net.points[p].style; if let n = new[old] { s.net.points[p].style = n; continue }
      var ch: [String: Data?] = [:]; if let mirror { ch["handleMirroring"] = encoded(mirror) }; if let radius { ch["cornerRadius"] = encoded(radius) }; if let cap { ch["strokeCap"] = encoded(cap) }
      let id = (s.table.map(\.id).max() ?? 0) + 1; ch["styleID"] = encoded(Int(id)); let d = try rewrite("NodeChange", s.table.first { $0.id == old }?.data ?? Data([0]), ch)
      s.table.append((id, d)); new[old] = id; s.net.points[p].style = id
      if let v = mirror ?? s.mirrors[old] { s.mirrors[id] = v }; if let v = radius ?? s.look.radii[old] { s.look.radii[id] = v }; if let v = cap ?? s.look.caps[old] { s.look.caps[id] = v }; if let v = s.look.smooths[old] { s.look.smooths[id] = v }; if let v = s.look.joins[old] { s.look.joins[id] = v } }
    let used = Set(s.net.points.map(\.style)).union(s.net.pieces.map(\.style)).union(s.net.areas.map(\.style)); s.table.removeAll { !used.contains($0.id) }
  }
}
