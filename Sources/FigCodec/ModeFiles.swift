import Foundation
import CoreGraphics

/// One mode of a collection as a file of design tokens: the variables at the top, one value each, and in `$extensions` what only variables have.
/// Links inside the collection are links in the file. One to another collection stands there as its value, with where it leads beside it.
extension Modes {
  /// The places where a file calls a scope by another name.
  private static let calls = ["STROKE": "STROKE_COLOR"]
  static func scope(out s: String) -> String { calls[s] ?? s }
  static func scope(in s: String) -> String { calls.first { $0.value == s }?.key ?? s }
  /// A value without links, in full: what is read back is the same to the last bit.
  static func token(_ v: Value) -> TokenValue {
    func whole(_ x: CGFloat) -> TokenValue { .number(Double(Float(x))) }
    switch v {
    case .color(let c): return .object([("colorSpace", .text("srgb")), ("components", .list(c.prefix(3).map(whole))), ("alpha", whole(c.count > 3 ? c[3] : 1)), ("hex", .text("#" + c.prefix(3).map { String(format: "%02X", Int((min(max($0, 0), 1) * 255).rounded())) }.joined()))])
    case .number(let d): return whole(CGFloat(d)); case .text(let s): return .text(s); case .bool(let b): return .number(b ? 1 : 0); default: return .null } }
  /// How files name a variable or a collection: by the key of its library, or by its place in this file.
  private func mark(_ g: GUID, _ kind: String) -> String {
    if let i = scene.byGUID[g], (try? scene.own(i))?["sourceLibraryKey"] != nil, let k = key(g) { return "\(kind):\(k)/-1:-1" }; return "\(kind):\(g >> 32):\(g & 0xffffffff)" }
  /// What a link to another collection says about where it leads.
  func alias(_ to: GUID, name: String, set: GUID, _ title: String) -> TokenValue { .object([("targetVariableId", .text(mark(to, "VariableID"))), ("targetVariableName", .text(name)), ("targetVariableSetId", .text(mark(set, "VariableCollectionId"))), ("targetVariableSetName", .text(title))]) }

  /// Every mode of a collection, or one of them, as a file each.
  public func files(of set: GUID, only: GUID? = nil, _ pause: () -> Void = {}) throws -> [(name: String, data: Data)] {
    let all = groups(items: true, empty: true, pause); guard var g = all.first(where: { $0.id == set }) else { throw Refusal(message: "That collection isn't there any more") }; let any = !g.items.isEmpty; g.items.removeAll(where: \.kind.isMotion)
    guard !g.items.isEmpty else { throw Refusal(message: any ? "Timing and easing variables can't be exported yet" : "There are no variables to export") }; guard only == nil || g.modes.contains(where: { $0.id == only }) else { throw Refusal(message: "That mode isn't there any more") }
    var home: [GUID: (set: Group, name: String)] = [:]; for s in all { for v in s.items { home[v.id] = (s, v.name) } }
    // Some libraries have two variables of one name. Only the first of them would be read again, so the second gets a number.
    var names: [GUID: String] = [:], taken = Set<String>(), above = Set<String>(); for v in g.items { var t = v.name, n = 2; while !taken.insert(t).inserted { t = "\(v.name) \(n)"; n += 1 }; names[v.id] = t; var p = t; while !Self.split(p).up.isEmpty { p = Self.split(p).up; above.insert(p) } }
    /// A variable with the name of a group is the root of that group.
    func way(_ v: GUID) -> [String] { let n = names[v]!; return n.split(separator: "/").map(String.init) + (above.contains(n) ? ["$root"] : []) }
    let more = g.items.map { details($0.id) }
    final class Branch { var kids: [(String, Branch)] = [], at: [String: Branch] = [:], token: TokenValue?
      func down(_ p: ArraySlice<String>) -> Branch { guard let f = p.first else { return self }; if let k = at[f] { return k.down(p.dropFirst()) }; let b = Branch(); kids.append((f, b)); at[f] = b; return b.down(p.dropFirst()) }
      var value: TokenValue { token ?? .object(kids.map { ($0.0, $0.1.value) }) } }
    var files: [(String, Data)] = [], n = 0; let titles = unique(g.modes.map { $0.name.map { "/:".contains($0) ? "-" : String($0) }.joined() })
    for (k, m) in g.modes.enumerated() where only == nil || m.id == only { let root = Branch()
      for (j, v) in g.items.enumerated() { n += 1; if n % 32 == 0 { pause() }
        let to: GUID? = if case .link(let x)? = v.values.indices.contains(k) ? v.values[k] : nil { x } else { nil }, near = to.flatMap { home[$0]?.set.id == g.id ? $0 : nil }
        // Without any value there is nothing to write down.
        guard let worth = near.map({ TokenValue.text("{" + way($0).joined(separator: ".") + "}") }) ?? shown(v.id, set: g.id, mode: m.id).map(Self.token), worth != .null else { continue }
        var t: [(String, TokenValue)] = [("$type", .text(v.kind == .color ? "color" : v.kind == .text ? "string" : "number")), ("$value", worth)], x: [(String, TokenValue)] = [("com.figma.variableId", .text(mark(v.id, "VariableID")))]
        if !v.note.isEmpty { t.append(("$description", .text(v.note))) }; let d = more[j]
        if d?.hidden == true { x.append(("com.figma.hiddenFromPublishing", .bool(true))) }; if let s = d?.scopes, !s.isEmpty { x.append(("com.figma.scopes", .list(d!.isEverywhere ? [.text(Self.everywhere)] : s.map { .text(Self.scope(out: $0)) }))) }
        if v.kind == .text || v.kind == .bool { x.append(("com.figma.type", .text(v.kind == .text ? "string" : "boolean"))) }
        if near == nil, let to, let h = home[to] { x.append(("com.figma.aliasData", alias(to, name: h.name, set: h.set.id, h.set.name))) }
        if let c = d?.code, !c.isEmpty { x.append((Self.mark, .object([("code", .object(Self.platforms.compactMap { p in c[p.code].map { (p.code, .text($0)) } }))]))) }
        t.append(("$extensions", .object(x))); root.down(way(v.id)[...]).token = .object(t) }
      guard case .object(let l) = root.value else { continue }; files.append((titles[k] + ".tokens.json", TokenValue.object(l + [("$extensions", .object([("com.figma.modeName", .text(m.name))]))]).long)) }
    return files }

  // MARK: Reading
  /// Finds the variables that a file means.
  final class Finder {
    private let m: Modes, sets: [Group]; private var names: [GUID: [String: Item]] = [:], keys: [String: GUID]?, sets2: [String: GUID]?
    init(_ m: Modes) { self.m = m; sets = m.groups(items: true, empty: true); for g in sets { names[g.id] = Dictionary(g.items.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a }) } }
    /// "VariableID:12:34" is a place in this file, "VariableID:key/-1:-1" one in a library.
    private func id(_ s: String?, _ known: () -> [String: GUID]) -> GUID? {
      guard let s, let c = s.firstIndex(of: ":") else { return nil }; let t = s[s.index(after: c)...]; if let k = t.firstIndex(of: "/") { return known()[String(t[..<k])] }
      let n = t.split(separator: ":").compactMap { UInt64($0) }; return n.count == 2 && n[0] < 1 << 32 && n[1] < 1 << 32 ? n[0] << 32 | n[1] : nil }
    private func all() -> [String: GUID] { if let keys { return keys }; var l: [String: GUID] = [:]; for g in sets { for v in g.items { if let k = m.key(v.id), l[k] == nil { l[k] = v.id } } }; keys = l; return l }
    private func homes() -> [String: GUID] { if let sets2 { return sets2 }; var l: [String: GUID] = [:]; for g in sets { if let k = m.key(g.id), l[k] == nil { l[k] = g.id } }; sets2 = l; return l }
    /// By its id, then by its name in the collection with that id, then by its name in a collection with that name.
    /// Two files often use the same numbers, so a number that leads to another name only counts when no name fits.
    func find(_ a: TokenValue, _ kind: Kind) -> GUID? {
      let name = (a["targetVariableName"]?.text).map { $0.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "/") }, id = id((a["targetVariableId"] ?? a["targetVariableID"])?.text, all), home = id2(a), title = a["targetVariableSetName"]?.text
      let direct = id.flatMap { g in m.variable(g).flatMap { !$0.gone && $0.kind == kind ? (g, $0.name) : nil } }; if let direct, name == nil || direct.1 == name { return direct.0 }
      if let name { if let home, let v = names[home]?[name], v.kind == kind { return v.id }; for g in sets where g.name == title { if let v = names[g.id]?[name], v.kind == kind { return v.id } } }
      return direct?.0 }
    private func id2(_ a: TokenValue) -> GUID? { id((a["targetVariableSetId"] ?? a["targetVariableSetID"])?.text, homes) }
    /// By the path of a link: in this collection, or with the name of another one in front.
    func find(_ path: [String], in set: GUID, _ kind: Kind) -> GUID? {
      if let v = names[set]?[path.joined(separator: "/")], v.kind == kind { return v.id }; let rest = path.dropFirst().joined(separator: "/"); guard !rest.isEmpty else { return nil }
      for g in sets where TokenFile.clean(g.name) == path[0] { if let v = names[g.id]?[rest], v.kind == kind { return v.id } }; return nil } }

  /// Whether two values are written the same.
  static func same(_ a: Value, _ b: Value) -> Bool {
    switch (a, b) { case (.number(let x), .number(let y)): Float(x) == Float(y); case (.color(let x), .color(let y)): x.count == y.count && Swift.zip(x, y).allSatisfy { Float($0) == Float($1) }; default: a == b } }

  /// Gives many variables a value in one mode, as one change. `else` is what one gets that would go round in a circle, looking at how all of them are in the end.
  func assign(_ l: [(id: GUID, to: Value, else: Value?)], mode: GUID) throws -> (step: Step, lost: Int, changed: [GUID]) {
    let now = Dictionary(l.map { x in (x.id, variable(x.id)?.values.first { $0.mode == mode }?.value) }, uniquingKeysWith: { a, _ in a }); let l = l.filter { x in now[x.id]!.map { !Self.same($0, x.to) } ?? true }; var new: [GUID: Value] = [:], links = Set(l.lazy.filter { !$0.to.leads.isEmpty }.map(\.id)), lost = 0
    func leads(_ from: GUID, _ g: GUID) -> Bool { var seen: Set<GUID> = [from], todo = [from]
      while let x = todo.popLast() { if x == g { return true }; for v in variable(x)?.values ?? [] where v.mode != mode || new[x] == nil && !links.contains(x) { for y in v.value.leads where seen.insert(y).inserted { todo.append(y) } }; for y in new[x]?.leads ?? [] where seen.insert(y).inserted { todo.append(y) } }; return false }
    for x in l where !links.contains(x.id) { new[x.id] = x.to }
    for x in l where links.contains(x.id) { let round = x.to.leads.contains { leads($0, x.id) }; links.remove(x.id); if round { lost += 1; new[x.id] = x.else ?? now[x.id] ?? nil } else { new[x.id] = x.to } }
    var data: [Int: Data] = [:], ids: [GUID] = []
    for x in l { guard let v = new[x.id], let i = scene.byGUID[x.id], let kind = variable(x.id)?.kind, now[x.id]!.map({ !Self.same($0, v) }) ?? true else { continue }
      let was = try scene.own(i)["variableDataValues"] ?? Data([0]), one = try stored(v, kind); var list = try scene.items("VariableDataValuesEntry", scene.fields("VariableDataValues", was)["entries"])
      if let at = try list.firstIndex(where: { try guid(scene.fields("VariableDataValuesEntry", $0)["modeID"]) == mode }) { list[at] = try scene.rewrite("VariableDataValuesEntry", list[at], ["variableData": one]) } else { list.append(try scene.rewrite("VariableDataValuesEntry", Data([0]), ["modeID": encoded(guid: mode), "variableData": one])) }
      data[i] = try scene.rewrite("VariableDataValues", was, ["entries": encoded(list: list)]); ids.append(x.id) }
    guard !ids.isEmpty else { return (Step(), lost, []) }; let numbers = Set(ids.filter { variable($0)?.kind == .number })
    return (try work(ids + (numbers.isEmpty ? [] : faded(by: numbers))) { s in try amend(data.keys.sorted(), s) { ["variableDataValues": data[$0]!] }; return ids }, lost, ids) }

  /// Gives one mode the values of a file. Only variables that are there under the same name and hold the same kind change, and only their values.
  /// `lost` counts those that should follow something that isn't here, or would lead in a circle: they hold a plain value.
  public func bring(_ f: ModeFile, to set: GUID, mode: GUID) throws -> (step: Step, matched: Int, changed: Int, left: Int, lost: Int) {
    _ = try home(set); guard modes(of: set).contains(where: { $0.id == mode }) else { throw Refusal(message: "That mode isn't there any more") }
    let look = Finder(self), by = Dictionary(members(set).map { ($0.v.name, $0) }, uniquingKeysWith: { a, _ in a }); var matched = 0, lost = 0, l: [(id: GUID, to: Value, else: Value?)] = []
    for t in f.list { guard let x = by[t.name], x.v.kind == t.kind else { continue }; matched += 1
      let now = x.v.values.first { $0.mode == mode }?.value, r = f.value(t) { a, path, kind in a.flatMap { look.find($0, kind) } ?? path.flatMap { look.find($0, in: set, kind) } }; if r.lost { lost += 1 }
      guard let v = r.value else { continue }; if let now, Self.same(now, v) { continue }; let worth = shown(x.id, set: set, mode: mode)
      // Files can't say that a color is worked out. As long as it comes out the same, it stays.
      if case .formula? = now, v.leads.isEmpty, let worth, Self.same(worth, v) { continue }
      l.append((x.id, v, r.plain ?? worth)) }
    let r = try assign(l, mode: mode); return (r.step, matched, r.changed.count, f.list.count - matched + f.skipped, lost + r.lost) }

  /// A collection out of files, one mode for each. Only what is in all of them, of the same kind, becomes a variable. `empty`: a collection with nothing in it that takes them.
  public func make(_ files: [ModeFile], name: String = "Collection", in empty: GUID? = nil) throws -> (step: Step, set: GUID, made: Int, left: Int, lost: Int) {
    guard let first = files.first else { throw Refusal(message: "There is nothing to import") }; let at = files.map { f in Dictionary(f.list.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a }) }
    let l = first.list.filter { t in at.allSatisfy { $0[t.name]?.kind == t.kind } }, left = at.reduce(into: Set<String>()) { $0.formUnion($1.keys) }.count - l.count + (files.map(\.skipped).max() ?? 0)
    guard !l.isEmpty else { throw Refusal(message: files.count > 1 ? "These files have no tokens in common that can become variables" : "There are no tokens in “\(first.file)” that can become variables") }
    if let empty { _ = try home(empty); guard members(empty).isEmpty else { throw Refusal(message: "This collection isn't empty") } }
    let look = Finder(self), new = Dictionary(uniqueKeysWithValues: l.map { ($0.name, (id: nextID(), kind: $0.kind)) }); var set: GUID = 0, lost = 0, after: [GUID: Set<GUID>] = [:]
    /// Whether following `from` comes to `g`, among the new ones.
    func leads(_ from: GUID, _ g: GUID) -> Bool { var seen: Set<GUID> = [from], todo = [from]; while let x = todo.popLast() { if x == g { return true }; for y in after[x] ?? [] where seen.insert(y).inserted { todo.append(y) } }; return false }
    let step = try scene.recorded {
      var places: [GUID] = []; let titles = unique(files.map(\.name))
      if let empty { set = empty; let old = modes(of: set); if old.count == 1 { if old[0].name != titles[0] { _ = try rename(mode: old[0].id, of: set, to: titles[0]) }; places = [old[0].id] }
        for t in titles.dropFirst(places.count) { var n = t, k = 2; let there = Set(modes(of: set).map(\.name)); while there.contains(n) { n = "\(t) \(k)"; k += 1 }; places.append(try addMode(n, to: set).1) } }
      else { let taken = Set(groups(items: true, empty: true).map(\.name)); var n = name, k = 2; while taken.contains(n) { n = "\(name) \(k)"; k += 1 }; set = try addSet(n, modes: titles).1; places = modes(of: set).map(\.id) }
      let order = modes(of: set).map(\.id)
      let made = try l.map { t -> New in let id = new[t.name]!.id; var v = [Value?](repeating: nil, count: order.count)
        for (k, f) in files.enumerated() { guard let p = order.firstIndex(of: places[k]), let x = at[k][t.name] else { continue }
          let r = f.value(x) { a, path, kind in a.flatMap { look.find($0, kind) } ?? path.flatMap { w in new[w.joined(separator: "/")].flatMap { $0.kind == kind ? $0.id : nil } ?? look.find(w, in: set, kind) } }
          if r.lost { lost += 1 }; guard let y = r.value else { v[p] = r.plain; continue }; if y.leads.contains(where: { leads($0, id) }) { lost += 1; v[p] = r.plain; continue }; after[id, default: []].formUnion(y.leads); v[p] = y }
        return New(t.name, t.kind, v, note: t.note, id: id).with(try t.more.map(fields) ?? [:]) }
      _ = try add(made, to: set, check: false) }
    return (step, set, l.count, left, lost) }
}

/// The tokens of one file that variables can hold, for one mode. What stands in it is taken as it is meant for import: colors in sRGB or HSL, sizes in px, durations in s, one name of a font.
public struct ModeFile: Sendable {
  struct One: Sendable { let name: String, kind: Modes.Kind, value: TokenValue, alias: TokenValue?, note: String, more: Modes.Details? }
  /// The name of its mode, and that of the file.
  public let name: String, file: String; private(set) var list: [One] = []
  /// Tokens that can't be variables, or have the name of one before them.
  public private(set) var skipped = 0
  private var at: [String: Int] = [:], top: String?
  public var count: Int { list.count }
  /// Whether a file holds whole collections with all their modes, as "Save this file's collections" writes them.
  public static func isWhole(_ d: Data) -> Bool { (try? TokenValue(d))?.object?.contains { own($0.1) } == true }
  private static func own(_ v: TokenValue) -> Bool { v["$extensions"]?[Modes.mark]?["set"] != nil }

  /// `to`: the collection and the mode it is meant for. Out of a file with whole collections, those of the same names are taken.
  public init(_ file: String, _ d: Data, for to: (set: String, mode: String)? = nil) throws {
    self.file = file; let root = try TokenValue(d); guard case .object(let l) = root else { throw Refusal(message: "“\(file)” has no design tokens in it") }
    if l.contains(where: { Self.own($0.1) }) {
      let f = try TokenFile([(file, d)]); guard let k = f.sets.count == 1 ? 0 : f.sets.firstIndex(where: { $0.name == to?.set }) else { throw Refusal(message: "“\(file)” has \(f.sets.count) collections in it, and none is called “\(to?.set ?? "")”") }
      let s = f.sets[k]; guard let m = s.modes.count == 1 ? 0 : s.modes.firstIndex(where: { $0 == to?.mode }) else { throw Refusal(message: "“\(file)” has \(s.modes.count) modes in it, and none is called “\(to?.mode ?? "")”") }
      name = s.modes[m]; top = s.top.map(TokenFile.clean); skipped = f.skipped.count
      for t in f.list where t.set == k { guard t.values.indices.contains(m), let x = t.values[m], x != .null else { continue }; put(One(name: t.name, kind: t.kind, value: x, alias: nil, note: t.note, more: t.more)) } }
    else { name = root["$extensions"]?["com.figma.modeName"]?.text ?? TokenFile.short(file); var bare: [One] = [], seen = Set<String>()
      func go(_ v: TokenValue, _ path: [String], _ type: String?, _ deep: Int, _ kinds: inout [String: Modes.Kind]) {
        guard let l = v.object, deep < 60 else { return }; let type = v["$type"]?.text ?? type
        if let x = v["$value"] {
          let clean = path.map(TokenFile.clean).filter { !$0.isEmpty }, n = clean.joined(separator: "/"); guard !clean.isEmpty else { return }; guard seen.insert(n).inserted else { skipped += 1; return }
          let e = v["$extensions"]; var kind = Self.kind(type, x, e), more: Modes.Details?; if kind == nil, type == nil, TokenFile.link(x) != nil { kind = .color; bare.append(One(name: n, kind: .color, value: x, alias: nil, note: "", more: nil)) }
          guard let kind else { skipped += 1; return }
          let scopes = e?["com.figma.scopes"]?.list?.compactMap(\.text).map(Modes.scope(in:)), code = (e?[Modes.mark]?["code"] ?? e?["com.figma.codeSyntax"])?.object, hidden = e?["com.figma.hiddenFromPublishing"]?.bool ?? false, known = e?["com.figma.variableId"] != nil
          // In a file from a design, no scopes means that it is offered nowhere. In any other it says nothing.
          if scopes != nil || code != nil || hidden || known { let can = Set(Modes.places(for: kind).map(\.code)); more = .init(scopes: scopes.map { l in l.contains(Modes.everywhere) ? [Modes.everywhere] : l.filter(can.contains) } ?? (known ? [] : [Modes.everywhere]), code: Dictionary((code ?? []).compactMap { k, v in v.text.flatMap { t in Modes.platforms.first { $0.code.lowercased() == k.lowercased() }.map { ($0.code, t) } } }, uniquingKeysWith: { a, _ in a }), hidden: hidden, note: "") }
          kinds[n] = kind; put(One(name: n, kind: kind, value: x, alias: e?["com.figma.aliasData"], note: v["$description"]?.text ?? "", more: more)); return }
        for (k, x) in l where !k.hasPrefix("$") || k == "$root" { go(x, k == "$root" ? path : path + [k], type, deep + 1, &kinds) } }
      var kinds: [String: Modes.Kind] = [:]; go(root, [], nil, 0, &kinds)
      // A link without a type has that of what it leads to.
      for b in bare { var n = b.name, k = 0; while k < 32, let i = at[n], let p = TokenFile.link(list[i].value) { n = p.joined(separator: "/"); k += 1 }; if let i = at[b.name], let to = at[n], to != i { let o = list[i]; list[i] = One(name: o.name, kind: list[to].kind, value: o.value, alias: o.alias, note: o.note, more: o.more) } } }
    guard !list.isEmpty else { throw Refusal(message: skipped > 0 ? "The tokens in “\(file)” are of kinds variables can't hold" : "There are no design tokens in “\(file)”") } }
  private mutating func put(_ t: One) { if at[t.name] == nil { at[t.name] = list.count; list.append(t) } }

  /// What a token becomes, if its value is one that can be taken.
  private static func kind(_ type: String?, _ x: TokenValue, _ e: TokenValue?) -> Modes.Kind? {
    let k: Modes.Kind? = switch type { case "color": .color; case "number": e?["com.figma.type"]?.text == "boolean" ? .bool : .number; case "dimension", "duration": .number; case "string", "fontFamily": .text; case "boolean": .bool; default: nil }
    guard let k else { return nil }; if TokenFile.link(x) != nil { return k }
    if type == "dimension" || type == "duration" { return x["value"]?.number != nil && x["unit"]?.text == (type == "dimension" ? "px" : "s") ? k : nil }
    if k == .color, x.object != nil, !["srgb", "hsl"].contains(x["colorSpace"]?.text) { return nil }; return plain(x, k) == nil ? nil : k }
  private static func plain(_ x: TokenValue, _ k: Modes.Kind) -> Modes.Value? {
    switch k { case .color: TokenFile.colour(x).map { .color($0) }; case .number: (x.number ?? x["value"]?.number).map { .number($0) }; case .bool: (x.bool ?? x.number.map { $0 != 0 }).map { .bool($0) }; case .text: x.text.map { .text($0) }; case .timing, .easing: nil } }
  /// What a token is worth, links followed inside the file.
  private func end(_ x: TokenValue, _ k: Modes.Kind, _ deep: Int = 0) -> Modes.Value? {
    guard deep < 32 else { return nil }; guard let p = TokenFile.link(x) else { if let c = x["color"], let o = x["opacity"], k == .color { guard case .color(let a)? = end(c, .color, deep + 1), case .number(let b)? = end(o, .number, deep + 1) else { return nil }; return Formula.tint(.color(a), .number(b)).result([.color(a), .number(b)]) }; return Self.plain(x, k) }
    guard let i = at[near(p).joined(separator: "/")], list[i].kind == k else { return nil }; return end(list[i].value, k, deep + 1) }
  /// Links in a file with whole collections start with the name of theirs.
  private func near(_ p: [String]) -> [String] { top != nil && p.count > 1 && p[0] == top ? Array(p.dropFirst()) : p }
  /// The value of a token. `find` looks up what an alias or a link leads to. When it isn't there, the plain value counts, if there is one.
  func value(_ t: One, _ find: (TokenValue?, [String]?, Modes.Kind) -> GUID?) -> (value: Modes.Value?, plain: Modes.Value?, lost: Bool) {
    let plain = end(t.value, t.kind); if let a = t.alias { if let g = find(a, nil, t.kind) { return (.link(g), plain, false) }; return (plain, plain, true) }
    func deep(_ x: TokenValue, _ k: Modes.Kind) -> Modes.Value? { TokenFile.link(x).map { p in find(nil, near(p), k).map { .link($0) } } ?? Self.plain(x, k) }
    if TokenFile.link(t.value) != nil { if let v = deep(t.value, t.kind) { return (v, plain, false) }; return (plain, plain, true) }
    if t.kind == .color, let c = t.value["color"], let o = t.value["opacity"] { if let a = deep(c, .color), let b = deep(o, .number) { return (.formula(.tint(a, b)), plain, false) }; return (plain, plain, true) }
    return (plain, plain, plain == nil) }
}

/// Several files in one, not made smaller.
enum Bundled {
  static func zip(_ files: [(name: String, data: Data)]) -> Data {
    var out = Data(), list = Data(); func put(_ d: inout Data, _ v: Int, _ n: Int) { for s in 0..<n { d.append(UInt8(truncatingIfNeeded: v >> (8 * s))) } }
    for (name, body) in files {
      var sum = Checksum(); sum.add(body); let at = out.count, path = Data(name.utf8)
      func common(_ d: inout Data) { for (v, n) in [(20, 2), (0x800, 2), (0, 2), (0, 2), (0x5C21, 2), (sum.value, 4), (body.count, 4), (body.count, 4), (path.count, 2), (0, 2)] { put(&d, v, n) } }
      put(&out, 0x04034b50, 4); common(&out); out += path + body
      put(&list, 0x02014b50, 4); put(&list, 20, 2); common(&list); for (v, n) in [(0, 2), (0, 2), (0, 2), (0, 4), (at, 4)] { put(&list, v, n) }; list += path }
    let start = out.count; out += list; for (v, n) in [(0x06054b50, 4), (0, 4), (files.count, 2), (files.count, 2), (list.count, 4), (start, 4), (0, 2)] { put(&out, v, n) }; return out }
}
extension Modes {
  /// All modes of a collection as one zip, with a file for each.
  public func bundle(of set: GUID, _ pause: () -> Void = {}) throws -> Data { Bundled.zip(try files(of: set, pause)) }
}
