import Foundation
import CoreGraphics

/// Putting an instance somewhere without pointing at a place: into the frame that is selected, or instead of the layers that are.
extension Scene {
  /// Where something new goes when nobody says where, as pasting does: into the one selected frame, or in front of the selected layer.
  public func seat(_ l: [Node], on page: Node) -> (into: Node, above: Node?) {
    var into = page, above: Node?; let l = tops(l).filter { !isGone($0.index) }
    if l.count == 1, let n = l.first, holds(n), !n.isGroup { into = n } else if let n = l.last, let p = n.parent { into = p; above = n }
    while let up = into.parent, isVariantSet(into) || refusal(into: into) != nil { above = into; into = up }
    return (into, above) }
  /// Puts an instance of component `c` with its middle at a point of the page, in front of `above`. A set gives the variant at its top left.
  /// Beside the component itself, not inside it.
  public func insertCopy(of c: Int, in parent: Node, above: Node? = nil, at middle: CGPoint) throws -> (Step, Node) {
    let main = standard(c); guard kind(main) == "SYMBOL", !isGone(main) else { throw Refusal(message: kind(c) == "FRAME" ? "This set has no variants" : "This component isn't there any more") }
    var into = parent, above = above
    // A frame inside a component belongs to it as much as the component does.
    func closed(_ n: Node) -> Bool { guard let owner = n.p.type == "SYMBOL" ? n : n.ancestor("SYMBOL") else { return false }; return owner.index == main || (try? notNested([copyRecord(of: main)], in: owner)) == nil }
    while let up = into.parent, isVariantSet(into) || refusal(into: into) != nil || closed(into) { above = into; into = up }
    var made: Node!
    let s = try step { s in try fill(into, itself: true); try fitted(into, s) {
      let z = try load(main).size ?? .zero, o = middle.applying(into.toPage.inverted()); made = try standIn(main, into, above, CGPoint(x: (o.x - z.width / 2).rounded(), y: (o.y - z.height / 2).rounded()), [:], s) } }
    return (s, made) }
  private func standIn(_ main: Int, _ into: Node, _ above: Node?, _ at: CGPoint, _ more: [String: Data?], _ s: Step) throws -> Node {
    if let o = obstacle(into: into) { throw o }; if let owner = into.p.type == "SYMBOL" ? into : into.ancestor("SYMBOL") { if owner.index == main { throw Refusal.nested }; try notNested([copyRecord(of: main)], in: owner) }
    let id = fresh(), home = holder(into), key = newOrders(in: into, above: above, 1)[0], type = try typeID("INSTANCE"), name = componentName(main)
    let b = try rewrite("NodeChange", copyRecord(of: main, named: name), (["guid": encoded(guid: id), "parentIndex": parentField(home, key), "visible": Data([1]), "transform": matrix(.init(translationX: at.x, y: at.y))] as [String: Data?]).merging(more) { a, _ in a })
    return try include([insert(b, Head(guid: id, parent: home, order: key, type: type, name: name), s)], in: into, s)[0] }

  /// Shows component `c` where some layers are now: instances switch to it and keep what was changed in them; any other layer goes, and an instance takes its place, its order and its constraints.
  public func putInstead(_ nodes: [Node], _ c: Int) throws -> (Step, [Node]) {
    let l = tops(nodes); guard !l.isEmpty else { throw Refusal(message: "Select the layer or instance you want to swap") }; let main = standard(c); var out: [Node] = []
    for n in l where n.p.type != "INSTANCE" { if let o = hindrance(n) { throw o }; if let p = n.parent, isVariantSet(p) { throw Refusal(message: "Component sets can only contain components") }
      if family(n.index).contains(main) { throw Refusal(message: "This is the component itself, so an instance can't take its place") } }
    let s = try recorded { for n in l {
      if n.p.type == "INSTANCE" { _ = try swap([n], to: c); out.append(n); continue }
      try fill(n); guard let p = n.parent else { throw Refusal.instance }
      _ = try step { s in try fitted(p, s) {
        let r = CGRect(origin: .zero, size: n.p.size ?? .zero).applying(n.p.transform ?? .identity), f = try own(n.index); var keep: [String: Data?] = [:]
        for k in ["horizontalConstraint", "verticalConstraint", "stackPositioning"] + Array(Self.cellFields) { if let v = f[k] { keep[k] = v } }
        out.append(try standIn(main, p, n, CGPoint(x: r.minX, y: r.minY), keep, s)); try drop([n], s) } } } }
    return (s, out) }

  /// What is written about some components, for finding them by it. Reads the file, so not for the main thread.
  public func notes(_ l: [Int]) -> [Int: String] {
    var out: [Int: String] = [:]; for i in l where !isGone(i) { if let t = (try? fields(i, ["symbolDescription"]))?["symbolDescription"] as? String, !t.isEmpty { out[i] = t } }; return out }
}
