import CoreGraphics
import Foundation

/// What a link puts back when it is used, and links from before prototypes kept states and places by themselves.
/// https://help.figma.com/hc/en-us/articles/14397859494295
extension Scene {
  /// What there is on a screen, or in a state of a component, that a link to it could put back.
  public struct Resets { public var places = false, states = false, videos = false; var all: Bool { places && states && videos } }
  /// Only what matters is offered. When looking takes too long, what wasn't seen by then counts as there.
  public func resets(_ i: Int, within: Double = 0.008) -> Resets {
    var r = Resets(), seen = Set<Int>(), todo = [i]; let end = Date().addingTimeInterval(within), video = (try? word("PaintType", "VIDEO"))
    while let k = todo.popLast(), !r.all { guard seen.insert(k).inserted, let f = try? own(k) else { continue }
      if seen.count & 63 == 0, Date() > end { return Resets(places: true, states: true, videos: r.videos) }
      if let d = f["scrollDirection"], d != Data([0]) { r.places = true }
      if !r.videos, let d = f["fillPaints"], let video, let l = try? items("Paint", d), l.contains(where: { (try? fields("Paint", $0))?["type"] == video }) { r.videos = true }
      if kind(k) == "INSTANCE", let s = (try? load(k)).flatMap({ $0.swapped ?? $0.symbol }).flatMap({ byGUID[$0] }) { if let set = setOf(s), inside(set).filter({ kind($0) == "SYMBOL" }).count > 1 { r.states = true }; todo.append(s) }
      todo += inside(k) }
    return r }

  /// Whether links can say that they are the newer kind. Files from before that can't, so theirs stay as they are.
  public var canUpdateLinks: Bool { (try? fieldID("PrototypeInteraction", "stateManagementVersion")) != nil }
  func isOlder(_ f: [String: Data]) throws -> Bool { try (f["stateManagementVersion"].map { try read($0) { try $0.varuint() } } ?? 0) < 2 }
  /// One interaction from before 24 May 2023, the way it is written now. What didn't keep the scroll position resets it from now on: that is how the article puts the two side by side.
  func updated(_ f: [String: Data]) throws -> [String: Data]? {
    guard canUpdateLinks, try isOlder(f), f["isDeleted"].map({ $0.first == 0 }) ?? true, let acts = f["actions"] else { return nil }; var f = f
    let go = try word("NavigationType", "NAVIGATE"), inner = try word("ConnectionType", "INTERNAL_NODE")
    f["actions"] = encoded(list: try items("PrototypeAction", acts).map { d in let a = try fields("PrototypeAction", d), keep = a["transitionPreserveScroll"]
      // Part of an action, in a copy, says only what is different there.
      guard a["connectionType"] == inner && (a["navigationType"] ?? go) == go || a["connectionType"] == nil && keep != nil else { return keep == nil ? d : try rewrite("PrototypeAction", d, ["transitionPreserveScroll": nil as Data?]) }
      return try rewrite("PrototypeAction", d, ["transitionPreserveScroll": nil as Data?, "transitionResetScrollPosition": Data([keep?.first == 1 ? 0 : 1])]) })
    f["stateManagementVersion"] = encoded(1 << 1); return f }

  /// Whether there are older ones outside these layers: in the components that came from libraries.
  private func olderElsewhere(_ l: [Int]) throws -> Bool {
    let known = Set(l), rest = heads.indices.filter { !known.contains($0) && !isGone($0) }
    return try side(rest.count) { k in let f = try self.fields("NodeChange", self.doc.bytes(rest[k])); func has(_ d: Data?) throws -> Bool { guard let d else { return false }; return try self.items("PrototypeInteraction", d).contains { try self.updated(self.fields("PrototypeInteraction", $0)) != nil } }
      if try has(f["prototypeInteractions"]) { return true }; guard self.kind(rest[k]) == "INSTANCE", let s = f["symbolData"] else { return false }
      return try self.changes(self.fields("SymbolData", s)["symbolOverrides"]).contains { try has(self.fields("NodeChange", $0.data)["prototypeInteractions"]) } }.contains(true) }
  /// Every older interaction of the file at once.
  public func updateLinks() throws -> Swept {
    guard canUpdateLinks else { throw Refusal(message: "This file is too old for that") }
    let all = pages.flatMap { everything(in: $0) }.filter { !isGone($0) }
    func list(_ d: Data?) throws -> (Data, Int)? { guard let d else { return nil }; var n = 0
      let l = try items("PrototypeInteraction", d).map { d -> Data in let f = try fields("PrototypeInteraction", d); guard let g = try updated(f) else { return d }; n += 1; return try rewrite("PrototypeInteraction", d, g.filter { f[$0.key] != $0.value }.mapValues { .some($0) }) }
      return n > 0 ? (encoded(list: l), n) : nil }
    let new = try side(all.count) { k -> (Data, Int)? in let i = all[k], was = self.doc.bytes(i), f = try self.fields("NodeChange", was); var ch: [String: Data?] = [:], n = 0
      if let (d, m) = try list(f["prototypeInteractions"]) { ch["prototypeInteractions"] = .some(d); n = m }
      if self.kind(i) == "INSTANCE", let s = f["symbolData"] { var over = try self.changes(self.fields("SymbolData", s)["symbolOverrides"]), did = 0
        // One path can have two entries, so each is changed where it stands.
        for k in over.indices { if let (d, m) = try list(self.fields("NodeChange", over[k].data)["prototypeInteractions"]) { did += m; over[k].data = try self.rewrite("NodeChange", over[k].data, ["prototypeInteractions": .some(d)]) } }
        // The record repeats what the copy says about itself.
        if did > 0 { ch["symbolData"] = .some(try self.with(s, over)); n = max(n, did) } }
      return ch.isEmpty ? nil : (try self.rewrite("NodeChange", was, ch), n) }
    let count = new.reduce(0) { $0 + ($1?.1 ?? 0) }; guard count > 0 else { throw Refusal(message: try olderElsewhere(all) ? "The other older interactions are in components of a library, where they can be updated" : "All interactions are up to date") }
    var sample = -1; let s = try recorded { for (i, n) in zip(all, new) { guard let n else { continue }; sample = i; if let r = recorder { note(i, r) }; doc.edits[i] = n.0; cache[i] = nil; tables[i] = nil; reshaped[i] = nil } }
    return Swept(step: s, count: count, sample: sample, stays: false) }
}
