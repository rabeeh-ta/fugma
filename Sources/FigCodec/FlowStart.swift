import Foundation

/// Where prototypes start: carried from one frame to another, and made with the first connection.
/// https://help.figma.com/hc/en-us/articles/360039823894
extension Scene {
  private static let startField = "prototypeStartingPoint"
  /// Only a frame on the page or in a section can be a start, and no variant of a set.
  public func canStart(_ n: Node) -> Bool {
    guard !n.insideInstance, ["FRAME", "SYMBOL", "INSTANCE"].contains(n.p.type ?? ""), !n.isGroup, !isVariantSet(n), let p = n.parent else { return false }; return ["CANVAS", "SECTION"].contains(p.p.type ?? "") }
  private func hasStart(_ i: Int) -> Bool { guard let d = try? own(i)[Self.startField], let p = try? fields("PrototypeStartingPoint", d)["position"], let s = try? read(p, { try $0.string() }) else { return false }; return !s.isEmpty }

  /// The flow starts at another frame, with its name, its description and its place among the others.
  public func moveStart(_ a: Node, to b: Node) throws -> Step {
    guard a !== b else { return Step() }; guard hasStart(a.index), let d = try own(a.index)[Self.startField] else { throw Refusal(message: "This frame has no flow starting point") }
    guard canStart(b) else { throw Refusal(message: "A flow can only start at a frame on the page or in a section") }
    guard !hasStart(b.index) else { throw Refusal(message: "“\(title(b.index))” has a flow starting point already") }
    return try recorded { if let r = recorder { note(a, r); note(b, r) }; try patch(a.index, [Self.startField: Data?.none]); try patch(b.index, [Self.startField: d]) } }

  /// "Flow 3" where there are two. One that is taken is passed over.
  public func nextFlow(_ page: Int) -> String { let l = flows(page), names = Set(l.map(\.name)); var k = l.count + 1; while names.contains("Flow \(k)") { k += 1 }; return "Flow \(k)" }

  /// The frame that a layer is in starts the next flow.
  func begin(_ n: Node) throws {
    var top = n, page = n.index; while let p = top.parent, !["CANVAS", "SECTION"].contains(p.p.type ?? "") { top = p }; while let p = parent(page) { page = p; if isPage(p) { break } }
    guard let k = pages.firstIndex(of: page) else { return }; _ = try changePlay(top, .start(nextFlow(k))) }
  /// Whether a connection from a layer to a frame would be the first for both frames. Asked before it is there.
  func isFirst(_ n: Node, to t: Int) -> Bool {
    var top = n; while let p = top.parent, !["CANVAS", "SECTION"].contains(p.p.type ?? "") { top = p }; guard canStart(top), top.index != t, screen(of: t) == t, !hasStart(top.index), !leadsOn(top.index), !leadsOn(t) else { return false }
    return !isLedTo([top.index, t]) }
  /// Whether anything on their page leads to one of these frames. Only records with their ids at the place for a goal are read.
  private func isLedTo(_ l: [Int]) -> Bool {
    guard let f = l.first, let k = try? fieldID("PrototypeAction", "transitionNodeID") else { return false }; let marks = l.map { i in encoded(k) + encoded(guid: guid(of: i)) }; var page = f; while let p = parent(page) { page = p; if isPage(p) { break } }
    func leads(_ d: Data?, _ from: Int) -> Bool { guard let d else { return false }
      return ((try? items("PrototypeInteraction", d)) ?? []).contains { r in guard let f = try? fields("PrototypeInteraction", r), f["isDeleted"].map({ $0.first != 0 }) != true, let x = try? link(f) else { return false }
        return x.actions.contains { a in switch a.kind { case .go, .over, .swap: return a.target.map { l.contains($0) && screen(of: from) != $0 } ?? false; default: return false } } } }
    return everything(in: page).contains { i in
      guard doc.bytes(i).withUnsafeBytes({ b in marks.contains { m in m.withUnsafeBytes { memmem(b.baseAddress!, b.count, $0.baseAddress!, $0.count) != nil } } }), !isGone(i), let f = try? own(i) else { return false }
      if leads(f["prototypeInteractions"], i) { return true }; guard kind(i) == "INSTANCE" else { return false }
      return ((try? overrides(f)) ?? []).contains { e in leads((try? fields("NodeChange", e.data))?["prototypeInteractions"], i) } } }
  /// The frame that a change connects a layer to, when the link led nowhere before.
  func newGoal(_ i: LinkItem?, _ l: [LinkChange]) -> Int? {
    func goal(_ a: Link.Action) -> Int? { switch a.kind { case .go, .over, .swap: return a.target; default: return nil } }; guard i?.steps.contains(where: { if case .does(let a) = $0 { return goal(a) != nil }; return false }) != true else { return nil }
    for c in l { switch c { case .add(let a), .step(_, let a): if let t = goal(a) { return t }; case .paste(let c, let here): if here { for case .does(let a) in c.item.steps { if let t = goal(a) { return t } } }; default: break } }; return nil }
}
