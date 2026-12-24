import Foundation
import CoreGraphics

/// Of the layers in view: how many have a colour, and how many are drawn in another way than before.
public struct InView: Sendable {
  public internal(set) var coloured = 0, changed = 0
  /// Something large in view was never built, so what it looked like isn't known.
  public internal(set) var unsure = false
  public init() {}
  /// For tests.
  public init(changed: Int, of n: Int) { self.changed = changed; coloured = n }
  mutating func add(_ o: InView) { coloured += o.coloured; changed += o.changed; unsure = unsure || o.unsure }
  /// So little that it is easily missed: one to three layers while most stay, or under a tenth.
  public var isFew: Bool { changed > 0 && (changed <= 3 && changed * 2 < coloured || changed * 10 < coloured) }

  /// `o` as it is on the page, `f` the same built anew. Needs the document. `deep`: with everything inside.
  init(_ o: Node, _ f: Node, deep: Bool, in view: CGRect, _ pause: () -> Void) {
    var v = view, up = o.parent; while let q = up, q.p.type != "CANVAS" { if q.p.visible == false || q.p.type == "BOOLEAN_OPERATION" { return }; if q.clips { v = v.intersection(q.pageFrame); if v.isNull { return } }; up = q.parent }
    var n = 0; look(o, f, o.toPage, v, deep, view.width * view.height, &n, pause) }
  private mutating func look(_ o: Node, _ f: Node, _ t: CGAffineTransform, _ v: CGRect, _ deep: Bool, _ area: CGFloat, _ n: inout Int, _ pause: () -> Void) {
    n += 1; if n % 64 == 0 { pause() }; if o.p.visible == false && f.p.visible == false { return }
    let box = CGRect(origin: .zero, size: o.p.size ?? .zero).applying(t).insetBy(dx: -0.5, dy: -0.5), here = box.intersects(v)
    func paints(_ p: Props) -> Bool { ((p.fills ?? []) + (p.strokes ?? [])).contains { $0.visible && $0.opacity > 0 } }
    if here { let c = !o.p.looksLike(f.p); if c { changed += 1 }; if c || paints(o.p) { coloured += 1 } }
    guard deep, o.p.type != "BOOLEAN_OPERATION" else { return }; let inner = o.clips ? v.intersection(box) : v; if inner.isNull { return }
    guard o.loaded else { let s = box.intersection(v); if o.hasChildren, !s.isNull, s.width * s.height > area * 0.02 { unsure = true }; return }
    guard f.loaded else { return }; let a = o.children, b = f.children; guard a.count == b.count else { if here { changed += 1; coloured += 1 }; return }
    for (x, y) in zip(a, b) where x.index == y.index { look(x, y, (x.p.transform ?? .identity).concatenating(t), inner, true, area, &n, pause) } }
}
