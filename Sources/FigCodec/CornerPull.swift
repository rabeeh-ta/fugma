import Foundation
import CoreGraphics

/// The handle that rounds a corner: it stands where the middle of the round part is, and never closer to the corner than it can be taken hold of.
/// https://help.figma.com/hc/en-us/articles/360050986854
public struct CornerPull {
  /// `way` leads from the corner to the inside, half between its two sides. `most` is the radius from which on nothing changes any more.
  public let corner: CGPoint, way: CGPoint, most: CGFloat; let per: CGFloat
  init?(_ p: CGPoint, between a: CGPoint, and b: CGPoint, most: CGFloat) {
    func unit(_ q: CGPoint) -> CGPoint? { let l = hypot(q.x - p.x, q.y - p.y); return l > 1e-6 ? CGPoint(x: (q.x - p.x) / l, y: (q.y - p.y) / l) : nil }
    guard let u = unit(a), let v = unit(b) else { return nil }; let m = CGPoint(x: u.x + v.x, y: u.y + v.y), l = hypot(m.x, m.y), half = acos(min(max(u.x * v.x + u.y * v.y, -1), 1)) / 2; guard l > 1e-6, sin(half) > 1e-6 else { return nil }
    corner = p; way = CGPoint(x: m.x / l, y: m.y / l); per = 1 / sin(half); self.most = most }
  /// How far from the corner the handle is, along `way`.
  public func distance(_ r: CGFloat, rest: CGFloat) -> CGFloat { max(min(max(r, 0), most) * per, rest) }
  public func place(_ r: CGFloat, rest: CGFloat) -> CGPoint { let d = distance(r, rest: rest); return CGPoint(x: corner.x + way.x * d, y: corner.y + way.y * d) }
  /// The radius for a handle pulled to `q`, that began at a corner of radius `r`. From its place of rest it first catches up with the pointer, so that nothing jumps.
  public func radius(at q: CGPoint, from r: CGFloat, rest: CGFloat) -> CGFloat {
    let d = (q.x - corner.x) * way.x + (q.y - corner.y) * way.y, r = min(max(r, 0), most), was = distance(r, rest: rest), own = r * per; var to = d
    if was > own { if d <= was { to = own - (was - d) } else if d < was * 2 { to = own + (d - was) * (was * 2 - own) / was } }
    let v = min(max(to / per, 0), most); return min(v.rounded(), most) }
}
extension Scene {
  /// The corners of a layer that have a handle on the canvas: all four of a rectangle, in the order of its radii, and the top one of a star or polygon.
  public func pulls(_ n: Node) -> [CornerPull] {
    guard let z = n.p.size, z.width > 0, z.height > 0 else { return [] }; let l: [CGPoint]
    switch n.p.type { case "RECTANGLE", "ROUNDED_RECTANGLE": l = [.zero, CGPoint(x: z.width, y: 0), CGPoint(x: z.width, y: z.height), CGPoint(x: 0, y: z.height)]
    case "STAR", "REGULAR_POLYGON": guard let q = points(n) else { return [] }; l = Network(around: z, count: q.count, inner: n.p.type == "STAR" ? q.inner : nil).points.map { CGPoint(x: CGFloat($0.at.x), y: CGFloat($0.at.y)) }
    default: return [] }
    // Two round corners share the side between them, so the longest one a corner can have depends on its neighbors.
    let c = l.count; func side(_ i: Int) -> CGPoint { let a = l[i], b = l[(i + 1) % c]; return CGPoint(x: b.x - a.x, y: b.y - a.y) }
    let bend = (0..<c).map { i -> CGFloat in let u = side((i + c - 1) % c), v = side(i); return tan(abs(atan2(u.x * v.y - u.y * v.x, u.x * v.x + u.y * v.y)) / 2) }
    let room = (0..<c).map { i -> CGFloat in let s = side(i), sum = bend[i] + bend[(i + 1) % c]; return sum > 1e-6 ? hypot(s.x, s.y) / sum : 0 }
    let each = (0..<c).map { i -> CGFloat in min(room[i], room[(i + c - 1) % c]) }, longest: CGFloat = each.max() ?? 0, most: CGFloat = (longest * 1000).rounded() / 1000
    return (c == 4 && n.p.type != "STAR" && n.p.type != "REGULAR_POLYGON" ? Array(0..<4) : [0]).compactMap { CornerPull(l[$0], between: l[($0 + c - 1) % c], and: l[($0 + 1) % c], most: most) } }
}
/// The handles for how many points a star or polygon has, and how far out the inner ones lie. Places are in the layer's own coordinates.
public struct StarPull {
  public static let counts = 3...60
  let size: CGSize; public init(_ z: CGSize) { size = z }
  private func place(_ turn: CGFloat, _ r: CGFloat) -> CGPoint { CGPoint(x: size.width / 2 * (1 + r * sin(turn)), y: size.height / 2 * (1 - r * cos(turn))) }
  private func unit(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x / max(size.width / 2, 1e-6) - 1, y: 1 - p.y / max(size.height / 2, 1e-6)) }
  /// The second point from the top, a little further in, away from the handles that change the size.
  public func count(_ n: Int, inset: CGFloat) -> CGPoint { let p = place(2 * .pi / CGFloat(max(n, 3)), 1), c = CGPoint(x: size.width / 2, y: size.height / 2), l = max(hypot(p.x - c.x, p.y - c.y), 1e-6), k = max(1 - inset / l, 0.3); return CGPoint(x: c.x + (p.x - c.x) * k, y: c.y + (p.y - c.y) * k) }
  public func ratio(_ n: Int, _ inner: CGFloat) -> CGPoint { place(.pi / CGFloat(max(n, 3)), inner) }
  /// The handle goes round with the second point: further from the top there are fewer.
  public func count(at p: CGPoint) -> Int { let u = unit(p), t = atan2(u.x, u.y); if t <= 0 { return t > -.pi / 2 ? Self.counts.upperBound : Self.counts.lowerBound }; return min(max(Int((2 * .pi / max(t, 0.01)).rounded()), Self.counts.lowerBound), Self.counts.upperBound) }
  public func ratio(at p: CGPoint, _ n: Int) -> CGFloat { let u = unit(p), t = .pi / CGFloat(max(n, 3)), r = u.x * sin(t) + u.y * cos(t); return min(max((r * 100).rounded() / 100, 0.01), 1) }
}
