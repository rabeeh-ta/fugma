import Foundation
import CoreGraphics

/// Which changes in a component move layers in its copies, also where the component itself stays as large as it was.
extension Flow {
  /// Whether this says the same about how layers are arranged. What only shows, such as which one lies on top, doesn't count.
  func arranges(like o: Flow) -> Bool {
    func same(_ a: CGFloat?, _ b: CGFloat?) -> Bool { a == b || a?.isNaN == true && b?.isNaN == true }
    let own = zip(pads, o.pads).allSatisfy(same) && alignMain == o.alignMain && alignCross == o.alignCross && sizeMain == o.sizeMain && sizeCross == o.sizeCross && wrap == o.wrap && same(crossGap, o.crossGap) && spread == o.spread && borders == o.borders && version == o.version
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
  /// Components in which this step moved something while they stayed as large. Copies with an arrangement of their own need a new one.
  func rearranged(_ s: Step, _ resized: (Props, Props) -> Bool) -> [Node] {
    var out: [Node] = []
    for v in s.props.values where !v.node.insideInstance && (!v.p.arranges(like: v.node.p) || v.node.p.type != "SYMBOL" && resized(v.p, v.node.p)) { add(v.node) }
    for v in s.lists.values where !v.node.insideInstance { add(v.node) }
    func add(_ n: Node) { guard let m = n.p.type == "SYMBOL" ? n : n.ancestor("SYMBOL"), !m.insideInstance, m.arranges, !isGone(m.index), !out.contains(where: { $0 === m }), s.props[ObjectIdentifier(m)].map({ !resized($0.p, m.p) }) ?? true else { return }; out.append(m) }
    return out }
}
