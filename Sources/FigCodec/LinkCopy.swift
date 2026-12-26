import Foundation

/// An interaction on its way to other layers, with everything the file says about it.
public struct CopiedLink { let f: [String: Data], item: LinkItem }
/// Interactions that were copied, also for another file.
/// https://help.figma.com/hc/en-us/articles/360040315773 (Copy and paste interaction details)
public final class CopiedLinks {
  let all: [CopiedLink]; fileprivate weak var scene: Scene?
  fileprivate init(_ l: [CopiedLink], _ s: Scene) { all = l; scene = s }
  public var count: Int { all.count }
}

extension Scene {
  public func copied(_ l: [LinkSeat]) throws -> CopiedLinks {
    let memory = LinkMemory(), all = try l.compactMap { x -> CopiedLink? in guard let i = linkItems(x.node, memory).first(where: { $0.id == x.id }), let r = try rawLinks(x.node, memory, { try self.key($0.index) }).first(where: { $0.id == x.id }) else { return nil }; return CopiedLink(f: r.f, item: i) }
    guard !all.isEmpty else { throw Refusal(message: "Select an interaction first") }; return CopiedLinks(all, self) }

  /// Puts them on layers, each with an id of its own. A layer can have most triggers only once: one with the same trigger gives way.
  public func paste(_ c: CopiedLinks, on l: [Node]) throws -> LinksChanged {
    guard !l.isEmpty else { throw Refusal(message: "Select a layer to paste the interaction on") }; var seats: [LinkSeat] = [], what: [CopiedLink] = [], left: [Refusal] = []
    // The same one, copied from several layers, counts once.
    var looks = Set<String>(); let once = c.all.filter { looks.insert($0.item.look).inserted }
    for n in l { var had = ownLinks(n), new: [Link.Event] = []
      for o in once { let e = o.item.link.event
        guard !new.contains(where: { $0.clashes(e) }) else { left.append(Refusal(message: "A layer can have each trigger only once")); continue }; new.append(e)
        let k = had.firstIndex { $0.link.event.clashes(e) }; seats.append(LinkSeat(n, k.map { had[$0].id })); what.append(o); if let k { had.remove(at: k) } } }
    let here = c.scene === self, r = try changeLinks(seats) { i, _, _ in [.paste(what[i], here: here)] }; return LinksChanged(step: r.step, nodes: r.nodes, ids: r.ids, refused: left + r.refused) }

  /// What goes to another file: when it happens and how it moves. The frames it leads to aren't there, so it leads nowhere until one is chosen.
  func carried(_ i: LinkItem) throws -> [Link.Action] {
    guard !i.link.pad else { throw Refusal(message: "Interactions for a gamepad can't go to another file yet") }
    return try i.steps.map { s in switch s { case .nowhere: return Link.Action(kind: .go); case .other(let n): throw Refusal(message: "“\(n)” can't go to another file yet"); case .does(var a): a.target = nil; a.offset = nil; if case .go = a.kind, a.older { a.resetsPlaces = !a.keepsPlace }; a.keepsPlace = false; a.older = false; return a } } }
}
