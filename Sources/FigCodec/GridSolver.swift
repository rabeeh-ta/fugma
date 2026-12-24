import Foundation
import CoreGraphics

/// Rows and columns: how large each is, and where that puts the layers.
extension Solver {
  func grid(_ n: Node, _ w: CGFloat?, _ h: CGFloat?) -> Answer {
    let now = n.p.size ?? .zero, pad = Self.pads(n), gaps = n.gridGaps, all = Lattice.cells(n), columns = n.gridColumns; var rows = n.gridRows
    // Layers without a row yet get one as large as they are.
    while rows.count < all.map({ $0.cell.row + $0.cell.rows }).max() ?? 0 { rows.append(Lattice.Track(id: 0, order: "", kind: rows.last?.kind ?? .hug, value: rows.last?.value ?? 1)) }
    func fixed(_ g: CGFloat?, _ d: Int) -> CGFloat? { g ?? (n.hugs(d) ? nil : d == 0 ? now.width : now.height) }
    struct Item { let node: Node, cell: Cell, across: Bool, down: Bool, side: Bool; var size: CGSize, box: CGRect, w: CGFloat?, h: CGFloat? }
    /// Sizes are asked for along the frame. A layer on its side has them the other way round.
    func set(_ k: inout Item, _ x: CGFloat?, _ y: CGFloat?) { (k.w, k.h) = k.side ? (y, x) : (x, y); k.size = solve(k.node, k.w, k.h).size; k.box = Self.box(k.node, k.size) }
    var kids = all.map { a -> Item in let k = a.node, side = Self.quarter(k); var i = Item(node: k, cell: a.cell, across: (k.p.flow?.grow ?? 0) > 0 && !k.hugs(side ? 1 : 0), down: k.p.flow?.alignSelf == 3 && !k.hugs(side ? 0 : 1), side: side, size: .zero, box: .zero, w: nil, h: nil); set(&i, nil, nil); return i }
    /// `need` is what a layer takes along this direction when nothing stretches it.
    func lengths(_ l: [Lattice.Track], _ room: CGFloat?, _ gap: CGFloat, _ need: [(at: Int, count: Int, size: CGFloat)]) -> [CGFloat] {
      var z = l.enumerated().map { i, t -> CGFloat in t.kind == .fixed ? t.value : t.kind == .flex && room != nil ? 0 : need.filter { $0.at == i && $0.count == 1 }.map(\.size).max() ?? 0 }
      let parts = l.indices.filter { l[$0].kind == .flex }
      if room == nil, !parts.isEmpty { let unit = parts.map { z[$0] / max(l[$0].value, 0.01) }.max() ?? 0; for i in parts { z[i] = unit * l[i].value } }
      // A layer over several tracks makes the ones that fit their contents larger together.
      for q in need where q.count > 1 { let over = q.at..<min(q.at + q.count, l.count), soft = over.filter { l[$0].kind == .hug }; guard !soft.isEmpty, !(room != nil && over.contains { l[$0].kind == .flex }) else { continue }
        let more = q.size - over.reduce(0) { $0 + z[$1] } - gap * CGFloat(over.count - 1); if more > 0 { for i in soft { z[i] += more / CGFloat(soft.count) } } }
      if let room, !parts.isEmpty { let left = max(0, room - gap * CGFloat(max(l.count - 1, 0)) - l.indices.reduce(0) { $0 + (l[$1].kind == .flex ? 0 : z[$1]) }), sum = parts.reduce(0) { $0 + l[$1].value }; for i in parts { z[i] = sum > 0 ? left * l[i].value / sum : 0 } }
      return z }
    func span(_ z: [CGFloat], _ at: Int, _ count: Int, _ gap: CGFloat) -> CGFloat { let r = at..<min(at + count, z.count); return r.isEmpty ? 0 : z[r].reduce(0, +) + gap * CGFloat(r.count - 1) }
    func starts(_ z: [CGFloat], _ from: CGFloat, _ gap: CGFloat) -> [CGFloat] { var x = from; return z.map { let v = x; x += $0 + gap; return v } }
    let both = [pad[0] + pad[2], pad[1] + pad[3]], wide = fixed(w, 0), high = fixed(h, 1)
    let cols = lengths(columns, wide.map { $0 - both[0] }, gaps.column, kids.map { ($0.cell.column, $0.cell.columns, $0.across ? Self.reach($0.node, $0.side ? 1 : 0).lowerBound : $0.box.width) })
    func across(_ k: Item) -> CGFloat? { k.across ? Self.clamp(span(cols, k.cell.column, k.cell.columns, gaps.column), Self.reach(k.node, k.side ? 1 : 0)) : nil }
    for i in kids.indices where kids[i].across { set(&kids[i], across(kids[i]), nil) }
    let tall = lengths(rows, high.map { $0 - both[1] }, gaps.row, kids.map { k in (k.cell.row, k.cell.rows, k.down ? natural(k.node, k.side ? 0 : 1, k.side ? k.size.height : k.size.width) ?? k.box.height : k.box.height) })
    for i in kids.indices where kids[i].down { let k = kids[i]; set(&kids[i], across(k), Self.clamp(span(tall, k.cell.row, k.cell.rows, gaps.row), Self.reach(k.node, k.side ? 0 : 1))) }
    let x = starts(cols, pad[0], gaps.column), y = starts(tall, pad[1], gaps.row)
    let seats = kids.map { k -> Seat in let side = k.node.cellSides, a = span(cols, k.cell.column, k.cell.columns, gaps.column) - k.box.width, b = span(tall, k.cell.row, k.cell.rows, gaps.row) - k.box.height, t = k.node.p.transform ?? .identity
      let ox = (x.indices.contains(k.cell.column) ? x[k.cell.column] : pad[0]) + a * CGFloat(side.across) / 2, oy = (y.indices.contains(k.cell.row) ? y[k.cell.row] : pad[1]) + b * CGFloat(side.down) / 2
      return Seat(node: k.node, size: k.size, at: CGAffineTransform(a: t.a, b: t.b, c: t.c, d: t.d, tx: ox - k.box.minX, ty: oy - k.box.minY), w: k.w, h: k.h) }
    let z = CGSize(width: wide ?? Self.clamp(cols.reduce(both[0] + gaps.column * CGFloat(max(cols.count - 1, 0)), +), Self.limits(n, 0)), height: high ?? Self.clamp(tall.reduce(both[1] + gaps.row * CGFloat(max(tall.count - 1, 0)), +), Self.limits(n, 1)))
    return Answer(size: z, seats: seats + held(n, now, z)) }

  /// Where the rows and columns of a grid are, taken from the layers as they stand.
  public static func lines(_ n: Node) -> (columns: [ClosedRange<CGFloat>], rows: [ClosedRange<CGFloat>]) {
    let z = n.p.size ?? .zero, pad = pads(n), gaps = n.gridGaps, all = Lattice.cells(n)
    func go(_ l: [Lattice.Track], _ room: CGFloat, _ from: CGFloat, _ gap: CGFloat, _ size: (Int) -> CGFloat) -> [ClosedRange<CGFloat>] {
      var v = l.enumerated().map { $1.kind == .fixed ? $1.value : $1.kind == .hug ? size($0) : 0 }; let sum = l.reduce(0) { $0 + ($1.kind == .flex ? $1.value : 0) }, left = max(0, room - gap * CGFloat(max(l.count - 1, 0)) - v.reduce(0, +)); for i in l.indices where l[i].kind == .flex { v[i] = left * l[i].value / max(sum, 0.01) }
      var x = from; return v.map { let r = x...(x + $0); x += $0 + gap; return r } }
    return (go(n.gridColumns, z.width - pad[0] - pad[2], pad[0], gaps.column) { i in all.filter { $0.cell.column == i && $0.cell.columns == 1 }.map { box($0.node, $0.node.p.size ?? .zero).width }.max() ?? 0 },
      go(n.gridRows, z.height - pad[1] - pad[3], pad[1], gaps.row) { i in all.filter { $0.cell.row == i && $0.cell.rows == 1 }.map { box($0.node, $0.node.p.size ?? .zero).height }.max() ?? 0 }) }
}
