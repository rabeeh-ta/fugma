import Foundation
import CoreGraphics
import CryptoKit

/// Sets of variants. A set is a frame around components. What a variant is, is in its name: "Size=Small, State=Hover".
/// The set repeats it as a list of properties with their values, and each variant once more as ids. All three are written together here.
extension Scene {
  struct Grid { var axes: [(name: String, values: [String])], variants: [(index: Int, values: [String])]
    var doubled: Bool { Set(variants.map(\.values)).count != variants.count } }
  /// Variant properties are known by a number worked out from their name, the same in every file.
  static func variantID(_ name: String) -> GUID {
    let h = Array(Insecure.SHA1.hash(data: Data(name.utf8))); func word(_ i: Int) -> UInt64 { (0..<4).reduce(0) { $0 | UInt64(h[i + $1]) << UInt64(8 * $1) } }
    return (word(4) | 0x8000_0000) << 32 | (word(0) & ~1) }
  /// Commas and equals signs separate things in a variant's name, so they can't be part of one.
  static func plainName(_ s: String) -> String { s.map { ",=\0".contains($0) || $0.isNewline ? " " : String($0) }.joined().split(separator: " ").joined(separator: " ") }

  func grid(_ set: Int) throws -> Grid {
    let l = inside(set).filter { kind($0) == "SYMBOL" }, named = l.map { Self.variant(title($0)) }, f = try fields(set, ["componentPropDefs", "stateGroupPropertyValueOrders"]); var order: [String] = [], told: [String: [String]] = [:]
    for d in (f["componentPropDefs"] as? [[String: Any]] ?? []).filter({ $0["type"] as? String == "VARIANT" }).sorted(by: { ($0["sortPosition"] as? String ?? "").utf8.lexicographicallyPrecedes(($1["sortPosition"] as? String ?? "").utf8) }) { if let n = d["name"] as? String, !order.contains(n) { order.append(n) } }
    for d in f["stateGroupPropertyValueOrders"] as? [[String: Any]] ?? [] { if let p = d["property"] as? String { told[p] = d["values"] as? [String]; if !order.contains(p) { order.append(p) } } }
    let used = Set(named.flatMap { $0.map(\.0) }); for v in named { for p in v where !order.contains(p.0) { order.append(p.0) } }
    order = order.filter { used.contains($0) }; let rows = named.map { v in order.map { a in v.first { $0.0 == a }?.1 ?? "" } }
    return Grid(axes: order.enumerated().map { k, a in var v: [String] = []; for r in rows where !v.contains(r[k]) { v.append(r[k]) }; let first = (told[a] ?? []).filter { v.contains($0) }; return (a, first + v.filter { !first.contains($0) }) }, variants: Array(zip(l, rows)).map { ($0, $1) })
  }
  /// Writes a set and its variants so that they say what `g` says. `renamed` maps new property names to old ones.
  func write(_ g: Grid, _ set: Node, _ s: Step, renamed: [String: String] = [:]) throws {
    note(set, s); let ids = g.axes.map { Self.variantID($0.name) }, nodes = Dictionary(set.children.map { ($0.index, $0) }, uniquingKeysWith: { a, _ in a })
    for v in g.variants {
      let name = zip(g.axes, v.values).map { "\($0.name)=\($1)" }.joined(separator: ", "), specs = encoded(list: try zip(ids, v.values).map { try rewrite("VariantPropSpec", Data([0]), ["propDefId": encoded(guid: $0), "value": encoded(text: $1)]) })
      if title(v.index) == name, try own(v.index)["variantPropSpecs"] == specs { continue }
      if let n = nodes[v.index] { note(n, s) } else { note(v.index, s) }; try patch(v.index, ["name": encoded(text: name), "variantPropSpecs": specs]); if let n = nodes[v.index] { n.p.name = name; n.dirty() } }
    var plain: [Data] = [], old: [String: Data] = [:]
    for d in try items("ComponentPropDef", own(set.index)["componentPropDefs"]) { let f = try fields("ComponentPropDef", d); if f["type"] == enumeration("ComponentPropType", "VARIANT") { if let n = try f["name"].map({ try read($0) { try $0.string() } }) { old[n] = d } } else { plain.append(d) } }
    let keys = g.axes.indices.map { Self.mark($0) }, value = try rewrite("VariableData", Data([0]), ["value": try rewrite("VariableAnyValue", Data([0]), ["textValue": encoded(text: "")]), "dataType": enumeration("VariableDataType", "STRING"), "resolvedDataType": enumeration("VariableResolvedDataType", "STRING")])
    let axes = try g.axes.indices.map { k -> Data in let n = g.axes[k].name
      if let d = old[renamed[n] ?? n] { return try rewrite("ComponentPropDef", d, ["id": encoded(guid: ids[k]), "name": encoded(text: n), "sortPosition": encoded(text: keys[k])]) }
      return try rewrite("ComponentPropDef", Data([0]), ["id": encoded(guid: ids[k]), "name": encoded(text: n), "initialValue": Data([0]), "sortPosition": encoded(text: keys[k]), "type": enumeration("ComponentPropType", "VARIANT"), "preferredValues": Data([0]), "varValue": value].filter { knows("ComponentPropDef", $0.key) }) }
    let orders = try g.axes.sorted { $0.name < $1.name }.map { a in try rewrite("StateGroupPropertyValueOrder", Data([0]), ["property": encoded(text: a.name), "values": encoded(list: a.values.map { encoded(text: $0) })]) }
    try patch(set.index, ["componentPropDefs": encoded(list: plain + axes), "stateGroupPropertyValueOrders": encoded(list: orders)])
  }
  /// Position keys for a short list: ", #, $ and so on.
  static func mark(_ k: Int) -> String { k < 80 ? String(UnicodeScalar(UInt8(34 + k))) : "~" + mark(k - 80) }
  private func among(_ n: Node) throws -> Node {
    if isVariantSet(n) { return n }; if n.p.type == "SYMBOL", let p = n.parent, isVariantSet(p) { return p }
    throw Refusal(message: "Select a set of variants first") }

  // MARK: Making

  /// Puts components together in one set.
  public func combine(_ nodes: [Node]) throws -> (Step, Node) {
    let l = tops(nodes); guard l.count > 1 else { throw Refusal(message: "Select two or more components to combine") }; return try gather(l) }
  func gather(_ l: [Node]) throws -> (Step, Node) {
    for n in l { guard n.p.type == "SYMBOL", !n.insideInstance else { throw Refusal(message: "Only components can be combined. Make these into components first") }
      if let p = n.parent, isVariantSet(p) { throw Refusal(message: "These are variants of a set already") }; if let o = obstacle(n) { throw o } }
    guard let front = l.last, let p = front.parent else { throw Refusal.instance }; if let o = obstacle(into: p) { throw o }
    var made: Node!; let pad: CGFloat = 16
    let s = try recorded { _ = try step { s in try fitted(p, s) {
      let (name, axes, rows) = named(l.map { title($0.index) }), down = p.toPage.inverted(), r = l.reduce(CGRect.null) { $0.union(CGRect(origin: .zero, size: $1.p.size ?? .zero).applying($1.toPage.concatenating(down))) }.insetBy(dx: -pad, dy: -pad)
      guard r.width.isFinite, r.height.isFinite, r.minX.isFinite, r.minY.isFinite else { throw Refusal(message: "These components have no size, so they can't be combined") }
      let id = fresh(), home = holder(p), all = kids[home] ?? [], key = orders(all, (all.firstIndex(of: front.index) ?? all.count - 1) + 1, 1)[0], type = try typeID("FRAME"), one = encoded(1.0 as CGFloat), five = encoded(5.0 as CGFloat), version = encoded(text: Self.name(fresh()))
      let line = try rewrite("Paint", Data([0]), ["type": Data([0]), "color": encoded(0.541176, 0.219608, 0.960784, 1), "opacity": one, "visible": Data([1]), "blendMode": Data([1])])
      // The same fields a set has in files made elsewhere.
      let b = try rewrite("NodeChange", Data([0]), (["guid": encoded(guid: id), "phase": Data([0]), "parentIndex": parentField(home, key), "type": encoded(type), "name": encoded(text: name), "isPublishable": Data([1]), "version": version, "userFacingVersion": version, "isStateGroup": Data([1]), "visible": Data([1]), "opacity": one,
        "size": encoded(r.width, r.height), "transform": matrix(.init(translationX: r.minX, y: r.minY)), "dashPattern": encoded(list: [encoded(10.0 as CGFloat), encoded(5.0 as CGFloat)]), "cornerRadius": five, "rectangleTopLeftCornerRadius": five, "rectangleTopRightCornerRadius": five, "rectangleBottomLeftCornerRadius": five, "rectangleBottomRightCornerRadius": five,
        "strokeWeight": one, "strokeAlign": Data([1]), "strokeJoin": Data([0]), "strokePaints": encoded(list: [line]), "frameMaskDisabled": Data([0])] as [String: Data?]).filter { knows("NodeChange", $0.key) })
      made = try include([insert(b, Head(guid: id, parent: home, order: key, type: type, name: name), s)], in: p, s)[0]
      note(list: made, s); try put(l, in: made, at: 0, s); try share(l, made, s)
      try write(Grid(axes: axes.enumerated().map { k, a in (a, rows.reduce(into: []) { if !$0.contains($1[k]) { $0.append($1[k]) } }) }, variants: Array(zip(l.map(\.index), rows)).map { ($0, $1) }), made, s); reload(made) } } }
    return (s, made)
  }
  /// What a new set and its properties are called, from the names of the components: ones that say "Size=Small" already, ones with parts, and any others.
  func named(_ l: [String]) -> (set: String, axes: [String], rows: [[String]]) {
    let pairs = l.map(Self.variant); var set = "", axes: [String] = [], rows: [[String]] = []
    if let k = pairs.first?.map(\.0), !k.isEmpty, pairs.allSatisfy({ Set($0.map(\.0)) == Set(k) }) { set = freeComponentName(); axes = k; rows = pairs.map { p in k.map { a in p.first { $0.0 == a }!.1 } } }
    else {
      let parts = l.map { $0.split(separator: "/").map { Self.plainName(String($0)) }.filter { !$0.isEmpty } }; var same = 0
      while let first = parts.first, first.count > same + 1, parts.allSatisfy({ $0.count > same + 1 && $0[same] == first[same] }) { same += 1 }
      if same > 0 { set = parts[0][..<same].joined(separator: "/"); let n = parts.map { $0.count - same }.max()!; axes = (1...n).map { $0 == 1 && l.count > 1 ? "Variant" : "Property \($0)" }; rows = parts.map { p in (0..<n).map { same + $0 < p.count ? p[same + $0] : "Default" } } }
      else { set = l.first ?? ""; axes = ["Property 1"]; let alike = Set(l).count == 1; rows = l.enumerated().map { i, s in [alike || Self.plainName(s).isEmpty ? (i == 0 ? "Default" : "Variant\(i + 1)") : Self.plainName(s)] } } }
    // No two variants may be the same.
    var seen = Set<[String]>(); for i in rows.indices { let last = rows[i].count - 1, was = rows[i][last]; var n = 2; while !seen.insert(rows[i]).inserted { rows[i][last] = "\(was) \(n)"; n += 1 } }
    return (set, axes, rows)
  }
  /// Properties of single components become properties of the set. Ones with the same name and kind become one. Layers and copies keep the ids they know.
  private func share(_ l: [Node], _ set: Node, _ s: Step) throws {
    var all: [(name: Data, type: Data, id: GUID, data: Data)] = []
    for n in l { let mine = try items("ComponentPropDef", own(n.index)["componentPropDefs"]); guard !mine.isEmpty else { continue }; var left: [Data] = [], taken = Set<GUID>()
      for d in mine { let f = try fields("ComponentPropDef", d); guard let id = f["id"], let name = f["name"], let type = f["type"] else { left.append(d); continue }
        let k: Int; if let q = all.firstIndex(where: { $0.name == name && $0.type == type && !taken.contains($0.id) }) { k = q } else { let g = fresh(); k = all.count; all.append((name, type, g, try rewrite("ComponentPropDef", d, ["id": encoded(guid: g), "sortPosition": encoded(text: Self.mark(k))]))) }
        taken.insert(all[k].id); left.append(try rewrite("ComponentPropDef", Data([0]), ["id": id, "parentPropDefId": encoded(guid: all[k].id)])) }
      note(n, s); try patch(n.index, ["componentPropDefs": encoded(list: left)]) }
    // Every variant has every property, whether or not a layer of it uses it.
    for n in l { var d = try items("ComponentPropDef", own(n.index)["componentPropDefs"]); let has = Set(try d.compactMap { try fields("ComponentPropDef", $0)["parentPropDefId"] }), more = try all.filter { !has.contains(encoded(guid: $0.id)) }.map { try rewrite("ComponentPropDef", Data([0]), ["id": encoded(guid: fresh()), "parentPropDefId": encoded(guid: $0.id)]) }
      if !more.isEmpty { d += more; try patch(n.index, ["componentPropDefs": encoded(list: d)]) } }
    if !all.isEmpty { try patch(set.index, ["componentPropDefs": encoded(list: all.map(\.data))]) }
  }

  /// Adds a variant like this one, or like the last of a set. A single component becomes a set first.
  /// `by` says how far from it, in the set. Without it the variant goes below, and the set grows around it.
  public func addVariant(_ n: Node, by d: CGPoint? = nil) throws -> (Step, Node) {
    if n.insideInstance { throw Refusal.instance }; var made: Node!
    let s = try recorded {
      var from = n, set: Node
      if isVariantSet(n) { set = n; guard let last = n.children.last(where: { $0.p.type == "SYMBOL" }) else { throw Refusal(message: "This set has no variants") }; from = last }
      else if n.p.type == "SYMBOL" { if let p = n.parent, isVariantSet(p) { set = p } else { set = try gather([n]).1; from = set.children.first { $0.index == n.index } ?? n } }
      else { throw Refusal(message: "Select a component first") }
      _ = try step { s in let around: (() throws -> Void) throws -> Void = { f in if let p = set.parent { try self.fitted(p, s, f) } else { try f() } }
        try around { try fitted(set, s) {
          var g = try grid(set.index); guard let row = g.variants.first(where: { $0.index == from.index })?.values, !g.axes.isEmpty else { throw Refusal(message: "This set has no properties") }
          let gap: CGFloat = 16, z = from.p.size ?? .zero, t = from.p.transform ?? .identity, here = CGRect(origin: .zero, size: z).applying(t), others = set.children.compactMap { k in k.p.size.map { CGRect(origin: .zero, size: $0).applying(k.p.transform ?? .identity) } }
          var y = here.maxY + gap; if others.contains(where: { $0.intersects(here.offsetBy(dx: 0, dy: y - here.minY)) }) { y = (others.map(\.maxY).max() ?? here.maxY) + gap }
          made = try clone([from.index], into: set, newOrders(in: set, above: from, 1), s) { $0.concatenating(.init(translationX: d?.x ?? 0, y: d?.y ?? y - here.minY)) }[0]
          var new = row, k = g.variants.count + 1; repeat { new[0] = "Variant\(k)"; k += 1 } while g.axes[0].values.contains(new[0])
          g.axes[0].values.append(new[0]); g.variants.append((made.index, new)); try write(g, set, s)
          let box = here.offsetBy(dx: 0, dy: y - here.minY), size = set.p.size ?? .zero, need = CGSize(width: max(size.width, box.maxX + gap), height: max(size.height, box.maxY + gap)); if d == nil, !set.arranges, need != size { try setSize(set, need, s) } } } } }
    return (s, made)
  }

  // MARK: Changing

  func rework(_ n: Node, _ f: (inout Grid) throws -> [String: String]) throws -> Step {
    let set = try among(n); return try step { s in var g = try grid(set.index); let had = g.doubled, r = try f(&g); if g.doubled, !had { throw Refusal(message: "Two variants would be the same") }; try write(g, set, s, renamed: r) } }
  private func named(_ s: String, _ what: String) throws -> String { let n = Self.plainName(s); guard !n.isEmpty else { throw Refusal(message: "\(what) needs a name") }; return n }
  /// The properties of a set, or of the set around a variant, and the values this variant has.
  public func variantGrid(_ n: Node) -> [VariantAxis] { guard let set = try? among(n), let g = try? grid(set.index) else { return [] }; let row = g.variants.first { $0.index == n.index }?.values; return g.axes.indices.map { VariantAxis(name: g.axes[$0].name, values: g.axes[$0].values, now: row?[$0] ?? "") } }
  public func renameAxis(_ n: Node, _ old: String, to: String) throws -> Step {
    let new = try named(to, "A property"); return try rework(n) { g in guard new != old, let k = g.axes.firstIndex(where: { $0.name == old }) else { return [:] }; guard try !names(among(n).index).contains(new) else { throw Refusal(message: "There is a property called “\(new)” already") }; g.axes[k].name = new; return [new: old] } }
  public func renameValue(_ n: Node, _ axis: String, _ old: String, to: String) throws -> Step {
    let new = try named(to, "A value"); return try rework(n) { g in guard let k = g.axes.firstIndex(where: { $0.name == axis }), new != old else { return [:] }
      if g.axes[k].values.contains(new) { throw Refusal(message: "\(axis) has a value called “\(new)” already") }
      g.axes[k].values = g.axes[k].values.map { $0 == old ? new : $0 }; for i in g.variants.indices where g.variants[i].values[k] == old { g.variants[i].values[k] = new }; return [:] } }
  /// Gives one variant another value. A value nobody had is added to the list.
  public func setValue(_ n: Node, _ axis: String, _ value: String) throws -> Step {
    let v = try named(value, "A value"); return try rework(n) { g in try self.give(&g, n.index, axis, v); return [:] } }
  private func give(_ g: inout Grid, _ i: Int, _ axis: String, _ v: String) throws {
    guard let k = g.axes.firstIndex(where: { $0.name == axis }), let r = g.variants.firstIndex(where: { $0.index == i }) else { throw Refusal(message: "This set has no property called “\(axis)”") }
    g.variants[r].values[k] = v; if !g.axes[k].values.contains(v) { g.axes[k].values.append(v) }; g.axes[k].values.removeAll { x in !g.variants.contains { $0.values[k] == x } } }
  public func addAxis(_ n: Node, _ name: String? = nil) throws -> Step {
    // The first one turns a single component into a set.
    if n.p.type == "SYMBOL", n.parent.map(isVariantSet) != true { return try gather([n]).0 }
    let used = try names(among(n).index); var free = name ?? ""; if name == nil { var k = 1; repeat { free = "Property \(k)"; k += 1 } while used.contains(free) }; let new = try named(free, "A property")
    if used.contains(new) { throw Refusal(message: "There is a property called “\(new)” already") }
    return try rework(n) { g in g.axes.append((new, ["Default"])); for i in g.variants.indices { g.variants[i].values.append("Default") }; return [:] } }
  public func removeAxis(_ n: Node, _ axis: String) throws -> Step {
    // "If your component set only contains one variant property, deleting the property will delete the entire component set": https://help.figma.com/hc/en-us/articles/5579474826519
    let set = try among(n); if try grid(set.index).axes.map(\.name) == [axis] { return try delete([set]) }
    return try rework(n) { g in guard let k = g.axes.firstIndex(where: { $0.name == axis }) else { return [:] }
      g.axes.remove(at: k); for i in g.variants.indices { g.variants[i].values.remove(at: k) }; if g.doubled { throw Refusal(message: "Without \(axis) two variants would be the same") }; return [:] } }
  private func names(_ i: Int) throws -> Set<String> { Set(defs(i).filter { !$0.gone }.map(\.name)).union(try grid(i).axes.map(\.name)) }
  /// A new name typed for a variant sets its values. nil when the layer isn't one, so that it is renamed like any other.
  public func renameVariant(_ n: Node, _ name: String) throws -> Step? {
    guard n.p.type == "SYMBOL", !n.insideInstance, let p = n.parent, isVariantSet(p) else { return nil }
    let l = Self.variant(name); guard !l.isEmpty else { throw Refusal(message: "Write a variant's name like Size=Small, State=Hover") }
    return try rework(n) { g in for (a, v) in l { try self.give(&g, n.index, a, self.named(v, "A value")) }; return [:] }
  }
  /// After variants were deleted: the set forgets values nobody has. An empty set goes too.
  func thinned(_ set: Node, _ s: Step) throws { let g = try grid(set.index); if g.variants.isEmpty { if set.children.isEmpty, set.parent != nil { try drop([set], s) } } else { try write(g, set, s) } }
}
