import CoreGraphics
import Foundation

/// Layers that scroll along until they reach the top of what scrolls around them, and stay there. One inside another layer stays within that layer.
/// https://help.figma.com/hc/en-us/articles/360039818734 (Sticky)
extension Scene {
  /// Whether there is more in a frame than fits, in the way it scrolls: 1 across, 2 down, 3 either.
  public func overflows(_ n: Node, _ way: Int) -> Bool {
    guard let s = n.p.size else { return false }; let b = n.children.filter { $0.p.visible != false }.reduce(CGRect.null) { $0.union(CGRect(origin: .zero, size: $1.p.size ?? .zero).applying($1.p.transform ?? .identity)) }
    return !b.isNull && (way & 1 == 1 && b.maxX > s.width + 0.5 || way & 2 == 2 && b.maxY > s.height + 0.5) }
}
extension Stage {
  struct Stuck { let node: Weak, box: Weak?, deep: Int; var by: CGFloat = 0 }
  /// Asked for every layer once, while the player looks for what can be used. True for a sticky one it didn't know yet.
  @discardableResult public func learn(_ n: Node) -> Bool {
    let id = ObjectIdentifier(n); if let s = sticky[id], s.node.node === n { return false }
    guard let up = n.parent, up !== page, trait(n, "scrollBehavior") == 2 else { return false }
    // What scrolls around it: the nearest frame with more in it than fits, else the screen as a whole.
    var k: Node? = up, box: Node?, deep = 1, root = n; while let c = k, c !== page { if box == nil, let r = room(c), r.height > 0.5 { box = c }; root = c; deep += 1; k = c.parent }
    // What is open over the screen doesn't move with it.
    guard box != nil || root === screen else { return false }
    sticky[id] = Stuck(node: Weak(n), box: box.map(Weak.init), deep: deep); return true }
  /// Everything in a layer, as far as there is time.
  @discardableResult public func learn(in n: Node, within: Double = .infinity) -> Bool {
    var l = [n], new = false, count = 0; let end = Date().addingTimeInterval(within)
    while let k = l.popLast() { guard k.p.visible != false else { continue }; if learn(k) { new = true }; count += 1; if count & 15 == 0, Date() > end { break }; if k.hasChildren, k.p.type != "BOOLEAN_OPERATION" { l += k.children } }
    return new }

  /// Puts them where they belong for how far everything is scrolled. `box` nil: all of them. With `flat` where the design has them. Returns what has to be drawn again.
  @discardableResult public func stick(_ box: Node? = nil, flat: Bool = false) -> CGRect {
    guard !sticky.isEmpty else { return .null }; var out = CGRect.null; for (id, s) in sticky where s.node.node.map(holds) != true { sticky[id] = nil }
    // From the outside in: one can stand in another.
    for (id, s) in sticky.sorted(by: { $0.value.deep < $1.value.deep }) where box == nil || s.box?.node === box {
      guard let n = s.node.node, let up = n.parent else { continue }; let t = up.toPage; guard abs(t.a - 1) < 1e-3, abs(t.d - 1) < 1e-3, abs(t.b) + abs(t.c) < 1e-3 else { continue }
      let f = n.pageFrame.offsetBy(dx: 0, dy: -s.by), top = s.box?.node?.pageFrame.minY ?? stuckAt; var by = flat ? 0 : max(top - f.minY, 0)
      if up !== screen, up !== s.box?.node { by = min(by, max(up.pageFrame.maxY - f.maxY, 0)) }
      guard abs(by - s.by) > 0.001 else { continue }; let was = area(n); nudge(n, CGPoint(x: 0, y: by - s.by)); sticky[id]?.by = by; out = out.union(was).union(area(n)) }
    return out }
  /// The whole screen is scrolled this far.
  public func stick(top y: CGFloat) -> CGRect { guard stuckAt != max(y, 0) else { return .null }; stuckAt = max(y, 0); return stick() }
  /// How far it was moved down to stay in view.
  public func stuck(_ n: Node) -> CGFloat { sticky[ObjectIdentifier(n)].flatMap { $0.node.node === n ? $0.by : nil } ?? 0 }
}
