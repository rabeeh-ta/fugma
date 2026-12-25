import Foundation

/// Whole groups of variables, several variables at once, and variables that go to another collection or file.
extension Modes {
  /// The path without its last part, and that last part. "a/b/c" is "a/b" and "c".
  public static func split(_ path: String) -> (up: String, last: String) { guard let k = path.lastIndex(of: "/") else { return ("", path) }; return (String(path[..<k]), String(path[path.index(after: k)...])) }
  private static func join(_ a: String, _ b: String) -> String { a.isEmpty ? b : b.isEmpty ? a : a + "/" + b }
  private static func free(_ n: String, _ taken: inout Set<String>) -> String { var t = n, k = 2; while !taken.insert(t).inserted { t = "\(n) \(k)"; k += 1 }; return t }
  private func inside(_ path: String, _ set: GUID) -> [(id: GUID, i: Int, v: Variable)] { members(set).filter { $0.v.name.hasPrefix(path + "/") } }
  /// Whether something in a set is called this, or is in a group called this.
  private func holds(_ path: String, _ set: GUID) -> Bool { members(set).contains { $0.v.name == path || $0.v.name.hasPrefix(path + "/") } }
  private func freeGroup(_ path: String, _ set: GUID) -> String { var t = path, k = 2; while holds(t, set) { t = "\(path) \(k)"; k += 1 }; return t }

  // MARK: Groups
  /// Takes one part out of the names: what was in the group is beside it then, and groups inside it stay groups. A name that is taken gets a number.
  public func ungroup(_ path: String, in set: GUID) throws -> Step {
    _ = try home(set); let l = inside(path, set), ids = Set(l.map(\.id)), up = Self.split(path).up; var taken = Set(members(set).filter { !ids.contains($0.id) }.map(\.v.name))
    return try rename(Dictionary(uniqueKeysWithValues: l.map { ($0.id, Self.free(Self.join(up, String($0.v.name.dropFirst(path.count + 1))), &taken)) })) }
  /// The same group again behind it. What followed a variable of the group follows the new one.
  public func duplicate(group path: String, in set: GUID) throws -> (Step, String) {
    _ = try home(set); let l = inside(path, set), to = freeGroup(path, set); guard let last = l.last else { return (Step(), path) }; let new = Dictionary(uniqueKeysWithValues: l.map { ($0.id, nextID()) })
    let (s, _) = try add(l.map { x in try New(to + x.v.name.dropFirst(path.count), x.v.kind, modes(of: set).map { q in x.v.values.first { $0.mode == q.id }.map { moved($0.value, new) } }, note: x.v.note, id: new[x.id]).with(extras(x.i)) }, to: set, after: last.id); return (s, to) }
  /// Links that lead into a copied group lead to its copy.
  private func moved(_ v: Value, _ new: [GUID: GUID]) -> Value {
    switch v { case .link(let to): return .link(new[to] ?? to)
    case .formula(let f): guard let t = f.tint, v.leads.contains(where: { new[$0] != nil }) else { return v }; return .formula(.tint(moved(t.color, new), moved(t.percent, new)))
    default: return v } }
  /// Puts variables in a new group, inside the groups that all of them are in already.
  public func group(_ l: [GUID], _ name: String = "New group") throws -> (Step, String) {
    let all = try l.map { try mine($0) }; guard let set = all.first?.v.set else { return (Step(), "") }
    var up = Self.split(all[0].v.name).up; for m in all { while !up.isEmpty, !m.v.name.hasPrefix(up + "/") { up = Self.split(up).up } }
    let to = freeGroup(Self.join(up, name), set); return (try rename(Dictionary(uniqueKeysWithValues: Swift.zip(l, all).map { ($0, to + "/" + $1.v.name.dropFirst(up.isEmpty ? 0 : up.count + 1)) })), to) }
  /// Puts a group somewhere else in its set: inside `up` ("" is beside all groups), in front of what `before` names, or at the end of what is there.
  public func move(group path: String, into up: String, before: String?, in set: GUID) throws -> (Step, String) {
    let l = inside(path, set); guard !l.isEmpty, up != path, !up.hasPrefix(path + "/"), before != path else { return (Step(), path) }; _ = try home(set)
    let old = Self.split(path), to = up == old.up ? path : freeGroup(Self.join(up, old.last), set), ids = Set(l.map(\.id)), rest = members(set).filter { !ids.contains($0.id) }
    func has(_ n: String, _ p: String) -> Bool { p.isEmpty || n.hasPrefix(p + "/") }
    let after: GUID? = if let b = before, let k = rest.firstIndex(where: { has($0.v.name, b) }) { k > 0 ? rest[k - 1].id : nil } else { rest.last { has($0.v.name, up) }?.id ?? rest.last?.id }
    let s = try scene.recorded { if to != path { _ = try rename(Dictionary(uniqueKeysWithValues: l.map { ($0.id, to + $0.v.name.dropFirst(path.count)) })) }; _ = try move(l.map(\.id), after: after) }; return (s, to) }

  // MARK: Several at once
  /// Several changes as one step.
  public func recorded(_ f: () throws -> Void) throws -> Step { try scene.recorded { try f() } }
  /// The same variables again under free names, behind the last of them. They hold what the first ones hold.
  public func duplicate(_ l: [GUID]) throws -> (Step, [GUID]) {
    if l.count == 1 { let r = try duplicate(l[0]); return (r.0, [r.1]) }
    let all = try l.map { try mine($0) }; guard let set = all.first?.v.set else { return (Step(), []) }; let order = members(set), last = order.last { l.contains($0.id) }?.id; var taken = Set(order.map(\.v.name))
    return try add(all.map { m in try New(Self.free(m.v.name, &taken), m.v.kind, modes(of: set).map { q in m.v.values.first { $0.mode == q.id }?.value }, note: m.v.note).with(extras(m.i)) }, to: set, after: last) }

  /// A variable on its way somewhere else, with all it takes to make it again there.
  public struct Copied: Sendable {
    let id: GUID; public let name: String, kind: Kind; let note: String, details: Details?, modes: [String], values: [Value?], shown: [Value?], ends: [GUID: End] }
  /// What a link leads to, in words another file understands.
  struct End: Sendable { let key: String?, set: String, name: String, kind: Kind }
  func key(_ g: GUID) -> String? { scene.byGUID[g].flatMap { try? scene.own($0)["key"] }.flatMap { try? scene.read($0) { try $0.string() } }.flatMap { $0.isEmpty ? nil : $0 } }
  public func copied(_ l: [GUID]) -> [Copied] {
    l.compactMap { g in guard let v = variable(g), !v.gone, let set = v.set else { return nil }; let m = modes(of: set), values = m.map { q in v.values.first { $0.mode == q.id }?.value }
      let ends = Set(values.compactMap { $0 }.flatMap(\.leads)).reduce(into: [GUID: End]()) { o, to in if let x = variable(to) { o[to] = End(key: key(to), set: x.set.flatMap(name) ?? "", name: x.name, kind: x.kind) } }
      return Copied(id: g, name: v.name, kind: v.kind, note: v.note, details: details(g), modes: m.map(\.name), values: values, shown: m.map { shown(g, set: set, mode: $0.id) }, ends: ends) } }
  /// Makes copied variables in a set. A value goes to the mode of the same name, else to the one in the same place, else the first value counts.
  /// `here`: they come from this file, so what they follow stays. From another file they follow what came along, what has the same key or the same name in a collection of the same name, and else hold the value they had.
  public func paste(_ l: [Copied], here: Bool, to set: GUID, after: [GUID] = []) throws -> (Step, [GUID]) {
    _ = try home(set); let to = modes(of: set), new = Dictionary(l.map { ($0.id, nextID()) }, uniquingKeysWith: { a, _ in a }); var taken = Set(members(set).map(\.v.name)), known: [String: GUID]?, named: [String: GUID] = [:]
    func look() { guard known == nil else { return }; var k: [String: GUID] = [:]; for i in scene.records(of: "VARIABLE") { let g = scene.guid(of: i); guard let v = variable(g), !v.gone else { continue }; if let x = key(g) { k[x] = g }; let n = (v.set.flatMap(name) ?? "") + "\n" + v.name + "\n\(v.kind)"; if named[n] == nil { named[n] = g } }; known = k }
    func end(_ g: GUID, _ c: Copied) -> GUID? {
      if here { return variable(g).map { !$0.gone } == true ? g : nil }; if let n = new[g] { return n }; guard let e = c.ends[g] else { return nil }; look()
      return (e.key.flatMap { known?[$0] } ?? named[e.set + "\n" + e.name + "\n\(e.kind)"]).flatMap { variable($0)?.kind == e.kind ? $0 : nil } }
    func fit(_ v: Value, _ c: Copied) -> Value? {
      switch v { case .link(let g): return end(g, c).map { .link($0) }
      case .formula(let f): if here || v.leads.isEmpty { return v }; guard let t = f.tint, let a = fit(t.color, c), let b = fit(t.percent, c) else { return nil }; return .formula(.tint(a, b))
      default: return v } }
    return try add(l.map { c in
      let values: [Value?] = to.enumerated().map { k, m in let at = c.modes.firstIndex(of: m.name) ?? (c.values.indices.contains(k) ? k : 0); guard c.values.indices.contains(at) else { return nil }; return c.values[at].flatMap { fit($0, c) } ?? c.shown[at] }
      let n = New(Self.free(c.name, &taken), c.kind, values, note: c.note, id: new[c.id]); return try c.details.map { try n.with(fields($0)) } ?? n }, to: set, after: members(set).last { after.contains($0.id) }?.id) }

  // MARK: Where they are offered
  /// Whether a box is on, for the scopes a variable has.
  public static func isOn(_ code: String, _ l: [String]) -> Bool { l.contains(everywhere) || l.contains(code) || places.first { $0.code == code }?.within.map(l.contains) ?? false }
  /// The scopes after one box was turned on or off. All of them are written as "everywhere", and codes that aren't known here stay.
  public static func turned(_ code: String, _ on: Bool, _ l: [String], _ k: Kind) -> [String] {
    let places = places(for: k), tops = places.filter { $0.within == nil }.map(\.code), other = l.contains(everywhere) ? [] : l.filter { c in !places.contains { $0.code == c } }; var s = Set(l.contains(everywhere) ? tops : l); let kids = places.filter { $0.within == code }.map(\.code)
    if on { s.insert(code); s.subtract(kids) } else { s.remove(code); s.subtract(kids); if let up = places.first(where: { $0.code == code })?.within, s.remove(up) != nil { s.formUnion(places.filter { $0.within == up && $0.code != code }.map(\.code)) } }
    if let up = places.first(where: { $0.code == code })?.within, case let kin = places.filter({ $0.within == up }).map(\.code), s.isSuperset(of: kin) { s.subtract(kin); s.insert(up) }
    return s.isSuperset(of: tops) ? [everywhere] : places.map(\.code).filter(s.contains) + other }
}
