import Foundation
import CoreGraphics
import simd

/// Cutting a shape across, and taking it apart into the paths it is made of.
extension Network {
  /// How far a place lies to the side of a line, and how far along it: 0 at its start and 1 at its end.
  struct Knife { let a: SIMD2<Double>, d: SIMD2<Double>, long: Double
    init?(_ p: CGPoint, _ q: CGPoint) { a = SIMD2(p.x, p.y); d = SIMD2(q.x - p.x, q.y - p.y); long = simd_length(d); if long < 1e-9 { return nil } }
    func off(_ p: SIMD2<Double>) -> Double { (d.x * (p.y - a.y) - d.y * (p.x - a.x)) / long }
    func along(_ p: SIMD2<Double>) -> Double { simd_dot(p - a, d) / (long * long) } }
  private func ends(_ i: Int) -> [SIMD2<Double>] { let s = pieces[i], a = SIMD2<Double>(points[s.a].at), b = SIMD2<Double>(points[s.b].at); return [a, a + SIMD2<Double>(s.out), b + SIMD2<Double>(s.into), b] }
  private static func on(_ c: [SIMD2<Double>], _ t: Double) -> SIMD2<Double> { let r = 1 - t; var p = c[0] * (r * r * r); p += c[1] * (3 * r * r * t); p += c[2] * (3 * r * t * t); return p + c[3] * (t * t * t) }

  /// Where a piece runs through the line: how far along the piece, in order. Its own ends don't count, and neither does a place it only touches.
  func crossings(_ i: Int, _ k: Knife) -> [Double] {
    let c = ends(i), o = c.map(k.off); if pieces[i].isStraight { guard o[0] * o[3] < 0 else { return [] }; let t = o[0] / (o[0] - o[3]); return k.along(c[0] + (c[3] - c[0]) * t).clamped ? [t] : [] }
    // The distance runs between those of the four points, so a part that has all of them on one side can't cross.
    var out: [Double] = []
    func look(_ d: [Double], _ lo: Double, _ hi: Double, _ depth: Int) {
      if d.allSatisfy({ $0 > 0 }) || d.allSatisfy({ $0 < 0 }) { return }
      if depth > 40 || hi - lo < 1e-10 { if d[0] * d[3] <= 0 { out.append((lo + hi) / 2) }; return }
      let ab = (d[0] + d[1]) / 2, bc = (d[1] + d[2]) / 2, cd = (d[2] + d[3]) / 2, x = (ab + bc) / 2, y = (bc + cd) / 2, m = (x + y) / 2; look([d[0], ab, x, m], lo, (lo + hi) / 2, depth + 1); look([m, y, cd, d[3]], (lo + hi) / 2, hi, depth + 1) }
    look(o, 0, 1, 0); var kept: [Double] = []; for t in out.sorted() where kept.last.map({ t - $0 > 1e-6 }) ?? true { kept.append(t) }
    return kept.filter { t in t > 1e-5 && t < 1 - 1e-5 && k.along(Self.on(c, t)).clamped && k.off(Self.on(c, max(t - 1e-4, 0))) * k.off(Self.on(c, min(t + 1e-4, 1))) < 0 } }

  /// The loops of an area that belong together: each with those that lie inside it.
  func groups(_ a: Area) -> [[[Int]]] {
    guard a.loops.count > 1 else { return [a.loops] }; let one = CGSize(width: 1, height: 1)
    let shapes = a.loops.map { l -> (path: CGPath, box: CGRect, at: CGPoint) in var n = self; n.areas = [Area(loops: [l])]; let p = n.fills(one, StrokeLook()).first?.path ?? CGMutablePath(), q = l.first.map { Self.on(ends($0), 0.37) } ?? .zero; return (p, p.boundingBoxOfPath, CGPoint(x: q.x, y: q.y)) }
    let order = a.loops.indices.sorted { shapes[$0].box.width * shapes[$0].box.height > shapes[$1].box.width * shapes[$1].box.height }; var roots: [(Int, [Int])] = []
    for i in order { if let k = roots.firstIndex(where: { shapes[$0.0].box.insetBy(dx: -1e-3, dy: -1e-3).contains(shapes[i].box) && shapes[$0.0].path.contains(shapes[i].at, using: .winding) }) { roots[k].1.append(i) } else { roots.append((i, [i])) } }
    return roots.map { $0.1.sorted().map { a.loops[$0] } } }

  /// Only some of the pieces, with their points and the areas that lie between them.
  public func only(_ l: Set<Int>) -> Network {
    var n = Network(), at: [Int: Int] = [:], map: [Int: Int] = [:]; func point(_ i: Int) -> Int { if let k = at[i] { return k }; at[i] = n.points.count; n.points.append(points[i]); return n.points.count - 1 }
    for i in l.sorted() { var s = pieces[i]; s.a = point(s.a); s.b = point(s.b); map[i] = n.pieces.count; n.pieces.append(s) }
    n.areas = areas.compactMap { a in guard a.loops.allSatisfy({ $0.allSatisfy(l.contains) }) else { return nil }; var a = a; a.loops = a.loops.map { $0.map { map[$0]! } }; return a }; return n }

  /// Cuts along a straight line from `a` to `b`. Every path it runs through gets an end on both sides. A region that is cut all the way through is closed again along the cut, on both sides, when it is `closing`.
  /// Returns the pieces that came loose, and the new points. No pieces when everything still hangs together. nil when nothing was cut.
  public mutating func cut(from a: CGPoint, to b: CGPoint, closing: Bool = true) -> (loose: Set<Int>, new: Set<Int>)? {
    guard let k = Knife(a, b) else { return nil }; nameAreas(); let whole = self, one = CGSize(width: 1, height: 1); let size = box(of: Set(points.indices)).map { max($0.width, $0.height) } ?? 1, eps = max(Double(size), 1e-6) * 1e-6
    var on = points.indices.filter { let p = SIMD2<Double>(points[$0].at); return abs(k.off(p)) <= eps && k.along(p).clamped }
    for i in pieces.indices { var end = 1.0; let c = ends(i), flat = pieces[i].isStraight; for t in crossings(i, k).reversed() { let p = split(i, Float(t / end)); points[p].at = SIMD2<Float>(flat ? c[0] + (c[3] - c[0]) * t : Self.on(c, t)); on.append(p); end = t } }
    guard !on.isEmpty else { return nil }
    // At each of these places the lines on one side stay, and those on the other side get a point of their own.
    func side(_ i: Int, _ starts: Bool) -> Bool { let c = ends(i); for t in [0.01, 0.05, 0.1, 0.25, 0.5] { let o = k.off(Self.on(c, starts ? t : 1 - t)); if abs(o) > eps { return o > 0 } }; return false }
    let ways = self.ways(all: on); var twin: [Int: Int] = [:]
    for p in on { let l = ways[p]!.map { ($0, side($0.piece, $0.starts)) }; guard l.contains(where: \.1), l.contains(where: { !$0.1 }) else { continue }
      let q = points.count; points.append(points[p]); twin[p] = q; for (w, right) in l where right { if w.starts { pieces[w.piece].a = q } else { pieces[w.piece].b = q } } }
    guard !twin.isEmpty else { return nil }; let rights = Set(twin.values), torn = Set(twin.keys).union(rights)
    let cuts = twin.keys.map { ($0, k.along(SIMD2<Double>(points[$0].at))) }.sorted { $0.1 < $1.1 }
    var made: [Area] = []
    for (n, area) in areas.enumerated() {
      let hit = area.loops.filter { $0.contains { torn.contains(pieces[$0].a) || torn.contains(pieces[$0].b) } }; guard !hit.isEmpty else { made.append(area); continue }; if !closing { let l = area.loops.filter { !hit.contains($0) }; if !l.isEmpty { made += groups(Area(style: area.style, evenOdd: area.evenOdd, loops: l)).map { var a = area; a.loops = $0; return a } }; continue }
      // Between two places where the line runs inside the region, both sides are closed.
      let was = whole.areas[n], path = { var w = whole; w.areas = [was]; return w.fills(one, StrokeLook()).first?.path ?? CGMutablePath() }(), rule: CGPathFillRule = was.evenOdd ? .evenOdd : .winding
      let own = Set(hit.joined()), here = cuts.filter { c in own.contains { [pieces[$0].a, pieces[$0].b].contains { $0 == c.0 || $0 == twin[c.0] } } }; var edges = own
      for (u, v) in Swift.zip(here, here.dropFirst()) { let m = k.a + k.d * ((u.1 + v.1) / 2); guard v.1 - u.1 > 1e-9, path.contains(CGPoint(x: m.x, y: m.y), using: rule) else { continue }
        for (x, y) in [(u.0, v.0), (twin[u.0]!, twin[v.0]!)] { edges.insert(pieces.count); pieces.append(Piece(a: x, b: y)) } }
      // The runs that are closed now. What stays open is no region any more.
      var loops: [[Int]] = [], at: [Int: [Int]] = [:]; for i in edges.sorted() { at[pieces[i].a, default: []].append(i); at[pieces[i].b, default: []].append(i) }; var used = Set<Int>()
      for i in edges.sorted() where !used.contains(i) { var l = [i], p = pieces[i].b; let first = pieces[i].a; used.insert(i); while p != first, let j = at[p]?.first(where: { !used.contains($0) }) { used.insert(j); l.append(j); p = pieces[j].other(p) }; if p == first { loops.append(l) } }
      var rest = area; rest.loops = loops + area.loops.filter { !hit.contains($0) }; if rest.loops.isEmpty { continue }
      made += groups(rest).map { var a = area; a.loops = $0; return a } }
    areas = made
    // What hangs together, by lines or by a region with a hole.
    var up = Array(points.indices); func root(_ i: Int) -> Int { var i = i; while up[i] != i { up[i] = up[up[i]]; i = up[i] }; return i }; func tie(_ a: Int, _ b: Int) { up[root(a)] = root(b) }
    for s in pieces { tie(s.a, s.b) }; for a in areas { let l = a.loops.compactMap { $0.first.map { pieces[$0].a } }; for (x, y) in Swift.zip(l, l.dropFirst()) { tie(x, y) } }
    let left = Set(twin.keys.map(root)), right = Set(rights.map(root)); func part(_ r: Set<Int>) -> Set<Int> { Set(pieces.indices.filter { r.contains(root(pieces[$0].a)) }) }
    let sides = [part(right.subtracting(left)), part(left.subtracting(right))].filter { !$0.isEmpty && $0.count < pieces.count }
    // The smaller side goes; of two alike the one further right or down.
    func measure(_ l: Set<Int>) -> (CGFloat, CGFloat) { let r = only(l).lines(one, StrokeLook()).boundingBoxOfPath; return (r.width * r.height + (r.width + r.height) * 1e-3, r.midX + r.midY) }
    let loose = sides.count < 2 ? sides.first : { let x = measure(sides[0]), y = measure(sides[1]); return abs(x.0 - y.0) > 1e-3 * max(x.0, y.0) ? sides[x.0 < y.0 ? 0 : 1] : sides[x.1 >= y.1 ? 0 : 1] }()
    return (loose ?? [], torn) }

  /// The single paths: every region with its holes, unless nothing is `filled` and other lines meet it, and every line up to where more than two of them meet. There the two that go on most nearly straight stay one.
  public func paths(filled: Bool) -> [Network] {
    var n = self; n.nameAreas(); if !filled { let w = n.ways(all: Array(n.points.indices)), forks = Set(w.filter { $0.value.count > 2 }.keys); n.areas.removeAll { $0.loops.contains { $0.contains { forks.contains(n.pieces[$0].a) || forks.contains(n.pieces[$0].b) } } } }; var out: [Network] = [], first: [Int] = [], taken = Set<Int>()
    for a in n.areas { for g in n.groups(a) { var one = n; one.areas = [{ var b = a; b.loops = g; return b }()]; let l = Set(g.joined()); taken.formUnion(l); out.append(one.only(l)); first.append(l.min()!) } }
    let rest = n.pieces.indices.filter { !taken.contains($0) }; guard !rest.isEmpty else { return out }; let all = n.ways(all: Array(n.points.indices)); var up: [Int: Int] = [:]; for i in rest { up[i] = i }; func root(_ i: Int) -> Int { var i = i; while up[i]! != i { i = up[i]! }; return i }
    for (_, w) in all { let own = w.filter { up[$0.piece] != nil }; if w.count == 2, own.count == 2 { up[root(own[0].piece)] = root(own[1].piece); continue }; guard w.count > 2, own.count > 1 else { continue }
      func way(_ e: (piece: Int, starts: Bool)) -> SIMD2<Double> { let c = n.ends(e.piece), q = e.starts ? c : c.reversed(); for p in q.dropFirst() { let d = p - q[0]; if simd_length(d) > 1e-6 { return simd_normalize(d) } }; return .zero }
      var pairs: [(Double, Int, Int)] = []; for x in own.indices { for y in own.indices where y > x { pairs.append((simd_dot(way(own[x]), way(own[y])), x, y)) } }; var done = Set<Int>()
      for (c, x, y) in pairs.sorted(by: { ($0.0, $0.1, $0.2) < ($1.0, $1.1, $1.2) }) where c < -0.9 && !done.contains(x) && !done.contains(y) { done.formUnion([x, y]); up[root(own[x].piece)] = root(own[y].piece) } }
    var by: [Int: Set<Int>] = [:]; for i in rest { by[root(i), default: []].insert(i) }; for l in by.values { var one = n; one.areas = []; out.append(one.only(l)); first.append(l.min()!) }
    return out.indices.sorted { (first[$0], $0) < (first[$1], $1) }.map { out[$0] } }
}
private extension Double { var clamped: Bool { self >= 0 && self <= 1 } }

extension Scene {
  /// The same layer with some of its points only: a new vector with its look, right above another. `base` leads from the points to the parent.
  private func piece(_ q: Shape, like n: Node, _ base: CGAffineTransform, above: Node, _ s: Step) throws -> Node { var q = q; try restyle(&q, []); return try piece(Settled(q), like: n, base, above: above, s) }
  func piece(_ r: Settled, like n: Node, _ base: CGAffineTransform, above: Node, _ s: Step) throws -> Node {
    let p = above.parent!
    let made = try record("VECTOR", n.p.name ?? "Vector", like: n, Self.dress + Self.seats + ["cornerRadius", "cornerSmoothing", "handleMirroring"], in: p, above: above, pointFields(r, base).merging(widthsCopied(n, onto: r.shape)) { $1 }, s); try redraw(shape: made, r.drawing); return made }

  /// Cuts a shape along a straight line on the page. A part that comes loose becomes a layer of its own above it. nil when the line runs through nothing.
  public func cut(_ n: Node, from a: CGPoint, to b: CGPoint) throws -> (step: Step, left: Node, loose: Node?)? {
    try offPath(n); if let o = obstacle(n) { throw o }; if isRough(n) { throw Refusal.rough }; guard let p = n.parent else { throw Refusal.instance }; let t = n.toPage; guard abs(t.a * t.d - t.b * t.c) > 1e-12 else { return nil }; let own = t.inverted()
    var q = try points(of: n); let base = n.p.transform ?? .identity, closing = n.p.allFills.contains(where: \.visible); guard let r = q.net.cut(from: a.applying(own), to: b.applying(own), closing: closing) else { return nil }
    // The corners of a cut are sharp, whatever the others are.
    if q.look.radius > 0 || !q.look.radii.isEmpty { try restyle(&q, r.new.sorted(), radius: 0) }
    guard !r.loose.isEmpty else { let (st, m) = try setPoints(n, Settled(q)); return (st, m, nil) }
    var rest = q, off = q; rest.net = q.net.only(Set(q.net.pieces.indices).subtracting(r.loose)); off.net = q.net.only(r.loose); try restyle(&rest, []); var left = n, loose: Node!
    let st = try recorded { left = try setPoints(n, Settled(rest)).1; _ = try step { s in try fitted(p, s) { loose = try piece(off, like: left, base, above: left, s); try recombine(around: [p], s) } } }
    return (st, left, loose) }

  /// How many paths a vector would fall into, or why it can't.
  public func pathCount(_ n: Node) -> Int { guard n.p.type == "VECTOR", !n.insideInstance, let q = try? points(of: n) else { return 0 }; return q.net.paths(filled: n.p.allFills.contains(where: \.visible)).count }
  /// Takes vectors apart into the paths they are made of. Each becomes a layer of its own in the same place, with the same look.
  public func split(_ nodes: [Node]) throws -> (Step, [Node]) {
    let l = tops(nodes).filter { $0.p.type == "VECTOR" }; guard !l.isEmpty else { throw Refusal(message: "Select a vector to split") }
    let all = try l.map { n -> (n: Node, q: Shape, parts: [Network]) in if let o = obstacle(n) { throw o }; if isRough(n) { throw Refusal.rough }; guard n.parent != nil else { throw Refusal.instance }; let q = try points(of: n); return (n, q, q.net.paths(filled: n.p.allFills.contains(where: \.visible))) }
    guard all.contains(where: { $0.parts.count > 1 }) else { throw Refusal(message: l.count == 1 ? "This vector is a single path" : "These vectors are single paths") }; guard all.reduce(0, { $0 + $1.parts.count }) <= 2000 else { throw Refusal(message: "There are too many paths here to split") }; var out: [Node] = []
    let st = try recorded { for (n, q, parts) in all { out.append(n); guard parts.count > 1, let p = n.parent else { continue }; let base = n.p.transform ?? .identity
      var first = q; first.net = parts[0]; try restyle(&first, []); _ = try setPoints(n, Settled(first))
      _ = try step { s in try fitted(p, s) { var last = n; for w in parts.dropFirst() { var x = q; x.net = w; last = try piece(x, like: n, base, above: last, s); out.append(last) }; try recombine(around: [p], s) } } } }
    return (st, out) }
}
