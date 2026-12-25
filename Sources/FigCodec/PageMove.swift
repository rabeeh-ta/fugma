import Foundation
import CoreGraphics

extension Scene {
  /// Moves layers to another page, in front of what is there and at the place they had on theirs. They stay the same layers, so copies, links and
  /// prototype arrows still find them. Works on the records of the other page, whose layers don't have to be read for it.
  /// https://help.figma.com/hc/en-us/articles/360038511293
  public func send(_ nodes: [Node], to page: Int) throws -> Step {
    guard pages.contains(page) else { throw Refusal(message: "That page isn't there any more") }
    let l = tops(nodes).filter { n in var k = n; while let q = k.parent { k = q }; return k.index != page }; guard !l.isEmpty else { return Step() }
    let to = Node(try load(page), page); guard to.p.type == "CANVAS" else { throw Refusal(message: "That isn't a page") }
    for n in l { if n.p.type == "CANVAS" { throw Refusal(message: "Select layers to move to another page") }; if let o = obstacle(n) { throw o }; try canLeave(n, for: to) }
    if crosses(l, to) { return try step { s in try cross(l, into: to, at: (kids[holder(to)] ?? []).count, s) } }
    return try step { s in let old = l.compactMap(\.parent); watch(old, s); try put(l, in: to, at: (kids[holder(to)] ?? []).count, s); try refit(old, s) } }
}
