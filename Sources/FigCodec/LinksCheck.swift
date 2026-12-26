import Foundation

/// For tests: links as Figma writes them that Fugma itself never makes.
extension Scene {
  /// Writes what a designer said about the flow that starts here, for tests.
  public func plant(about t: String, _ n: Node) throws -> Step {
    try recorded { var w = Writer(); w.string(t); let d = try own(n.index)["prototypeStartingPoint"] ?? Data([0]); try patch(n.index, ["prototypeStartingPoint": try rewrite("PrototypeStartingPoint", d, ["description": w.d])]) } }
  public enum Planted { case conditional(then: Int, otherwise: Int), variable, video(Int), animation
    /// Says nothing about what it does. In a copy that means: as in the component.
    case silent }
  public func plant(_ p: Planted) throws -> Data {
    func word(_ t: String, _ n: String) throws -> Data { guard let i = doc.schema.index[t], let f = doc.schema.defs[i].fields.first(where: { $0.name == n }) else { throw FigError.badSchema(n) }; return encoded(f.id) }
    func made(_ t: String, _ f: [String: Data]) throws -> Data { try rewrite(t, Data([0]), f.mapValues { .some($0) }) }
    func yes(_ v: Bool) throws -> Data { try made("VariableData", ["value": made("VariableAnyValue", ["boolValue": Data([v ? 1 : 0])]), "dataType": word("VariableDataType", "BOOLEAN"), "resolvedDataType": word("VariableResolvedDataType", "BOOLEAN")]) }
    func go(_ i: Int) throws -> Data { try made("PrototypeAction", ["connectionType": word("ConnectionType", "INTERNAL_NODE"), "navigationType": word("NavigationType", "NAVIGATE"), "transitionNodeID": encoded(guid: guid(of: i)), "transitionType": word("TransitionType", "INSTANT_TRANSITION")]) }
    switch p {
    case .conditional(let a, let b): return try made("PrototypeAction", ["connectionType": word("ConnectionType", "CONDITIONAL"), "conditionalActions": encoded(list: [made("ConditionalActions", ["actions": encoded(list: [go(a), plant(.variable)]), "condition": yes(true)]), made("ConditionalActions", ["actions": encoded(list: [go(b)])])])])
    case .variable: return try made("PrototypeAction", ["connectionType": word("ConnectionType", "SET_VARIABLE"), "targetVariable": made("PrototypeVariableTarget", ["id": made("VariableID", ["guid": encoded(guid: 7 << 32 | 9)])]), "targetVariableData": yes(false)])
    case .video(let i): return try made("PrototypeAction", ["connectionType": word("ConnectionType", "UPDATE_MEDIA_RUNTIME"), "mediaAction": word("MediaAction", "SKIP_TO"), "mediaSkipToTime": encoded(CGFloat(3)), "transitionNodeID": encoded(guid: guid(of: i))])
    case .animation: return try made("PrototypeAction", ["connectionType": word("ConnectionType", "UPDATE_ANIMATION_TIMELINE_STATE")])
    case .silent: return try made("PrototypeAction", ["transitionResetVideoPosition": Data([1])]) } }
  /// A trigger that waits for buttons of a gamepad.
  public func pad(_ l: [Int]) throws -> Data {
    func word(_ t: String, _ n: String) -> Data { encoded(doc.schema.defs[doc.schema.index[t]!].fields.first { $0.name == n }!.id) }
    return try rewrite("PrototypeEvent", Data([0]), ["interactionType": word("InteractionType", "ON_KEY_DOWN"), "keyTrigger": rewrite("KeyTrigger", Data([0]), ["keyCodes": encoded(list: l.map { encoded($0 << 1) }), "triggerDevice": word("TriggerDevice", "XBOX_ONE")])]) }
  /// The device a designer chose for the prototypes of the first page.
  public func plant(device t: String, _ z: CGSize) throws -> Step {
    let k = doc.schema.defs[doc.schema.index["PrototypeDeviceType"]!].fields.first { $0.name == t }!.id; return try recorded { let i = pages[0]; if let r = recorder { note(i, r) }; try patch(i, ["prototypeDevice": rewrite("PrototypeDevice", Data([0]), ["type": encoded(k), "size": encoded(z.width, z.height)])]) } }
  /// The same color with an opacity, for the first page.
  public func plant(ground c: [CGFloat]) throws -> Step { try recorded { let i = pages[0]; if let r = recorder { note(i, r) }; try patch(i, ["prototypeBackgroundColor": encoded(c[0], c[1], c[2], c[3])]) } }
  /// A trigger that waits for a video: for a second of it, or for its end.
  public func video(_ at: Double?) throws -> Data {
    func word(_ n: String) -> Data { encoded(doc.schema.defs[doc.schema.index["InteractionType"]!].fields.first { $0.name == n }!.id) }
    return try rewrite("PrototypeEvent", Data([0]), at.map { ["interactionType": word("ON_MEDIA_HIT"), "mediaHitTime": encoded(CGFloat($0))] } ?? ["interactionType": word("ON_MEDIA_END")]) }
  /// A second entry of a copy for the layer that its first one with interactions is about, as copies inside copies have.
  public func plant(twice n: Node) throws -> Step { try recorded { if let r = recorder { note(n.index, r) }; try relist(n.index) { l, _ in if let e = try l.first(where: { try fields("NodeChange", $0.data)["prototypeInteractions"] != nil }) { l.append(Change(path: e.path, data: try rewrite("NodeChange", e.data, ["overrideLevel": encoded(1)]))) } } } }
  /// How many interactions of all records, or of these, and of what copies say are older ones.
  public func olderLinks(_ among: [Int]? = nil) -> Int {
    func count(_ d: Data?) -> Int { ((try? items("PrototypeInteraction", d)) ?? []).filter { d in (try? fields("PrototypeInteraction", d)).map { f in (f["isDeleted"].map { $0.first == 0 } ?? true) && ((try? isOlder(f)) ?? false) } ?? false }.count }
    return (among ?? Array(heads.indices)).filter { !isGone($0) }.reduce(0) { n, i in guard let f = try? fields("NodeChange", doc.bytes(i)) else { return n }; let over = f["symbolData"].flatMap { try? fields("SymbolData", $0)["symbolOverrides"] }.flatMap { try? changes($0) } ?? []
      return n + count(f["prototypeInteractions"]) + over.reduce(0) { $0 + count((try? fields("NodeChange", $1.data))?["prototypeInteractions"]) } } }
  /// Copies on pages of components with older links that aren't on a page themselves.
  public func olderCopies() -> Int {
    let shown = Set(pages.flatMap { everything(in: $0) }); var sets = Set<Int>(), todo: [Int] = []; func home(_ i: Int) -> Int? { var k = i; while kind(k) != "SYMBOL" { guard let p = parent(k), p != k else { return nil }; k = p }; return k }
    for i in heads.indices where !shown.contains(i) && !isGone(i) && olderLinks([i]) > 0 { if let h = home(i), sets.insert(h).inserted { todo.append(h) } }
    var users: [GUID: [Int]] = [:]; if !sets.isEmpty { for i in heads.indices where kind(i) == "INSTANCE" && !isGone(i) { if let p = try? load(i), let s = p.swapped ?? p.symbol { users[s, default: []].append(i) } } }
    var n = 0; while let c = todo.popLast() { for i in users[guid(of: c)] ?? [] { if shown.contains(i) { n += 1 }; if let h = home(i), sets.insert(h).inserted { todo.append(h) } } }; return n }
  /// Where the links of a layer that change a state come from: the component it shows, other states, its own record, and the changes of copies around it. Numbers only.
  public func linkOrigins(_ st: Stage, _ n: Node) -> [String] {
    func raw(_ i: Int) -> [(id: Data, to: [String])] { ((try? items("PrototypeInteraction", own(i)["prototypeInteractions"])) ?? []).compactMap { d in guard let f = try? fields("PrototypeInteraction", d), let id = f["id"] else { return nil }; let gone = f["isDeleted"].map { $0.first != 0 } ?? false
      let on = (try? link(f, empty: true))?.event.rawValue ?? "?"; return (id, ((try? items("PrototypeAction", f["actions"])) ?? []).map { a in let x = (try? fields("PrototypeAction", a)) ?? [:]; return on + " " + (gone ? "deleted " : "") + (x["transitionNodeID"].flatMap { d in try? read(d) { try $0.guid() } }.map { g in byGUID[g].map { "#\($0)" } ?? "missing" } ?? "nothing") }) } }
    func name(_ d: Data) -> String { modes.guid(d).map(Self.name) ?? "?" }
    var out: [String] = []; guard let s = component(of: n) else { return [] }; let made = (try? load(n.index)).flatMap { $0.swapped ?? $0.symbol }.flatMap { byGUID[$0] }
    out.append("shows #\(s), its record says \(made.map { "#\($0)" } ?? "none"), in the design \(st.design(n).map { "#\($0)" } ?? "none")"); out.append("component #\(s) has \(raw(s).map { "\(name($0.id)) to \($0.to)" })"); if let set = setOf(s) { for k in inside(set) where kind(k) == "SYMBOL" && k != s { let l = raw(k); if !l.isEmpty { out.append("state #\(k) has \(l.map { "\(name($0.id)) to \($0.to)" })") } } }
    out.append("the record has \(raw(n.index).map { "\(name($0.id)) to \($0.to)" })"); var k = n.insideInstance ? n.nearest : n, path = n.insideInstance ? [(try? key(n)) ?? 0] : []
    while let c = k { for e in (try? overrides(own(c.index))) ?? [] where path.isEmpty || e.path == path { let l = ((try? items("PrototypeInteraction", fields("NodeChange", e.data)["prototypeInteractions"])) ?? []).compactMap { d in (try? fields("PrototypeInteraction", d))?["id"].map(name) }; if !l.isEmpty { out.append("copy #\(c.index) around it changes \(l)") } }; if path.isEmpty { break }; path.insert((try? key(c)) ?? 0, at: 0); k = c.insideInstance ? c.nearest : nil }
    return out }
  /// Links on a screen that change a state, and what would become of each: done, there already, or why nothing happens. Numbers only.
  public func stateLinks(_ st: Stage) -> [(event: Link.Event, layer: Node, to: Int, what: String)] {
    var out: [(event: Link.Event, layer: Node, to: Int, what: String)] = []
    st.each { n in for x in st.links(n) { for a in x.every { guard case .state = a.kind, let to = a.target else { continue }
      if let c = st.holder(n, to) { out.append((x.event, n, to, st.state(c) == to ? "there already" : "done")); continue }
      var up: [String] = [], k: Node? = n; while let q = k, up.count < 6 { if let i = component(of: q) { up.append("#\(i) of set \(setOf(i).map { "#\($0)" } ?? "none")") }; k = q.parent }
      out.append((x.event, n, to, "no copy with that state: it is of set \(setOf(to).map { "#\($0)" } ?? "none")\(isGone(to) ? ", gone" : ""), around it are \(up.joined(separator: ", "))")) } }; return true }
    return out }
  /// Puts them after the steps a link has.
  public func plant(_ n: Node, _ id: Data, _ l: [Planted]) throws -> Step { try changeLink(n, id, .plant(try l.map { try plant($0) })).step }
  /// How real files keep the links of copies, and which keys they use. Only numbers, nothing of the design.
  public func linkSurvey() -> [String] {
    var n: [String: Int] = [:]; let memory = LinkMemory()
    for i in heads.indices where !isGone(i) { guard let f = try? own(i), let all = try? items("PrototypeInteraction", f["prototypeInteractions"]) else { continue }
      func ids(_ l: [Data]) -> Set<Data> { Set(l.compactMap { d in (try? fields("PrototypeInteraction", d))?["id"] }) }
      for d in all { if let e = (try? fields("PrototypeInteraction", d))?["event"], let k = (try? fields("PrototypeEvent", e))?["keyTrigger"], let t = try? fields("KeyTrigger", k), let l = try? link(fields("PrototypeInteraction", d), empty: true) { n["keys \(l.keys) device \(t["triggerDevice"].map { [UInt8]($0) } ?? [])", default: 0] += 1 } }
      // What an action that leads nowhere looks like.
      for d in all { for a in (try? items("PrototypeAction", fields("PrototypeInteraction", d)["actions"])) ?? [] { if let f = try? fields("PrototypeAction", a), f["transitionNodeID"] == nil, f["navigationType"] != nil || f["connectionType"] == nil { n["leads nowhere: \(f.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value.count < 6 ? "\([UInt8]($0.value))" : "...")" })", default: 0] += 1 } } }
      guard kind(i) == "INSTANCE", let p = try? load(i), let s = p.symbol.flatMap({ byGUID[$0] }) else { continue }; if p.swapped != nil { n["copies swapped", default: 0] += 1; continue }
      let its = ids((try? items("PrototypeInteraction", own(s)["prototypeInteractions"])) ?? []), mine = ids(all), names = (try? selves(s)) ?? [], over = ids(((try? overrides(f)) ?? []).filter { names.contains($0.path) }.flatMap { (try? items("PrototypeInteraction", fields("NodeChange", $0.data)["prototypeInteractions"])) ?? [] })
      guard !its.isEmpty || !mine.isEmpty || !over.isEmpty else { continue }; n["copies with links", default: 0] += 1
      n["in the record and the component", default: 0] += mine.intersection(its).count; n["in the record and the copy's own entry only", default: 0] += mine.subtracting(its).intersection(over).count; n["in the record only", default: 0] += mine.subtracting(its).subtracting(over).count
      let r = (try? rawLinks(Node(p, i), memory) { try self.key($0.index) }) ?? [], was = Dictionary(all.compactMap { d in (try? fields("PrototypeInteraction", d)).flatMap { f in f["id"].map { ($0, f) } } }, uniquingKeysWith: { a, _ in a })
      n[r.count == mine.count && r.allSatisfy { $0.id.map { mine.contains($0) } ?? false } ? "read: the same links" : "read: other links", default: 0] += 1
      if r.count != mine.count || !r.allSatisfy({ $0.id.map { mine.contains($0) } ?? false }) { n["read \(r.count), of these in the component \(r.filter { $0.id.map(its.contains) ?? false }.count); record \(all.count) with \(mine.count) ids, marked as gone \(all.filter { ((try? fields("PrototypeInteraction", $0))?["isDeleted"]?.first ?? 0) != 0 }.count); component \(its.count), own entry \(over.count)", default: 0] += 1 }
      for l in r { n[l.id.flatMap { was[$0] } == l.f ? "read: the same content" : "read: other content", default: 0] += 1
        if let w = l.id.flatMap({ was[$0] }), w != l.f { for k in Set(w.keys).union(l.f.keys) where w[k] != l.f[k] {
          guard k == "actions", let x = try? items("PrototypeAction", w[k]), let y = try? items("PrototypeAction", l.f[k]) else { n["differs in \(k), record \(w[k].map { [UInt8]($0.prefix(12)) } ?? []), read \(l.f[k].map { [UInt8]($0.prefix(12)) } ?? [])", default: 0] += 1; continue }
          if x.count != y.count { n["differs in number of actions, record \(x.count), read \(y.count), own entry \(over.contains(l.id!))", default: 0] += 1; continue }
          for (u, v) in zip(x, y) { let u = (try? fields("PrototypeAction", u)) ?? [:], v = (try? fields("PrototypeAction", v)) ?? [:]; for q in Set(u.keys).union(v.keys) where u[q] != v[q] { n["differs in action \(q), record \(u[q] == nil ? "none" : "some"), read \(v[q] == nil ? "none" : "some"), own entry \(over.contains(l.id!))", default: 0] += 1 } } } } }
      n["in the component, missing from the record", default: 0] += its.subtracting(mine).subtracting(over).count; n["in the own entry, missing from the record", default: 0] += over.subtracting(mine).count }
    return n.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" } }
}
extension Scene {
  /// For tests: a copy as Figma writes one that nobody sees, without what was worked out for its contents.
  public func bare(_ n: Node) throws -> Step { try recorded { try put(n, ["derivedSymbolData": nil as Data?]) } }
}
extension Scene {
  /// What a copy says about its interactions, by the names of the fields.
  public func saidLinks(_ n: Node) throws -> [String] {
    let l: [Data]; if n.insideInstance { let s = try spot(n); l = try overrides(own(s.host.index)).filter { $0.path == s.path }.map(\.data) } else { guard let s = component(of: n) else { return [] }; let names = try selves(s); l = try overrides(own(n.index)).filter { names.contains($0.path) }.map(\.data) }
    return try l.flatMap { try items("PrototypeInteraction", fields("NodeChange", $0)["prototypeInteractions"]) }.map { d in let f = try fields("PrototypeInteraction", d); return try f.keys.sorted().joined(separator: " ") + " | " + items("PrototypeAction", f["actions"]).map { try fields("PrototypeAction", $0).keys.sorted().joined(separator: " ") }.joined(separator: ", ") } }
}
