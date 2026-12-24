import CoreGraphics

extension Scene {
  /// The innermost layer under a point of the page that new layers go into: a frame, a section, a main component or a slot of a copy.
  /// Copies take nothing outside their slots, sets of variants take nothing between their variants, and groups and locked layers are passed over.
  public func landing(_ p: CGPoint, in page: Node) -> Node {
    var best = page
    func go(_ n: Node, _ p: CGPoint) -> Bool {
      for k in n.stacked(n.children).reversed() where k.p.visible != false && k.p.pinned != true && ["FRAME", "SECTION", "SYMBOL", "INSTANCE"].contains(k.p.type ?? "") {
        guard let t = k.p.transform, abs(t.a * t.d - t.b * t.c) > 1e-9 else { continue }; let q = p.applying(t.inverted()); guard CGRect(origin: .zero, size: k.p.size ?? .zero).contains(q) else { continue }
        let takes = holds(k) && !k.isGroup && !isVariantSet(k); if takes { best = k }
        if go(k, q) || takes { return true } }
      return false }
    _ = go(page, p); return best }
  /// Why nothing new can go into a layer that `landing` found, or nil.
  public func refusal(into n: Node) -> Refusal? {
    if n.insideInstance, n.slotted < 0, let c = n.nearest, abs((c.p.factor ?? 1) - 1) > 1e-4 { return Refusal(message: "Slots in a scaled copy can't be filled yet") }
    return obstacle(into: n) }
  /// Makes something new in a frame, as one step. In one that arranges its layers it takes the place the pointer shows, as a layer dragged there does.
  public func landed(in home: Node, at p: CGPoint?, _ f: () throws -> (Step, [Node]?)) throws -> (Step, [Node]?) {
    if let o = refusal(into: home) { throw o }
    guard let p, home.arranges, let at = spot(in: home, at: p, moving: [])?.index else { return try f() }
    let last = home.children.count; var out: [Node]?
    let s = try recorded { out = try f().1
      if let l = out, !l.isEmpty, home.isGrid || at < last, l.allSatisfy({ $0.parent === home && $0.p.absolute != true }) { _ = try drop(l, into: home, at: at, by: .zero, copy: false) } }
    return (s, out) }
}
