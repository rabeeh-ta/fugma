import Foundation
import CoreGraphics

/// Making variables: sets of them, the modes a set has, and the variables themselves. Everything is one step that can be taken back.
/// Records are the same as other programs write them: sets and variables both live on the page that is never shown, and a variable names its set.
extension Modes {
  /// A variable to be made. `values` go with the modes of its set; what is missing takes the first one, or what a new variable has.
  public struct New { public var name: String, kind: Kind, values: [Value?], note = "", id: GUID?; /// Other fields of its record, as they are written.
    var more: [String: Data] = [:]
    public init(_ name: String, _ kind: Kind, _ values: [Value?] = [], note: String = "", id: GUID? = nil) { self.name = name; self.kind = kind; self.values = values; self.note = note; self.id = id } }
  /// An id for a variable that others will point at before it is made.
  public func nextID() -> GUID { scene.fresh() }
  /// What a new variable holds.
  public static func start(_ k: Kind) -> Value { switch k { case .color: .color([1, 1, 1, 1]); case .number: .number(0); case .text: .text("Text"); case .bool: .bool(false); case .timing, .easing: .motion(.init(kind: k, text: "–", data: Data(), schema: nil)) } }

  // MARK: Writing records
  private static func number(_ k: Kind) -> Int { switch k { case .bool: 0; case .number: 1; case .text: 2; case .color: 4; case .easing: 15; case .timing: 16 } }
  /// A record with its fields in the order the format numbers them, and without those this file doesn't know.
  func full(_ type: String, _ f: [String: Data]) throws -> Data {
    var l: [(id: Int, d: Data)] = []; for (k, d) in f where scene.knows(type, k) { l.append((try scene.fieldID(type, k), d)) }
    var out = Data(); for (id, d) in l.sorted(by: { $0.id < $1.id }) { out += encoded(id) + d }; out.append(0); return out }
  /// By key when it came from a library, by id when it was made in this file.
  func pointer(_ g: GUID) throws -> Data {
    if let i = scene.byGUID[g], let f = try? scene.own(i), f["sourceLibraryKey"] != nil, let k = f["key"], let s = try? scene.read(k, { try $0.string() }), scene.keyed(s, f["version"].flatMap { v in try? scene.read(v) { try $0.string() } }) == g { return try full("VariableID", ["assetRef": full("AssetRef", ["key": k, "version": f["version"] ?? encoded(text: "")])]) }
    return try full("VariableID", ["guid": encoded(guid: g)]) }
  /// A value as it is stored next to its mode.
  func stored(_ v: Value, _ kind: Kind) throws -> Data {
    if case .motion(let m) = v { return try stored(m, kind) }; guard knows(kind) else { throw Refusal(message: "This file is too old for timing and easing variables") }
    let any: [String: Data], n = Self.number(kind); var type = n
    switch v {
    case .color(let c) where kind == .color: any = ["colorValue": encoded(c[0], c[1], c[2], c.count > 3 ? c[3] : 1)]
    case .number(let d) where kind == .number: guard d.isFinite else { throw Refusal(message: "That is not a number") }; any = ["floatValue": encoded(CGFloat(d))]
    case .text(let t) where kind == .text: any = ["textValue": encoded(text: t)]
    case .bool(let b) where kind == .bool: any = ["boolValue": Data([b ? 1 : 0])]
    case .link(let g): any = ["alias": try pointer(g)]; type = 3
    case .formula(let f): return try stored(f, kind)
    default: throw Refusal(message: "That variable holds something else") }
    return try full("VariableData", ["value": full("VariableAnyValue", any), "dataType": encoded(type), "resolvedDataType": encoded(n)]) }
  private func entries(_ l: [(GUID, Data)]) throws -> [Data] { try l.map { m, d in try full("VariableDataValuesEntry", ["modeID": encoded(guid: m), "variableData": d]) } }
  private func add(_ type: String, _ id: GUID, _ name: String, _ up: GUID, _ order: String, _ more: [String: Data], _ s: Step) throws -> Int {
    let t = try scene.typeID(type)
    return scene.insert(try record(t, id, name, up, order, more), Scene.Head(guid: id, parent: up, order: order, type: t, name: name), s) }
  private func record(_ t: Int, _ id: GUID, _ name: String, _ up: GUID, _ order: String, _ more: [String: Data]) throws -> Data {
    let v = encoded(text: Scene.name(id)); return try full("NodeChange", ["guid": encoded(guid: id), "phase": encoded(0), "parentIndex": scene.parentField(up, order), "type": encoded(t), "name": encoded(text: name), "isPublishable": Data([1]), "version": v, "userFacingVersion": v].merging(more) { $1 }) }
  /// Changes fields of one of these records. Nothing on a page has to be worked out again for it.
  func amend(_ i: Int, _ ch: [String: Data?], _ s: Step) throws { scene.note(i, s); scene.doc.edits[i] = try scene.rewrite("NodeChange", scene.doc.bytes(i), ch.filter { scene.knows("NodeChange", $0.key) }); scene.cache[i] = nil }
  /// The same for many: the new bytes are worked out on several cores, and put in place here.
  func amend(_ l: [Int], _ s: Step, _ ch: @escaping (Int) throws -> [String: Data?]) throws {
    guard l.count > 40 else { for i in l { try amend(i, ch(i), s) }; return }
    for (i, d) in zip(l, try side(l.count) { k in try self.scene.rewrite("NodeChange", self.scene.doc.bytes(l[k]), ch(l[k]).filter { self.scene.knows("NodeChange", $0.key) }) }) { scene.note(i, s); scene.doc.edits[i] = d; scene.cache[i] = nil } }
  /// Work that only reads, side by side. Nothing is written until all of it is done.
  private func side(_ n: Int, _ f: @escaping (Int) throws -> Data) throws -> [Data] {
    var out = [Result<Data, Error>?](repeating: nil, count: n); let turns = min(n, 32)
    out.withUnsafeMutableBufferPointer { b in nonisolated(unsafe) let b = b, f = f; DispatchQueue.concurrentPerform(iterations: turns) { t in autoreleasepool { for k in n * t / turns..<n * (t + 1) / turns { b[k] = Result { try f(k) } } } } }
    return try out.map { try $0!.get() } }
  /// Marks a record as gone. Layers may still point at it, and keep what they show, as other programs do it.
  private func drop(_ i: Int, _ s: Step) throws { if scene.knows("NodeChange", "isSoftDeleted") { try amend(i, ["isSoftDeleted": Data([1])], s) } else { scene.note(i, s); scene.unlist([i]); scene.doc.edits[i] = Data(); scene.cache[i] = nil } }
  private func drop(_ l: [Int], _ s: Step) throws { if scene.knows("NodeChange", "isSoftDeleted") { try amend(l, s) { _ in ["isSoftDeleted": Data([1])] } } else { for i in l { try drop(i, s) } } }
  /// One step. Where a value without any choice of modes becomes another one, that is written down as for any changed value.
  func work(_ watch: [GUID] = [], _ f: (Step) throws -> [GUID]) throws -> Step {
    let was = Dictionary(watch.compactMap { g in plain(g).map { (g, $0) } }, uniquingKeysWith: { a, _ in a })
    return try scene.step { s in wrote(try f(s)); let hit = was.filter { plain($0.key) != $0.value }; if !hit.isEmpty { try keep(hit, s) } } }

  // MARK: What is asked first
  func home(_ g: GUID) throws -> (i: Int, f: [String: Data]) {
    guard let i = scene.byGUID[g], scene.kind(i) == "VARIABLE_SET", !scene.doc.bytes(i).isEmpty, case let f = try scene.own(i), f["isSoftDeleted"] ?? Data([0]) == Data([0]) else { throw Refusal(message: "That collection isn't there any more") }
    guard f["sourceLibraryKey"] == nil else { throw Refusal(message: "This collection comes from a library. Only its values can be changed here") }; return (i, f) }
  func mine(_ g: GUID) throws -> (i: Int, v: Variable) {
    guard let i = scene.byGUID[g], let v = variable(g), !v.gone else { throw Refusal(message: "That variable isn't there any more") }
    guard !v.library else { throw Refusal(message: "This variable comes from a library. Only its values can be changed here") }; return (i, v) }
  private func clean(_ s: String, _ what: String) throws -> String {
    let t = s.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces); guard !t.isEmpty else { throw Refusal(message: "\(what) needs a name") }; return String(t.prefix(300)) }
  /// Names of variables are paths. The marks other programs keep for themselves are refused, as they do.
  private func path(_ s: String) throws -> String {
    let l = try clean(s, "A variable").split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }; guard !l.isEmpty else { throw Refusal(message: "A variable needs a name") }
    guard !l.contains(where: { $0.contains { ".{}".contains($0) } }) else { throw Refusal(message: "Names of variables can't have . { or } in them") }; return l.joined(separator: "/") }
  /// The variables of a set in their order.
  func members(_ set: GUID) -> [(id: GUID, i: Int, v: Variable)] {
    scene.records(of: "VARIABLE").compactMap { i in let g = scene.guid(of: i); guard let v = variable(g), v.set == set, !v.gone else { return nil }; return (g, i, v) }.sorted { $0.v.order.utf8.lexicographicallyPrecedes($1.v.order.utf8) } }
  /// Whether following `from` in any mode comes to `g`.
  private func leads(_ from: GUID, _ g: GUID) -> Bool {
    var seen: Set<GUID> = [from], todo = [from]
    while let k = todo.popLast() { if k == g { return true }; for to in variable(k)?.values.flatMap(\.value.leads) ?? [] where seen.insert(to).inserted { todo.append(to) } }; return false }
  /// A variable can follow another one of its kind, as long as that one doesn't come back to it.
  func allow(_ g: GUID, _ kind: Kind, _ to: GUID) throws {
    guard let v = variable(to), !v.gone else { throw Refusal(message: "The variable to follow isn't there any more") }
    guard v.kind == kind else { throw Refusal(message: "A variable can only follow one of its own kind") }
    guard !leads(to, g) else { throw Refusal(message: g == to ? "A variable can't follow itself" : "“\(v.name)” already follows this one, so that would go round in a circle") } }
  /// The same for everything a value is worked out from.
  func allow(_ g: GUID, _ kind: Kind, _ v: Value) throws {
    if case .link(let to) = v { try allow(g, kind, to) }
    if case .formula(let f) = v { if let t = f.tint { guard kind == .color else { throw Refusal(message: "Only a color can have an opacity") }; try allow(g, .color, t.color); try allow(g, .number, t.percent) } else { for to in v.leads where leads(to, g) { throw Refusal(message: "That would go round in a circle") } } } }
  /// Whether `to` can be followed by `g`. For lists of what to choose from.
  public func canFollow(_ g: GUID, _ to: GUID) -> Bool { guard let v = variable(g) else { return false }; return (try? allow(g, v.kind, to)) != nil }

  // MARK: Sets
  public func addSet(_ name: String, modes: [String] = ["Mode 1"]) throws -> (Step, GUID) {
    let name = try clean(name, "A collection"), modes = try modes.map { try clean($0, "A mode") }; guard scene.doc.schema.index["VariableSetMode"] != nil, scene.knows("NodeChange", "variableDataValues") else { throw Refusal(message: "This file is too old for variables") }
    guard !modes.isEmpty, Set(modes).count == modes.count else { throw Refusal(message: "Every mode needs a name of its own") }; let id = scene.fresh()
    let s = try scene.step { s in
      let up = try scene.attic(s), at = zip(modes, Self.places(modes.count)).map { ($0, scene.fresh(), $1) }
      let i = try add("VARIABLE_SET", id, name, up, scene.newOrders(inRecord: up, 1)[0], ["variableSetModes": encoded(list: at.map { n, g, o in try full("VariableSetMode", ["id": encoded(guid: g), "name": encoded(text: n), "sortPosition": encoded(text: o)]) }), "isCollectionExtendable": Data([1])], s)
      scene.listRecords([i]); wrote([]) }
    return (s, id) }
  /// The first position is the one every design has for its first mode.
  private static func places(_ n: Int) -> [String] { ["!"] + Scene.spread("!", nil, n - 1) }
  public func rename(set g: GUID, to name: String) throws -> Step { let h = try home(g), n = try clean(name, "A collection"); return try work { s in try amend(h.i, ["name": encoded(text: n)], s); return [] } }
  /// Takes a set away with everything in it.
  public func delete(set g: GUID) throws -> Step { let h = try home(g), l = members(g); return try work { s in try drop(l.map(\.i), s); try drop(h.i, s); return l.map(\.id) } }
  /// Puts a set in front of another one, or at the end.
  public func move(set g: GUID, before other: GUID?) throws -> Step {
    let h = try home(g); let all = scene.records(of: "VARIABLE_SET").filter { !scene.isGone($0) }.sorted { scene.heads[$0].order.utf8.lexicographicallyPrecedes(scene.heads[$1].order.utf8) }
    var l = all.filter { $0 != h.i }; let at = other.flatMap { o in l.firstIndex { scene.guid(of: $0) == o } } ?? l.count; l.insert(h.i, at: at); guard l != all else { return Step() }
    let lo = at > 0 ? scene.heads[l[at - 1]].order : "", hi = at + 1 < l.count ? scene.heads[l[at + 1]].order : nil
    func place(_ i: Int, _ o: String, _ s: Step) throws { scene.note(i, s); scene.unlist([i]); try amend(i, ["parentIndex": scene.parentField(scene.heads[i].parent, o)], s); scene.setHeadOrder(i, o); scene.enlist([i]) }
    return try work { s in if hi.map({ lo.utf8.lexicographicallyPrecedes($0.utf8) }) ?? true { try place(h.i, Scene.between(lo, hi), s) } else { for (i, o) in zip(l, Scene.spread("", nil, l.count)) { try place(i, o, s) } }; return [] } }
  /// Puts sets in this order, in one step.
  public func order(sets l: [GUID]) throws -> Step { try scene.recorded { for g in l { _ = try move(set: g, before: nil) } } }

  // MARK: Modes
  private func list(_ f: [String: Data]) throws -> [(id: GUID, name: String, order: String, raw: Data)] {
    try scene.items("VariableSetMode", f["variableSetModes"]).compactMap { d in let m = try scene.fields("VariableSetMode", d); guard let g = guid(m["id"]) else { return nil }
      func text(_ k: String) -> String { m[k].flatMap { try? scene.read($0) { try $0.string() } } ?? "" }; return (g, text("name"), text("sortPosition"), d) }.sorted { $0.order.utf8.lexicographicallyPrecedes($1.order.utf8) } }
  private func one(_ l: [(id: GUID, name: String, order: String, raw: Data)], _ m: GUID) throws -> Int { guard let k = l.firstIndex(where: { $0.id == m }) else { throw Refusal(message: "That mode isn't there any more") }; return k }
  /// A new mode, where everything has the value it has in `from`, or in the first mode.
  public func addMode(_ name: String, to set: GUID, from: GUID? = nil) throws -> (Step, GUID) {
    let h = try home(set), name = try clean(name, "A mode"), l = try list(h.f), id = scene.fresh(), first = try from.map { l[try one(l, $0)].id } ?? l.first?.id; guard !l.contains(where: { $0.name == name }) else { throw Refusal(message: "There is a mode called “\(name)” already") }
    let all = members(set), mode = encoded(guid: id)
    let s = try work { s in
      try amend(h.i, ["variableSetModes": encoded(list: l.map(\.raw) + [full("VariableSetMode", ["id": mode, "name": encoded(text: name), "sortPosition": encoded(text: Scene.between(l.last?.order ?? " ", nil))])])], s)
      try values(all.map(\.i), s) { v in guard let k = v.firstIndex(where: { $0.mode == first }) ?? v.indices.first else { return }; v.append((id, try self.scene.rewrite("VariableDataValuesEntry", v[k].raw, ["modeID": mode]))) }; return all.map(\.id) }
    return (s, id) }
  /// The stored values of variables, to change them.
  private func values(_ l: [Int], _ s: Step, _ f: @escaping (inout [(mode: GUID?, raw: Data)]) throws -> Void) throws {
    try amend(l, s) { [self] i in let was = try scene.own(i)["variableDataValues"] ?? Data([0]); var l = try scene.items("VariableDataValuesEntry", scene.fields("VariableDataValues", was)["entries"]).map { (mode: guid(try scene.fields("VariableDataValuesEntry", $0)["modeID"]), raw: $0) }
    try f(&l); return ["variableDataValues": try scene.rewrite("VariableDataValues", was, ["entries": encoded(list: l.map(\.raw))])] } }
  public func rename(mode m: GUID, of set: GUID, to name: String) throws -> Step {
    let h = try home(set), name = try clean(name, "A mode"), l = try list(h.f), k = try one(l, m); guard !l.contains(where: { $0.name == name && $0.id != m }) else { throw Refusal(message: "There is a mode called “\(name)” already") }
    return try work { s in var r = l.map(\.raw); r[k] = try scene.rewrite("VariableSetMode", r[k], ["name": encoded(text: name)]); try amend(h.i, ["variableSetModes": encoded(list: r)], s); return [] } }
  public func delete(mode m: GUID, of set: GUID) throws -> Step {
    let h = try home(set), l = try list(h.f), k = try one(l, m); guard l.count > 1 else { throw Refusal(message: "A collection needs at least one mode") }; let all = members(set)
    return try work(k == 0 ? all.map(\.id) : []) { s in var r = l.map(\.raw); r.remove(at: k); try amend(h.i, ["variableSetModes": encoded(list: r)], s); try values(all.map(\.i), s) { $0.removeAll { $0.mode == m } }; return all.map(\.id) } }
  /// Another place among the modes. The first one is in force where nobody chose any.
  public func move(mode m: GUID, of set: GUID, to at: Int) throws -> Step {
    let h = try home(set), l = try list(h.f), k = try one(l, m); var r = l; let x = r.remove(at: k); r.insert(x, at: min(max(at, 0), r.count)); guard r.map(\.id) != l.map(\.id) else { return Step() }
    return try work(r[0].id == l[0].id ? [] : members(set).map(\.id)) { s in try amend(h.i, ["variableSetModes": encoded(list: zip(r, Self.places(r.count)).map { x, o in try scene.rewrite("VariableSetMode", x.raw, ["sortPosition": encoded(text: o)]) })], s); return [] } }

  // MARK: Variables
  /// Makes variables at the end of a set, or behind one of its variables. They may follow each other.
  public func add(_ new: [New], to set: GUID, after: GUID? = nil, check: Bool = true) throws -> (Step, [GUID]) {
    _ = try home(set); let modes = modes(of: set), old = members(set); var names = Set(old.map(\.v.name)), given = new; guard !new.isEmpty else { return (Step(), []) }
    for k in given.indices { given[k].name = try path(given[k].name); guard names.insert(given[k].name).inserted else { throw Refusal(message: "This collection already has a variable called “\(given[k].name)”") }; if given[k].id == nil { given[k].id = scene.fresh() } }
    let l = given, at = after.flatMap { a in old.firstIndex { $0.id == a } }.map { $0 + 1 } ?? old.count, lo = at > 0 ? old[at - 1].v.order : "", hi = at < old.count ? old[at].v.order : nil, roomy = hi.map { lo.utf8.lexicographicallyPrecedes($0.utf8) } ?? true
    let home = try full("VariableSetID", ["guid": encoded(guid: set)]), ids = l.map { $0.id! }, scopes = scene.enumeration("VariableScope", "ALL_SCOPES")
    let s = try work { s in
      let up = try scene.attic(s), places = scene.newOrders(inRecord: up, l.count), sorts = Scene.spread(lo, roomy ? hi : nil, l.count), type = try scene.typeID("VARIABLE")
      let bytes = try side(l.count) { [self] k in let v = l[k]
        let first = v.values.lazy.compactMap { $0 }.first ?? Self.start(v.kind), data = try modes.enumerated().compactMap { m, x -> (GUID, Data)? in let now = v.values.indices.contains(m) ? v.values[m] ?? first : first
          // One that never held anything has nothing to write down.
          if case .motion(let q) = now, q.data.isEmpty { return nil }; return (x.id, try stored(now, v.kind)) }
        var f = ["sortPosition": encoded(text: sorts[k]), "variableSetID": home, "variableResolvedType": encoded(Self.number(v.kind)), "variableDataValues": try full("VariableDataValues", ["entries": encoded(list: entries(data))]), "variableScopes": encoded(1) + scopes]
        if !v.note.isEmpty { for k in Self.notes { f[k] = encoded(text: v.note) } }; f.merge(v.more) { $1 }; return try record(type, v.id!, v.name, up, places[k], f) }
      scene.listRecords(l.indices.map { k in scene.insert(bytes[k], Scene.Head(guid: l[k].id!, parent: up, order: places[k], type: type, name: l[k].name), s) }); wrote(ids); if check { for v in l { for x in v.values { if let x { try allow(v.id!, v.kind, x) } } } }; return ids }
    return (s, ids) }
  /// New names, by id. A group is renamed by giving all of its variables their new path.
  public func rename(_ l: [GUID: String]) throws -> Step {
    let all = try l.map { g, n in (g, try mine(g), try path(n)) }; var taken: [GUID: Set<String>] = [:]
    for s in Set(all.compactMap(\.1.v.set)) { taken[s] = Set(members(s).filter { l[$0.id] == nil }.map(\.v.name)) }
    for (_, m, n) in all { if let s = m.v.set, !taken[s, default: []].insert(n).inserted { throw Refusal(message: "This collection already has a variable called “\(n)”") } }
    return try work { s in for (_, m, n) in all where n != m.v.name { try amend(m.i, ["name": encoded(text: n)], s) }; return all.map(\.0) } }
  public func delete(_ l: [GUID]) throws -> Step { let all = try l.map { try mine($0) }; return try work { s in try drop(all.map(\.i), s); return l } }
  /// Puts variables of one set behind another one, or in front of all of them.
  public func move(_ l: [GUID], after: GUID?) throws -> Step {
    guard let set = try l.first.flatMap({ try mine($0).v.set }) else { return Step() }; let all = members(set), gone = Set(l), rest = all.filter { !gone.contains($0.id) }, moving = all.filter { gone.contains($0.id) }
    let at = after.flatMap { a in rest.firstIndex { $0.id == a } }.map { $0 + 1 } ?? 0; let now = Array(rest[..<at]) + moving + Array(rest[at...]); guard now.map(\.id) != all.map(\.id) else { return Step() }
    let lo = at > 0 ? rest[at - 1].v.order : "", hi = at < rest.count ? rest[at].v.order : nil, key = scene.knows("NodeChange", "sortPosition") ? "sortPosition" : "variableSortPosition"
    return try work { s in func put(_ m: (id: GUID, i: Int, v: Variable), _ o: String) throws { let own = try scene.own(m.i)["variableSortPosition"] != nil ? "variableSortPosition" : key; try amend(m.i, [own: encoded(text: o)], s) }
      if hi.map({ lo.utf8.lexicographicallyPrecedes($0.utf8) }) ?? true { for (m, o) in zip(moving, Scene.spread(lo, hi, moving.count)) { try put(m, o) }; return l }
      for (m, o) in zip(now, Scene.spread("", nil, now.count)) { try put(m, o) }; return now.map(\.id) } }
  /// The same again under a free name, right behind it.
  public func duplicate(_ g: GUID) throws -> (Step, GUID) {
    let m = try mine(g); guard let set = m.v.set else { throw Refusal(message: "That variable isn't there any more") }; let names = Set(members(set).map(\.v.name)); var n = 2; while names.contains("\(m.v.name) \(n)") { n += 1 }
    let r = try add([New("\(m.v.name) \(n)", m.v.kind, modes(of: set).map { x in m.v.values.first { $0.mode == x.id }?.value }, note: m.v.note).with(try extras(m.i))], to: set, after: g); return (r.0, r.1[0]) }
  /// Where a new variable goes when nobody says: the file's own set that has the most of its kind, or its first one.
  public func home(for k: Kind) -> GUID? {
    let own = groups(items: true, empty: true).filter { !$0.library }; return own.max { a, b in a.items.filter { $0.kind == k }.count < b.items.filter { $0.kind == k }.count }.flatMap { g in g.items.contains { $0.kind == k } ? g.id : nil } ?? own.first?.id }
  /// A name nobody in the set has yet: "group/Color", "group/Color 2".
  public func freeName(_ base: String, in set: GUID) -> String { let l = Set(members(set).map(\.v.name)); if !l.contains(base) { return base }; var n = 2; while l.contains("\(base) \(n)") { n += 1 }; return "\(base) \(n)" }
  public func describe(_ g: GUID, _ text: String) throws -> Step { let m = try mine(g); return try work { s in try amend(m.i, Dictionary(uniqueKeysWithValues: Self.notes.map { ($0, text.isEmpty ? nil : encoded(text: text)) }), s); return [g] } }
}
