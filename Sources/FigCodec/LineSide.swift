import Foundation
import CoreGraphics

/// Brush and hand-drawn lines always lie on the middle of the edge, like in Figma: https://help.figma.com/hc/en-us/articles/360049283914
/// Lines with a changing width can lie inside or outside like plain ones.
/// A file may still say that such a line is inside or outside. It is drawn in the middle then, and the file keeps its words until the line itself is changed.
extension Rough { public var centred: Bool { hasBrush || isDrawn } }

extension Props {
  public var centred: Bool { self[dynamicMember: \.rough]?.centred == true }
  public var isDashed: Bool { (self[dynamicMember: \.dash] ?? []).contains { $0 > 0 } }
  /// What each dash ends in: 0 nothing, 1 round, 2 square.
  public var dashCap: Int { let c = Int(self[dynamicMember: \.strokeCap] ?? 0); return c < 3 ? c : 0 }
  /// Where the line is drawn: 0 on the edge, 1 inside, 2 outside. nil when nothing says so.
  public var strokeSide: UInt8? { centred ? 0 : self[dynamicMember: \.strokeAlign] }
}

extension Refusal { public static let centred = Refusal(message: "Brush and hand-drawn lines are always centered") }

/// Outlines made here for lines whose stored one was made for another place. They get numbers below zero, which no file has.
final class CentredLines: @unchecked Sendable {
  private let door = NSLock(); private var known: [Int: Int] = [:], paths: [CGPath] = []; private static let first = -1000
  func path(_ id: Int) -> CGPath? { door.lock(); defer { door.unlock() }; let i = Self.first - id; return paths.indices.contains(i) ? paths[i] : nil }
  private var stretched: [String: Int] = [:]
  /// An outline that is wider or higher for the look alone.
  func scaled(_ g: PathRef, _ kx: CGFloat, _ ky: CGFloat, _ s: Scene) -> PathRef {
    let k = "\(g.blob) \((kx * 10000).rounded()) \((ky * 10000).rounded())"; var out = g; door.lock(); if let i = stretched[k] { door.unlock(); out.blob = i; return out }; door.unlock()
    var t = CGAffineTransform(scaleX: kx, y: ky); guard let p = s.outline(g.blob)?.copy(using: &t) else { return g }
    door.lock(); defer { door.unlock() }; out.blob = Self.first - paths.count; paths.append(p); stretched[k] = out.blob; return out }
  /// What stands for this stored outline. The stored one itself when there was nothing to change.
  func stand(for blob: Int, _ make: () -> CGPath?) -> Int {
    door.lock(); if let k = known[blob] { door.unlock(); return k }; door.unlock(); let p = make()
    door.lock(); defer { door.unlock() }; if let k = known[blob] { return k }; let id = p == nil ? blob : Self.first - paths.count; if let p { paths.append(p) }; known[blob] = id; return id }
}

extension Scene {
  /// The stored outline of a layer's line, to be drawn as it is or cut to its side. Lines inside or outside are stored twice as thick;
  /// where such a one has to lie in the middle it is made again.
  func lineGeo(_ n: Node) -> [PathRef]? {
    let p = n.p; guard let g = p.strokeGeo, let one = g.first, let a = p.strokeAlign, a == 1 || a == 2, p.centred else { return p.strokeGeo }
    if p.rough?.hasBrush == true, p.rough?.art == nil { return g }
    let id = centres.stand(for: one.blob) { guard let new = (try? drawing(n))?.flatMap({ $0.stroke }), !new.isEmpty else { return nil }
      let k = p.geoScale ?? 1, old = Self.area(outlines(g, k)); guard old > 1.5 * Self.area(new) else { return nil }; var t = CGAffineTransform(scaleX: 1 / k, y: 1 / k); return new.copy(using: &t) }
    if id == one.blob { return g }; var q = PathRef(); q.blob = id; return [q] }
  static func area(_ p: CGPath) -> CGFloat { var a: CGFloat = 0; for w in Way.all(p.normalized(using: .winding)) { for i in 1..<w.p.count { a += w.p[i - 1].x * w.p[i].y - w.p[i].x * w.p[i - 1].y } }; return abs(a / 2) }

  /// Says in the file that a brush or hand-drawn line is centred, once something about the line has been changed.
  func centre(_ n: Node) throws { guard n.p.centred, n.p.type != "LINE", n.p.strokeAlign != 0 else { return }; try put(n, ["strokeAlign": encoded(0)]); n.p.strokeAlign = 0 }

  /// Makes a layer say what older files can say: a brush line that is inside or outside, with the outline that goes with it.
  public func sayForTests(_ n: Node, side: Int) throws -> Step { try step { s in note(n, s); try patch(n.index, ["strokeAlign": encoded(side)]); n.p.strokeAlign = UInt8(side)
    guard n.isShape, let h = try shape(n.index), let z = n.p.size else { return }; var l = h.look; l.weight *= 2; let b = addBlob(Self.record(h.net.stroke(h.scale(z), l) ?? CGMutablePath(), 1), s)
    try patch(n.index, ["strokeGeometry": encoded(list: [try rewrite("Path", Data([0]), ["windingRule": encoded(0), "commandsBlob": encoded(b), "styleID": encoded(0)])])]); n.p.strokeGeo = [PathRef(blob: b, evenOdd: false)]; n.dirty() } }
}
