import CoreGraphics

/// A section takes in what lies wholly inside it once it is moved or made larger over it, and what is moved into it from the keyboard. Something moved all the way out of it with the keys leaves it.
/// https://help.figma.com/hc/en-us/articles/9771500257687
extension Scene {
  private func area(_ n: Node) -> CGRect { n.pageFrame }
  private func onGround(_ n: Node) -> Bool { !n.insideInstance && ["CANVAS", "SECTION"].contains(n.parent?.p.type ?? "") && n.p.size != nil }
  /// Part of the step in which these layers got another place or size. `keys`: they were moved from the keyboard, so they go into sections and out of them too, not only the other way round.
  public func settleSections(_ l: [Node], keys: Bool) throws {
    let l = tops(l).filter(onGround); guard !l.isEmpty else { return }; let mine = Set(l.map(ObjectIdentifier.init))
    if keys { var by: [(home: Node, l: [Node])] = []
      for n in l { let f = area(n); var top = n.parent!; while top.p.type == "SECTION", let q = top.parent { top = q }
        /// The innermost section all of it lies in.
        func deepest(_ k: Node) -> Node? { for s in k.children.reversed() where s.p.type == "SECTION" && s !== n && !mine.contains(ObjectIdentifier(s)) && s.p.visible != false && s.p.pinned != true && area(s).contains(f) { return deepest(s) ?? s }; return nil }
        var home = deepest(top); if home == nil { var k = n.parent!; while k.p.type == "SECTION", !area(k).intersects(f), let q = k.parent { k = q }; home = k }
        if let h = home, h !== n.parent, !(h.p.type == "SECTION" && n.parent?.isInside(h) == true && area(n.parent!).intersects(f)) { if let i = by.firstIndex(where: { $0.home === h }) { by[i].l.append(n) } else { by.append((h, [n])) } } }
      for (h, l) in by where l.allSatisfy({ (try? canLeave($0, for: h)) != nil }) { _ = try move(l, into: h, at: h.children.count) } }
    for s in l where s.p.type == "SECTION" { guard let up = s.parent else { continue }; let f = area(s)
      let new = up.children.filter { $0 !== s && !mine.contains(ObjectIdentifier($0)) && $0.p.visible != false && $0.p.pinned != true && $0.p.size != nil && f.contains(area($0)) }
      if !new.isEmpty { _ = try move(new, into: s, at: s.children.count) } } }
}
