import Foundation
import CoreGraphics

/// The same object in several frames, as a design with many screens has it: same name, same names of everything around it, equally deep.
extension Scene {
  /// The frame on the page or in a section that a layer is in, or the variant it is in. nil when the layer is one itself.
  private func screen(of n: Node) -> Node? {
    var k = n; while let p = k.parent { if ["CANVAS", "SECTION"].contains(p.p.type ?? "") || k.p.type == "SYMBOL" && !k.insideInstance && isVariantSet(p) { return k === n ? nil : k }; k = p }; return nil }
  /// Whether these can have matching layers at all, without looking for any.
  public func canMatch(_ l: [Node]) -> Bool { !l.isEmpty && l.contains { $0.parent.map { !["CANVAS", "SECTION"].contains($0.p.type ?? "") } ?? false } }

  /// The layers that match these in the other frames of the page, or of the section. The layers themselves come first. In a component set the other variants count.
  public func matching(_ l: [Node], pause: () -> Void = {}) -> [Node] {
    var out = l, seen = Set(l.map(ObjectIdentifier.init)); func add(_ n: Node) { if seen.insert(ObjectIdentifier(n)).inserted { out.append(n) } }
    for n in l {
      if !n.insideInstance, let v = n.p.type == "SYMBOL" ? n : n.ancestor("SYMBOL"), let set = v.parent, isVariantSet(set) { inVariants(n, v, set).forEach(add); continue }
      guard let top = screen(of: n), let home = top.parent else { continue }; var way: [(node: Node, kin: [Node])] = [], k = n
      while k !== top, let p = k.parent { way.insert((k, []), at: 0); k = p }
      for i in way.indices { way[i].kin = alike(way[i].node, in: way[i].node.parent!, last: i == way.count - 1) }
      let spot = CGPoint(x: n.pageFrame.minX - top.pageFrame.minX, y: n.pageFrame.minY - top.pageFrame.minY)
      for o in home.children where o !== top && !["SECTION", "TEXT"].contains(o.p.type ?? "") && !isVariantSet(o) { pause(); var at: Node? = o
        for (i, w) in way.enumerated() { guard let p = at else { break }; let last = i == way.count - 1, like = alike(w.node, in: p, last: last)
          // Texts named after their own words have no name to go by. The nearest one with the same look counts.
          if last, namesItself(w.node) { at = like.min { far($0, o, spot) < far($1, o, spot) }; continue }
          let nth = w.kin.firstIndex { $0 === w.node } ?? 0; at = like.indices.contains(nth) ? like[nth] : nil }
        if let at { add(at) } } }
    return out }

  private func far(_ n: Node, _ top: Node, _ p: CGPoint) -> CGFloat { hypot(n.pageFrame.minX - top.pageFrame.minX - p.x, n.pageFrame.minY - top.pageFrame.minY - p.y) }
  /// The children of a frame that could stand for a layer: the same name, and at the end of the way the same kind.
  private func alike(_ w: Node, in p: Node, last: Bool) -> [Node] {
    guard last else { return p.children.filter { $0.p.name == w.p.name } }
    if namesItself(w) { let a = manner(w); return p.children.filter { $0.p.type == "TEXT" && namesItself($0) && manner($0) == a } }
    return p.children.filter { $0.p.name == w.p.name && $0.p.type == w.p.type } }
  /// A text that is still called what it says.
  private func namesItself(_ n: Node) -> Bool { n.p.type == "TEXT" && ((try? own(n.index)["autoRename"]).flatMap { $0 }.map { $0 != Data([0]) } ?? false) }
  /// The text style, or font and size where there is none.
  private func manner(_ n: Node) -> String { guard let m = try? textModel(n) else { return "" }; if m.sharesStyle, let d = m.sharedID { return d.base64EncodedString() }; return "\(m.base.family) \(m.base.style) \(m.base.size)" }

  /// Layers of the other variants: ones with the same key, or else the same name in the same place.
  private func inVariants(_ n: Node, _ v: Node, _ set: Node) -> [Node] {
    var way: [Node] = [], k: Node? = n, out: [Node] = []; while let q = k, q !== v { way.insert(q, at: 0); k = q.parent }
    for o in set.children where o !== v && o.p.type == "SYMBOL" { var at: Node? = o
      for (i, w) in way.enumerated() { guard let p = at else { break }; let home = i == 0 ? v : way[i - 1], same = home.children.filter { $0.p.name == w.p.name && $0.p.type == w.p.type }, nth = same.firstIndex { $0 === w } ?? 0
        let key = try? self.key(w.index), like = p.children.filter { $0.p.name == w.p.name && $0.p.type == w.p.type }
        at = p.children.first { (try? self.key($0.index)) == key && $0.p.type == w.p.type } ?? (like.indices.contains(nth) ? like[nth] : like.last) }
      if let at { out.append(at) } }
    return out }
}
