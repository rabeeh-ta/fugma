import Foundation
import CoreGraphics

/// A property of a main component or a set, and how many layers follow it.
public struct MainProperty { public let id: GUID, name: String, kind: ComponentProperty.Kind, value: Scene.Value?, links: Int }
/// What a layer in a main component can take from a property.
public enum LinkField: String, CaseIterable { case visible = "VISIBLE", text = "TEXT_DATA", component = "OVERRIDDEN_SYMBOL_ID", slot = "SLOT_CONTENT_ID"
  public var kind: ComponentProperty.Kind { switch self { case .visible: return .bool; case .text: return .text; case .component: return .component; case .slot: return .slot } } }

/// Properties of main components: the list, their standard values, and the layers that follow them.
/// A set keeps the list for all its variants; each variant has ids of its own that point to it, and its layers use those.
extension Scene {
  private static let types: [String: ComponentProperty.Kind] = ["TEXT": .text, "BOOL": .bool, "INSTANCE_SWAP": .component, "SLOT": .slot]
  private func typeName(_ k: ComponentProperty.Kind) -> String { switch k { case .text: return "TEXT"; case .bool: return "BOOL"; case .component: return "INSTANCE_SWAP"; case .slot: return "SLOT" } }
  /// The record that has the list: the set around a variant, or else the component.
  func listHome(_ main: Int) -> Int { setOf(main) ?? main }
  /// The main component a layer is in, or is itself. For a set, the set.
  func mainHome(_ n: Node) -> Node? {
    if n.insideInstance { return nil }; if isVariantSet(n) { return n }
    guard let m = n.p.type == "SYMBOL" ? n : n.ancestor("SYMBOL") else { return nil }; if let p = m.parent, isVariantSet(p) { return p }; return m }
  private func mains(in home: Int) -> [Int] { kind(home) == "SYMBOL" ? [home] : inside(home).filter { kind($0) == "SYMBOL" } }
  /// The ids by which layers know property `id`.
  func names(of id: GUID, _ home: Int) -> Set<GUID> { kind(home) == "SYMBOL" ? [id] : Set(mains(in: home).flatMap { defs($0).filter { $0.up == id }.map(\.id) }) }
  /// Layers of a component that follow any property, with what they follow.
  private func followers(_ home: Int) -> [(index: Int, refs: [PropRef])] { mains(in: home).flatMap(family).compactMap { i in guard let r = (try? load(i))?.refs, !r.isEmpty else { return nil }; return (i, r) } }

  public func mainProperties(_ n: Node) -> [MainProperty] {
    guard let h = mainHome(n)?.index else { return [] }; let l = followers(h).flatMap(\.refs).map(\.def)
    return defs(h).filter { !$0.gone }.sorted { $0.order.utf8.lexicographicallyPrecedes($1.order.utf8) }.compactMap { d in guard let k = Self.types[d.type] else { return nil }; let ids = names(of: d.id, h)
      return MainProperty(id: d.id, name: d.name, kind: k, value: d.initial, links: l.filter { ids.contains($0) }.count) }
  }
  /// What this layer could follow, and what it does follow.
  public func linkFields(_ n: Node) -> [(field: LinkField, now: GUID?)] {
    guard !n.insideInstance, n.p.type != "SYMBOL", let h = mainHome(n), h !== n, let m = n.ancestor("SYMBOL") else { return [] }
    var l: [LinkField] = [.visible]; switch n.p.type { case "TEXT": l.append(.text); case "INSTANCE": l.append(.component); case "FRAME" where !n.isGroup && n.p.stack != 3: l.append(.slot); default: break }
    let has = (try? load(n.index))?.refs ?? [], mine = defs(m.index); return l.map { f in (f, has.first { $0.field == f.rawValue }.flatMap { r in mine.first { $0.id == r.def }.map { $0.up ?? $0.id } }) }
  }

  // MARK: The list
  private func relist(_ i: Int, _ s: Step, _ f: ([(id: GUID, up: GUID?, data: Data)]) throws -> [Data]) throws {
    let l = try items("ComponentPropDef", own(i)["componentPropDefs"]).map { d in let f = try fields("ComponentPropDef", d); func id(_ k: String) throws -> GUID? { try f[k].map { try read($0) { try $0.guid() } } }; return (try id("id") ?? 0, try id("parentPropDefId"), d) }
    let new = try f(l); note(i, s); try patch(i, ["componentPropDefs": new.isEmpty ? nil : encoded(list: new)]) }
  private func free(_ name: String, _ home: Int) -> String {
    let used = Set(defs(home).filter { !$0.gone }.map(\.name)); guard used.contains(name) else { return name }; var k = 2; while used.contains("\(name) \(k)") { k += 1 }; return "\(name) \(k)" }
  private func said(_ s: String) throws -> String { let n = s.filter { $0 != "\0" && !$0.isNewline }.trimmingCharacters(in: .whitespaces); guard !n.isEmpty else { throw Refusal(message: "A property needs a name") }; return n }
  private func worth(_ kind: ComponentProperty.Kind, _ v: Value?) throws -> (old: Data, new: Data?) {
    if let v { let f = try fields("ComponentPropAssignment", assignment(0, v)); return (f["value"] ?? Data([0]), f["varValue"]) }
    guard kind == .slot, knows("VariableAnyValue", "slotContentIdValue") else { return (Data([0]), nil) }
    let none = try rewrite("SlotContentId", Data([0]), ["guid": encoded(guid: Self.noStyle)])
    return (Data([0]), try rewrite("VariableData", Data([0]), ["value": try rewrite("VariableAnyValue", Data([0]), ["slotContentIdValue": none]), "dataType": enumeration("VariableDataType", "SLOT_CONTENT_ID"), "resolvedDataType": enumeration("VariableResolvedDataType", "SLOT_CONTENT_ID")])) }
  private func add(_ name: String, _ kind: ComponentProperty.Kind, _ v: Value?, _ h: Int, _ s: Step) throws -> GUID {
    if kind == .slot, !knows("ComponentPropDef", "slotPropConfig") { throw Refusal(message: "This file is too old for slots") }
    let id = fresh(), child = fresh(), w = try worth(kind, v), last = defs(h).filter { $0.type != "VARIANT" }.map { $0.order }.max { $0.utf8.lexicographicallyPrecedes($1.utf8) } ?? ""
    let few = kind == .component || kind == .slot ? try rewrite("ComponentPropPreferredValues", Data([0]), ["instanceSwapValues": encoded(0)]) : Data([0])
    let step = last.utf8.count == 1 && last.utf8.first! < 125 ? String(UnicodeScalar(last.utf8.first! + 1)) : last.isEmpty ? "\"" : Self.between(last, nil)
    let d = try rewrite("ComponentPropDef", Data([0]), ["id": encoded(guid: id), "name": encoded(text: name), "initialValue": w.old, "sortPosition": encoded(text: step), "type": enumeration("ComponentPropType", typeName(kind)), "preferredValues": few, "varValue": w.new].filter { knows("ComponentPropDef", $0.key) })
    try relist(h, s) { $0.map(\.data) + [d] }
    if self.kind(h) != "SYMBOL" { let c = try rewrite("ComponentPropDef", Data([0]), ["id": encoded(guid: child), "parentPropDefId": encoded(guid: id)]); for m in mains(in: h) { try relist(m, s) { $0.map(\.data) + [c] } } }
    return id
  }
  private func home(_ n: Node) throws -> Node { guard let h = mainHome(n) else { throw Refusal(message: "Properties belong to a main component") }; return h }
  private func def(_ id: GUID, _ h: Int) throws -> Def { guard let d = defs(h).first(where: { $0.id == id && !$0.gone }) else { throw Refusal(message: "That property isn't there any more") }; return d }

  public var canHaveSlots: Bool { knows("ComponentPropDef", "slotPropConfig") }
  public func addProperty(_ n: Node, _ name: String, _ v: Value?, slot: Bool = false) throws -> (Step, GUID) {
    let h = try home(n), k: ComponentProperty.Kind; switch v { case .text: k = .text; case .bool: k = .bool; case .component: k = .component; case nil: guard slot else { throw Refusal(message: "Choose a value first") }; k = .slot }
    let t = free(try said(name), h.index); var id: GUID = 0; let s = try step { s in id = try add(t, k, v, h.index, s) }; return (s, id)
  }
  public func renameProperty(_ n: Node, _ id: GUID, to name: String) throws -> Step {
    let h = try home(n), t = try said(name), d = try def(id, h.index); guard d.name != t else { return Step() }; if defs(h.index).contains(where: { !$0.gone && $0.id != id && $0.name == t }) { throw Refusal(message: "There is a property called “\(t)” already") }
    return try step { s in try relist(h.index, s) { try $0.map { $0.id == id ? try rewrite("ComponentPropDef", $0.data, ["name": encoded(text: t)]) : $0.data } } }
  }
  /// One of the components that a property for swapping, or a slot, offers first. `part` is nil when this file doesn't have it.
  public struct Preferred: Equatable, Sendable { public let key: String, isSet: Bool, part: Int? }
  /// A component as one that can be offered first. Figma names them by the key a library gives them, so one that was only ever in this file has none.
  public func asPreferred(_ i: Int) -> Preferred? { let i = setOf(i) ?? i; return partKey(of: i).map { Preferred(key: $0, isSet: kind(i) != "SYMBOL", part: i) } }
  /// Reads through the file for the components, so not for the main thread.
  public func preferredParts(_ n: Node, _ id: GUID) -> [Preferred] {
    guard let h = mainHome(n), let f = try? preferredItems(h.index, id) else { return [] }; let all = partKeys(Set(f.map(\.key))); return f.map { Preferred(key: $0.key, isSet: $0.isSet, part: all[$0.key]) } }
  private func preferredItems(_ h: Int, _ id: GUID) throws -> [(key: String, isSet: Bool, data: Data)] {
    guard let f = try items("ComponentPropDef", own(h)["componentPropDefs"]).map({ try fields("ComponentPropDef", $0) }).first(where: { try $0["id"].map { try read($0) { try $0.guid() } } == id }),
      let l = try fields("ComponentPropPreferredValues", f["preferredValues"] ?? Data([0]))["instanceSwapValues"] else { return [] }; let set = try enumeration("InstanceSwapPreferredValueType", "STATE_GROUP")
    return try items("InstanceSwapPreferredValue", l).compactMap { d in let f = try fields("InstanceSwapPreferredValue", d); guard let k = try f["key"].map({ try read($0) { try $0.string() } }), !k.isEmpty else { return nil }; return (k, f["type"] == set, d) } }
  /// Chooses which components a property offers first, in this order. Ones that are named already keep what is written about them.
  public func setPreferred(_ n: Node, _ id: GUID, _ l: [Preferred]) throws -> Step {
    let h = try home(n); _ = try def(id, h.index); guard knows("ComponentPropDef", "preferredValues"), knows("InstanceSwapPreferredValue", "key") else { throw Refusal(message: "This file is too old for preferred instances") }
    var seen = Set<String>(); let want = l.filter { seen.insert($0.key).inserted }, has = try preferredItems(h.index, id); guard want.map(\.key) != has.map(\.key) else { return Step() }
    let new = try want.map { p in try has.first { $0.key == p.key }?.data ?? rewrite("InstanceSwapPreferredValue", Data([0]), ["type": enumeration("InstanceSwapPreferredValueType", p.isSet ? "STATE_GROUP" : "COMPONENT"), "key": encoded(text: p.key)]) }
    return try step { s in try relist(h.index, s) { try $0.map { d in guard d.id == id else { return d.data }; let was = try fields("ComponentPropDef", d.data)["preferredValues"] ?? Data([0]); return try rewrite("ComponentPropDef", d.data, ["preferredValues": rewrite("ComponentPropPreferredValues", was, ["instanceSwapValues": encoded(list: new)])]) } } } }
  /// Takes a property away. Layers that followed it keep what they show now.
  public func deleteProperty(_ n: Node, _ id: GUID) throws -> Step {
    let h = try home(n), nodes = shownLayers(h); _ = try def(id, h.index)
    return try step { s in let ids = names(of: id, h.index)
      for (i, r) in followers(h.index) where r.contains(where: { ids.contains($0.def) }) { if let k = nodes[i] { note(k, s) } else { note(i, s) }; for q in r where ids.contains(q.def) { try link(i, q.field, nil) }; if let k = nodes[i] { reload(k) } }
      try relist(h.index, s) { $0.filter { $0.id != id }.map(\.data) }; if kind(h.index) != "SYMBOL" { for m in mains(in: h.index) { try relist(m, s) { $0.filter { $0.up != id }.map(\.data) } } } }
  }
  /// Changes what copies show unless they say otherwise. The layers that follow the property show it too.
  public func setStandard(_ n: Node, _ id: GUID, _ v: Value) throws -> Step {
    let h = try home(n), d = try def(id, h.index); guard d.initial != v else { return Step() }
    return try recorded { _ = try step { s in try initial(h.index, id, v, s) }; try spread(v, names(of: id, h.index), h) }
  }
  private func initial(_ h: Int, _ id: GUID, _ v: Value, _ s: Step) throws {
    let w = try worth(.text, v); try relist(h, s) { try $0.map { $0.id == id ? try rewrite("ComponentPropDef", $0.data, ["initialValue": w.old, "varValue": w.new].filter { knows("ComponentPropDef", $0.key) }) : $0.data } } }
  /// The layers of a component as they are on the page, without what is inside copies in it.
  private func shownLayers(_ h: Node) -> [Int: Node] { var out: [Int: Node] = [:], todo = [h]; while let n = todo.popLast() { out[n.index] = n; if n.p.type != "INSTANCE" { todo += n.children } }; return out }
  private func spread(_ v: Value, _ ids: Set<GUID>, _ h: Node, except: Int? = nil) throws {
    let l = shownLayers(h); for (i, r) in followers(h.index) where i != except { guard let k = l[i] else { continue }; for q in r where ids.contains(q.def) { try show(v, k, q.field) } } }
  /// Makes one layer show a value.
  private func show(_ v: Value, _ k: Node, _ field: String) throws {
    switch v {
    case .bool(let b): if field == LinkField.visible.rawValue, (k.p.visible != false) != b { _ = try change([(k, [.visible(b)])]) }
    case .text(let t): guard field == LinkField.text.rawValue, k.isWords, k.p.text != t else { return }; try offPath(k); var m = try textModel(k)
      if let f = m.missingFonts.first { throw Refusal(message: "\(f) isn't on this Mac, so this text can't be changed") }
      m.replace(0..<m.chars.count, with: t, style: m.ids.first ?? 0); let new = m; _ = try changeText(k) { try $0.write(k, new) }
    case .component(let i): if field == LinkField.component.rawValue, component(of: k) != i { _ = try swap(k, to: i) } }
  }

  // MARK: Layers
  /// Writes both notes a layer has about following a property.
  private func link(_ i: Int, _ field: String, _ id: GUID?) throws {
    let f = try own(i), code = enumeration("ComponentPropNodeField", field), place = enumeration("VariableField", field)
    var refs = try items("ComponentPropRef", f["componentPropRefs"]).filter { try fields("ComponentPropRef", $0)["componentPropNodeField"] ?? Data([0]) != code }
    if let id { refs.append(try rewrite("ComponentPropRef", Data([0]), ["defID": encoded(guid: id), "componentPropNodeField": code])) }
    var ch: [String: Data?] = ["componentPropRefs": refs.isEmpty ? nil : encoded(list: refs)]
    if knows("NodeChange", "parameterConsumptionMap"), knows("VariableAnyValue", "propRefValue") {
      let map = f["parameterConsumptionMap"], was = try map.map { try items("VariableDataMapEntry", fields("VariableDataMap", $0)["entries"]) } ?? []; var l = try was.filter { try fields("VariableDataMapEntry", $0)["variableField"] != place }
      if let id { let type = ["VISIBLE": "BOOLEAN", "TEXT_DATA": "TEXT_DATA", "OVERRIDDEN_SYMBOL_ID": "SYMBOL_ID", "SLOT_CONTENT_ID": "SLOT_CONTENT_ID"][field] ?? "BOOLEAN"
        let v = try rewrite("VariableData", Data([0]), ["value": try rewrite("VariableAnyValue", Data([0]), ["propRefValue": try rewrite("PropRefValue", Data([0]), ["defId": encoded(guid: id)])]), "dataType": enumeration("VariableDataType", "PROP_REF"), "resolvedDataType": enumeration("VariableResolvedDataType", type)])
        l.append(try rewrite("VariableDataMapEntry", Data([0]), ["variableData": v, "variableField": place])) }
      ch["parameterConsumptionMap"] = .some(l.isEmpty ? nil : try rewrite("VariableDataMap", map ?? Data([0]), ["entries": encoded(list: l)])) }
    try patch(i, ch)
  }
  /// Lets a layer follow a property, or nil to stop. It shows the property's value from then on.
  public func connect(_ n: Node, _ field: LinkField, _ id: GUID?) throws -> Step {
    guard linkFields(n).contains(where: { $0.field == field }), let h = mainHome(n), let m = n.ancestor("SYMBOL") else { throw Refusal(message: "This layer can't follow a property") }
    let d = try id.map { try def($0, h.index) }; if let d, Self.types[d.type] != field.kind { throw Refusal(message: "That property is of another kind") }
    return try recorded { _ = try step { s in
        var mine = d?.id; if let d, h !== m { mine = defs(m.index).first { $0.up == d.id }?.id; if mine == nil { let g = fresh(); mine = g; try relist(m.index, s) { $0.map(\.data) + [try rewrite("ComponentPropDef", Data([0]), ["id": encoded(guid: g), "parentPropDefId": encoded(guid: d.id)])] } } }
        note(n, s); try link(n.index, field.rawValue, mine); reload(n) }
      if let v = d?.initial { try show(v, n, field.rawValue) } }
  }
  /// Makes a new property out of what a layer shows now, and lets the layer follow it.
  public func makeProperty(_ n: Node, _ field: LinkField, name: String? = nil) throws -> (Step, GUID) {
    let title = n.p.name ?? "", words = name ?? (field == .visible ? "Show \(title)" : title.count > 40 ? "Text" : title); var id: GUID = 0
    let v: Value?; switch field { case .visible: v = .bool(n.p.visible != false); case .text: v = .text(n.p.text ?? ""); case .component: guard let c = component(of: n) else { throw Refusal(message: "This instance's main component isn't in the file") }; v = .component(c); case .slot: v = nil }
    let s = try recorded { let (_, g) = try addProperty(n, words.isEmpty ? "Property" : words, v, slot: field == .slot); id = g; _ = try connect(n, field, g) }; return (s, id)
  }

  // MARK: Keeping up
  /// A layer that follows a property was changed by hand: that is the property's value now, for the other variants too.
  func agree(_ s: Step) throws {
    guard s.records.count <= 64 else { return }; var todo: [(home: Node, id: GUID, value: Value, layer: Int)] = []
    for i in s.records.keys.sorted() where !isGone(i) {
      guard let was = s.records[i], was.bytes?.isEmpty != true, was.bytes != nil || i < doc.nodes.count, let p = try? load(i), let refs = p.refs, !refs.isEmpty, kind(i) != "SYMBOL" else { continue }
      let old = try fields("NodeChange", was.bytes ?? doc.message.subdata(in: doc.nodes[i])), new = try own(i)
      for r in refs {
        let changed: Bool, v: Value?; switch LinkField(rawValue: r.field) {
          case .visible: changed = (old["visible"] ?? Data([1])) != (new["visible"] ?? Data([1])); v = .bool(p.visible != false)
          case .text: let t = p.text ?? ""; changed = try old["textData"] != new["textData"] && old["textData"].flatMap { try fields("TextData", $0)["characters"] } != encoded(text: t); v = .text(t)
          case .component: let g = p.symbol; changed = try old["symbolData"].flatMap { try fields("SymbolData", $0)["symbolID"] } != g.map { encoded(guid: $0) }; v = g.flatMap { byGUID[$0] }.map(Value.component)
          default: changed = false; v = nil }
        guard changed, let v, let n = s.props.values.first(where: { $0.node.index == i && !$0.node.insideInstance })?.node, let m = n.ancestor("SYMBOL"), let h = mainHome(n), let d = allDefs(m.index).first(where: { $0.id == r.def }), d.initial != v || r.field == LinkField.text.rawValue else { continue }
        todo.append((h, h === m ? d.id : d.up ?? d.id, v, i)) } }
    guard !todo.isEmpty else { return }
    let was = recorder; recorder = s; defer { recorder = was }
    for t in todo { if allDefs(t.home.index).first(where: { $0.id == t.id })?.initial != t.value { try initial(t.home.index, t.id, t.value, s) }; try? spread(t.value, names(of: t.id, t.home.index), t.home, except: t.layer) }
  }
}
