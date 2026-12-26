import Foundation

/// Which pages would look different in another mode: where layers, or components shown there, follow a variable that is worth something else in it.
public struct ModeUse: Sendable {
  struct Bag { var turns = Set<GUID>(), homes: [GUID: Int] = [:], refs = Set<GUID>()
    mutating func add(_ o: Bag) { turns.formUnion(o.turns); homes.merge(o.homes, uniquingKeysWith: +); refs.formUnion(o.refs) } }
  /// By the record of the page: the sets that make a difference there, and how many layers take a colour from which set.
  public internal(set) var pages: [Int: (turns: Set<GUID>, homes: [GUID: Int])] = [:]
  var modes: [GUID: [String]] = [:]
  /// Sets that make a difference on some page.
  public var sets: Set<GUID> { pages.values.reduce(into: []) { $0.formUnion($1.turns) } }

  /// Off the main thread. Holds the document only to prepare.
  public static func read(_ e: Engine) -> ModeUse {
    let s = e.scene, (search, turning, homes, names, comps, owner) = e.shared { p in prepare(s) { _ = p() } }
    guard !homes.isEmpty || !turning.isEmpty else { return .init() }; let bags = search.bags(turning, homes, owner); var on: [Int: [Int]] = [:]; for i in comps.values where i < search.page.count && search.page[i] >= 0 { on[Int(search.page[i]), default: []].append(i) }
    /// Everything a component shows, with the components inside it.
    func all(_ from: [Int]) -> Bag { var seen = Set(from), todo = from, out = Bag(); while let i = todo.popLast() { guard let b = bags[i] else { continue }; out.turns.formUnion(b.turns); out.homes.merge(b.homes, uniquingKeysWith: +); for g in b.refs { if let k = comps[g], seen.insert(k).inserted { todo.append(k) } } }; return out }
    var out = ModeUse(); out.modes = names; for (k, p) in search.pages.enumerated() { let b = all([p] + (on[k] ?? [])); out.pages[p] = (b.turns, b.homes) }; return out }
  private static func prepare(_ s: Scene, _ pause: () -> Void) -> (VariableSearch, [GUID: Set<GUID>], [GUID: GUID], [GUID: [String]], [GUID: Int], [Int32]) {
    let m = s.modes, turning = m.turning(pause), search = VariableSearch(s, pause); var homes: [GUID: GUID] = [:], names: [GUID: [String]] = [:], n = 0
    for i in s.records(of: "VARIABLE") { n += 1; if n % 32 == 0 { pause() }; let g = s.guid(of: i); guard let v = m.variable(g), v.kind == .color, let h = v.set else { continue }; homes[g] = h; if names[h] == nil { names[h] = m.modes(of: h).map(\.name) } }
    var comps: [GUID: Int] = [:]; for i in s.records(of: "SYMBOL") { comps[s.guid(of: i)] = i }
    // The component each record is in, or -1.
    let count = s.heads.count; var owner = [Int32](repeating: -2, count: count), way: [Int] = []; for i in comps.values { owner[i] = Int32(i) }
    for i in 0..<count where owner[i] == -2 { if i % 8192 == 0 { pause() }; way.removeAll(keepingCapacity: true); var k: Int? = i; while let q = k, owner[q] == -2, way.count < 4096 { owner[q] = -1; way.append(q); k = s.parent(q) }; if let q = k, owner[q] >= 0 { for w in way { owner[w] = owner[q] } } }
    return (search, turning, homes, names, comps, owner) }

  /// Said when a look at `mode` of these sets changed nothing in view, or only `few` layers.
  public func words(_ mode: String, _ l: Set<GUID>, on page: Int, few: Int = 0) -> String {
    let name = mode.trimmingCharacters(in: .whitespaces), a = name.first.map { "aeiouAEIOU".contains($0) } == true ? "an" : "a", p = pages[page] ?? ([], [:]), none = few == 0 && p.turns.isDisjoint(with: l), first = few > 0 ? "Only \(few.formatted()) \(few == 1 ? "layer in view has" : "layers in view have") \(a) \(name) version." : none ? "Nothing on this page has \(a) \(name) version." : "Nothing in view looks different in \(name)."
    let total = p.homes.values.reduce(0, +), one = p.homes.filter { (modes[$0.key]?.count ?? 0) == 1 }, n = one.values.reduce(0, +); if total == 0 { return none ? first + " The colors here don’t follow variables." : first }
    guard n * 2 > total else { return first }; let names = Set(one.keys.compactMap { modes[$0]?.first?.trimmingCharacters(in: .whitespaces) }), only = names.count == 1 && names.first!.isEmpty == false ? "one mode, \(names.first!)" : "only one mode"
    return first + (n == total ? " The colors here have \(only)." : " Most colors here have \(only).") }
}

extension Modes {
  /// For every variable that is worth something else in another mode: the sets that decide about it, its own or one further on.
  func turning(_ pause: () -> Void) -> [GUID: Set<GUID>] {
    var known: [GUID: Set<GUID>] = [:], out: [GUID: Set<GUID>] = [:], n = 0
    func reach(_ g: GUID, _ depth: Int) -> Set<GUID> {
      if let k = known[g] { return k }; guard depth < 16, let v = variable(g) else { return [] }; var o = Set<GUID>(); if let s = v.set, modes(of: s).count > 1 { o.insert(s) }
      for x in v.values { for to in x.value.leads { o.formUnion(reach(to, depth + 1)) } }; known[g] = o; return o }
    for i in scene.records(of: "VARIABLE") { n += 1; if n % 32 == 0 { pause() }; let g = scene.guid(of: i), l = reach(g, 0); guard !l.isEmpty else { continue }
      let t = l.filter { s in let m = modes(of: s), was = follow(g, [s: m[0].id]); return m.dropFirst().contains { !Self.near(follow(g, [s: $0.id]), was) } }; if !t.isEmpty { out[g] = t } }
    return out }
}

extension VariableSearch {
  /// What the records of each component say, and those of each page outside its components, by the record of the component or page.
  func bags(_ turning: [GUID: Set<GUID>], _ homes: [GUID: GUID], _ owner: [Int32]) -> [Int: ModeUse.Bag] {
    typealias Lot = [Int: ModeUse.Bag]
    func look(_ i: Int, _ b: Plan.Ptr, _ r: Range<Int>, _ o: inout Lot, _ f: inout LinkWalk.Found) {
      guard !isVariable(i), i < page.count, i < owner.count else { return }; let at: Int; if owner[i] >= 0 { at = Int(owner[i]) } else if page[i] >= 0 { at = pages[Int(page[i])] } else { return }
      guard let walk, (try? walk.read(b, r, drawn: false, &f)) != nil, !f.style, !(f.links.isEmpty && f.symbol == nil && f.swaps.isEmpty) else { return }
      var bag = ModeUse.Bag(), seen = Set<GUID>(); for l in f.links { if let t = turning[l.id] { bag.turns.formUnion(t) }; if let h = homes[l.id], seen.insert(h).inserted { bag.homes[h] = 1 } }
      if let s = f.symbol { bag.refs.insert(s) }; bag.refs.formUnion(f.swaps); o[at, default: .init()].add(bag) }
    var out = Lot(); for t in each(0..<records, { Lot() }, { [self] i, b, r, o, f in if edits[i] == nil { look(i, b, r, &o, &f) } }) { for (k, v) in t { out[k, default: .init()].add(v) } }
    var f = LinkWalk.Found(); for (i, d) in edits where !d.isEmpty { d.withUnsafeBytes { raw in look(i, raw.bindMemory(to: UInt8.self).baseAddress!, 0..<raw.count, &out, &f) } }; return out }
}

extension Props {
  /// Whether a layer with these values is drawn like one with those.
  public func looksLike(_ o: Props) -> Bool {
    if same(o) { return true }
    func paints(_ a: [Paint]?, _ b: [Paint]?) -> Bool { let a = a ?? [], b = b ?? []; return a.count == b.count && zip(a, b).allSatisfy { x, y in 
      if x.visible != y.visible { return false }; if !x.visible { return true }; guard x.color == y.color, x.opacity == y.opacity, x.stops.count == y.stops.count else { return false }
      return zip(x.stops, y.stops).allSatisfy { p, q in p.0 == q.0 && p.1 == q.1 } } }
    func effects(_ a: [Effect]?, _ b: [Effect]?) -> Bool { let a = a ?? [], b = b ?? []; return a.count == b.count && zip(a, b).allSatisfy { x, y in x.visible == y.visible && x.color == y.color && x.radius == y.radius && x.offset == y.offset && x.spread == y.spread && x.blend == y.blend } }
    let t = self.styleTable ?? [:], u = o.styleTable ?? [:]
    guard (visible ?? true) == (o.visible ?? true), (opacity ?? 1) == (o.opacity ?? 1), size == o.size, transform == o.transform, strokeWeight == o.strokeWeight, self.radii == o.radii else { return false }
    let s = self.sides ?? [], q = o.sides ?? []; guard s.count == q.count, Swift.zip(s, q).allSatisfy({ $0 == $1 || $0.isNaN && $1.isNaN }) else { return false }
    let a = self.lineLooks ?? [:], b = o.lineLooks ?? [:]; guard a.count == b.count, a.allSatisfy({ k, v in b[k].map { paints(v.paints, $0.paints) } ?? false }) else { return false }
    guard self.text == o.text, self.fontSize == o.fontSize, self.glyphs?.count == o.glyphs?.count, paints(fills, o.fills), paints(strokes, o.strokes), effects(self.effects, o.effects), paints(self.lineLook?.paints, o.lineLook?.paints), t.count == u.count else { return false }
    return t.allSatisfy { k, v in u[k].map { paints(v, $0) } ?? false } }
}
