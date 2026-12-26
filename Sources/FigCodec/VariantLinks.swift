import CoreGraphics
import Foundation

/// A variant property of an instance that a variable decides: the instance shows the variant that has what the variable is worth where the instance is.
public struct VariantLink: Equatable, Sendable {
  /// The property's name, its id in the component set, and the variable. No variable when that one isn't in this file.
  public let name: String, to: GUID?
  let def: GUID?, raw: Data
}

/// How the layers and properties of one variant stand for those of another, by their ids.
final class Standing {
  let from: Int, to: Int
  /// New to old, where they differ.
  let names: [GUID: GUID], defs: [GUID: GUID]
  /// The layers of the first one, and the ids that only the second one has.
  let old: [GUID: Int], fresh: [GUID]
  init(_ a: Int, _ b: Int, _ n: [GUID: GUID], _ d: [GUID: GUID], _ o: [GUID: Int], _ f: [GUID]) { from = a; to = b; names = n; defs = d; old = o; fresh = f }
}

extension Scene {
  static let variants = 22

  // MARK: Reading
  /// The links in one entry of a layer's variables. nil when it is about something else.
  func variantLinks(entry d: Data) throws -> [VariantLink]? {
    let f = try fields("VariableDataMapEntry", d); guard let k = f["variableField"], try read(k, { try $0.varuint() }) == Self.variants, let v = f["variableData"], let any = try fields("VariableData", v)["value"], let e = try fields("VariableAnyValue", any)["expressionValue"] else { return nil }
    let x = try fields("Expression", e); guard x["expressionFunction"] == enumeration("ExpressionFunction", "RESOLVE_VARIANT"), let a = try items("VariableData", x["expressionArguments"]).first, let m = try fields("VariableData", a)["value"], let map = try fields("VariableAnyValue", m)["mapValue"] else { return nil }
    return try items("VariableMapValue", fields("VariableMap", map)["values"]).compactMap { raw in
      let q = try fields("VariableMapValue", raw); guard let n = q["key"], let v = q["value"], let any = try fields("VariableData", v)["value"], let a = try fields("VariableAnyValue", any)["alias"] else { return nil }
      return VariantLink(name: try read(n) { try $0.string() }, to: try read(a) { try self.link(&$0) }, def: modes.guid(q["guidKey"]), raw: raw) } }
  /// The variable behind a yes or no that Figma writes as a question: whether what the variable is worth is true.
  func asked(_ any: [String: Data]) throws -> Data? {
    guard let e = any["expressionValue"] else { return nil }; let x = try fields("Expression", e); guard x["expressionFunction"] == enumeration("ExpressionFunction", "IS_TRUTHY"), let a = try items("VariableData", x["expressionArguments"]).first, let v = try fields("VariableData", a)["value"] else { return nil }
    return try fields("VariableAnyValue", v)["alias"] }
  func variantLinks(record i: Int) throws -> [VariantLink]? { try said(own(i)) }
  private func said(_ f: [String: Data]) throws -> [VariantLink]? {
    for m in Self.maps { guard let d = f[m] else { continue }; for e in try items("VariableDataMapEntry", fields("VariableDataMap", d)["entries"]) { if let l = try variantLinks(entry: e) { return l } } }; return nil }
  /// Which variant properties of an instance follow a variable. An instance in another one can say something else than the component it is in, also that nothing decides.
  public func variantLinks(_ n: Node) -> [VariantLink] {
    guard n.p.type == "INSTANCE" else { return [] }
    func all() throws -> [VariantLink] {
      var out = try said(own(n.index)) ?? []; guard n.insideInstance else { return out }; var path = [try key(n)], k = n.nearest
      while let c = k { for e in try overrides(own(c.index)) where e.path == path { let f = try fields("NodeChange", e.data); if let l = try said(f) { out = l } else if f["overriddenSymbolID"] != nil { out = [] } }
        path.insert(try key(c), at: 0); k = c.insideInstance ? c.nearest : nil }
      return out }
    return (try? all()) ?? [] }
  /// The name a link's property has in this set now. nil when the set has no such property: then the link does nothing, and stays.
  func axis(_ l: VariantLink, _ set: Int, _ known: [Def]? = nil) -> String? {
    if let d = l.def, let k = (known ?? defs(set)).first(where: { $0.id == d && !$0.gone }) { return k.name }; return inside(set).contains { Self.variant(title($0)).contains { $0.0 == l.name } } ? l.name : nil }
  /// The variable behind one property of an instance.
  public func variantLink(_ n: Node, _ name: String) -> VariantLink? { guard let set = component(of: n).flatMap(setOf) else { return nil }; let l = variantLinks(n); return l.isEmpty ? nil : l.first { axis($0, set) == name } }

  // MARK: Which variant
  /// What a variable is worth as the name of a variant's value.
  static func value(_ v: Modes.Value) -> String? { switch v { case .text(let t): t; case .number(let d): Modes.plain(d); case .bool(let b): b ? "true" : "false"; default: nil } }
  /// Whether a set has this value. Capitals don't matter, but the same ones come first.
  func matching(_ v: String, _ axis: String, _ set: Int) -> String? {
    var near: String?; for k in inside(set) where kind(k) == "SYMBOL" { guard let x = Self.variant(title(k)).first(where: { $0.0 == axis })?.1 else { continue }; if x == v { return x }; if near == nil, x.lowercased() == v.lowercased() { near = x } }; return near }
  /// The variant that has these values and is otherwise closest to `i`. nil when there is none.
  func variant(_ i: Int, _ want: [(axis: String, value: String)]) -> Int? {
    guard let set = setOf(i) else { return nil }; let now = Self.variant(title(i)); var best: (Int, Int)?
    for k in inside(set) where kind(k) == "SYMBOL" { let v = Self.variant(title(k)); guard want.allSatisfy({ w in v.contains { $0.0 == w.axis && $0.1 == w.value } }) else { continue }
      let same = now.filter { a in v.contains { $0 == a } }.count; if best == nil || same > best!.1 { best = (k, same) } }
    return best?.0 }
  /// The variant for what these variables are worth, `worth` giving the value or nil to leave a property as it is. nil when that is the one shown, or no variant fits.
  func followed(_ l: [VariantLink], from i: Int, _ worth: (GUID) -> Modes.Value?) -> Int? {
    guard let set = setOf(i) else { return nil }; let all = defs(set), now = Self.variant(title(i)); var want: [(axis: String, value: String)] = []
    for k in l { guard let g = k.to, let a = axis(k, set, all), let v = worth(g).flatMap(Self.value).flatMap({ matching($0, a, set) }) else { continue }; want.append((a, v)) }
    guard want.contains(where: { w in !now.contains { $0.0 == w.axis && $0.1 == w.value } }), let to = variant(i, want), to != i else { return nil }; return to }

  // MARK: Showing it
  /// Lets a layer that is being built show another component of its set. Says how the one stands for the other.
  func turn(_ p: inout Props, _ given: inout Props, to b: Int, _ grown: CGFloat, ready: Bool = false) throws -> Standing? {
    guard let was = p.swapped ?? p.symbol, let a = byGUID[was], a != b else { return nil }
    let k = grown * (p.factor ?? 1), x = try load(a).size ?? .zero, y = try load(b).size ?? .zero; var z = p.size ?? .zero
    if abs(z.width - x.width * k) < 0.5 { z.width = y.width * k }; if abs(z.height - x.height * k) < 0.5 { z.height = y.height * k }
    // By what the file has, whatever came in between: its changes go by the ids of that one.
    let first = p.stood ?? was, t = try standing(byGUID[first] ?? a, b); if !ready || given.size == nil { p.size = z; given.size = nil; given.fillGeo = nil; given.strokeGeo = nil }; p.swapped = guid(of: b); p.stood = first; given.swapped = nil
    if let has = p.assigns { var l = has; for (new, old) in t.defs where new != old { l[new] = has[old] }; p.assigns = l }
    return t }
  func standing(_ a: Int, _ b: Int) throws -> Standing {
    if let s = modes.standings[a]?[b] { return s }
    var l: [GUID: GUID] = [:]; let known = try pairs(a, b); for (old, new) in known where old != new { l[new] = old }
    // The rest by name alone, first with first, wherever they are; then texts in the order they come.
    func rest(_ i: Int, _ used: Set<GUID>) throws -> [(key: GUID, name: String, text: Bool)] { var o: [(GUID, String, Bool)] = []; func go(_ i: Int, _ deep: Int) throws { guard deep < 64 else { return }; for k in inside(i) { let g = try key(k); if !used.contains(g) { o.append((g, title(k) + "|" + kind(k), kind(k) == "TEXT")) }; try go(k, deep + 1) } }; try go(i, 0); return o }
    var x = try rest(a, Set(known.keys)), y = try rest(b, Set(known.values))
    for q in y { if let k = x.firstIndex(where: { $0.name == q.name }) { l[q.key] = x.remove(at: k).key } }
    y.removeAll { l[$0.key] != nil || !$0.text }; x.removeAll { !$0.text }; if x.count == y.count { for (o, n) in Swift.zip(x, y) { l[n.key] = o.key } }
    let first = Dictionary(try family(a).map { (try key($0), $0) }, uniquingKeysWith: { a, _ in a }), s = Standing(a, b, l, alikeDefs(a, b), first, try family(b).dropFirst().map(key).filter { first[$0] == nil }); modes.standings[a, default: [:]][b] = s; return s }
  /// What a copy around says about layer `i`, which stands for another one here: without what the two didn't agree on to begin with.
  func said(_ s: Scope, _ t: Standing?, _ key: GUID, _ i: Int) -> Props? {
    guard let t, let o = t.old[key], o != i, s.over[s.path] != nil else { return s.over[s.path] }
    return try? s.over.left(s.path) { f in try self.disagreed(f, o, i) } }
  /// What the copies around a layer know it by. Where a copy shows another variant than the file has, that is the id of the layer in that one.
  func key(_ n: Node) throws -> GUID {
    let k = try key(n.index); guard let c = n.nearest, let was = c.p.stood.flatMap({ byGUID[$0] }), let now = component(of: c), was != now, !c.p.agreed else { return k }
    return try standing(was, now).names[k] ?? k }

  // MARK: Writing
  /// Copies in these layers, or around them, that show another variant than the file has. The outermost ones only: what is in them comes with them.
  public func turned(_ l: [Node]) -> [Node] {
    guard modes.numbers else { return [] }; var out = turned(around: l), seen = Set(out.map(ObjectIdentifier.init))
    func go(_ n: Node) { if n.p.stood != nil { if seen.insert(ObjectIdentifier(n)).inserted { out.append(n) }; return }; if n.hasChildren { for c in n.children where c.p.type != "TEXT" { go(c) } } }
    for n in l where !out.contains(where: { q in var k = n.parent; while let u = k { if u === q { return true }; k = u.parent }; return false }) { go(n) }
    return out }
  /// Only those that these layers are, or are in.
  public func turned(around l: [Node]) -> [Node] {
    guard modes.numbers else { return [] }; var out: [Node] = []
    for n in l { var k: Node? = n, top: Node?; while let q = k { if q.p.stood != nil { top = q }; k = q.parent }; if let top, !out.contains(where: { $0 === top }) { out.append(top) } }; return out }
  /// Writes the variant that copies show into the file, as picking it by hand would, only that they go on following. Called before something in them is changed.
  /// The layers in them stay the same objects, so what is selected stays selected.
  public func settle(_ l: [Node]) throws -> Step {
    let l = l.filter { $0.p.stood != nil }; guard !l.isEmpty else { return Step() }
    guard modes.look.isEmpty else { throw Refusal(message: "This look shows another variant, so layers in it can’t be changed") }
    let had = l.map { ($0, $0.children) }, hosts = unique(l.map { $0.insideInstance ? $0.outer ?? $0 : $0 })
    let s = try recorded { try lead(hosts) }; for (n, c) in had { n.children = c }; reread(hosts); return s }
  /// Exchanges the copies in these whose variables lead to another variant than the file has. It starts from what the file has, so everything ends up as large as if somebody had picked the variants.
  private func lead(_ hosts: [Node]) throws {
    guard !modes.still else { return }; modes.still = true; defer { modes.still = false }; if hosts.contains(where: { !turned([$0]).isEmpty }) { reread(hosts) }
    func go(_ n: Node, _ deep: Int) throws {
      if n.p.type == "INSTANCE" { let l = variantLinks(n); if !l.isEmpty, let i = component(of: n), let to = modes.led(l, from: i, at: n) { do { _ = try step { s in try hosted(n, s) { try exchange(n, to) } } } catch is Refusal { } } }
      guard n.hasChildren, deep < 64 else { return }; for c in n.children where c.p.type != "TEXT" { try go(c, deep + 1) } }
    for h in hosts { try go(h, 0) } }
  /// Everything on the page that these are in, read again as it is in force now.
  private func reread(_ l: [Node]) {
    func whole(_ n: Node) -> Node { var k = n; while let q = k.parent, q.p.type != "CANVAS" { k = q }; return k }
    for t in unique(l.map(whole)) { Relook.all(self, t.parent ?? t, nodes: [t]) } }
  /// After a mode was chosen for layers: the copies in them have the variant it leads to in the file too, as Figma writes it.
  func exchangeFollowers(_ l: [Node], _ s: Step) throws {
    guard modes.numbers, let e = doc.schema.index["Expression"], let f = doc.schema.defs[e].id("expressionFunction"), let w = doc.schema.index["ExpressionFunction"].flatMap({ doc.schema.defs[$0].id("RESOLVE_VARIANT") }) else { return }
    var m = Writer(); m.uint(f); m.uint(w); let mark = m.d; var known: [Int: Bool] = [:], hosts: [Node] = [], seen = Set<ObjectIdentifier>()
    func bears(_ n: Node) -> Bool {
      if n.p.type == "INSTANCE" { let yes = known[n.index] ?? (doc.bytes(n.index).range(of: mark) != nil); known[n.index] = yes; if yes { return true } }
      return n.hasChildren && n.children.contains { $0.hasChildren && bears($0) } }
    func go(_ n: Node) { if n.p.type == "INSTANCE" { if seen.insert(ObjectIdentifier(n)).inserted, bears(n) { hosts.append(n) } } else if n.hasChildren { for c in n.children where c.hasChildren { go(c) } } }
    for n in l { go(n.insideInstance ? n.outer ?? n : n) }
    if !hosts.isEmpty { let was = recorder; if was == nil { recorder = s }; defer { recorder = was }; try lead(hosts) } }
  /// Lets a variable decide a variant property of these instances, or with nil lets go of it: they stay on the variant they show.
  public func bindVariant(_ l: [Node], _ name: String, to g: GUID?) throws -> Step {
    let l = l.filter { $0.p.type == "INSTANCE" }; guard !l.isEmpty else { throw Refusal(message: "Select an instance") }
    let last = Refusal(message: "This file is too old for variables on variant properties")
    return try recorded { _ = try settle(turned(l)); for n in l { guard let i = component(of: n), let set = setOf(i) else { throw Refusal(message: "This component has no variants") }
      let all = defs(set); var links = variantLinks(n); let had = links.count; links.removeAll { axis($0, set, all) == name }
      guard let g else { if links.count != had { _ = try step { s in try hosted(n, s) { try write(links, to: n, shows: i) } } }; continue }
      guard let v = modes.variable(g), !v.gone, [.text, .number, .bool].contains(v.kind) else { throw Refusal(message: "That variable holds something else") }
      guard let worth = modes.worth(g, at: n).flatMap(Self.value) else { throw Refusal(message: "That variable has no value here") }
      guard let value = matching(worth, name, set) else { throw Refusal(message: "\(name) has no value “\(worth)”") }
      let names = ["RESOLVE_VARIANT"]; guard knows("VariableAnyValue", "mapValue"), knows("VariableMapValue", "guidKey"), let e = doc.schema.index["ExpressionFunction"], names.allSatisfy({ doc.schema.defs[e].id($0) != nil }), let def = all.first(where: { $0.type == "VARIANT" && $0.name == name && !$0.gone }) else { throw last }
      let raw = try rewrite("VariableMapValue", Data([0]), ["key": encoded(text: name), "value": follows(g, v.kind == .bool ? "BOOLEAN" : v.kind == .text ? "STRING" : "FLOAT"), "guidKey": encoded(guid: def.id)])
      links.append(VariantLink(name: name, to: g, def: def.id, raw: raw))
      _ = try step { s in try hosted(n, s) { var shown = i; if let to = variant(i, [(name, value)]), to != i { try exchange(n, to); shown = to }; try write(links, to: n, shows: shown) } } } } }
  /// The same frame of a step around a change to one copy as when something is picked by hand.
  private func hosted(_ n: Node, _ s: Step, _ f: () throws -> Void) throws {
    let host = n.insideInstance ? try spot(n).host : n, l = [host, host.parent].compactMap { $0 }; watch(l, s); note(n, s); note(host, s); hold(host, s); try f(); try renew(host); try refit(l, s) }
  /// Links a copy keeps once somebody picks variant `to` instead of `old`: those of properties that stay as they are, those whose variable says the same,
  /// and those that have nothing to do with this set.
  func staying(_ l: [VariantLink], _ n: Node, _ old: Int, _ to: Int) -> [VariantLink] {
    guard !modes.still, let set = setOf(to) else { return l }; let all = defs(set), now = Self.variant(title(to)), was = Self.variant(title(old))
    return l.filter { k in if let a = axis(k, set, all), let v = was.first(where: { $0.0 == a }), now.contains(where: { $0 == v }) { return true }; guard let a = axis(k, set, all), let g = k.to else { return true }; guard let v = modes.worth(g, at: n).flatMap(Self.value).flatMap({ matching($0, a, set) }) else { return false }; return now.contains { $0.0 == a && $0.1 == v } } }
  /// Writes the links of a copy, in both of the lists that Figma keeps them in: on its record and beside its own changes, or in what the copy around it says.
  func write(_ l: [VariantLink], to n: Node, shows main: Int) throws {
    func maps(_ f: [String: Data]) throws -> [String: Data?] { var out: [String: Data?] = [:]
      for m in Self.maps where knows("NodeChange", m) { guard f[m] != nil || !l.isEmpty else { continue }; let d = f[m] ?? Data([0]); var all = try items("VariableDataMapEntry", fields("VariableDataMap", d)["entries"]); let had = all.count
        all = try all.filter { try fields("VariableDataMapEntry", $0)["variableField"].map { try read($0) { try $0.varuint() } } != Self.variants }; if l.isEmpty, all.count == had { continue }; if !l.isEmpty { all.append(try variantEntry(l)) }
        out[m] = .some(all.isEmpty ? nil : try rewrite("VariableDataMap", d, ["entries": encoded(list: all)])) }
      return out }
    if n.insideInstance { let at = try spot(n)
      try relist(at.host.index) { a, _ in let f = try a.filter { $0.path == at.path }.reduce(into: [String: Data]()) { $0.merge(try fields("NodeChange", $1.data)) { $1 } }; var ch = try maps(f)
        // Without a link of its own it says which variant it shows, or that of the component around it would count again.
        if l.isEmpty, try said(own(n.index)) != nil || f["overriddenSymbolID"] != nil { ch["overriddenSymbolID"] = encoded(guid: guid(of: main)) }; if !ch.isEmpty { try set(&a, at.path, ch) } }
      return }
    let names = try selves(main)
    try relist(n.index) { a, _ in let mine = a.filter { names.contains($0.path) }, first = try mine.first { try fields("NodeChange", $0.data)["overrideLevel"] == nil }; for e in mine where e.path != first?.path { let ch = try maps(fields("NodeChange", e.data)).filter { _ in l.isEmpty }; if !ch.isEmpty { try set(&a, e.path, ch) } }
      let ch = try maps(first.map { try fields("NodeChange", $0.data) } ?? [:]); if !ch.isEmpty { try set(&a, first?.path ?? [key(main)], ch) } }
    let ch = try maps(own(n.index)); if !ch.isEmpty { try patch(n.index, ch) } }
  private func variantEntry(_ l: [VariantLink]) throws -> Data {
    func data(_ v: [String: Data?], _ type: String, _ resolved: String) throws -> Data { try rewrite("VariableData", Data([0]), ["value": rewrite("VariableAnyValue", Data([0]), v), "dataType": enumeration("VariableDataType", type), "resolvedDataType": enumeration("VariableResolvedDataType", resolved)]) }
    let map = try data(["mapValue": rewrite("VariableMap", Data([0]), ["values": encoded(list: l.map(\.raw))])], "MAP", "MAP")
    let all = try data(["expressionValue": rewrite("Expression", Data([0]), ["expressionFunction": enumeration("ExpressionFunction", "RESOLVE_VARIANT"), "expressionArguments": encoded(list: [map])])], "EXPRESSION", "SYMBOL_ID")
    return try rewrite("VariableDataMapEntry", Data([0]), ["variableData": all, "variableField": encoded(Self.variants)]) }
}
