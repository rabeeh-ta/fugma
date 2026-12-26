import Foundation
import CoreGraphics

/// Lets everything that follows the variables of one set follow the ones with the same names in another, all through the file or on one page.
/// Links are exchanged where they stand in the bytes of a record. The rest of it stays as it is.
/// Made with the document, `run` without it, and put in place by `Scene.apply`.
public final class VariableSwap: @unchecked Sendable {
  /// How the variables of two sets go together. By name and kind.
  public struct Match: Sendable {
    public let from: GUID, to: GUID
    /// What goes where, and the names nothing goes with. `differ`: pairs that are not worth the same in every mode with the same name.
    public let pairs: [GUID: GUID], missing: [String], differ: Int
    public var count: Int { pairs.count } }
  public let match: Match
  /// Records changed, the layers and changes in copies that followed something else, and those that still follow the old set because nothing has that name.
  public private(set) var records = 0, uses = UseCount(), left = UseCount()
  private(set) var made: [Int: Data] = [:]
  private unowned let scene: Scene; private let search: VariableSearch, only: Int?, pointers: [GUID: Data], other: Set<GUID>, stamp: Int, colours: Set<GUID>
  private let rest: Set<GUID>, homes: (from: Data, to: Data), modes: [GUID: GUID], numbers: [(to: GUID, was: Modes.Value)]
  private var slow = Set<Int>(); private let lock = NSLock()

  /// `page`: only the layers on this one, by its record. Needs the document.
  public init(_ s: Scene, _ m: Match, page: Int? = nil, _ pause: () -> Void = {}) throws {
    guard !m.pairs.isEmpty else { throw Refusal(message: "Nothing in the other collection has the same name") }
    match = m; scene = s; only = try page.map { p in guard let k = s.pages.firstIndex(of: p) else { throw Refusal(message: "That page isn't there any more") }; return k }; search = VariableSearch(s, pause); stamp = s.doc.edits.count
    var p: [GUID: Data] = [:], d = Set<GUID>(), c = Set<GUID>(), n: [(GUID, Modes.Value)] = []; let l = s.modes, a = l.modes(of: m.from), b = l.modes(of: m.to); var by: [GUID: GUID] = [:]
    for x in a { by[x.id] = b.first { Scene.alike($0.name, x.name) }?.id }; modes = by
    for (x, y) in m.pairs { if p.count % 32 == 0 { pause() }; p[x] = try l.pointer(y); guard let v = l.variable(x) else { continue }; if v.kind == .color { c.insert(x) }
      // Layers can also have an older value stored, from before a change made here.
      let stale = l.stale(x); if stale || l.differ(x, y, by) { d.insert(x); if v.kind != .color, !v.kind.isMotion, let w = l.plain(x), stale || w != l.plain(y) { n.append((y, w)) } } }
    rest = Set(l.members(m.from).map(\.id)).subtracting(m.pairs.keys); pointers = p; other = d; colours = c; numbers = n; homes = (try l.reference(m.from), try l.reference(m.to)) }

  /// Works everything out. Colours whose value differs are left to `apply`, which knows the modes around a layer.
  public func run() throws {
    made = try search.rewrite(on: only) { [self] i, base, r, f in
      var cuts: [(Range<Int>, Data)] = [], hard = false
      for l in f.links { guard let p = pointers[l.id] else { continue }; cuts.append((l.from..<l.to, p)); if l.atom >= 0, other.contains(l.id), colours.contains(l.id) { hard = true } }
      for m in f.modes { let d = Data(bytes: base + m.lowerBound, count: m.count); if let n = try choice(d) { cuts.append((m, n)) } }
      if hard { lock.lock(); slow.insert(i); lock.unlock() }; guard !cuts.isEmpty else { return nil }
      return Self.splice(base, r, cuts) } }
  static func splice(_ base: Plan.Ptr, _ r: Range<Int>, _ cuts: [(Range<Int>, Data)]) -> Data {
    var out = Data(capacity: r.count + cuts.reduce(0) { $0 + max($1.1.count - $1.0.count, 0) }), at = r.lowerBound
    for (c, d) in cuts.sorted(by: { $0.0.lowerBound < $1.0.lowerBound }) { out.append(base + at, count: c.lowerBound - at); out.append(d); at = c.upperBound }
    out.append(base + at, count: r.upperBound - at); return out }
  /// A page or frame that chose a mode for the old set chooses the one with the same name in the new set as well.
  private func choice(_ d: Data) throws -> Data? {
    let l = try scene.items("VariableModeBySetMapEntry", scene.fields("VariableModeBySetMap", d)["entries"]); var pick: GUID?
    for e in l { let f = try scene.fields("VariableModeBySetMapEntry", e); if let h = f["variableSetID"] { if same(h, homes.to) { return nil }; if same(h, homes.from), let m = f["variableModeID"] { pick = modes[try scene.read(m) { try $0.guid() }] } } }
    guard let pick else { return nil }; let e = try scene.rewrite("VariableModeBySetMapEntry", Data([0]), ["variableSetID": homes.to, "variableModeID": encoded(guid: pick)])
    return try scene.rewrite("VariableModeBySetMap", d, ["entries": encoded(list: l + [e])]) }
  /// The same set, whichever version of its library the record speaks of.
  private func same(_ a: Data, _ b: Data) -> Bool {
    if a == b { return true }; func who(_ d: Data) -> Data? { guard let f = try? scene.fields("VariableSetID", d) else { return nil }; return f["guid"] ?? f["assetRef"].flatMap { try? scene.fields("AssetRef", $0)["key"] } }
    guard let x = who(a) else { return false }; return x == who(b) }

  // MARK: Colours that are worth something else now
  /// Gives paints and shadows the new colour as well, so that programs that don't follow links show it too. A little at a time, with the document.
  public func finish(_ pause: () -> Void = {}) throws {
    var ways: [Int: [GUID: GUID]] = [:]; let picks = scene.modes
    /// The modes around a record, from the page inwards.
    func way(_ i: Int) -> [GUID: GUID] { if let w = ways[i] { return w }; var w = scene.parent(i).map { scene.kind(i) == "CANVAS" ? [:] : way($0) } ?? [:]; if let m = (try? scene.load(i))?.modes { w.merge(m) { $1 } }; ways[i] = w; return w }
    for (n, i) in slow.sorted().enumerated() { if n % 16 == 0 { pause() }; guard let new = made[i], let now = try restored(new, way(i), picks) else { continue }; made[i] = now }
    records = made.count }
  private func restored(_ d: Data, _ w: [GUID: GUID], _ l: Modes) throws -> Data? {
    guard let walk = LinkWalk(scene.doc.schema, keys: scene.varKeys, scene.twins) else { return nil }; var f = LinkWalk.Found(); let back = Dictionary(match.pairs.map { ($0.value, $0.key) }, uniquingKeysWith: { a, _ in a }); var pick = w; if let m = w[match.from], let to = modes[m], pick[match.to] == nil { pick[match.to] = to }
    return try d.withUnsafeBytes { raw in guard let b = raw.bindMemory(to: UInt8.self).baseAddress else { return nil }; try walk.read(b, 0..<raw.count, drawn: true, &f); var cuts: [(Range<Int>, Data)] = []
      for a in f.atoms { let type = scene.doc.schema.defs[a.def].name, was = Data(bytes: b + a.at.lowerBound, count: a.at.count); if let n = try type == "Paint" ? painted(was, pick, back, l) : cast(was, pick, back, l), n != was { cuts.append((a.at, n)) } }
      return cuts.isEmpty ? nil : Self.splice(b, 0..<raw.count, cuts) } }
  /// The colour a link had and has, when both are known and it is one of those that changed.
  private func pair(_ d: Data?, _ w: [GUID: GUID], _ back: [GUID: GUID], _ l: Modes) throws -> (was: [CGFloat], now: [CGFloat])? {
    guard let d, let g = try scene.read(d, { try self.scene.alias(&$0).alias }), let old = back[g], other.contains(old), case .color(let a)? = l.follow(old, w), case .color(let b)? = l.follow(g, w) else { return nil }; var was = a; if let t = l.before(old, 0) { was[3] = t }; return (was, b) }
  private func tone(_ d: Data?) throws -> [CGFloat] { try d.map { try scene.read($0) { try $0.color() } } ?? [0, 0, 0, 1] }
  private func painted(_ d: Data, _ w: [GUID: GUID], _ back: [GUID: GUID], _ l: Modes) throws -> Data? {
    let f = try scene.fields("Paint", d); var ch: [String: Data?] = [:]
    if let t = try pair(f["colorVar"], w, back, l) { var o = try f["opacity"].map { try scene.read($0) { try $0.float() } } ?? 1; let c = Modes.mix(try tone(f["color"]), t.was, t.now, &o); ch["color"] = encoded(c[0], c[1], c[2], c[3]); if f["opacity"] != nil || o != 1 { ch["opacity"] = encoded(o) } }
    if let s = f["stopsVar"], let g = f["stops"] { var vars = try scene.items("ColorStopVar", s), stops = try scene.read(g) { r in try r.list { (try $0.color(), try $0.float()) } }, hit = false
      for k in vars.indices { let v = try scene.fields("ColorStopVar", vars[k]); guard let t = try pair(v["colorVar"], w, back, l) else { continue }; hit = true; var one: CGFloat = 1
        let c = Modes.mix(try tone(v["color"]), t.was, t.now, &one); vars[k] = try scene.rewrite("ColorStopVar", vars[k], ["color": encoded(c[0], c[1], c[2], c[3])]); if stops.indices.contains(k) { stops[k].0 = Modes.mix(stops[k].0, t.was, t.now, &one) } }
      if hit { ch["stopsVar"] = encoded(list: vars); ch["stops"] = encoded(stops.count) + stops.reduce(into: Data()) { $0.append(encoded($1.0[0], $1.0[1], $1.0[2], $1.0[3], $1.1)) } } }
    return ch.isEmpty ? nil : try scene.rewrite("Paint", d, ch) }
  private func cast(_ d: Data, _ w: [GUID: GUID], _ back: [GUID: GUID], _ l: Modes) throws -> Data? {
    let f = try scene.fields("Effect", d); guard let t = try pair(f["colorVar"], w, back, l) else { return nil }; var one: CGFloat = 1; let c = Modes.mix(try tone(f["color"]), t.was, t.now, &one); return try scene.rewrite("Effect", d, ["color": encoded(c[0], c[1], c[2], c[3])]) }

  /// What is said about it afterwards, counted the way the list of sets counts: every layer once. Reads the file as it was once more, without the document.
  /// The records also go where they take no memory.
  public func tell() { made = Packing.packed(made); var by = Dictionary(uniqueKeysWithValues: rest.map { ($0, match.to) }); for g in match.pairs.keys { by[g] = match.from }; let n = search.count(by: by, on: only); uses = n[match.from] ?? .init(); left = n[match.to] ?? .init() }
  /// The file is still the one this was worked out for.
  func fits(_ s: Scene) -> Bool { s === scene && s.doc.edits.count == stamp && made.keys.allSatisfy { s.doc.edits[$0] == search.edits[$0] } }
  /// Why it can't be put in place now, asked without changing anything.
  public func refusal(_ s: Scene) -> Refusal? { !fits(s) ? Refusal(message: "Something else changed meanwhile. Try again") : made.isEmpty ? Refusal(message: "Nothing here follows that collection") : nil }
  fileprivate func keep(_ s: Step) throws { if !numbers.isEmpty { try scene.modes.keep(Dictionary(numbers.map { ($0.to, $0.was) }, uniquingKeysWith: { a, _ in a }), s); scene.modes.start() } }
}

extension Modes {
  /// How the variables of a set go with those of another. Names must be the same, apart from capitals and spaces at their ends.
  static func key(_ v: Variable) -> String { v.name.lowercased().split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "/") + " \(v.kind)" }
  public func match(_ from: GUID, _ to: GUID) -> VariableSwap.Match {
    let there = Dictionary(members(to).map { (Self.key($0.v), $0.id) }, uniquingKeysWith: { a, _ in a }); var pairs: [GUID: GUID] = [:], no: [String] = []; for m in members(from) { if let t = there[Self.key(m.v)] { pairs[m.id] = t } else { no.append(m.v.name) } }
    var by: [GUID: GUID] = [:]; let b = modes(of: to); for x in modes(of: from) { by[x.id] = b.first { Scene.alike($0.name, x.name) }?.id }
    return .init(from: from, to: to, pairs: from == to ? [:] : pairs, missing: no, differ: pairs.filter { differ($0.key, $0.value, by) }.count) }
  /// Sets a set could be exchanged for, the most names in common first. Only those with any.
  public func partners(of set: GUID) -> [(set: GUID, match: VariableSwap.Match)] {
    scene.records(of: "VARIABLE_SET").map { scene.guid(of: $0) }.filter { g in g != set && !scene.isGone(scene.byGUID[g]!) && ((try? scene.own(scene.byGUID[g]!))?["isSoftDeleted"] ?? Data([0])) == Data([0]) }.map { ($0, match(set, $0)) }.filter { $0.1.count > 0 }.sorted { ($0.1.count, $1.0) > ($1.1.count, $0.0) } }
  func differ(_ a: GUID, _ b: GUID, _ by: [GUID: GUID]) -> Bool {
    guard let s = variable(a)?.set, let t = variable(b)?.set else { return plain(a) != plain(b) }; if !Self.near(plain(a), plain(b)) { return true }
    return modes(of: s).contains { m in guard let n = by[m.id] else { return false }; return !Self.near(resolvedValue(a, [s: m.id]), resolvedValue(b, [t: n])) } }
  private func resolvedValue(_ g: GUID, _ p: [GUID: GUID]) -> Value? { follow(g, p) }
}

extension Scene {
  static func alike(_ a: String, _ b: String) -> Bool { a.trimmingCharacters(in: .whitespaces).lowercased() == b.trimmingCharacters(in: .whitespaces).lowercased() }
  /// Puts an exchange in place as one step. On the page shown, layers take their new values when it is looked at again, see `Relook`.
  public func apply(_ w: VariableSwap) throws -> Step {
    if let r = w.refusal(self) { throw r }
    return try step { s in s.wide = true; s.plain.reserveCapacity(w.made.count)
      for (i, d) in w.made { s.plain[i] = .some(doc.edits[i]); doc.edits[i] = d; cache[i] = nil; tables[i] = nil; reshaped[i] = nil }
      if let r = recorder, r !== s { r.wide = true; r.plain.merge(s.plain) { a, _ in a } }
      modes.forgetWays(); try w.keep(s) } }
}
