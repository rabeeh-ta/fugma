import Foundation
import CoreGraphics
import simd

/// Several points changed as one: stretched, squeezed, turned or moved together.
extension Network {
  /// The box around some of the points, in the coordinates `t` leads to. Handles don't count, only the points.
  public func box(of l: Set<Int>, _ t: CGAffineTransform = .identity) -> CGRect? {
    var lo = CGPoint(x: CGFloat.infinity, y: .infinity), hi = CGPoint(x: -CGFloat.infinity, y: -.infinity)
    for i in l where points.indices.contains(i) { let p = CGPoint(x: CGFloat(points[i].at.x), y: CGFloat(points[i].at.y)).applying(t); lo.x = min(lo.x, p.x); lo.y = min(lo.y, p.y); hi.x = max(hi.x, p.x); hi.y = max(hi.y, p.y) }
    return lo.x <= hi.x ? CGRect(x: lo.x, y: lo.y, width: hi.x - lo.x, height: hi.y - lo.y) : nil }
  /// Moves some of the points as `t` says. The handles that leave them go along. The handle at the other end of a line stays when its own point does.
  public mutating func transform(_ l: Set<Int>, by t: CGAffineTransform) {
    func f(_ v: SIMD2<Float>, _ here: Bool) -> SIMD2<Float> { let x = CGFloat(v.x), y = CGFloat(v.y); return SIMD2(Float(x * t.a + y * t.c + (here ? t.tx : 0)), Float(x * t.b + y * t.d + (here ? t.ty : 0))) }
    for i in l where points.indices.contains(i) { points[i].at = f(points[i].at, true) }
    for i in pieces.indices where !pieces[i].isStraight { if l.contains(pieces[i].a) { pieces[i].out = f(pieces[i].out, false) }; if l.contains(pieces[i].b) { pieces[i].into = f(pieces[i].into, false) } } }
}

/// What a drag at a box does to what is in it.
public enum BoxPull {
  /// Pulling at a side or a corner. `grip` says which, from 0 to 1 across and down; `to` is where that side or corner goes.
  /// The other side stays, or with `middle` the middle. `even` keeps the proportions. A box that is pulled over its other side comes out mirrored.
  public static func stretch(_ r: CGRect, _ grip: CGPoint, to q: CGPoint, even: Bool = false, middle: Bool = false) -> CGAffineTransform {
    let c = CGPoint(x: r.midX, y: r.midY), o = CGPoint(x: middle || grip.x == 0.5 ? c.x : grip.x == 0 ? r.maxX : r.minX, y: middle || grip.y == 0.5 ? c.y : grip.y == 0 ? r.maxY : r.minY), g = CGPoint(x: r.minX + r.width * grip.x, y: r.minY + r.height * grip.y)
    // A box without any width has none to change.
    func k(_ on: Bool, _ g: CGFloat, _ o: CGFloat, _ q: CGFloat) -> CGFloat { on && abs(g - o) > 1e-6 ? (q - o) / (g - o) : 1 }
    var x = k(grip.x != 0.5, g.x, o.x, q.x), y = k(grip.y != 0.5, g.y, o.y, q.y)
    if even { let wide = grip.x != 0.5 && r.width > 1e-6, tall = grip.y != 0.5 && r.height > 1e-6
      if wide, tall { let m = max(abs(x), abs(y)); x = x < 0 ? -m : m; y = y < 0 ? -m : m } else if wide { y = abs(x) } else if tall { x = abs(y) } }
    return CGAffineTransform(a: x, b: 0, c: 0, d: y, tx: o.x - o.x * x, ty: o.y - o.y * y) }
  /// Turning about a place, by as much as the pointer went around it. In whole degrees, or in `steps` of 15.
  public static func turn(about c: CGPoint, from p: CGPoint, to q: CGPoint, steps: Bool = false) -> CGFloat {
    var a = atan2(q.y - c.y, q.x - c.x) - atan2(p.y - c.y, p.x - c.x); if a > .pi { a -= 2 * .pi } else if a < -.pi { a += 2 * .pi }
    let one: CGFloat = steps ? 15 : 1; return (a * 180 / .pi / one).rounded() * one }
  public static func turned(_ degrees: CGFloat, about c: CGPoint) -> CGAffineTransform { CGAffineTransform(translationX: -c.x, y: -c.y).concatenating(CGAffineTransform(rotationAngle: degrees * .pi / 180)).concatenating(CGAffineTransform(translationX: c.x, y: c.y)) }
}
