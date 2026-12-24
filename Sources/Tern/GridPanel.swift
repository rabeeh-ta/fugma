import AppKit
import FigCodec

/// Rows and columns in the auto layout panel, and the cell a layer stands in.
extension FlowPanel {
  static func ways(_ at: Int) -> Segmented { Segmented([.init(icon: "arrow.right", help: "Side by side"), .init(icon: "arrow.down", help: "One below the other"), .init(icon: "arrow.turn.down.left", help: "Side by side, onto new lines"), .init(icon: "square.grid.2x2", help: "Grid")], index: at, help: "Direction") }
  /// The row or column whose size is in view.
  private static var track = (row: false, at: 0)
  func stacking() -> Toggle { let t = Toggle("First on top", isOn: node.p.flow?.reversed == true, help: "Where layers overlap, the first covers the next"); t.changed = { [weak self] in self?.set(.reversed($0)) }; return t }
  func borders() -> Toggle { let t = Toggle("Count border", isOn: node.p.flow?.borders == true, help: "Borders take room, so layers start inside them"); t.changed = { [weak self] in self?.set(.borders($0)) }; return t }

  func gridRows() -> [NSView] {
    let way = Self.ways(3), rows = node.gridRows, columns = node.gridColumns, gap = node.gridGaps
    way.pick = { [weak self] i in guard let self, i != 3 else { return }; if i == 2 { set(.direction(1), .wrap(true)) } else { set(.direction(i + 1)) } }
    func count(_ icon: String, _ help: String, _ v: Int, _ c: @escaping (Int) -> FlowChange) -> Field { let f = Field(icon: icon, range: 1...200, help: help); f.value = String(v); f.commit = { [weak self] in if let v = Double($0) { self?.set(c(Int(v))) } }; f.scrubbed = { [weak self] in self?.set(c(Int($0))) }; return f }
    var out: [NSView] = [way, Group.pair(count("rectangle.split.3x1", "Columns", columns.count) { .columns($0) }, count("rectangle.split.1x2", "Rows", rows.count) { .rows($0) }),
      Group.pair(number("arrow.left.and.right", "Gap between columns", gap.column, Bound.columnGap) { .gridGap(row: nil, column: $0) }, number("arrow.up.and.down", "Gap between rows", gap.row, Bound.rowGap) { .gridGap(row: $0, column: nil) })]
    // One row or column at a time: which, how it gets its size, and how much.
    var now = Self.track; if !(now.row ? rows : columns).indices.contains(now.at) { now = (false, 0) }; let t = (now.row ? rows : columns)[now.at]
    let which = Dropdown(help: "Row or column to set the size of"); which.items = columns.indices.map { "Column \($0 + 1)" } + rows.indices.map { "Row \($0 + 1)" }; which.index = now.at + (now.row ? columns.count : 0)
    which.pick = { [weak self] i in guard let self else { return }; Self.track = i < columns.count ? (false, i) : (true, i - columns.count); editor.fill(node) }
    let kinds: [Lattice.Kind] = [.flex, .hug, .fixed], how = Dropdown(help: "How it gets its size"); how.items = ["Share", "Fit", "Fixed"]; how.index = kinds.firstIndex(of: t.kind) ?? 0
    // Going over to a set size keeps the size it has now.
    how.pick = { [weak self] i in guard let self else { return }; let l = Solver.lines(node), r = now.row ? l.rows : l.columns, size = r.indices.contains(now.at) ? (r[now.at].upperBound - r[now.at].lowerBound).rounded() : 100; set(.track(row: now.row, now.at, kinds[i], kinds[i] == .fixed ? size : 1)) }
    let much = number(t.kind == .fixed ? "ruler" : "chart.pie", t.kind == .fixed ? "Size of it" : "Shares of the free space", t.value) { .track(row: now.row, now.at, t.kind, $0) }; if t.kind == .hug { much.value = ""; much.placeholder = "Auto"; much.isEnabled = false }
    out += [which, Group.pair(how, much)] + pads() + [Group.pair(stacking(), borders())]; return out }

  /// How many rows and columns a layer takes and where in them it sits.
  func cell() -> Group {
    let z = node.spans, at = node.cellSides
    func span(_ icon: String, _ help: String, _ v: Int, _ c: @escaping (Int) -> FlowChange) -> Field { let f = Field(icon: icon, range: 1...50, help: help); f.value = String(v); f.commit = { [weak self] in if let v = Double($0) { self?.set(c(Int(v))) } }; f.scrubbed = { [weak self] in self?.set(c(Int($0))) }; return f }
    let x = Segmented([.init(icon: "align.horizontal.left", help: "Left"), .init(icon: "align.horizontal.center", help: "Centre"), .init(icon: "align.horizontal.right", help: "Right")], index: at.across, help: "Position across its cell")
    let y = Segmented([.init(icon: "align.vertical.top", help: "Top"), .init(icon: "align.vertical.center", help: "Middle"), .init(icon: "align.vertical.bottom", help: "Bottom")], index: at.down, help: "Position down its cell")
    x.pick = { [weak self] in self?.set(.cellSide(across: $0, down: nil)) }; y.pick = { [weak self] in self?.set(.cellSide(across: nil, down: $0)) }
    return Group("Cell", [Group.pair(span("rectangle.split.3x1", "Columns it takes", z.columns) { .span(rows: nil, columns: $0) }, span("rectangle.split.1x2", "Rows it takes", z.rows) { .span(rows: $0, columns: nil) }), Group.pair(x, y)]) }
}
