import Foundation
import CoreGraphics

/// The points of a vector shape and the lines and curves between them, as the format keeps them. Numbers stay as short as they are in the file,
/// so that what is read and written again is the same to the last byte.
public struct Network: Equatable {
  /// `style` points into the shape's table of exceptions: rounding, line ends and handles that differ for some points.
  public struct Point: Equatable { public var style: UInt32 = 0, at: SIMD2<Float>; public init(style: UInt32 = 0, at: SIMD2<Float>) { self.style = style; self.at = at } }
  /// A line from point `a` to point `b`. Handles are measured from their point; both zero is a straight line.
  public struct Piece: Equatable { public var style: UInt32 = 0, a: Int, out: SIMD2<Float> = .zero, b: Int, into: SIMD2<Float> = .zero
    public init(style: UInt32 = 0, a: Int, out: SIMD2<Float> = .zero, b: Int, into: SIMD2<Float> = .zero) { self.style = style; self.a = a; self.out = out; self.b = b; self.into = into }
    public var isStraight: Bool { out == .zero && into == .zero }
    public func other(_ p: Int) -> Int { p == a ? b : a } }
  /// A filled area: closed runs of pieces. Holes are runs of their own.
  public struct Area: Equatable { public var style: UInt32 = 0, evenOdd = false, loops: [[Int]]; public init(style: UInt32 = 0, evenOdd: Bool = false, loops: [[Int]]) { self.style = style; self.evenOdd = evenOdd; self.loops = loops } }
  public var points: [Point] = [], pieces: [Piece] = [], areas: [Area] = []
  /// Some shapes have one more number after all that, always zero so far. It is kept as it is.
  var rest: [UInt32] = []
  public init() {}

  public init?(_ d: Data) {
    let ok: Bool = d.withUnsafeBytes { raw in
      var at = 0; let end = raw.count
      func u() -> Int? { guard at + 4 <= end else { return nil }; defer { at += 4 }; return Int(raw.loadUnaligned(fromByteOffset: at, as: UInt32.self)) }
      func f() -> Float { defer { at += 4 }; return raw.loadUnaligned(fromByteOffset: at, as: Float.self) }
      guard let n = u(), let m = u(), let k = u(), n * 12 + m * 28 + k * 8 <= end - at else { return false }
      points.reserveCapacity(n); pieces.reserveCapacity(m); areas.reserveCapacity(k)
      for _ in 0..<n { let s = UInt32(u()!); let x = f(); points.append(Point(style: s, at: SIMD2(x, f()))) }
      for _ in 0..<m { let s = UInt32(u()!), a = u()!, x = f(), y = f(), b = u()!, z = f(), w = f(); guard a < n, b < n else { return false }; pieces.append(Piece(style: s, a: a, out: SIMD2(x, y), b: b, into: SIMD2(z, w))) }
      for _ in 0..<k { guard let s = u(), let c = u(), c * 4 <= end - at else { return false }; var l: [[Int]] = []; l.reserveCapacity(c)
        for _ in 0..<c { guard let q = u(), q * 4 <= end - at else { return false }; var r: [Int] = []; r.reserveCapacity(q); for _ in 0..<q { let i = u()!; guard i < m else { return false }; r.append(i) }; l.append(r) }
        areas.append(Area(style: UInt32(s >> 1), evenOdd: s & 1 == 0, loops: l)) }
      while let v = u() { guard v == 0 else { return false }; rest.append(0) }
      return at == end }
    if !ok { return nil }
  }
  public var data: Data {
    var d = Data(); d.reserveCapacity(12 + points.count * 12 + pieces.count * 28 + areas.reduce(0) { $0 + 8 + $1.loops.reduce(0) { $0 + 4 + $1.count * 4 } })
    func u(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }; func f(_ v: SIMD2<Float>) { u(v.x.bitPattern); u(v.y.bitPattern) }
    u(UInt32(points.count)); u(UInt32(pieces.count)); u(UInt32(areas.count))
    for p in points { u(p.style); f(p.at) }
    for s in pieces { u(s.style); u(UInt32(s.a)); f(s.out); u(UInt32(s.b)); f(s.into) }
    for a in areas { u(a.style << 1 | (a.evenOdd ? 0 : 1)); u(UInt32(a.loops.count)); for l in a.loops { u(UInt32(l.count)); for i in l { u(UInt32(i)) } } }
    for v in rest { u(v) }
    return d
  }
}

/// How the points and lines of a shape are to be drawn.
public struct StrokeLook: Equatable { public var weight: CGFloat = 1, align = 0, cap = 0, join = 0, miter: CGFloat = 4, dash: [CGFloat] = [], radius: CGFloat = 0, smooth: CGFloat = 0, rough: Rough?
  /// Exceptions by style number.
  public var caps: [UInt32: Int] = [:], radii: [UInt32: CGFloat] = [:], joins: [UInt32: Int] = [:], smooths: [UInt32: CGFloat] = [:]
  public init() {} }

struct Curve { var a: CGPoint, c: CGPoint, d: CGPoint, b: CGPoint, straight: Bool
  static func mix(_ p: CGPoint, _ q: CGPoint, _ t: CGFloat) -> CGPoint { CGPoint(x: p.x + (q.x - p.x) * t, y: p.y + (q.y - p.y) * t) }
  func split(_ t: CGFloat) -> (Curve, Curve) {
    let m = Self.mix; if straight { let q = m(a, b, t); return (Curve(a: a, c: a, d: q, b: q, straight: true), Curve(a: q, c: q, d: b, b: b, straight: true)) }
    let ab = m(a, c, t), cd = m(c, d, t), db = m(d, b, t), x = m(ab, cd, t), y = m(cd, db, t), q = m(x, y, t)
    return (Curve(a: a, c: ab, d: x, b: q, straight: false), Curve(a: q, c: y, d: db, b: b, straight: false)) }
  func at(_ t: CGFloat) -> CGPoint { split(t).0.b }
  var length: CGFloat { if straight { return hypot(b.x - a.x, b.y - a.y) }; var s: CGFloat = 0, p = a; for i in 1...16 { let q = at(CGFloat(i) / 16); s += hypot(q.x - p.x, q.y - p.y); p = q }; return s }
  /// The part of the way at which this much of the length lies behind.
  func t(after l: CGFloat) -> CGFloat { let all = length; guard all > 0, l < all else { return 1 }; if straight { return l / all }
    var s: CGFloat = 0, p = a; for i in 1...32 { let q = at(CGFloat(i) / 32), d = hypot(q.x - p.x, q.y - p.y); if s + d >= l { return (CGFloat(i - 1) + (l - s) / max(d, 1e-9)) / 32 }; s += d; p = q }; return 1 }
  private static func way(_ p: CGPoint, _ q: CGPoint) -> CGPoint? { let l = hypot(q.x - p.x, q.y - p.y); return l > 1e-6 ? CGPoint(x: (q.x - p.x) / l, y: (q.y - p.y) / l) : nil }
  /// Directions in which the line leaves its start and reaches its end.
  var leaves: CGPoint { Self.way(a, c) ?? Self.way(a, d) ?? Self.way(a, b) ?? .zero }
  var arrives: CGPoint { Self.way(d, b) ?? Self.way(c, b) ?? Self.way(a, b) ?? .zero }
  var back: Curve { Curve(a: b, c: d, d: c, b: a, straight: straight) }
}

extension Network {
  /// One piece as a curve, in the layer's own units.
  func curve(_ i: Int, _ k: CGSize, from: Int) -> Curve {
    let s = pieces[i]; func q(_ v: SIMD2<Float>) -> CGPoint { CGPoint(x: CGFloat(v.x) * k.width, y: CGFloat(v.y) * k.height) }
    let p = points[s.a].at, e = points[s.b].at, c = Curve(a: q(p), c: q(p + s.out), d: q(e + s.into), b: q(e), straight: s.isStraight); return from == s.a ? c : c.back }
  /// The points a closed run goes through, in its order: the start of each piece.
  func corners(_ l: [Int]) -> [Int]? {
    guard let f = l.first else { return nil }; if l.count == 1 { return pieces[f].a == pieces[f].b ? [pieces[f].a] : nil }
    let n = pieces[l[1]], p = pieces[f]; var at = p.b == n.a || p.b == n.b ? p.a : p.b, out: [Int] = []; out.reserveCapacity(l.count)
    for i in l { let s = pieces[i]; guard s.a == at || s.b == at else { return nil }; out.append(at); at = s.other(at) }
    return at == out[0] ? out : nil }
  /// The runs an area is made of. Some files name lines that don't meet; those are filled as if they were closed.
  func chains(_ l: [Int]) -> [(pieces: [Int], corners: [Int], closed: Bool)] {
    if let c = corners(l) { return [(l, c, true)] }; var out: [([Int], [Int], Bool)] = [], i = 0
    while i < l.count { let f = pieces[l[i]]; var at = f.b, c = [f.a, f.b], run = [l[i]]; if i + 1 < l.count { let n = pieces[l[i + 1]]; if f.b != n.a, f.b != n.b, f.a == n.a || f.a == n.b { at = f.a; c = [f.b, f.a] } }; i += 1
      while i < l.count, pieces[l[i]].a == at || pieces[l[i]].b == at { at = pieces[l[i]].other(at); c.append(at); run.append(l[i]); i += 1 }; out.append((run, c, false)) }
    return out }
  /// Runs of pieces that belong together: from each end or crossing to the next, and then the closed ones.
  public func runs(_ only: Set<Int>? = nil) -> [(pieces: [Int], corners: [Int], closed: Bool)] {
    var next = [Int32](repeating: 0, count: points.count + 1); for s in pieces { next[s.a + 1] += 1; next[s.b + 1] += 1 }
    for i in points.indices { next[i + 1] += next[i] }; var fill = next, list = [Int32](repeating: 0, count: pieces.count * 2)
    for (i, s) in pieces.enumerated() { list[Int(fill[s.a])] = Int32(i); fill[s.a] += 1; list[Int(fill[s.b])] = Int32(i); fill[s.b] += 1 }
    func ways(_ p: Int) -> Range<Int> { Int(next[p])..<Int(next[p + 1]) }
    var used = [Bool](repeating: false, count: pieces.count), out: [([Int], [Int], Bool)] = []
    func walk(_ first: Int, _ p: Int) { var l: [Int] = [], c = [p], i = first, at = p
      while true { used[i] = true; l.append(i); at = pieces[i].other(at); c.append(at); let w = ways(at); guard at != p, w.count == 2, let n = w.lazy.map({ Int(list[$0]) }).first(where: { !used[$0] }) else { break }; i = n }
      let closed = at == p && ways(p).count == 2; if closed { c.removeLast() }; out.append((l, c, closed)) }
    for p in points.indices where ways(p).count != 2 { for k in ways(p) where !used[Int(list[k])] { walk(Int(list[k]), p) } }
    for i in pieces.indices where !used[i] { walk(i, pieces[i].a) }
    return out }

  /// Draws a run, with its corners rounded.
  private func draw(_ l: [Int], _ c: [Int], closed: Bool, _ k: CGSize, _ look: StrokeLook, into p: CGMutablePath) {
    var all = zip(l, c).map { curve($0, k, from: $1) }; guard !all.isEmpty else { return }
    let straight = all.map(\.straight), rounded = look.radius > 0 || !look.radii.isEmpty, n = all.count
    guard rounded, n > 1 || closed else {
      p.move(to: all[0].a); for (i, s) in all.enumerated() { if s.straight { if !(closed && i == n - 1) { p.addLine(to: s.b) } } else { p.addCurve(to: s.b, control1: s.c, control2: s.d) } }; if closed { p.closeSubpath() }; return }
    // How much of each piece the rounding at either end takes away.
    var cut = [CGFloat](repeating: 0, count: n), bend = cut, plain = cut; let len = all.map(\.length)
    for i in 0..<n where closed || i < n - 1 { let j = (i + 1) % n, style = points[c[j]].style, r = look.radii[style] ?? look.radius; guard r > 0, i != j else { continue }
      let u = all[i].arrives, v = all[j].leaves, a = abs(atan2(u.x * v.y - u.y * v.x, u.x * v.x + u.y * v.y)); guard a > 0.01, a < .pi - 0.001 else { continue }
      bend[j] = a; plain[j] = r * tan(a / 2); cut[j] = plain[j] * (straight[i] && straight[j] ? 1 + min(max(look.smooths[style] ?? look.smooth, 0), 1) : 1) }
    // Two roundings on one line share it, the larger one getting more.
    let want = cut; for i in 0..<n { let j = (i + 1) % n; if !closed, i == n - 1 { continue }; if cut[j] > 0 { func room(_ s: Int, _ other: Int) -> CGFloat { let o = want[other], m = want[j]; return o + m <= len[s] ? m : len[s] * m / (o + m) }; cut[j] = min(room(i, i), room(j, (j + 1) % n)) } }
    if !closed { cut[0] = 0 }
    for i in 0..<n { let e = (i + 1) % n, end = closed || i < n - 1 ? cut[e] : 0
      if end > 0 { all[i] = all[i].split(all[i].straight ? 1 - end / max(len[i], 1e-9) : 1 - all[i].back.t(after: end)).0 }
      if cut[i] > 0 { let left = len[i] - end; all[i] = all[i].split(all[i].straight ? cut[i] / max(left, 1e-9) : all[i].t(after: cut[i])).1 } }
    p.move(to: all[0].a)
    for i in 0..<n { let s = all[i], e = (i + 1) % n, gone = hypot(s.a.x - s.b.x, s.a.y - s.b.y) < 1e-6
      if !gone { if s.straight { p.addLine(to: s.b) } else { p.addCurve(to: s.b, control1: s.c, control2: s.d) } }
      if closed || i < n - 1, cut[e] > 0 { let q = all[e].a, u = curve(l[i], k, from: c[i]).arrives, v = curve(l[e], k, from: c[e]).leaves, t = plain[e], ease = min(cut[e] / t - 1, 1)
        if ease > 1e-4 {     // a smooth corner eases into its arc on both sides
          let r = t / tan(bend[e] / 2), near = bend[e] * ease / 2, side: CGFloat = u.x * v.y - u.y * v.x < 0 ? -1 : 1, m = r * tan(near / 2), h = 4 / 3 * tan(bend[e] * (1 - ease) / 4) * r
          func turn(_ d: CGPoint, _ a: CGFloat) -> CGPoint { CGPoint(x: d.x * cos(a) - d.y * sin(a), y: d.x * sin(a) + d.y * cos(a)) }; func on(_ p: CGPoint, _ d: CGPoint, _ l: CGFloat) -> CGPoint { CGPoint(x: p.x + d.x * l, y: p.y + d.y * l) }
          let x = turn(u, side * near), y = turn(v, -side * near), a = on(all[i].b, u, cut[e] - t + m), b = on(q, v, -(cut[e] - t + m)), from = on(a, x, m), to = on(b, y, -m)
          p.addCurve(to: from, control1: Curve.mix(all[i].b, a, 2 / 3), control2: a); if ease < 0.9999 { p.addCurve(to: to, control1: on(from, x, h), control2: on(to, y, -h)) }; p.addCurve(to: q, control1: b, control2: Curve.mix(q, b, 2 / 3)); continue }
        let h = 4 / 3 * tan(bend[e] / 4) * cut[e] / tan(bend[e] / 2)
        p.addCurve(to: q, control1: CGPoint(x: s.b.x + u.x * h, y: s.b.y + u.y * h), control2: CGPoint(x: q.x - v.x * h, y: q.y - v.y * h)) } }
    if closed { p.closeSubpath() }
  }

  /// Dashes as these files have them: each line or curve holds a whole number of them, stretched a little to fit, with half a dash at both ends,
  /// so that every corner is covered.
  static func dashed(_ path: CGPath, _ dash: [CGFloat]) -> CGPath {
    let sum = dash.reduce(0, +), out = CGMutablePath(); guard sum > 0, dash.enumerated().contains(where: { $0.offset % 2 == 1 && $0.element > 0 }) else { return path }
    typealias Bit = (kind: CGPathElementType, p: [CGPoint]); var at = CGPoint.zero, begin = at, joined = false, held: [Bit] = [], hold = false
    func put(_ b: Bit) { switch b.kind { case .moveToPoint: out.move(to: b.p[0]); case .addLineToPoint: out.addLine(to: b.p[0]); case .addCurveToPoint: out.addCurve(to: b.p[2], control1: b.p[0], control2: b.p[1]); case .addQuadCurveToPoint: out.addQuadCurve(to: b.p[1], control: b.p[0]); default: break } }
    func one(_ c: Curve) { let l = c.length; guard l > 1e-6 else { return }; let k = l / ((l / sum).rounded(.up) == 1 ? 1 : (l / sum).rounded()) / sum, p = CGMutablePath(); p.move(to: c.a)
      // One that is no longer than a dash is one.
      let solid = l <= dash[0]; if c.straight { p.addLine(to: c.b) } else { p.addCurve(to: c.b, control1: c.c, control2: c.d) }
      var part = 0; (solid ? p : p.copy(dashingWithPhase: dash[0] / 2 * k, lengths: dash.map { $0 * k })).applyWithBlock { e in let e = e.pointee, n = e.type == .addCurveToPoint ? 3 : e.type == .addQuadCurveToPoint ? 2 : e.type == .closeSubpath ? 0 : 1, b: Bit = (e.type, (0..<n).map { e.points[$0] })
        if e.type == .moveToPoint { part += 1 }; if hold, part == 1 { held.append(b); return }; if part == 1, e.type == .moveToPoint, joined { return }; put(b) }
      hold = false; joined = true }
    // Of a closed line the first half dash waits for the last one.
    var closes: [Bool] = []; path.applyWithBlock { if $0.pointee.type == .moveToPoint { closes.append(false) } else if $0.pointee.type == .closeSubpath, !closes.isEmpty { closes[closes.count - 1] = true } }; var sub = -1
    path.applyWithBlock { e in let e = e.pointee; switch e.type {
      case .moveToPoint: at = e.points[0]; begin = at; joined = false; held = []; sub += 1; hold = closes[sub]
      case .addLineToPoint: let b = e.points[0]; one(Curve(a: at, c: at, d: b, b: b, straight: true)); at = b
      case .addCurveToPoint: let b = e.points[2]; one(Curve(a: at, c: e.points[0], d: e.points[1], b: b, straight: false)); at = b
      case .closeSubpath: one(Curve(a: at, c: at, d: begin, b: begin, straight: true)); at = begin; for b in held where b.kind != .moveToPoint || out.isEmpty { put(b) }; held = []; joined = false
      default: break } }
    return out }

  /// What the areas cover, one outline for each. `k` is the size of the layer for each unit of the points.
  public func fills(_ k: CGSize, _ look: StrokeLook) -> [(path: CGPath, evenOdd: Bool, style: UInt32)] {
    // Shapes that say nothing about areas are filled wherever a line closes.
    if areas.isEmpty { let p = CGMutablePath(); for r in runs() where r.closed { draw(r.pieces, r.corners, closed: true, k, look, into: p) }; return p.isEmpty ? [] : [(p, false, 0)] }
    return areas.map { (fill($0, k, look), $0.evenOdd, $0.style) } }
  /// What one area covers.
  func fill(_ a: Area, _ k: CGSize, _ look: StrokeLook) -> CGPath { let p = CGMutablePath(); for l in a.loops { for c in chains(l) { draw(c.pieces, c.corners, closed: c.closed, k, look, into: p); if !c.closed { p.closeSubpath() } } }; return p }
  /// Says which areas are filled where that was left open, so that closing or opening a line changes only that line.
  mutating func nameAreas() { guard areas.isEmpty else { return }; let l = runs().filter { $0.closed && ($0.pieces.count > 1 || !pieces[$0.pieces[0]].isStraight) }.map(\.pieces); if !l.isEmpty { areas = [Area(loops: l)] } }
  /// The lines themselves.
  public func lines(_ k: CGSize, _ look: StrokeLook) -> CGPath { let p = CGMutablePath(); for r in runs() { draw(r.pieces, r.corners, closed: r.closed, k, look, into: p) }; return p }
  /// The outline of the lines when they are painted. Borders inside or outside are twice as thick, and half of them is left out while drawing.
  public func stroke(_ k: CGSize, _ look: StrokeLook) -> CGPath? {
    guard look.weight > 0, !pieces.isEmpty else { return nil }
    let list = runs(), closed = list.allSatisfy(\.closed), w = look.align == 0 || !closed ? look.weight : look.weight * 2, dash = look.dash.contains { $0 > 0 } ? look.dash.count % 2 == 1 ? look.dash + look.dash : look.dash : []
    func cap(_ c: Int) -> CGLineCap { c == 1 ? .round : c == 2 ? .square : .butt }
    let join: CGLineJoin = look.join == 2 ? .round : look.join == 1 ? .bevel : .miter
    var by: [Int32: CGMutablePath] = [:], heads: [CGPath] = []
    let rough = look.rough.flatMap { $0.counts ? $0 : nil }
    // An arrowhead belongs to an open end, never to a point where lines meet.
    let many = look.cap >= 3 || look.caps.values.contains { $0 >= 3 } ? meets : []; func end(_ p: Int) -> Int { let c = look.caps[points[p].style] ?? look.cap; return c >= 3 && many[p] != 1 ? 0 : c }
    for r in list { let p = CGMutablePath(); draw(r.pieces, r.corners, closed: r.closed, k, look, into: p); var c = r.closed && !dash.isEmpty && look.cap < 3 ? look.cap : 0
      if !r.closed, let a = r.corners.first, let b = r.corners.last { let x = end(a), y = end(b)
        // Points can have ends of their own. The dashes between them keep those of the line.
        let own = look.cap < 3 ? look.cap : 0; if rough == nil, !dash.isEmpty, own != 0, x != own || y != own {
          let l = Way.all(Self.dashed(p, dash)); let mid = CGMutablePath(); for q in l.dropFirst().dropLast() { mid.addLines(between: q.p) }; if !mid.isEmpty { heads.append(mid.copy(strokingWithWidth: w, lineCap: cap(own), lineJoin: join, miterLimit: look.miter)) }
          for (i, q) in l.enumerated() where i == 0 || i == l.count - 1 { let n = q.p.count, line = CGMutablePath(); line.addLines(between: q.p); heads.append(line.copy(strokingWithWidth: w, lineCap: .butt, lineJoin: join, miterLimit: look.miter)); let s = q.p[0], t = q.p[1], u = q.p[n - 2], e = q.p[n - 1], c = max(hypot(t.x - s.x, t.y - s.y), 1e-9), d = max(hypot(e.x - u.x, e.y - u.y), 1e-9)
            heads += [Scene.head(i == 0 ? x : own, at: s, toward: CGPoint(x: (s.x - t.x) / c, y: (s.y - t.y) / c), look.weight), Scene.head(i == l.count - 1 ? y : own, at: e, toward: CGPoint(x: (e.x - u.x) / d, y: (e.y - u.y) / d), look.weight)].compactMap { $0 } }
          continue }
        if x == y, x < 3, dash.isEmpty || x == own { c = x } else if rough?.hasWidths == true { c = 0 } else if let rough, rough.isTrimmed { heads += rough.heads(p, x, y, look.weight) } else {
        let f = curve(r.pieces[0], k, from: a), l = curve(r.pieces.last!, k, from: r.corners[r.corners.count - 2]), u = f.leaves, v = l.arrives
        if let h = Scene.head(x, at: f.a, toward: CGPoint(x: -u.x, y: -u.y), look.weight) { heads.append(h) }; if let h = Scene.head(y, at: l.b, toward: v, look.weight) { heads.append(h) } } }
      let key = Int32(c); if by[key] == nil { by[key] = CGMutablePath() }; by[key]!.addPath(p) }
    let out = CGMutablePath()
    for (c, p) in by.sorted(by: { $0.key < $1.key }) { if let rough { out.addPath(rough.outline(p, w, unit: look.weight, cap: cap(Int(c)), join: join, miter: look.miter) { dash.isEmpty ? $0 : Self.dashed($0, dash) }); continue }
      out.addPath((dash.isEmpty ? p : Self.dashed(p, dash)).copy(strokingWithWidth: w, lineCap: cap(Int(c)), lineJoin: join, miterLimit: look.miter)) }
    return heads.reduce(out as CGPath) { $0.union($1, using: .winding) }
  }
}
extension Scene {
  /// What sits at the end of a line that comes from the other side of `d`. The numbers are the format's own.
  static func head(_ c: Int, at o: CGPoint, toward d: CGPoint, _ w: CGFloat) -> CGPath? {
    let p = CGMutablePath(); func at(_ u: CGFloat, _ v: CGFloat) -> CGPoint { CGPoint(x: u * w, y: v * w) }; var t = CGAffineTransform(a: d.x, b: d.y, c: -d.y, d: d.x, tx: o.x, ty: o.y); var out: CGPath = p
    switch c {
    case 1: p.addEllipse(in: CGRect(x: -w / 2, y: -w / 2, width: w, height: w))
    case 2: p.addRect(CGRect(x: 0, y: -w / 2, width: w / 2, height: w))
    case 3: p.move(to: at(-3.5, -3.5)); p.addLine(to: .zero); p.addLine(to: at(-3.5, 3.5)); out = p.copy(strokingWithWidth: w, lineCap: .butt, lineJoin: .miter, miterLimit: 4)
    case 4: p.addLines(between: [.zero, at(-5, -2.9), at(-5, 2.9)]); p.closeSubpath()
    case 6: p.addLines(between: [at(-5, 0), at(0, -2.9), at(0, 2.9)]); p.closeSubpath()
    case 14: p.addEllipse(in: CGRect(x: -w * 2, y: -w * 2, width: w * 4, height: w * 4))
    case 5: p.addLines(between: [at(2.5, 0), at(0, -2.5), at(-2.5, 0), at(0, 2.5)]); p.closeSubpath()
    default: return nil }
    return out.copy(using: &t)
  }
}
