import Foundation
import CoreGraphics
import simd

/// One part of what several shapes make together where they lie over each other. No line of any of them runs through it.
public struct BuildPart {
  /// On the page. `shown` has the corners as round as they are.
  public let path: CGPath, shown: CGPath, box: CGRect, size: CGFloat
  /// The shapes it belongs to, from the one at the bottom to the one on top.
  public let from: [Int]
  let spot: CGPoint, lines: Set<Int>
  public func contains(_ p: CGPoint) -> Bool { box.contains(p) && path.contains(p) }
}
/// The Shape builder tool: https://help.figma.com/hc/en-us/articles/31616004109847
/// The lines of all shapes are divided where they meet and become one drawing, whose closed parts are what can be taken. What comes of it is put together from the same lines again,
/// so an outline has no points but those that were there and those where lines cross.
public struct Builder: @unchecked Sendable {
  public let shapes: [Shape], places: [CGAffineTransform], parts: [BuildPart]
  /// One of the lines of the shapes, on the page as seen from `origin`.
  private struct Line { let curve: Curve, box: CGRect, long: CGFloat, shape: Int, piece: Int }
  /// Which part of a line something is, on the way from its own start to its own end.
  private struct Source { let line: Int; var from: CGFloat, to: CGFloat }
  /// A line or a part of one between two points of the drawing. Lines of several shapes can lie on each other. Without any it is straight.
  private struct Stretch { var a: Int, b: Int, of: [Source] }
  private let lines: [Line], near: CGFloat, origin: CGPoint
  /// The drawing: its points, which corners of which shapes they are, its stretches, and the parts beside each.
  private let at: [CGPoint], corners: [[(shape: Int, point: Int)]], stretches: [Stretch], beside: [[Int]]

  /// The shapes from the bottom up, each with the way from its own units to the page. Touches nothing of the file, so it can run beside the main thread.
  public init(_ l: [(Shape, CGAffineTransform)]) {
    let one = CGSize(width: 1, height: 1), plain = StrokeLook(); func box(_ i: Int) -> CGRect { l[i].0.net.box(of: Set(l[i].0.net.points.indices))?.applying(l[i].1) ?? .null }
    let whole = l.indices.reduce(CGRect.null) { $0.union(box($1)) }, o = whole.isNull ? .zero : whole.origin, near = whole.isNull ? 1e-4 : max(whole.width, whole.height, 1e-3) * 2e-5; origin = o; self.near = near; shapes = l.map(\.0); places = l.map(\.1)
    let ways = l.map { $0.1.concatenating(.init(translationX: -o.x, y: -o.y)) }; var lines: [Line] = []
    for (i, q) in l.enumerated() { for k in q.0.net.pieces.indices { let c = q.0.net.curve(k, one, from: q.0.net.pieces[k].a).moved(ways[i]); lines.append(Line(curve: c, box: c.box, long: max(c.length, 1e-9), shape: i, piece: k)) } }; self.lines = lines
    // Where the lines meet.
    var cuts = [[CGFloat]](repeating: [0, 1], count: lines.count); let order = lines.indices.sorted { lines[$0].box.minX < lines[$1].box.minX }
    for (n, i) in order.enumerated() { let a = lines[i], b = a.box.insetBy(dx: -near, dy: -near); for j in order[(n + 1)...] { guard lines[j].box.minX <= b.maxX else { break }; guard lines[j].box.minY <= b.maxY, lines[j].box.maxY >= b.minY else { continue }
      for (t, u) in a.curve.meets(lines[j].curve, near) { cuts[i].append(t); cuts[j].append(u) } } }
    // The points, one for all that lie in the same place.
    var at: [CGPoint] = [], corners: [[(shape: Int, point: Int)]] = [], grid: [SIMD2<Int>: [Int]] = [:], net = Network(); let cell = near * 4; func seat(_ p: CGPoint) -> SIMD2<Int> { SIMD2(Int((p.x / cell).rounded(.down)), Int((p.y / cell).rounded(.down))) }
    func point(_ p: CGPoint) -> Int { let c = seat(p); for x in -1...1 { for y in -1...1 { for k in grid[SIMD2(c.x + x, c.y + y)] ?? [] where hypot(at[k].x - p.x, at[k].y - p.y) < near * 2 { return k } } }; at.append(p); net.points.append(.init(at: SIMD2(Float(p.x), Float(p.y)))); corners.append([]); grid[c, default: []].append(at.count - 1); return at.count - 1 }
    var stretches: [Stretch] = [], known: [SIMD2<Int>: [Int]] = [:]
    for q in lines { let s = shapes[q.shape].net.pieces[q.piece]; for (t, p) in [(CGFloat(0), s.a), (1, s.b)] { let i = point(t == 0 ? q.curve.a : q.curve.b); if !corners[i].contains(where: { $0.shape == q.shape && $0.point == p }) { corners[i].append((q.shape, p)) } } }
    for (k, q) in lines.enumerated() { let ts = cuts[k].sorted(); var last: (t: CGFloat, p: Int) = (0, point(q.curve.a))
      for t0 in ts.dropFirst() where t0 > last.t { let t = t0 < 1 && q.curve.part(t0, 1).reach < near * 8 ? 1 : t0, p = point(t == 1 ? q.curve.b : q.curve.at(t)), part = q.curve.part(last.t, t); if p == last.p, part.reach < near * 8 { continue }; let mid = part.at(0.5), key = SIMD2(min(p, last.p), max(p, last.p)), (from, a) = last; last = (t, p)
        // A line that runs along another one is the same line here.
        if let m = (known[key] ?? []).first(where: { m in let c = net.curve(m, one, from: net.pieces[m].a), o = c.at(c.nearest(mid)); return hypot(o.x - mid.x, o.y - mid.y) < near * 3 }) { let same = stretches[m].a == a; stretches[m].of.append(same ? Source(line: k, from: from, to: t) : Source(line: k, from: t, to: from)); continue }
        func f(_ v: CGPoint, _ w: CGPoint) -> SIMD2<Float> { part.straight ? .zero : SIMD2(Float(v.x - w.x), Float(v.y - w.y)) }; known[key, default: []].append(stretches.count); stretches.append(Stretch(a: a, b: p, of: [Source(line: k, from: from, to: t)])); net.pieces.append(.init(a: a, out: f(part.c, part.a), b: p, into: f(part.d, part.b))) } }
    self.at = at; self.corners = corners; self.stretches = stretches
    // What each shape covers, and with the corners it shows.
    func areas(_ i: Int, _ look: StrokeLook) -> [(CGPath, CGPathFillRule)] { let n = l[i].0.net; var t = ways[i]; return (n.areas.isEmpty ? n.regions(look).map { ($0.path, .winding) } : n.areas.map { (n.fill($0, one, look), $0.evenOdd ? .evenOdd : .winding) }).compactMap { p, r in p.copy(using: &t).map { ($0, r) } } }
    let fills = l.indices.map { areas($0, plain) }, round = l.indices.map { i -> CGPath? in guard l[i].0.look.radius > 0 || !l[i].0.look.radii.isEmpty else { return nil }; return areas(i, l[i].0.look).reduce(CGMutablePath() as CGPath) { $0.union($1.0.normalized(using: $1.1)) } }
    var back = CGAffineTransform(translationX: o.x, y: o.y), parts: [BuildPart] = []
    for r in net.regions(plain) { guard let p = r.path.inside() else { continue }; let from = l.indices.filter { fills[$0].contains { $0.0.contains(p, using: $0.1) } }; guard !from.isEmpty else { continue }
      let shown = from.reduce(r.path) { q, i in round[i].map { q.intersection($0) } ?? q }; parts.append(BuildPart(path: r.path.copy(using: &back) ?? r.path, shown: shown.copy(using: &back) ?? shown, box: r.box.offsetBy(dx: o.x, dy: o.y), size: r.size, from: from, spot: p, lines: r.lines)) }
    self.parts = parts; var beside = [[Int]](repeating: [], count: stretches.count); for (k, p) in parts.enumerated() { for i in p.lines { beside[i].append(k) } }; self.beside = beside }
  /// The part under a place.
  public func part(at p: CGPoint) -> Int? { parts.indices.filter { parts[$0].contains(p) }.min { parts[$0].size < parts[$1].size } }

  /// What comes of it: what is left of every shape that changed, without lines when that is nothing, and the new shape in the units of the one it comes from.
  public struct Result: @unchecked Sendable { public var left: [Int: (shape: Shape, made: Settled)] = [:], new: (shape: Shape, made: Settled, from: Int, fill: Data?)? }
  /// Takes these parts out of all shapes. With `keep` they become one new shape, with the look of the shape on top at the first of them. nil when that would change nothing.
  public func take(_ l: [Int], keep: Bool) -> Result? {
    let chosen = Set(l); guard let start = l.first else { return nil }; var r = Result()
    // One part that is a whole shape already is a layer of its own.
    if keep, chosen.count == 1, parts[start].from.count == 1, let i = parts[start].from.first, !parts.indices.contains(where: { $0 != start && parts[$0].from.contains(i) }), stretches.indices.allSatisfy({ k in parts[start].lines.contains(k) || !stretches[k].of.contains { lines[$0.line].shape == i } }) { return nil }
    for i in shapes.indices where chosen.contains(where: { parts[$0].from.contains(i) }) { let q = left(i, chosen); r.left[i] = (q, Settled(q)) }
    if keep, let i = parts[start].from.last { var q = made(chosen, i, parts[start].spot), fill: Data?; guard let style = q.net.areas.first?.style else { return nil }
      // The fill of a region is the fill of the layer it becomes.
      if style != 0 { fill = q.table.first { $0.id == style }?.data; for k in q.net.areas.indices { q.net.areas[k].style = 0 } }; q.tidyTable(); r.new = (q, Settled(q), i, fill) }
    return r }

  /// These stretches as lines and points of shape `i`, in its units. Where a line was only divided by others it is whole again. `whole` says where its own lines are now that are as they were.
  /// With `flat`, points on a straight edge go that are there only because lines met.
  private func drawn(_ l: [Int], _ i: Int, flat: Bool) -> (shape: Shape, whole: [Int: Int]) {
    var all = l.map { stretches[$0] }, gone = Set<Int>(), ends: [Int: [Int]] = [:]; for (k, s) in all.enumerated() { ends[s.a, default: []].append(k); ends[s.b, default: []].append(k) }
    func turned(_ s: Stretch) -> Stretch { Stretch(a: s.b, b: s.a, of: s.of.map { Source(line: $0.line, from: $0.to, to: $0.from) }) }
    func straight(_ s: Stretch) -> Bool { s.of.first.map { lines[$0.line].curve.straight } ?? true }
    func ways(_ c: (shape: Int, point: Int)) -> Int { shapes[c.shape].net.pieces.reduce(0) { $0 + ($1.a == c.point ? 1 : 0) + ($1.b == c.point ? 1 : 0) } }
    for p in ends.keys.sorted() { guard let two = ends[p], two.count == 2, two[0] != two[1] else { continue }; let x = all[two[0]].b == p ? all[two[0]] : turned(all[two[0]]), y = all[two[1]].a == p ? all[two[1]] : turned(all[two[1]]); guard x.a != y.b || x.of.contains(where: { !lines[$0.line].curve.straight }) else { continue }
      var one = Stretch(a: x.a, b: y.b, of: x.of.compactMap { u in y.of.first { $0.line == u.line && abs($0.from - u.to) * lines[u.line].long < near * 4 && ($0.to - $0.from) * (u.to - u.from) > 0 }.map { Source(line: u.line, from: u.from, to: $0.to) } })
      if one.of.isEmpty { guard flat, straight(x), straight(y), x.a != y.b else { continue }; let u = CGPoint(x: at[p].x - at[x.a].x, y: at[p].y - at[x.a].y), v = CGPoint(x: at[y.b].x - at[p].x, y: at[y.b].y - at[p].y); guard u.x * v.x + u.y * v.y > 0, abs(u.x * v.y - u.y * v.x) < near * 2 * hypot(v.x + u.x, v.y + u.y) else { continue }
        // A point somebody put on an edge stays.
        if corners[p].contains(where: { c in ways(c) == 2 && x.of.contains { lines[$0.line].shape == c.shape } && y.of.contains { lines[$0.line].shape == c.shape } }) { continue }; one.of = [] }
      all[two[0]] = one; gone.insert(two[1]); ends[y.b] = ends[y.b]!.map { $0 == two[1] ? two[0] : $0 } }
    let old = shapes[i], back = places[i].inverted(), size = CGSize(width: 1, height: 1), k = sqrt(abs(places[i].a * places[i].d - places[i].b * places[i].c)); var s = old, net = Network(), index: [Int: Int] = [:], whole: [Int: Int] = [:]; net.points = old.net.points
    /// New points are marked until they get a style of their own. A corner of another shape stays as round as it was, one where lines cross is sharp.
    func mark(_ r: CGFloat) -> UInt32 { if abs(r - old.look.radius) < 1e-3 { return 0 }; let mine = s.look.radii.filter { $0.key >= Shape.fresh }; if let m = mine.first(where: { abs($0.value - r) < 1e-3 }) { return m.key }; guard mine.count < 15 else { return 0 }; let id = Shape.fresh + UInt32(mine.count); s.look.radii[id] = r; return id }
    func spot(_ p: Int) -> Int { if let n = index[p] { return n }; if let c = corners[p].first(where: { $0.shape == i }) { index[p] = c.point; return c.point }
      let q = CGPoint(x: at[p].x + origin.x, y: at[p].y + origin.y).applying(back), r = corners[p].first.map { c in let t = places[c.shape]; return shapes[c.shape].radius(of: c.point) * sqrt(abs(t.a * t.d - t.b * t.c)) / k } ?? 0; index[p] = net.points.count; net.points.append(.init(style: mark(r), at: SIMD2(Float(q.x), Float(q.y)))); return net.points.count - 1 }
    for (n, x) in all.enumerated() where !gone.contains(n) { guard let u = x.of.first(where: { lines[$0.line].shape == i }) ?? x.of.first else { net.pieces.append(.init(a: spot(x.a), b: spot(x.b))); continue }
      let q = lines[u.line], mine = q.shape == i, piece = shapes[q.shape].net.pieces[q.piece], on = u.from <= u.to, a = spot(on ? x.a : x.b), b = spot(on ? x.b : x.a), lo = min(u.from, u.to), hi = max(u.from, u.to), own = shapes[q.shape].net.curve(q.piece, size, from: piece.a)
      if mine, lo == 0, hi == 1 { whole[q.piece] = net.pieces.count; net.pieces.append(.init(style: piece.style, a: a, out: piece.out, b: b, into: piece.into)); continue }
      let c = (mine ? own : own.moved(places[q.shape].concatenating(back))).part(lo, hi); func f(_ v: CGPoint, _ w: CGPoint) -> SIMD2<Float> { c.straight ? .zero : SIMD2(Float(v.x - w.x), Float(v.y - w.y)) }; net.pieces.append(.init(style: mine ? piece.style : 0, a: a, out: f(c.c, c.a), b: b, into: f(c.d, c.b))) }
    s.net = net; return (s, whole) }

  /// What is left of a shape.
  private func left(_ i: Int, _ chosen: Set<Int>) -> Shape {
    let old = shapes[i].net, size = CGSize(width: 1, height: 1), plain = StrokeLook(); func mine(_ k: Int) -> Bool { stretches[k].of.contains { lines[$0.line].shape == i } }; func away(_ p: Int) -> Bool { chosen.contains(p) && parts[p].from.contains(i) }; func rest(_ p: Int) -> Bool { !chosen.contains(p) && parts[p].from.contains(i) }
    // Lines stay that lie around another closed part too, also around one without a fill. But the edge of a hole goes with what it was a hole in.
    let lose = Set(stretches.indices.filter { mine($0) && beside[$0].contains(where: away) && !beside[$0].contains(where: rest) }.flatMap { stretches[$0].of.filter { lines[$0.line].shape == i }.map { lines[$0.line].piece } }), spots = parts.indices.filter { parts[$0].from.contains(i) }.map { back(parts[$0].spot, i) }
    let held = Set(old.regions().filter { r in !r.lines.isSubset(of: lose) && !spots.contains { r.contains($0) } }.flatMap(\.lines))
    let stay = stretches.indices.filter { k in let l = beside[k], out = l.contains(where: away); if out, l.contains(where: rest) { return true }; return mine(k) && (!out || stretches[k].of.contains { lines[$0.line].shape == i && held.contains(lines[$0.line].piece) }) }
    let d = drawn(stay, i, flat: false), whole = d.whole; var s = d.shape, net = s.net; let faces = net.regions(plain).compactMap { r in r.path.inside().map { (r, $0) } }.filter { f in let p = f.1.applying(places[i]); return !chosen.contains { parts[$0].contains(p) } }, gone = chosen.filter(away).map { back(parts[$0].spot, i) }
    for a in old.areas { let f = old.fill(a, size, plain), rule: CGPathFillRule = a.evenOdd ? .evenOdd : .winding
      if !gone.contains(where: { f.contains($0, using: rule) }), a.loops.allSatisfy({ $0.allSatisfy { whole[$0] != nil } }) { var b = a; b.loops = a.loops.map { $0.map { whole[$0]! } }; net.areas.append(b) } else { for (r, p) in faces where f.contains(p, using: rule) { net.areas.append(.init(style: a.style, loops: r.loops)) } } }
    s.net = net.tidied([]).net; return s }
  /// All that was taken as one shape. It has the fill of the part it began in.
  private func made(_ chosen: Set<Int>, _ i: Int, _ start: CGPoint) -> Shape {
    var s = drawn(stretches.indices.filter { beside[$0].filter(chosen.contains).count == 1 }, i, flat: true).shape, net = s.net; let style = shapes[i].net.style(at: back(start, i))
    net.areas = net.regions().filter { r in r.path.inside().map { let p = $0.applying(places[i]); return chosen.contains { parts[$0].contains(p) } } ?? false }.map { .init(style: style, loops: $0.loops) }; s.net = net.tidied([]).net; return s }
  /// A place in the drawing in the units of one shape.
  private func back(_ p: CGPoint, _ i: Int) -> CGPoint { CGPoint(x: p.x + origin.x, y: p.y + origin.y).applying(places[i].inverted()) }
}
private extension Curve {
  func moved(_ t: CGAffineTransform) -> Curve { Curve(a: a.applying(t), c: c.applying(t), d: d.applying(t), b: b.applying(t), straight: straight) }
  var box: CGRect { let x = [a.x, c.x, d.x, b.x], y = [a.y, c.y, d.y, b.y]; return CGRect(x: x.min()!, y: y.min()!, width: x.max()! - x.min()!, height: y.max()! - y.min()!) }
  /// At least as long as the curve.
  var reach: CGFloat { hypot(c.x - a.x, c.y - a.y) + hypot(d.x - c.x, d.y - c.y) + hypot(b.x - d.x, b.y - d.y) }
  func part(_ from: CGFloat, _ to: CGFloat) -> Curve { let q = to < 1 ? split(to).0 : self; return from > 0 ? q.split(from / to).1 : q }
  /// How far it can lie beside the straight line between its ends.
  var bow: CGFloat { straight ? 0 : max(hypot(a.x - 2 * c.x + d.x, a.y - 2 * c.y + d.y), hypot(c.x - 2 * d.x + b.x, c.y - 2 * d.y + b.y)) * 0.75 }
  /// How fast and in which direction it goes at a place.
  func speed(_ t: CGFloat) -> CGPoint { if straight { return CGPoint(x: b.x - a.x, y: b.y - a.y) }; let u = 1 - t, k = 3 * u * u, l = 6 * u * t, m = 3 * t * t; return CGPoint(x: k * (c.x - a.x) + l * (d.x - c.x) + m * (b.x - d.x), y: k * (c.y - a.y) + l * (d.y - c.y) + m * (b.y - d.y)) }
  /// Where this one and another meet: places where they cross, ends that lie on the other one. Where one runs along the other, only the ends of that part.
  func meets(_ o: Curve, _ near: CGFloat) -> [(CGFloat, CGFloat)] {
    var out: [(CGFloat, CGFloat)] = []; func far(_ p: CGPoint, _ q: CGPoint) -> CGFloat { hypot(p.x - q.x, p.y - q.y) }
    for t in [CGFloat(0), 1] { let p = t == 0 ? a : b, u = o.nearest(p); if far(o.at(u), p) < near { out.append((t, u)) }; let q = t == 0 ? o.a : o.b, v = nearest(q); if far(at(v), q) < near { out.append((v, t)) } }
    let l = out.sorted { $0.0 < $1.0 }; for (p, q) in Swift.zip(l, l.dropFirst()) where far(at(p.0), at(q.0)) > near * 4 { if [0.25, 0.5, 0.75].allSatisfy({ let m = at(p.0 + (q.0 - p.0) * $0); return far(o.at(o.nearest(m)), m) < near }) { return out } }
    let n = straight ? 1 : 20, m = o.straight ? 1 : 20, x = (0...n).map { at(CGFloat($0) / CGFloat(n)) }, y = (0...m).map { o.at(CGFloat($0) / CGFloat(m)) }
    // The straight stretches they are compared with lie this far beside the curves, so two may cross where the stretches just miss each other.
    let sag = max(bow / CGFloat(n * n), o.bow / CGFloat(m * m)) + near
    for i in 0..<n { let p = x[i], r = CGPoint(x: x[i + 1].x - p.x, y: x[i + 1].y - p.y), x0 = min(p.x, x[i + 1].x) - sag, x1 = max(p.x, x[i + 1].x) + sag, y0 = min(p.y, x[i + 1].y) - sag, y1 = max(p.y, x[i + 1].y) + sag, long = hypot(r.x, r.y)
      for j in 0..<m { let q = y[j], e = y[j + 1]; if min(q.x, e.x) > x1 || max(q.x, e.x) < x0 || min(q.y, e.y) > y1 || max(q.y, e.y) < y0 { continue }; let s = CGPoint(x: e.x - q.x, y: e.y - q.y), k = r.x * s.y - r.y * s.x; let wide = hypot(s.x, s.y); guard abs(k) > 1e-9 * long * wide, k != 0 else { continue }
        let w = CGPoint(x: q.x - p.x, y: q.y - p.y), f = (w.x * s.y - w.y * s.x) / k, g = (w.x * r.y - w.y * r.x) / k, room = sag * 3 * long * wide / abs(k); guard f * long >= -room, (f - 1) * long <= room, g * wide >= -room, (g - 1) * wide <= room else { continue }
        // Both go on to the exact place.
        var t = min(max((CGFloat(i) + f) / CGFloat(n), 0), 1), u = min(max((CGFloat(j) + g) / CGFloat(m), 0), 1)
        if n > 1 || m > 1 { for _ in 0..<12 { let c = at(t), d = o.at(u), v = speed(t), z = o.speed(u), h = v.x * z.y - v.y * z.x; guard abs(h) > 1e-14 else { break }; let dx = d.x - c.x, dy = d.y - c.y; t = min(max(t + (dx * z.y - dy * z.x) / h, 0), 1); u = min(max(u + (dx * v.y - dy * v.x) / h, 0), 1) } }
        if far(at(t), o.at(u)) < near { out.append((t, u)) } } }
    return out }
}
extension Network {
  /// The style of the filled part under a place.
  func style(at p: CGPoint) -> UInt32 { let one = CGSize(width: 1, height: 1); return areas.last { fill($0, one, StrokeLook()).contains(p, using: $0.evenOdd ? .evenOdd : .winding) }?.style ?? 0 }
}
extension Scene {
  /// Puts into the file what the Shape builder made of these layers, as one step. The new layer lies right above the one it comes from; layers nothing is left of go.
  public func build(_ nodes: [Node], _ r: Builder.Result) throws -> (step: Step, left: [Node], new: Node?) {
    for i in Set(r.left.keys).union(r.new.map { [$0.from] } ?? []) { let n = nodes[i]; if let o = obstacle(n) { throw o }; if isRough(n) { throw Refusal.rough }; guard n.parent != nil else { throw Refusal.instance } }
    func ready(_ q: Shape, _ m: Settled) throws -> Settled { var s = q; try settle(&s); return s.same(as: q) && s.look == q.look ? m : Settled(s) }
    var left = nodes, new: Node?; let st = try recorded {
      if let q = r.new { let n = nodes[q.from], p = n.parent!, m = try ready(q.shape, q.made); _ = try step { s in try fitted(p, s) { let k = try piece(m, like: n, n.p.transform ?? .identity, above: n, s); new = k
        if let f = try q.fill.map({ try fields("NodeChange", $0) }), f["fillPaints"] != nil { try patch(k.index, ["fillPaints": f["fillPaints"], "styleIdForFill": f["styleIdForFill"]]); try refresh(k); try redraw(shape: k, m.drawing) }; try recombine(around: [p], s) } } }
      let l = r.left.keys.sorted(), stay = l.filter { !r.left[$0]!.shape.net.pieces.isEmpty }, out = try setPoints(stay.map { (nodes[$0], try ready(r.left[$0]!.shape, r.left[$0]!.made)) }, without: l.filter { r.left[$0]!.shape.net.pieces.isEmpty }.map { nodes[$0] }).1; for (i, n) in Swift.zip(stay, out) { left[i] = n } }
    return (st, left.enumerated().filter { r.left[$0.offset].map { !$0.shape.net.pieces.isEmpty } ?? true }.map(\.element), new) }
}
