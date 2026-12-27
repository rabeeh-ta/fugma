import Foundation
import CoreGraphics

/// What the maker of a component wants a slot to be used for. The rules guide, they never stand in the way.
public struct SlotRules: Equatable, Sendable {
  /// Layers that come in fill the slot across its flow. An empty slot can always be seen. Only instances of the preferred components belong in it.
  public var fills = false, showsEmpty = false, onlyPreferred = false
  public var least: Int?, most: Int?
  public init(fills: Bool = false, showsEmpty: Bool = false, onlyPreferred: Bool = false, least: Int? = nil, most: Int? = nil) { self.fills = fills; self.showsEmpty = showsEmpty; self.onlyPreferred = onlyPreferred; self.least = least; self.most = most }
  public var isLimited: Bool { least != nil || most != nil || onlyPreferred }
}
/// One of the limits of a slot, and whether the layers in it keep to it.
public struct SlotLimit: Equatable, Sendable { public enum Kind: Equatable, Sendable { case least(Int), most(Int), preferred }
  public let kind: Kind, met: Bool }
/// A slot of an instance with its limits. `strangers`: layers in it that aren't preferred.
public struct SlotReport { public let slot: Node, name: String, count: Int, limits: [SlotLimit], strangers: [Node]
  public var met: Bool { limits.allSatisfy(\.met) } }

extension Scene {
  /// The record that has the definition of the property a slot follows, and the property's id there.
  private func source(_ p: Node) -> (home: Int, id: GUID)? {
    guard p.isSlot, let def = linked(p, "SLOT_CONTENT_ID"), let m = p.insideInstance ? p.nearest.flatMap(component) : p.ancestor("SYMBOL")?.index else { return nil }
    return (listHome(m), defs(m).first { $0.id == def }?.up ?? def) }
  private func definition(_ home: Int, _ id: GUID) -> [String: Data]? {
    for d in (try? items("ComponentPropDef", own(home)["componentPropDefs"])) ?? [] { guard let f = try? fields("ComponentPropDef", d), let g = f["id"], (try? read(g) { try $0.guid() }) == id else { continue }; return f }; return nil }
  private func rules(_ f: [String: Data]?) -> SlotRules {
    guard let d = f?["slotPropConfig"], let c = try? fields("SlotPropConfig", d) else { return SlotRules() }
    func on(_ k: String) -> Bool { c[k].map { $0 != Data([0]) } ?? false }; func number(_ k: String) -> Int? { c[k].flatMap { try? read($0) { try $0.varuint() } }.flatMap { $0 > 0 ? $0 : nil } }
    return SlotRules(fills: on("stretchChildOnInsert"), showsEmpty: on("displayByDefault"), onlyPreferred: on("allowPreferredValuesOnly"), least: number("minChildren"), most: number("maxChildren")) }
  private func keys(_ f: [String: Data]?) -> Set<String> {
    Set(((try? items("InstanceSwapPreferredValue", fields("ComponentPropPreferredValues", f?["preferredValues"] ?? Data([0]))["instanceSwapValues"])) ?? []).compactMap { d in (try? fields("InstanceSwapPreferredValue", d))?["key"].flatMap { try? read($0) { try $0.string() } } }.filter { !$0.isEmpty }) }

  /// The rules of a slot, in a main component or in a copy.
  public func slotRules(_ p: Node) -> SlotRules { guard canHaveSlots, let s = source(p) else { return SlotRules() }; return rules(definition(s.home, s.id)) }
  /// The rules of a slot property of a main component or a set, with what is written about it and how many preferred components it names.
  public func slotSettings(_ n: Node, _ id: GUID) -> (rules: SlotRules, note: String, preferred: Int) {
    guard let h = mainHome(n), let f = definition(h.index, id) else { return (SlotRules(), "", 0) }
    return (rules(f), f["description"].flatMap { try? read($0) { try $0.string() } } ?? "", keys(f).count) }
  /// Where the preferred components of a slot are looked up: the component and the property's id. For `preferred`.
  public func slotSource(_ p: Node) -> (part: Int, def: GUID)? { source(p).map { ($0.home, $0.id) } }
  /// The slot in a copy that a property of its component is about. In a set, the variant's property stands for one of the set.
  public func slot(of n: Node, for id: GUID) -> Node? {
    let up = component(of: n).flatMap { allDefs($0).first { $0.id == id }?.up }; return slots(of: n).first { let d = slotSource($0)?.def; return d != nil && (d == id || d == up) } }
  /// The slots of a copy that have limits, or the one that is given. Every layer in a slot counts, hidden ones too.
  public func slotReports(_ n: Node) -> [SlotReport] {
    guard canHaveSlots else { return [] }; return (n.isSlot && n.insideInstance ? [n] : slots(of: n)).compactMap(slotReport) }
  public func slotReport(_ p: Node) -> SlotReport? {
    guard p.isSlot, p.insideInstance, let s = source(p), let f = definition(s.home, s.id) else { return nil }; let r = rules(f); guard r.isLimited else { return nil }; let l = p.children, want = keys(f)
    // Without a list nothing is preferred, so there is nothing to keep to.
    let odd = r.onlyPreferred && !want.isEmpty ? l.filter { n in guard n.p.type == "INSTANCE", let c = component(of: n) else { return true }; return ![c, setOf(c)].compactMap { $0 }.contains { partKey(of: $0).map(want.contains) ?? false } } : []
    var out: [SlotLimit] = []; if let a = r.least { out.append(.init(kind: .least(a), met: l.count >= a)) }; if let b = r.most { out.append(.init(kind: .most(b), met: l.count <= b)) }; if r.onlyPreferred, !want.isEmpty { out.append(.init(kind: .preferred, met: odd.isEmpty)) }
    return out.isEmpty ? nil : SlotReport(slot: p, name: f["name"].flatMap { try? read($0) { try $0.string() } } ?? "Slot", count: l.count, limits: out, strangers: odd) }

  /// Layers that came into a slot in this step, and which slot that was.
  private func arrived(_ s: Step) -> [(slot: Node, new: [Node])] {
    s.parents.compactMap { p in guard p.node.isSlot else { return nil }; let was = Set(p.before.map(ObjectIdentifier.init)), new = p.node.children.filter { !was.contains(ObjectIdentifier($0)) }; return new.isEmpty ? nil : (p.node, new) } }
  /// Lets layers that came into a slot fill it across its flow, where its maker wants that. It belongs to the same step.
  /// A slot that is as large as its layers across its flow has nothing to fill, so there they keep their size.
  public func fillSlots(_ s: Step) throws {
    guard canHaveSlots, !s.isEmpty else { return }
    for (p, new) in arrived(s) { guard let m = p.p.stack, m == 1 || m == 2, !p.hugs(2 - m), slotRules(p).fills else { continue }; let l = new.filter { $0.p.absolute != true && !isGone($0.index) }; guard !l.isEmpty else { continue }
      s.absorb(try change(l.map { ($0, [.flow(.size(2 - m, .fill))]) })) } }
  /// The slots of copies that got or lost layers in this step and don't keep to their limits now.
  public func slotTrouble(_ s: Step) -> [SlotReport] {
    guard canHaveSlots else { return [] }; return s.parents.compactMap { p in guard p.node.isSlot, p.node.insideInstance, p.before.count != p.node.children.count || !arrived(s).isEmpty else { return nil }; return slotReport(p.node).flatMap { $0.met ? nil : $0 } } }

  /// Changes what is written about a property.
  public func describeProperty(_ n: Node, _ id: GUID, _ text: String) throws -> Step {
    guard let h = mainHome(n), definition(h.index, id) != nil else { throw Refusal(message: "That property isn't there any more") }; guard knows("ComponentPropDef", "description") else { throw Refusal(message: "This file is too old for that") }; guard slotSettings(n, id).note != text else { return Step() }
    return try step { s in note(h, s); try patch(h.index, ["componentPropDefs": encoded(list: try items("ComponentPropDef", own(h.index)["componentPropDefs"]).map { d in guard let g = try fields("ComponentPropDef", d)["id"], try read(g, { try $0.guid() }) == id else { return d }
      return try rewrite("ComponentPropDef", d, ["description": text.isEmpty ? nil : encoded(text: text)]) })]) } }
}

/// The place of a slot on its page.
public struct SlotBox: Equatable, Sendable { public let size: CGSize, toPage: CGAffineTransform }
extension Scene {
  /// The slots of the component or the instance around a layer, the outermost one, as places on the page. Looks at no more than `most` layers.
  public func slotBoxes(around n: Node, most: Int = 2000) -> [SlotBox] {
    guard canHaveSlots else { return [] }; var top: Node?, k: Node? = n; while let q = k { if q.p.type == "INSTANCE" || q.p.type == "SYMBOL" { top = q }; k = q.parent }; guard let top else { return [] }
    var out: [SlotBox] = [], left = most
    func go(_ n: Node) { for c in n.children where c.p.visible != false { left -= 1; guard left > 0 else { return }; if c.isSlot, let z = c.p.size { out.append(SlotBox(size: z, toPage: c.toPage)); if c.insideInstance { continue } }; go(c) } }
    go(top); return out }

  /// The ids by which layers know the slot properties whose empty slots can always be seen. Reads every component, so not for the main thread.
  public func slotsAlwaysShown(_ pause: () -> Void) -> Set<GUID> {
    guard canHaveSlots else { return [] }; var seen = Set<Int>(), out = Set<GUID>()
    for i in records(of: "SYMBOL") { pause(); guard !isGone(i) else { continue }; let h = listHome(i); guard seen.insert(h).inserted else { continue }
      passing { let l = ((try? items("ComponentPropDef", own(h)["componentPropDefs"])) ?? []).compactMap { d -> GUID? in guard let f = try? fields("ComponentPropDef", d), rules(f).showsEmpty else { return nil }; return f["id"].flatMap { try? read($0) { try $0.guid() } } }
        for id in l { out.insert(id); out.formUnion(names(of: id, h)) } } }
    return out }
  /// Empty slots on a page that follow one of these properties, in main components and in copies. Not for the main thread.
  public func emptySlots(on page: Int, _ ids: Set<GUID>, _ pause: () -> Void) -> [SlotBox] {
    guard !ids.isEmpty else { return [] }; var out: [SlotBox] = [], holds: [Int: Bool] = [:]
    func component(_ i: Int) -> Int? { passing { (try? load(i)).flatMap { $0.swapped ?? $0.symbol } }.flatMap(position) }
    func mine(_ i: Int) -> Bool { passing { (try? load(i))?.refs?.contains { $0.field == "SLOT_CONTENT_ID" && ids.contains($0.def) } ?? false } }
    /// Whether such a slot is somewhere in this component, also in a copy inside it.
    func has(_ s: Int, _ deep: Int) -> Bool {
      if let h = holds[s] { return h }; guard deep < 30 else { return false }; holds[s] = false
      let h = family(s).contains { k in kind(k) == "FRAME" ? mine(k) : kind(k) == "INSTANCE" && component(k).map { has($0, deep + 1) } == true }; holds[s] = h; return h }
    for k in family(page) where !isGone(k) && out.count < 2000 {
      let t = kind(k); guard t == "INSTANCE" || t == "FRAME" else { continue }; pause()
      if t == "FRAME" { guard ownKids(k), mine(k), let p = spotOnPage(k) else { continue }; out.append(SlotBox(size: p.size, toPage: p.toPage)); continue }
      guard component(k).map({ has($0, 0) }) == true, let p = spotOnPage(k) else { continue }
      passing { guard let root = try? layer(k) else { return }; let up = (root.p.transform ?? .identity).inverted().concatenating(p.toPage)
        func go(_ n: Node) { for c in n.children where c.p.visible != false { if c.isSlot, c.children.isEmpty, let z = c.p.size, c.p.refs?.contains(where: { ids.contains($0.def) }) == true { out.append(SlotBox(size: z, toPage: c.toPage.concatenating(up))) }; go(c) } }
        go(root) } }
    return out }
  /// Whether a record has nothing in it.
  private func ownKids(_ i: Int) -> Bool { family(i).count == 1 }
}
