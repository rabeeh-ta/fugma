import Foundation

/// Lines between pages, and marking work as ready to build.
extension Scene {
  // MARK: Between pages
  /// A line in the list of pages. The format keeps it as a page of its own that nothing is on.
  public func addDivider(at: Int) throws -> Step {
    try recorded { let (_, i) = try addPage("---", at: at); if knows("NodeChange", "isPageDivider") { try patch(i, ["isPageDivider": Data([1])]) } } }

  // MARK: Ready to build
  public enum Handoff: Int, Sendable { case none, ready, done }
  /// What a design is marked as, what was written about it, and when that was.
  public struct HandoffMark: Equatable, Sendable { public var status = Handoff.none, note = "", time: Date?; public init() {}; init(status: Handoff, note: String, time: Date?) { self.status = status; self.note = note; self.time = time } }
  private func page(over i: Int) -> Int? { var k = i, n = 0; while n < 512, !isPage(k), let up = byGUID[heads[k].parent] { k = up; n += 1 }; return isPage(k) ? k : nil }
  func mark(_ d: Data) throws -> HandoffMark {
    let f = try fields("SectionStatusInfo", d); func number(_ k: String) throws -> Int? { try f[k].map { try read($0) { try $0.varuint() } } }
    return HandoffMark(status: Handoff(rawValue: try number("status") ?? 0) ?? .none, note: try f["description"].map { try read($0) { try $0.string() } } ?? "", time: try number("lastUpdateUnixTimestamp").flatMap { $0 > 0 ? Date(timeIntervalSince1970: Double($0)) : nil }) }
  /// What the file says about one design. The page keeps a list; sections in older files say it themselves, and components say it in both places.
  private func markData(_ i: Int, page p: Int) -> Data? {
    let g = encoded(guid: guid(of: i))
    if let m = try? own(p)["handoffStatusMap"], let l = try? items("HandoffStatusMapEntry", fields("HandoffStatusMap", m)["entries"]) { for e in l { if let f = try? fields("HandoffStatusMapEntry", e), f["guid"] == g { return f["handoffStatus"] } } }
    return kind(i) == "SECTION" ? (try? own(i))?["sectionStatusInfo"] : nil }
  public func handoffMark(_ n: Node) -> HandoffMark { guard !n.insideInstance, let p = page(over: n.index), let d = markData(n.index, page: p) else { return HandoffMark() }; return (try? mark(d)) ?? HandoffMark() }
  /// The marks of many designs of one page. Reads the page's list once.
  public func handoffs(_ l: [Node]) -> [Handoff] {
    var of: [Data: Handoff] = [:]; if let n = l.first(where: { !$0.insideInstance }), let p = page(over: n.index), let m = try? own(p)["handoffStatusMap"], let e = try? items("HandoffStatusMapEntry", fields("HandoffStatusMap", m)["entries"]) { for x in e { if let f = try? fields("HandoffStatusMapEntry", x), let g = f["guid"], let d = f["handoffStatus"], let m = try? mark(d) { of[g] = m.status } } }
    return l.map { n in n.insideInstance ? .none : of[encoded(guid: guid(of: n.index))] ?? (n.p.type == "SECTION" ? handoff(n) : .none) } }
  public func handoff(_ n: Node) -> Handoff { handoffMark(n).status }

  /// Why a layer can't be marked. nil when it can. A mark belongs to a design as a whole: directly on the page or in a section, and never inside another marked one.
  public func markRefusal(_ n: Node) -> Refusal? {
    guard !n.insideInstance, ["FRAME", "SECTION", "SYMBOL", "INSTANCE"].contains(n.p.type ?? ""), !n.isGroup else { return Refusal(message: "Only frames, components, instances and sections can be marked") }
    let home = parent(n.index); guard let home, ["CANVAS", "SECTION"].contains(kind(home)) else { return Refusal(message: "Only what is directly on the page or in a section can be marked") }
    guard knows("NodeChange", "handoffStatusMap") else { return Refusal(message: "This file is too old to be marked") }
    // Looked up in the file, not from layer to layer: a design on another page stands alone here.
    var up = Optional(home), deep = 0; while let q = up, deep < 512, kind(q) == "SECTION" { if let p = page(over: q), let d = markData(q, page: p), let m = try? mark(d), m.status != .none { return Refusal(message: "“\(title(q))” around it is marked already") }; up = parent(q); deep += 1 }; return nil }
  public func canMark(_ n: Node) -> Bool { markRefusal(n) == nil }
  /// Marks designs, or takes their marks away. What is inside another one of `l` goes with that one. The note stays while a design goes from ready to completed and back, and goes with the mark.
  public func mark(_ l: [Node], _ h: Handoff) throws -> Step {
    // A file can have marks in places where none can be set. Those can always go.
    if h == .none { return try write(l.filter { handoff($0) != .none }) { _, old in (.none, "", old.status) } }
    let l = tops(l); guard !l.isEmpty else { throw Refusal(message: "Select a frame, component or section first") }; for n in l { if let r = markRefusal(n) { throw r } }
    return try write(l.filter { handoff($0) != h }) { _, old in (h, old.note, old.status) } }
  /// Writes down what there is to know about a marked design, or what changed in it.
  public func mark(_ n: Node, note text: String) throws -> Step {
    let was = handoffMark(n), t = text.trimmingCharacters(in: .whitespacesAndNewlines); guard was.status != .none else { throw Refusal(message: "Mark it as ready for dev first") }
    guard knows("SectionStatusInfo", "description") else { throw Refusal(message: "This file is too old for that") }; return try write(t == was.note ? [] : [n]) { _, old in (old.status, t, nil) } }
  /// `f` gives the new status and note, and what goes down as the status before, or nil to leave that alone.
  private func write(_ l: [Node], _ f: (Node, HandoffMark) -> (Handoff, String, Handoff?)) throws -> Step {
    try step { s in
      for n in l { guard let p = page(over: n.index) else { continue }; note(p, s)
        let g = encoded(guid: guid(of: n.index)), old = markData(n.index, page: p), all = try own(p)["handoffStatusMap"] ?? Data([0]); var list = try items("HandoffStatusMapEntry", fields("HandoffStatusMap", all)["entries"]); let (h, text, before) = f(n, handoffMark(n))
        // Everything else the entry has stays. Who did it is not known here, and it wasn't the person from before.
        var ch: [String: Data?] = ["status": encoded(h.rawValue), "lastUpdateUnixTimestamp": encoded(Int(Date().timeIntervalSince1970)), "description": text.isEmpty ? nil as Data? : encoded(text: text), "userId": nil as Data?]; if let before { ch["prevStatus"] = encoded(before.rawValue) }
        let info = try rewrite("SectionStatusInfo", old ?? Data([0]), ch.filter { $0.value == nil || knows("SectionStatusInfo", $0.key) })
        if let i = try list.firstIndex(where: { try fields("HandoffStatusMapEntry", $0)["guid"] == g }) { list[i] = try rewrite("HandoffStatusMapEntry", list[i], ["handoffStatus": info]) } else { list.append(try rewrite("HandoffStatusMapEntry", Data([0]), ["guid": g, "handoffStatus": info])) }
        try patch(p, ["handoffStatusMap": rewrite("HandoffStatusMap", all, ["entries": encoded(list: list)])])
        // Sections and components carry it themselves as well.
        if try ["SECTION", "SYMBOL"].contains(n.p.type ?? "") || own(n.index)["sectionStatusInfo"] != nil { note(n, s); try patch(n.index, ["sectionStatusInfo": info]) } } } }
}
