import Foundation

/// Lines between pages, and marking work as ready to build.
extension Scene {
  // MARK: Between pages
  /// A line in the list of pages. The format keeps it as a page of its own that nothing is on.
  public func addDivider(at: Int) throws -> Step {
    try recorded { let (_, i) = try addPage("---", at: at); if knows("NodeChange", "isPageDivider") { try patch(i, ["isPageDivider": Data([1])]) } } }

  // MARK: Ready to build
  public enum Handoff: Int { case none, ready, done }
  private func page(over i: Int) -> Int? { var k = i, n = 0; while n < 512, !isPage(k), let up = byGUID[heads[k].parent] { k = up; n += 1 }; return isPage(k) ? k : nil }
  private func mark(_ d: Data?) throws -> Handoff? { try d.flatMap { try fields("SectionStatusInfo", $0)["status"] }.map { Handoff(rawValue: try read($0) { try $0.varuint() }) ?? .none } }
  /// What a frame or section is marked as. The page keeps a list; sections in older files say it themselves.
  public func handoff(_ n: Node) -> Handoff {
    guard !n.insideInstance, let p = page(over: n.index) else { return .none }; let g = encoded(guid: guid(of: n.index))
    if let m = try? own(p)["handoffStatusMap"], let l = try? items("HandoffStatusMapEntry", fields("HandoffStatusMap", m)["entries"]) { for e in l { if let f = try? fields("HandoffStatusMapEntry", e), f["guid"] == g { return (try? mark(f["handoffStatus"])) ?? .none } } }
    return n.p.type == "SECTION" ? (try? mark(own(n.index)["sectionStatusInfo"])) ?? .none : .none }
  public func canMark(_ n: Node) -> Bool { !n.insideInstance && ["FRAME", "SECTION", "SYMBOL", "INSTANCE"].contains(n.p.type ?? "") && !n.isGroup }
  public func mark(_ l: [Node], _ h: Handoff) throws -> Step {
    guard !l.isEmpty, l.allSatisfy(canMark), let p = page(over: l[0].index) else { throw Refusal(message: "Only frames, components and sections can be marked") }
    guard knows("NodeChange", "handoffStatusMap") else { throw Refusal(message: "This file is too old to be marked") }
    return try step { s in
      note(p, s); let was = try own(p)["handoffStatusMap"] ?? Data([0]); var list = try items("HandoffStatusMapEntry", fields("HandoffStatusMap", was)["entries"])
      for n in l { let g = encoded(guid: guid(of: n.index)), old = handoff(n), info = try rewrite("SectionStatusInfo", Data([0]), ["status": encoded(h.rawValue), "prevStatus": encoded(old.rawValue), "lastUpdateUnixTimestamp": encoded(Int(Date().timeIntervalSince1970))])
        let one = try rewrite("HandoffStatusMapEntry", Data([0]), ["guid": g, "handoffStatus": info]); if let i = try list.firstIndex(where: { try fields("HandoffStatusMapEntry", $0)["guid"] == g }) { list[i] = one } else { list.append(one) }
        if n.p.type == "SECTION" { note(n, s); try patch(n.index, ["sectionStatusInfo": info]) } }
      try patch(p, ["handoffStatusMap": rewrite("HandoffStatusMap", was, ["entries": encoded(list: list)])]) } }
}
