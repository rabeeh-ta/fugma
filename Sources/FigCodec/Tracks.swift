import Foundation
import CoreGraphics

/// What people do to the rows and columns of a grid: more or fewer of them, other sizes, another order, and layers in their cells.
extension Lattice {
  /// The rows a grid has with the layers in it now. More when they need them, and none left over at the end when rows come and go by themselves.
  static func rows(_ n: Node, _ all: [(node: Node, cell: Cell, stated: Bool)]) -> [Track] {
    var l = n.gridRows; let need = max(all.map { $0.cell.row + $0.cell.rows }.max() ?? 0, 1)
    while l.count < need { l.append(Track(id: 0, order: "")) }
    if n.gridAutoRows, n.gridFlows, l.count > need { l.removeLast(l.count - need) }; return l }
  /// The place in a run of cells nearest to one that is gone, for layers that take `rows` by `columns`. A new row when nothing is free.
  static func nearest(_ q: Cell, rows: Int, wide: Int, _ taken: Set<Int>) -> Cell {
    var best: (far: Int, cell: Cell)?
    if q.rows <= rows { for y in 0...(rows - q.rows) { for x in 0...max(wide - q.columns, 0) { let c = Cell(row: y, column: x, rows: q.rows, columns: q.columns), far = (y - q.row) * (y - q.row) + (x - q.column) * (x - q.column)
      if far < best?.far ?? .max, taken.isDisjoint(with: c.keys(wide)) { best = (far, c) } } } }
    return best?.cell ?? Cell(row: rows, column: min(q.column, max(wide - q.columns, 0)), rows: q.rows, columns: q.columns) }
}
extension Cell {
  /// Its places in a grid this many columns wide, counted along the rows.
  func keys(_ wide: Int) -> [Int] { (row..<(row + rows)).flatMap { y in (column..<min(column + columns, wide)).map { y * wide + $0 } } }
  func overlaps(_ o: Cell) -> Bool { row < o.row + o.rows && o.row < row + rows && column < o.column + o.columns && o.column < column + columns }
  func part(rows r: Bool) -> Range<Int> { r ? row..<(row + rows) : column..<(column + columns) }
}

extension Scene {
  /// Writes down in which cell each layer stands, adding rows for the ones that don't fit. The format wants it said for every layer.
  /// Rows that come and go with the layers go when nothing stands in them.
  func seatGrid(_ n: Node, _ s: Step) throws {
    guard n.isGrid, !n.insideInstance, n.p.type != "INSTANCE", !n.gridColumns.isEmpty else { return }
    let all = Lattice.cells(n), need = all.map { $0.cell.row + $0.cell.rows }.max() ?? 0, now = n.gridRows; var l = now
    if need > l.count { l = counted(l, need) }
    else if n.gridAutoRows {
      var used = Set(all.flatMap { Array($0.cell.part(rows: true)) })
      // A hidden layer keeps its row for when it is shown again.
      if !n.gridFlows { for k in n.children where k.p.visible == false && k.p.absolute != true { if let g = k.p.flow?.grid?.row, let i = l.firstIndex(where: { $0.id == g }) { used.formUnion(i..<(i + k.spans.rows)) } } }
      l = l.enumerated().filter { used.contains($0.offset) }.map(\.element); if l.isEmpty { l = Array(now.prefix(1)) } }
    if l.count != now.count { note(n, s); try write(flow: tracks(l, rows: true), n) }
    let r = n.gridRows, c = n.gridColumns
    for a in l.count == now.count ? all : Lattice.cells(n) where !a.stated { let g = a.node.p.flow?.grid; guard r.indices.contains(a.cell.row), g?.row != r[a.cell.row].id || g?.column != c[a.cell.column].id else { continue }
      try anchor(a.node, r[a.cell.row].id, c[a.cell.column].id, s) } }
  private func anchor(_ n: Node, _ row: GUID?, _ column: GUID?, _ s: Step) throws { note(n, s); try write(flow: ["gridRowAnchor": row.map { encoded(guid: $0) }, "gridColumnAnchor": column.map { encoded(guid: $0) }], n) }
  private func span(_ n: Node, rows: Bool, _ v: Int, _ s: Step) throws { note(n, s); try write(flow: [rows ? "gridRowSpan" : "gridColumnSpan": v > 1 ? encoded(v) : nil as Data?], n) }

  /// Puts layers in cells one after another, from this one on. Whoever stands there takes the place that came free, or the next empty one.
  func place(_ l: [Node], in p: Node, from first: Int, _ s: Step) throws {
    let wide = max(p.gridColumns.count, 1), mine = Set(l.map(ObjectIdentifier.init)), old = Lattice.cells(p), was = Dictionary(old.filter(\.stated).map { (ObjectIdentifier($0.node), $0.cell) }) { a, _ in a }
    var at = max(first, 0), own = Set<Int>(), to: [Cell] = []
    for n in l { let z = n.spans; var q = Cell(row: 0, column: 0, rows: min(z.rows, 200), columns: min(z.columns, wide))
      // A wide layer dropped near the end of a row moves up, so that it fits.
      if to.isEmpty, at % wide + q.columns > wide { at = at / wide * wide + wide - q.columns }
      while true { q.row = at / wide; q.column = at % wide; if q.column + q.columns <= wide, own.isDisjoint(with: q.keys(wide)) { break }; at += 1 }
      own.formUnion(q.keys(wide)); to.append(q); at += q.columns }
    let need = to.map { $0.row + $0.rows }.max() ?? 0; if need > p.gridRows.count { note(p, s); try write(flow: tracks(counted(p.gridRows, need), rows: true), p) }; let r = p.gridRows, c = p.gridColumns
    var free = l.count == 1 ? was[ObjectIdentifier(l[0])].flatMap { $0.overlaps(to[0]) ? nil : $0 } : nil
    for o in old where o.stated && !mine.contains(ObjectIdentifier(o.node)) && to.contains(where: o.cell.overlaps) {
      if let f = free, f.rows == o.cell.rows, f.columns == o.cell.columns { try anchor(o.node, r[f.row].id, c[f.column].id, s); free = nil } else { try anchor(o.node, nil, nil, s) } }
    for (n, q) in Swift.zip(l, to) { try anchor(n, r[q.row].id, c[q.column].id, s) } }
  /// Layers in the way of one that takes more cells now go to the next free ones.
  func clear(around n: Node, in p: Node, _ s: Step) throws {
    let all = Lattice.cells(p); guard !p.gridFlows, let q = all.first(where: { $0.node === n })?.cell else { return }
    for a in all where a.node !== n && a.stated && a.cell.overlaps(q) { try anchor(a.node, nil, nil, s) } }
  /// Moves layers in a grid to the next cell, or past the next one in the list with automatic positioning.
  public func nudge(_ nodes: [Node], _ dx: Int, _ dy: Int) throws -> Step {
    guard let n = nodes.first, nodes.count == 1, let p = n.parent, p.isGrid, let q = Lattice.cells(p).first(where: { $0.node === n })?.cell else { throw Refusal(message: "Move one layer at a time through a grid") }
    let wide = p.gridColumns.count
    if p.gridFlows { var l = p.children.filter(\.flows); guard let i = l.firstIndex(where: { $0 === n }) else { return Step() }; let j = i + dx + dy * wide; guard l.indices.contains(j) else { return Step() }
      l.remove(at: i); l.insert(n, at: j); return try step { s in watch([p], s); try relist(p, l, s); try refit([p], s) } }
    let x = q.column + dx, y = q.row + dy; guard p.gridColumns.indices.contains(x), y >= 0, y <= p.gridRows.count else { return Step() }
    return try step { s in watch([p], s); try place([n], in: p, from: y * wide + x, s); try refit([p], s) } }
  /// Another order for the layers that stand in cells. The others keep their place in the list.
  private func relist(_ p: Node, _ l: [Node], _ s: Step) throws {
    var next = l.makeIterator(); let all = p.children.map { k in k.flows ? next.next() ?? k : k }; guard !Swift.zip(all, p.children).allSatisfy({ $0 === $1 }) else { return }; try put(all, in: p, at: 0, s) }
  /// Layers of a frame that had no order so far go row by row, as they are read.
  func read(inOrder n: Node, _ s: Step) throws {
    var l = n.children.filter(\.flows).map { ($0, CGRect(origin: .zero, size: $0.p.size!).applying($0.p.transform ?? .identity)) }.sorted { ($0.1.minY, $0.1.minX) < ($1.1.minY, $1.1.minX) }, out: [Node] = []
    while let top = l.first { let row = l.filter { $0.1.minY < top.1.midY || $0.0 === top.0 }.sorted { $0.1.minX < $1.1.minX }, ids = Set(row.map { ObjectIdentifier($0.0) }); out += row.map(\.0); l.removeAll { ids.contains(ObjectIdentifier($0.0)) } }
    try relist(n, out, s) }

  /// Between which layers a point is in a grid that keeps the order of the list, with a line there.
  func between(in p: Node, at page: CGPoint, _ moving: [Node]) -> (index: Int, line: (CGPoint, CGPoint))? {
    let up = p.toPage; guard abs(up.a * up.d - up.b * up.c) > 1e-9 else { return nil }; let q = page.applying(up.inverted()), l = Solver.lines(p); guard let first = l.columns.first, let top = l.rows.first else { return nil }
    func box(_ c: Cell) -> CGRect? { guard l.columns.indices.contains(c.column), l.rows.indices.contains(c.row) else { return nil }; let a = l.columns[c.column], b = l.columns[min(c.column + c.columns, l.columns.count) - 1], d = l.rows[c.row], e = l.rows[min(c.row + c.rows, l.rows.count) - 1]
      return CGRect(x: a.lowerBound, y: d.lowerBound, width: b.upperBound - a.lowerBound, height: max(e.upperBound - d.lowerBound, 8)) }
    func far(_ r: CGRect) -> CGFloat { hypot(max(r.minX - q.x, q.x - r.maxX, 0), max(r.minY - q.y, q.y - r.maxY, 0)) }
    let all = Lattice.cells(p).compactMap { a in moving.contains { $0 === a.node } ? nil : box(a.cell).map { (a.node, $0) } }
    guard let near = all.min(by: { far($0.1) < far($1.1) }), let i = p.children.firstIndex(where: { $0 === near.0 }) else {
      return (p.children.count, (CGPoint(x: first.lowerBound, y: top.lowerBound).applying(up), CGPoint(x: first.lowerBound, y: max(top.upperBound, top.lowerBound + 8)).applying(up))) }
    let after = q.x > near.1.midX, side = min(p.gridGaps.column, 40) / 2, x = after ? near.1.maxX + side : near.1.minX - side
    return (i + (after ? 1 : 0), (CGPoint(x: x, y: near.1.minY).applying(up), CGPoint(x: x, y: near.1.maxY).applying(up))) }

  // MARK: How many
  /// More or fewer rows or columns. Layers in one that goes move to the nearest free cell, and layers over it get narrower.
  func recount(_ n: Node, rows: Bool, _ v: Int, _ s: Step) throws {
    let old = rows ? n.gridRows : n.gridColumns, most = rows ? 200 : 50, v = max(1, min(v, max(most, old.count)))
    if rows, n.gridAutoRows { try write(flow: ["gridAutoTracks": nil as Data?], n) }
    guard v != old.count else { return }; if v > old.count { try write(flow: tracks(counted(old, v), rows: rows), n); return }
    let all = Lattice.cells(n), wide = rows ? n.gridColumns.count : v; var high = rows ? v : n.gridRows.count
    if !rows { for a in all where a.node.spans.columns > v { try span(a.node, rows: false, v, s) } }
    if n.gridFlows { try write(flow: tracks(Array(old.prefix(v)), rows: rows), n); return }
    var taken = Set<Int>(), to: [(node: Node, cell: Cell, was: Cell)] = []
    for a in all { let r = a.cell.part(rows: rows); guard r.lowerBound < v else { continue }; var q = a.cell; if rows { q.rows = min(q.rows, v - q.row) } else { q.columns = min(q.columns, v - q.column) }
      taken.formUnion(q.keys(wide)); if q != a.cell { to.append((a.node, q, a.cell)) } }
    for a in all.filter({ $0.cell.part(rows: rows).lowerBound >= v }).sorted(by: { ($0.cell.row, $0.cell.column) < ($1.cell.row, $1.cell.column) }) { var q = a.cell
      if rows { q.rows = min(q.rows, v); q.row = v - q.rows } else { q.columns = min(q.columns, v); q.column = v - q.columns }
      q = Lattice.nearest(q, rows: high, wide: wide, taken); high = max(high, q.row + q.rows); taken.formUnion(q.keys(wide)); to.append((a.node, q, a.cell)) }
    try write(flow: tracks(Array(old.prefix(v)), rows: rows), n); if high > n.gridRows.count { try write(flow: tracks(counted(n.gridRows, high), rows: true), n) }
    let r = n.gridRows, c = n.gridColumns
    for x in to { if x.cell.rows != x.was.rows { try span(x.node, rows: true, x.cell.rows, s) }; if x.cell.columns != x.was.columns { try span(x.node, rows: false, x.cell.columns, s) }; try anchor(x.node, r[x.cell.row].id, c[x.cell.column].id, s) } }
  func setTracks(_ n: Node, _ c: FlowChange, _ s: Step) throws {
    switch c {
    case .autoRows(let on): try write(flow: ["gridAutoTracks": on ? enumeration("GridAutoTracks", "ROWS") : nil as Data?], n)
    case .flowing(let on):
      // Going over to cells of their own, layers stay where they are. The other way round they close up, and rows come and go with them.
      if on { try write(flow: ["gridReflowEnabled": Data([1]), "gridAutoTracks": enumeration("GridAutoTracks", "ROWS")], n); return }
      let all = Lattice.cells(n), r = n.gridRows, c = n.gridColumns; try write(flow: ["gridReflowEnabled": nil as Data?], n)
      for a in all where r.indices.contains(a.cell.row) { try anchor(a.node, r[a.cell.row].id, c[a.cell.column].id, s) }
    case .tracks(let isRow, let at, let kind, let v):
      var l = isRow ? n.gridRows : n.gridColumns; guard !at.isEmpty, at.allSatisfy(l.indices.contains) else { throw Refusal(message: isRow ? "That row isn't there any more" : "That column isn't there any more") }
      let now = v == nil && kind == .fixed ? { isRow ? $0.rows : $0.columns }(Solver.lines(n)).map { ($0.upperBound - $0.lowerBound).rounded() } : []
      for i in at { l[i].kind = kind; l[i].value = kind == .hug ? 1 : max(v ?? (now.indices.contains(i) ? now[i] : 1), kind == .fixed ? 0 : 0.01) }; try write(flow: tracks(l, rows: isRow), n)
    default: break } }

  // MARK: Adding, taking away, moving
  /// A new row or column in front of the one at `at`, or at the end. It shares the free space.
  public func addTrack(rows: Bool, at: Int, of n: Node) throws -> Step {
    try mayFlow(n, .rows(1)); var l = rows ? n.gridRows : n.gridColumns; guard l.count < (rows ? 200 : 50) else { throw Refusal(message: rows ? "A grid can't have more rows" : "A grid can't have more columns") }
    let at = min(max(at, 0), l.count); let key = Self.between(at > 0 ? l[at - 1].order : "", at < l.count ? l[at].order : nil); l.insert(Lattice.Track(id: fresh(), order: key), at: at)
    return try step { s in watch([n], s); note(n, s); if rows, n.gridAutoRows { try write(flow: ["gridAutoTracks": nil as Data?], n) }; try write(flow: tracks(l, rows: rows), n); try seatGrid(n, s); reflow(s).insist(n); try refit([n], s) } }
  /// Takes rows or columns away with what stands in them. Layers that reach further get smaller. One always stays.
  public func removeTracks(_ at: [Int], rows: Bool, of n: Node) throws -> Step {
    try mayFlow(n, .rows(1)); let l = rows ? n.gridRows : n.gridColumns, gone = Set(at.filter(l.indices.contains)); guard !gone.isEmpty else { return Step() }
    let all = Lattice.cells(n), inside = all.filter { $0.cell.part(rows: rows).allSatisfy(gone.contains) }.map(\.node), left = l.enumerated().filter { !gone.contains($0.offset) }.map(\.element)
    let over = all.compactMap { a -> (Node, [Int])? in let r = a.cell.part(rows: rows), k = r.filter { !gone.contains($0) && $0 < l.count }; return k.isEmpty || k.count == r.count ? nil : (a.node, k) }
    return try recorded {
      if !inside.isEmpty { _ = try delete(inside) }
      _ = try step { s in watch([n], s); note(n, s)
        for (k, keep) in over { try span(k, rows: rows, keep.count, s); if !n.gridFlows { note(k, s); try write(flow: [rows ? "gridRowAnchor" : "gridColumnAnchor": encoded(guid: l[keep[0]].id)], k) } }
        // Rows that come and go may be gone with their layers already.
        let here = Set((rows ? n.gridRows : n.gridColumns).map(\.id)); var keep = left.filter { here.contains($0.id) }; if keep.isEmpty { keep = Array((rows ? n.gridRows : n.gridColumns).prefix(1)) }
        try write(flow: tracks(keep, rows: rows), n); try seatGrid(n, s); reflow(s).insist(n); try refit([n], s) } } }
  /// Which tracks have to go along when these move: a layer over several of them keeps them together. And where they can land, without coming between the tracks of such a layer.
  public func movable(_ at: [Int], rows: Bool, to: Int, of n: Node) -> (tracks: [Int], to: Int) {
    let long = Lattice.cells(n).map { $0.cell.part(rows: rows) }.filter { $0.count > 1 }; var l = Set(at), before = 0; repeat { before = l.count; for r in long where r.contains(where: l.contains) { l.formUnion(r) } } while l.count != before
    var to = to; while let r = long.first(where: { !$0.contains(where: l.contains) && $0.lowerBound < to && to < $0.upperBound }) { to = to - r.lowerBound < r.upperBound - to ? r.lowerBound : r.upperBound }
    return (l.sorted(), to) }
  /// Moves rows or columns, with what is in them, in front of the one that is at `to` now. Says where they are afterwards.
  public func moveTracks(_ at: [Int], rows: Bool, to: Int, of n: Node) throws -> (step: Step, now: [Int]) {
    try mayFlow(n, .rows(1)); let l = rows ? n.gridRows : n.gridColumns; guard !at.isEmpty, at.allSatisfy(l.indices.contains) else { throw Refusal(message: "Those tracks aren't there any more") }
    let m = movable(at, rows: rows, to: min(max(to, 0), l.count), of: n), mine = Set(m.tracks), start = m.to - m.tracks.filter { $0 < m.to }.count, now = m.tracks.indices.map { start + $0 }
    var order = Array(l.indices); order.shift(m.tracks, to: m.to); guard order != Array(l.indices) else { return (Step(), now) }
    // Only the ones that move get a new place in the file, unless there is no room between their neighbours.
    let lo = start > 0 ? l[order[start - 1]].order : "", after = start + m.tracks.count, hi = after < order.count ? l[order[after]].order : nil, fits = hi.map { lo.utf8.lexicographicallyPrecedes($0.utf8) } ?? true, keys = fits ? Self.spread(lo, hi, m.tracks.count) : Self.spread("", nil, l.count)
    let new = order.enumerated().map { i, from -> Lattice.Track in var t = l[from]; if !fits { t.order = keys[i] } else if mine.contains(from) { t.order = keys[i - start] }; return t }
    let cells = Lattice.cells(n), place = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
    return (try step { s in watch([n], s); note(n, s); try write(flow: tracks(new, rows: rows), n)
      // With automatic positioning the order of the list decides, so the layers change places in it.
      if n.gridFlows { func key(_ c: Cell) -> (Int, Int) { rows ? (place[c.row] ?? c.row, c.column) : (c.row, place[c.column] ?? c.column) }; try relist(n, cells.sorted { key($0.cell) < key($1.cell) }.map(\.node), s) }
      try seatGrid(n, s); reflow(s).insist(n); try refit([n], s) }, now) }
}
