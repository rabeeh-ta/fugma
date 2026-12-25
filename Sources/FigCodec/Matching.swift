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
  func alike(_ w: Node, in p: Node, last: Bool) -> [Node] {
    guard last else { return p.children.filter { $0.p.name == w.p.name } }
    if namesItself(w) { let a = manner(w); return p.children.filter { $0.p.type == "TEXT" && namesItself($0) && manner($0) == a } }
    return p.children.filter { $0.p.name == w.p.name && $0.p.type == w.p.type } }
  /// A text that is still called what it says.
  func namesItself(_ n: Node) -> Bool { n.p.type == "TEXT" && ((try? own(n.index)["autoRename"]).flatMap { $0 }.map { $0 != Data([0]) } ?? false) }
  /// The text style, or font and size where there is none.
  func manner(_ n: Node) -> String { guard let m = try? textModel(n) else { return "" }; if m.sharesStyle, let d = m.sharedID { return d.base64EncodedString() }; return "\(m.base.family) \(m.base.style) \(m.base.size)" }

  /// Layers of the other variants: ones with the same key, or else the same name in the same place.
  private func inVariants(_ n: Node, _ v: Node, _ set: Node) -> [Node] { set.children.compactMap { o in o !== v && o.p.type == "SYMBOL" ? counterpart(of: n, from: v, in: o) : nil } }
  /// The layer of variant `o` that stands for a layer of variant `v`.
  func counterpart(of n: Node, from v: Node, in o: Node) -> Node? {
    var way: [Node] = [], k: Node? = n, at: Node? = o; while let q = k, q !== v { way.insert(q, at: 0); k = q.parent }
    for (i, w) in way.enumerated() { guard let p = at else { break }; at = pair(w, of: v, in: p, of: o, last: i == way.count - 1) }
    return at }
  /// The child of `p` that belongs to `w`: the same key, or the same name and the same place among those. No layer stands for two.
  private func pair(_ w: Node, of v: Node, in p: Node, of o: Node, last: Bool) -> Node? {
    guard let home = w.parent else { return nil }; let ours = home.children, theirs = p.children
    func key(_ n: Node) -> GUID { n.p.overrideKey ?? guid(of: n.index) }
    guard let at = ours.firstIndex(where: { $0 === w }) else { return nil }; var spots: [GUID: Int] = [:]; for i in theirs.indices { let k = key(theirs[i]); if spots[k] == nil { spots[k] = i } }
    func keyed(_ i: Int) -> Int? { spots[key(ours[i])].flatMap { theirs[$0].p.type == ours[i].p.type ? $0 : nil } }
    if let i = keyed(at) { return theirs[i] }
    let pairs = ours.indices.map(keyed), taken = Set(pairs.compactMap { $0 }), free = ours.indices.filter { pairs[$0] == nil }, open = theirs.indices.filter { !taken.contains($0) }
    func named(_ i: Int) -> Int? {
      let name = ours[i].p.name, type = ours[i].p.type; func like(_ n: Node) -> Bool { n.p.type == type && n.p.name == name }
      var nth = 0; for j in free { if j == i { break }; if like(ours[j]) { nth += 1 } }; for j in open where like(theirs[j]) { if nth == 0 { return j }; nth -= 1 }; return nil }
    if let i = named(at) { return theirs[i] }; guard last, namesItself(w) else { return nil }
    // A text that is called what it says has no name to go by: the nearest one with the same look counts.
    let done = Set(free.compactMap(named)), look = manner(w), a = free.filter { named($0) == nil && namesItself(ours[$0]) && manner(ours[$0]) == look }, b = open.filter { !done.contains($0) && theirs[$0].p.type == "TEXT" && namesItself(theirs[$0]) && manner(theirs[$0]) == look }
    func spot(_ n: Node, _ top: Node) -> CGPoint { CGPoint(x: n.pageFrame.minX - top.pageFrame.minX, y: n.pageFrame.minY - top.pageFrame.minY) }
    var left = a.flatMap { i in b.map { j in (i, j, far(theirs[j], o, spot(ours[i], v))) } }.sorted { $0.2 < $1.2 }
    while let m = left.first { if m.0 == at { return theirs[m.1] }; left.removeAll { $0.0 == m.0 || $0.1 == m.1 } }; return nil }
}
