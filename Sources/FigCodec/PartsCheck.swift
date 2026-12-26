import Foundation
import CoreGraphics

/// For figtool: whether what is written about copies is what real files hold. Counted in real files: the record of a copy is its component's, field by field,
/// with what the copy says itself in the place of that (4,036 of 4,036 lists of links, 357 of 357 lists of modes), and both lists of links lead to the same variables.
public struct PartsCheck {
  let s: Scene; public init(_ s: Scene) { self.s = s }

  /// A value as text that is the same for the same meaning: numbers to a hundredth, nothing for zero, empty and off.
  private func told(_ field: String, _ d: Data?) -> String? {
    guard let d, !d.allSatisfy({ $0 == 0 }), let t = s.doc.schema.index["NodeChange"], let f = s.doc.schema.defs[t].fields.first(where: { $0.name == field }), let v = ((try? s.read(d) { r -> [Any] in [try s.value(f, &r)] }) ?? []).first else { return nil }
    func say(_ v: Any) -> String {
      if let l = v as? [Any] { return "[" + l.map(say).joined(separator: ",") + "]" }
      if let m = v as? [String: Any] { let tied = m["colorVar"] != nil; return "{" + m.keys.sorted().filter { !["authoredColor", "authoredStops"].contains($0) && !(tied && ["color", "opacity"].contains($0)) }.compactMap { k in let t = say(m[k]!); return ["0", "false", "[]", "{}", ""].contains(t) ? nil : k + ":" + t }.joined(separator: ",") + "}" }
      if let b = v as? Bool { return b ? "true" : "false" }; if let n = v as? Double { let r = (n * 50).rounded() / 50; return r == r.rounded() ? "\(Int(r))" : "\(r)" }; return "\(v)" }
    let t2 = say(v); if t2 == "{guid:4294967295:4294967295}" || t2 == "[]" || t2 == "{}" { return nil }
    // What a record leaves out, because it is what a layer has anyway.
    if ["blendMode": "PASS_THROUGH", "stackPrimarySizing": "RESIZE_TO_FIT_WITH_IMPLICIT_SIZE", "stackCounterSizing": "FIXED", "maskType": "ALPHA", "strokeCap": "NONE", "opacity": "1"][field] == t2 { return nil }
    return t2 }
  private func links(_ d: Data?) -> [Int: GUID?] { var o: [Int: GUID?] = [:]; for l in (try? s.leads(d, bare: true)) ?? [] { o.updateValue(l.to, forKey: l.field) }; return o }
  private func modes(_ d: Data?) -> [String: String] {
    var o: [String: String] = [:]; for e in (try? s.items("VariableModeBySetMapEntry", d.map { try s.fields("VariableModeBySetMap", $0)["entries"] } ?? nil)) ?? [] { guard let f = try? s.fields("VariableModeBySetMapEntry", e), let k = f["variableSetID"] else { continue }; o[k.base64EncodedString()] = f["variableModeID"]?.base64EncodedString() ?? "" }; return o }
  static let outlines: Set<String> = ["fillGeometry", "strokeGeometry", "guidPath", "overrideLevel", "variableConsumptionMap", "parameterConsumptionMap", "variableModeBySetMap", "componentPropAssignments", "developerRelatedLinks", "detachedSymbolId", "stackCounterSpacing"]

  /// What is wrong with one record. Empty when nothing is.
  public func faults(_ i: Int) -> [String] {
    guard !s.doc.bytes(i).isEmpty, let f = try? s.own(i) else { return [] }; var out: [String] = []
    if s.kind(i) != "INSTANCE" {
      let a = links(f["variableConsumptionMap"]), b = links(f["parameterConsumptionMap"]); if a != b, !s.newerAlone || f["variableConsumptionMap"] != nil { out.append("links: \(a.keys.sorted()) and \(b.keys.sorted())") }; return out }
    guard let raw = f["symbolData"], let g = try? s.fields("SymbolData", raw)["symbolID"].map({ try s.read($0) { try $0.guid() } }), let m = s.byGUID[g], !s.doc.bytes(m).isEmpty, let main = try? s.own(m), let names = try? s.selves(m), let list = try? s.overrides(f) else { return [] }
    let k = (try? s.factor(f)) ?? 1; var own: [String: Data] = [:]
    for e in list { guard let v = try? s.fields("NodeChange", e.data) else { out.append("unreadable"); continue }
      let a = links(v["variableConsumptionMap"]), b = links(v["parameterConsumptionMap"]); if a != b, !s.newerAlone || v["variableConsumptionMap"] != nil { out.append("links in a change: \(a.keys.sorted()) and \(b.keys.sorted())") }
      if names.contains(e.path) { own.merge(v) { $1 } } }
    let main2 = (try? s.both(main)) ?? main, own2 = (try? s.both(own)) ?? own, f2 = (try? s.both(f)) ?? f
    // How much larger the record says that a length is than the variable, against how much larger the copy is drawn.
    for t in (try? s.ties(f2["variableConsumptionMap"])) ?? [] where !t.bare && Scene.lengths.contains(t.field) { let any = (try? s.fields("VariableDataMapEntry", t.raw)["variableData"].flatMap { try s.fields("VariableData", $0)["value"] }.map { try s.fields("VariableAnyValue", $0) }) ?? nil
      let by = any.flatMap { (try? s.times($0))?.by } ?? 1; if abs(by - k) > 1e-4 { out.append("a length: \(by) times its variable in a copy drawn \(k) times as large") } }
    for n in ["variableConsumptionMap", "parameterConsumptionMap"] where !s.newerAlone || n != "variableConsumptionMap" || f[n] != nil { var want = links(main2[n]); want[10] = nil; for (a, b) in links(own2[n]) { want.updateValue(b, forKey: a) }; let has = links(f[n]), there = want.compactMapValues { $0 }
      if has.compactMapValues({ $0 }) != there { out.append("\(n): has \(has.keys.sorted()), should have \(there.keys.sorted())") } }
    var want = modes(main["variableModeBySetMap"]); want.merge(modes(own["variableModeBySetMap"])) { $1 }; want = want.filter { !$0.value.isEmpty }
    if modes(f["variableModeBySetMap"]).filter({ !$0.value.isEmpty }) != want { out.append("variableModeBySetMap") }
    // Beside a link stands what the variable is worth, in some mode, in the measure of the component.
    for e in list { if let v = try? s.both(s.fields("NodeChange", e.data)) { for (c, g) in links(v["variableConsumptionMap"]) { if let g, let q = Bound.said[c], !["visible", "textData", "minSize", "maxSize", "fontName", "letterSpacing", "lineHeight"].contains(q), let x = s.number(v[q]), !s.modes.ever(g, c == 31 ? x * 100 : x) { out.append("\(q): \(x) beside a variable that is worth something else") } } } }
    for (c, g) in links(main2["variableConsumptionMap"]) where g != nil && links(own2["variableConsumptionMap"])[c] == nil { if let q = Bound.said[c], q != "visible", let v = own[q], v != main[q] { out.append("\(q): its own, but the component's variable isn't let go of") } }
    // A name or a size of its own stands in its changes, or the next change of the component would take it away.
    if own["name"] == nil, let n = f["name"], (try? s.ownName(n, m, main)) == true { out.append("name: its own, but not said") }
    if own["size"] == nil, let z = f["size"], (try? s.saysSize(z, f, main, k)) == true { out.append("size: its own, but not said") }
    for n in Set(f.keys).union(main.keys).union(own.keys).sorted() where !Self.outlines.contains(n) && !Scene.mainOnly.contains(n) && (!Scene.placed.contains(n) || own[n] != nil && !["size", "name", "visible", "prototypeInteractions"].contains(n)) {
      var v = own[n] ?? main[n]; if abs(k - 1) > 1e-6, let d = v { v = (try? s.grow([n: d], by: k)[n]) ?? d }
      let a = told(n, f[n]), b = told(n, v); if a != b { out.append("\(n): \(a?.prefix(90) ?? "nothing"), should be \(b?.prefix(90) ?? "nothing")\(own[n] == nil ? "" : " as said")") } }
    return out }
  /// All of them, by record. `only`: those of this file that were changed or made since it was opened.
  public func faults(changed only: Bool = false) -> [String: [String]] {
    var out: [String: [String]] = [:]; for i in s.heads.indices where !only || s.doc.edits[i] != nil { let l = faults(i); if !l.isEmpty { out["\(Scene.name(s.guid(of: i))) \(s.kind(i))"] = l } }; return out }

  /// Whether sets, their variants and properties hold together as in real files: the orders name the properties of variants (504 of 504 sets), every variant has a value for each (5,323 of 5,325)
  /// and an id of its own for every other property (5,261 of 5,325), none for one that is gone, and layers follow only properties their component has (10,569 of 10,569).
  public func sets() -> [String] {
    var out: [String] = []
    for i in s.heads.indices where s.kind(i) == "SYMBOL" && !s.isGone(i) { let ids = Set(s.defs(i).map(\.id)), name = Scene.name(s.guid(of: i))
      if Set(s.defs(i).map(\.id)).count != s.defs(i).count { out.append("\(name): an id twice") }
      for k in s.family(i) { for r in (try? s.load(k))?.refs ?? [] where !ids.contains(r.def) { out.append("\(name): a layer follows a property that isn't there") } } }
    for i in s.heads.indices where s.kind(i) == "FRAME" && !s.isGone(i) && s.isVariants(i) {
      let name = Scene.name(s.guid(of: i)), all = s.defs(i).filter { !$0.gone }, axes = all.filter { $0.type == "VARIANT" }, rest = Set(all.filter { $0.type != "VARIANT" }.map(\.id))
      let orders = ((try? s.fields(i, ["stateGroupPropertyValueOrders"]))?["stateGroupPropertyValueOrders"] as? [[String: Any]] ?? []); if Set(orders.compactMap { $0["property"] as? String }) != Set(axes.map(\.name)) { out.append("\(name): orders of \(orders.count) for \(axes.count) properties") }
      if Set(all.map(\.name)).count != all.count { out.append("\(name): two properties of one name") }
      var seen = Set<[String]>()
      for v in s.inside(i) where s.kind(v) == "SYMBOL" { let ups = s.defs(v).compactMap(\.up); if Set(ups) != rest || ups.count != rest.count { out.append("\(name): variant with \(ups.count) of \(rest.count) properties") }
        let specs = Dictionary(((try? s.fields(v, ["variantPropSpecs"]))?["variantPropSpecs"] as? [[String: Any]] ?? []).compactMap { d in (d["propDefId"] as? String).flatMap(Scene.guid).map { ($0, d["value"] as? String ?? "") } }, uniquingKeysWith: { a, _ in a }); if Set(specs.keys) != Set(axes.map(\.id)) { out.append("\(name): values for \(specs.count) of \(axes.count)") }
        let told = Dictionary(Scene.variant(s.title(v)), uniquingKeysWith: { a, _ in a }); for a in axes where told[a.name] != specs[a.id] { out.append("\(name): called \(told[a.name] ?? "-") and is \(specs[a.id] ?? "-")") }
        for a in axes { if let o = orders.first(where: { $0["property"] as? String == a.name })?["values"] as? [String], !o.contains(specs[a.id] ?? "") { out.append("\(name): a value that isn't in the order") } }
        if !seen.insert(axes.map { specs[$0.id] ?? "" }).inserted { out.append("\(name): two variants alike") } } }
    return out }

  /// What a copy shows beside what its record says it looks like. Figma wrote both, so on a file nobody changed they are the same. The names of what differs.
  public func reads(_ i: Int) -> [String] {
    guard let r = try? s.load(i), let n = try? s.layer(i) else { return ["unreadable"] }; let q = n.p; var out: [String] = []
    func near(_ a: [CGFloat], _ b: [CGFloat]) -> Bool { a.count == b.count && zip(a, b).allSatisfy { abs($0 - $1) < 0.012 || $0.isNaN && $1.isNaN } }
    func tone(_ l: [Paint]?) -> [CGFloat] { (l ?? []).filter(\.visible).flatMap { p in p.type == 0 ? [0, p.color[0], p.color[1], p.color[2], p.color[3] * p.opacity] : [CGFloat(p.type), CGFloat(p.stops.count)] } }
    // Colors as they are stored, not as the variable behind them says: that is what is looked at here.
    func stored(_ f: String) -> [CGFloat] { ((try? s.fields(i, [f]))?[f] as? [[String: Any]] ?? []).filter { $0["visible"] as? Bool != false }.flatMap { p -> [CGFloat] in guard p["type"] as? String ?? "SOLID" == "SOLID" else { return [CGFloat(((p["stops"] as? [Any]) ?? []).count) + 10] }
      let c = p["color"] as? [String: Any] ?? [:]; func v(_ k: String) -> CGFloat { CGFloat(c[k] as? Double ?? 0) }; return [0, v("r"), v("g"), v("b"), v("a") * CGFloat(p["opacity"] as? Double ?? 1)] } }
    func drawn(_ l: [Paint]?) -> [CGFloat] { (l ?? []).filter(\.visible).flatMap { p in p.type == 0 ? [0, p.color[0], p.color[1], p.color[2], p.color[3] * p.opacity] : [CGFloat(p.stops.count) + 10] } }
    func apart(_ w: String, _ a: [CGFloat], _ b: [CGFloat]) { if !near(a, b) { out.append("\(w): \(a.map { ($0 * 1000).rounded() / 1000 }) and \(b.map { ($0 * 1000).rounded() / 1000 })") } }
    if r.fillStyle == nil { apart("fills", stored("fillPaints"), drawn(q.fills)) }; if r.strokeStyle == nil { apart("strokes", stored("strokePaints"), drawn(q.strokes)) }
    if let a = r.size, let b = q.size, abs(a.width - b.width) + abs(a.height - b.height) > 0.1 { out.append("size") }
    apart("radii", r.radii ?? [0, 0, 0, 0], q.radii ?? [0, 0, 0, 0]); apart("weight, gap or opacity", [r.strokeWeight ?? 0, r.gap ?? 0, r.opacity ?? 1], [q.strokeWeight ?? 0, q.gap ?? 0, q.opacity ?? 1])
    if !near((r.flow?.pads ?? [0, 0, 0, 0]).map { $0 ?? 0 }, (q.flow?.pads ?? [0, 0, 0, 0]).map { $0 ?? 0 }) { out.append("padding") }; if r.modes ?? [:] != q.modes ?? [:] { out.append("modes") }
    apart("effects", (r.effects ?? []).filter(\.visible).map(\.radius), (q.effects ?? []).filter(\.visible).map(\.radius))
    let a = r.binds ?? [:], b = q.binds ?? [:]; if s.modes.numbers, Set(a.filter { $0.value != PropsData.noVariable }.keys) != Set(b.filter { $0.value != PropsData.noVariable }.keys) { out.append("links") }
    return out }

  /// Records that differ in another version of the file though nobody changed them here, but for copies of `main`. There must be none.
  public func strays(_ o: Scene, main: Int) -> [String] {
    let g = s.guid(of: main), layers = Set(s.family(main).compactMap { try? s.key($0) }); var out: [String] = []
    for i in s.heads.indices where s.doc.edits[i] == nil { let a = s.doc.bytes(i); guard !a.isEmpty else { continue }; guard let k = o.byGUID[s.guid(of: i)] else { out.append("\(s.kind(i)) is gone"); continue }
      if o.doc.bytes(k) != a, !(s.kind(i) == "INSTANCE" && ((try? s.load(i))?.symbol == g || held(a, o.doc.bytes(k), layers))) { out.append("\(s.kind(i)): " + s.fieldsApart(i, a, o.doc.bytes(k))) } }
    return out }
  /// The versions of library variables and styles that a record names.
  public func versions(_ i: Int) -> [String] {
    func all(_ v: Any) -> [String] { if let l = v as? [Any] { return l.flatMap(all) }; guard let m = v as? [String: Any] else { return [] }; return (m["assetRef"] as? [String: Any])?["version"].map { ["\($0)"] } ?? m.keys.sorted().flatMap { all(m[$0]!) } }
    return (try? s.fields(i, ["fillPaints", "strokePaints", "effects", "styleIdForText", "styleIdForFill", "variableConsumptionMap", "symbolData"])).map { d in d.keys.sorted().flatMap { all(d[$0]!) } } ?? [] }
  /// The numbers that follow a variable as the panel for developers and agents hear of them.
  public func inspected(_ n: Node) -> [String] { ((((try? s.shown(n, ["variableConsumptionMap"])) ?? [:])["variableConsumptionMap"] as? [String: Any])?["entries"] as? [[String: Any]] ?? []).filter { $0["variableData"] != nil }.compactMap { $0["variableField"] as? String }.sorted() }
  /// For tests: what an instance says about layers inside it stands in entries of a second level, as real files have it after an instance was taken into a component.
  public func leveled(_ n: Node) throws -> Step { try s.recorded { s.note(n, s.recorder!); try s.relist(n.index) { a, _ in let own = try s.component(of: n).map(s.selves) ?? []; for i in a.indices where !own.contains(a[i].path) { a[i].data = try s.rewrite("NodeChange", a[i].data, ["overrideLevel": encoded(1)]) } } } }
  /// Writes another number of the format into a file: what is written about links goes by it.
  public static func format(_ u: URL, _ v: UInt32) throws {
    let a = try Archive(u); try Bundled.zip(a.entries.keys.sorted().compactMap { k in try a.read(k).map { d in var d = d; if k == "canvas.fig" { for n in 0..<4 { d[8 + n] = UInt8(truncatingIfNeeded: v >> (8 * UInt32(n))) } }; return (k, d) } }).write(to: u, options: .atomic) }
  public var formatNumber: UInt32 { s.doc.version }
  /// The lists in what an instance says about layers inside it.
  public func lists(inside n: Node) -> [String] { let own = (try? s.component(of: n).map(s.selves)) ?? nil ?? [], l = ((try? s.overrides(s.own(n.index))) ?? []).filter { !own.contains($0.path) }.flatMap { ((try? s.fields("NodeChange", $0.data)) ?? [:]).keys }; return Scene.maps.filter(l.contains) }
  /// Which of the two lists of links a record has, and what it says about itself.
  public func lists(_ n: Node) -> [String] { let f = (try? s.own(n.index)) ?? [:], g = (try? s.component(of: n).map { try s.saidLinks(f, $0) }) ?? nil; return Scene.maps.flatMap { m in [f[m] == nil ? nil : m, g?[m] == nil ? nil : "own " + m].compactMap { $0 } } }
  /// Whether all that an instance lost is what was worked out for the layers of a component that stands in it: outlines, letters and lengths from before the component changed.
  private func held(_ a: Data, _ b: Data, _ layers: Set<GUID>) -> Bool {
    guard let x = try? s.fields("NodeChange", a), let y = try? s.fields("NodeChange", b), Set(x.keys).union(y.keys).filter({ x[$0] != y[$0] }) == ["derivedSymbolData"], let p = try? s.changes(x["derivedSymbolData"]), let q = try? s.changes(y["derivedSymbolData"]) else { return false }; let new = Dictionary(q.map { ($0.path, $0.data) }, uniquingKeysWith: { a, _ in a })
    return p.allSatisfy { e in guard new[e.path] != e.data else { return true }; guard e.path.count > 1, let l = e.path.last, layers.contains(l) else { return false }; let u = (try? s.fields("NodeChange", e.data)) ?? [:], v = new[e.path].flatMap { try? s.fields("NodeChange", $0) } ?? [:]
      return u.allSatisfy { n, d in v[n] == d || v[n] == nil && (["fillGeometry", "strokeGeometry", "derivedTextData", "size", "guidPath"].contains(n) || Scene.worked.contains(n)) } && Set(v.keys).isSubset(of: u.keys) } && q.count <= p.count }
  /// How many collections a record names a mode for, or none.
  public func modeSets(_ n: Node) -> Int { modes((try? s.own(n.index))?["variableModeBySetMap"]).count }
  /// The copies of a component on a page, as they are in the window.
  public func copies(of main: Int, on page: Node) -> [Node] { s.copies(of: [main], on: page).filter { s.component(of: $0) == main && !$0.insideInstance } }
  /// For tests: a style, a variable or a collection as one that came from a library.
  public func fromLibrary(_ g: GUID, _ key: String, _ version: String = "") throws { guard let i = s.byGUID[g] else { return }; _ = try s.recorded { s.note(i, s.recorder!); try s.patch(i, ["key": encoded(text: key), "version": encoded(text: version)].merging(s.kind(i).hasPrefix("VARIABLE") ? ["sourceLibraryKey": encoded(text: "f00d")] : ["isPublishable": Data?.none]) { $1 }) } }

  /// What an instance says about itself and could take back: neither its place, name and size nor what stands for nothing.
  public func own(_ n: Node) -> [String] {
    guard let f = try? s.own(n.index), let m = s.component(of: n), let names = try? s.selves(m), let list = try? s.overrides(f) else { return [] }
    let main = (try? s.own(m)) ?? [:]
    return list.flatMap { e -> [String] in guard let v = try? s.fields("NodeChange", e.data) else { return ["?"] }; let mine = names.contains(e.path)
      return v.keys.filter { k in !["guidPath", "overrideLevel"].contains(k) && !(mine && ["name", "size", "visible", "stackPositioning", "stackPrimarySizing", "stackCounterSizing"].contains(k)) && !(mine && Scene.maps.contains(k) && links(v[k]).allSatisfy { [10, 12, 13].contains($0.key) || links(main[k])[$0.key] ?? nil == $0.value }) }.map { (mine ? "" : "in it: ") + $0 } }.sorted() }

  /// Every record as it is written, with its place. For undo: the same means every byte.
  public func bytes() -> [Int: Data] { var o: [Int: Data] = [:]; for i in s.heads.indices { let h = s.heads[i], d = s.doc.bytes(i); guard !d.isEmpty else { continue }; o[i] = d + encoded(guid: h.parent) + Data(h.order.utf8) + encoded(h.type) }; return o }
  /// The same for a large file: only the records that aren't as they came in the file. What isn't named is as it came.
  public func changes() -> [Int: Data] {
    let n = s.doc.nodes.count, now = s.heads, then = Scene.Heads(doc: s.doc, more: [], moved: [:], parents: [:], types: [:]); var o: [Int: Data] = [:]
    func told(_ d: Data, _ h: Scene.Head) -> Data { d.isEmpty ? d : d + encoded(guid: h.parent) + Data(h.order.utf8) + encoded(h.type) }
    for i in Set(s.doc.edits.keys).union(s.movedHeads).union(n..<now.count) { let d = told(s.doc.bytes(i), now[i]); if i < n ? d != told(s.doc.message.subdata(in: s.doc.nodes[i]), then[i]) : !d.isEmpty { o[i] = d } }; return o }
  public func apart(_ a: [Int: Data], _ b: [Int: Data]) -> String {
    Set(a.keys).union(b.keys).filter { a[$0] != b[$0] }.sorted().prefix(6).map { "\(s.kind($0)) \($0): \(a[$0] == nil ? "came" : b[$0] == nil ? "went" : s.fieldsApart($0, a[$0], b[$0]))" }.joined(separator: " | ") }
  /// What a layer says about variables, modes and changes, to compare a file with itself after it was opened again.
  public func ties(_ n: Node, _ deep: Int = 0) -> String {
    let b = s.bindings(n).sorted { $0.key < $1.key }.map { "\($0.key)>\(s.title(s.byGUID[$0.value] ?? 0))" }.joined(separator: " "), m = (n.p.modes ?? [:]).map { a, c in "\(s.modes.name(a) ?? "?")=\(s.modes.modes(of: a).first { $0.id == c }?.name ?? "?")" }.sorted().joined(separator: " ")
    let c = n.p.type == "INSTANCE" ? s.differences(n).map { "\($0.layer)/\($0.what)" }.sorted().joined(separator: ",") : "", l = n.p.flow, r = l.map { "\($0.pads.map { $0.map { ($0 * 100).rounded() / 100 } ?? -1 }) \(($0.crossGap ?? 0)) \($0.least ?? .zero) \($0.most ?? .zero)" } ?? "", x = l == nil || (l!.pads.allSatisfy { ($0 ?? 0) == 0 } && (l!.crossGap ?? 0) == 0 && l!.least == nil && l!.most == nil) ? "" : r
    let u = s.styleUses(n).sorted { $0.key.rawValue < $1.key.rawValue }.map { k, v in switch v { case .none: ""; case .lost: "\(k) lost"; case .one(let q): "\(k)=\(q.name)" } }.filter { !$0.isEmpty }.joined(separator: " ")
    return String(repeating: " ", count: deep) + "\(n.p.name ?? "") b[\(b)] m[\(m)] c[\(c)] \(n.p.gap.map { "\(($0 * 100).rounded() / 100)" } ?? "") \(x) \((n.p.radii ?? []).map { ($0 * 100).rounded() / 100 }) s[\(u)] \((n.p.fills ?? []).map { "\($0.type) \($0.color.map { ($0 * 100).rounded() / 100 }) \(($0.opacity * 100).rounded() / 100) \($0.visible)" }) \(n.p.noClip ?? false) \(n.p.blend ?? 0) \(n.p.sides?.map { "\($0)" } ?? []) \(n.p.smoothing ?? 0)\n" + n.children.map { ties($0, deep + 1) }.joined() }
}
