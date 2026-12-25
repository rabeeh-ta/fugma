import Foundation
import CoreGraphics

/// Editing the variants of a set together: which layers stand for each other, and changes that need a frame of their own in every variant.
/// "When you edit a variant while having multi-edit enabled, matching objects will automatically get the same edits." "Insert an object into one variant that repeats across all variants in a component set."
/// https://help.figma.com/hc/en-us/articles/21635177948567
extension Scene {
  /// The set of variants a layer is in, or the layer itself when it is one.
  public func variantSet(around n: Node) -> Node? { var k: Node? = n; while let q = k { if q.p.type == "FRAME", !q.insideInstance, isVariantSet(q) { return q }; k = q.parent }; return nil }
  /// The variant of this set that a layer is in, or is.
  public func variant(around n: Node, in set: Node) -> Node? { var k: Node? = n; while let q = k { if q.parent === set { return q.p.type == "SYMBOL" ? q : nil }; k = q.parent }; return nil }
  /// Layers sorted by the variant they are in, with the variant of the last one first. Layers outside the set aren't in any.
  public func byVariant(_ l: [Node], in set: Node) -> [(variant: Node, layers: [Node])] {
    var out: [(variant: Node, layers: [Node])] = [], at: [ObjectIdentifier: Int] = [:]; let last = l.last.flatMap { variant(around: $0, in: set) }
    for n in l { guard let v = variant(around: n, in: set) else { continue }; let id = ObjectIdentifier(v); if let i = at[id] { out[i].layers.append(n) } else { at[id] = out.count; out.append((v, [n])) } }
    if let last, let i = at[ObjectIdentifier(last)], i > 0 { out.insert(out.remove(at: i), at: 0) }; return out }

  /// Layers that came into one variant come into the others too, in the frame that matches, between the same neighbors and at the same place. Gives the layers that were made.
  /// A frame that isn't there in a variant, or can't take them, is passed over.
  @discardableResult public func repeatInVariants(_ new: [Node], of set: Node) throws -> [Node] {
    let l = tops(new).filter { !$0.insideInstance }; guard let from = l.first.flatMap({ variant(around: $0, in: set) }), l.allSatisfy({ $0 !== from && variant(around: $0, in: set) === from }) else { return [] }
    var homes: [Node] = []; for n in l { if let p = n.parent, !homes.contains(where: { $0 === p }) { homes.append(p) } }; var out: [Node] = []
    for to in set.children where to !== from && to.p.type == "SYMBOL" {
      for p in homes {
        guard let q = p === from ? to : counterpart(of: p, from: from, in: to), !q.insideInstance, obstacle(into: q) == nil else { continue }
        let kin = p.children, mine = kin.filter { k in l.contains { $0 === k } }.filter { n in (try? notNested(family(n.index).map { doc.bytes($0) }, in: to)) != nil }; guard !mine.isEmpty else { continue }
        // Behind which layer it goes: the nearest one below it that has a match there.
        var i = kin.firstIndex { $0 === mine[0] } ?? 0, below: Node?; while i > 0, below == nil { i -= 1; let k = kin[i]; if !mine.contains(where: { $0 === k }) { below = counterpart(of: k, from: from, in: to) } }
        if let b = below, b.parent !== q { below = nil }
        _ = try step { s in try fitted(q, s) {
          let rest = kids[holder(q)] ?? [], keys = orders(rest, below.flatMap { b in rest.firstIndex(of: b.index).map { $0 + 1 } } ?? 0, mine.count)
          out += try clone(mine.map(\.index), into: q, keys, s) { $0 } } } } }
    return out }

  /// The layer of a record somewhere inside `top`, as it hangs there.
  public func node(_ i: Int, below top: Node) -> Node? {
    var way: [Int] = [], k = i; while k != top.index { way.append(k); guard way.count < 512, let up = byGUID[heads[k].parent] else { return nil }; k = up }
    var n: Node? = top; for j in way.reversed() { n = n?.children.first { $0.index == j } }; return n }

  /// What came into one variant since the file had `n` records, and into no other, comes into the others as well. Layers that were there before and only got something new around them don't count.
  public func repeatNew(since n: Int, of set: Node) throws -> [Node] {
    guard total() > n else { return [] }; var l: [Node] = []
    for i in n..<total() where !isGone(i) { guard let up = byGUID[heads[i].parent], up < n, let k = node(i, below: set), let v = variant(around: k, in: set) else { continue }; if v === k { return [] }; l.append(k) }
    guard byVariant(l, in: set).count == 1, l.allSatisfy({ family($0.index).allSatisfy { $0 >= n } }) else { return [] }; return try repeatInVariants(l, of: set) }

  /// The same, as a part of the change that brought the first one.
  public func repeatNew(since n: Int, of set: Node, as s: Step) throws { let more = try recorded { _ = try repeatNew(since: n, of: set) }; if !more.isEmpty { s.absorb(more) } }

  /// Where layers go when some of them go into a frame of one variant: each variant's own into the frame that matches, between the same neighbors.
  /// Looked up before anything moves. Layers of a variant without such a frame stay where they are, and layers from outside the set go where they were dropped.
  public func places(_ parts: [[Node]], of set: Node, into p: Node, at: Int) -> [(layers: [Node], into: Node, at: Int)] {
    guard let from = variant(around: p, in: set) else { let l = parts.flatMap { $0 }; return l.isEmpty ? [] : [(l, p, at)] }; let kin = p.children
    return parts.compactMap { l in
      guard let v = l.first.flatMap({ variant(around: $0, in: set) }), v !== from else { return l.isEmpty ? nil : (l, p, at) }
      guard let q = p === from ? v : counterpart(of: p, from: from, in: v), obstacle(into: q) == nil else { return nil }
      var i = min(at, kin.count), to: Int?; while i > 0, to == nil { i -= 1; if let b = counterpart(of: kin[i], from: from, in: v) { to = q.children.firstIndex { $0 === b }.map { $0 + 1 } } }; return (l, q, i == 0 && to == nil ? 0 : to ?? q.children.count) } }

  /// The names of layers that were made one variant after the other become those of the first: the same place in the list, the same kind. Without it a second group would be called differently, and no longer match.
  /// Only for layers from record `n` on, and never for texts, which can be called what they say.
  public func sameNames(_ made: [[Node]], since n: Int = 0) throws {
    guard let first = made.first else { return }
    for l in made.dropFirst() { for (a, b) in zip(first, l) where a.index >= n && b.index >= n && a.p.type == b.p.type && a.p.type != "TEXT" && a.p.name != b.p.name { if let t = a.p.name { try edit(b, .rename(t)) } } } }

  /// New points for a shape, and for the ones in the other variants that had the same points.
  public func setPoints(_ n: Node, _ q: Settled, inVariantsOf set: Node) throws -> (Step, Node) {
    let old = try? points(of: n).net, was = n.p.transform ?? .identity, twins = matching([n]).dropFirst().filter { k in k.p.size == n.p.size && variant(around: k, in: set) != nil && (try? points(of: k).net) == old }.map { ($0, $0.p.transform ?? .identity) }
    var made: Node!; let s = try recorded { made = try setPoints(n, q).1; let now = made.p.transform ?? .identity
      for (k, t) in twins { let m = try setPoints(k, q).1; var to = m.p.transform ?? .identity; to.tx = t.tx + now.tx - was.tx; to.ty = t.ty + now.ty - was.ty; if to != m.p.transform { _ = try change([(m, [.move(CGPoint(x: to.tx, y: to.ty))])]) } } }
    return (s, made) }
}
