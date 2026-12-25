import Foundation

/// The states a layer can change to: a copy is in one state of its own component, and may be part of others that have states too.
extension Scene {
  /// One set of components around a layer, with all its states and the one that is on show.
  public struct StateSet { public let set: Int, states: [Int], now: Int }
  /// Every set that a layer is part of, from the inside out: that of the copy itself first, then those of the copies and components around it.
  public func stateSets(_ n: Node) -> [StateSet] {
    var out: [StateSet] = [], k: Node? = n
    while let c = k { if let i = c.p.type == "SYMBOL" ? c.index : component(of: c), let s = setOf(i), !out.contains(where: { $0.set == s }) { out.append(StateSet(set: s, states: inside(s).filter { kind($0) == "SYMBOL" }, now: i)) }; k = c.parent }
    return out }
  /// The state to offer first: the nearest one that isn't on show.
  public func otherState(_ n: Node) -> Int? { let l = stateSets(n), now = Set(l.map(\.now)); return l.lazy.compactMap { s in s.states.first { !now.contains($0) } }.first }
  /// Whether a link to a state leads from one drawn state to another, so there can be an arrow between them.
  public func drawn(_ n: Node, to: Int) -> Bool {
    guard !n.insideInstance, let set = setOf(to) else { return false }; var k: Node? = n; while let c = k { if c.p.type == "SYMBOL" { return setOf(c.index) == set }; k = c.parent }; return false }
}
