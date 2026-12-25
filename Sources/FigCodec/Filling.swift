import Foundation
import CoreGraphics

/// A layer dragged to all the room its frame has for it fills the frame from then on.
/// "Child objects of an auto layout frame will also be set to Fill container if they are manually resized to the full available space of the parent frame." Article 360040451373 on help.figma.com.
extension Scene {
  /// The width (0) and height (1) a layer would have if it filled the frame around it, however large it may be itself. nil where that is no size to drag to:
  /// the frame is as large as its layers there, another layer fills it already, its lines wrap, or a limit of the layer stops it first.
  public func full(_ n: Node) -> [CGFloat?] {
    guard !n.insideInstance, seated(n), n.flows, let p = n.parent, obstacle(n) == nil, let z = p.p.size, let m = p.lane, p.p.flow?.wrap != true, Self.straight(n.p.transform ?? .identity) else { return [nil, nil] }
    let cell = p.isGrid ? Lattice.cells(p).first { $0.node === n }?.cell : nil
    return (0...1).map { d in
      guard !p.hugs(d), n.sizings(d).contains(.fill) else { return nil }
      if let c = cell { let l = d == 0 ? p.gridColumns : p.gridRows, from = d == 0 ? c.column : c.row; guard from < l.count, !l[from..<min(from + (d == 0 ? c.columns : c.rows), l.count)].contains(where: { $0.kind == .hug }) else { return nil } }
      else if d == m - 1, p.children.contains(where: { $0 !== n && $0.flows && $0.fills(d) }) { return nil }
      let keep = n.p, f = n.p.flow?.copy() ?? Flow(); defer { n.p = keep }
      if d == m - 1 { f.grow = 1 } else { f.alignSelf = 3 }; if let own = n.lane { if d == own - 1 { f.sizeMain = 0 } else { f.sizeCross = 0 } }
      if n.p.type == "TEXT" { f.autoSize = d == 1 ? 0 : f.autoSize == 1 ? 2 : f.autoSize }; f.least = nil; f.most = nil; n.p.flow = f
      let s = Solver(); s.careful = false; s.touched = [ObjectIdentifier(p)]
      guard let q = s.solve(p, p.hugs(0) ? nil : z.width, p.hugs(1) ? nil : z.height).seats?.first(where: { $0.node === n })?.size else { return nil }
      let v = d == 0 ? q.width : q.height; n.p = keep; return v >= 1 && abs(Solver.clamp(v, Solver.reach(n, d)) - v) < 0.01 ? v : nil } }
  /// Where that room is, in the coordinates of the frame: inside its padding, or the cells the layer takes in a grid.
  public func roomBox(_ n: Node) -> CGRect? {
    guard let p = n.parent, p.arranges, let z = p.p.size else { return nil }
    if p.isGrid, let c = Lattice.cells(p).first(where: { $0.node === n })?.cell { let l = Solver.lines(p), a = min(c.column + c.columns, l.columns.count) - 1, b = min(c.row + c.rows, l.rows.count) - 1; guard c.column <= a, c.row <= b else { return nil }
      return CGRect(x: l.columns[c.column].lowerBound, y: l.rows[c.row].lowerBound, width: l.columns[a].upperBound - l.columns[c.column].lowerBound, height: l.rows[b].upperBound - l.rows[c.row].lowerBound) }
    let q = Solver.pads(p); return CGRect(x: q[0], y: q[1], width: max(0, z.width - q[0] - q[2]), height: max(0, z.height - q[1] - q[3])) }
  /// How wide (0) or high (1) a layer that fills its cells in a grid would be over one, two or more of them, from the cell it starts in. Empty for others.
  /// `back`: with its far side staying, so it reaches to the cells before it.
  /// "To span a child object, be sure the child object is set to Fill container. Then select it and resize it on the canvas". Article 31289469907863.
  public func spanRooms(_ n: Node, _ d: Int, back: Bool = false) -> [(count: Int, size: CGFloat)] {
    guard !n.insideInstance, seated(n), n.fills(d), let p = n.parent, p.isGrid, obstacle(n) == nil, Self.straight(n.p.transform ?? .identity), let c = Lattice.cells(p).first(where: { $0.node === n })?.cell else { return [] }
    let l = Solver.lines(p), all = d == 0 ? l.columns : l.rows, kinds = (d == 0 ? p.gridColumns : p.gridRows).map(\.kind), from = d == 0 ? c.column : c.row; guard all.indices.contains(from) else { return [] }
    if back { let to = min(from + (d == 0 ? c.columns : c.rows), all.count) - 1; return (0...to).reversed().prefix { !kinds.indices.contains($0) || kinds[$0] != .hug }.compactMap { i in let v = all[to].upperBound - all[i].lowerBound; return v >= 1 && abs(Solver.clamp(v, Solver.reach(n, d)) - v) < 0.01 ? (to - i + 1, v) : nil } }
    return (from..<all.count).prefix { !kinds.indices.contains($0) || kinds[$0] != .hug }.compactMap { i in let v = all[i].upperBound - all[from].lowerBound; return v >= 1 && abs(Solver.clamp(v, Solver.reach(n, d)) - v) < 0.01 ? (i - from + 1, v) : nil } }
}
