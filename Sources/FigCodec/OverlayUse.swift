import Foundation

/// Which frames open over others, and what an interaction can scroll to: what the prototype tab shows and offers.
extension Scene {
  /// The frames of a page that interactions open over another one, each with the layers that do it. Reads the records only. `rest` is called between the screens.
  public func overlayUses(_ page: Int, _ rest: () -> Void = {}) -> [Int: [Int]] {
    var out: [Int: [Int]] = [:], parts: [Int: Set<Int>] = [:]
    func opened(_ d: Data?) -> Set<Int> {
      guard let d, let l = try? items("PrototypeInteraction", d) else { return [] }; var o = Set<Int>()
      for r in l { guard let f = try? fields("PrototypeInteraction", r), f["isDeleted"].map({ $0.first == 0 }) ?? true else { continue }
        for a in (try? link(f))?.every ?? [] { switch a.kind { case .over, .swap: if let t = a.target { o.insert(t) }; default: break } } }
      return o }
    /// What one layer opens, an instance also with its changes and with what its component does.
    func mine(_ k: Int, _ deep: Int) -> Set<Int> {
      guard let f = try? own(k) else { return [] }; var o = opened(f["prototypeInteractions"]); guard kind(k) == "INSTANCE" else { return o }
      for e in (try? overrides(f)) ?? [] { if let g = try? fields("NodeChange", e.data) { o.formUnion(opened(g["prototypeInteractions"])) } }
      if deep < 12, let s = (try? load(k)).flatMap({ $0.swapped ?? $0.symbol }).flatMap({ byGUID[$0] }) { o.formUnion(part(s, deep + 1)) }; return o }
    func part(_ s: Int, _ deep: Int) -> Set<Int> {
      if let p = parts[s] { return p }; parts[s] = []; var o = mine(s, deep), todo = inside(s); while let k = todo.popLast() { o.formUnion(mine(k, deep)); todo += inside(k) }; parts[s] = o; return o }
    func look(_ i: Int, _ deep: Int) { for k in inside(i) { if kind(k) == "SECTION", deep < 4 { look(k, deep + 1); continue }; rest(); var todo = [k]; while let q = todo.popLast() { for t in mine(q, 0) { out[t, default: []].append(q) }; todo += inside(q) } } }
    look(page, 0); return out }

  /// The layers that an interaction on `n` can scroll to: the direct children of the frames around it that scroll, those of the nearest frame first. A frame on the page scrolls whenever its contents are larger.
  /// https://help.figma.com/hc/en-us/articles/360040035874 (Scroll to)
  public func scrollGoals(_ n: Node) -> [Node] {
    var out: [Node] = [], from = n, k = n.parent
    while let f = k, f.p.type != "CANVAS", f.p.type != "SECTION" {
      let top = ["CANVAS", "SECTION"].contains(f.parent?.p.type ?? "CANVAS"); if !f.insideInstance, f.p.type != "INSTANCE", top || playTraits(f).scrolls > 0 { out += f.children.reversed().filter { $0 !== from && $0.p.visible != false } }; from = f; k = f.parent }
    return out }
}
extension Scene { public func staysFixed(_ n: Node) -> Bool { isPinned(n) } }
extension LinkItem {
  /// The steps that open this frame over another one.
  public func steps(over t: Int) -> [Int] { steps.indices.filter { k in guard case .does(let a) = steps[k], a.target == t else { return false }; switch a.kind { case .over, .swap: return true; default: return false } } }
}
extension Scene {
  /// The interactions an instance has because of the variant it shows. Figma lists them apart, as "Variant interactions". https://help.figma.com/hc/en-us/articles/360061175334
  public func variantItems(_ n: Node) -> Set<Data> { guard n.p.type == "INSTANCE", let s = component(of: n), setOf(s) != nil, let from = try? linksBelow(n) else { return [] }; return from }
}
