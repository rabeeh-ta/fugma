import Foundation
import CoreGraphics

/// Finds every link to a variable in the bytes of records, stepping over whatever can't hold one. Nothing is decoded and no layer is built.
final class LinkWalk {
  struct Link { var from: Int, to: Int, id: GUID, part: Int32, atom: Int32 }
  /// One thing a copy says about a layer in it, with where its path stands.
  struct Part { var path: Range<Int>?, whole: Range<Int> }
  /// What one record holds. Used again for the next one.
  struct Found { var links: [Link] = [], parts: [Part] = [], atoms: [(at: Range<Int>, def: Int)] = [], modes: [Range<Int>] = [], style = false, symbol: GUID?
    /// Components shown in place of others.
    var swaps: [GUID] = []
    mutating func clear() { links.removeAll(keepingCapacity: true); parts.removeAll(keepingCapacity: true); atoms.removeAll(keepingCapacity: true); modes.removeAll(keepingCapacity: true); style = false; symbol = nil; swaps.removeAll(keepingCapacity: true) } }
  private enum Mark: UInt8 { case none, overrides, drawn, path, style, symbol, swap, given, links, modes }
  private struct Turn { var op = Plan.Op(), into: Int32 = -1, mark = Mark.none, ok = false }
  private let plan: Plan, table: [[Turn]], isMessage: [Bool], linkDef: Int, node: Int, modeDef: Int, atomDefs: Set<Int>, guidField: Int, refField: Int, refDef: Int, keyField: Int, versionField: Int, givenDef: Int, givenField: Int, keys: [UInt64: GUID], twins: [UInt64: [UInt64: GUID]]
  static func hash(_ s: String) -> UInt64 { s.utf8.reduce(14695981039346656037) { ($0 ^ UInt64($1)) &* 1099511628211 } }
  /// nil when the file has no variables.
  init?(_ s: Schema, keys k: [String: GUID], _ more: [String: [(version: String, id: GUID)]] = [:]) {
    guard let v = s.index["VariableID"], let n = s.index["NodeChange"], let g = s.defs[v].id("guid") else { return nil }
    plan = s.plan; givenDef = s.index["ComponentPropValue"] ?? -1; givenField = givenDef < 0 ? -1 : s.defs[givenDef].id("guidValue") ?? -1; linkDef = v; node = n; modeDef = s.index["VariableModeBySetMap"] ?? -1; guidField = g; refField = s.defs[v].id("assetRef") ?? -1; refDef = s.index["AssetRef"] ?? -1; keyField = refDef < 0 ? -1 : s.defs[refDef].id("key") ?? -1; versionField = refDef < 0 || more.isEmpty ? -1 : s.defs[refDef].id("version") ?? -1
    keys = Dictionary(k.map { (Self.hash($0.key), $0.value) }, uniquingKeysWith: { a, _ in a }); twins = Dictionary(more.map { (Self.hash($0.key), Dictionary($0.value.map { (Self.hash($0.version), $0.id) }, uniquingKeysWith: { a, _ in a })) }, uniquingKeysWith: { a, _ in a }); atomDefs = Set(["Paint", "Effect"].compactMap { s.index[$0] })
    var holds = Set([v, modeDef]), more = true; while more { more = false; for (i, d) in s.defs.enumerated() where !holds.contains(i) && d.kind != .enumeration && d.fields.contains(where: { holds.contains($0.type) }) { holds.insert(i); more = true } }
    isMessage = s.defs.map { $0.kind == .message }
    table = s.defs.enumerated().map { i, d in guard d.kind != .enumeration, holds.contains(i) else { return [] }
      func turn(_ f: Field) -> Turn { var o = s.plan.one(f.type); o.array = f.isArray; let m: Mark = switch (d.name, f.name) { case ("SymbolData", "symbolOverrides"): .overrides; case ("SymbolData", "symbolID"): .symbol; case ("NodeChange", "derivedSymbolData"): .drawn; case ("NodeChange", "guidPath"): .path; case ("NodeChange", "styleType"): .style; case ("NodeChange", "overriddenSymbolID"): .swap; case ("ComponentPropAssignment", "value"): .given; default: .none }
        return Turn(op: o, into: holds.contains(f.type) ? Int32(f.type) : -1, mark: m, ok: true) }
      if d.kind == .structure { return d.fields.map(turn) }; return d.byID.map { $0.map(turn) ?? Turn() } } }

  /// `drawn`: also what was worked out for the layers in copies, which repeats links that are said elsewhere.
  func read(_ base: Plan.Ptr, _ at: Range<Int>, drawn: Bool, _ out: inout Found) throws { out.clear(); var p = base + at.lowerBound; try message(node, &p, base + at.upperBound, base, 0, 0, -1, drawn, &out) }
  private func message(_ def: Int, _ p: inout Plan.Ptr, _ end: Plan.Ptr, _ base: Plan.Ptr, _ depth: Int, _ part: Int32, _ atom: Int32, _ drawn: Bool, _ out: inout Found) throws {
    guard depth < Plan.maxDepth else { throw FigError.badSchema("nesting") }
    try table[def].withUnsafeBufferPointer { t in
      if !isMessage[def] { for f in t { try field(f, &p, end, base, depth, part, atom, drawn, &out) }; return }
      while true { let id = try Plan.varuint(&p, end); if id == 0 { return }; guard id < t.count, t[id].ok else { throw FigError.unknownField("", id) }; try field(t[id], &p, end, base, depth, part, atom, drawn, &out) } } }
  @inline(__always) private func field(_ f: Turn, _ p: inout Plan.Ptr, _ end: Plan.Ptr, _ base: Plan.Ptr, _ depth: Int, _ part: Int32, _ atom: Int32, _ drawn: Bool, _ out: inout Found) throws {
    guard f.into >= 0, drawn || f.mark != .drawn else {
      if f.mark != .none, f.mark != .drawn { let from = p; p = try plan.skip(f.op, p, end)
        switch f.mark { case .path: if part > 0, out.parts[Int(part) - 1].path == nil { out.parts[Int(part) - 1].path = from - base..<p - base }
        case .style: var q = from; if depth == 0, try Plan.varuint(&q, end) != 0 { out.style = true }
        case .symbol: var q = from; let a = try Plan.varuint(&q, end); out.symbol = GUID(a & 0xffffffff) << 32 | GUID(try Plan.varuint(&q, end) & 0xffffffff)
        case .swap: var q = from; let a = try Plan.varuint(&q, end); out.swaps.append(GUID(a & 0xffffffff) << 32 | GUID(try Plan.varuint(&q, end) & 0xffffffff))
        case .given: var q = from; while givenField >= 0 { let id = try Plan.varuint(&q, end); if id == 0 { break }; if id == givenField { let a = try Plan.varuint(&q, end); out.swaps.append(GUID(a & 0xffffffff) << 32 | GUID(try Plan.varuint(&q, end) & 0xffffffff)); break }; q = try plan.skip(plan.op(givenDef, id), q, end) }
        default: break }; return }
      p = try plan.skip(f.op, p, end); return }
    let n = f.op.array ? try Plan.varuint(&p, end) : 1; guard n <= end - p else { throw FigError.truncated }; let into = Int(f.into)
    for _ in 0..<n { let from = p
      if into == linkDef { let g = try link(&p, end); if let g { out.links.append(.init(from: from - base, to: p - base, id: g, part: part, atom: atom)) } }
      else if into == modeDef { p = try plan.value(plan.one(into), p, end, 0); out.modes.append(from - base..<p - base) }
      else if f.mark == .overrides { out.parts.append(.init(path: nil, whole: 0..<0)); let k = out.parts.count; try message(into, &p, end, base, depth + 1, Int32(k), atom, drawn, &out); out.parts[k - 1].whole = from - base..<p - base }
      else if atom < 0, atomDefs.contains(into) { let k = out.atoms.count, links = out.links.count; out.atoms.append((0..<0, into)); try message(into, &p, end, base, depth + 1, part, Int32(k), drawn, &out); if out.links.count == links { out.atoms.removeLast() } else { out.atoms[k].at = from - base..<p - base } }
      else { try message(into, &p, end, base, depth + 1, part, atom, drawn, &out) } } }
  /// The variable a link leads to. Nil when it isn't in this file.
  private func link(_ p: inout Plan.Ptr, _ end: Plan.Ptr) throws -> GUID? {
    var g: GUID?
    while true { let id = try Plan.varuint(&p, end); if id == 0 { return g }
      if id == guidField { let a = try Plan.varuint(&p, end); g = GUID(a & 0xffffffff) << 32 | GUID(try Plan.varuint(&p, end) & 0xffffffff); continue }
      guard id == refField, refDef >= 0 else { p = try plan.skip(plan.op(linkDef, id), p, end); continue }
      var key: UInt64?, version: UInt64?; defer { if g == nil, let key { g = version.flatMap { twins[key]?[$0] } ?? keys[key] } }
      while true { let k = try Plan.varuint(&p, end); if k == 0 { break }; guard k == keyField || k == versionField else { p = try plan.skip(plan.op(refDef, k), p, end); continue }
        var h: UInt64 = 14695981039346656037; while true { guard p < end else { throw FigError.truncated }; let b = p.pointee; p += 1; if b == 0 { break }; h = (h ^ UInt64(b)) &* 1099511628211 }; if k == keyField { key = h } else { version = h } } } }
}

/// How much something is used.
public struct UseCount: Equatable, Sendable {
  /// Layers on the pages that follow it themselves, a copy of a component counting as one layer. And layers inside copies that were given it there.
  public var layers = 0, changes = 0
  /// The same on the page out of sight, where files keep the components of libraries.
  public var away = 0
  /// Styles and other variables that take their value from it.
  public var styles = 0, variables = 0
  public var onPages: Int { layers + changes }
  public var none: Bool { self == UseCount() }
  static func += (a: inout UseCount, b: UseCount) { a.add(b, 1) }
  mutating func add(_ b: UseCount, _ k: Int) { layers += b.layers * k; changes += b.changes * k; away += b.away * k; styles += b.styles * k; variables += b.variables * k }
}
/// Uses of variables and of their sets. A layer that uses several variables of one set counts once for the set.
public struct UseTally: Equatable, Sendable { public internal(set) var variables: [GUID: UseCount] = [:], sets: [GUID: UseCount] = [:]
  mutating func add(_ o: UseTally, _ k: Int = 1) { for (g, c) in o.variables { variables[g, default: .init()].add(c, k) }; for (g, c) in o.sets { sets[g, default: .init()].add(c, k) } }
  public subscript(g: GUID) -> UseCount { variables[g] ?? .init() }
  public func ofSet(_ g: GUID) -> UseCount { sets[g] ?? .init() } }
/// One place that uses a variable.
public struct VariableUse: Sendable {
  /// The layer, or the copy on the page that says it about a layer inside. `path` leads to that one, by the keys of the layers.
  public let record: Int, page: Int?; let path: [GUID]
  public var inCopy: Bool { !path.isEmpty } }
/// What was counted in the file as it was opened. Only records that changed since are read again.
final class UseShelf: @unchecked Sendable { private let lock = NSLock(); private var base: UseTally?; var first: UseTally? { get { lock.lock(); defer { lock.unlock() }; return base } set { lock.lock(); base = newValue; lock.unlock() } } }

/// A look through all records of the file for links to variables, on several cores and without holding the document.
public final class VariableSearch: @unchecked Sendable {
  private let message: Data, starts: Spans, types: [Int32], extra: [Int: Int], sets: [GUID: GUID], shelf: UseShelf, symbolKeys: SymbolKeys, variable: Int, set: Int, schema: Schema
  /// Which page each record is on: its number in the list, -1 for the pages out of sight.
  let page: [Int16], pages: [Int]
  /// What was changed by then.
  let edits: [Int: Data], walk: LinkWalk?
  var records: Int { starts.count }; func isVariable(_ i: Int) -> Bool { let k = type(i); return k == variable || k == set }
  /// Needs the document, see `Engine.shared`. `pause` lets others in.
  public init(_ s: Scene, _ pause: () -> Void = {}) {
    message = s.doc.message; starts = s.doc.nodes; types = s.doc.columns.type; edits = s.doc.edits; walk = LinkWalk(s.doc.schema, keys: s.varKeys, s.twins); shelf = s.modes.uses; pages = s.pages; schema = s.doc.schema
    func type(_ n: String) -> Int { s.typeNames.first { $0.value == n }?.key ?? -1 }; variable = type("VARIABLE"); set = type("VARIABLE_SET"); let symbol = type("SYMBOL")
    var more: [Int: Int] = [:]; for i in edits.keys where i >= types.count { more[i] = s.heads[i].type }; extra = more
    var of: [GUID: GUID] = [:]; for (n, i) in s.records(of: "VARIABLE").enumerated() { let g = s.guid(of: i); if n % 32 == 0 { pause() }; if let h = s.modes.variable(g)?.set { of[g] = h } }; sets = of
    let n = s.heads.count; var at = [Int16](repeating: -3, count: n); for (k, p) in s.pages.enumerated() { at[p] = Int16(k) }; var way: [Int] = []
    for i in 0..<n where at[i] == -3 { if i % 8192 == 0 { pause() }; way.removeAll(keepingCapacity: true); var k: Int? = i; while let q = k, at[q] == -3, way.count < 4096 { at[q] = -1; way.append(q); k = s.parent(q) }; if let q = k, at[q] >= 0 { for w in way { at[w] = at[q] } } }
    page = at; symbolKeys = SymbolKeys(s, symbol) }

  private func type(_ i: Int) -> Int { i < types.count ? Int(types[i]) : extra[i] ?? -1 }
  /// Runs `f` for records side by side, each lot with its own `T`, and puts these together.
  func each<T>(_ l: Range<Int>, _ start: @escaping () -> T, _ f: @escaping (Int, Plan.Ptr, Range<Int>, inout T, inout LinkWalk.Found) -> Void) -> [T] {
    let lots = min(max(l.count / 512, 1), 64); var out = [T?](repeating: nil, count: lots); guard !l.isEmpty else { return [] }
    message.withUnsafeBytes { raw in guard let b = raw.bindMemory(to: UInt8.self).baseAddress else { return }
      out.withUnsafeMutableBufferPointer { o in nonisolated(unsafe) let o = o, b = b, f = f, start = start
        DispatchQueue.concurrentPerform(iterations: lots) { k in autoreleasepool { var t = start(), found = LinkWalk.Found()
          for i in l.lowerBound + l.count * k / lots..<l.lowerBound + l.count * (k + 1) / lots { f(i, b, self.starts[i], &t, &found) }; o[k] = t } } } }
    return out.compactMap { $0 } }
  private func tell(_ i: Int, _ b: Plan.Ptr, _ at: Range<Int>, _ t: inout UseTally, _ f: inout LinkWalk.Found, by: [GUID: GUID]? = nil) {
    let sets = by ?? sets, k = type(i); guard k != set, let walk, (try? walk.read(b, at, drawn: false, &f)) != nil, !f.links.isEmpty else { return }
    let isVariable = k == variable, shown = i < page.count && page[i] >= 0
    // A copy also speaks of itself in its list of changes. That is the same layer.
    for n in f.links.indices where f.links[n].part > 0 { if mine(f, Int(f.links[n].part) - 1, b) { f.links[n].part = 0 } }
    var from = 0, seen: [GUID] = [], homes: [GUID] = []; let l = f.links.contains { $0.part == 0 } && f.links.contains { $0.part > 0 } ? f.links.sorted { $0.part < $1.part } : f.links
    while from < l.count { let part = l[from].part; seen.removeAll(keepingCapacity: true); homes.removeAll(keepingCapacity: true)
      while from < l.count, l[from].part == part { let g = l[from].id; from += 1; if !seen.contains(g) { seen.append(g); if let h = sets[g], !homes.contains(h) { homes.append(h) } } }
      func add(_ c: inout UseCount) { if isVariable { c.variables += 1 } else if f.style { c.styles += 1 } else if !shown { c.away += 1 } else if part == 0 { c.layers += 1 } else { c.changes += 1 } }
      for g in seen { add(&t.variables[g, default: .init()]) }; for h in homes { add(&t.sets[h, default: .init()]) } } }
  private func path(_ f: LinkWalk.Found, _ k: Int, _ b: Plan.Ptr) -> [GUID] {
    guard let r = f.parts[k].path else { return [] }; var q = Reader(b, count: r.upperBound, pos: r.lowerBound), out: [GUID] = []; guard let d = schema.index["GUIDPath"], let id = schema.defs[d].id("guids") else { return [] }
    while let n = try? q.varuint(), n != 0 { if n == id { out = (try? q.list { try $0.guid() }) ?? [] } else { guard (try? q.skip(schema.plan, schema.plan.op(d, n))) != nil else { break } } }; return out }
  private func mine(_ f: LinkWalk.Found, _ k: Int, _ b: Plan.Ptr) -> Bool { let p = path(f, k, b); return p.isEmpty || p.count == 1 && f.symbol.map { p[0] == $0 || p[0] == symbolKeys[$0] } ?? false }

  /// Everything in the file. The first time all of it is read, later only what changed since.
  public func count() -> UseTally {
    guard walk != nil else { return UseTally() }; var all: UseTally
    if let f = shelf.first { all = f } else { all = UseTally(); for t in each(0..<starts.count, UseTally.init, { [self] i, b, r, t, f in tell(i, b, r, &t, &f) }) { all.add(t) }; shelf.first = all }
    var was = UseTally(), now = UseTally(), f = LinkWalk.Found()
    message.withUnsafeBytes { raw in let b = raw.bindMemory(to: UInt8.self).baseAddress!; for i in edits.keys where i < starts.count { tell(i, b, starts[i], &was, &f) } }
    for (i, d) in edits where !d.isEmpty { d.withUnsafeBytes { raw in tell(i, raw.bindMemory(to: UInt8.self).baseAddress!, 0..<raw.count, &now, &f) } }
    all.add(was, -1); all.add(now); all.variables = all.variables.filter { !$0.value.none }; all.sets = all.sets.filter { !$0.value.none }; return all }
  /// How much variables taken together are used, a layer with several of them counting once: `by` says which lot each belongs to. `only`: on this page.
  func count(by: [GUID: GUID], on only: Int? = nil) -> [GUID: UseCount] {
    guard walk != nil else { return [:] }; func fits(_ i: Int) -> Bool { only.map { i < page.count && Int(page[i]) == $0 } ?? true }; var all = UseTally(), f = LinkWalk.Found()
    for t in each(0..<starts.count, UseTally.init, { [self] i, b, r, t, f in if edits[i] == nil, fits(i) { tell(i, b, r, &t, &f, by: by) } }) { all.add(t) }
    for (i, d) in edits where !d.isEmpty && fits(i) { d.withUnsafeBytes { raw in tell(i, raw.bindMemory(to: UInt8.self).baseAddress!, 0..<raw.count, &all, &f, by: by) } }; return all.sets }
  /// The layers on pages that use any of these, in the order of the file.
  public func find(_ ids: Set<GUID>) -> [VariableUse] {
    func look(_ i: Int, _ b: Plan.Ptr, _ r: Range<Int>, _ o: inout [VariableUse], _ f: inout LinkWalk.Found) {
      let k = type(i); guard k != set, k != variable, i < page.count, page[i] >= 0, let walk, (try? walk.read(b, r, drawn: false, &f)) != nil, !f.style else { return }; var last: Int32 = -1, own = false
      for l in f.links where ids.contains(l.id) && l.part != last { last = l.part; let own0 = l.part == 0 || mine(f, Int(l.part) - 1, b); if own0 { if own { continue }; own = true }; o.append(.init(record: i, page: Int(page[i]), path: own0 ? [] : path(f, Int(l.part) - 1, b))) } }
    var out = each(0..<starts.count, { [VariableUse]() }) { [self] i, b, r, o, f in if edits[i] == nil { look(i, b, r, &o, &f) } }.flatMap { $0 }, f = LinkWalk.Found()
    for (i, d) in edits.sorted(by: { $0.key < $1.key }) where !d.isEmpty { d.withUnsafeBytes { raw in look(i, raw.bindMemory(to: UInt8.self).baseAddress!, 0..<raw.count, &out, &f) } }; return out }

  /// For every record that links to variables: what `f` makes of it, or nil to leave it. Variables themselves are left out.
  func rewrite(on only: Int?, _ f: @escaping (Int, Plan.Ptr, Range<Int>, LinkWalk.Found) throws -> Data?) throws -> [Int: Data] {
    typealias Lot = (l: [(Int, Data)], e: Error?)
    func go(_ i: Int, _ b: Plan.Ptr, _ r: Range<Int>, _ o: inout Lot, _ q: inout LinkWalk.Found) {
      let k = type(i); guard o.e == nil, k != set, k != variable, i < page.count, only == nil || Int(page[i]) == only, let walk else { return }
      do { try walk.read(b, r, drawn: true, &q); guard !q.links.isEmpty || !q.modes.isEmpty else { return }; if let d = try autoreleasepool(invoking: { try f(i, b, r, q) }) { o.l.append((i, d)) } } catch { o.e = error } }
    var out: [Int: Data] = [:]; for t in each(0..<starts.count, { Lot([], nil) }, { [self] i, b, r, o, q in if edits[i] == nil { go(i, b, r, &o, &q) } }) { if let e = t.e { throw e }; for (i, d) in t.l { out[i] = d } }
    var o = Lot([], nil), q = LinkWalk.Found(); for (i, d) in edits where !d.isEmpty { d.withUnsafeBytes { raw in go(i, raw.bindMemory(to: UInt8.self).baseAddress!, 0..<raw.count, &o, &q) } }; if let e = o.e { throw e }; for (i, d) in o.l { out[i] = d }; return out }
}
/// By which key copies speak of a component, where that isn't its id.
final class SymbolKeys { private var by: [GUID: GUID] = [:]
  init(_ s: Scene, _ type: Int) {
    let l = (0..<s.doc.nodes.count).filter { Int(s.doc.columns.type[$0]) == type }; guard let d = s.doc.schema.index["NodeChange"], let id = s.doc.schema.defs[d].id("overrideKey"), !l.isEmpty else { return }; let plan = s.doc.schema.plan, nodes = s.doc.nodes
    var out = [GUID?](repeating: nil, count: l.count)
    s.doc.message.withUnsafeBytes { raw in let b = raw.bindMemory(to: UInt8.self).baseAddress!; out.withUnsafeMutableBufferPointer { o in nonisolated(unsafe) let o = o, b = b
      let lots = min(16, l.count); DispatchQueue.concurrentPerform(iterations: lots) { t in for k in l.count * t / lots..<l.count * (t + 1) / lots { let r = nodes[l[k]]; var q = Reader(b, count: r.upperBound, pos: r.lowerBound); while let n = try? q.varuint(), n != 0 { if n == id { o[k] = try? q.guid(); break }; guard (try? q.skip(plan, plan.op(d, n))) != nil else { break } } } } } }
    for (i, k) in zip(l, out) { if let k, k != .max { by[s.doc.columns.guid[i]] = k } } }
  subscript(g: GUID) -> GUID? { by[g] } }

extension Scene {
  /// The layers on this page that some uses speak of, up to `most`. Contents of copies are built where they are needed. Needs the document.
  public func layers(_ l: [VariableUse], on page: Node, most: Int = 2000, _ pause: () -> Void = {}) -> [Node] {
    var out: [Node] = [], known: [Int: Node] = [page.index: page]
    func node(_ i: Int) -> Node? { if let n = known[i] { return n }; guard let up = parent(i), let p = node(up) else { return nil }; for c in p.children { known[c.index] = c }; return known[i] }
    for (n, u) in l.enumerated() where u.page.map({ pages.indices.contains($0) && pages[$0] == page.index }) ?? false { if n % 16 == 0 { pause() }; guard out.count < most else { break }
      guard let h = node(u.record) else { continue }; if u.path.isEmpty { out.append(h); continue }; if let k = inside(h, u.path) { out.append(k) } }
    return out }
  /// The layer in a copy that a path leads to.
  private func inside(_ host: Node, _ path: [GUID]) -> Node? {
    var at = host
    for g in path { var todo = at.children, hit: Node?; while let n = todo.popLast() { if (try? key(n)) == g { hit = n; break }; if n.p.type != "INSTANCE" { todo += n.children } }; guard let hit else { return nil }; at = hit }
    return at }
  /// The way down from the page to a record, for opening its page there.
  public func way(to i: Int) -> [Int] { var out = [i], k = i; while out.count < 512, let up = parent(k), kind(up) != "CANVAS" { out.insert(up, at: 0); k = up }; return out }
}
