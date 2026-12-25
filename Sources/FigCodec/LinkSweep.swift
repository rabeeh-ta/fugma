import Foundation

/// Every interaction of a page taken away at once.
extension Scene {
  public struct Swept { public let step: Step, count: Int
    /// A layer that changed. For telling later whether that was undone.
    public let sample: Int
    /// Copies still have interactions of components on other pages.
    public let stays: Bool }
  /// Where flows start stays, as do animations. What a copy has from a component on another page stays too: it belongs to that component. Whatever a copy says about such an interaction goes for good.
  public func removeLinks(page: Int) throws -> Swept {
    var count = 0, sample = -1, stays = false; let all = everything(in: page).filter { !isGone($0) }, here = Set(all); var known: [Int: Set<Data>] = [:]
    func list(_ d: Data?) throws -> [(id: Data?, gone: Bool, raw: Data)] { try items("PrototypeInteraction", d).map { let f = try fields("PrototypeInteraction", $0); return (f["id"], f["isDeleted"].map { $0.first != 0 } ?? false, $0) } }
    func field(_ l: [Data]) -> Data? { l.isEmpty ? nil : encoded(list: l) }
    /// Interactions in a component that keeps them, and in all that it holds.
    func kept(_ i: Int, _ deep: Int = 0) throws -> Set<Data> {
      if here.contains(i) || deep > 60 { return [] }; if let l = known[i] { return l }; known[i] = []; var out = Set<Data>()
      for k in everything(in: i) { let f = try own(k); out.formUnion(try list(f["prototypeInteractions"]).compactMap(\.id)); guard kind(k) == "INSTANCE" else { continue }
        for e in try overrides(f) { out.formUnion(try list(fields("NodeChange", e.data)["prototypeInteractions"]).compactMap(\.id)) }; out.formUnion(try others(f, k, deep)) }
      known[i] = out; return out }
    /// The same for the component of a copy, and for those it was given for copies inside it.
    func others(_ f: [String: Data], _ k: Int, _ deep: Int) throws -> Set<Data> {
      var out = Set<Data>(), to = [try load(k)].flatMap { [$0.symbol, $0.swapped] }.compactMap { $0 }
      for e in try overrides(f) { if let d = try fields("NodeChange", e.data)["overriddenSymbolID"], let g = try? read(d, { try $0.guid() }) { to.append(g) } }
      for g in Set(to) { if let s = byGUID[g] { out.formUnion(try kept(s, deep + 1)) } }; return out }
    let s = try recorded {
      for i in all { let f = try own(i), mine = try list(f["prototypeInteractions"])
        guard kind(i) == "INSTANCE" else { if !mine.isEmpty { count += mine.filter { !$0.gone }.count; sample = i; try patch(i, ["prototypeInteractions": nil as Data?]) }; continue }
        var over = try overrides(f); let had = over.map(\.data), says = try over.map { e in (path: e.path, links: try list(fields("NodeChange", e.data)["prototypeInteractions"])) }.filter { !$0.links.isEmpty }; guard !mine.isEmpty || !says.isEmpty else { continue }
        let from = try others(f, i, 0), names = try load(i).symbol.flatMap { byGUID[$0] }.map(selves) ?? []; var said = Set<Data>()
        // A path can have two entries.
        for (path, l) in Dictionary(grouping: says, by: \.path) { let e = (path: path, links: l.flatMap(\.links)); if names.contains(e.path) { said.formUnion(e.links.compactMap(\.id)) } else { count += e.links.filter { !$0.gone }.count }
          let left = try e.links.compactMap { l -> Data? in if l.gone { return l.raw }; guard let id = l.id, from.contains(id) else { return nil }; return try takenAway(id) }
          if left != e.links.map(\.raw) { try set(&over, e.path, ["prototypeInteractions": field(left)]) } }
        let left = mine.filter { l in l.id.map { from.contains($0) && !said.contains($0) } ?? false }; stays = stays || left.contains { !$0.gone }; count += mine.filter { l in !l.gone && l.id.map(said.contains) ?? true }.count
        // Both together: otherwise writing the one would change the other as well.
        if left.count != mine.count || over.map(\.data) != had { sample = i; try patch(i, ["prototypeInteractions": field(left.map(\.raw)), "symbolData": try with(f["symbolData"], over)]) } }
      guard count > 0 else { throw Refusal(message: "There are no interactions on this page") } }
    return Swept(step: s, count: count, sample: sample, stays: stays) }
  /// What a copy says about an interaction of its component that it doesn't have.
  func takenAway(_ id: Data) throws -> Data {
    var f = ["id": id, "isDeleted": Data([1])]; if (try? fieldID("PrototypeInteraction", "stateManagementVersion")) != nil { f["stateManagementVersion"] = encoded(1 << 1) }
    return try rewrite("PrototypeInteraction", Data([0]), f.mapValues { .some($0) }) }
}
