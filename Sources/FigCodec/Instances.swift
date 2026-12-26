import Foundation
import CoreGraphics

/// Changing layers inside a component copy. Nothing in the component is touched: the outermost copy keeps a list of what differs,
/// each entry with the path to its layer, and a second list of what was worked out from it, such as letter outlines.
struct Change { var path: [GUID], data: Data }
struct Spot { let host: Node, path: [GUID], near: Node; var nearPath: [GUID] { Array(path.dropLast()) } }

func encoded(_ v: Int) -> Data { var w = Writer(); w.uint(v); return w.d }
func encoded(_ v: CGFloat...) -> Data { var w = Writer(); for x in v { w.float(x) }; return w.d }
func encoded(guid g: GUID) -> Data { var w = Writer(); w.uint(Int(g >> 32)); w.uint(Int(g & 0xffffffff)); return w.d }
func encoded(list v: [Data]) -> Data { var d = encoded(v.count); for x in v { d.append(x) }; return d }

extension Node {
  /// The copy on the page that this layer is part of, however deep.
  public var outer: Node? { var n = self; guard n.insideInstance else { return nil }; while n.insideInstance, let p = n.parent { n = p }; return n.insideInstance ? nil : n }
  /// The nearest component copy around this layer.
  public var nearest: Node? { var n = parent; while let k = n { if k.p.type == "INSTANCE" { return k }; n = k.parent }; return nil }
  var top: Node { var n = self; while let p = n.parent { n = p }; return n }
}

extension Scene {
  static let noStyle: GUID = 0xffffffff_ffffffff
  /// What a copy's record says about the copy itself. Everything else on it repeats the component.
  static let placed: Set<String> = ["guid", "phase", "parentIndex", "type", "name", "visible", "transform", "size", "symbolData", "derivedSymbolData", "derivedSymbolDataLayoutVersion", "componentPropAssignments", "componentPropRefs", "overrideKey",
    "parameterConsumptionMap", "propsAreBubbled", "stackChildPrimaryGrow", "stackChildAlignSelf", "stackPositioning", "horizontalConstraint", "verticalConstraint", "mask", "locked", "lockMode", "editInfo", "pluginData", "pluginRelaunchData", "annotations",
    "targetAspectRatio", "prototypeInteractions", "sortPosition", "gridRowAnchor", "gridColumnAnchor", "gridRowSpan", "gridColumnSpan", "gridChildHorizontalAlign", "gridChildVerticalAlign", "autoRename", "scrollBehavior"]
  /// What only a main component has.
  static let mainOnly: Set<String> = ["isSymbolPublishable", "sharedSymbolVersion", "sharedSymbolReference", "userFacingVersion", "variantPropSpecs", "componentPropDefs", "componentKey", "publishID", "publishFile", "publishedVersion", "sourceLibraryKey", "ancestorPathBeforeDeletion", "exportSettings",
    "isStateGroup", "stateGroupPropertyValueOrders", "symbolDescription", "symbolLinks", "description", "isPublishable", "componentOrStateGroupKey", "componentOrStateGroupVersion", "libraryMoveInfo", "libraryMoveHistory", "simplifyInstancePanels", "key", "handoffStatusMap", "sectionStatusInfo"]
  static let looks: Set<String> = ["fillPaints", "strokePaints", "styleIdForFill", "styleIdForStrokeFill", "opacity", "strokeWeight", "strokeJoin", "miterLimit", "borderStrokeWeightsIndependent", "borderTopWeight", "borderRightWeight", "borderBottomWeight", "borderLeftWeight", "cornerRadius", "rectangleCornerRadiiIndependent",
    "rectangleTopLeftCornerRadius", "rectangleTopRightCornerRadius", "rectangleBottomLeftCornerRadius", "rectangleBottomRightCornerRadius", "effects", "styleIdForEffect", "blendMode", "stackPrimarySizing", "stackCounterSizing", "dashPattern", "strokeAlign", "cornerSmoothing",
    "stackSpacing", "stackHorizontalPadding", "stackVerticalPadding", "stackPaddingRight", "stackPaddingBottom", "stackPrimaryAlignItems", "stackCounterAlignItems", "minSize", "maxSize",
    "stackPositioning", "mask", "maskType", "frameMaskDisabled", "targetAspectRatio", "proportionsConstrained", "annotations",
    "strokeCap", "strokeJoin", "miterLimit", "dynamicStrokeSettings", "strokeBrushGuid", "strokeSeed", "scatterStrokeSettings", "stretchStrokeSettings", "variableWidthPoints"]
  /// What a copy's record has from its component, or from what it changes, and never by itself.
  static let repeats: Set<String> = looks.union(kinds.reduce(into: Set<String>()) { $0.formUnion($1.1) }).union(linkLists).union(["fillGeometry", "strokeGeometry", "guidPath", "overrideLevel", "componentPropDefs", "variantPropSpecs", "isStateGroup", "stateGroupPropertyValueOrders"])
  /// Lists that a record leaves out when there is nothing in them.
  static let lists: Set<String> = ["fillPaints", "strokePaints", "effects", "dashPattern", "variableWidthPoints"]
  /// How a copy says that it doesn't have what its component has. Zero stands for the usual choice, for an empty message, and for a list with nothing in it.
  static let undone: Set<String> = ["stackPositioning", "mask", "targetAspectRatio", "proportionsConstrained", "strokeCap", "strokeJoin", "fillPaints", "strokePaints", "effects", "dashPattern", "variableWidthPoints"]

  func key(_ i: Int) throws -> GUID { try load(i).overrideKey ?? guid(of: i) }
  /// The component a copy shows now.
  public func component(of n: Node) -> Int? { n.p.type == "INSTANCE" ? (n.p.swapped ?? n.p.symbol).flatMap { byGUID[$0] } : nil }

  /// Where changes to a layer inside a copy are kept.
  func spot(_ n: Node) throws -> Spot {
    var path = [try key(n)], k = n, near: Node?
    while let p = k.parent {
      if p.p.type == "INSTANCE" {
        guard let s = component(of: p), heads[k.index].parent == guid(of: s) else { throw Refusal(message: "Layers put into a slot can't be changed here yet") }
        near = near ?? p
        if !p.insideInstance { return Spot(host: p, path: path, near: near!) }
        path.insert(try key(p), at: 0)
      } else if heads[k.index].parent != guid(of: p.index) { throw Refusal(message: "Layers put into a slot can't be changed here yet") }
      k = p
    }
    throw Refusal.instance
  }

  // MARK: The two lists
  func changes(_ list: Data?) throws -> [Change] {
    guard let list, let def = doc.schema.index["NodeChange"] else { return [] }; let plan = doc.schema.plan, at = doc.schema.defs[def].id("guidPath") ?? -1, inner = doc.schema.index["GUIDPath"], ids = inner.flatMap { doc.schema.defs[$0].id("guids") } ?? -1
    return try read(list) { r in let n = try r.varuint(); var out: [Change] = []; out.reserveCapacity(min(n, 4096))
      for _ in 0..<n { let s = r.pos; var path: [GUID]?
        while true { let id = try r.varuint(); if id == 0 { break }; guard id == at, path == nil, let inner else { try r.skip(plan, plan.op(def, id)); continue }
          path = []; while true { let k = try r.varuint(); if k == 0 { break }; if k == ids { path = try r.list { try $0.guid() } } else { try r.skip(plan, plan.op(inner, k)) } } }
        out.append(Change(path: path ?? [], data: Data(bytes: r.base + s, count: r.pos - s))) }
      return out }
  }
  func overrides(_ f: [String: Data]) throws -> [Change] { try memo(\.over, f["symbolData"]) ?? changes(f["symbolData"].flatMap { try fields("SymbolData", $0)["symbolOverrides"] }) }
  func derived(_ f: [String: Data]) throws -> [Change] { try memo(\.drawn, f["derivedSymbolData"]) ?? changes(f["derivedSymbolData"]) }
  func own(_ i: Int) throws -> [String: Data] { try Memo.of(self)?.own(i) ?? fields("NodeChange", doc.bytes(i)) }
  func with(_ data: Data?, _ list: [Change]) throws -> Data { try rewrite("SymbolData", data ?? Data([0]), ["symbolOverrides": encoded(list: list.map(\.data))]) }
  /// Rewrites the lists of one copy. Entries that `f` leaves alone keep their bytes.
  func relist(_ i: Int, _ f: (inout [Change], inout [Change]) throws -> Void) throws {
    let was = try own(i); var over = try overrides(was), drawn = try derived(was); let a = over.map(\.data), b = drawn.map(\.data)
    let ways = over.map(\.path); try f(&over, &drawn); var ch: [String: Data?] = [:]; let new = over.map(\.data)
    // Where a change was made, the lengths worked out before it don't hold any more.
    if new != a, !drawn.isEmpty { var was: [[GUID]: [Data]] = [:], now: [[GUID]: [Data]] = [:]; for (p, d) in zip(ways, a) { was[p, default: []].append(d) }; for e in over { now[e.path, default: []].append(e.data) }
      for k in drawn.indices where was[drawn[k].path] != now[drawn[k].path] { drawn[k].data = try withoutWorked(drawn[k].data, Self.worked) } }
    if new != a { ch["symbolData"] = try with(was["symbolData"], over) }
    if drawn.map(\.data) != b { ch["derivedSymbolData"] = .some(drawn.isEmpty ? nil : encoded(list: drawn.map(\.data))) }
    if !ch.isEmpty { try patch(i, ch) }
    Memo.of(self)?.wrote(ch["symbolData"] == nil ? nil : try fields("SymbolData", ch["symbolData"]!!)["symbolOverrides"].map { _ in (ch["symbolData"]!!, over) }, ch["derivedSymbolData"].flatMap { $0 }.map { ($0, drawn) })
  }
  /// Sets or removes fields for one path. A path can have a second entry that belongs to a nested copy; the same field there would win, so it goes.
  func set(_ list: inout [Change], _ path: [GUID], _ ch: [String: Data?]) throws {
    let at = list.indices.filter { list[$0].path == path }, main = try at.first { try fields("NodeChange", list[$0].data)["overrideLevel"] == nil }, ch = try ch.keys.contains(where: Self.maps.contains) ? lean(ch, main.map { try fields("NodeChange", list[$0].data) } ?? [:]) : ch, some = ch.filter { $0.value != nil }
    // Links go from a second entry in both lists, also where only the newer one is written.
    let gone = Set(ch.keys).union(ch.keys.contains(where: Self.maps.contains) ? Self.maps : [])
    for k in at { let has = Set(try parts("NodeChange", list[k].data).map(\.name)); if k == main { list[k].data = try rewrite("NodeChange", list[k].data, ch) } else if !has.isDisjoint(with: gone) { list[k].data = try rewrite("NodeChange", list[k].data, Dictionary(uniqueKeysWithValues: has.intersection(gone).map { ($0, nil as Data?) })) } }
    if main == nil, !some.isEmpty { list.append(Change(path: path, data: try rewrite("NodeChange", Data([0]), some.merging(["guidPath": try pathField(path)]) { $1 }))) }
    // An entry that says nothing any more goes too.
    for k in at.reversed() where try parts("NodeChange", list[k].data).allSatisfy({ ["guidPath", "overrideLevel"].contains($0.name) }) { list.remove(at: k) }
  }
  /// Lengths a design program works out for the layers of its copies, as large as they are drawn. They follow from the component and from what the copy changes,
  /// so they are neither read (`forgetLengths`) nor kept once one of the two is another. Sizes, places, letters and outlines aren't among them.
  static let worked: Set<String> = ["effects", "strokeWeight", "borderTopWeight", "borderRightWeight", "borderBottomWeight", "borderLeftWeight", "cornerRadius", "rectangleTopLeftCornerRadius", "rectangleTopRightCornerRadius", "rectangleBottomLeftCornerRadius", "rectangleBottomRightCornerRadius",
    "stackSpacing", "stackCounterSpacing", "stackHorizontalPadding", "stackVerticalPadding", "stackPaddingRight", "stackPaddingBottom", "fontSize", "lineHeight", "letterSpacing", "paragraphIndent", "paragraphSpacing", "listSpacing", "dashPattern", "minSize", "maxSize"]
  func withoutWorked(_ d: Data, _ l: Set<String>) throws -> Data { let has = try parts("NodeChange", d).map(\.name).filter(l.contains); return has.isEmpty ? d : try rewrite("NodeChange", d, Dictionary(uniqueKeysWithValues: has.map { ($0, nil as Data?) })) }
  func pathField(_ p: [GUID]) throws -> Data { try rewrite("GUIDPath", Data([0]), ["guids": encoded(list: p.map { encoded(guid: $0) })]) }
  func number(_ d: Data?) -> CGFloat? { d.flatMap { try? read($0) { try $0.float() } } }

  // MARK: What a layer has now, still encoded
  /// Without `drawn`, what was worked out for the layer is left out, which is quicker.
  func merged(_ n: Node, drawn: Bool = true) throws -> [String: Data] {
    var f = try own(n.index); guard n.insideInstance || n.p.type == "INSTANCE" else { return f }
    if let s = component(of: n) { f = try dressed(f, as: s) }
    guard n.insideInstance else { return f }
    // From the nearest copy out: the outermost has the last word. New paint takes the place of an old style.
    var path = [try key(n)], around: [(at: Node, path: [GUID], f: [String: Data])] = [], k = n.nearest, below = n
    // An instance in an instance that shows another variant says nothing about the layers of that one, see `Scope.exact`.
    while let c = k { around.append((c, c.insideInstance && c.p.stood != nil ? [try key(below.index)] + path.dropFirst() : path, try own(c.index))); path.insert(try key(c), at: 0); below = c; k = c.insideInstance ? c.nearest : nil }
    f = try both(f)
    for a in around { for e in try overrides(a.f) where e.path == a.path { var g = try both(fields("NodeChange", e.data)); for m in Self.maps { f[m] = try silenced(f[m], g, m) }; g.merge(try supplied(g, base: f)) { a, _ in a }
      if g["fillPaints"] != nil { f["styleIdForFill"] = nil }; if g["strokePaints"] != nil { f["styleIdForStrokeFill"] = nil }; for (k, v) in g where !["guidPath", "overrideLevel", "componentPropAssignments"].contains(k) { f[k] = Self.maps.contains(k) ? try inForce(f[k], v, bare: true) : k == "variableModeBySetMap" ? try modesInForce(f[k], v, bare: true) : v } } }
    if let d = linked(n, "TEXT_DATA"), let near = around.first, let t = try assigned(near.at, d).flatMap(words) { f["textData"] = t }
    if drawn { for a in around { for e in try derived(a.f) where e.path == a.path { for (k, v) in try fields("NodeChange", e.data) where k != "guidPath" && !Self.worked.contains(k) { f[k] = v } } } }
    if let v = n.p.visible { f["visible"] = Data([v ? 1 : 0]) }; if newerAlone { f[Self.maps[0]] = nil }
    return f
  }
  /// A copy's record with the look of component `s`, and then the copy's own changes to itself.
  func dressed(_ f: [String: Data], as s: Int, from: Int? = nil, new: Bool = false, follows: Bool = true) throws -> [String: Data] {
    var out = f.filter { Self.placed.contains($0.key) }
    // What it has beside its component's look stays too: export settings, the start of a flow, and whatever this program doesn't know.
    let its = try own(s), was = try from.map { try own($0) } ?? its; for (k, v) in f where !Self.placed.contains(k) && !Self.repeats.contains(k) && (Self.mainOnly.contains(k) || its[k] == nil && was[k] == nil) { out[k] = v }
    for (k, v) in its where !Self.placed.contains(k) && !Self.mainOnly.contains(k) { out[k] = v }
    if let a = number(f["size"]), let b = number(out["size"]), a != b { out["fillGeometry"] = nil; out["strokeGeometry"] = nil }
    let names = try selves(s); var ties: [String: Data] = [:]
    // New paint, also none at all, takes the place of the component's style, as in `merged` and when drawing.
    for e in try overrides(f) where names.contains(e.path) { var g = try fields("NodeChange", e.data); for (n, v) in g { ties[n] = v }; g.merge(try supplied(g, base: out)) { a, _ in a }; for m in Self.linkLists { g[m] = nil }
      for (p, st) in [("fillPaints", "styleIdForFill"), ("strokePaints", "styleIdForStrokeFill")] where g[p] != nil { out[st] = nil }
      for (k, v) in g where !["guidPath", "overrideLevel", "size", "name", "visible"].contains(k) { out[k] = v } }
    // Up to here in the component's measure. A scaled copy's record has the lengths it is drawn with.
    let k = try factor(f); if abs(k - 1) > 1e-6 { out = out.filter { Self.placed.contains($0.key) }.merging(try grow(out.filter { !Self.placed.contains($0.key) }, by: k, follows: follows)) { $1 } }
    try stand(&out, own(s), ties, f); guard !new else { return out }
    // The same exceptions as when drawing: values that follow a variable, and ones only the record has.
    func vars(_ d: Data?) -> [GUID]? { let l = try? items("Paint", d).map { d in try read(d) { try self.paint(&$0) }.colorVar }; guard let l, !l.isEmpty, !l.contains(nil) else { return nil }; return l.compactMap { $0 } }
    for k in ["fillPaints", "strokePaints"] { if let v = f[k], let a = vars(v), a == vars(out[k]) { out[k] = v } }
    let round = f.keys.filter { $0 == "cornerRadius" || $0.hasPrefix("rectangle") }
    if let r = f["rectangleCornerRadiiIndependent"], out["rectangleCornerRadiiIndependent"] == r || !out.keys.contains(where: { $0 == "cornerRadius" || $0.hasPrefix("rectangle") }) { for k in round where ties[k] == nil { out[k] = f[k] } }     // corners it says itself are those that are drawn
    for k in ["fillPaints", "strokePaints", "frameMaskDisabled"] where out[k] == nil { out[k] = f[k] }
    if doc.edits[s] == nil { for k in ["fillGeometry", "strokeGeometry"] { if let g = f[k] { out[k] = g } } }
    return out
  }
  /// A copy whose own changes hold the values it shows, for when the variables behind them are left behind.
  func steady(_ d: Data, _ h: Head) throws -> Data {
    guard typeNames[h.type] == "INSTANCE" else { return d }
    let f = try fields("NodeChange", d); guard let raw = f["symbolData"], let g = try fields("SymbolData", raw)["symbolID"].map({ try read($0) { try $0.guid() } }), let s = byGUID[g] else { return d }
    let names = try selves(s), look = try dressed(f, as: s); var list = try overrides(f), hit = false
    for i in list.indices where names.contains(list[i].path) { let e = try fields("NodeChange", list[i].data); var ch: [String: Data?] = [:]
      for k in ["fillPaints", "strokePaints"] where e[k] != nil && e[k] != look[k] && look[k] == f[k] { ch[k] = f[k] }
      if e["rectangleCornerRadiiIndependent"] != nil { for (k, v) in f where (k == "cornerRadius" || k.hasPrefix("rectangle")) && e[k] == nil { ch[k] = v } }
      if !ch.isEmpty { list[i].data = try rewrite("NodeChange", list[i].data, ch); hit = true } }
    return hit ? try rewrite("NodeChange", d, ["symbolData": with(raw, list)]) : d
  }
  /// The paths by which a copy speaks of itself.
  func selves(_ s: Int) throws -> [[GUID]] { [[guid(of: s)], [try key(s)], []] }
  func rawPaints(_ n: Node, _ list: PaintList) throws -> [Data] { try items("Paint", merged(n)[list.rawValue]) }
  func shownPaints(_ n: Node, _ list: PaintList) -> [Paint]? { (try? rawPaints(n, list))?.compactMap { try? read($0) { try self.paint(&$0) } } }

  // MARK: Writing
  /// The property that decides a field of this layer, if there is one.
  func linked(_ n: Node, _ field: String) -> GUID? { (try? load(n.index))?.refs?.first { $0.field == field }?.def }
  /// Writes fields of a layer wherever they belong.
  func put(_ n: Node, _ ch: [String: Data?]) throws {
    guard n.insideInstance else { return try patch(n.index, ch) }
    let s = try spot(n)
    if let v = ch["visible"], let v, let d = linked(n, "VISIBLE") { return try assign(s.near, d, .bool(v != Data([0]))) }
    var over = ch.filter { !["fillGeometry", "strokeGeometry"].contains($0.key) }; let f = try merged(n)
    // A layer that follows a style has to be told not to.
    for (p, st) in [("fillPaints", "styleIdForFill"), ("strokePaints", "styleIdForStrokeFill"), ("effects", "styleIdForEffect")] where ch[p] != nil { over[st] = .some(f[st] == nil ? nil : try rewrite("StyleId", Data([0]), ["guid": encoded(guid: Self.noStyle)])) }
    // In a scaled copy the numbers are kept as they are in the component.
    over = try written(over, for: n, in: s.host)
    try relist(s.host.index) { a, b in try set(&a, s.path, over); if ch["fillGeometry"] != nil { try set(&b, s.path, ["fillGeometry": nil as Data?, "strokeGeometry": nil as Data?]) } }
  }
  /// Changes to a copy itself are kept twice: on its record, and in an entry addressed to its component. Both have to say the same.
  func alsoOwn(_ i: Int, _ d: Data, _ ch: [String: Data?], _ known: [String: Data]? = nil, main: [String: Data]? = nil) throws -> Data {
    guard kind(i) == "INSTANCE", ch["symbolData"] == nil, ch.keys.contains(where: { !["derivedSymbolData", "transform", "parentIndex"].contains($0) }) else { return d }
    let f = try known ?? fields("NodeChange", d); guard let raw = f["symbolData"], let g = try fields("SymbolData", raw)["symbolID"].map({ try read($0) { try $0.guid() } }), let s = byGUID[g] else { return d }
    var list = try overrides(f); let names = try selves(s), mine = list.indices.filter { names.contains(list[$0].path) }, has = Set(try mine.flatMap { try parts("NodeChange", list[$0].data).map(\.name) })
    let main = try main ?? own(s), look = ch.filter { Self.looks.contains($0.key) && ($0.value != nil || has.contains($0.key) || main[$0.key] != nil) }
    var same = ch.filter { has.contains($0.key) && !Self.looks.contains($0.key) && !Self.linkLists.contains($0.key) }
    // Its name and its size stand there too once they are its own, or the component's next change would take them away.
    if let n = ch["name"], let n, same["name"] == nil, try ownName(n, s, main) { same["name"] = n }
    if let z = ch["size"], let z, same["size"] == nil, try saysSize(z, f, main, factor(f)) { same["size"] = z }
    if ch.keys.contains(where: Self.linkLists.contains) { let was = try mine.reduce(into: [String: Data]()) { o, k in for (n, v) in try fields("NodeChange", list[k].data) where Self.linkLists.contains(n) { o[n] = v } }, new = try says(ch, f, main, was, valued: has.union(same.filter { $0.value != nil }.keys))
      for (n, v) in new where v != was[n] { same[n] = v }; if let v = new[Self.maps[0]], try tiesSize(v, over: both(handed(main))[Self.maps[0]]), let z = f["size"] { same["size"] = z } }
    // What it doesn't have though the component does has to be said. (Written as one expression with `??` the missing value counts as one, and nothing is said.)
    for (k, v) in look { var w: Data? = v; if w == nil, main[k] != nil { w = Self.undone.contains(k) ? Data([0]) : k.hasPrefix("styleId") ? try nobody() : nil }; same[k] = .some(w) }
    guard !same.isEmpty else { return d }
    // The record says how large something is drawn, and the entry how large it is in the component.
    let k = try factor(f); if abs(k - 1) > 1e-6 { for (n, v) in try grow(same.compactMapValues { $0 }, by: 1 / k, size: true) { same[n] = v } }
    let path = try mine.first { try fields("NodeChange", list[$0].data)["overrideLevel"] == nil }.map { list[$0].path } ?? [key(s)]
    try set(&list, path, same)
    return try rewrite("NodeChange", d, ["symbolData": try with(raw, list)])
  }

  // MARK: Property values
  public enum Value: Equatable { case text(String), bool(Bool), component(Int) }
  /// The value a copy, or a copy around it, gives a property. Still encoded.
  func assigned(_ n: Node, _ def: GUID) throws -> Data? {
    func find(_ d: Data?) throws -> Data? { try items("ComponentPropAssignment", d).last { try fields("ComponentPropAssignment", $0)["defID"].map { try read($0) { try $0.guid() } } == def } }
    var out = try find(own(n.index)["componentPropAssignments"]), path: [GUID] = [], k: Node? = n
    while let c = k, c.insideInstance { path.insert(try key(c), at: 0); guard let up = c.nearest else { break }
      for e in try overrides(own(up.index)) where e.path == path { out = try find(fields("NodeChange", e.data)["componentPropAssignments"]) ?? out }; k = up }
    return out
  }
  func words(_ a: Data) throws -> Data? {
    let f = try fields("ComponentPropAssignment", a)
    if let v = try f["varValue"].flatMap({ try fields("VariableData", $0)["value"] }), let t = try fields("VariableAnyValue", v)["textDataValue"] { return t }
    return try f["value"].flatMap { try fields("ComponentPropValue", $0)["textValue"] }
  }
  private func code(_ type: String, _ name: String) -> Data { encoded(doc.schema.index[type].flatMap { doc.schema.defs[$0].id(name) } ?? 0) }
  /// One value, written both ways the format knows. `rich` is text that already has its styles.
  func assignment(_ def: GUID, _ v: Value, rich: Data? = nil) throws -> Data {
    let old: [String: Data?], new: [String: Data?], type: String
    switch v {
    case .bool(let b): let d = Data([b ? 1 : 0]); old = ["boolValue": d]; new = ["boolValue": d]; type = "BOOLEAN"
    case .text(let s): let d = try rich ?? plainWords(s); old = ["textValue": d]; new = ["textDataValue": d]; type = "TEXT_DATA"
    case .component(let i): let g = encoded(guid: guid(of: i)); old = ["guidValue": g]; new = ["symbolIdValue": try rewrite("SymbolId", Data([0]), ["guid": g])]; type = "SYMBOL_ID" }
    var ch: [String: Data?] = ["defID": encoded(guid: def), "value": try rewrite("ComponentPropValue", Data([0]), old)]
    if (try? fieldID("ComponentPropAssignment", "varValue")) != nil { ch["varValue"] = try rewrite("VariableData", Data([0]), ["value": try rewrite("VariableAnyValue", Data([0]), new), "dataType": code("VariableDataType", type), "resolvedDataType": code("VariableResolvedDataType", type)]) }
    return try rewrite("ComponentPropAssignment", Data([0]), ch)
  }
  func replacing(_ list: Data?, _ def: GUID, with a: Data?) throws -> Data? {
    var l = try items("ComponentPropAssignment", list); let at = try l.firstIndex { try fields("ComponentPropAssignment", $0)["defID"].map { try read($0) { try $0.guid() } } == def }
    if let at { if let a { l[at] = a } else { l.remove(at: at) } } else if let a { l.append(a) }
    return l.isEmpty ? nil : encoded(list: l)
  }
  /// Gives property `def` of copy `n` a value. nil takes the value away.
  func assign(_ n: Node, _ def: GUID, _ v: Value?, rich: Data? = nil) throws { try assign(n, def, raw: try v.map { try assignment(def, $0, rich: rich) }) }
  func assign(_ n: Node, _ def: GUID, raw a: Data?) throws {
    guard n.insideInstance else { return try patch(n.index, ["componentPropAssignments": try replacing(own(n.index)["componentPropAssignments"], def, with: a)]) }
    let s = try spot(n)
    try relist(s.host.index) { l, _ in
      var old: Data?; for e in l where e.path == s.path { if let x = try fields("NodeChange", e.data)["componentPropAssignments"] { old = encoded(list: try items("ComponentPropAssignment", old) + items("ComponentPropAssignment", x)) } }
      try set(&l, s.path, ["componentPropAssignments": try replacing(old, def, with: a)]) }
  }

  /// Why a layer inside a copy can't be changed, or nil.
  public func closed(_ n: Node, text: Bool = true) -> String? {
    do { if text { try typable(n) }; guard n.insideInstance else { return nil }; if !canTake([n]) { _ = try spot(n) }; return nil } catch { return (error as? Refusal)?.message ?? "This can't be changed" }
  }
  /// One edit without asking whether the frame around the layer allows it. Copies of a component still follow.
  public func direct(_ n: Node, _ e: Edit) throws -> Step { n.insideInstance ? try change([(n, [e])]) : try step { s in note(n, s); _ = try edit(n, e) } }
}
