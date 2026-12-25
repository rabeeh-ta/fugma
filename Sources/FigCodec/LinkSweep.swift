import Foundation

/// Every interaction of a page taken away at once.
extension Scene {
  public struct Swept { public let step: Step, count: Int
    /// A layer that changed. For telling later whether that was undone.
    public let sample: Int
    /// Copies still have interactions of components on other pages.
    public let stays: Bool }
  private struct Said { let id: Data?, gone: Bool, raw: Data }
  /// A record with interactions: its own, what it says about layers inside, and the components it shows.
  private struct Sweep { let i: Int, copy: Bool, mine: [Said], says: [(path: [GUID], links: [Said])], shows: [GUID] }

  /// Where flows start stays, as do animations. What a copy has from a component on another page stays too: it belongs to that component. Whatever a copy says about such an interaction goes for good.
  public func removeLinks(page: Int) throws -> Swept {
    let all = everything(in: page).filter { !isGone($0) }, here = Set(all), found = try sweeps(all); var known: [Int: Set<Data>] = [:]
    /// Interactions in a component that keeps them, and in all that it holds.
    func kept(_ i: Int, _ deep: Int = 0) throws -> Set<Data> {
      if here.contains(i) || deep > 60 { return [] }; if let l = known[i] { return l }; known[i] = []; var out = Set<Data>()
      for s in try sweeps(everything(in: i), shown: true) { out.formUnion((s.mine + s.says.flatMap(\.links)).compactMap(\.id)); out.formUnion(try others(s, deep)) }
      known[i] = out; return out }
    /// The same for the component of a copy, and for those it was given for copies inside it.
    func others(_ s: Sweep, _ deep: Int) throws -> Set<Data> { var out = Set<Data>(); for g in Set(s.shows) { if let k = byGUID[g] { out.formUnion(try kept(k, deep + 1)) } }; return out }
    var names: [GUID: Set<[GUID]>] = [:]
    let jobs = try found.map { s in if s.copy, let g = s.shows.first, names[g] == nil { names[g] = Set(try byGUID[g].map(selves) ?? []) }; return (s: s, from: s.copy ? try others(s, 0) : [], own: s.shows.first.flatMap { names[$0] } ?? []) }
    // What will be there is worked out on several cores, and put in place one after the other.
    let new = try side(jobs.count) { try self.swept(jobs[$0].s, jobs[$0].from, jobs[$0].own) }, count = new.reduce(0) { $0 + $1.count }
    guard count > 0 else { throw Refusal(message: new.contains(where: \.stays) ? "The interactions left on this page belong to components on other pages" : "There are no interactions on this page") }; var sample = -1
    let s = try recorded { for (j, n) in zip(jobs, new) { guard let d = n.bytes else { continue }; let i = j.s.i; sample = i; if let r = recorder { note(i, r) }; doc.edits[i] = d; cache[i] = nil; tables[i] = nil; reshaped[i] = nil } }
    return Swept(step: s, count: count, sample: sample, stays: new.contains(where: \.stays)) }
  /// The records among these that say something about interactions, or with `shown` also those that show a component.
  private func sweeps(_ l: [Int], shown: Bool = false) throws -> [Sweep] {
    func list(_ d: Data?) throws -> [Said] { try d.map { try items("PrototypeInteraction", $0).map { let f = try fields("PrototypeInteraction", $0); return Said(id: f["id"], gone: f["isDeleted"].map { $0.first != 0 } ?? false, raw: $0) } } ?? [] }
    return try side(l.count) { n -> Sweep? in let i = l[n], f = try self.fields("NodeChange", self.doc.bytes(i)), mine = try list(f["prototypeInteractions"])
      guard self.kind(i) == "INSTANCE" else { return mine.isEmpty ? nil : Sweep(i: i, copy: false, mine: mine, says: [], shows: []) }
      var says: [(path: [GUID], links: [Said])] = [], shows = [GUID](); func add(_ d: Data?) throws { if let d { shows.append(try self.read(d) { try $0.guid() }) } }
      let s = try f["symbolData"].map { try self.fields("SymbolData", $0) } ?? [:]; try add(s["symbolID"]); try add(f["overriddenSymbolID"])
      for e in try self.changes(s["symbolOverrides"]) { let g = try self.fields("NodeChange", e.data); try add(g["overriddenSymbolID"]); let l = try list(g["prototypeInteractions"]); if !l.isEmpty { says.append((e.path, l)) } }
      return mine.isEmpty && says.isEmpty && !shown ? nil : Sweep(i: i, copy: true, mine: mine, says: says, shows: shows) }.compactMap { $0 } }
  /// The record without them. `from` are those its components keep, `own` the paths by which a copy speaks of itself.
  private func swept(_ s: Sweep, _ from: Set<Data>, _ own: Set<[GUID]>) throws -> (bytes: Data?, count: Int, stays: Bool) {
    func field(_ l: [Data]) -> Data? { l.isEmpty ? nil : encoded(list: l) }; let was = doc.bytes(s.i)
    guard s.copy else { return (try rewrite("NodeChange", was, ["prototypeInteractions": nil as Data?]), s.mine.filter { !$0.gone }.count, false) }
    var over: [Change]?, said = Set<Data>(), count = 0; let f = try fields("NodeChange", was)
    // A path can have two entries.
    for (path, l) in Dictionary(grouping: s.says, by: \.path) { let links = l.flatMap(\.links); if own.contains(path) { said.formUnion(links.compactMap(\.id)) } else { count += links.filter { !$0.gone }.count }
      let left = try links.compactMap { l -> Data? in if l.gone { return l.raw }; guard let id = l.id, from.contains(id) else { return nil }; return try takenAway(id) }
      if left != links.map(\.raw) { var o = try over ?? changes(f["symbolData"].flatMap { try fields("SymbolData", $0)["symbolOverrides"] }); try set(&o, path, ["prototypeInteractions": field(left)]); over = o } }
    let left = s.mine.filter { l in l.id.map { from.contains($0) && !said.contains($0) } ?? false }; count += s.mine.filter { l in !l.gone && l.id.map(said.contains) ?? true }.count
    var ch: [String: Data?] = [:]; if left.count != s.mine.count { ch["prototypeInteractions"] = .some(field(left.map(\.raw))) }; if let over { ch["symbolData"] = try with(f["symbolData"], over) }
    return (ch.isEmpty ? nil : try rewrite("NodeChange", was, ch), count, left.contains { !$0.gone }) }
  /// What a copy says about an interaction of its component that it doesn't have.
  func takenAway(_ id: Data) throws -> Data {
    var f = ["id": id, "isDeleted": Data([1])]; if (try? fieldID("PrototypeInteraction", "stateManagementVersion")) != nil { f["stateManagementVersion"] = encoded(1 << 1) }
    return try rewrite("PrototypeInteraction", Data([0]), f.mapValues { .some($0) }) }
  /// Work that only reads, side by side.
  private func side<T>(_ n: Int, _ f: (Int) throws -> T) throws -> [T] {
    var out = [Result<T, Error>?](repeating: nil, count: n); let turns = min(n, 64)
    withoutActuallyEscaping(f) { f in out.withUnsafeMutableBufferPointer { b in nonisolated(unsafe) let b = b, f = f; DispatchQueue.concurrentPerform(iterations: turns) { t in autoreleasepool { for k in n * t / turns..<n * (t + 1) / turns { b[k] = Result { try f(k) } } } } } }
    return try out.map { try $0!.get() } }
}
