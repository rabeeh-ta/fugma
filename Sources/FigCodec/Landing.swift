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
  /// Where dragged layers would belong. `line` shows a place among layers that are arranged; `free` puts them in such a frame without being arranged.
  public struct Destination { public let into: Node, at: Int, line: (CGPoint, CGPoint)?, free: Bool }
  /// The frame, component or section a layer stands in. Groups and combined shapes don't count: they only follow what is in them.
  public func room(_ n: Node) -> Node? { var k = n.parent; while let q = k, q.isGroup || q.isCombined { k = q.parent }; return k }
  /// Whether all of these may go into `p`.
  /// `copy`: a copy of a main component is an instance, so it is asked for as one.
  public func welcomes(_ l: [Node], in p: Node, copy: Bool = false) -> Bool { let as1 = copy && becomeInstances(l); return l.allSatisfy { n in room(n) === p || n !== p && !p.isInside(n) && (as1 ? takesInstance(of: n, p) : (try? canLeave(n, for: p)) != nil) } }
  /// Whether copies of all of these land as instances: main components. Copies of a variant are variants only in the set they come from.
  func becomeInstances(_ l: [Node]) -> Bool { !l.isEmpty && l.allSatisfy { $0.p.type == "SYMBOL" && !$0.insideInstance } }
  private func takesInstance(of n: Node, _ p: Node) -> Bool {
    if isVariantSet(p) { return false }; guard let owner = p.p.type == "SYMBOL" ? p : p.ancestor("SYMBOL") else { return true }
    return owner !== n && (try? notNested(family(n.index).map { doc.bytes($0) }, in: owner)) != nil }
  /// The frame under the pointer that dragged layers go into. nil leaves each of them in the parent it has, and they only change their place.
  /// A frame takes what is smaller than itself. Something larger, or just as large, goes to what lies behind it. Groups take nothing this way, only in the list of layers.
  /// `free` (Control): not arranged by the frame. `keep` (Space): no other parent. `any` (Command): a frame that arranges its layers takes one of any size.
  public func destination(_ p: CGPoint, _ moving: [Node], in page: Node, free: Bool = false, keep: Bool = false, any: Bool = false, copy: Bool = false, _ welcome: ((Node) -> Bool)? = nil) -> Destination? {
    guard let first = moving.first, !isGone(first.index) else { return nil }
    let standing = moving.contains { seated($0) }, homes = moving.map { room($0) }, home = homes[0].flatMap { h in homes.allSatisfy { $0 === h } ? h : nil }, ok = welcome ?? { self.welcomes(moving, in: $0, copy: copy) }
    func arranged(_ f: Node) -> Destination? { obstacle(into: f) == nil ? spot(in: f, at: p, moving: moving).map { Destination(into: f, at: $0.index, line: $0.line, free: false) } : nil }
    if keep { return standing && !free ? home.flatMap { $0.arranges ? arranged($0) : nil } : nil }
    let z = moving.reduce(CGSize.zero) { CGSize(width: max($0.width, $1.p.size?.width ?? 0), height: max($0.height, $1.p.size?.height ?? 0)) }, mine = Set(moving.map(ObjectIdentifier.init)), areas = moving.contains { $0.p.type == "SECTION" }
    /// Among layers that are arranged, one that is hardly larger is a neighbour to move past.
    func larger(_ k: Node, _ s: CGSize) -> Bool { s.width >= z.width && s.height >= z.height && s != z && (!standing || k.parent !== home || s.width * s.height > z.width * z.height * 1.2) }
    // A set takes components, a component doesn't. With a copy, which is an instance, it is the other way round, except in the set the variants come from.
    let mains = moving.allSatisfy { $0.p.type == "SYMBOL" }, asCopies = copy && becomeInstances(moving), own = asCopies && allVariants(moving) ? first.parent : nil
    func shut(_ k: Node) -> Bool { mains && ["SYMBOL", "INSTANCE"].contains(k.p.type ?? "") && (!asCopies || own != nil && k.parent === own) }
    var best = page
    func go(_ n: Node, _ p: CGPoint) -> Bool {
      for k in n.stacked(n.children).reversed() where k.p.visible != false && k.p.pinned != true && ["FRAME", "SECTION", "SYMBOL", "INSTANCE"].contains(k.p.type ?? "") && !mine.contains(ObjectIdentifier(k)) && !shut(k) {
        guard let t = k.p.transform, let s = k.p.size, abs(t.a * t.d - t.b * t.c) > 1e-9 else { continue }; let q = p.applying(t.inverted()); guard CGRect(origin: .zero, size: s).contains(q) else { continue }
        // Of a copy only its slots take anything, whatever their size.
        let takes = k === home || (k.insideInstance || k.p.type == "INSTANCE" ? canFill(k) : !k.isGroup && (!areas || k.p.type == "SECTION") && (larger(k, s) || any && k.arranges) && (mains && (!asCopies || k === own) || !isVariantSet(k)))
        if takes { best = k }; if go(k, q) || takes { return true } }
      return false }
    _ = go(page, p); let here = homes.allSatisfy { $0 === best }
    if best.arranges {
      if here, !standing { return nil }     // what ignores auto layout already goes on doing so
      guard free else { return arranged(best) }; return obstacle(into: best) == nil ? Destination(into: best, at: best.children.count, line: nil, free: true) : nil }
    if here && !standing || !standing && !ok(best) || !canFill(best) && obstacle(into: best) != nil { return nil }
    return Destination(into: best, at: best.children.count, line: nil, free: false) }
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
