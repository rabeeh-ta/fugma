import Foundation
import CoreGraphics

/// What the person can set on a component copy: its properties, its variant, which component it shows, and what to take back.
public struct ComponentProperty { public enum Kind { case text, bool, component, slot }
  public let id: GUID, name: String, kind: Kind, value: Scene.Value?, changed: Bool }
public struct VariantAxis { public let name: String, values: [String], now: String }
/// One thing that differs from the component.
public struct Difference { public let layer: String, what: String; let path: [GUID], fields: Set<String>, def: GUID?; /// It is what a property is set to.
  public var isProperty: Bool { def != nil } }
public enum MainPlace: Equatable { case page(Int), library, deleted }

extension Scene {
  // MARK: Reading
  /// The name people know a component by: the set's name for a variant.
  public func componentName(_ i: Int) -> String { if let p = parent(i), kind(p) == "FRAME", (try? isSet(p)) == true { return title(p) }; return title(i) }
  func setOf(_ i: Int) -> Int? { parent(i).flatMap { kind($0) == "FRAME" && (try? isSet($0)) == true ? $0 : nil } }
  /// "Size=Small, State=Hover" as pairs.
  static func variant(_ name: String) -> [(String, String)] { name.split(separator: ",").compactMap { let p = $0.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }; return p.count == 2 ? (p[0], p[1]) : nil } }
  public func variantAxes(_ n: Node) -> [VariantAxis] {
    guard let i = component(of: n), let set = setOf(i) else { return [] }
    let now = Self.variant(title(i)), all = inside(set).filter { kind($0) == "SYMBOL" }.map { Self.variant(title($0)) }; var told: [String: [String]] = [:]
    for d in (try? fields(set, ["stateGroupPropertyValueOrders"]))?["stateGroupPropertyValueOrders"] as? [[String: Any]] ?? [] { if let p = d["property"] as? String { told[p] = d["values"] as? [String] } }
    return now.map { k, v in var used: [String] = []; for a in all { if let x = a.first(where: { $0.0 == k })?.1, !used.contains(x) { used.append(x) } }
      let first = (told[k] ?? []).filter { used.contains($0) }; return VariantAxis(name: k, values: first + used.filter { !first.contains($0) }, now: v) }
  }
  /// The variant that has this value and is otherwise closest to the one shown.
  public func variant(_ n: Node, _ axis: String, _ value: String) -> Int? {
    guard let i = component(of: n), let set = setOf(i) else { return nil }; let now = Self.variant(title(i))
    let fit = inside(set).filter { kind($0) == "SYMBOL" }.compactMap { k -> (Int, Int)? in let v = Self.variant(title(k)); guard v.contains(where: { $0 == (axis, value) }) else { return nil }
      return (k, now.filter { a in a.0 != axis && v.contains { $0 == a } }.count) }
    let best = fit.map(\.1).max(); return fit.first { $0.1 == best }?.0
  }
  struct Def { var id: GUID, up: GUID?, name: String, type: String, order: String, initial: Value?, gone: Bool }
  func defs(_ i: Int) -> [Def] {
    ((try? fields(i, ["componentPropDefs"]))?["componentPropDefs"] as? [[String: Any]] ?? []).compactMap { d in
      guard let id = (d["id"] as? String).flatMap(Self.guid) else { return nil }
      let a = d["initialValue"] as? [String: Any] ?? [:], b = (d["varValue"] as? [String: Any])?["value"] as? [String: Any] ?? [:]
      let text = (b["textDataValue"] as? [String: Any])?["characters"] as? String ?? (a["textValue"] as? [String: Any])?["characters"] as? String
      let g = (((b["symbolIdValue"] as? [String: Any])?["guid"] ?? a["guidValue"]) as? String).flatMap(Self.guid).flatMap { byGUID[$0] }
      let v: Value? = text.map(Value.text) ?? ((b["boolValue"] ?? a["boolValue"]) as? Bool).map(Value.bool) ?? g.map(Value.component)
      return Def(id: id, up: (d["parentPropDefId"] as? String).flatMap(Self.guid), name: d["name"] as? String ?? "", type: d["type"] as? String ?? "", order: d["sortPosition"] as? String ?? "", initial: v, gone: d["isDeleted"] as? Bool ?? false) }
  }
  /// Properties of component `i`, with what a variant takes from its set.
  func allDefs(_ i: Int) -> [Def] {
    let above = setOf(i).map(defs) ?? []
    return defs(i).map { d in guard let u = above.first(where: { $0.id == d.up }) else { return d }; var o = d; o.name = u.name; o.type = u.type; o.order = u.order; o.initial = d.initial ?? u.initial; o.gone = d.gone || u.gone; return o }.filter { !$0.gone }.sorted { $0.order.utf8.lexicographicallyPrecedes($1.order.utf8) }
  }
  public func properties(_ n: Node) -> [ComponentProperty] {
    guard let i = component(of: n) else { return [] }
    return allDefs(i).compactMap { d in
      guard let k: ComponentProperty.Kind = ["TEXT": .text, "BOOL": .bool, "INSTANCE_SWAP": .component, "SLOT": .slot][d.type] else { return nil }
      let a = n.p.assigns?[d.id], v: Value? = k == .text ? a?.text.map(Value.text) : k == .bool ? a?.bool.map(Value.bool) : a?.guid.flatMap { byGUID[$0] }.map(Value.component)
      // Words typed straight into the copy win over the property, so the property tells what is really there.
      let now = k == .text ? words(in: n, of: d.id).map(Value.text) ?? v : v
      return ComponentProperty(id: d.id, name: d.name, kind: k, value: now ?? d.initial, changed: now != nil && now != d.initial) }
  }
  /// What the first layer that follows text property `id` says in copy `n`. Copies inside it have their own.
  private func words(in n: Node, of id: GUID) -> String? {
    for c in n.children {
      if c.p.type == "TEXT", c.p.refs?.contains(where: { $0.def == id && $0.field == "TEXT_DATA" }) == true { return c.p.text }
      if c.p.type != "INSTANCE", let t = words(in: c, of: id) { return t }
    }
    return nil
  }
  public func mainPlace(_ i: Int) -> MainPlace {
    if climb(i) != nil { return .page(i) }
    var k: Int? = i; while let c = k { if let f = try? fields(c, ["ancestorPathBeforeDeletion"]), f["ancestorPathBeforeDeletion"] != nil { return .deleted }; k = parent(c) }; return .library
  }
  static let kinds: [(String, Set<String>)] = [("Text", ["textData"]), ("Name", ["name"]),
    ("Text style", Set(textFields).union(ownWords).union(["textTracking", "styleIdForText", "textAlignHorizontal", "textAlignVertical", "textAutoResize", "textTruncation", "maxLines"])),
    ("Fill", ["fillPaints", "styleIdForFill"]), ("Stroke", ["strokePaints", "styleIdForStrokeFill", "strokeWeight", "strokeAlign", "strokeCap", "strokeJoin", "miterLimit", "dynamicStrokeSettings", "strokeBrushGuid", "strokeSeed", "scatterStrokeSettings", "stretchStrokeSettings", "variableWidthPoints", "dashPattern", "borderStrokeWeightsIndependent", "borderTopWeight", "borderRightWeight", "borderBottomWeight", "borderLeftWeight"]),
    ("Corners", ["cornerRadius", "rectangleCornerRadiiIndependent", "rectangleTopLeftCornerRadius", "rectangleTopRightCornerRadius", "rectangleBottomLeftCornerRadius", "rectangleBottomRightCornerRadius", "cornerSmoothing"]),
    ("Effects", ["effects", "styleIdForEffect"]), ("Opacity", ["opacity"]), ("Visibility", ["visible"]), ("Blend", ["blendMode"]), ("Component", ["overriddenSymbolID"]),
    ("Spacing", ["stackSpacing", "stackHorizontalPadding", "stackVerticalPadding", "stackPaddingRight", "stackPaddingBottom", "stackMode", "stackPrimaryAlignItems", "stackCounterAlignItems"]),
    ("Size", ["size", "stackPrimarySizing", "stackCounterSizing", "stackChildPrimaryGrow", "stackChildAlignSelf"]),
    // "Figma only lists properties that have changes applied": https://help.figma.com/hc/en-us/articles/360039150733. These can be changed on an instance as well.
    ("Limits", ["minSize", "maxSize"]), ("Clip content", ["frameMaskDisabled"]), ("Layout guides", ["layoutGrids", "styleIdForGrid"]), ("Mask", ["mask", "maskType", "maskIsOutline"]), ("Mode", ["variableModeBySetMap"])]
  /// Everything on this layer that differs from the component, or for a copy, everything on it and inside it.
  public func differences(_ n: Node) -> [Difference] { (try? found(n)) ?? [] }
  private func home(_ n: Node) throws -> (host: Node, path: [GUID]) { if n.insideInstance { let s = try spot(n); return (s.host, s.path) }; return (n, []) }
  private func found(_ n: Node) throws -> [Difference] {
    guard n.insideInstance || n.p.type == "INSTANCE" else { return [] }
    let (host, base) = try home(n), f = try own(host.index), over = try overrides(f), copy = n.p.type == "INSTANCE"; guard let main = component(of: n) ?? component(of: host) else { return [] }
    let selfPaths = n.insideInstance ? [] : try selves(main); var out: [Difference] = [], keys: [Int: [GUID: Int]] = [:]
    func named(_ rel: ArraySlice<GUID>, _ whole: [GUID]) throws -> String? {
      var s = main, name: String?, at = base
      for (k, step) in rel.enumerated() {
        if keys[s] == nil { keys[s] = Dictionary(try family(s).dropFirst().map { (try key($0), $0) }, uniquingKeysWith: { a, _ in a }) }
        guard let i = keys[s]![step] else { return nil }; at.append(step); name = title(i); guard k < rel.count - 1 else { break }
        let p = try load(i); var g = p.swapped ?? p.symbol; for e in over where e.path == at { g = try fields("NodeChange", e.data)["overriddenSymbolID"].map { try read($0) { try $0.guid() } } ?? g }
        guard let next = g.flatMap({ byGUID[$0] }) else { return nil }; s = next }
      return name
    }
    func props(_ d: Data?, _ path: [GUID], _ layer: String, _ n: Node?) throws { for a in try items("ComponentPropAssignment", d) { guard let g = try fields("ComponentPropAssignment", a)["defID"].map({ try read($0) { try $0.guid() } }) else { continue }
      if let n { guard let q = properties(n).first(where: { $0.id == g }), q.changed else { continue }; out.append(Difference(layer: layer, what: q.name, path: path, fields: [], def: g)) } else { out.append(Difference(layer: layer, what: "Property", path: path, fields: [], def: g)) } } }
    if copy, !n.insideInstance { try props(f["componentPropAssignments"], [], n.p.name ?? "", n) }
    for e in over {
      let mine = selfPaths.contains(e.path), here = e.path == base && n.insideInstance
      guard mine || here || (copy && e.path.count > base.count && Array(e.path.prefix(base.count)) == base) else { continue }
      guard let name = mine || here ? n.p.name ?? "" : try named(e.path.dropFirst(base.count), e.path) else { continue }
      let has = try fields("NodeChange", e.data)
      // A copy's own name is no change, and one that came with another component belongs to that.
      for (what, set) in Self.kinds where (what != "Name" || !(mine || has["overriddenSymbolID"] != nil)) && (what != "Size" || !mine) { let s = set.intersection(has.keys); if !s.isEmpty { if let i = out.firstIndex(where: { $0.path == e.path && $0.what == what }) { out[i] = Difference(layer: name, what: what, path: e.path, fields: out[i].fields.union(s), def: nil) } else { out.append(Difference(layer: name, what: what, path: e.path, fields: s, def: nil)) } } }
      try props(has["componentPropAssignments"], e.path, name, here && copy ? n : nil)
    }
    // Words and visibility can be decided by a property of the copy around the layer.
    if n.insideInstance, let near = n.nearest, let r = try? home(near) { for (field, what) in [("TEXT_DATA", "Text"), ("VISIBLE", "Visibility")] { if let d = linked(n, field), try given(d, to: r.path, by: f, over), near.insideInstance || properties(near).contains(where: { $0.id == d && $0.changed }) { out.removeAll { $0.what == what && $0.def == nil && field == "TEXT_DATA" }; out.append(Difference(layer: n.p.name ?? "", what: what, path: r.path, fields: [], def: d)) } } }
    return out
  }

  /// Whether a copy's record itself sets a property, on itself or on a copy inside it.
  func given(_ def: GUID, to path: [GUID], by f: [String: Data], _ over: [Change]) throws -> Bool {
    let lists = try path.isEmpty ? [f["componentPropAssignments"]] : over.filter { $0.path == path }.map { try fields("NodeChange", $0.data)["componentPropAssignments"] }
    return try lists.contains { l in try items("ComponentPropAssignment", l).contains { try fields("ComponentPropAssignment", $0)["defID"].map { try read($0) { try $0.guid() } } == def } }
  }

  // MARK: Changing
  private func hostStep(_ n: Node, _ f: (Step, Node) throws -> Void) throws -> Step {
    let (host, _) = try home(n), l = [host, host.parent].compactMap { $0 }
    // A copy as large as its contents gets their new size, and what is around it follows.
    return try step { s in watch(l, s); note(n, s); note(host, s); hold(host, s); try f(s, host); try renew(host); try refit(l, s) } }
  /// Sets one property. Text is arranged again, and the copy grows or shrinks with it.
  public func setProperty(_ n: Node, _ id: GUID, _ v: Value) throws -> Step {
    try hostStep(n) { s, host in
      let layers = below(n)
      if case .component(let to) = v { let l = layers.filter { $0.nearest === n && linked($0, "OVERRIDDEN_SYMBOL_ID") == id }; if !l.isEmpty { for k in l { try exchange(k, to) }; return } }
      // What it hides gives up its room, also in a copy in a copy. The frames around it are looked at while they are still in order.
      if case .bool(let on) = v { for k in layers where k.nearest === n && linked(k, "VISIBLE") == id && (k.p.visible != false) != on { s.flow?.words = true; s.flow?.stir(k) } }
      if case .text = v { for k in layers where k.nearest === n && linked(k, "TEXT_DATA") == id { try offPath(k) } }
      try assign(n, id, v); guard case .text = v else { return }
      try renew(host); try plain(layers.filter { $0.nearest === n && $0.p.type == "TEXT" && linked($0, "TEXT_DATA") == id })
    }
  }
  private func plain(_ l: [Node]) throws { for k in l where try !relay(k) { let m = try textModel(k); throw Refusal(message: m.missingFonts.isEmpty ? "Text with quotes or checklists can't be changed yet" : "\(m.missingFonts[0]) isn't on this Mac, so this text can't be changed") } }
  /// All layers inside, down through nested copies.
  func below(_ n: Node) -> [Node] { var out: [Node] = [], todo = [n]; while let k = todo.popLast(), out.count < 20_000 { let c = k.children; out += c; todo += c }; return out }
  /// Shows another component in place of this one. Text and other changes carry over to layers of the same name.
  public func swap(_ n: Node, to: Int) throws -> Step { try hostStep(n) { s, _ in try exchange(n, to) } }

  /// Pairs the layers of two components: by the key that variants share, or else by names on the way down.
  func pairs(_ a: Int, _ b: Int) throws -> [GUID: GUID] {
    func list(_ i: Int) throws -> [(key: GUID, way: String)] { var out: [(GUID, String)] = []; func go(_ i: Int, _ way: String, _ deep: Int) throws { guard deep < 64 else { return }; for k in inside(i) { let w = way + "/" + title(k) + "|" + kind(k); out.append((try key(k), w)); try go(k, w, deep + 1) } }; try go(i, "", 0); return out }
    let x = try list(a), y = try list(b), have = Set(y.map(\.key)); var free = y.filter { q in !x.contains { $0.key == q.key } }, out: [GUID: GUID] = [:]
    for e in x { if have.contains(e.key) { out[e.key] = e.key } else if let k = free.firstIndex(where: { $0.way == e.way }) { out[e.key] = free.remove(at: k).key } }
    // Different components seldom name their one label alike.
    let ta = try family(a).filter { kind($0) == "TEXT" }, tb = try family(b).filter { kind($0) == "TEXT" }; _ = try ta.first.map(key)
    if ta.count == 1, tb.count == 1 { let k = try key(ta[0]); if out[k] == nil { out[k] = try key(tb[0]) } }
    return out
  }
  /// Which property of `a` each property of `b` stands for.
  func alikeDefs(_ a: Int, _ b: Int) -> [GUID: GUID] {
    let from = allDefs(a); var out: [GUID: GUID] = [:]
    for d in allDefs(b) { if let o = from.first(where: { $0.up != nil && $0.up == d.up }) ?? from.first(where: { $0.id == d.id }) ?? from.first(where: { $0.name == d.name && $0.type == d.type }) { out[d.id] = o.id } }
    return out }
  /// Whether a layer in a copy that a property swaps stays as large as it is. Components that arrange what is in them get the size of that.
  func keepsRoom(_ n: Node, _ to: Int) -> Bool { n.insideInstance && linked(n, "OVERRIDDEN_SYMBOL_ID") != nil && ((try? load(to))?.stack ?? 0) == 0 }
  /// Fits what a copy shows to its size `z`, from the size its component has. False when they are the same.
  @discardableResult func fit(_ n: Node, from b: CGSize, to z: CGSize, _ s: Step) throws -> Bool {
    guard abs(b.width - z.width) + abs(b.height - z.height) > 0.01, z.width > 0, z.height > 0 else { return false }
    n.p.size = b; let flow = Reflow(self, s); flow.words = true; try flow.resize(n, to: z); return true }
  /// `from`: the component the file has, when the copy shows `to` already because it follows a variable.
  func exchange(_ n: Node, _ to: Int, from: Int? = nil) throws {
    let fits = fitsBare; fitsBare = false; defer { fitsBare = fits }
    guard let shown = component(of: n), case let old = from ?? shown, old != to else { return }; let links = variantLinks(n), follower = try !links.isEmpty || n.insideInstance && variantLinks(record: n.index) != nil; guard kind(to) == "SYMBOL" else { throw Refusal(message: "Choose a component") }
    let (host, base) = try home(n); if let owner = host.p.type == "SYMBOL" ? host : host.ancestor("SYMBOL") { if owner.index == to { throw Refusal.nested }; try notNested([copyRecord(of: to)], in: owner) }
    // An instance in an instance that is as large as its contents gets the size of the new ones, and what is around it makes room.
    if n.insideInstance, n.hugs(0) || n.hugs(1), let flow = making?.flow { flow.words = true; flow.stir(n.children.first(where: \.flows) ?? n) }
    let map = try pairs(old, to), k = n.p.factor ?? 1, was = try load(shown).size ?? .zero, new = try load(to).size ?? .zero, now = n.p.size ?? .zero, scale = k * (n.insideInstance ? host.p.factor ?? 1 : 1)
    let room = keepsRoom(n, to), follows = !room && abs(now.width - was.width * scale) + abs(now.height - was.height * scale) < 0.5, size = follows ? CGSize(width: new.width * scale, height: new.height * scale) : now
    // Values of properties that both have.
    let from = allDefs(old), into = allDefs(to); var kept: [Data] = []
    for (d, _) in n.p.assigns ?? [:] { guard let a = from.first(where: { $0.id == d }), let b = into.first(where: { $0.up != nil && $0.up == a.up }) ?? into.first(where: { $0.id == d }) ?? into.first(where: { $0.name == a.name && $0.type == a.type }), let raw = try assigned(n, d) else { continue }
      kept.append(try rewrite("ComponentPropAssignment", raw, ["defID": encoded(guid: b.id)])) }
    let props: Data? = kept.isEmpty ? nil : encoded(list: kept), me = encoded(guid: guid(of: to)), selfOld = n.insideInstance ? [] : try selves(old); var letters: [[GUID]: Data] = [:]
    if n.insideInstance, let d = linked(n, "OVERRIDDEN_SYMBOL_ID"), let near = n.nearest { try assign(near, d, .component(to)) }
    // Variants of one set: what they didn't agree on to begin with doesn't carry over.
    let sisters = parent(old) != nil && parent(old) == parent(to) && isVariants(parent(old)!), twins = sisters ? (Dictionary(try family(old).map { (try key($0), $0) }, uniquingKeysWith: { a, _ in a }), Dictionary(try family(to).map { (try key($0), $0) }, uniquingKeysWith: { a, _ in a })) : ([:], [:])
    // A name of its own stays, one it took from the component goes with that. Links it only repeated give way to those of the new one.
    let ownNamed = title(host.index) != componentName(old) && title(host.index) != title(old), under = try n.insideInstance ? merged(n, without: host).merging(both(handed(own(old))).filter { Self.maps.contains($0.key) }) { a, _ in a } : handed(own(old)), into2 = try handed(own(to))
    try relist(host.index) { a, b in
      // So do those of the layers in it, which stand for layers of the new one.
      var kin: ([GUID: Int], [GUID: Int])?
      for i in a.indices where a[i].path.count == base.count + 1 && Array(a[i].path.prefix(base.count)) == base && !selfOld.contains(a[i].path) { let e = try fields("NodeChange", a[i].data); guard Self.maps.contains(where: { e[$0] != nil }) else { continue }
        if kin == nil { kin = (Dictionary(try family(old).dropFirst().map { (try key($0), $0) }, uniquingKeysWith: { a, _ in a }), Dictionary(try family(to).dropFirst().map { (try key($0), $0) }, uniquingKeysWith: { a, _ in a })) }
        guard let x = kin!.0[a[i].path[base.count]], let y = map[a[i].path[base.count]].flatMap({ kin!.1[$0] }) else { continue }
        let off = sisters ? try disagreed(e, x, y).reduce(into: Set<Int>()) { $0.formUnion(Bound.fields[$1] ?? []) } : [], ch = try rebased(e, from: own(x), to: own(y), without: off); if !ch.isEmpty { a[i].data = try rewrite("NodeChange", a[i].data, ch) } }
      for i in a.indices where selfOld.contains(a[i].path) || n.insideInstance && a[i].path == base { let e = try fields("NodeChange", a[i].data)
        let off = sisters ? try disagreed(e, old, to).reduce(into: Set<Int>()) { $0.formUnion(Bound.fields[$1] ?? []) } : []; a[i].data = try rewrite("NodeChange", a[i].data, rebased(e, from: under, to: into2, without: off)) }
      if sisters { for i in a.indices { let own = selfOld.contains(a[i].path) || n.insideInstance && a[i].path == base, k = a[i].path.count == base.count + 1 && Array(a[i].path.prefix(base.count)) == base ? a[i].path.last : nil
          guard let x = own ? old : k.flatMap({ twins.0[$0] }), let y = own ? to : k.flatMap({ map[$0] }).flatMap({ twins.1[$0] }) else { continue }; let off = try disagreed(try fields("NodeChange", a[i].data), x, y).subtracting(own ? ["overriddenSymbolID"] : [])
          if !off.isEmpty { a[i].data = try rewrite("NodeChange", a[i].data, Dictionary(uniqueKeysWithValues: off.map { ($0, nil as Data?) })) } }
        // The same for layers in copies that the variants hold: there the two can differ by what each variant changes in its copy.
        for i in a.indices where a[i].path.count > base.count + 1 && Array(a[i].path.prefix(base.count)) == base { let way = Array(a[i].path.dropFirst(base.count))
          guard let m = map[way[0]], let x = try reached(way, in: old), let y = try reached([m] + way.dropFirst(), in: to) else { continue }
          let off = try withExtendedLifetime((x.top, y.top)) { try disagreed(try fields("NodeChange", a[i].data), merged(x.layer), merged(y.layer), component(of: x.layer) == component(of: y.layer)) }; if !off.isEmpty { a[i].data = try rewrite("NodeChange", a[i].data, Dictionary(uniqueKeysWithValues: off.map { ($0, nil as Data?) })) } }
        a.removeAll { e in (try? parts("NodeChange", e.data).allSatisfy { ["guidPath", "overrideLevel"].contains($0.name) }) == true } }
      for i in a.indices {
        if selfOld.contains(a[i].path) { a[i] = Change(path: [try key(to)], data: try rewrite("NodeChange", a[i].data, ["guidPath": try pathField([key(to)])].merging(ownNamed ? [:] : ["name": nil as Data?]) { $1 }.merging(follows ? ["size": nil as Data?] : [:]) { $1 })) }
        else if a[i].path.count > base.count, Array(a[i].path.prefix(base.count)) == base, let m = map[a[i].path[base.count]], m != a[i].path[base.count] { a[i].path[base.count] = m; a[i].data = try rewrite("NodeChange", a[i].data, ["guidPath": try pathField(a[i].path)]) } }
      for e in b where e.path.count > base.count && Array(e.path.prefix(base.count)) == base { if let m = map[e.path[base.count]], let t = try fields("NodeChange", e.data)["derivedTextData"] { var p = e.path; p[base.count] = m; letters[p] = t } }
      b.removeAll { $0.path.count > base.count && Array($0.path.prefix(base.count)) == base }
      if n.insideInstance {
        if linked(n, "OVERRIDDEN_SYMBOL_ID") == nil { try set(&a, base, ["overriddenSymbolID": try load(n.index).symbol == guid(of: to) ? nil : me]) }
        try set(&a, base, ["componentPropAssignments": props]); try set(&b, base, ["fillGeometry": nil as Data?, "strokeGeometry": nil as Data?, "size": encoded(size.width, size.height)]) }
    }
    if !n.insideInstance {
      var f = try own(host.index); f["symbolData"] = try rewrite("SymbolData", f["symbolData"] ?? Data([0]), ["symbolID": me]); f["componentPropAssignments"] = props; f["size"] = encoded(size.width, size.height)
      if title(host.index) == componentName(old) || title(host.index) == title(old) { var w = Writer(); w.string(componentName(to)); f["name"] = w.d }
      f["prototypeInteractions"] = try played(f, as: to); try become(host.index, dressed(f, as: to, from: old, new: true)); try avow(host.index) }
    // Another variant picked by hand no longer follows the variable that says something else.
    if follower { try write(staying(links, n, old, to), to: n, shows: to) }
    try renew(host)
    if room, let s = making { try fit(n, from: CGSize(width: new.width * scale, height: new.height * scale), to: size, s) }
    // A slot as large as its contents gets the size of those it has here, not of those in the other component. The frames around it are looked at first, while they are in order.
    if let flow = making?.flow { for k in slots(of: n) where k.isFilled && k.arranges && (k.hugs(0) || k.hugs(1)) { if let c = k.children.first(where: \.flows) { flow.words = true; flow.stir(c); flow.insist(k) } } }
    // Words and text styles that carried over need their letters arranged for the new place.
    let over = try overrides(own(host.index)), mine = Set(try over.filter { e in try parts("NodeChange", e.data).contains { $0.name == "textData" || Self.textFields.contains($0.name) || $0.name == "styleIdForText" } }.map(\.path))
    for t in below(n) where t.isWords { let set = linked(t, "TEXT_DATA").map { t.nearest?.p.assigns?[$0]?.text != nil } ?? false
      guard let at = try? spot(t), set || mine.contains(at.path) else { continue }; try offPath(t)
      if try !relay(t), let d = letters[at.path] { try relist(host.index) { _, b in try set_(&b, at.path, d) } } }
    // A stroke of its own that carried over goes around the shapes of the new one.
    try reoutline(host)
  }
  private func set_(_ l: inout [Change], _ p: [GUID], _ d: Data) throws { try set(&l, p, ["derivedTextData": d]) }
  /// Writes a record so that it has exactly these fields. Ones that stay the same keep their bytes and place.
  func become(_ i: Int, _ f: [String: Data]) throws {
    let was = try own(i); var ch: [String: Data?] = [:]; for (k, v) in f where was[k] != v { ch[k] = v }; for k in was.keys where f[k] == nil { ch[k] = .some(nil) }
    if ch["symbolData"] == nil, let s = f["symbolData"] { ch["symbolData"] = s }; try patch(i, ch) }

  // MARK: Taking changes back
  /// Takes everything back that differs in these instances, or in layers of them, as one step. Each one at the top is written once, for all that was chosen in it.
  public func reset(_ l: [Node]) throws -> Step {
    if l.count == 1 { return try reset(l[0], differences(l[0])) }; var hosts: [(node: Node, list: [Difference])] = []
    for n in l { let d = differences(n); guard !d.isEmpty else { continue }; let h = try home(n).host; if !hosts.contains(where: { $0.node === h }) { hosts.append((h, [])) }
      let i = hosts.firstIndex { $0.node === h }!; for x in d where !hosts[i].list.contains(where: { $0.path == x.path && $0.what == x.what && $0.def == x.def && $0.fields == x.fields }) { hosts[i].list.append(x) } }
    guard !hosts.isEmpty else { throw Refusal(message: "Nothing here differs from the component") }
    return try recorded { for h in hosts { _ = try reset(h.node, h.list) } } }
  public func reset(_ n: Node, _ list: [Difference]) throws -> Step {
    guard !list.isEmpty else { throw Refusal(message: "Nothing here differs from the component") }
    return try hostStep(n) { s, host in
      let (_, base) = try home(n)
      // Frames in the copy that get the component's spacing back have to be put in order again. They are looked at while they still are.
      for d in list where d.what == "Spacing" { if let k = d.path == base ? n : below(n).first(where: { ((try? spot($0))?.path ?? []) == d.path }), k.insideInstance, k.arranges { note(k, s); reflow(s).stir(k.children.first(where: \.flows) ?? k) } }
      // Swapped parts first, from the outside in, so that what is under them belongs to the right component.
      for d in list.filter({ $0.fields.contains("overriddenSymbolID") }).sorted(by: { $0.path.count < $1.path.count }) { if let k = d.path == base ? n : below(n).first(where: { ((try? spot($0))?.path ?? []) == d.path }), let g = try load(k.index).symbol, let i = byGUID[g] { try exchange(k, i); try renew(host) } }
      var texts = Set<[GUID]>(), defs = Set<GUID>()
      for d in list { if let g = d.def { defs.insert(g)
          if d.path.isEmpty { try assign(host, g, nil) } else { try relist(host.index) { a, _ in for e in a where e.path == d.path { if let x = try fields("NodeChange", e.data)["componentPropAssignments"] { try set(&a, d.path, ["componentPropAssignments": try replacing(x, g, with: nil)]); break } } } }; continue }
        let shape = d.what == "Corners" || d.what == "Stroke"; if d.what.hasPrefix("Text") { texts.insert(d.path) }
        // A variable tied here goes too, and the component's own tie is back.
        let codes = d.fields.reduce(into: Set<Int>()) { $0.formUnion(Bound.fields[$1] ?? ($1 == "size" ? [12, 13] : [])) }; var ties: [String: Data?] = [:]
        if !codes.isEmpty, let e = try overrides(own(host.index)).first(where: { $0.path == d.path }) {
          let from = component(of: n).flatMap { c in !n.insideInstance && (try? selves(c).contains(d.path)) == true ? c : nil } ?? (d.path == base ? n : below(n).first { ((try? spot($0))?.path ?? []) == d.path })?.index
          ties = try untied(fields("NodeChange", e.data), codes, as: from.map { try own($0) } ?? [:]) }
        try relist(host.index) { a, b in try set(&a, d.path, Dictionary(uniqueKeysWithValues: d.fields.map { ($0, nil as Data?) }).merging(ties) { $1 }); if shape || d.what == "Size" { try set(&b, d.path, ["fillGeometry": nil as Data?, "strokeGeometry": nil as Data?]) }; if d.what == "Size" { try set(&b, d.path, ["size": nil as Data?]) } } }
      if let m = component(of: host) {
        // The record repeats what the copy looked like. Where the component says nothing, that would stay.
        var f = try own(host.index); let names = try selves(m)
        for d in list where names.contains(d.path) { for k in d.fields where !Self.placed.contains(k) { f[k] = nil }; if d.what == "Corners" || d.what == "Stroke" { f["fillGeometry"] = nil; f["strokeGeometry"] = nil } }
        try become(host.index, dressed(f, as: m)) }
      try renew(host); try unsize(list, host, s); if n.insideInstance, n.top !== host.top { return }
      for t in (n.isWords ? (defs.isEmpty ? [n] : below(n.nearest ?? n)) : below(n)) where t.isWords { guard let at = try? spot(t), texts.contains(at.path) || linked(t, "TEXT_DATA").map(defs.contains) == true else { continue }; try offPath(t)
        if try !relay(t) { try relist(host.index) { _, b in try set(&b, at.path, ["derivedTextData": nil as Data?, "size": nil as Data?]) } } }
    }
  }

  // MARK: Detaching
  /// Turns copies into plain frames that look the same. Copies inside them stay copies. One that is in another copy takes those around it along:
  /// "For nested instances (instances inside of other instances), also detaches all ancestors nodes that are instances." (detachInstance in the plugin documentation)
  public func detach(_ nodes: [Node]) throws -> (Step, [Node]) {
    let l = tops(nodes).filter { $0.p.type == "INSTANCE" }; guard !l.isEmpty else { throw Refusal(message: "Select an instance to detach") }
    for n in l.flatMap({ n -> [Node] in var up = [n], k = n; while k.insideInstance, let q = k.nearest { up.append(q); k = q }; return up }) { if component(of: n) == nil { throw Refusal(message: "This instance's main component isn't in the file") }; if n.inScaledSlot { throw Refusal.slotted }; if abs((n.p.factor ?? 1) - 1) > 1e-6, n.isFilledCopy { throw Refusal(message: "A scaled instance with a filled slot can't be detached yet") } }
    var out: [Node] = [], hosts: [(top: Node, ways: [[Int]])] = []
    for n in l { var way: [Int] = [], k = n; while k.insideInstance, let q = k.parent { guard let i = q.children.firstIndex(where: { $0 === k }) else { throw Refusal.instance }; way.insert(i, at: 0); k = q }
      if let h = hosts.firstIndex(where: { $0.top === k }) { hosts[h].ways.append(way) } else { hosts.append((k, [way])) } }
    // The layers of a frame that was a copy come in the same order as they had in it.
    func open(_ n: Node, _ ways: [[Int]], _ s: Step) throws { var n = n; let copy = n.p.type == "INSTANCE"; if copy { n = try loosen(n, s) }; if ways.contains([]), copy { out.append(n) }
      for (i, l) in Dictionary(grouping: ways.filter { !$0.isEmpty }, by: { $0[0] }).sorted(by: { $0.key < $1.key }) { guard n.children.indices.contains(i) else { throw Refusal.instance }; try open(n.children[i], l.map { Array($0.dropFirst()) }, s) } }
    let s = try step { s in for h in hosts { try open(h.top, h.ways, s) } }; return (s, out)
  }
  /// Copies layers of instances as layers of their own that look the same. An instance in an instance stays one.
  /// They only have records of their own while the instances around them are taken apart, so that is done and taken back at once: nothing in the file changes.
  func takenOut(_ nodes: [Node]) throws -> Copied {
    let l = tops(nodes); var hosts: [(top: Node, ways: [(way: [Int], at: Int)])] = [], out = l
    for (at, n) in l.enumerated() where n.insideInstance {
      var q = n; while q.insideInstance, let up = q.nearest { if component(of: up) == nil { throw Refusal(message: "This instance's main component isn't in the file") }; if up.inScaledSlot { throw Refusal.slotted }; if abs((up.p.factor ?? 1) - 1) > 1e-6, up.isFilledCopy { throw Refusal(message: "Layers of a scaled instance with a filled slot can't be copied yet") }; q = up }
      var way: [Int] = [], k = n; while k.insideInstance, let p = k.parent { guard let i = p.children.firstIndex(where: { $0 === k }) else { throw Refusal.instance }; way.insert(i, at: 0); k = p }
      if let h = hosts.firstIndex(where: { $0.top === k }) { hosts[h].ways.append((way, at)) } else { hosts.append((k, [(way, at)])) } }
    func open(_ n: Node, _ ways: [(way: [Int], at: Int)], _ s: Step) throws {
      if let here = ways.first(where: { $0.way.isEmpty }) { out[here.at] = n; return }
      let n = n.p.type == "INSTANCE" ? try loosen(n, s) : n
      for (i, w) in Dictionary(grouping: ways, by: { $0.way[0] }).sorted(by: { $0.key < $1.key }) { guard n.children.indices.contains(i) else { throw Refusal.instance }; try open(n.children[i], w.map { (Array($0.way.dropFirst()), $0.at) }, s) } }
    let s = try step { s in for h in hosts { try open(h.top, h.ways, s) } }; defer { _ = revert(s) }
    guard !out.contains(where: \.insideInstance) else { throw Refusal.instance }; let c = try copied(out); let place = Dictionary(zip(out.map(\.index), l.map(\.toPage)), uniquingKeysWith: { a, _ in a })
    return Copied(records: c.records, roots: c.roots.map { ($0.index, $0.home, $0.owner, place[$0.index] ?? $0.toPage) }) }
  /// Turns layers of a copy into records of their own that look the same. `q` is the record they are in now, `over` and `drawn` are what the copy around them changes and worked out.
  /// `k`: how much larger than its component that copy is. What it worked out is as it is drawn, everything else in the component's measure.
  private func bake(_ l: [Node], _ up: GUID, from q: GUID, _ over: [Change], _ drawn: [Change], _ made: inout [Int], _ s: Step, by k: CGFloat = 1) throws -> [Int: Int] {
    var at: [Int: Int] = [:]
    func add(_ b: Data, _ ch: [String: Data?], _ up: GUID, _ order: String, _ type: String, _ name: String) throws -> GUID {
      let g = fresh(), t = try typeID(type); made.append(insert(try ownSlots(rewrite("NodeChange", b, ch.merging(["guid": encoded(guid: g), "parentIndex": parentField(up, order), "type": encoded(t)]) { $1 }), s), Head(guid: g, parent: up, order: order, type: t, name: name), s)); return g }
    func whole(_ i: Int, _ up: GUID) throws { let h = heads[i], d = doc.bytes(i), g = try add(k == 1 ? d : joined(enlarge(fields("NodeChange", d), by: k, s)), ["overrideKey": nil as Data?], up, h.order, kind(i), h.name); at[i] = made.last!; for k in inside(i) { try whole(k, g) } }
    func joined(_ f: [String: Data]) throws -> Data { try rewrite("NodeChange", Data([0]), f.mapValues { .some($0) }) }
    func each(_ c: Node, _ up: GUID, from q: GUID) throws {
      let h = heads[c.index]; guard h.parent == q else { return try whole(c.index, up) }
      if c.p.type == "INSTANCE", let now = component(of: c) {
        // In a copy that is scaled itself, what the one around it said counts in that one's measure.
        let way = [try key(c)], inner = try factor(own(c.index)); var r = try enlarge(own(c.index), by: k, s), mine = try overrides(r), my = try derived(r)
        func moved(_ f: [String: Data]) throws -> [String: Data] { try grow(f, by: 1 / inner, size: true) }
        if r["symbolData"] == nil { return try whole(c.index, up) }
        let first = try load(c.index).symbol.flatMap { byGUID[$0] }, me = [try key(now)]
        if let first, first != now { let names = try selves(first); mine.removeAll { names.contains($0.path) } }
        // What the copy around it said about links is its own change from now on, on top of what it said itself. Both lists go there: the newer one stands among `placed` for the properties in it, which end with that copy.
        func lay(_ path: [GUID], _ f: [String: Data], own: Bool) throws {
          var ch = f.filter { !["guidPath", "overrideLevel"].contains($0.key) }
          if Self.maps.contains(where: { f[$0] != nil }) { let had = try both(mine.filter { $0.path == path }.reduce(into: [:]) { o, e in for (n, v) in try fields("NodeChange", e.data) { o[n] = v } }), new = try both(f); for m in Self.maps { ch[m] = try inForce(had[m], new[m], own || m == Self.maps[0] ? nil : new[m], bare: true) } }
          if !ch.isEmpty { try set(&mine, path, ch.mapValues { .some($0) }) } }
        for e in over where e.path == way { let all = try moved(fields("NodeChange", e.data)); try lay(me, all.filter { Self.maps.contains($0.key) }, own: true); for (k, v) in all where !Self.maps.contains(k) { switch k { case "guidPath", "overrideLevel", "overriddenSymbolID", "visible", "size", "transform", "name": break
          case "componentPropAssignments": for a in try items("ComponentPropAssignment", v) { if let g = try fields("ComponentPropAssignment", a)["defID"].map({ try read($0) { try $0.guid() } }) { r[k] = try replacing(r[k], g, with: a) } }
          default: if Self.placed.contains(k) { r[k] = try grow([k: v], by: c.grown * inner)[k] } else { try set(&mine, me, [k: v]) } } } }
        for e in over where e.path.count > 1 && e.path[0] == way[0] { try lay(Array(e.path.dropFirst()), moved(fields("NodeChange", e.data)), own: false) }
        for e in drawn where e.path.count > 1 && e.path[0] == way[0] { try set(&my, Array(e.path.dropFirst()), try fields("NodeChange", e.data).filter { $0.key != "guidPath" }.mapValues { .some($0) }) }
        var sd = try with(r["symbolData"], mine); sd = try rewrite("SymbolData", sd, ["symbolID": encoded(guid: guid(of: now))]); r["symbolData"] = sd; r["derivedSymbolData"] = my.isEmpty ? nil : encoded(list: my.map(\.data))
        r = try dressed(r, as: now, new: first != now); r["overrideKey"] = nil; r["componentPropRefs"] = nil; r["parameterConsumptionMap"] = try unowned(r["parameterConsumptionMap"])
        if let z = c.p.size { r["size"] = encoded(z.width, z.height) }; if let t = c.p.transform { r["transform"] = matrix(t) }; r["visible"] = Data([c.p.visible == false ? 0 : 1]); if c.p.fillGeo == nil { r["fillGeometry"] = nil }; if c.p.strokeGeo == nil { r["strokeGeometry"] = nil }
        for e in drawn where e.path == way { for (k, v) in try fields("NodeChange", e.data) where k.hasSuffix("Geometry") { r[k] = v } }
        _ = try add(joined(r), [:], up, h.order, "INSTANCE", h.name); at[c.index] = made.last!; try avow(made.last!); return
      }
      var r = try enlarge(merged(c, drawn: k == 1), by: k, s); r["overrideKey"] = nil; r["componentPropRefs"] = nil; try plainLinks(&r)
      if k != 1 { let way = [try key(c)]; for e in drawn where e.path == way { for (n, v) in try fields("NodeChange", e.data) where n != "guidPath" { r[n] = v } } }
      if let m = r["parameterConsumptionMap"] { let all = try items("VariableDataMapEntry", fields("VariableDataMap", m)["entries"]), stay = try all.filter { e in try fields("VariableDataMapEntry", e)["variableData"].flatMap { try fields("VariableData", $0)["value"] }.map { try fields("VariableAnyValue", $0)["propRefValue"] == nil } ?? true }
        r["parameterConsumptionMap"] = stay.isEmpty ? nil : try rewrite("VariableDataMap", m, ["entries": encoded(list: stay)]) }
      let g = try add(joined(r), [:], up, h.order, kind(c.index), h.name); at[c.index] = made.last!; for k in c.children { try each(k, g, from: h.guid) }
    }
    for c in l { try each(c, up, from: q) }; return at }
  /// The contents of a slot as records on another page, first the frame that holds them, and which record each layer in the window gets.
  func baked(_ p: Node, into away: GUID, _ order: String, _ s: Step) throws -> (made: [Int], new: [(Node, Int)]) {
    guard let near = p.nearest else { throw Refusal.instance }
    // What the copy around the slot changes in it, and what copies further out do.
    var over = try overrides(own(near.index)), drawn = try derived(own(near.index)), path: [GUID] = [], k: Node? = near
    while let c = k, c.insideInstance, let up = c.nearest { path.insert(try key(c), at: 0); let f = try own(up.index)
      for e in try overrides(f) where e.path.count > path.count && Array(e.path.prefix(path.count)) == path { try set(&over, Array(e.path.dropFirst(path.count)), try fields("NodeChange", e.data).filter { !["guidPath", "overrideLevel"].contains($0.key) }.mapValues { .some($0) }) }
      for e in try derived(f) where e.path.count > path.count && Array(e.path.prefix(path.count)) == path { try set(&drawn, Array(e.path.dropFirst(path.count)), try fields("NodeChange", e.data).filter { $0.key != "guidPath" }.mapValues { .some($0) }) }
      k = up }
    let g = fresh(), type = try typeID("FRAME"), name = heads[p.index].name; var r = try merged(p); for k in ["overrideKey", "prototypeInteractions", "exportSettings", "pluginData"] { r[k] = nil }
    if let m = r["parameterConsumptionMap"] { r["parameterConsumptionMap"] = try settledParameters(m) }; try plainLinks(&r)
    r["guid"] = encoded(guid: g); r["parentIndex"] = parentField(away, order); r["type"] = encoded(type); r["componentPropRefs"] = encoded(0); r["isSlotContent"] = Data([1]); r["visible"] = Data([1])
    if let z = p.p.size { r["size"] = encoded(z.width, z.height) }; if let t = p.p.transform { r["transform"] = matrix(t) }
    var made = [insert(try rewrite("NodeChange", Data([0]), r.mapValues { .some($0) }), Head(guid: g, parent: away, order: order, type: type, name: name), s)]
    let at = try bake(p.children, g, from: p.children.first.map { heads[$0.index].parent } ?? guid(of: p.index), over, drawn, &made, s); var new: [(Node, Int)] = []
    func go(_ n: Node) { for c in n.children { if let i = at[c.index] { new.append((c, i)) }; if c.p.type != "INSTANCE" { go(c) } } }; go(p); return (made, new) }
  private func settledParameters(_ m: Data) throws -> Data? {
    let all = try items("VariableDataMapEntry", fields("VariableDataMap", m)["entries"]), stay = try all.filter { e in try fields("VariableDataMapEntry", e)["variableData"].flatMap { try fields("VariableData", $0)["value"] }.map { try fields("VariableAnyValue", $0)["propRefValue"] == nil } ?? true }
    return stay.isEmpty ? nil : try rewrite("VariableDataMap", m, ["entries": encoded(list: stay)]) }
  private func loosen(_ n: Node, _ s: Step) throws -> Node {
    guard let p = n.parent, let main = component(of: n) else { throw Refusal.instance }
    let f = try own(n.index), over = try overrides(f), drawn = try derived(f), keep = n.ancestor("SYMBOL") != nil, times = try factor(f), scaled = abs(times - 1) > 1e-6; var made: [Int] = []
    let h = heads[n.index]; var r = try dressed(f, as: main, follows: !scaled); for k in ["symbolData", "derivedSymbolData", "derivedSymbolDataLayoutVersion", "componentPropAssignments", "propsAreBubbled"] + Self.mainOnly.subtracting(["exportSettings", "sectionStatusInfo"]) + (keep ? [] : ["componentPropRefs", "overrideKey"]) { r[k] = nil }
    if !keep { r["parameterConsumptionMap"] = try unowned(r["parameterConsumptionMap"]) }
    if scaled { for k in ["variableConsumptionMap", "parameterConsumptionMap"] { r[k] = try withoutLengths(r[k]) } }
    if (try? fieldID("NodeChange", "detachedSymbolId")) != nil { r["detachedSymbolId"] = try rewrite("SymbolId", Data([0]), ["guid": encoded(guid: guid(of: main))]) }
    let g = fresh(), t = try typeID("FRAME"); r["guid"] = encoded(guid: g); r["parentIndex"] = parentField(h.parent, h.order); r["type"] = encoded(t)
    made.append(insert(try rewrite("NodeChange", Data([0]), r.mapValues { .some($0) }), Head(guid: g, parent: h.parent, order: h.order, type: t, name: h.name), s)); _ = try bake(n.children, g, from: guid(of: main), over, drawn, &made, s, by: scaled ? times : 1)
    note(list: p, s); note(n.index, s); unlist([n.index]); doc.edits[n.index] = Data(); cache[n.index] = nil; tables[n.index] = nil
    enlist(made); let new = try layer(made[0]); arrange(p, adding: [new]); return new
  }
}
