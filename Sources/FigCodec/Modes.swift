import Foundation
import CoreGraphics

/// What a file's variables are worth: every set of variables has modes, such as light and dark, and every page and frame can say which one it uses.
/// Without modes in use nothing here runs: `on` is all that is asked while layers are built.
/// Everything needs the document, see `Engine.sync`.
public final class Modes {
  unowned let scene: Scene
  init(_ s: Scene) { scene = s }

  // MARK: Values
  public enum Kind: Sendable { case color, number, text, bool, timing, easing }
  public enum Value: Equatable, Sendable { case color([CGFloat]), number(Double), text(String), bool(Bool), link(GUID), formula(Formula), motion(Motion) }
  struct Variable { var set: GUID?, values: [(mode: GUID, value: Value)] = [], name = "", order = "", note = "", kind = Kind.color, gone = false, library = false }
  private var variables: [GUID: Variable?] = [:], sets: [GUID: [(id: GUID, name: String)]] = [:], setKeys: [String: GUID]?

  func guid(_ d: Data?) -> GUID? { d.flatMap { try? scene.read($0) { try $0.guid() } } }
  /// A link to a variable or a set: by id in this file, or by the key it has in its library.
  func target(_ type: String, _ d: Data?) -> GUID? {
    guard let d, let f = try? scene.fields(type, d) else { return nil }; if let g = guid(f["guid"]) { return g }
    guard let a = f["assetRef"], let k = try? scene.fields("AssetRef", a)["key"], let s = try? scene.read(k, { try $0.string() }) else { return nil }; return type == "VariableSetID" ? set(key: s) : scene.varKeys[s] }
  /// Sets by the key they have in their library. Read the first time a link needs it.
  func set(key: String) -> GUID? {
    if setKeys == nil { var l: [String: GUID] = [:]; for i in scene.records(of: "VARIABLE_SET") { if let k = (try? scene.fields(i: i))?["key"], let s = try? scene.read(k, { try $0.string() }) { l[s] = scene.guid(of: i) } }; setKeys = l }
    return setKeys?[key] }
  func value(_ d: Data, _ depth: Int = 0) -> Value? {
    guard let v = try? scene.fields("VariableData", d)["value"], let f = try? scene.fields("VariableAnyValue", v) else { return nil }
    if let a = f["alias"] { return target("VariableID", a).map { .link($0) } }
    if let c = f["colorValue"] { return (try? scene.read(c) { try $0.color() }).map { .color($0) } }
    if let c = f["floatValue"] { return (try? scene.read(c) { Double(try $0.float()) }).map { .number($0) } }
    if let c = f["textValue"] { return (try? scene.read(c) { try $0.string() }).map { .text($0) } }
    if let c = f["boolValue"] { return (try? scene.read(c) { try $0.bool() }).map { .bool($0) } }
    return f["expressionValue"].map { .formula(formula($0, d, depth)) } }
  func variable(_ g: GUID) -> Variable? {
    if let v = variables[g] { return v }
    var out: Variable?
    if let i = scene.byGUID[g], !scene.doc.bytes(i).isEmpty, let f = try? scene.fields(i: i) {
      var v = Variable(); v.set = target("VariableSetID", f["variableSetID"])
      func text(_ k: String) -> String { f[k].flatMap { try? scene.read($0) { try $0.string() } } ?? "" }
      v.name = text("name"); v.note = text("description"); v.kind = resolved(f); v.library = f["sourceLibraryKey"] != nil; v.gone = f["isSoftDeleted"].map { $0 != Data([0]) } ?? false
      v.order = text(f["variableSortPosition"] != nil ? "variableSortPosition" : "sortPosition"); if v.order.isEmpty { v.order = scene.heads[i].order }
      for e in (try? scene.fields("VariableDataValues", f["variableDataValues"] ?? Data([0]))["entries"]).flatMap({ try? scene.items("VariableDataValuesEntry", $0) }) ?? [] {
        guard let x = try? scene.fields("VariableDataValuesEntry", e), let m = guid(x["modeID"]), let d = x["variableData"], let one = v.kind.isMotion ? moving(d, v.kind) : value(d) else { continue }; v.values.append((m, one)) }
      out = v }
    variables[g] = .some(out); return out }
  /// A set's modes in their own order. The first is the one in force where nothing else is said.
  public func modes(of set: GUID) -> [(id: GUID, name: String)] {
    if let m = sets[set] { return m }
    var out: [(id: GUID, name: String, order: String)] = []
    if let i = scene.byGUID[set], let f = try? scene.fields(i: i) { for d in (try? scene.items("VariableSetMode", f["variableSetModes"])) ?? [] {
      guard let m = try? scene.fields("VariableSetMode", d), let g = guid(m["id"]) else { continue }
      func text(_ k: String) -> String { m[k].flatMap { try? scene.read($0) { try $0.string() } } ?? "" }; out.append((g, text("name"), text("sortPosition"))) } }
    let l = out.sorted { $0.order.utf8.lexicographicallyPrecedes($1.order.utf8) }.map { ($0.id, $0.name) }; sets[set] = l; return l }
  /// Follows a variable to a value, each set it passes through with its own mode. `hot`: what a layer has stored may be something else.
  private func resolve(_ g: GUID, _ picks: [GUID: GUID], _ depth: Int = 0, _ play: PlayValues? = nil) -> (value: Value, hot: Bool)? {
    guard depth < 16, let v = variable(g) else { return nil }
    let l = v.set.map(modes) ?? [], mode = v.set.flatMap { picks[$0] } ?? l.first?.id; var hot = l.count > 1 || edited[g] != nil
    // A running prototype gave it another value in this mode.
    if let own = play?.worth[g] { if let x = own[mode ?? 0] { return (x, true) }; hot = true }
    guard let x = (v.values.first { $0.mode == mode } ?? v.values.first { $0.mode == l.first?.id } ?? v.values.first)?.value else { return nil }
    guard let r = worked(x, picks, depth, play) else { return nil }; hot = hot || r.hot; return (r.value, hot) }
  func worked(_ x: Value, _ picks: [GUID: GUID], _ depth: Int, _ play: PlayValues? = nil) -> (value: Value, hot: Bool)? {
    switch x { case .link(let to): return resolve(to, picks, depth + 1, play)
    case .formula(let f): guard f.whole, depth < 16 else { return nil }; var l: [Value] = [], hot = false; for a in f.args { guard let r = worked(a, picks, depth + 1, play) else { return nil }; l.append(r.value); hot = hot || r.hot }; return f.result(l).map { ($0, hot) }
    default: return (x, false) } }
  func follow(_ g: GUID, _ picks: [GUID: GUID]) -> Value? { resolve(g, picks)?.value }
  /// Whether layers can have something else stored than what this is worth.
  func isHot(_ g: GUID) -> Bool { resolve(g, [:])?.hot ?? false }
  /// What a variable is worth where nobody chose a mode.
  public func plain(_ g: GUID) -> Value? { resolve(g, [:])?.value }

  // MARK: The modes in force
  /// One choice of modes, with what has been worked out for it.
  final class Way {
    let picks: [GUID: GUID]
    /// Set while a prototype plays. What is built inside keeps it.
    let play: PlayValues?; var seen: [GUID: (value: Value, hot: Bool)?] = [:], tints: [GUID: (was: [CGFloat], now: [CGFloat])?] = [:], done: [Int: (from: Props, to: Props)] = [:], turns: [Turn: Int?] = [:]
    struct Turn: Hashable { let from: Int, names: [String], to: [GUID?] }
    init(_ p: [GUID: GUID], _ v: PlayValues? = nil) { picks = p; play = v }
  }
  private var ways: [[GUID: GUID]: Way] = [:]
  /// Some layer may show something else than it has stored.
  public internal(set) var on = false
  /// Numbers, words and switches can differ too, not just colours. Then more is read, and frames are arranged again.
  public private(set) var numbers = false
  /// More is read, because of that or because a prototype plays that changes variables. The design itself is then still built as before.
  private(set) var reads = false
  private var players = 0
  /// Called when a prototype that changes variables begins, and when it ends.
  public func play(_ on: Bool) { players = max(players + (on ? 1 : -1), 0); let was = reads; reads = numbers || players > 0; if reads, !was { scene.trim() } }
  private var counted = (records: -1, any: false)
  /// Whether the file has variables at all. Looked up once, and again when records were added.
  public var any: Bool { if counted.records != scene.heads.count { counted = (scene.heads.count, !scene.records(of: "VARIABLE").isEmpty) }; return counted.any }
  /// Chosen to look at only: on every page this comes before what the page says. Frames that say something themselves keep it.
  public private(set) var look: [GUID: GUID] = [:]
  /// The way around the layer being built.
  var now: Way?
  /// Called now and then during long work, to let others in.
  var breathe: (() -> Void)?

  func way(_ p: [GUID: GUID], _ v: PlayValues? = nil) -> Way? { if let v { if let w = v.ways[p] { return w }; let w = Way(p, v); v.ways[p] = w; return w }; if p.isEmpty && !numbers && edited.isEmpty { return nil }; if let w = ways[p] { return w }; let w = Way(p); ways[p] = w; return w }
  func within<T>(_ w: Way?, _ f: () throws -> T) rethrows -> T { if !on && w == nil && now == nil { return try f() }; let was = now; now = w; defer { now = was }; return try f() }
  /// The modes in force around a record, from the page inwards.
  func around(_ i: Int, _ play: PlayValues? = nil) -> Way? { way(force(from: scene.parent(i), play), play) }
  /// The same for what lies straight in this record.
  func force(from first: Int?, _ play: PlayValues? = nil) -> [GUID: GUID] {
    // What a running prototype chose for the page comes before the page and before what is only looked at.
    let look = play.map { self.look.merging($0.modes) { $1 } } ?? self.look
    var list: [[GUID: GUID]] = [], k = first, n = 0
    while let q = k, n < 256 { let page = scene.isPage(q); if let m = (try? scene.load(q))?.modes { list.append(page ? m.merging(look) { $1 } : m) } else if page, !look.isEmpty { list.append(look) }; if page { break }; k = scene.parent(q); n += 1 }
    return list.reversed().reduce([:]) { $0.merging($1) { $1 } } }
  /// For `Scene.build`: the way around the layer it is about to build. `first`: nothing around it is being built.
  func outside(_ i: Int, first: Bool, _ play: PlayValues? = nil) -> Way? { on || play != nil || now != nil ? (first ? around(i, play) : now) : nil }
  /// The same for a frame that opens over another in a prototype: `taken` are the modes of that other frame, which come before those around it on the page.
  func outside(_ i: Int, first: Bool, taken: @autoclosure () -> [GUID: GUID]?, _ play: PlayValues? = nil) -> Way? { guard on || play != nil, first, let t = taken(), !t.isEmpty else { return outside(i, first: first, play) }; return way((around(i, play)?.picks ?? [:]).merging(t) { $1 }, play) }
  /// The modes that a frame says itself, or takes from the sections around it. What the page says is the same for all its frames.
  func said(_ i: Int, _ p: Props) -> [GUID: GUID] { guard on else { return [:] }; var out = p.modes ?? [:], k = scene.parent(i), n = 0; while let q = k, !scene.isPage(q), n < 256 { out.merge((try? scene.load(q))?.modes ?? [:]) { a, _ in a }; k = scene.parent(q); n += 1 }; return out }
  func inside(_ p: Props, _ w: Way?) -> Way? { guard on || w?.play != nil, let m = p.modes, !m.isEmpty else { return w }; if p.type == "CANVAS" { return way(m.merging(look) { $1 }) }; return way((w?.picks ?? [:]).merging(m) { $1 }, w?.play) }
  /// The choice in force for a set at a layer, and whether the layer itself makes it.
  public func mode(of set: GUID, at n: Node) -> (id: GUID?, own: Bool) {
    if let mine = n.p.modes?[set] { return (mine, true) }
    var k = n.parent; while let q = k { if q.p.type == "CANVAS" { return (look[set] ?? q.p.modes?[set] ?? modes(of: set).first?.id, false) }; if let m = q.p.modes?[set] { return (m, false) }; k = q.parent }
    return (n.p.type == "CANVAS" ? look[set] ?? modes(of: set).first?.id : modes(of: set).first?.id, false) }

  /// What a layer or page says itself.
  public func own(_ n: Node) -> [GUID: GUID] { n.p.modes ?? [:] }

  /// Chooses modes to look at. The layers have to be brought up to date afterwards, see `Relook`.
  public func show(_ p: [GUID: GUID]) {
    look = p.filter { s, m in modes(of: s).contains { $0.id == m } }
    on = !look.isEmpty || !explicit.isEmpty || !edited.isEmpty; count() }
  /// Forgets what follows from records, after a variable or a set changed.
  private func forget() { variables = [:]; forgetSets() }
  /// Layers follow other variables now. What the variables are worth is as it was.
  func forgetWays() { ways = [:]; scene.trim() }
  /// How often they are used, see `VariableSearch`.
  let uses = UseShelf()
  /// Everything read again, after records were put in place in some other way.
  func restart() { forget(); start() }
  /// For the middle of a step that changes them: these were written, the rest is as it was.
  func wrote(_ l: [GUID]) { for g in l { variables[g] = nil }; forgetSets() }
  private func forgetSets() { turn += 1; sets = [:]; setKeys = nil; ways = [:]; scene.varCache = [:]; numeric = nil; scene.trim() }
  func trim() { for w in ways.values { w.done = [:] } }

  /// Sets with modes in which something other than a colour differs.
  private var numeric: Set<GUID>?
  private var turn = 0
  private func numericSets(_ pause: () -> Void = {}) -> Set<GUID> {
    if let n = numeric { return n }; let began = turn; var n = 0; var out = Set<GUID>(), known: [GUID: Set<GUID>] = [:]
    func reach(_ g: GUID, _ depth: Int) -> Set<GUID> {
      if let k = known[g] { return k }; guard depth < 16, let v = variable(g) else { return [] }; var o = Set<GUID>()
      if let s = v.set, modes(of: s).count > 1, v.values.contains(where: { $0.value != v.values[0].value }) { o.insert(s) }
      for x in v.values { for to in x.value.leads { o.formUnion(reach(to, depth + 1)) } }; known[g] = o; return o }
    for i in scene.records(of: "VARIABLE") where resolved(i) != .color && !resolved(i).isMotion { n += 1; if n % 32 == 0 { pause() }; out.formUnion(reach(scene.guid(of: i), 0)) }
    if turn == began { numeric = out }; return out }
  private func resolved(_ i: Int) -> Kind { variable(scene.guid(of: i))?.kind ?? .color }
  private func resolved(_ f: [String: Data]) -> Kind {
    guard let d = f["variableResolvedType"], let n = try? scene.read(d, { try $0.varuint() }) else { return .color }; return n == 0 ? .bool : n == 1 ? .number : n == 4 ? .color : n == 15 ? .easing : n == 16 ? .timing : .text }
  private(set) var explicit = Set<GUID>()
  /// A page or frame with modes of its own was read.
  func met(_ m: [GUID: GUID]) { on = true; if !explicit.isSuperset(of: m.keys) { explicit.formUnion(m.keys); stale = true } }
  private var stale = false
  /// Asked before layers are built, never while a record is read.
  @discardableResult func check() -> Bool { guard stale else { return false }; stale = false; let was = numbers; count(); return numbers != was }
  private func count() {
    let now = plainNumbers || (!look.isEmpty || !explicit.isEmpty) && !numericSets().isDisjoint(with: Set(look.keys).union(explicit)); guard now != numbers else { return }
    numbers = now; reads = now || players > 0; ways = [:]; scene.trim() }

  // MARK: Variables changed here
  /// Values that were changed in Fugma, with the opacity a colour had before. Layers all over the file still have the old value stored next to the link,
  /// as they do after any change of a variable. The list is kept in the file, so that they show the new value when it is opened again.
  private(set) var edited: [GUID: CGFloat?] = [:]
  private var plainNumbers = false
  private static let owner = "fugma", title = "changed variables"
  private var root: Int? { scene.pages.first.flatMap(scene.parent) }
  func start() {
    let was = edited; edited = [:]; plainNumbers = false
    if let r = root { let has: Range<Data.Index>? = scene.doc.edits[r].map { $0.range(of: Data(Self.owner.utf8)) } ?? (scene.inFile(r) ? scene.doc.message.range(of: Data(Self.owner.utf8), in: scene.doc.nodes[r]) : nil)
      if has != nil, let l = try? scene.items("PluginData", scene.own(r)["pluginData"]) { for d in l { guard let v = try? mark(d) else { continue }
        for p in v.split(separator: ";") { let q = p.split(separator: "=", omittingEmptySubsequences: false), g = q[0].split(separator: ":").compactMap { UInt64($0) }; guard q.count == 2, g.count == 2 else { continue }
          let a = Double(q[1]).map { CGFloat($0) }; edited.updateValue(a, forKey: g[0] << 32 | g[1]); if a == nil { plainNumbers = true } } } } }
    if !edited.isEmpty { on = true }; if !was.isEmpty || !edited.isEmpty { count() } }
  private func mark(_ d: Data) throws -> String? {
    let f = try scene.fields("PluginData", d); func s(_ k: String) throws -> String? { try f[k].map { try scene.read($0) { try $0.string() } } }
    return try s("pluginID") == Self.owner && s("key") == Self.title ? s("value") : nil }

  /// After a step: whether it changed variables. Runs before copies are built again.
  func changed(_ s: Step) {
    if !s.records.isEmpty { standings = [:]; for w in ways.values { w.turns = [:] } }
    guard s.records.keys.contains(where: { ["VARIABLE", "VARIABLE_SET", "DOCUMENT"].contains(scene.kind($0)) }) else { return }
    // Another colour changes no other variable, and nothing about sizes.
    let mine = s.records.keys.filter { scene.kind($0) == "VARIABLE" }, homes = s.records.keys.filter { scene.kind($0) == "VARIABLE_SET" }; for i in mine { variables[scene.guid(of: i)] = nil }
    if homes.isEmpty && mine.allSatisfy({ !scene.doc.bytes($0).isEmpty && resolved($0) == .color }) { ways = [:]; scene.varCache = [:]; scene.trim() }
    // A set that came or went with a library's key can be what other variables were looking for.
    else if homes.contains(where: { !scene.inFile($0) && (scene.doc.bytes($0).isEmpty || (try? scene.own($0))?["key"] != nil) }) { forget() } else { forgetSets() }; start() }
  /// After a step: layers hold what their records say again, and take the values of their modes on top.
  /// What was moved into a frame of another mode takes its values with everything in it. `was` tells where the layers were, where that isn't the step itself.
  func redress(_ s: Step, was: Step? = nil) {
    guard on else { return }; check(); var hosts: [ObjectIdentifier: Node] = [:], all = s.props.values.map(\.node), seen = Set(all.map(ObjectIdentifier.init))
    for n in all where !n.insideInstance { guard let r = (was ?? s).records[n.index], let a = scene.byGUID[r.parent], let b = scene.parent(n.index), a != b, force(from: a) != force(from: b) else { continue }
      func deep(_ n: Node) { if n.p.type == "INSTANCE" { hosts[ObjectIdentifier(n)] = n; return }; guard n.hasChildren, n.loaded else { return }; for k in n.children { if seen.insert(ObjectIdentifier(k)).inserted { all.append(k) }; deep(k) } }; deep(n) }
    for n in all {
      if n.insideInstance { if let h = n.outer { hosts[ObjectIdentifier(h)] = h }; continue }
      guard n.p.type != "CANVAS", scene.doc.edits[n.index]?.isEmpty != true, let p = try? scene.again(n).p else { continue }     // what is in a slot of a larger copy stays as large as it is drawn there
      if numbers { var q = p; q.size = n.p.size; q.transform = n.p.transform; if n.p.type == "TEXT" { q.glyphs = n.p.glyphs; q.decorations = n.p.decorations }; n.p = q } else { n.p = p }; n.dirty() }
    for h in hosts.values { try? scene.renew(h) } }
  /// Whether a step made or changed variables or sets of them.
  public func about(_ s: Step) -> Bool { s.records.keys.contains { ["VARIABLE", "VARIABLE_SET"].contains(scene.kind($0)) } }
  public enum Reach { case nothing, some([Node]), all }
  /// Which layers have to be brought up to date after a step, because a mode or a variable changed. `page` is the one on screen.
  public func reach(_ s: Step, on page: Node) -> Reach {
    if s.wide { return .all }; guard on else { return .nothing }; var out: [Node] = []
    for (i, r) in s.records { let k = scene.kind(i); if k == "VARIABLE" || k == "VARIABLE_SET" { return .all }
      func modes(_ d: Data?) -> Data? { guard let d, !d.isEmpty else { return nil }; return try? scene.parts("NodeChange", d).first { $0.name == "variableModeBySetMap" }?.value }
      let was = modes(r.bytes ?? (scene.inFile(i) ? scene.doc.message.subdata(in: scene.doc.nodes[i]) : nil)), now = modes(scene.doc.bytes(i)); guard was != now, was != nil && was != Data([0]) || now != nil && now != Data([0]) else { continue }
      if i == page.index { return .all }; if scene.kind(i) == "SYMBOL" { return .all }
      for v in s.props.values where v.node.index == i || v.node.outer?.index == i { let n = v.node.insideInstance ? v.node.outer ?? v.node : v.node; if !out.contains(where: { $0 === n }) { out.append(n) } } }
    if numbers { for v in s.props.values { var n = v.node; while let p = n.parent, p.p.type != "CANVAS" { n = p }; if n.p.type == "CANVAS" { return .all }; if !out.contains(where: { $0 === n }) { out.append(n) } } }
    return out.isEmpty ? .nothing : .some(out) }

  // MARK: Dressing
  /// The value to show and the one layers have stored, for a colour.
  private func tint(_ g: GUID, _ w: Way) -> (was: [CGFloat], now: [CGFloat])? {
    if let t = w.tints[g] { return t }; var out: (was: [CGFloat], now: [CGFloat])?
    if let r = resolve(g, w.picks, 0, w.play), case .color(let c) = r.value, let d = scene.variable(g), d != c { out = (d, c) }
    w.tints[g] = .some(out); return out }
  /// The same for what is stored without being read through its variable: stops and effects.
  private func drift(_ g: GUID, _ w: Way) -> (was: [CGFloat], now: [CGFloat])? {
    let a = edited.isEmpty ? nil : before(g, 0); guard var t = tint(g, w) ?? (a == nil ? nil : scene.variable(g).map { ($0, $0) }) else { return nil }; if let a { t.was[3] = a }; return t }
  static func mix(_ c: [CGFloat], _ was: [CGFloat], _ now: [CGFloat], _ opacity: inout CGFloat) -> [CGFloat] {
    // The variable's own opacity goes with it; one the layer has of itself stays.
    var a = c[3]; if abs(opacity * a - was[3]) < 0.004 { if abs(opacity - 1) < 0.004 { a = now[3] } else { a = 1; opacity = now[3] } }
    return [now[0], now[1], now[2], a] }
  /// For `Scene.paint`: a colour whose variable was changed in Fugma. False when it wasn't.
  func repaint(_ p: inout Paint, _ g: GUID, _ now: [CGFloat]) -> Bool {
    guard !edited.isEmpty, let a = before(g, 0) else { return false }
    p.color = Self.mix(p.color, [0, 0, 0, a], now, &p.opacity); return true }
  /// The opacity a colour had when layers took it over. Nil when nothing it depends on was changed.
  /// Whether layers may have stored something older than what this is worth, because it or something under it was changed here.
  func stale(_ g: GUID) -> Bool { guard !edited.isEmpty else { return false }; var seen: Set<GUID> = [g], todo = [g]; while let k = todo.popLast() { if edited[k] != nil { return true }; for to in variable(k)?.values.flatMap(\.value.leads) ?? [] where seen.insert(to).inserted { todo.append(to) } }; return false }
  func before(_ g: GUID, _ depth: Int) -> CGFloat? {
    if let e = edited[g] { return e ?? 1 }; guard depth < 16, let v = variable(g) else { return nil }; let first = v.set.flatMap { modes(of: $0).first?.id }
    switch (v.values.first { $0.mode == first } ?? v.values.first)?.value { case .link(let to)?: return before(to, depth + 1)
    case .formula(let f)?: guard let t = f.tint, case .number(let p)? = worked(t.percent, [:], depth + 1)?.value, case .link(let to) = t.color, let a = before(to, depth + 1) else { return nil }; return a * CGFloat(min(max(p / 100, 0), 1))
    default: return nil } }
  private func paints(_ l: [Paint]?, _ w: Way) -> [Paint]? {
    guard var l else { return nil }; var hit = false
    for i in l.indices {
      if let g = l[i].colorVar, let t = tint(g, w) { l[i].color = Self.mix(l[i].color, t.was, t.now, &l[i].opacity); hit = true }
      for (k, g) in l[i].stopVars ?? [] where l[i].stops.indices.contains(k) { if let t = drift(g, w) { var one: CGFloat = 1; l[i].stops[k].0 = Self.mix(l[i].stops[k].0, t.was, t.now, &one); hit = true } } }
    return hit ? l : nil }
  /// Gives a layer the values of the modes in force. `k` is how much larger its copy shows it.
  /// Whether a number is worth this in any of the modes of its set, or can have been before it was changed here.
  func ever(_ g: GUID, _ v: CGFloat) -> Bool { guard let q = variable(g) else { return false }; if stale(g) { return true }; return q.values.contains { m, _ in if case .number(let d)? = follow(g, q.set.map { [$0: m] } ?? [:]) { return abs(CGFloat(d) - v) < 0.01 }; return false } }
  /// `place`: how much larger the copy around it shows it, without what it is itself: its own size and its limits are in that measure. An icon drawn at half its component is 16 wide where the variable says 16.
  func dress(_ p: inout Props, _ w: Way, _ k: CGFloat, place: CGFloat? = nil, record i: Int) {
    // Copies of one component share a record's values, and go on sharing them.
    let whole = scene.cache[i].map { $0.same(p) } ?? false; if whole, let d = w.done[i], d.from.same(p) { p = d.to; return }
    let from = p; defer { if whole { w.done[i] = (from, p) } }
    if let f = paints(p.fills, w) { p.fills = f }
    if let f = paints(p.strokes, w) { p.strokes = f }
    if let t = p.styleTable { var u = t, hit = false; for (id, l) in t { if let f = paints(l, w) { u[id] = f; hit = true } }; if hit { p.styleTable = u } }
    if var l = p.lineLook, let f = paints(l.paints, w) { l.paints = f; p.lineLook = l }; if let t = p.lineLooks { var u = t, hit = false; for (id, l) in t { if let f = paints(l.paints, w) { u[id]!.paints = f; hit = true } }; if hit { p.lineLooks = u } }
    if var e = p.effects { var hit = false
      for i in e.indices { for (f, g) in e[i].vars ?? [] {
        if f == 10 { if let t = drift(g, w) { var one: CGFloat = 1; e[i].color = Self.mix(e[i].color, t.was, t.now, &one); hit = true } }
        else if numbers || w.play != nil, let q = EffectNumber(rawValue: f), q.isKnown, case .number(let v)? = fresh(g, w) { hit = true; q.put(q.kept(CGFloat(v)) * (q.grows ? k : 1), in: &e[i]) } } }
      if hit { p.effects = e } }
    if numbers || w.play != nil { fit(&p, w, k, place ?? k) } }
  func fresh(_ g: GUID, _ w: Way) -> Value? { let r: (value: Value, hot: Bool)?; if let s = w.seen[g] { r = s } else { r = resolve(g, w.picks, 0, w.play); w.seen[g] = .some(r) }; return r.flatMap { $0.hot ? $0.value : nil } }

  /// The variant that these links lead to in the modes in force, if that isn't `i`.
  func followed(_ l: [VariantLink], from i: Int, _ w: Way) -> Int? {
    let k = Way.Turn(from: i, names: l.map { $0.name + "\u{0}" + ($0.def.map(String.init) ?? "") }, to: l.map(\.to)); if let t = w.turns[k] { return t }
    let to = scene.followed(l, from: i) { fresh($0, w) }; w.turns[k] = .some(to); return to }
  /// The same for a layer that is there, by what the design says: a look at other modes doesn't count.
  func led(_ l: [VariantLink], from i: Int, at n: Node) -> Int? {
    var p: [GUID: GUID] = [:], k: Node? = n; while let q = k { if let m = q.p.modes { p.merge(m) { a, _ in a } }; k = q.parent }; guard on, let w = way(p) else { return nil }; return followed(l, from: i, w) }
  /// While copies are exchanged they show the variant that the file has.
  var still = false
  /// How variants stand for each other. Worked out once, and again after anything changed.
  var standings: [Int: [Int: Standing]] = [:]

  // MARK: Numbers, words and switches
  static let wordy: Set<UInt8> = [2, 3, 11, 28, 29, 32, 34, 36]
  private func fit(_ p: inout Props, _ w: Way, _ k: CGFloat, _ place: CGFloat) {
    var binds = p.binds ?? [:]; if let t = p.textStyle, let i = scene.byGUID[t], let b = (try? scene.load(i))?.binds { binds = b.merging(binds) { $1 } }; binds = binds.filter { $0.value != PropsData.noVariable }
    guard !binds.isEmpty else { return }; let old = p; var words: [UInt8: Value] = [:], moved = false, flow: Flow?
    func open() -> Flow { if let f = flow { return f }; let f = p.flow?.copy() ?? Flow(); flow = f; return f }
    for (f, g) in binds.sorted(by: { $0.key < $1.key }) { guard let v = fresh(g, w) else { continue }
      if Self.wordy.contains(f) { if p.type == "TEXT" { words[f] = v }; continue }
      if f == 10 { if let b = v.shows, (p.visible ?? true) != b { p.visible = b; moved = true }; continue }
      guard case .number(let d) = v else { continue }; let x = CGFloat(d) * (Bound.placed.contains(Int(f)) ? place : k) * (f == 12 || f == 13 ? p.times?[f] ?? 1 : 1)
      func pad(_ n: Int) { if open().pads[n] != x { open().pads[n] = x; moved = true } }
      func corner(_ n: Int) { var r = p.radii ?? [0, 0, 0, 0]; if r[n] != x { r[n] = x; p.radii = r } }
      func side(_ n: Int) { var s = p.sides ?? [.nan, .nan, .nan, .nan]; if s[n] != x { s[n] = x; p.sides = s; moved = true } }
      func limit(_ most: Bool, _ wide: Bool) { var z = (most ? open().most : open().least) ?? .zero; if wide { z.width = x } else { z.height = x }; if most { open().most = z } else { open().least = z }; moved = true }
      switch f {
      case 1: if p.radii != [x, x, x, x] { p.radii = [x, x, x, x] }
      case 14: corner(0); case 15: corner(1); case 17: corner(2); case 16: corner(3)
      case 4: if p.strokeWeight != x { p.strokeWeight = x; moved = true }
      case 18: side(0); case 21: side(1); case 19: side(2); case 20: side(3)
      case 5: if p.gap != x { p.gap = x; moved = true }
      case 6: pad(0); case 7: pad(1); case 8: pad(2); case 9: pad(3)
      case 23: if open().crossGap != x { open().crossGap = x; moved = true }
      case 24: limit(false, true); case 25: limit(true, true); case 26: limit(false, false); case 27: limit(true, false)
      case 12: if let z = p.size, z.width != x { p.size = CGSize(width: x, height: z.height); moved = true }
      case 13: if let z = p.size, z.height != x { p.size = CGSize(width: z.width, height: x); moved = true }
      case 31: p.opacity = min(max(CGFloat(d) / 100, 0), 1)
      default: break } }
    if let flow { p.flow = flow }
    if Painter.boxes.contains(p.type ?? ""), p.radii != old.radii || p.size != old.size { p.fillGeo = nil; p.strokeGeo = nil } else if p.strokeWeight != old.strokeWeight || p.sides.map({ "\($0)" }) != old.sides.map({ "\($0)" }) { p.strokeGeo = nil }
    // What is in it was put in place for the size it has in the file. Where only the variable says that, it is what that is worth without a look at another mode.
    if let b = p.size, old.size != nil, binds[12] != nil || binds[13] != nil { var a = old.size!
      if p.sizeStands, let s = p.sizeSaid, [(UInt8(12), s.width), (13, s.height)].allSatisfy({ f, v in binds[f].map { ever($0, v) } ?? true }) { a = CGSize(width: s.width * place, height: s.height * place) }
      else if p.sizeStands { let usual = w.play?.usual(w.picks) ?? w.picks.filter { look[$0.key] != $0.value }; func was(_ f: UInt8, _ now: CGFloat) -> CGFloat { if let g = binds[f], case .number(let d)? = follow(g, usual) { return CGFloat(d) * place * (p.times?[f] ?? 1) }; return now }; a = CGSize(width: was(12, b.width), height: was(13, b.height)) }
      if abs(a.width - b.width) + abs(a.height - b.height) > 0.001 { p.sizeWas = a } }
    if !words.isEmpty { p.words = (p.words ?? [:]).merging(words) { $1 } }; if moved || !words.isEmpty { p.moved = true } }

  /// After layers were given other numbers or words: sets the texts again and arranges the frames around them. Only for layers nobody else has yet.
  /// `rest` is asked before every piece of the work: it gives up the document for a moment, and false means that nobody needs the result any more.
  func settle(_ n: Node, played: Bool = false, rest: (() -> Bool)? = nil) {
    guard numbers || played else { return }; var going = true; func on() -> Bool { if let rest { going = going && rest() }; return going }; var touched: [Node] = [], models: [ObjectIdentifier: TextModel] = [:], count = 0
    func model(_ n: Node) -> TextModel? {
      if let m = models[ObjectIdentifier(n)] { return m }; guard n.p.type == "TEXT", let f = try? scene.merged(n), var m = try? scene.textModel(f) else { return nil }
      if let w = n.p.words { let old = m.base
        func each(_ f: (inout TextStyle) -> Void, _ same: (TextStyle) -> Bool) { f(&m.base); for k in m.styles.keys where same(m.styles[k]!) { f(&m.styles[k]!) } }
        for (f, v) in w { switch (f, v) {
          case (11, .text(let t)): if t != m.text { m.replace(0..<m.chars.count, with: t, style: 0) }
          case (28, .text(let t)): each({ $0.family = t; $0.postscript = "" }) { $0.family == old.family }
          case (29, .text(let t)): each({ $0.style = t; $0.postscript = "" }) { $0.style == old.style }
          case (11, .number(let d)): let t = Modes.plain(d); if t != m.text { m.replace(0..<m.chars.count, with: t, style: 0) }
          case (29, .number(let d)): each({ if let t = Fonts.nearest($0.family, to: Scene.weight(d), of: $0.family) { $0.style = t; $0.postscript = "" } }) { $0.style == old.style }
          case (32, .number(let d)): each({ $0.size = CGFloat(d) }) { $0.size == old.size }
          case (34, .number(let d)): each({ $0.spacing = .init(CGFloat(d), 1) }) { $0.spacing == old.spacing }
          case (36, .number(let d)): each({ $0.line = .init(CGFloat(d), 1) }) { $0.line == old.line }
          case (2, .number(let d)): m.paragraphGap = CGFloat(d)
          case (3, .number(let d)): m.indent = CGFloat(d)
          default: break } } }
      let k = grown(n); if let z = n.p.size { m.box = CGSize(width: z.width / k, height: z.height / k) }; models[ObjectIdentifier(n)] = m; return m }
    // In a copy that shows its component larger, text is set at the size it has there.
    func grown(_ n: Node) -> CGFloat { var k: CGFloat = 1, u = n.parent; while let q = u { if q.p.type == "INSTANCE" { k *= q.p.factor ?? 1 }; u = q.parent }; return k == 0 ? 1 : k }
    func measured(_ n: Node, _ w: CGFloat?) -> CGSize? { guard on(), var m = model(n) else { return nil }; let k = grown(n); if w == .infinity { m.autoSize = 1 } else if let w { m.box.width = w / k }; return TextLayout(m.enlarged(by: k))?.size }
    func letters(_ n: Node, width: CGFloat? = nil) {
      guard on(), var m = model(n) else { return }; let k = grown(n); if let width { m.box.width = width / k }; m = m.enlarged(by: k)
      guard let l = TextLayout(m), let d = try? scene.derived(m, l, nil) else { return }; var lines: [Decoration] = []
      guard let g = try? scene.read(d, { try self.scene.glyphs(.DerivedTextData, &$0) { lines = $0 } }) else { return }
      var q = PropsData(); q.glyphs = g; q.decorations = lines; q.size = m.autoSize == 1 ? l.size : m.autoSize == 2 ? CGSize(width: m.box.width, height: l.size.height) : m.box
      n.p.text = m.text; n.p.glyphs = q.glyphs; n.p.decorations = q.decorations; n.p.size = q.size }
    func go(_ n: Node) {
      count += 1; if rest != nil { guard on(), n.load(pause: on) else { return } } else if count % 32 == 0 { breathe?() }
      if n.p.words != nil { letters(n) }; if n.p.moved { touched.append(n) }; if n.hasChildren { for c in n.children { go(c) } } }
    go(n); guard going, !touched.isEmpty else { return }
    /// A layer in its new size, with its outline. Boxes draw their own.
    func put(_ q: Solver.Seat) { let n = q.node, o = n.p.size ?? .zero; n.p.transform = q.at; n.cachedExtent = nil; guard abs(o.width - q.size.width) + abs(o.height - q.size.height) > 0.02 else { return }; n.p.size = q.size
      if Painter.boxes.contains(n.p.type ?? "") { n.p.fillGeo = nil; n.p.strokeGeo = nil } else if n.p.type == "TEXT" { if n.p.flow?.autoSize != 1 { letters(n, width: q.size.width); n.p.size = q.size } } else { scene.stretchLook(n, from: o, to: q.size) } }
    // What is in a layer whose own size a variable decides follows it by its constraints, as when somebody pulls at its corner. An icon grows with its box.
    for t in touched where t.p.type != "TEXT" { guard let a = t.p.sizeWas, let b = t.p.size, a.width > 0 || a.height > 0 else { continue }; t.p.sizeWas = nil; if !t.hasChildren { if !Painter.boxes.contains(t.p.type ?? "") { scene.stretchLook(t, from: a, to: b) }; continue }
      guard (t.p.stack ?? 0) == 0 else { continue }; let s = Solver(); s.careful = false; s.measure = measured; s.enter = { [unowned scene] n in _ = on(); return !scene.showsSlot(n) }; s.guides = { [unowned scene] n in scene.grids(n).list }; func down(_ l: [Solver.Seat]) { for q in l { guard on() else { return }; let inner = s.solve(q.node, q.w, q.h).seats ?? []; put(q); down(inner) } }; down(s.fitted(t, from: a, to: b)); t.dirty() }
    // Every frame that arranges its layers and stands in one that doesn't is worked out by itself, from the inside out.
    var tops: [ObjectIdentifier: (node: Node, deep: Int, touched: [Node])] = [:]
    for t in touched { var k: Node? = t, best: Node?; while let q = k { if q.arranges { best = q } else if q !== t { break }; if q === n { break }; k = q.parent }
      guard let b = best else { continue }; var deep = 0; var u: Node? = b; while let q = u, q !== n { deep += 1; u = q.parent }; let id = ObjectIdentifier(b); tops[id] = (b, deep, (tops[id]?.touched ?? []) + [t]) }
    for t in tops.values.sorted(by: { $0.deep > $1.deep }) { if rest == nil { breathe?() }; guard on() else { return }; let f = t.node
      let a = scene.layout(f, width: f.hugs(0) ? nil : f.p.size?.width, height: f.hugs(1) ? nil : f.p.size?.height, touched: t.touched, careful: false, rest: rest == nil ? nil : on, measure: measured)
      func size(_ n: Node, _ z: CGSize) { guard let o = n.p.size, z.width.isFinite, z.height.isFinite, abs(o.width - z.width) + abs(o.height - z.height) > 0.02 else { return }; n.p.size = z
        if Painter.boxes.contains(n.p.type ?? "") { n.p.fillGeo = nil; n.p.strokeGeo = nil } else if n.p.type != "TEXT" { scene.stretchLook(n, from: o, to: z) }; if n.p.type == "TEXT", abs(o.width - z.width) > 0.02, n.p.flow?.autoSize != 1 { letters(n, width: z.width); n.p.size = z } }
      guard going else { return }; for q in a.layers { size(q.node, q.size); q.node.p.transform = q.at; q.node.cachedExtent = nil }; size(f, a.size); f.dirty() } }

  // MARK: Changing them
  /// Sets, or with nil clears, the mode that pages, frames and copies use for a set.
  public func choose(_ mode: GUID?, for set: GUID, on l: [Node]) throws -> Step {
    guard mode == nil || modes(of: set).contains(where: { $0.id == mode }) else { throw Refusal(message: "That mode isn't there any more") }
    let id = try reference(set)
    return try scene.step { s in for n in l {
      scene.note(n, s); guard try scene.pick(mode.map { encoded(guid: $0) }, of: id, { self.target("VariableSetID", $0) == set }, n) else { continue }
      var m = n.p.modes ?? [:]; m[set] = mode; n.p.modes = m.isEmpty ? nil : m; if mode != nil { met(m) } }; check(); try scene.exchangeFollowers(l, s) } }
  /// How records point to a set: as its own variables do, which is by key when it comes from a library.
  func reference(_ set: GUID) throws -> Data {
    for i in scene.records(of: "VARIABLE") { if let v = variable(scene.guid(of: i)), v.set == set, let d = try scene.own(i)["variableSetID"] { return d } }
    return try scene.rewrite("VariableSetID", Data([0]), ["guid": encoded(guid: set)]) }

  /// Changes what a variable is worth in one mode.
  public func assign(_ v: Value, to g: GUID, mode: GUID) throws -> Step {
    guard let i = scene.byGUID[g], !scene.doc.bytes(i).isEmpty, let mine = variable(g), !mine.gone else { throw Refusal(message: "That variable isn't there any more") }
    if let old = variable(g)?.values.first(where: { $0.mode == mode })?.value, old == v { return Step() }
    try allow(g, mine.kind, v)
    let data = try stored(v, mine.kind)
    let f = try scene.own(i), was = f["variableDataValues"] ?? Data([0]); var list = try scene.items("VariableDataValuesEntry", scene.fields("VariableDataValues", was)["entries"])
    if let at = list.firstIndex(where: { guid((try? scene.fields("VariableDataValuesEntry", $0))?["modeID"]) == mode }) { list[at] = try scene.rewrite("VariableDataValuesEntry", list[at], ["variableData": data]) }
    else { list.append(try scene.rewrite("VariableDataValuesEntry", Data([0]), ["modeID": encoded(guid: mode), "variableData": data])) }
    let old = Dictionary(([g] + (mine.kind == .number ? faded(by: g) : [])).compactMap { k in plain(k).map { (k, $0) } }, uniquingKeysWith: { a, _ in a })
    return try scene.step { s in
      scene.note(i, s); try scene.patch(i, ["variableDataValues": scene.rewrite("VariableDataValues", was, ["entries": encoded(list: list)])])
      if !old.isEmpty { try keep(old, s) } } }
  /// Kept from before the first change: that is what layers have stored.
  func keep(_ was: [GUID: Value], _ s: Step) throws {
    var all = edited; for (g, v) in was where all[g] == nil { let a: CGFloat? = if case .color(let c) = v { c[3] } else { nil }; all.updateValue(a, forKey: g) }
    guard all.count != edited.count, let r = root, (try? scene.fieldID("NodeChange", "pluginData")) != nil else { return }; edited = all
    let text = all.sorted { $0.key < $1.key }.map { "\($0.key >> 32):\($0.key & 0xffffffff)=" + ($0.value.map { "\($0)" } ?? "") }.joined(separator: ";"); scene.note(r, s)
    var notes = try scene.items("PluginData", scene.own(r)["pluginData"]).filter { try mark($0) == nil }
    notes.append(try scene.rewrite("PluginData", Data([0]), ["pluginID": encoded(text: Self.owner), "key": encoded(text: Self.title), "value": encoded(text: text)])); try scene.patch(r, ["pluginData": encoded(list: notes)]) }

  // MARK: What there is
  public struct Item: Sendable { public let id: GUID, name: String, kind: Kind; public var values: [Value?], note = "" }
  public struct Group: Sendable { public let id: GUID, name: String, modes: [(id: GUID, name: String)], library: Bool; public var items: [Item]
    /// Its name, and that it is from a library where it is. Two sets often have the same name.
    public var home: String { Modes.home(name, library && !fixed) }
    /// Only to look at.
    public var fixed = false }
  static func home(_ n: String, _ library: Bool) -> String { n + (library ? ", from a library" : "") }
  /// The sets of the file with what is in them, as the file orders them. Without `items`, only the sets with more than one mode that something uses. `empty`: sets with nothing in them too.
  public func groups(items: Bool, empty: Bool = false, _ pause: () -> Void = {}) -> [Group] {
    func gone(_ f: [String: Data]) -> Bool { f["isSoftDeleted"].map { $0 != Data([0]) } ?? false }
    func text(_ d: Data?) -> String { d.flatMap { try? scene.read($0) { try $0.string() } } ?? "" }
    var out: [(order: String, g: Group)] = [], at: [GUID: Int] = [:]
    for i in scene.records(of: "VARIABLE_SET") { guard !scene.doc.bytes(i).isEmpty, let f = try? scene.fields(i: i), !gone(f) else { continue }; let g = scene.guid(of: i), m = modes(of: g); if !items, m.count < 2 { continue }
      at[g] = out.count; out.append((scene.heads[i].order, Group(id: g, name: text(f["name"]), modes: m, library: f["sourceLibraryKey"] != nil, items: []))) }
    if !items, !out.isEmpty { _ = numericSets(pause) }     // read here, so that the first switch doesn't wait for it
    guard items, !out.isEmpty else { return out.sorted { $0.order.utf8.lexicographicallyPrecedes($1.order.utf8) }.map(\.g) }
    var list: [Int: [(String, Item)]] = [:], n = 0
    for i in scene.records(of: "VARIABLE") { n += 1; if n % 32 == 0 { pause() }
      let g = scene.guid(of: i); guard let v = variable(g), !v.gone, let s = v.set, let k = at[s] else { continue }
      list[k, default: []].append((v.order, Item(id: g, name: v.name, kind: v.kind, values: out[k].g.modes.map { m in v.values.first { $0.mode == m.id }?.value }, note: v.note))) }
    for (k, l) in list { out[k].g.items = l.sorted { $0.0.utf8.lexicographicallyPrecedes($1.0.utf8) }.map(\.1) }
    return out.sorted { $0.order.utf8.lexicographicallyPrecedes($1.order.utf8) }.map(\.g).filter { empty || !$0.items.isEmpty } }
  public func name(_ g: GUID) -> String? { scene.byGUID[g].map(scene.title) }
  /// What a variable is worth in one mode of its own set, links followed.
  public func shown(_ g: GUID, set: GUID, mode: GUID) -> Value? { resolve(g, [set: mode])?.value }
}

extension Props {
  /// For a copy that took everything from its component: its own size and modes.
  mutating func settleVars(_ p: Props) {
    // Where it is, how large, and whether it shows is said by its own record.
    let placed: [UInt8] = [10, 12, 13, 24, 25, 26, 27]; if self.binds != nil || p.binds != nil { var b = self.binds ?? [:]; for k in placed { b[k] = p.binds?[k] }; self.binds = b; if self.times != nil || p.times != nil { self.times = p.times } }
    if let m = p.saidModes { self.modes = (self.saidModes ?? [:]).merging(m) { $1 } } }
}
extension Scene {
  func fields(i: Int) throws -> [String: Data] { try own(i) }
  /// Records of one type, straight from the columns.
  func records(of type: String) -> [Int] {
    let t = Set(typeNames.filter { $0.value == type }.map { Int32(truncatingIfNeeded: $0.key) }), n = doc.columns.type.count
    return doc.columns.type.indices.filter { t.contains(doc.columns.type[$0]) } + (n < heads.count ? (n..<heads.count).filter { t.contains(Int32(truncatingIfNeeded: heads[$0].type)) } : []) }
  func ownModes(_ r: inout Reader) throws -> [GUID: GUID]? {
    var out: [GUID: GUID] = [:]
    try each(.VariableModeBySetMap, &r) { f, r in if f == .entries { _ = try r.list { r in var s: GUID?, m: GUID?
      try self.each(.VariableModeBySetMapEntry, &r) { f, r in
        if f == .variableModeID { m = try r.guid() }
        if f == .variableSetID { try self.each(.VariableSetID, &r) { f, r in if f == .guid { s = try r.guid() } else if f == .assetRef { try self.each(.AssetRef, &r) { f, r in if f == .key { s = self.modes.set(key: try r.string()) } } } } } }
      // A set without a mode says that the one around counts, though the component has one.
      if let s { out[s] = m ?? PropsData.noMode } } } }
    if out.isEmpty { return nil }; let some = out.filter { $0.value != PropsData.noMode }; if !some.isEmpty { modes.met(some) }; return out }
  /// Which variables decide the numbers, words and switches of a layer.
  func binds(_ r: inout Reader) throws -> (plain: [UInt8: GUID]?, variants: [VariantLink]?, times: [UInt8: CGFloat]?) {
    var out: [UInt8: GUID] = [:], variants: [VariantLink]?, by: [UInt8: CGFloat]?
    try each(.VariableDataMap, &r) { f, r in if f == .entries { _ = try r.list { r in var k = 0, g: GUID?, says = false; let from = r.pos
      try self.each(.VariableDataMapEntry, &r) { f, r in
        if f == .variableField { k = try r.varuint() }
        if f == .variableData { says = true; try self.each(.VariableData, &r) { f, r in if f == .value { try self.each(.VariableAnyValue, &r) { f, r in
          if f == .alias { g = try self.link(&r) } else if f == .fontStyleValue { try self.each(.VariableFontStyle, &r) { f, r in if f == .asString || f == .asFloat { g = try self.alias(&r).alias } } } } } } } }
      // Figma writes these two as a question and as a search, a little deeper.
      if g == nil, says, k == 12 || k == 13, let v = try self.fields("VariableDataMapEntry", Data(bytes: r.base + from, count: r.pos - from))["variableData"], let any = try self.fields("VariableData", v)["value"], let t = try self.times(self.fields("VariableAnyValue", any)) { g = try self.read(t.alias) { try self.link(&$0) }; by = (by ?? [:]).merging([UInt8(k): t.by]) { $1 } }
      if g == nil, k == 10 || k == Scene.variants { let d = Data(bytes: r.base + from, count: r.pos - from)
        if k == 10 { if let v = try self.fields("VariableDataMapEntry", d)["variableData"], let any = try self.fields("VariableData", v)["value"], let a = try self.asked(self.fields("VariableAnyValue", any)) { g = try self.read(a) { try self.link(&$0) } } } else if let l = try self.variantLinks(entry: d) { variants = l } }
      // A number with nothing behind it follows nothing, though the component's does.
      if let g = says ? g : PropsData.noVariable, k > 0, k < 200 { out[UInt8(k)] = g } } } }
    return (out.isEmpty ? nil : out, variants, by) }
  func link(_ r: inout Reader) throws -> GUID? {
    var g: GUID?; try each(.VariableID, &r) { n, r in if n == .guid { g = try r.guid() } else if n == .assetRef { try self.each(.AssetRef, &r) { n, r in if n == .key { g = self.varKeys[try r.string()] } } } }; return g }
  func stopVars(_ r: inout Reader) throws -> [(Int, GUID)]? {
    var out: [(Int, GUID)] = [], k = 0
    _ = try r.list { r in try self.each(.ColorStopVar, &r) { f, r in if f == .colorVar, let g = try self.alias(&r).alias { out.append((k, g)) } }; k += 1 }
    return out.isEmpty ? nil : out }
}

/// Brings the layers of a page up to date with the modes in force, a little at a time: what is in view first, then the rest.
/// Layers are built aside, with the document but between everybody else's turns, and put in place on the main thread.
public final class Relook: @unchecked Sendable {
  private let e: Engine, page: Node, nodes: [Node]?, view: CGRect
  private let lock = NSLock(); private var stopped = false
  private struct Unit { let node: Node, whole: Bool, near: Bool }
  /// On the main thread: these places look different now. Then whether everything in view is done, or all of it.
  public var changed: ([CGRect]) -> Void = { _ in }, seen: () -> Void = {}, done: () -> Void = {}
  /// How long the main thread was kept at most, and in how many turns.
  public private(set) var longest = 0.0, turns = 0, layers = 0
  /// Asked for with `compares`: what is drawn in another way than before. Known once `seen` is called.
  public var compares = false; public private(set) var sight = InView()
  public var differs: Bool { sight.changed > 0 }

  /// `nodes`: only these and what is in them. Nil is the whole page.
  public init(_ e: Engine, _ page: Node, nodes: [Node]? = nil, view: CGRect) { self.e = e; self.page = page; self.nodes = nodes; self.view = view }
  public func stop() { lock.lock(); stopped = true; lock.unlock() }
  private var isStopped: Bool { lock.lock(); defer { lock.unlock() }; return stopped }
  public func start() { let t = Thread { self.run() }; t.stackSize = 16 << 20; t.qualityOfService = .userInteractive; t.start() }

  /// Everything at once, for tools without a window.
  public static func all(_ s: Scene, _ page: Node, nodes: [Node]? = nil) {
    for o in nodes ?? page.children { guard let f = try? s.layer(o.index) else { continue }; mirror(o, f, {}); s.modes.settle(f); _ = take(o, f, sizes: true); o.dirty() } ; if nodes == nil, let p = try? s.load(page.index) { page.p = p }; page.dirty() }

  private func run() {
    var units: [Unit] = [], again: [Unit] = []
    e.shared { pause in units = self.plan(pause) }
    let near = units.filter(\.near), far = units.filter { !$0.near }
    pass(near, &again); pass(again, &again, last: true); again = []; if isStopped { return }; DispatchQueue.main.sync { if !self.isStopped { self.seen() } }
    pass(far, &again); pass(again, &again, last: true); if isStopped { return }; DispatchQueue.main.sync { if !self.isStopped { self.done() } }
  }
  private func weight(_ n: Node, _ most: Int) -> Int { var c = 1, todo = [n]; while let k = todo.popLast(), c < most { if k.hasChildren, k.loaded { c += k.children.count; todo += k.children } }; return c }
  private func plan(_ pause: () -> Bool) -> [Unit] {
    var out: [(Unit, CGFloat)] = []
    func add(_ n: Node, _ deep: Int) {
      if isStopped { return }; _ = pause(); let box = n.extent.applying(n.toPage), near = box.intersects(view), far = hypot(box.midX - view.midX, box.midY - view.midY)
      if n.p.type == "INSTANCE" || n.insideInstance || e.scene.modes.numbers || deep > 12 || weight(n, 600) < 600 { out.append((Unit(node: n, whole: true, near: near), far)); return }
      out.append((Unit(node: n, whole: false, near: near), far)); for c in n.children { add(c, deep + 1) } }
    for n in nodes ?? page.children { add(n, 0) }
    return out.sorted { $0.1 < $1.1 }.map(\.0) }
  private func pass(_ l: [Unit], _ again: inout [Unit], last: Bool = false) {
    var i = 0
    while i < l.count, !isStopped {
      // A handful of layers at a time, so that each turn of the main thread is short.
      var made: [(unit: Unit, stamp: Int, new: Node, eyed: InView)] = [], size = 0
      e.shared { pause in let scene = self.e.scene
        while i < l.count, size < 1200, !self.isStopped { let u = l[i]; i += 1; guard u.node.top === self.page else { continue }
          let stamp = u.node.stamp; guard let f = try? scene.layer(u.node.index) else { continue }
          if u.whole { size += Self.mirror(u.node, f) { _ = pause() }; if scene.modes.numbers { scene.modes.breathe = { _ = pause() }; if u.node.loaded || u.near { scene.modes.settle(f) }; scene.modes.breathe = nil } } else { size += 1 }
          made.append((u, stamp, f, compares && u.near ? InView(u.node, f, deep: u.whole, in: view) { _ = pause() } : .init())); _ = pause() } }
      if made.isEmpty { continue }; var late: [Unit] = [], k = 0
      while k < made.count { DispatchQueue.main.sync { if isStopped { k = made.count; return }
        let t = DispatchTime.now().uptimeNanoseconds; var boxes: [CGRect] = []
        e.sync { let sizes = e.scene.modes.numbers
          while k < made.count, DispatchTime.now().uptimeNanoseconds - t < 5_000_000 { let (u, stamp, f, eyed) = made[k]; k += 1; guard u.node.top === page else { continue }
            if !last, u.whole, u.node.stamp != stamp || !Self.fits(u.node, f) { late.append(u); continue }; let was = sizes ? u.node.extent.applying(u.node.toPage) : .null
            sight.add(eyed); if u.whole { layers += Self.take(u.node, f, sizes: sizes) } else { u.node.p = f.p; u.node.copy = nil; layers += 1 }
            if sizes { u.node.dirty(); var n: Node? = u.node; while let q = n { q.copy = nil; n = q.parent } } else { var n: Node? = u.node; while let q = n { q.touch(); q.copy = nil; n = q.parent } }
            boxes.append(was.union(u.node.extent.applying(u.node.toPage))) }
          boxes = e.painter.affected(boxes) }
        changed(boxes); turns += 1; longest = max(longest, Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6) } }
      made = []; again += late } }

  /// Builds as much of `f` as has been looked at in `o`. Returns how many layers that was.
  @discardableResult private static func mirror(_ o: Node, _ f: Node, _ pause: () -> Void) -> Int {
    guard o.loaded else { return 1 }; let a = o.children, b = f.children; var n = 1; if a.count % 16 == 0 { pause() }
    if a.count == b.count { for (x, y) in zip(a, b) where x.index == y.index { n += mirror(x, y, pause) } }; pause(); return n }
  private static func fits(_ o: Node, _ f: Node) -> Bool { !o.loaded || f.loaded && (o.children.count != f.children.count || zip(o.children, f.children).allSatisfy { $0.index != $1.index || fits($0, $1) }) }
  /// Gives the layers on screen what the new ones have. They stay the same objects, so a selection survives.
  private static func take(_ o: Node, _ f: Node, sizes: Bool) -> Int {
    // What was drawn of it before goes at once, or a page would hold the old look of all its layers beside the new one.
    o.p = f.p; o.touch(); o.copy = nil; if sizes { o.cachedExtent = nil }
    guard o.loaded else { if f.loaded { o.children = f.children } else { o.hasChildren = f.hasChildren; o.loader = f.loader }; return 1 }
    let old = o.children, new = f.children; var n = 1
    if old.count == new.count, zip(old, new).allSatisfy({ $0.index == $1.index }) { for (a, b) in zip(old, new) { n += take(a, b, sizes: sizes) } }
    else { var spare = Dictionary(grouping: old, by: \.index); o.children = new.map { x in guard let k = spare[x.index]?.popLast() else { return x }; n += take(k, x, sizes: sizes); return k } }
    return n }
}
