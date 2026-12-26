import Foundation
import CoreGraphics

/// Main components that were deleted and come back, components that belong together, and which variant takes the place of another.
extension Scene {
  // MARK: Deleted ones
  /// The deleted record a component belongs to, itself or the set around it, and where it was, from the page in.
  private func shelved(_ i: Int) -> (top: Int, way: [GUID])? {
    var k: Int? = i
    while let c = k { if let raw = (try? own(c))?["ancestorPathBeforeDeletion"], let l = try? items("GUID", raw) { return (c, l.compactMap { d in try? read(d) { try $0.guid() } }) }; k = parent(c) }
    return nil }
  public func canRestore(_ n: Node) -> Bool { n.p.type == "INSTANCE" && component(of: n).map { mainPlace($0) == .deleted } == true }
  /// The layer in the window that a record belongs to.
  func standing(_ i: Int) -> Node? {
    guard let shown, let c = climb(i), pages.indices.contains(c.page), pages[c.page] == shown.index else { return nil }; var n: Node? = shown
    for k in c.chain.reversed().dropFirst() { n = n?.children.first { $0.index == k } }; return n }
  /// Puts the deleted main component of a copy back where it was, a variant into its set. When that place is gone too, it goes beside the copy.
  public func restore(mainOf n: Node) throws -> (step: Step, index: Int) {
    guard let c = component(of: n), mainPlace(c) == .deleted, let (top, way) = shelved(c) else { throw Refusal(message: "This component wasn't deleted") }
    let old = way.last.flatMap { byGUID[$0] }.flatMap { !isGone($0) && climb($0) != nil ? $0 : nil }; var page: Node? = n; while let q = page, q.p.type != "CANVAS" { page = q.parent }
    guard let home = old ?? page?.index else { throw Refusal.instance }; let seat = standing(home), into = guid(of: home), key = newOrders(inRecord: into, 1)[0]
    if let seat, let o = obstacle(into: seat) { throw o }
    let s = try recorded { _ = try step { s in
      note(top, s); unlist([top]); var ch: [String: Data?] = ["parentIndex": parentField(into, key), "ancestorPathBeforeDeletion": nil as Data?]
      if old == nil { let f = n.pageFrame; ch["transform"] = matrix(.init(translationX: (f.maxX + 40).rounded(), y: f.minY.rounded())) }
      try patch(top, ch); setHeadParent(top, into); setHeadOrder(top, key)
      guard let seat else { enlist([top]); return }
      try fitted(seat, s) { _ = try include([top], in: seat, s) }
      if try isSet(home) { try thinned(seat, s) } } }
    return (s, c) }

  // MARK: Related ones
  /// A component as people know it: a variant stands for its set.
  public func whole(_ i: Int) -> Int { parent(i).flatMap { isVariants($0) ? $0 : nil } ?? i }
  /// Components that lie in the same frame or section, and those with the same path before the last slash. Without `i` itself, in the order of their names.
  public func related(_ i: Int, most: Int = 60) -> [Int] {
    let me = whole(i), home = parent(me), name = title(me), cut = name.range(of: "/", options: .backwards), path = cut.map { String(name[..<$0.lowerBound]) }; var out: [Int] = [], seen: Set<Int> = [me]
    func add(_ k: Int) { if (kind(k) == "SYMBOL" || isVariants(k)), seen.insert(k).inserted { out.append(k) } }
    if let home, mainPlace(me) != .deleted { inside(home).forEach(add) }
    if let path { let main = (try? typeID("SYMBOL")) ?? -1; for k in 0..<total() where kindNumber(k) == main && !isGone(k) { let w = whole(k); guard !seen.contains(w) else { continue }; let t = title(w); if t.hasPrefix(path + "/"), !t.dropFirst(path.count + 1).contains("/"), climb(w) != nil { add(w) } } }
    return Array(out.sorted { title($0).localizedStandardCompare(title($1)) == .orderedAscending }.prefix(most)) }
  /// The variant at the top left of a set, which is the one a set shows at first. A single component is itself.
  public func standard(_ i: Int) -> Int {
    guard kind(i) != "SYMBOL" else { return i }; let l = inside(i).filter { kind($0) == "SYMBOL" }; func at(_ k: Int) -> CGPoint { (try? load(k).transform).flatMap { $0 }.map { CGPoint(x: $0.tx, y: $0.ty) } ?? .zero }
    return l.min { let a = at($0), b = at($1); return abs(a.y - b.y) > 0.5 ? a.y < b.y : a.x < b.x } ?? i }
  /// What takes the place of component `old` when `to` is chosen, a component or a set: the variant with the most values in common.
  public func counterpart(_ old: Int?, in to: Int) -> Int {
    let first = standard(to), l = kind(to) == "SYMBOL" ? [to] : inside(to).filter { kind($0) == "SYMBOL" }; guard l.count > 1, let old else { return first }
    let v = Self.variant(title(old)); guard !v.isEmpty else { return first }; func score(_ k: Int) -> Int { let g = Dictionary(Self.variant(title(k)), uniquingKeysWith: { a, _ in a }); return v.filter { g[$0.0] == $0.1 }.count }
    let best = l.map(score).max() ?? 0; return best == 0 || score(first) == best ? first : l.first { score($0) == best } ?? first }
  /// Shows another component, or the best variant of a set, in some copies.
  public func swap(_ l: [Node], to: Int) throws -> Step { try recorded { for n in l { let k = counterpart(component(of: n), in: to); if k != component(of: n) { _ = try swap(n, to: k) } } } }

  // MARK: Between variants
  /// Fields of a copy's change that can't stay when variant `b` takes the place of `a`: the two didn't agree on them to begin with. Words always stay.
  func disagreed(_ e: [String: Data], _ a: Int, _ b: Int) throws -> Set<String> { try disagreed(e, own(a), own(b), load(a).symbol == load(b).symbol) }
  /// The layer of a component that a change at this path is about, as that component shows it.
  /// `top` has to be kept for as long as the layer is used: a layer doesn't hold on to those around it.
  func reached(_ way: [GUID], in main: Int) throws -> (top: Node, layer: Node)? {
    let top = try layer(main); var n = top; for g in way { var todo = n.children, hit: Node?; while let k = todo.popLast() { if try key(k) == g { hit = k; break }; if k.p.type != "INSTANCE" { todo += k.children } }; guard let hit else { return nil }; n = hit }; return (top, n) }
  /// `same`: whether both show the same component, where they are copies.
  func disagreed(_ e: [String: Data], _ f: [String: Data], _ g: [String: Data], _ same: Bool) throws -> Set<String> {
    var out = Set<String>(); func differ(_ k: String) -> Bool { k == "visible" ? (f[k] ?? Data([1])) != (g[k] ?? Data([1])) : f[k] != g[k] }
    for (what, set) in Self.kinds where !["Text", "Name"].contains(what) { let has = set.intersection(e.keys); guard !has.isEmpty else { continue }
      if what == "Component" { if !same { out.formUnion(has) } } else if set.contains(where: differ) { out.formUnion(has) } }
    return out }

  // MARK: Slots
  /// Whether layers of a main component can be put into a slot of their own.
  public func canWrapInSlot(_ l: [Node]) -> Bool {
    let l = tops(l); guard let first = l.first, l.allSatisfy({ !$0.insideInstance && $0.p.type != "SYMBOL" && $0.p.type != "SECTION" && $0.ancestor("SYMBOL") != nil && $0.parent === first.parent }), knows("ComponentPropDef", "slotPropConfig") else { return false }
    return l.count > 1 || !(first.p.type == "FRAME" && !first.isGroup) }
  public func wrapInSlot(_ l: [Node]) throws -> (Step, Node) {
    guard canWrapInSlot(l) else { throw Refusal(message: "Select layers inside a main component") }; var made: Node!
    return (try recorded { made = try group(l, frame: true).1; _ = try change([(made, [.rename("Slot")])]); _ = try makeProperty(made, .slot, name: "Slot") }, made) }
  /// A frame in a main component that isn't a slot yet and could be one.
  public func canBeSlot(_ n: Node) -> Bool { n.p.type == "FRAME" && !n.isGroup && n.p.stack != 3 && knows("ComponentPropDef", "slotPropConfig") && linkFields(n).contains { $0.field == .slot && $0.now == nil } }

  // MARK: Auto layout
  /// Takes auto layout away from frames and from every frame in them. Everything stays where it is. Copies keep theirs.
  public func unarrange(_ l: [Node]) throws -> Step {
    var out: [Node] = []; func go(_ n: Node) { guard n.p.type != "INSTANCE", !n.insideInstance else { return }; if (n.p.stack ?? 0) != 0 { out.append(n) }; n.children.forEach(go) }; tops(l).forEach(go)
    guard !out.isEmpty else { throw Refusal(message: "There is no auto layout here") }; return try recorded { for n in out { _ = try change([(n, [.flow(.direction(0))])]) } } }
}
