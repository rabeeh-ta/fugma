import Foundation
import CoreGraphics

/// Lines that are more than a line of one width: hand-drawn ones, brushes, widths that change along the way, and lines of which only a part shows.
/// All lengths are in parts of the line's width, as the format has them.
/// Measured on real files: a hand-drawn line has a point every `frequency` widths, moved to the side by up to `wiggle` widths, any amount being equally likely.
/// `smoothen` rounds those points: at 1 the line runs from the middle of one step to the middle of the next. Widths ease from one stop to the next.
public final class Rough: Equatable {
  public struct Stop: Equatable { public var at: CGFloat, up: CGFloat, down: CGFloat; public init(at: CGFloat, up: CGFloat, down: CGFloat) { self.at = at; self.up = up; self.down = down } }
  public struct Scatter: Equatable { public var gap: CGFloat = 0.5, wiggle: CGFloat = 0, turn: CGFloat = 0, rotation: CGFloat = 0, sizes: CGFloat = 0; public init() {} }
  /// A brush: its shape, and whether it is stretched along the line or stamped again and again.
  public final class Brush { public let shape: CGPath, scatters: Bool; let rule: CGPathFillRule, box: CGRect; private(set) lazy var points = Way.flat(shape)
    /// Where the brush is at least half as high as it gets, from the first such place to the last.
    private(set) lazy var body: (CGFloat, CGFloat) = { let n = 64; var low = [CGFloat](repeating: .infinity, count: n), high = low.map { -$0 }
      for r in points where r.count > 1 { for (p, q) in zip(r, r.dropFirst() + [r[0]]) { for i in 0..<n { let x = box.minX + box.width * (CGFloat(i) + 0.5) / CGFloat(n); guard min(p.x, q.x) <= x, max(p.x, q.x) >= x, p.x != q.x else { continue }; let y = p.y + (q.y - p.y) * (x - p.x) / (q.x - p.x); low[i] = min(low[i], y); high[i] = max(high[i], y) } } }
      let tall = zip(low, high).map { $1 - $0 }, most = tall.max() ?? 0; guard most > 0, let a = tall.firstIndex(where: { $0 >= most / 2 }), let b = tall.lastIndex(where: { $0 >= most / 2 }), b - a >= n / 4 else { return (box.minX, box.maxX) }
      return (a == 0 ? box.minX : box.minX + box.width * (CGFloat(a) + 0.5) / CGFloat(n), b == n - 1 ? box.maxX : box.minX + box.width * (CGFloat(b) + 0.5) / CGFloat(n)) }()
    public init(_ p: CGPath, scatters s: Bool, evenOdd: Bool = false) { shape = p; scatters = s; rule = evenOdd ? .evenOdd : .winding; box = p.boundingBoxOfPath } }
  public var frequency: CGFloat?, wiggle: CGFloat?, smoothen: CGFloat?, stops: [Stop]?, trim: CGPoint?, seed: UInt64?, brush: GUID?, scatter: Scatter?, backward: Bool?
  var art: Brush?
  /// The id that stands for no brush.
  static let none = GUID.max
  public init() {}
  func copy() -> Rough { let r = Rough(); r.frequency = frequency; r.wiggle = wiggle; r.smoothen = smoothen; r.stops = stops; r.trim = trim; r.seed = seed; r.brush = brush; r.scatter = scatter; r.backward = backward; r.art = art; return r }
  /// What a copy of a component sets, laid over what its component has.
  func over(_ o: Rough) -> Rough { let r = o.copy(); if frequency != nil || wiggle != nil { r.frequency = frequency; r.wiggle = wiggle; r.smoothen = smoothen }; if let v = stops { r.stops = v }; if let v = trim { r.trim = v }; if let v = seed { r.seed = v }
    if let v = brush { r.brush = v; r.art = art }; if let v = scatter { r.scatter = v }; if let v = backward { r.backward = v }; return r }
  public static func == (a: Rough, b: Rough) -> Bool { a === b || a.frequency == b.frequency && a.wiggle == b.wiggle && a.smoothen == b.smoothen && a.stops == b.stops && a.trim == b.trim && a.seed == b.seed && a.brush == b.brush && a.scatter == b.scatter && a.backward == b.backward }

  public var isDrawn: Bool { (wiggle ?? 0) > 0 }
  public var hasBrush: Bool { brush != nil && brush != Self.none }
  public var hasWidths: Bool { !(stops ?? []).isEmpty }
  public var isTrimmed: Bool { trim.map { abs($0.x) > 1e-6 || abs($0.y - 1) > 1e-6 } ?? false }
  /// Whether the line looks any different from a plain one.
  public var counts: Bool { isDrawn || hasBrush && art != nil || hasWidths || isTrimmed }

  /// The painted area of a line. `dashed` puts a line's dashes in, and `heads` tells how its ends look.
  func outline(_ line: CGPath, _ w: CGFloat, unit: CGFloat? = nil, cap: CGLineCap, join: CGLineJoin, miter: CGFloat, dashed: (CGPath) -> CGPath = { $0 }) -> CGPath {
    guard w > 0 else { return CGMutablePath() }; var ways = Way.all(line); var dice = Dice(seed ?? 1)
    if isTrimmed, let t = trim { ways = ways.flatMap { $0.part(t.x, t.y) } }
    if isDrawn { ways = ways.map { $0.shaken((unit ?? w) * max(frequency ?? 1, 0.01), (unit ?? w) * wiggle!, min(max(smoothen ?? 0, 0), 1), &dice) } }
    if hasBrush, let art { let out = CGMutablePath(); for q in ways { art.scatters ? stamp(art, q, w, &dice, out) : stretch(art, q, w, out) }; return out }
    if hasWidths, let s = stops { let out = CGMutablePath(); for q in ways { swell(q, s, w, cap, join, miter, out) }; return out }
    // Where nothing bends the points were kept as they are, curves included.
    return dashed(!isTrimmed && !isDrawn ? line : Way.path(ways)).copy(strokingWithWidth: w, lineCap: cap, lineJoin: join, miterLimit: miter)
  }

  /// Arrows and the like where a trimmed line starts and ends.
  func heads(_ line: CGPath, _ a: Int, _ b: Int, _ w: CGFloat) -> [CGPath] {
    guard let t = trim, let q = Way.all(line).first?.part(t.x, t.y), let u = q.first?.p, let v = q.last?.p, u.count > 1, v.count > 1 else { return [] }
    func way(_ x: CGPoint, _ y: CGPoint) -> CGPoint { let l = max(hypot(y.x - x.x, y.y - x.y), 1e-9); return CGPoint(x: (y.x - x.x) / l, y: (y.y - x.y) / l) }
    return [Scene.head(a, at: u[0], toward: way(u[1], u[0]), w), Scene.head(b, at: v[v.count - 1], toward: way(v[v.count - 2], v[v.count - 1]), w)].compactMap { $0 } }

  // MARK: Brushes
  private static let mostParts = 60_000
  /// The brush runs from start to end and is as high as the line is wide. Around a closed line its two ends have to meet: the thin tips are left off,
  /// and both ends stand on the same slant between the last side and the first.
  private func stretch(_ b: Brush, _ q: Way, _ w: CGFloat, _ out: CGMutablePath) {
    guard b.box.width > 0, b.box.height > 0, q.length > 0 else { return }; let step = max(min(w / 8, q.length / 64), q.length / 3000), body = q.closed ? b.body : (b.box.minX, b.box.maxX), wide = max(body.1 - body.0, 1e-9), seam = q.closed ? q.seam : nil
    func place(_ p: CGPoint) -> CGPoint { var x = (p.x - body.0) / wide; if backward == true { x = 1 - x }; let h = ((p.y - b.box.minY) / b.box.height - 0.5) * w; var (at, n) = q.at(x * q.length); if let seam, x < 1e-6 || x > 1 - 1e-6 { (at, n) = seam }; return CGPoint(x: at.x + n.x * h, y: at.y + n.y * h) }
    for whole in b.points { let run = q.closed ? Self.cut(whole, body.0, body.1) : whole; guard run.count > 1 else { continue }; var last = run[0]; out.move(to: place(last))
      for p in run.dropFirst() + (q.closed ? [run[0]] : []) { let l = abs(p.x - last.x) / wide * q.length, k = max(Int(l / step), 1); for i in 1...k { out.addLine(to: place(Curve.mix(last, p, CGFloat(i) / CGFloat(k)))) }; last = p }
      out.closeSubpath() } }
  /// The part of a shape between two upright lines.
  static func cut(_ p: [CGPoint], _ a: CGFloat, _ b: CGFloat) -> [CGPoint] {
    func half(_ p: [CGPoint], _ x: CGFloat, _ keep: (CGFloat) -> Bool) -> [CGPoint] { var o: [CGPoint] = []; for i in p.indices { let u = p[i], v = p[(i + 1) % p.count]; if keep(u.x) { o.append(u) }; if keep(u.x) != keep(v.x) { o.append(CGPoint(x: x, y: u.y + (v.y - u.y) * (x - u.x) / (v.x - u.x))) } }; return o }
    return half(half(p, a) { $0 >= a }, b) { $0 <= b } }
  /// Copies of the brush, each as large as the line is wide, one after the other.
  private func stamp(_ b: Brush, _ q: Way, _ w: CGFloat, _ dice: inout Dice, _ out: CGMutablePath) {
    let s = scatter ?? Scatter(), size = max(b.box.width, b.box.height); guard size > 0, q.length > 0 else { return }
    let parts = b.points.reduce(0) { $0 + $1.count }, most = max(Self.mostParts / max(parts, 1), 8), gap = max(w * max(s.gap, 0.05), q.length / CGFloat(most)), step = q.closed ? q.length / max((q.length / gap).rounded(), 1) : gap; var l: CGFloat = q.closed ? 0 : min(step / 2, q.length / 2)
    while l < q.length - (q.closed ? step / 2 : 0) { let (at, n) = q.at(l), side = dice.next() * s.wiggle * w, along = dice.next() * s.wiggle * w, turn = (s.rotation + dice.next() * s.turn) * .pi / 180, k = w / size * max(1 + dice.next() * s.sizes / 2, 0.1)
      let t = CGAffineTransform(translationX: at.x + n.x * side + n.y * along, y: at.y + n.y * side - n.x * along).rotated(by: atan2(n.y, n.x) - .pi / 2 + turn).scaledBy(x: k, y: k).translatedBy(x: -b.box.midX, y: -b.box.midY)
      out.addPath(b.shape, transform: t); l += step } }

  // MARK: Widths
  /// How far a line reaches to both sides, `t` of the way along it, in parts of its width.
  static func reach(_ s: [Stop], _ t: CGFloat) -> (CGFloat, CGFloat) {
    var l = s.sorted { $0.at < $1.at }; if l[0].at > 1e-4 { l.insert(Stop(at: 0, up: 0.5, down: 0.5), at: 0) }; if l.last!.at < 1 - 1e-4 { l.append(Stop(at: 1, up: 0.5, down: 0.5)) }
    let i = min(max((l.lastIndex { $0.at <= t } ?? 0), 0), l.count - 2), a = l[i], b = l[i + 1], d = max(b.at - a.at, 1e-6), x = min(max((t - a.at) / d, 0), 1)
    func one(_ f: (Stop) -> CGFloat) -> CGFloat {
      // Level at every stop where the width turns, and steady elsewhere. From an open end it sets off at once and arrives gently.
      func slope(_ k: Int) -> CGFloat? { guard k > 0, k < l.count - 1 else { return nil }; let p = (f(l[k]) - f(l[k - 1])) / max(l[k].at - l[k - 1].at, 1e-6), q = (f(l[k + 1]) - f(l[k])) / max(l[k + 1].at - l[k].at, 1e-6); return p * q <= 0 ? 0 : 2 * p * q / (p + q) }
      let way = (f(b) - f(a)) / d, m0 = slope(i) ?? slope(i + 1).map { 2 * way - $0 } ?? way, m1 = slope(i + 1) ?? slope(i).map { 2 * way - $0 } ?? way, x2 = x * x, x3 = x2 * x
      return max((2 * x3 - 3 * x2 + 1) * f(a) + (x3 - 2 * x2 + x) * d * m0 + (3 * x2 - 2 * x3) * f(b) + (x3 - x2) * d * m1, 0) }
    return (one(\.up), one(\.down)) }
  private func swell(_ q: Way, _ s: [Stop], _ w: CGFloat, _ cap: CGLineCap, _ join: CGLineJoin, _ miter: CGFloat, _ out: CGMutablePath) {
    guard q.length > 0 else { return }; let at = q.stations(max(q.length / 240, min(w / 4, 2)), s.map { $0.at * q.length })
    // Every part turns the same way round, so that where two of them meet nothing is left out.
    func add(_ p: [CGPoint]) { guard p.count > 2 else { return }; var a: CGFloat = 0; for i in p.indices { let u = p[i], v = p[(i + 1) % p.count]; a += u.x * v.y - v.x * u.y }; guard abs(a) > 1e-9 else { return }; out.addLines(between: a < 0 ? p.reversed() : p); out.closeSubpath() }
    func dot(_ c: CGPoint, _ r: CGFloat) { if r > 0.001 { out.addPath(CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r), transform: nil)) } }
    func reach(_ l: CGFloat) -> (CGFloat, CGFloat) { let r = Self.reach(s, l / q.length); return (r.0 * w, r.1 * w) }
    for run in at { var up: [CGPoint] = [], down: [CGPoint] = []; for p in run { let r = reach(p.l); up.append(CGPoint(x: p.at.x - p.n.x * r.0, y: p.at.y - p.n.y * r.0)); down.append(CGPoint(x: p.at.x + p.n.x * r.1, y: p.at.y + p.n.y * r.1)) }; add(up + down.reversed()) }
    for i in at.indices { let j = (i + 1) % at.count; guard j > i || q.closed && at.count > 1, let a = at[i].last, let b = at[j].first else { continue }; let r = reach(a.l), turn = a.n.x * b.n.y - a.n.y * b.n.x, h = turn > 0 ? r.0 : r.1, k: CGFloat = turn > 0 ? -1 : 1
      if join == .round { dot(a.at, h); continue }; let x = CGPoint(x: a.at.x + a.n.x * h * k, y: a.at.y + a.n.y * h * k), y = CGPoint(x: a.at.x + b.n.x * h * k, y: a.at.y + b.n.y * h * k), m = CGPoint(x: a.n.x + b.n.x, y: a.n.y + b.n.y), l = m.x * m.x + m.y * m.y
      if join == .miter, l > 1e-6, 2 / l.squareRoot() <= miter { let tip = CGPoint(x: a.at.x + m.x * 2 / l * h * k, y: a.at.y + m.y * 2 / l * h * k); add([a.at, x, tip, y]) } else { add([a.at, x, y]) } }
    if !q.closed, cap != .butt { for (p, way) in [(at.first?.first, -1), (at.last?.last, 1)] as [(Way.Station?, CGFloat)] { guard let p else { continue }; let r = reach(p.l), h = (r.0 + r.1) / 2, c = CGPoint(x: p.at.x + p.n.x * (r.1 - r.0) / 2, y: p.at.y + p.n.y * (r.1 - r.0) / 2)
      if cap == .round { dot(c, h) } else { let f = CGPoint(x: p.n.y * way * h, y: -p.n.x * way * h), a = CGPoint(x: c.x + p.n.x * h, y: c.y + p.n.y * h), b = CGPoint(x: c.x - p.n.x * h, y: c.y - p.n.y * h); add([a, CGPoint(x: a.x + f.x, y: a.y + f.y), CGPoint(x: b.x + f.x, y: b.y + f.y), b]) } } }
  }
}

/// The same numbers for the same seed, between -1 and 1.
struct Dice { private var s: UInt64; init(_ v: UInt64) { s = v &* 0x9E3779B97F4A7C15 ^ 0x5851F42D4C957F2D }
  mutating func next() -> CGFloat { s = s &+ 0x9E3779B97F4A7C15; var z = s; z = (z ^ z >> 30) &* 0xBF58476D1CE4E5B9; z = (z ^ z >> 27) &* 0x94D049BB133111EB; z ^= z >> 31; return CGFloat(z >> 11) / CGFloat(1 << 52) - 1 } }

/// One run of a line as short straight steps, with how far along each point lies.
struct Way {
  struct Station { let at: CGPoint, n: CGPoint, l: CGFloat }
  var p: [CGPoint], l: [CGFloat] = [], closed: Bool, soft: [CGPath]? = nil
  var length: CGFloat { l.last ?? 0 }
  init(_ q: [CGPoint], closed: Bool) { var o: [CGPoint] = []; o.reserveCapacity(q.count); for v in q where o.isEmpty || hypot(v.x - o.last!.x, v.y - o.last!.y) > 1e-5 { o.append(v) }; if closed, o.count > 1, hypot(o[0].x - o.last!.x, o[0].y - o.last!.y) > 1e-5 { o.append(o[0]) }
    p = o; self.closed = closed; var s: CGFloat = 0; l.reserveCapacity(o.count); for i in o.indices { if i > 0 { s += hypot(o[i].x - o[i - 1].x, o[i].y - o[i - 1].y) }; l.append(s) } }
  static func flat(_ path: CGPath) -> [[CGPoint]] { all(path).map(\.p) }
  static func all(_ path: CGPath) -> [Way] {
    var out: [Way] = [], q: [CGPoint] = []; func end(_ c: Bool) { if q.count > 1 { let w = Way(q, closed: c); if w.length > 0 { out.append(w) } }; q = [] }
    func bend(_ c: Curve) { let n = min(max(Int((c.length * 1.5).squareRoot() * 2), 8), 96); for i in 1...n { let t = CGFloat(i) / CGFloat(n), u = 1 - t, a = u * u * u, b = 3 * u * u * t, d = 3 * u * t * t, e = t * t * t; q.append(CGPoint(x: a * c.a.x + b * c.c.x + d * c.d.x + e * c.b.x, y: a * c.a.y + b * c.c.y + d * c.d.y + e * c.b.y)) } }
    path.applyWithBlock { e in let v = e.pointee.points, at = q.last ?? .zero
      switch e.pointee.type { case .moveToPoint: end(false); q = [v[0]]; case .addLineToPoint: q.append(v[0])
      case .addQuadCurveToPoint: bend(Curve(a: at, c: Curve.mix(at, v[0], 2 / 3), d: Curve.mix(v[1], v[0], 2 / 3), b: v[1], straight: false)); case .addCurveToPoint: bend(Curve(a: at, c: v[0], d: v[1], b: v[2], straight: false))
      case .closeSubpath: let f = q.first; end(true); if let f { q = [f] }
      @unknown default: break } }
    end(false); return out }
  static func path(_ w: [Way]) -> CGPath { let o = CGMutablePath(); for q in w { if let s = q.soft { for x in s { o.addPath(x) }; continue }; guard q.p.count > 1 else { continue }; o.addLines(between: q.closed ? Array(q.p.dropLast()) : q.p); if q.closed { o.closeSubpath() } }; return o }
  private func spot(_ s: CGFloat) -> Int { var a = 0, b = l.count - 1; while b - a > 1 { let m = (a + b) / 2; if l[m] <= s { a = m } else { b = m } }; return a }
  private func normal(_ i: Int) -> CGPoint { let d = max(l[i + 1] - l[i], 1e-9); return CGPoint(x: -(p[i + 1].y - p[i].y) / d, y: (p[i + 1].x - p[i].x) / d) }
  /// The place `s` along, and what points to the right of the way there.
  func at(_ s: CGFloat) -> (CGPoint, CGPoint) { let s = min(max(s, 0), length), i = spot(s); return (Curve.mix(p[i], p[i + 1], (s - l[i]) / max(l[i + 1] - l[i], 1e-9)), normal(i)) }
  /// Where a closed way starts and ends, and the direction halfway between its last side and its first.
  var seam: (CGPoint, CGPoint)? { guard p.count > 2 else { return nil }; let a = normal(0), b = normal(p.count - 2), m = CGPoint(x: a.x + b.x, y: a.y + b.y), l = hypot(m.x, m.y); return (p[0], l < 0.1 ? a : CGPoint(x: m.x / l, y: m.y / l)) }
  func part(_ a: CGFloat, _ b: CGFloat) -> [Way] {
    let a = min(max(a, 0), 1), b = min(max(b, 0), 1); if b < a { let x = cut(a, 1), y = cut(0, b); if closed, let x, let y { return [Way(x.p + y.p, closed: false)] }; return [x, y].compactMap { $0 } }; return cut(a, b).map { [$0] } ?? [] }
  private func cut(_ a: CGFloat, _ b: CGFloat) -> Way? { guard (b - a) * length > 1e-4 else { return nil }; if a <= 0, b >= 1 { return self }; let x = a * length, y = b * length; var q = [at(x).0]; for i in p.indices where l[i] > x && l[i] < y { q.append(p[i]) }; q.append(at(y).0); return Way(q, closed: false) }
  func shaken(_ step: CGFloat, _ far: CGFloat, _ soft: CGFloat, _ dice: inout Dice) -> Way {
    let most: CGFloat = 20_000; guard length > 0 else { return self }; let n = Int(min(closed ? max((length / step).rounded(), 3) : (length / step).rounded(.down), most)), step = closed ? length / CGFloat(n) : max(step, length / most); var q: [CGPoint] = []
    if closed { for i in 0..<n { let (c, m) = at(CGFloat(i) * step), d = dice.next() * far; q.append(CGPoint(x: c.x + m.x * d, y: c.y + m.y * d)) } }
    else { q.append(p[0]); var i = 1; while CGFloat(i) * step < length - step * 0.05 { let (c, m) = at(CGFloat(i) * step), d = dice.next() * far; q.append(CGPoint(x: c.x + m.x * d, y: c.y + m.y * d)); i += 1 }; q.append(p.last!) }
    guard soft > 0.01, q.count > 2 else { return Way(q, closed: closed) }
    // Each corner becomes a curve that starts and ends part of the way to its neighbours.
    let line = CGMutablePath(), k = soft / 2, m = q.count
    func turn(_ i: Int) { let c = q[i % m], a = Curve.mix(c, q[(i + m - 1) % m], k), b = Curve.mix(c, q[(i + 1) % m], k); if line.isEmpty { line.move(to: a) } else { line.addLine(to: a) }; line.addQuadCurve(to: b, control: c) }
    if closed { for i in 0..<m { turn(i) }; line.closeSubpath() } else { line.move(to: q[0]); for i in 1..<m - 1 { turn(i) }; line.addLine(to: q[m - 1]) }
    var w = Self.all(line).first ?? Way(q, closed: closed); w.soft = [line]; return w }
  /// Points to measure a changing width at, split where the line has a corner.
  func stations(_ step: CGFloat, _ more: [CGFloat]) -> [[Station]] {
    guard p.count > 1 else { return [] }; var out: [[Station]] = [], run: [Station] = [], extra = more.filter { $0 > 0 && $0 < length }.sorted()[...]
    for i in 0..<p.count - 1 { let n = normal(i)
      if i > 0 { let o = normal(i - 1), c = n.x * o.x + n.y * o.y; if c < 0.94 { run.append(Station(at: p[i], n: o, l: l[i])); out.append(run); run = [Station(at: p[i], n: n, l: l[i])] } else { let s = CGPoint(x: n.x + o.x, y: n.y + o.y), d = max(hypot(s.x, s.y), 1e-9); run.append(Station(at: p[i], n: CGPoint(x: s.x / d, y: s.y / d), l: l[i])) } } else { run.append(Station(at: p[0], n: n, l: 0)) }
      let long = l[i + 1] - l[i], k = Int(long / step); var here = k > 0 ? (1...k).map { l[i] + long * CGFloat($0) / CGFloat(k + 1) } : []; while let e = extra.first, e < l[i + 1] { if e > l[i] { here.append(e) }; extra.removeFirst() }
      for s in here.sorted() { run.append(Station(at: Curve.mix(p[i], p[i + 1], (s - l[i]) / max(long, 1e-9)), n: n, l: s)) } }
    run.append(Station(at: p.last!, n: normal(p.count - 2), l: length)); out.append(run); return out }
}

extension Rough {
  /// Named ways for a line to change its width. The names say what one sees.
  public static let shapes: [(name: String, stops: [Stop])] = [("Even", []), ("Point at the end", [s(0, 0.5), s(1, 0)]), ("Thin at the end", [s(0, 0.5), s(1, 0.125)]), ("Leaf", [s(0, 0.125), s(0.25, 0.5), s(1, 0.125)]), ("Points at both ends", [s(0, 0), s(0.5, 0.5), s(1, 0)]), ("Thin at both ends", [s(0, 0.125), s(0.5, 0.5), s(1, 0.125)])]
  private static func s(_ a: CGFloat, _ h: CGFloat) -> Stop { Stop(at: a, up: h, down: h) }
}
extension Rough { public static func reachForTests(_ s: [Stop], _ t: CGFloat) -> CGFloat { reach(s, t).0 } }
extension Scene {
  /// The area a line covers when it is made here, the one the file holds, and which share of it only one of them covers.
  public func drawingForTests(_ n: Node) throws -> (CGFloat, CGFloat, CGFloat)? {
    guard let now = try drawing(n)?.stroke, let g = n.p.strokeGeo else { return nil }; let old = outlines(g, n.p.geoScale ?? 1)
    func area(_ p: CGPath) -> CGFloat { let q = p.normalized(using: .winding); var a: CGFloat = 0; for w in Way.all(q) { for i in 1..<w.p.count { a += w.p[i - 1].x * w.p[i].y - w.p[i].x * w.p[i - 1].y } }; return abs(a / 2) }
    let b = area(old); return (area(now), b, area(now.symmetricDifference(old, using: .winding)) / max(b, 1e-6)) }
}
