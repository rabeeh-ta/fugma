import Foundation
import CoreGraphics
import simd

/// Bending a line by taking hold of it, and what the pencil draws: free lines and straight ones after each other.
extension Network {
  /// The place `t` of the way along a piece.
  public func place(_ i: Int, _ t: Float) -> SIMD2<Float> {
    let s = pieces[i], a = points[s.a].at, b = points[s.b].at; return s.isStraight ? a + (b - a) * t : Self.on(a, a + s.out, b + s.into, b, t) }

  /// Bends a piece so that the place `t` of the way along it moves by `d`. Both handles share the way, the nearer one taking more of it.
  /// `mirror` says how the two handles of a point hang together: the one on the other side follows when it is there.
  /// Where it isn't, the line on that side stays as it is. Those points are returned, since their handles no longer mirror each other.
  @discardableResult public mutating func bow(_ i: Int, at t: Float, by d: SIMD2<Float>, mirror: (Int) -> Int = { _ in 0 }) -> Set<Int> {
    guard d != .zero, pieces.indices.contains(i) else { return [] }; let h = thirds(i), w = Self.weights(min(max(t, 0.05), 0.95)), all = w.y * w.y + w.z * w.z
    return lay(i, h.out + d * (w.y / all), h.into + d * (w.z / all), mirror) }
  /// Gives a straight piece handles that lie on it, so that they can be dragged. It looks the same. False for one that is curved already.
  @discardableResult public mutating func soften(_ i: Int) -> Bool {
    guard pieces.indices.contains(i), pieces[i].isStraight, points[pieces[i].a].at != points[pieces[i].b].at else { return false }
    let h = thirds(i); pieces[i].out = h.out; pieces[i].into = h.into; return true }
  /// The handles of a piece, and for a straight one those that change nothing about it.
  private func thirds(_ i: Int) -> (out: SIMD2<Float>, into: SIMD2<Float>) { let s = pieces[i]; guard s.isStraight else { return (s.out, s.into) }; let d = (points[s.b].at - points[s.a].at) / 3; return (d, -d) }
  private mutating func lay(_ i: Int, _ out: SIMD2<Float>, _ into: SIMD2<Float>, _ mirror: (Int) -> Int) -> Set<Int> {
    var loose = Set<Int>(); let s = pieces[i]
    for (starts, v) in [(true, out), (false, into)] { let p = starts ? s.a : s.b, m = s.a == s.b ? 0 : mirror(p); guard m > 0 else { set(i, starts, v); continue }
      let l = ways(p), other = l.filter { $0.piece != i }
      if other.count == 1, handle(other[0].piece, other[0].starts) != .zero { turn(i, starts, to: v, mirror: m, meets: l) } else { set(i, starts, v); if other.count == 1 { loose.insert(p) } } }
    return loose }

  /// Pulls handles out of a point towards `v`. The line that runs most in that direction gets it, and where just two meet, the other gets the opposite.
  public func pulled(_ p: Int, towards v: SIMD2<Float>) -> [(piece: Int, starts: Bool, side: Float)] {
    let l = ways(p); guard !l.isEmpty else { return [] }
    func along(_ w: (piece: Int, starts: Bool)) -> Float { let s = pieces[w.piece], h = handle(w.piece, w.starts), d = h != .zero ? h : points[s.other(p)].at - points[p].at, n = simd_length(d); return n > 0 ? simd_dot(d, v) / n : 0 }
    let first = l.indices.max { along(l[$0]) < along(l[$1]) }!
    guard l.count == 2 else { return [(piece: l[first].piece, starts: l[first].starts, side: Float(1))] }
    return l.indices.map { i in (piece: l[i].piece, starts: l[i].starts, side: i == first ? Float(1) : Float(-1)) } }

  /// A line of the pencil. Each part begins where the one before it ended; a straight one stays a single straight piece.
  /// The line of a pencil or a brush, looked at with this zoom: what shows while it is drawn and what lands in the file. One that comes back to where it began is closed.
  public init(hand runs: [(points: [CGPoint], straight: Bool)], zoom: CGFloat) {
    self.init(runs: runs, slack: 1.5 / zoom); let all = runs.flatMap(\.points), ruled = runs.contains { $0.straight && $0.points.count > 1 }; guard pieces.count > 1, let a = all.first, let b = all.last else { return }
    if hypot(a.x - b.x, a.y - b.y) * zoom < 10, all.count > 12 || ruled && runs.count > 1 { join(points.count - 1, to: 0) } }
  public init(runs: [(points: [CGPoint], straight: Bool)], slack: CGFloat) {
    self.init()
    for r in runs { guard let a = r.points.first, let b = r.points.last, r.straight ? a != b : r.points.count > 1 else { continue }
      var n = Network(); if r.straight { n.points = [a, b].map { Point(at: SIMD2(Float($0.x), Float($0.y))) }; n.pieces = [Piece(a: 0, b: 1)] } else { n = Network(drawn: r.points, slack: slack) }
      if points.isEmpty { self = n; continue }; let k = points.count - 1; points += n.points.dropFirst(); pieces += n.pieces.map { var q = $0; q.a += k; q.b += k; return q } } }
}
