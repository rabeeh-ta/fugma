import Foundation

/// One link of a layer. Without an id, the layer that gets a new one. Copies know the links of their component by the same ids, so the layer always belongs to it.
public struct LinkSeat { public let node: Node, id: Data?; public init(_ n: Node, _ i: Data?) { node = n; id = i } }

/// Several links at once: one step for all of them, and what they have in common.
extension Scene {
  public struct LinksChanged { public let step: Step
    /// The link of every seat, as given. For a new one its id, or nil where there is none.
    public let nodes: [Node], ids: [Data?]
    /// Why some were left as they were.
    public let refused: [Refusal] }

  /// Changes links of any number of layers. `c` gets each link as it is at that moment. Links that can't take a change stay as they are, the others change; only when none can, it fails.
  /// Layers of a component come before its copies: what a copy has from there it needs to say nothing about.
  public func changeLinks(_ l: [LinkSeat], _ c: (Node, LinkItem?) throws -> [LinkChange]) throws -> LinksChanged { try changeLinks(l) { _, n, i in try c(n, i) } }
  /// The same, told which of them it is.
  func changeLinks(_ l: [LinkSeat], _ c: (Int, Node, LinkItem?) throws -> [LinkChange]) throws -> LinksChanged {
    func rank(_ n: Node) -> Int { n.insideInstance ? 2 : n.p.type == "INSTANCE" ? 1 : 0 }
    let order = l.indices.map { ($0, rank(l[$0].node)) }.sorted { ($0.1, $0.0) < ($1.1, $1.0) }.map(\.0); var ids = l.map(\.id), no: [Refusal] = [], done = 0
    let s = try recorded { for i in order { let n = l[i].node; do {
        let item = l[i].id.flatMap { id in linkItems(n).first { $0.id == id } }; if l[i].id != nil, item == nil { continue }
        let todo = try c(i, n, item); guard !todo.isEmpty else { continue }
        // All or nothing for each of them.
        let first = newGoal(item, todo).map { isFirst(n, to: $0) } ?? false
        _ = try recorded { for k in todo { ids[i] = try changeLink(n, ids[i], k).id }; if first { try begin(n) } }; done += 1
      } catch let r as Refusal { ids[i] = l[i].id; no.append(r) } }
      if done == 0, let r = no.first { throw r } }
    // Links that already were like this are no step to undo.
    return LinksChanged(step: s.records.allSatisfy { doc.edits[$0.key] == $0.value.bytes } ? Step() : s, nodes: l.map(\.node), ids: ids, refused: no) }
}

/// Which triggers a layer can have together: one of each, except for keys, drags and moments of a video. A click and While hovering don't go together.
/// https://help.figma.com/hc/en-us/articles/360040315773
extension Link.Event {
  /// The same one twice, or two that don't go together.
  public func clashes(_ o: Link.Event) -> Bool { switch self { case .key, .drag, .hit: return false; case .click: return o == .click || o == .hover; case .hover: return o == .hover || o == .click
    case .enter, .mouseIn: return o == .enter || o == .mouseIn; case .leave, .mouseOut: return o == .leave || o == .mouseOut; default: return o == self } }
}
extension Scene {
  /// The links a layer has of its own. What a copy has from its component doesn't count: the copy can have another one with the same trigger, which goes first.
  public func ownLinks(_ n: Node) -> [LinkItem] { let l = linkItems(n); guard n.insideInstance || n.p.type == "INSTANCE", let from = try? linksBelow(n) else { return l }; return l.filter { !from.contains($0.id) } }
  /// What starts a new link of a layer: a click, or a drag where a click does something already.
  public func freeTrigger(_ n: Node) -> Link.Event { ownLinks(n).contains { $0.link.event.clashes(.click) } ? .drag : .click }
}

extension LinkItem {
  /// Everything that can be seen of it, for telling whether two are alike.
  public var look: String { "\(link.event) \(link.wait) \(link.keys) \(link.pad) " + deeds(true) }
  /// What it does and where it leads. How that moves, and what starts it, don't count.
  public var way: String { deeds(false) }
  private func deeds(_ all: Bool) -> String { zip(steps, raw).map { s, d in switch s { case .nowhere: return "nowhere"; case .other: return d.base64EncodedString(); case .does(let a): return all ? "\(a)" : "\(a.kind) \(a.target ?? -1)" } }.joined(separator: "|") }
}
