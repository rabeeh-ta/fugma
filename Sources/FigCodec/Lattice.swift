import Foundation
import CoreGraphics

/// Rows and columns. A frame has the tracks, a layer in it says in which ones it stands. What the file leaves out is nil.
/// Never changed once it is shared.
public final class Lattice {
  public enum Kind: Int { case flex, fixed, hug }
  /// How wide a column or how high a row is: a share of what is left, a set length, or as large as its layers.
  public struct Track: Equatable { public var id: GUID, order: String, kind = Kind.flex, value: CGFloat = 1 }
  struct Size { var kind = Kind.flex, value: CGFloat = 1 }
  var rowList: [(id: GUID, order: String)]?, columnList: [(id: GUID, order: String)]?, rowSizes: [GUID: Size]?, columnSizes: [GUID: Size]?, rowGap: CGFloat?, columnGap: CGFloat?, grows: Bool?
  /// Layers have no cells of their own: they stand in the order of the list.
  var flows: Bool?
  // As a layer in one. Sides: 0 by itself, 1 start, 2 middle, 3 end.
  var row: GUID?, column: GUID?, rowSpan: Int?, columnSpan: Int?, down: Int?, across: Int?
  init() {}
  private func with(_ f: (Lattice) -> Void) -> Lattice {
    let g = Lattice(); g.rowList = rowList; g.columnList = columnList; g.rowSizes = rowSizes; g.columnSizes = columnSizes; g.rowGap = rowGap; g.columnGap = columnGap; g.grows = grows; g.flows = flows
    g.row = row; g.column = column; g.rowSpan = rowSpan; g.columnSpan = columnSpan; g.down = down; g.across = across; f(g); return g }
  func copy() -> Lattice { with { _ in } }
  func over(_ o: Lattice?) -> Lattice {
    guard let o else { return self }
    return with { g in g.rowList = g.rowList ?? o.rowList; g.columnList = g.columnList ?? o.columnList; g.rowSizes = g.rowSizes ?? o.rowSizes; g.columnSizes = g.columnSizes ?? o.columnSizes; g.rowGap = g.rowGap ?? o.rowGap; g.columnGap = g.columnGap ?? o.columnGap; g.grows = g.grows ?? o.grows; g.flows = g.flows ?? o.flows
      g.row = g.row ?? o.row; g.column = g.column ?? o.column; g.rowSpan = g.rowSpan ?? o.rowSpan; g.columnSpan = g.columnSpan ?? o.columnSpan; g.down = g.down ?? o.down; g.across = g.across ?? o.across } }
  /// What a copy of a component takes over, and what is its own.
  var tracks: Lattice { with { $0.row = nil; $0.column = nil; $0.rowSpan = nil; $0.columnSpan = nil; $0.down = nil; $0.across = nil } }
  var seat: Lattice { let g = Lattice(); g.row = row; g.column = column; g.rowSpan = rowSpan; g.columnSpan = columnSpan; g.down = down; g.across = across; return g }
  func enlarged(_ k: CGFloat) -> Lattice { with { g in g.rowGap = g.rowGap.map { $0 * k }; g.columnGap = g.columnGap.map { $0 * k }
    func more(_ l: [GUID: Size]?) -> [GUID: Size]? { l?.mapValues { Size(kind: $0.kind, value: $0.kind == .fixed ? $0.value * k : $0.value) } }; g.rowSizes = more(g.rowSizes); g.columnSizes = more(g.columnSizes) } }
  private static func list(_ l: [(id: GUID, order: String)]?, _ z: [GUID: Size]?) -> [Track] {
    (l ?? []).sorted { $0.order.utf8.lexicographicallyPrecedes($1.order.utf8) }.map { t in let s = z?[t.id] ?? Size(); return Track(id: t.id, order: t.order, kind: s.kind, value: s.value) } }
  public var rows: [Track] { Self.list(rowList, rowSizes) }
  public var columns: [Track] { Self.list(columnList, columnSizes) }
}
extension Node {
  public var isGrid: Bool { p.stack == 3 }
  /// The direction that counts as the main one: 1 across, 2 down. A grid counts as across. nil without auto layout.
  var lane: Int? { p.stack == 1 || p.stack == 2 ? p.stack : p.stack == 3 ? 1 : nil }
  public var gridRows: [Lattice.Track] { p.flow?.grid?.rows ?? [] }
  public var gridColumns: [Lattice.Track] { p.flow?.grid?.columns ?? [] }
  /// Between rows, between columns.
  public var gridGaps: (row: CGFloat, column: CGFloat) { (p.flow?.grid?.rowGap ?? 0, p.flow?.grid?.columnGap ?? 0) }
  /// Rows come and go with the layers.
  public var gridAutoRows: Bool { p.flow?.grid?.grows == true }
  /// Layers stand in the order of the list, each in the next free cell.
  public var gridFlows: Bool { p.flow?.grid?.flows == true }
  /// How many rows and columns a layer takes.
  public var spans: (rows: Int, columns: Int) { (max(1, p.flow?.grid?.rowSpan ?? 1), max(1, p.flow?.grid?.columnSpan ?? 1)) }
  /// Where a layer sits in its cell: 0 start, 1 middle, 2 end.
  public var cellSides: (across: Int, down: Int) { (max(0, (p.flow?.grid?.across ?? 0) - 1), max(0, (p.flow?.grid?.down ?? 0) - 1)) }
}

/// Which cells a layer covers.
public struct Cell: Equatable { public var row: Int, column: Int, rows = 1, columns = 1 }
extension Lattice {
  /// The cells of the layers in a grid. Those that say none, or one that is gone, take the first free ones, row after row.
  public static func cells(_ n: Node) -> [(node: Node, cell: Cell, stated: Bool)] {
    let r = Dictionary(n.gridRows.enumerated().map { ($1.id, $0) }) { a, _ in a }, cols = n.gridColumns, c = Dictionary(cols.enumerated().map { ($1.id, $0) }) { a, _ in a }, wide = max(cols.count, 1)
    var taken = Set<Int>(), out: [(node: Node, cell: Cell, stated: Bool)] = []; func take(_ q: Cell) { for y in q.row..<(q.row + q.rows) { for x in q.column..<min(q.column + q.columns, wide) { taken.insert(y * wide + x) } } }
    for k in n.children where k.flows { let g = k.p.flow?.grid, s = k.spans; var q = Cell(row: 0, column: 0, rows: min(s.rows, 1000), columns: min(s.columns, wide)), told = false
      if let a = g?.row.flatMap({ r[$0] }), let b = g?.column.flatMap({ c[$0] }) { q.row = a; q.column = b; q.columns = min(q.columns, wide - b); told = true; take(q) }; out.append((k, q, told)) }
    var at = 0
    for i in out.indices where !out[i].stated { var q = out[i].cell
      while true { let y = at / wide, x = at % wide; if x + q.columns <= wide, !(y..<(y + q.rows)).contains(where: { y in (x..<(x + q.columns)).contains { taken.contains(y * wide + $0) } }) { q.row = y; q.column = x; break }; at += 1 }
      take(q); out[i].cell = q }
    return out }
}

extension Scene {
  /// Reads one field about rows and columns.
  func gridded(_ n: F, _ r: inout Reader, _ f: Flow) throws {
    guard n.rawValue >= F.gridRows.rawValue, n.rawValue <= F.gridChildHorizontalAlign.rawValue else { return }
    let g = f.grid ?? Lattice(); f.grid = g      // still ours alone while a record is being read
    func whole(_ type: String) throws -> Data { guard let t = doc.schema.index[type] else { throw FigError.badSchema(type) }; let s = r.pos; try doc.schema.skipOne(t, &r); return Data(bytes: r.base + s, count: r.pos - s) }
    func order() throws -> [(id: GUID, order: String)] { try items("GUIDPositionMapEntry", fields("GUIDPositionMap", whole("GUIDPositionMap"))["entries"]).compactMap { let e = try fields("GUIDPositionMapEntry", $0); guard let i = e["id"] else { return nil }; return (try read(i) { try $0.guid() }, try e["position"].map { try read($0) { try $0.string() } } ?? "") } }
    func sizes() throws -> [GUID: Lattice.Size] {
      var o: [GUID: Lattice.Size] = [:]
      for d in try items("GUIDGridTrackSizeMapEntry", fields("GUIDGridTrackSizeMap", whole("GUIDGridTrackSizeMap"))["entries"]) { let e = try fields("GUIDGridTrackSizeMapEntry", d); guard let i = e["id"], let z = e["trackSize"] else { continue }
        let t = try fields("GridTrackSize", z); guard let m = t["maxSizing"] ?? t["minSizing"] else { continue }; let q = try fields("GridTrackSizingFunction", m)
        o[try read(i) { try $0.guid() }] = Lattice.Size(kind: Lattice.Kind(rawValue: number(int: q["type"]) ?? 0) ?? .flex, value: number(q["value"]) ?? 1) }
      return o }
    switch n {
    case .gridRows: g.rowList = try order()
    case .gridColumns: g.columnList = try order()
    case .gridRowsSizing: g.rowSizes = try sizes()
    case .gridColumnsSizing: g.columnSizes = try sizes()
    case .gridRowGap: g.rowGap = try r.float()
    case .gridColumnGap: g.columnGap = try r.float()
    case .gridAutoTracks: g.grows = try r.varuint() == 1
    case .gridReflowEnabled: g.flows = try r.bool()
    case .gridRowAnchor: g.row = try r.guid()
    case .gridColumnAnchor: g.column = try r.guid()
    case .gridRowSpan: g.rowSpan = try r.varuint()
    case .gridColumnSpan: g.columnSpan = try r.varuint()
    case .gridChildVerticalAlign: g.down = try r.varuint()
    case .gridChildHorizontalAlign: g.across = try r.varuint()
    default: break } }

  // MARK: Writing
  static let gridFields = ["gridRows", "gridColumns", "gridRowsSizing", "gridColumnsSizing", "gridRowGap", "gridColumnGap", "gridAutoTracks", "gridReflowEnabled"]
  static let cellFields = ["gridRowAnchor", "gridColumnAnchor", "gridRowSpan", "gridColumnSpan", "gridChildVerticalAlign", "gridChildHorizontalAlign"]
  private func tracks(_ l: [Lattice.Track], rows: Bool) throws -> [String: Data?] {
    let order = try l.map { try rewrite("GUIDPositionMapEntry", Data([0]), ["id": encoded(guid: $0.id), "position": { var w = Writer(); w.string($0); return w.d }($0.order)]) }
    let sizes = try l.map { t -> Data in let z = try rewrite("GridTrackSizingFunction", Data([0]), ["type": encoded(t.kind.rawValue), "value": encoded(t.value)])
      return try rewrite("GUIDGridTrackSizeMapEntry", Data([0]), ["id": encoded(guid: t.id), "trackSize": rewrite("GridTrackSize", Data([0]), ["minSizing": z, "maxSizing": z])]) }
    return [rows ? "gridRows" : "gridColumns": try rewrite("GUIDPositionMap", Data([0]), ["entries": encoded(list: order)]), rows ? "gridRowsSizing" : "gridColumnsSizing": try rewrite("GUIDGridTrackSizeMap", Data([0]), ["entries": encoded(list: sizes)])] }
  /// The list with this many tracks. New ones go at the end and are like the last.
  private func counted(_ l: [Lattice.Track], _ n: Int, _ kind: Lattice.Kind) -> [Lattice.Track] {
    if n <= l.count { return Array(l.prefix(max(n, 1))) }; let keys = Self.spread(l.last?.order ?? "", nil, n - l.count)
    return l + keys.map { Lattice.Track(id: fresh(), order: $0, kind: l.last?.kind ?? kind, value: l.last?.value ?? 1) } }
  /// Changes to a grid itself.
  func setGrid(_ n: Node, _ c: FlowChange, _ s: Step) throws {
    note(n, s); let g = n.p.flow?.grid
    switch c {
    case .grid:
      let kids = n.children.filter(\.flows), old = n.p.stack ?? 0, gap = n.p.gap ?? 10, was = kids.map { CGRect(origin: .zero, size: $0.p.size!).applying($0.p.transform ?? .identity) }
      // As many columns as stand side by side now.
      var wide = 0; if old == 1, n.p.flow?.wrap != true { wide = kids.count } else if let top = was.first { wide = was.filter { $0.minY < top.maxY && $0.maxY > top.minY }.count }
      let columns = min(max(wide, 2), 12), rows = max(1, (kids.count + columns - 1) / columns), hug = old == 0 ? [false, false] : [n.hugs(0), n.hugs(1)]
      if old == 2 { for k in kids { let a = (k.p.flow?.grow ?? 0) > 0, b = k.p.flow?.alignSelf == 3; guard a != b else { continue }; note(k, s); try write(flow: ["stackChildPrimaryGrow": b ? encoded(1.0 as CGFloat) : nil as Data?, "stackChildAlignSelf": a ? enumeration("StackCounterAlign", "STRETCH") : nil as Data?], k) } }
      var ch: [String: Data?] = ["stackMode": enumeration("StackMode", "GRID"), "stackPrimarySizing": enumeration("StackSize", hug[0] ? "RESIZE_TO_FIT_WITH_IMPLICIT_SIZE" : "FIXED"), "stackCounterSizing": enumeration("StackSize", hug[1] ? "RESIZE_TO_FIT_WITH_IMPLICIT_SIZE" : "FIXED")]
      for k in ["stackWrap", "stackSpacing", "stackCounterSpacing", "stackCounterAlignContent", "stackPrimaryAlignItems", "stackCounterAlignItems"] { ch[k] = .some(nil) }
      if old == 0 { ch["stackLayoutVersion"] = encoded(1); ch["resizeToFit"] = .some(nil) }
      ch.merge(try tracks(counted([], columns, hug[0] ? .hug : .flex), rows: false)) { $1 }; ch.merge(try tracks(counted([], rows, .hug), rows: true)) { $1 }
      ch["gridColumnGap"] = encoded(gap); ch["gridRowGap"] = encoded(n.p.flow?.wrap == true ? n.rowGap : gap); try write(flow: ch, n)
    case .columns(let v): try write(flow: tracks(counted(n.gridColumns, min(max(v, 1), 50), .flex), rows: false), n)
    case .rows(let v): try write(flow: tracks(counted(n.gridRows, min(max(v, 1), 200), .hug), rows: true), n)
    case .track(let isRow, let i, let kind, let v):
      var l = isRow ? n.gridRows : n.gridColumns; guard l.indices.contains(i) else { throw Refusal(message: isRow ? "That row isn't there any more" : "That column isn't there any more") }
      l[i].kind = kind; l[i].value = max(v, kind == .fixed ? 0 : 0.01); try write(flow: tracks(l, rows: isRow), n)
    case .gridGap(let r, let c): var ch: [String: Data?] = [:]; if let r { ch["gridRowGap"] = encoded(max(r, 0)) }; if let c { ch["gridColumnGap"] = encoded(max(c, 0)) }; try write(flow: ch, n)
    case .span(let r, let c):
      guard let q = n.parent, q.isGrid else { throw Refusal(message: "Only layers in a grid can take several cells") }; note(q, s); let now = Lattice.cells(q).first { $0.node === n }?.cell ?? Cell(row: 0, column: 0)
      var ch: [String: Data?] = [:]; if let r { ch["gridRowSpan"] = r > 1 ? encoded(min(r, 200)) : nil as Data? }; if let c { let v = min(max(c, 1), q.gridColumns.count - now.column); ch["gridColumnSpan"] = v > 1 ? encoded(v) : nil as Data? }; try write(flow: ch, n)
    case .cellSide(let a, let d): var ch: [String: Data?] = [:]; let names = ["MIN", "CENTER", "MAX"]; if let a { ch["gridChildHorizontalAlign"] = enumeration("GridChildAlign", names[min(max(a, 0), 2)]) }; if let d { ch["gridChildVerticalAlign"] = enumeration("GridChildAlign", names[min(max(d, 0), 2)]) }; try write(flow: ch, n)
    default: _ = g } }
  /// Writes down in which cell each layer stands, adding rows for the ones that don't fit. The format wants it said for every layer.
  func seatGrid(_ n: Node, _ s: Step) throws {
    guard n.isGrid, !n.insideInstance, n.p.type != "INSTANCE", !n.gridColumns.isEmpty else { return }
    let all = Lattice.cells(n), need = all.map { $0.cell.row + $0.cell.rows }.max() ?? 0
    if need > n.gridRows.count { note(n, s); try write(flow: tracks(counted(n.gridRows, need, .hug), rows: true), n) }
    let r = n.gridRows, c = n.gridColumns
    for a in all where !a.stated { note(a.node, s); try write(flow: ["gridRowAnchor": encoded(guid: r[a.cell.row].id), "gridColumnAnchor": encoded(guid: c[a.cell.column].id)], a.node) } }
  /// Puts layers in cells one after another, from this one on. Whoever stands there takes the place that came free, or the next empty one.
  func place(_ l: [Node], in p: Node, from first: Int, _ s: Step) throws {
    let wide = max(p.gridColumns.count, 1), mine = Set(l.map(ObjectIdentifier.init)); let old = Lattice.cells(p), was = Dictionary(old.filter(\.stated).map { (ObjectIdentifier($0.node), $0.cell) }) { a, _ in a }
    let need = (first + l.count - 1) / wide + 1; if need > p.gridRows.count { note(p, s); try write(flow: tracks(counted(p.gridRows, need, .hug), rows: true), p) }; let r = p.gridRows, c = p.gridColumns
    func go(_ n: Node, _ q: Cell?) throws { note(n, s); try write(flow: ["gridRowAnchor": q.map { encoded(guid: r[$0.row].id) }, "gridColumnAnchor": q.map { encoded(guid: c[$0.column].id) }], n) }
    for (i, n) in l.enumerated() { let at = Cell(row: (first + i) / wide, column: (first + i) % wide)
      if let o = old.first(where: { $0.stated && !mine.contains(ObjectIdentifier($0.node)) && $0.cell.row == at.row && $0.cell.column == at.column }) { try go(o.node, l.count == 1 ? was[ObjectIdentifier(n)] : nil) }
      try go(n, at) } }
  /// Moves layers in a grid to the next cell. False when they are not all in one grid.
  public func nudge(_ nodes: [Node], _ dx: Int, _ dy: Int) throws -> Step {
    guard let n = nodes.first, nodes.count == 1, let p = n.parent, p.isGrid, let q = Lattice.cells(p).first(where: { $0.node === n })?.cell else { throw Refusal(message: "Move one layer at a time through a grid") }
    let x = q.column + dx, y = q.row + dy; guard p.gridColumns.indices.contains(x), y >= 0, y <= p.gridRows.count else { return Step() }
    return try step { s in watch([p], s); try place([n], in: p, from: y * p.gridColumns.count + x, s); try refit([p], s) } }
  /// The cell under a point, with a line at its side.
  func cell(in p: Node, at page: CGPoint) -> (index: Int, line: (CGPoint, CGPoint))? {
    let up = p.toPage; guard abs(up.a * up.d - up.b * up.c) > 1e-9 else { return nil }; let q = page.applying(up.inverted()), l = Solver.lines(p); guard !l.columns.isEmpty, !l.rows.isEmpty else { return nil }
    func near(_ l: [ClosedRange<CGFloat>], _ v: CGFloat) -> Int { l.indices.min { max(l[$0].lowerBound - v, v - l[$0].upperBound, 0) < max(l[$1].lowerBound - v, v - l[$1].upperBound, 0) } ?? 0 }
    let c = near(l.columns, q.x), below = q.y > l.rows.last!.upperBound + 4, y = below ? l.rows.count : near(l.rows, q.y), x = l.columns[c]
    if below { let v = l.rows.last!.upperBound + 2; return (y * l.columns.count + c, (CGPoint(x: x.lowerBound, y: v).applying(up), CGPoint(x: x.upperBound, y: v).applying(up))) }
    let h = l.rows[y]; return (y * l.columns.count + c, (CGPoint(x: x.lowerBound, y: h.lowerBound).applying(up), CGPoint(x: x.lowerBound, y: max(h.upperBound, h.lowerBound + 8)).applying(up))) }
}
