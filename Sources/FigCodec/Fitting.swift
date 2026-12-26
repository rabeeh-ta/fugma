import Foundation
import CoreGraphics
import simd

/// Making the outline of a shape simpler, and moving it outward or inward.
extension Network {
  /// How sharp a corner has to be to stay one: about 30 degrees.
  private static let sharp: Float = 0.866
  private func way(_ i: Int, _ starts: Bool) -> SIMD2<Float> {
    let s = pieces[i], a = points[s.a].at, b = points[s.b].at, q = starts ? [a, a + s.out, b + s.into, b] : [b, b + s.into, a + s.out, a]
    for p in q.dropFirst() { let d = p - q[0], l = simd_length(d); if l > 1e-6 { return d / l } }; return .zero }

  /// The same lines with fewer points, none of them further than `slack` from where they were. Ends, places where more than two lines meet and corners that stand out by more than that stay.
  /// Nothing gets more points than it had, so what can't be simpler stays as it is.
  /// `smooth` are the new points, whose handles lie in one line.
  public func simplified(slack: CGFloat) -> (net: Network, smooth: [Int]) {
    guard slack > 0 else { return (self, []) }; var smooths: [Int] = []; var old = self; old.nameAreas(); let most = Float(slack), runs = old.runs()
    var out = Network(), at: [Int: Int] = [:], made: [[Int]] = [], home = [(run: Int, at: Int)](repeating: (0, 0), count: old.pieces.count); out.areas = old.areas
    func point(_ i: Int) -> Int { if let k = at[i] { return k }; at[i] = out.points.count; out.points.append(old.points[i]); return out.points.count - 1 }
    for (r, run) in runs.enumerated() { let n = run.pieces.count, loop = run.closed; var mine: [Int] = []; for (k, i) in run.pieces.enumerated() { home[i] = (r, k) }
      func ahead(_ k: Int) -> Bool { let s = old.pieces[run.pieces[k]]; return s.a == run.corners[k] }
      // Along the run, in small steps. `first` says at which of them each piece begins.
      var q: [SIMD2<Float>] = [], first: [Int] = []
      for k in 0..<n { let i = run.pieces[k], s = old.pieces[i], f = ahead(k), a = old.points[f ? s.a : s.b].at, b = old.points[f ? s.b : s.a].at, o = a + (f ? s.out : s.into), e = b + (f ? s.into : s.out); first.append(q.count); q.append(a)
        let long = simd_length(o - a) + simd_length(e - o) + simd_length(b - e), c = s.isStraight ? min(max(Int(simd_length(b - a) / max(most * 4, 1e-6)), 1), 12) : min(max(Int(long / max(most * 2, 1e-6)), 6), 24)
        if c > 1 { for j in 1..<c { let t = Float(j) / Float(c), r = 1 - t; if s.isStraight { q.append(a + (b - a) * t) } else { var p = a * (r * r * r); p += o * (3 * r * r * t); p += e * (3 * r * t * t); q.append(p + b * (t * t * t)) } } } }
      let end = loop ? run.corners[0] : run.corners[n]; q.append(old.points[end].at)
      // Corners that stand out: sharp, and further than the slack from a straight line between their neighbors.
      var fixed = Set<Int>(); let sharp = (loop ? 0 : 1)..<n; var turns = Set<Int>()
      for k in sharp { let p = run.pieces[(k + n - 1) % n], u = -old.way(p, !ahead((k + n - 1) % n)), v = old.way(run.pieces[k], ahead(k)); if simd_dot(u, v) < Self.sharp { turns.insert(k) }; if old.pieces[p].style != old.pieces[run.pieces[k]].style { fixed.insert(k) } }
      func spot(_ k: Int) -> Int { k == n ? q.count - 1 : first[k] }
      func far(_ p: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { let d = b - a, l = simd_length_squared(d); return l < 1e-12 ? simd_length(p - a) : simd_length(p - a - d * min(max(simd_dot(p - a, d) / l, 0), 1)) }
      var stands = [Bool](repeating: false, count: q.count); var work: [(Int, Int)] = []
      // A closed run is measured from the two places that lie furthest apart.
      let seam = loop ? { () -> Int in let m = q.dropLast().reduce(SIMD2<Float>.zero, +) / Float(max(q.count - 1, 1)); let c = turns.isEmpty ? Array(0..<n) : turns.sorted(); return c.max { simd_length(old.points[run.corners[$0]].at - m) < simd_length(old.points[run.corners[$1]].at - m) } ?? 0 }() : 0
      if loop { let l = Array(q.dropLast()), s = first[seam]; q = Array(l[s...] + l[..<s]); q.append(q[0]); let c = l.count; first = first.map { ($0 - s + c) % c } }
      func turn(_ k: Int) -> Int { loop ? (k + seam) % n : k }     // the piece at this place, counted from the seam
      let order = (0...n).map { k in k == n ? q.count - 1 : first[turn(k)] }
      if loop { let half = q.indices.max { simd_length(q[$0] - q[0]) < simd_length(q[$1] - q[0]) } ?? 0; stands[half] = true; work = [(0, half), (half, q.count - 1)] } else { work = [(0, q.count - 1)] }
      while let (a, b) = work.popLast() { guard b - a > 1 else { continue }; var worst: Float = 0, m = a; for i in a + 1..<b { let d = far(q[i], q[a], q[b]); if d > worst { worst = d; m = i } }; if worst > most { stands[m] = true; work.append((a, m)); work.append((m, b)) } }
      // Beside a corner the furthest place can be a step away from it.
      func kept(_ k: Int) -> Bool { let c = order[k]; return (max(c - 1, 0)...min(c + 1, q.count - 1)).contains { stands[$0] } }
      let smooth = loop && !turns.contains(seam); var stops = [0]
      for k in 1..<max(n, 1) where fixed.contains(turn(k)) || turns.contains(turn(k)) && kept(k) { stops.append(k) }; stops.append(n)
      // Between two stops one smooth line.
      let begin = point(run.corners[turn(0) % run.corners.count]); var now = begin
      func bent(_ k: Int) -> Bool { !old.pieces[run.pieces[turn(k)]].isStraight }
      func far(from i: Int, _ d: Int) -> SIMD2<Float> { var k = i + d; while q.indices.contains(k + d), simd_length(q[k] - q[i]) < most * 2 { k += d }; return q[min(max(k, 0), q.count - 1)] }
      // Where a closed line without corners begins it goes straight through.
      let through: SIMD2<Float>? = smooth && n > 1 ? { let s: SIMD2<Float>; if bent(0), bent(n - 1) { s = old.way(run.pieces[turn(0)], ahead(turn(0))) - old.way(run.pieces[turn(n - 1)], !ahead(turn(n - 1))) } else { s = far(from: 0, 1) - far(from: q.count - 1, -1) }; let l = simd_length(s); return l > 1e-6 ? s / l : nil }() : nil
      for (x, y) in Swift.zip(stops, stops.dropFirst()) { let last = y == n, goal = last ? (loop ? begin : point(run.corners[n])) : point(run.corners[turn(y)]), l = Array(q[order[x]...order[y]]), style = old.pieces[run.pieces[turn(x)]].style
        // One that is straight all the way needs no curve.
        let flat = l.allSatisfy { far($0, l[0], l[l.count - 1]) <= min(most, 0.02) || far($0, l[0], l[l.count - 1]) <= most * 0.1 }, closed = goal == now && last
        let u = bent(x) ? old.way(run.pieces[turn(x)], ahead(turn(x))) : nil, v = bent(y - 1) ? old.way(run.pieces[turn(y - 1)], !ahead(turn(y - 1))) : nil
        let new = flat && !closed ? nil : Network(drawn: l.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) }, slack: slack, leaves: x == 0 ? through ?? u : u, arrives: last ? through.map { -$0 } ?? v : v), count = flat && !closed ? 1 : new!.pieces.count
        if count >= y - x || closed && count < 2 {     // no gain: as it was
          for k in x..<y { let i = run.pieces[turn(k)], to = k == y - 1 ? goal : point(run.corners[turn(k + 1)]); var s = old.pieces[i]; if ahead(turn(k)) { s.a = now; s.b = to } else { s.b = now; s.a = to }; mine.append(out.pieces.count); out.pieces.append(s); now = to }; continue }
        guard let new else { var s = Piece(a: now, b: goal); s.style = style; mine.append(out.pieces.count); out.pieces.append(s); now = goal; continue }
        for (j, p) in new.pieces.enumerated() { let to: Int; if j == new.pieces.count - 1 { to = goal } else { to = out.points.count; out.points.append(Point(at: new.points[p.b].at)); smooths.append(to) }; var s = Piece(a: now, out: p.out, b: to, into: p.into); s.style = style; mine.append(out.pieces.count); out.pieces.append(s); now = to } }
      made.append(mine) }
    // The areas go along the same runs, in the direction they did.
    for a in out.areas.indices { out.areas[a].loops = old.areas[a].loops.compactMap { l in
      var way: [(run: Int, steps: [Int])] = []; for i in l { let h = home[i]; if way.last?.run == h.run { way[way.count - 1].steps.append(h.at) } else { way.append((h.run, [h.at])) } }
      if way.count > 1, way.first!.run == way.last!.run { way[0].steps = way.removeLast().steps + way[0].steps }
      return way.flatMap { w -> [Int] in let c = w.steps.count, n = runs[w.run].pieces.count; let back = c > 1 && (w.steps[1] - w.steps[0] + n) % n != 1 && n > 2 || c == 2 && n == 2 && !runs[w.run].closed && w.steps[0] > w.steps[1]
        if c == 1 { return way.count == 1 ? made[w.run] : turned(w.run, among: way.map(\.run)) }; return back ? made[w.run].reversed() : made[w.run] } } }
    // A run of a single piece says nothing of its direction: whichever way makes it meet the one before it.
    func turned(_ r: Int, among l: [Int]) -> [Int] { let k = l.firstIndex(of: r)!, other = made[l[(k + l.count - 1) % l.count]], m = made[r]; guard m.count > 1, let f = m.first else { return m }
      let ends = Set(other.flatMap { [out.pieces[$0].a, out.pieces[$0].b] }); return ends.contains(out.pieces[f].a) ? m : m.reversed() }
    return out.pieces.count == pieces.count ? (self, []) : (out, smooths) }
}

extension Network {
  /// Drops loops that lie nearer to another outline than they should. Where a border is wider than a curve is round it turns inside out, and leaves such loops behind.
  mutating func keep(awayFrom n: Network, by d: CGFloat) {
    let least = Float(d) * 0.98 - 0.02; guard least > 0 else { return }
    func near(_ l: [Int]) -> Bool { let step = max(l.count / 6, 1); return stride(from: 0, to: l.count, by: step).contains { n.nearest(place(l[$0], 0.5), within: least) != nil } }
    let kept = areas.map { a in var a = a; a.loops.removeAll(where: near); return a }.filter { !$0.loops.isEmpty }; guard kept != areas else { return }
    let on = Set(kept.flatMap { $0.loops.joined() }); areas = kept; self = only(on) }
}

/// What can be done to a whole outline with one number.
public enum Remake: Equatable, Sendable {
  /// From 0, nothing, to 1, very simple.
  case simplify(CGFloat)
  /// Outward, or inward with a number below 0. Corners stay square or become round.
  case offset(CGFloat, round: Bool) }

extension Shape {
  /// The size of what the lines go around.
  private var reach: CGFloat { let r = net.lines(CGSize(width: 1, height: 1), StrokeLook()).boundingBoxOfPath; return r.isNull || r.isInfinite ? 0 : hypot(r.width, r.height) }
  /// Whether its outline can be moved: only when something in it is closed.
  public var isClosed: Bool { !net.fills(CGSize(width: 1, height: 1), StrokeLook()).allSatisfy { $0.path.isEmpty } }
  /// The shape as it will be, always worked out from this one. nil when nothing is left of it. Touches nothing of the file, so it can run beside the main thread.
  public func remade(_ m: Remake) -> (shape: Shape, smooth: [Int])? {
    var q = self
    switch m {
    case .simplify(let a): guard a > 0 else { return (self, []) }
      // Up to a twentieth of its size, and finer at the beginning.
      let r = net.simplified(slack: reach * 0.05 * a * a); q.net = r.net; return (q, r.smooth)
    case .offset(let d, let round): guard d != 0 else { return (self, []) }
      let one = CGSize(width: 1, height: 1); var old = net; old.nameAreas(); q.net = Network(); q.look.radius = 0; q.look.radii = [:]; var smooth: [Int] = []
      for a in old.areas { var n = old; n.areas = [a]; guard let f = n.fills(one, look).first, !f.path.isEmpty else { continue }
        let p = f.path.normalized(using: f.evenOdd ? .evenOdd : .winding), edge = p.copy(strokingWithWidth: abs(d) * 2, lineCap: .butt, lineJoin: round ? .round : .miter, miterLimit: 10).normalized(using: .winding), l = d > 0 ? p.union(edge) : p.subtracting(edge); guard !l.isEmpty else { continue }
        var o = Network(l); guard !o.areas.isEmpty else { continue }; o.keep(awayFrom: Network(p), by: abs(d)); guard !o.areas.isEmpty else { continue }; o.areas[0].evenOdd = false; o.areas[0].style = a.style; let r = o.simplified(slack: max(reach * 1e-4, 0.01)), at = q.net.points.count; q.net.add(r.net); smooth += r.smooth.map { $0 + at } }
      return q.net.pieces.isEmpty ? nil : (q, smooth) } }
}

extension Scene {
  /// Gives a shape its simpler or moved outline. A box, an ellipse or a star becomes a vector.
  public func remake(_ n: Node, _ m: Remake) throws -> (Step, Node) {
    try offPath(n); if let o = obstacle(n) { throw o }; if isRough(n) { throw Refusal.rough }; let old = try points(of: n); if case .offset = m, !old.isClosed { throw Refusal(message: "Only closed shapes can be offset") }
    guard var r = old.remade(m) else { throw Refusal(message: "Nothing would be left of this shape") }
    if case .offset = m, old.look.radius > 0 || !old.look.radii.isEmpty { try restyle(&r.shape, Array(r.shape.net.points.indices), radius: 0) }
    try restyle(&r.shape, r.smooth, mirror: 1); return try setPoints(n, Settled(r.shape)) }
}
