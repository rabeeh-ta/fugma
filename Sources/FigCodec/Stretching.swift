import Foundation
import CoreGraphics

/// Resizing what doesn't stand straight, and groups, which are only as large as their layers.
extension Scene {
  /// Whether a layer stands straight on the page: not turned and not flipped.
  public static func straight(_ t: CGAffineTransform) -> Bool { abs(t.b) < 1e-6 && abs(t.c) < 1e-6 && t.a > 0 && t.d > 0 }
  /// A layer after the box around it, in the same coordinates as `t`, went from `a` to `b`. It keeps its angle; its middle and its sides follow the box.
  public static func stretched(_ t: CGAffineTransform, _ z: CGSize, from a: CGRect, to b: CGRect) -> (size: CGSize, at: CGAffineTransform) {
    let kx = a.width > 0.001 ? b.width / a.width : 1, ky = a.height > 0.001 ? b.height / a.height : 1
    func long(_ x: CGFloat, _ y: CGFloat) -> CGFloat { let l = hypot(x, y); return l > 0 ? hypot(x * kx, y * ky) / l : 1 }
    let s = CGSize(width: z.width * long(t.a, t.b), height: z.height * long(t.c, t.d)), m = CGPoint(x: z.width / 2, y: z.height / 2).applying(t)
    var o = t; o.tx = 0; o.ty = 0; let half = CGPoint(x: s.width / 2, y: s.height / 2).applying(o)
    o.tx = b.minX + (m.x - a.minX) * kx - half.x; o.ty = b.minY + (m.y - a.minY) * ky - half.y; return (s, o) }

  /// Gives a group another size: everything in it grows or shrinks with it and keeps its place in the group.
  func stretch(group g: Node, to z: CGSize, _ s: Step) throws {
    let old = g.p.size ?? .zero, a = CGRect(origin: .zero, size: old), b = CGRect(origin: .zero, size: CGSize(width: old.width > 0.001 ? z.width : old.width, height: old.height > 0.001 ? z.height : old.height)); guard a != b else { return }
    for k in g.children where k.p.size != nil {
      let was = k.p.size!, t = k.p.transform ?? .identity, new = Self.stretched(t, was, from: a, to: b); note(k, s)
      try setTransform(k, new.at, s); if new.size != was { try resize(k, to: new.size, s) } }
    try setSize(g, b.size, s) }
  /// Fits stretched groups to their layers. Turned layers come out a little larger or smaller than their share, so the side that wasn't pulled is put back where it was.
  func keepSides(_ l: [(node: Node, at: CGAffineTransform, size: CGSize)], _ all: [Node], _ s: Step) throws {
    let want = l.map { ($0.node.p.transform ?? .identity, $0.node.p.size ?? .zero) }; try refitGroups(all, s)
    func still(_ o: CGFloat, _ was: CGFloat, _ now: CGFloat) -> CGFloat { abs(o) < 0.01 ? 0 : abs(o + now - was) < 0.01 ? 1 : 0.5 }
    for (g, (t, z)) in zip(l, want) where abs(g.at.a * g.at.d - g.at.b * g.at.c) > 1e-9 {
      let o = CGPoint(x: t.tx, y: t.ty).applying(g.at.inverted()), x = still(o.x, g.size.width, z.width), y = still(o.y, g.size.height, z.height), have = g.node.p.size ?? .zero; var now = g.node.p.transform ?? .identity
      let a = CGPoint(x: z.width * x, y: z.height * y).applying(t), b = CGPoint(x: have.width * x, y: have.height * y).applying(now); guard abs(a.x - b.x) + abs(a.y - b.y) > 0.002 else { continue }
      now.tx += a.x - b.x; now.ty += a.y - b.y; try setTransform(g.node, now, s) } }
  /// A group and every group in it.
  func groups(in g: Node) -> [Node] { [g] + g.children.filter(\.isGroup).flatMap(groups) }
  /// A new size for one layer, in its own measure, with whatever that means for its kind.
  func resize(_ n: Node, to size: CGSize, _ s: Step) throws {
    let fit = allowed(n, size), thin = Self.thinnest(n), z = CGSize(width: max(fit.width, thin), height: max(fit.height, thin)); try pin(n, z, s)
    if n.isGroup { try stretch(group: n, to: z, s) } else if n.p.type == "TEXT" { try resizeText(n, z) } else if n.isShape { try edit(n, .resize(size)) }
    else if n.hasChildren, n.p.type != "SECTION" { try reflow(s).resize(n, to: z) } else { try edit(n, .resize(z)) } }
}
