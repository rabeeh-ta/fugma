import Foundation

/// Matching interactions: ones that do the same and lead to the same place, on layers that match in different frames.
/// https://help.figma.com/hc/en-us/articles/360040315773 (Select matching interactions) and 21523793229463 (which layers match)
extension Scene {
  /// The other interactions that match one, on all of the page or section. What starts them, and how they move, can differ.
  public func matchingLinks(_ x: LinkSeat, pause: () -> Void = {}) -> [LinkSeat] {
    let memory = LinkMemory(); guard canMatch([x.node]), let i = linkItems(x.node, memory).first(where: { $0.id == x.id }) else { return [] }; let way = i.way
    return matching([x.node], pause: pause).dropFirst().flatMap { n in linkItems(n, memory).filter { $0.way == way }.map { LinkSeat(n, $0.id) } } }
  /// The same words for layers that match: the names of everything around them, and which one of several with that name. nil for a frame on the page, which has no match.
  public func likeness(_ n: Node) -> String? {
    var way: [String] = [], k = n
    while let p = k.parent {
      if ["CANVAS", "SECTION"].contains(p.p.type ?? "") || k.p.type == "SYMBOL" && !k.insideInstance && isVariantSet(p) { return way.isEmpty ? nil : "\(p.index)/" + way.joined(separator: "/") }
      let same = alike(k, in: p, last: way.isEmpty), nth = same.firstIndex { $0 === k } ?? 0; way.append("\(namesItself(k) ? manner(k) : k.p.name ?? "") \(nth)"); k = p }
    return nil }
}
