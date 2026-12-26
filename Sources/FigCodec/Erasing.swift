import Foundation
import CoreGraphics
import simd

/// The Eraser tool: what a brush passes over is taken out of regions and lines, and new points lie along its edge: https://help.figma.com/hc/en-us/articles/360039957634
public struct Eraser: Equatable, Codable, Sendable {
  public var weight: CGFloat = 20, square = false
  public init(weight: CGFloat = 20, square: Bool = false) { self.weight = weight; self.square = square }
  /// What it covers on its way.
  public func swath(_ l: [CGPoint], slack: CGFloat) -> CGPath {
    guard let a = l.first else { return CGMutablePath() }; let r = weight / 2, spot = CGRect(x: a.x - r, y: a.y - r, width: weight, height: weight); var way: [CGPoint] = []; for p in l where way.last.map({ hypot($0.x - p.x, $0.y - p.y) > max(slack, weight * 0.02) }) ?? true { way.append(p) }
    if let e = l.last, way.count > 1, way.last != e { way.append(e) }
    guard way.count > 1 else { return square ? CGPath(rect: spot, transform: nil) : CGPath(ellipseIn: spot, transform: nil) }
    let line = way.count == 2 ? { let p = CGMutablePath(); p.move(to: way[0]); p.addLine(to: way[1]); return p }() : Network(drawn: way, slack: slack).lines(CGSize(width: 1, height: 1), StrokeLook())
    return line.copy(strokingWithWidth: weight, lineCap: square ? .square : .round, lineJoin: square ? .miter : .round, miterLimit: 4).normalized(using: .winding) }
}

extension Curve {
  /// How far along it the place nearest to `p` lies.
  func nearest(_ p: CGPoint) -> CGFloat {
    func far(_ t: CGFloat) -> CGFloat { let q = at(t); return hypot(q.x - p.x, q.y - p.y) }
    if straight { let d = CGPoint(x: b.x - a.x, y: b.y - a.y), l = d.x * d.x + d.y * d.y; return l > 0 ? min(max(((p.x - a.x) * d.x + (p.y - a.y) * d.y) / l, 0), 1) : 0 }
    var best: CGFloat = 0, least = far(0); for i in 1...32 { let t = CGFloat(i) / 32, d = far(t); if d < least { least = d; best = t } }
    var step: CGFloat = 1 / 64; while step > 1e-7 { let l = max(best - step, 0), r = min(best + step, 1), x = far(l), y = far(r); if x < least, x <= y { least = x; best = l } else if y < least { least = y; best = r } else { step /= 2 } }; return best }
}
extension CGPath {
  /// Its separate parts, each with where it begins and ends.
  func parts() -> [(path: CGPath, from: CGPoint, to: CGPoint, closed: Bool)] {
    var out: [(CGPath, CGPoint, CGPoint, Bool)] = [], now = CGMutablePath(), from = CGPoint.zero, at = from, some = false
    func end(_ c: Bool) { if some { out.append((now, from, at, c)) }; now = CGMutablePath(); some = false }
    applyWithBlock { e in let q = e.pointee.points; func begin() { if !some { now.move(to: at); from = at; some = true } }
      switch e.pointee.type { case .moveToPoint: end(false); at = q[0]; from = at
      case .addLineToPoint: begin(); now.addLine(to: q[0]); at = q[0]
      case .addQuadCurveToPoint: begin(); now.addQuadCurve(to: q[1], control: q[0]); at = q[1]
      case .addCurveToPoint: begin(); now.addCurve(to: q[2], control1: q[0], control2: q[1]); at = q[2]
      case .closeSubpath: if some { now.closeSubpath(); at = from; end(true) }
      @unknown default: break } }
    end(false); return out }
}

extension Network {
  /// The rest after everything under `e` is taken away, with the points that are new. Regions are closed again along the edge of `e` when they are `closing`, and lines end there. nil when nothing lies under it.
  public func erased(_ e: CGPath, closing: Bool, slack: CGFloat) -> (net: Network, new: Set<Int>)? {
    let hull = e.boundingBoxOfPath; guard !pieces.isEmpty, !hull.isNull, hull.width > 0, hull.height > 0 else { return nil }; var old = self; old.nameAreas()
    let one = CGSize(width: 1, height: 1), plain = StrokeLook(), size = old.box(of: Set(points.indices)).map { max($0.width, $0.height) } ?? 1, tol = max(size, hull.width, hull.height) * 1e-4
    var net = Network(); net.points = points; var new = Set<Int>(), ends: [Int] = [], map: [Int?] = [], hit = Set<Int>()
    // The lines: what lies outside stays, and gets an end where the edge crosses it.
    for (i, s) in pieces.enumerated() {
      let c = old.curve(i, one, from: s.a), xs = [c.a.x, c.c.x, c.d.x, c.b.x], ys = [c.a.y, c.c.y, c.d.y, c.b.y]
      if xs.max()! < hull.minX || xs.min()! > hull.maxX || ys.max()! < hull.minY || ys.min()! > hull.maxY { map.append(net.pieces.count); net.pieces.append(s); continue }
      let p = CGMutablePath(); p.move(to: c.a); if c.straight { p.addLine(to: c.b) } else { p.addCurve(to: c.b, control1: c.c, control2: c.d) }
      var kept: [(CGFloat, CGFloat)] = []; for q in p.lineSubtracting(e).parts() { var l = c.nearest(q.from), r = c.nearest(q.to); if q.closed || s.a == s.b && hypot(q.from.x - q.to.x, q.from.y - q.to.y) < tol { l = 0; r = 1 }; if l > r { swap(&l, &r) }; if l < 1e-4 { l = 0 }; if r > 1 - 1e-4 { r = 1 }; if r - l > 1e-4 { kept.append((l, r)) } }
      kept.sort { $0.0 < $1.0 }; if kept.count == 1, kept[0] == (0, 1) { map.append(net.pieces.count); net.pieces.append(s); continue }
      map.append(nil); hit.insert(i); func end(_ q: CGPoint) -> Int { let k = net.points.count; net.points.append(Point(at: SIMD2(Float(q.x), Float(q.y)))); new.insert(k); ends.append(k); return k }
      for (l, r) in kept { let rest = c.split(r).0, part = l > 0 ? rest.split(l / r).1 : rest; let a = l > 0 ? end(part.a) : s.a, b = r < 1 ? end(part.b) : s.b
        net.pieces.append(Piece(style: s.style, a: a, out: s.isStraight ? .zero : SIMD2(Float(part.c.x - part.a.x), Float(part.c.y - part.a.y)), b: b, into: s.isStraight ? .zero : SIMD2(Float(part.d.x - part.b.x), Float(part.d.y - part.b.y)))) } }
    func moved(_ a: Area) -> Area { var a = a; a.loops = a.loops.map { $0.map { map[$0]! } }; return a }; func whole(_ l: [Int]) -> Bool { !l.contains(where: hit.contains) }
    guard closing, !old.areas.isEmpty else { guard !hit.isEmpty else { return nil }
      net.areas = old.areas.compactMap { a in var a = a; a.loops.removeAll { !whole($0) }; return a.loops.isEmpty ? nil : moved(a) }; return net.tidied(new) }
    // The edge itself, wherever it runs inside a region. Where regions lie over each other it is needed once.
    let shapes = old.areas.map { a in (path: old.fill(a, one, plain), rule: a.evenOdd ? CGPathFillRule.evenOdd : .winding) }; var under = Set<Int>(), good = true, before: [(CGPath, CGPathFillRule)] = []
    for (k, s) in shapes.enumerated() where s.path.boundingBoxOfPath.intersects(hull) {
      var l = e.lineIntersection(s.path, using: s.rule); if l.isEmpty { if !whole(Array(old.areas[k].loops.joined())) || s.path.inside(s.rule).map({ e.contains($0) }) ?? false { under.insert(k) }; continue }; under.insert(k)
      for (p, r) in before where p.boundingBoxOfPath.intersects(l.boundingBoxOfPath) { l = l.lineSubtracting(p, using: r) }; before.append(s)
      for run in l.parts().joined(within: tol) { let r = Network(run, filled: false).simplified(slack: slack).net.flat(within: slack * 0.2); guard !r.pieces.isEmpty else { continue }; let off = net.points.count, at = net.pieces.count; net.add({ var r = r; r.areas = []; return r }()); new.formUnion(off..<net.points.count); var loose = net.pieces[at...].reduce(into: [Int: Int]()) { $0[$1.a, default: 0] += 1; $0[$1.b, default: 0] += 1 }.filter { $0.value == 1 }.map(\.key).sorted()
        // Its ends are the new ends of the lines it crosses.
        for q in loose { if let m = ends.min(by: { simd_length(net.points[$0].at - net.points[q].at) < simd_length(net.points[$1].at - net.points[q].at) }), simd_length(net.points[m].at - net.points[q].at) < Float(tol) * 8 { for i in at..<net.pieces.count { if net.pieces[i].a == q { net.pieces[i].a = m }; if net.pieces[i].b == q { net.pieces[i].b = m } }; loose.removeAll { $0 == q } } }
        if !loose.isEmpty { good = false } } }
    guard !hit.isEmpty || !under.isEmpty else { return nil }
    // What is closed now takes the style of the region it was part of.
    var all: [(Region, CGPoint)] = []; if good { for r in net.regions(plain) { if let p = r.path.inside(), !e.contains(p) { all.append((r, p)) } } }; var made: [Area] = []
    for (k, a) in old.areas.enumerated() { guard under.contains(k) || !whole(Array(a.loops.joined())) else { made.append(moved(a)); continue }; let s = shapes[k], mine = all.filter { s.path.contains($0.1, using: s.rule) }
      // Lines that cross without a point between them don't show which parts there are. Then the outline of the rest is taken.
      let left = s.path.subtracting(e, using: s.rule), sum = CGMutablePath(); for m in mine { sum.addPath(m.0.path) }; if Shape.size(left.symmetricDifference(sum), .evenOdd) > max(Shape.size(left, .winding) * 0.01, tol * size * 0.1) { good = false; break }
      made += mine.map { Area(style: a.style, loops: $0.0.loops) } }
    if good { net.areas = made; return net.tidied(new) }
    return old.carved(e, shapes, under.union(old.areas.indices.filter { !whole(Array(old.areas[$0].loops.joined())) }), net, map, slack) }

  /// The same from the outlines of the regions, whose lines are made anew. The other lines are those of `cut`.
  private func carved(_ e: CGPath, _ shapes: [(path: CGPath, rule: CGPathFillRule)], _ under: Set<Int>, _ cut: Network, _ map: [Int?], _ slack: CGFloat) -> (net: Network, new: Set<Int>)? {
    let gone = Set(under.flatMap { areas[$0].loops.joined() }).subtracting(areas.indices.filter { !under.contains($0) }.flatMap { areas[$0].loops.joined() }); var net = Network(); net.points = points; var at: [Int: Int] = [:]
    for (i, k) in map.enumerated() where !gone.contains(i) { if let k { at[i] = net.pieces.count; net.pieces.append(cut.pieces[k]) } }
    var new = Set<Int>(); for (k, a) in areas.enumerated() { guard under.contains(k) else { var b = a; b.loops = a.loops.map { $0.compactMap { at[$0] } }; net.areas.append(b); continue }
      let rest = shapes[k].path.subtracting(e, using: shapes[k].rule); guard !rest.isEmpty else { continue }; var o = Network(rest); guard !o.areas.isEmpty else { continue }; o.areas = [Area(style: a.style, loops: o.areas[0].loops)]; let r = o.simplified(slack: slack).net.flat(within: slack * 0.2), off = net.points.count; net.add(r); new.formUnion(off..<net.points.count) }
    return net.tidied(new) }
  /// Curves that are straight anyway lose their handles.
  private func flat(within d: CGFloat) -> Network {
    var n = self; for i in n.pieces.indices where !n.pieces[i].isStraight { let s = n.pieces[i], a = n.points[s.a].at, v = n.points[s.b].at - a, l = simd_length(v); guard l > 0 else { continue }
      func off(_ p: SIMD2<Float>) -> Bool { let q = p - a, t = simd_dot(q, v) / (l * l); return t < -0.01 || t > 1.01 || abs(q.x * v.y - q.y * v.x) / l > Float(d) }; if !off(a + s.out), !off(a + v + s.into) { n.pieces[i].out = .zero; n.pieces[i].into = .zero } }; return n }
  /// Without points that no line needs any more.
  func tidied(_ new: Set<Int>) -> (net: Network, new: Set<Int>) {
    var used = [Bool](repeating: false, count: points.count), at = [Int](repeating: 0, count: points.count), n = Network(); for s in pieces { used[s.a] = true; used[s.b] = true }
    for i in points.indices where used[i] { at[i] = n.points.count; n.points.append(points[i]) }; n.pieces = pieces.map { var s = $0; s.a = at[s.a]; s.b = at[s.b]; return s }; n.areas = areas; return (n, Set(new.filter { used[$0] }.map { at[$0] })) }
}
private extension Array where Element == (path: CGPath, from: CGPoint, to: CGPoint, closed: Bool) {
  /// Parts that go on from one another as one, as the edge may begin in the middle of a region.
  func joined(within d: CGFloat) -> [CGPath] {
    var rest = self, out: [CGPath] = []
    while var p = rest.popLast() { if !p.closed { while hypot(p.from.x - p.to.x, p.from.y - p.to.y) > d, let k = rest.firstIndex(where: { !$0.closed && hypot($0.from.x - p.to.x, $0.from.y - p.to.y) <= d }) { let q = rest.remove(at: k), m = CGMutablePath(); m.addPath(p.path); m.append(q.path); p = (m, p.from, q.to, false) }
        while hypot(p.from.x - p.to.x, p.from.y - p.to.y) > d, let k = rest.firstIndex(where: { !$0.closed && hypot($0.to.x - p.from.x, $0.to.y - p.from.y) <= d }) { let q = rest.remove(at: k), m = CGMutablePath(); m.addPath(q.path); m.append(p.path); p = (m, q.from, p.to, false) }
        if hypot(p.from.x - p.to.x, p.from.y - p.to.y) <= d, let m = p.path.mutableCopy() { m.closeSubpath(); p.path = m } }; out.append(p.path) }
    return out }
}
private extension CGMutablePath {
  /// Goes on with another path from where this one ends.
  func append(_ p: CGPath) { p.applyWithBlock { e in let q = e.pointee.points; switch e.pointee.type { case .addLineToPoint: self.addLine(to: q[0]); case .addQuadCurveToPoint: self.addQuadCurve(to: q[1], control: q[0]); case .addCurveToPoint: self.addCurve(to: q[2], control1: q[0], control2: q[1]); default: break } } }
}

extension Shape {
  /// Marks new points until they get a style of their own. The numbers from here on are never used in a file; the radius of each stands in `look`.
  static let fresh: UInt32 = 0xFFFF_FFF0
  /// The shape without what lies under an area, in its own units. Touches nothing of the file, so it can run beside the main thread. nil when nothing lies there.
  public func erased(_ e: CGPath, closing: Bool, slack: CGFloat) -> Shape? {
    guard let r = net.erased(e, closing: closing, slack: slack) else { return nil }; var q = self; q.net = r.net
    // The corners of the gap are sharp, whatever the others are.
    if look.radius > 0 || !look.radii.isEmpty { q.look.radii[Self.fresh] = 0; for i in r.new { q.net.points[i].style = Self.fresh } }; return q }
}
extension Shape { public var stylesForTests: Int { table.count } }
extension Scene {
  /// Gives the points an eraser made their style, and drops the styles of what it took away.
  public func settle(_ q: inout Shape) throws { defer { q.tidyTable() }; for m in Set(q.net.points.map(\.style)).filter({ $0 >= Shape.fresh }).sorted() { let l = q.net.points.indices.filter { q.net.points[$0].style == m }, r = q.look.radii.removeValue(forKey: m) ?? 0; for i in l { q.net.points[i].style = 0 }; try restyle(&q, l, radius: r) } }
  /// Takes what lies under the brush out of these layers, as one step. A layer nothing is left of goes. nil when the brush met none of them.
  public func erase(_ l: [Node], along way: [CGPoint], _ b: Eraser) throws -> (Step, [Node])? {
    var made: [(node: Node, made: Settled)] = [], gone: [Node] = []
    for n in l { try offPath(n); if let o = obstacle(n) { throw o }; if isRough(n) { throw Refusal.rough }; let t = n.toPage, k = abs(t.a * t.d - t.b * t.c); guard k > 1e-12 else { continue }; var u = t.inverted(); let q = try points(of: n), slack = b.slack
      guard let e = b.swath(way, slack: slack).copy(using: &u), var r = q.erased(e, closing: n.p.allFills.contains(where: \.visible), slack: slack / sqrt(k)) else { continue }
      if r.net.pieces.isEmpty { gone.append(n) } else { try settle(&r); made.append((n, Settled(r))) } }
    guard !made.isEmpty || !gone.isEmpty else { return nil }; return try setPoints(made, without: gone) }
}
extension Eraser { /// How far the points along the edge may lie from it, on the page.
  public var slack: CGFloat { min(max(weight * 0.01, 0.05), 0.5) } }
