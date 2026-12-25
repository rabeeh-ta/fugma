import Foundation
import CoreGraphics
import simd

/// Changing the points of a shape. Nothing here knows about layers or files.
extension Network {
  /// How much each of the four points of a curve counts at `t`, and the place there.
  static func weights(_ t: Float) -> SIMD4<Float> { let r = 1 - t; return SIMD4(r * r * r, 3 * r * r * t, 3 * r * t * t, t * t * t) }
  static func on(_ a: SIMD2<Float>, _ c: SIMD2<Float>, _ d: SIMD2<Float>, _ b: SIMD2<Float>, _ t: Float) -> SIMD2<Float> { let w = weights(t); var p: SIMD2<Float> = a * w.x; p += c * w.y; p += d * w.z; p += b * w.w; return p }
  /// Pieces that meet at a point, and whether the point is their start.
  public func ways(_ p: Int) -> [(piece: Int, starts: Bool)] { pieces.indices.flatMap { i in let s = pieces[i]; return (s.a == p ? [(i, true)] : []) + (s.b == p ? [(i, false)] : []) } }
  /// The same for many points at once, in one pass.
  public func ways(all l: [Int]) -> [Int: [(piece: Int, starts: Bool)]] { var o: [Int: [(piece: Int, starts: Bool)]] = [:]; for p in l { o[p] = [] }; for (i, s) in pieces.enumerated() { o[s.a]?.append((i, true)); o[s.b]?.append((i, false)) }; return o }
  /// Points that only one line reaches.
  public func isEnd(_ p: Int) -> Bool { var n = 0; for s in pieces { if s.a == p { n += 1 }; if s.b == p { n += 1 } }; return n < 2 }
  public var ends: [Int] { var n = [Int](repeating: 0, count: points.count); for s in pieces { n[s.a] += 1; n[s.b] += 1 }; return points.indices.filter { n[$0] < 2 } }
  /// Those of the points that no handle leaves.
  public func sharp(_ l: [Int]) -> Set<Int> { var o = Set(l); for s in pieces { if s.out != .zero { o.remove(s.a) }; if s.into != .zero { o.remove(s.b) } }; return o }
  public func handle(_ i: Int, _ starts: Bool) -> SIMD2<Float> { starts ? pieces[i].out : pieces[i].into }
  mutating func set(_ i: Int, _ starts: Bool, _ v: SIMD2<Float>) { if starts { pieces[i].out = v } else { pieces[i].into = v } }

  /// Moves one end of a handle. With `mirror` 1 the handle on the other side keeps the same line, with 2 also the same length.
  public mutating func turn(_ i: Int, _ starts: Bool, to v: SIMD2<Float>, mirror: Int, meets: [(piece: Int, starts: Bool)]? = nil) {
    set(i, starts, v); let p = starts ? pieces[i].a : pieces[i].b; guard mirror > 0 else { return }
    let l = (meets ?? ways(p)).filter { !($0.piece == i && $0.starts == starts) }; guard l.count == 1, let o = l.first else { return }
    let long = simd_length(v), was = simd_length(handle(o.piece, o.starts)); guard long > 0 else { if mirror == 2 { set(o.piece, o.starts, .zero) }; return }
    set(o.piece, o.starts, -v * (mirror == 2 ? 1 : was / long))
  }
  /// Gives corners handles, or takes them away.
  public mutating func bend(_ list: [Int], _ round: Bool) {
    let all = ways(all: list); for p in list { let l = all[p]!; guard round else { for w in l { set(w.piece, w.starts, .zero) }; continue }
      let near = l.map { points[pieces[$0.piece].other(p)].at - points[p].at }
      if l.count == 2 { let d = near[0] - near[1], long = simd_length(d); guard long > 0 else { continue }; for (k, w) in l.enumerated() { set(w.piece, w.starts, d / long * simd_length(near[k]) / 3 * (k == 0 ? 1 : -1)) } }
      else { for (k, w) in l.enumerated() { set(w.piece, w.starts, near[k] / 3) } } }
  }

  /// Puts a point on a piece, `t` of the way along, without changing the shape. Returns the point.
  public mutating func split(_ i: Int, _ t: Float) -> Int {
    let s = pieces[i], a = points[s.a].at, b = points[s.b].at, n = points.count, new = pieces.count; var one = s, two = s; one.b = n; two.a = n
    func mix(_ p: SIMD2<Float>, _ q: SIMD2<Float>) -> SIMD2<Float> { p + (q - p) * t }
    if s.isStraight { points.append(Point(at: mix(a, b))) } else {
      let c = a + s.out, d = b + s.into, x = mix(a, c), y = mix(c, d), z = mix(d, b), u = mix(x, y), v = mix(y, z), m = mix(u, v); points.append(Point(at: m))
      one.out = x - a; one.into = u - m; two.out = v - m; two.into = z - b }
    // A run goes through the piece one way or the other.
    for k in areas.indices { for j in areas[k].loops.indices { let l = areas[k].loops[j]; guard l.contains(i), let c = corners(l) else { continue }
      areas[k].loops[j] = zip(l, c).flatMap { q, from in q != i ? [q] : from == s.a ? [i, new] : [new, i] } } }
    pieces[i] = one; pieces.append(two); return n
  }
  /// The place on the lines nearest to a point: which piece, how far along it, and how far away.
  public func nearest(_ p: SIMD2<Float>, within reach: Float) -> (piece: Int, t: Float, away: Float)? {
    var best: (Int, Float, Float)?, least = reach
    for (i, s) in pieces.enumerated() { let a = points[s.a].at, b = points[s.b].at
      func look(_ u: SIMD2<Float>, _ v: SIMD2<Float>, _ from: Float, _ to: Float) { let d = v - u, l = simd_length_squared(d), t = l > 0 ? min(max(simd_dot(p - u, d) / l, 0), 1) : 0, off = simd_length(u + d * t - p); if off < least { least = off; best = (i, from + (to - from) * t, off) } }
      if s.isStraight { look(a, b, 0, 1); continue }
      let c = a + s.out, d = b + s.into, lo = simd_min(simd_min(a, b), simd_min(c, d)) - least, hi = simd_max(simd_max(a, b), simd_max(c, d)) + least
      if p.x < lo.x || p.y < lo.y || p.x > hi.x || p.y > hi.y { continue }
      var u = a; for k in 1...24 { let t = Float(k) / 24, v = Self.on(a, c, d, b, t); look(u, v, t - 1 / 24, t); u = v } }
    return best }

  /// Takes points away. Mended, the lines on both sides become one; otherwise they go too and leave a gap.
  public mutating func remove(_ list: Set<Int>, mend: Bool) {
    var gone = Set<Int>(), mended = gone, by = ways(all: Array(points.indices))
    for p in list.sorted() { let l = by[p]!.filter { !gone.contains($0.piece) }
      guard mend, l.count == 2, l[0].piece != l[1].piece else { gone.formUnion(l.map(\.piece)); continue }
      let i = l[0].piece, j = l[1].piece, a = pieces[i].other(p), b = pieces[j].other(p), h = handle(i, l[0].starts), k = handle(j, l[1].starts); var o = handle(i, !l[0].starts), e = handle(j, !l[1].starts)
      // Where the line ran smoothly through the point, the handles further out get back the length they had before it was put there.
      let x = simd_length(h), y = simd_length(k); if x > 0, y > 0, simd_dot(h, k) < -0.98 * x * y { let t = x / (x + y); o /= max(t, 0.05); e /= max(1 - t, 0.05) }
      var s = pieces[i]; if l[0].starts { s = Piece(style: s.style, a: b, out: e, b: a, into: o) } else { s = Piece(style: s.style, a: a, out: o, b: b, into: e) }
      pieces[i] = s; gone.insert(j); mended.insert(j); for q in Set([a, b]) { by[q]!.removeAll { $0.piece == i || $0.piece == j }; if s.a == q { by[q]!.append((i, true)) }; if s.b == q { by[q]!.append((i, false)) } }
      if a == b, s.isStraight { gone.insert(i) } }
    if !mended.isEmpty { for n in areas.indices { for m in areas[n].loops.indices { areas[n].loops[m].removeAll(where: mended.contains) } } }
    drop(gone, points: list)
  }
  /// Takes one piece away, so its run is open there.
  public mutating func remove(piece i: Int) { drop([i], points: []) }
  private mutating func drop(_ gone: Set<Int>, points dead: Set<Int>) {
    for n in areas.indices { areas[n].loops.removeAll { l in l.isEmpty || l.contains(where: gone.contains) || (l.count == 2 && l.allSatisfy { pieces[$0].isStraight }) } }; areas.removeAll { $0.loops.isEmpty }
    var map = [Int](repeating: -1, count: pieces.count), kept: [Piece] = []; kept.reserveCapacity(pieces.count); for (i, s) in pieces.enumerated() where !gone.contains(i) { map[i] = kept.count; kept.append(s) }
    var used = [Bool](repeating: false, count: points.count); for s in kept { used[s.a] = true; used[s.b] = true }
    // A point on its own is only kept when it is the last one, as while drawing.
    var place = [Int](repeating: -1, count: points.count), rest: [Point] = []; for (i, p) in points.enumerated() where used[i] || (kept.isEmpty && !dead.contains(i) && rest.isEmpty) { place[i] = rest.count; rest.append(p) }
    pieces = kept.map { var s = $0; s.a = place[s.a]; s.b = place[s.b]; return s }; points = rest
    for n in areas.indices { for m in areas[n].loops.indices { areas[n].loops[m] = areas[n].loops[m].map { map[$0] } } }
  }

  /// The way with the fewest pieces from one point to another.
  private func way(_ a: Int, _ b: Int) -> [Int]? {
    if a == b { return [] }; var by: [Int: [Int]] = [:]; for (i, s) in pieces.enumerated() { by[s.a, default: []].append(i); by[s.b, default: []].append(i) }
    var from: [Int: Int] = [:], todo = [a], k = 0; var seen: Set<Int> = [a]
    while k < todo.count { let p = todo[k]; k += 1; for i in by[p] ?? [] { let q = pieces[i].other(p); guard seen.insert(q).inserted else { continue }; from[q] = i
      if q == b { var l: [Int] = [], at = b; while at != a { let i = from[at]!; l.append(i); at = pieces[i].other(at) }; return l.reversed() }; todo.append(q) } }
    return nil }
  /// Draws a line between two points. When that closes a run, what lies inside is filled.
  @discardableResult public mutating func connect(_ a: Int, _ b: Int, out: SIMD2<Float> = .zero, into: SIMD2<Float> = .zero, fill: Bool = true) -> Int {
    let round = way(a, b), i = pieces.count; pieces.append(Piece(a: a, out: out, b: b, into: into))
    if fill, let l = round, l.count > 1 || (l.count == 1 && !(pieces[l[0]].isStraight && pieces[i].isStraight)) || (l.isEmpty && !pieces[i].isStraight) { areas.append(Area(style: areas.first?.style ?? 0, loops: [l + [i]])) }
    return i }
  /// Makes two points one. The first goes, the second stays where it is.
  public mutating func join(_ p: Int, to q: Int) {
    guard p != q else { return }; let l = way(p, q)
    // Pieces between just these two shrink to nothing.
    let gone = Set(pieces.indices.filter { [pieces[$0].a, pieces[$0].b].sorted() == [p, q].sorted() && pieces[$0].isStraight })
    let closes = l.map { $0.count > 1 && gone.isEmpty && !areas.contains { a in a.loops.contains { Set($0) == Set(l!) } } } ?? false
    for i in gone { for n in areas.indices { for m in areas[n].loops.indices { areas[n].loops[m].removeAll { $0 == i } } } }
    for i in pieces.indices { if pieces[i].a == p { pieces[i].a = q }; if pieces[i].b == p { pieces[i].b = q } }
    if closes, let l { areas.append(Area(style: areas.first?.style ?? 0, loops: [l])) }; drop(gone, points: [p]) }
  /// Parts the lines that meet at a point, so that a closed run is open there. Returns the new point.
  public mutating func cut(_ p: Int) -> Int? {
    let l = ways(p); guard l.count > 1 else { return nil }; let cut = Set(l.map(\.piece)); areas = areas.compactMap { a in var a = a; a.loops.removeAll { !cut.isDisjoint(with: $0) }; return a.loops.isEmpty ? nil : a }
    let n = points.count; points.append(points[p]); let w = l.last!; if w.starts { pieces[w.piece].a = n } else { pieces[w.piece].b = n }; return n }

  public mutating func transform(_ t: CGAffineTransform) {
    let x = SIMD2(Float(t.a), Float(t.b)), y = SIMD2(Float(t.c), Float(t.d)), o = SIMD2(Float(t.tx), Float(t.ty)); func m(_ v: SIMD2<Float>) -> SIMD2<Float> { x * v.x + y * v.y }
    for i in points.indices { points[i].at = m(points[i].at) + o }; for i in pieces.indices where !pieces[i].isStraight { pieces[i].out = m(pieces[i].out); pieces[i].into = m(pieces[i].into) } }
  public mutating func add(_ n: Network) { let p = points.count, s = pieces.count; points += n.points; pieces += n.pieces.map { var q = $0; q.a += p; q.b += p; return q }; areas += n.areas.map { var a = $0; a.loops = a.loops.map { $0.map { $0 + s } }; return a } }

  /// The points of an outline. Every part is closed when it is to be `filled`.
  public init(_ path: CGPath, evenOdd: Bool = false, filled: Bool = true) {
    self.init(); var loops: [[Int]] = [], from = -1, at = -1, first = 0
    func f(_ p: CGPoint) -> SIMD2<Float> { SIMD2(Float(p.x), Float(p.y)) }
    let box = path.boundingBoxOfPath, off = Float(max(box.width, box.height, 1)) * 1e-6; var start = SIMD2<Float>.zero, now = start, net = self
    func begin() { if from < 0 { from = net.points.count; net.points.append(Point(at: start)); at = from; first = net.pieces.count } }
    func go(_ q: CGPoint, _ c: CGPoint?, _ d: CGPoint?) { let e = f(q); let o = c.map { f($0) - now } ?? .zero, i = d.map { f($0) - e } ?? .zero
      if simd_length(e - now) <= off, simd_length(o) <= off, simd_length(i) <= off { return }; begin(); let b = net.points.count; net.points.append(Point(at: e)); net.pieces.append(Piece(a: at, out: o, b: b, into: i)); at = b; now = e }
    func end(_ close: Bool) { defer { from = -1 }; guard from >= 0 else { return }; var n = net.pieces.count - first; guard n > 0 else { net.points.removeLast(); return }; guard close || filled else { return }
      if simd_length(now - start) <= off { net.points.removeLast(); net.pieces[net.pieces.count - 1].b = from } else { net.pieces.append(Piece(a: at, b: from)); n += 1 }
      if n > 1 || !net.pieces[first].isStraight { loops.append(Array(first..<first + n)) } }
    path.applyWithBlock { e in let q = e.pointee.points
      switch e.pointee.type {
      case .moveToPoint: end(false); start = f(q[0]); now = start
      case .addLineToPoint: go(q[0], nil, nil)
      case .addQuadCurveToPoint: let a = CGPoint(x: CGFloat(now.x), y: CGFloat(now.y)); go(q[1], Curve.mix(a, q[0], 2 / 3), Curve.mix(q[1], q[0], 2 / 3))
      case .addCurveToPoint: go(q[2], q[0], q[1])
      case .closeSubpath: end(true); now = start
      @unknown default: break } }
    end(false); if !loops.isEmpty { net.areas = [Area(evenOdd: evenOdd, loops: loops)] }; self = net
  }
  /// Points evenly around the middle of a box, the first at the top. With `inner` a star, whose inner points lie that far out.
  public init(around z: CGSize, count: Int, inner: CGFloat? = nil) {
    self.init(); let n = max(count, 3) * (inner == nil ? 1 : 2)
    for i in 0..<n { let t = CGFloat(i) / CGFloat(n) * 2 * .pi, r = inner != nil && i % 2 == 1 ? inner! : 1; points.append(Point(at: SIMD2(Float(z.width / 2 * (1 + r * sin(t))), Float(z.height / 2 * (1 - r * cos(t)))))) }
    pieces = (0..<n).map { Piece(a: $0, b: ($0 + 1) % n) }; areas = [Area(loops: [Array(0..<n)])] }

  /// A smooth line through points drawn by hand, with far fewer points. `slack` is how far it may lie from them.
  /// `leaves` and `arrives` say which way it goes at its ends, away from each of them, where that is known better than the points tell.
  public init(drawn l: [CGPoint], slack: CGFloat, leaves: SIMD2<Float>? = nil, arrives: SIMD2<Float>? = nil) {
    self.init(); let q = l.map { SIMD2(Float($0.x), Float($0.y)) }; guard q.count > 1 else { points = q.map { Point(at: $0) }; return }
    func unit(_ v: SIMD2<Float>) -> SIMD2<Float> { let n = simd_length(v); return n > 0 ? v / n : .zero }
    points = [Point(at: q[0])]; var net = self
    func way(_ i: Int, _ d: Int) -> SIMD2<Float> { var k = i + d; while q.indices.contains(k), simd_length(q[k] - q[i]) < Float(slack) * 2, q.indices.contains(k + d) { k += d }; return q.indices.contains(k) ? unit(q[k] - q[i]) : .zero }
    // The usual way of fitting curves (Schneider): try one, and where it is furthest off, make two of it.
    func fit(_ a: Int, _ b: Int, _ u: SIMD2<Float>, _ v: SIMD2<Float>, _ depth: Int) {
      let p = q[a], e = q[b]; func put(_ o: SIMD2<Float>, _ i: SIMD2<Float>) { net.points.append(Point(at: e)); net.pieces.append(Piece(a: net.points.count - 2, out: o, b: net.points.count - 1, into: i)) }
      let far = simd_length(e - p); if b - a < 2 { put(u * far / 3, v * far / 3); return }
      var t: [Float] = [0]; for i in a + 1...b { t.append(t.last! + simd_length(q[i] - q[i - 1])) }; let all = t.last!; if all <= 0 { put(.zero, .zero); return }; t = t.map { $0 / all }
      var o = SIMD2<Float>.zero, n = o, worst: Float = 0, at = (a + b) / 2
      for round in 0..<4 { var c00: Float = 0, c01: Float = 0, c11: Float = 0, x0: Float = 0, x1: Float = 0
        for i in t.indices { let w = Self.weights(t[i]), h: SIMD2<Float> = u * w.y, k: SIMD2<Float> = v * w.z
          var r: SIMD2<Float> = q[a + i]; r -= p * (w.x + w.y); r -= e * (w.z + w.w)
          c00 += simd_dot(h, h); c01 += simd_dot(h, k); c11 += simd_dot(k, k); x0 += simd_dot(h, r); x1 += simd_dot(k, r) }
        let det: Float = c00 * c11 - c01 * c01, sure = abs(det) > 1e-9, least: Float = far * 1e-3, most: Float = all * 2
        var l0: Float = 0, l1: Float = 0; if sure { l0 = (x0 * c11 - x1 * c01) / det; l1 = (c00 * x1 - c01 * x0) / det }
        if l0 < least || l1 < least || l0 > most || l1 > most { l0 = far / 3; l1 = l0 }
        o = u * l0; n = v * l1; worst = 0; let c: SIMD2<Float> = p + o, d: SIMD2<Float> = e + n
        for i in t.indices.dropFirst().dropLast() { let s = t[i], r: Float = 1 - s, w: SIMD2<Float> = Self.on(p, c, d, e, s) - q[a + i], off = simd_length(w); if off > worst { worst = off; at = a + i }
          if round < 3 { var m: SIMD2<Float> = (c - p) * (3 * r * r); m += (d - c) * (6 * r * s); m += (e - d) * (3 * s * s); let l = simd_length_squared(m); if l > 0 { t[i] = min(max(s - simd_dot(w, m) / l, 0), 1) } } }
        if worst <= Float(slack) { break } }
      if worst <= Float(slack) || depth > 24 { put(o, n); return }
      let m = unit(way(at, -1) - way(at, 1)); fit(a, at, u, m == .zero ? way(at, -1) : m, depth + 1); fit(at, b, m == .zero ? way(at, 1) : -m, v, depth + 1) }
    fit(0, q.count - 1, leaves ?? way(0, 1), arrives ?? way(q.count - 1, -1), 0); self = net }
}
