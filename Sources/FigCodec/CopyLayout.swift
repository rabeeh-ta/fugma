import Foundation
import CoreGraphics

/// Which changes in a component move layers in its copies, also where the component itself stays as large as it was.
extension Flow {
  /// Whether this says the same about how layers are arranged. What only shows, such as which one lies on top, doesn't count.
  func arranges(like o: Flow) -> Bool {
    func same(_ a: CGFloat?, _ b: CGFloat?) -> Bool { a == b || a?.isNaN == true && b?.isNaN == true }
    let own = zip(pads, o.pads).allSatisfy(same) && alignMain == o.alignMain && alignCross == o.alignCross && sizeMain == o.sizeMain && sizeCross == o.sizeCross && wrap == o.wrap && same(crossGap, o.crossGap) && spread == o.spread && (borders ?? false) == (o.borders ?? false)
    return own && same(grow, o.grow) && alignSelf == o.alignSelf && least == o.least && most == o.most && ratio == o.ratio && (grid === o.grid || (grid ?? Lattice()).arranges(like: o.grid ?? Lattice())) }
}
extension Lattice {
  func arranges(like o: Lattice) -> Bool {
    func ids(_ l: [(id: GUID, order: String)]?) -> [String]? { l?.map { "\($0.id) \($0.order)" } }
    func sizes(_ l: [GUID: Size]?) -> [GUID: [CGFloat]]? { l?.mapValues { [CGFloat($0.kind.rawValue), $0.value] } }
    let tracks = ids(rowList) == ids(o.rowList) && ids(columnList) == ids(o.columnList) && sizes(rowSizes) == sizes(o.rowSizes) && sizes(columnSizes) == sizes(o.columnSizes) && rowGap == o.rowGap && columnGap == o.columnGap && grows == o.grows && flows == o.flows
    return tracks && row == o.row && column == o.column && rowSpan == o.rowSpan && columnSpan == o.columnSpan && down == o.down && across == o.across }
}
extension Props {
  func arranges(like o: Props) -> Bool {
    guard self.gap == o.gap, self.stack == o.stack, (self.visible != false) == (o.visible != false), self.absolute == o.absolute else { return false }
    let a = self.flow, b = o.flow; if a === b { return true }; return (a ?? Flow()).arranges(like: b ?? Flow()) }
}
extension Scene {
  /// Whether a layer arranges what is in it as it did with these properties. The layout version only counts where the two differ: strokes in the middle of the edge, lines, and
  /// frames that their padding or a limit holds open. Thousands of frames can get another version at once, and most copies need nothing then.
  func arranges(_ n: Node, like o: Props) -> Bool {
    guard n.p.arranges(like: o) else { return false }; let f = n.p.flow; guard (f?.version ?? 0) != (o.flow?.version ?? 0), (1...3).contains(n.p.stack ?? 0) else { return true }
    // A stroke inside takes the same room in both, one outside none. Only one in the middle differs.
    if f?.borders == true, (n.p.strokeSide ?? 0) == 0, (n.p.strokes ?? []).contains(where: \.visible) { return false }
    if n.children.contains(where: { $0.p.type == "LINE" }) { return false }
    let p = Solver.pads(n), z = n.p.size ?? .zero; return (0...1).allSatisfy { d in let v = p[d] + p[d + 2]; return v < (d == 0 ? z.width : z.height) - 0.01 && Solver.clamp(v, Solver.reach(n, d)) >= v - 0.01 } }
  /// Components in which this step moved something while they stayed as large. Copies with an arrangement of their own need a new one.
  func rearranged(_ s: Step, _ resized: (Props, Props) -> Bool) -> [Node] {
    var out: [Node] = []
    for v in s.props.values where !v.node.insideInstance && (!arranges(v.node, like: v.p) || v.node.p.type != "SYMBOL" && resized(v.p, v.node.p)) { add(v.node) }
    for v in s.lists.values where !v.node.insideInstance { add(v.node) }
    func add(_ n: Node) { guard let m = n.p.type == "SYMBOL" ? n : n.ancestor("SYMBOL"), !m.insideInstance, m.arranges || n.inRow(of: m), !isGone(m.index), !out.contains(where: { $0 === m }), s.props[ObjectIdentifier(m)].map({ !resized($0.p, m.p) }) ?? true else { return }; out.append(m) }
    return out }
}
extension Node {
  /// Whether this layer is, or is in, a frame with auto layout inside a component that has none itself. Copies that hide or change something in there fit that frame anew.
  func inRow(of m: Node) -> Bool { var u: Node? = self; while let q = u, q !== m { if q.arranges { return Solver.agrees(q) }; u = q.parent }; return false }
}
