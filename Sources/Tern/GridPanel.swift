import AppKit
import FigCodec

/// Rows and columns in the auto layout panel, and the cell a layer stands in.
extension FlowPanel {
  /// How many columns and rows, the gaps between them, the room around them. With one grid also its columns and rows one by one.
  func gridRows() -> [NSView] {
    func shared<T: Equatable>(_ f: (Node) -> T) -> T? { let v = f(node); return nodes.allSatisfy { f($0) == v } ? v : nil }
    let size = GridBox(columns: shared { $0.gridColumns.count }, rows: shared { $0.gridRows.count }, auto: shared(\.gridAutoRows) == true), l = nodes, e = editor; size.open = { [weak size] in if let b = size { GridPicker.show(l, e, from: b) } }
    let across = number("arrow.left.and.right", "Gap between columns", node.gridGaps.column, Bound.columnGap) { .gridGap(row: nil, column: $0) }, down = number("arrow.up.and.down", "Gap between rows", node.gridGaps.row, Bound.rowGap) { .gridGap(row: $0, column: nil) }
    if shared({ $0.gridGaps.column }) == nil { across.value = ""; across.isMixed = true }; if shared({ $0.gridGaps.row }) == nil { down.value = ""; down.isMixed = true }
    across.each = editor.sums(.columnGap, nodes); down.each = editor.sums(.rowGap, nodes)
    let gaps = NSStackView(views: [across, down]); gaps.orientation = .vertical; gaps.spacing = 8; gaps.alignment = .leading; for v in gaps.arrangedSubviews { v.widthAnchor.constraint(equalTo: gaps.widthAnchor).isActive = true }
    let flowing = shared(\.gridFlows) == true, own = Button("", icon: "tern.grid.flow", .ghost, help: "Toggle automatic positioning") { [weak self] in self?.set(.flowing(!flowing)) }; own.chosen = flowing; own.setAccessibilityRole(.checkBox); own.setAccessibilityValue(flowing ? 1 : 0)
    let ends = NSStackView(views: [extras(), own]); ends.orientation = .vertical; ends.spacing = 8; ends.alignment = .centerX; for b in ends.arrangedSubviews { b.widthAnchor.constraint(equalToConstant: 24).isActive = true; b.heightAnchor.constraint(equalToConstant: UI.height).isActive = true }
    let top = Group.pair(size, gaps); top.alignment = .top; size.heightAnchor.constraint(equalToConstant: UI.height * 2 + 8).isActive = true; let row = Group.row(top, ends); row.alignment = .top
    return [Captioned("Grid", "Gap", row: row)] + (nodes.count == 1 ? pads() + [TrackList(node, false, editor), TrackList(node, true, editor)] : []) }

  /// How many rows and columns a layer takes and where in them it sits.
  func cell() -> Group {
    let z = node.spans, at = node.cellSides
    func span(_ icon: String, _ help: String, _ v: Int, _ c: @escaping (Int) -> FlowChange) -> Field { let f = Field(icon: icon, range: 1...50, help: help); f.value = String(v); f.commit = { [weak self] in if let v = Double($0) { self?.set(c(Int(v))) } }; f.scrubbed = { [weak self] in self?.set(c(Int($0))) }; return f }
    let x = Segmented([.init(icon: "align.horizontal.left", help: "Left"), .init(icon: "align.horizontal.center", help: "Center"), .init(icon: "align.horizontal.right", help: "Right")], index: at.across, help: "Position across its cell")
    let y = Segmented([.init(icon: "align.vertical.top", help: "Top"), .init(icon: "align.vertical.center", help: "Center"), .init(icon: "align.vertical.bottom", help: "Bottom")], index: at.down, help: "Position down its cell")
    x.pick = { [weak self] in self?.set(.cellSide(across: $0, down: nil)) }; y.pick = { [weak self] in self?.set(.cellSide(across: nil, down: $0)) }
    return Group("Cell", [Captioned("Column span", "Row span", row: Group.pair(span("rectangle.split.3x1", "Columns it takes", z.columns) { .span(rows: nil, columns: $0) }, span("rectangle.split.1x2", "Rows it takes", z.rows) { .span(rows: $0, columns: nil) })), Captioned("Alignment", row: Group.pair(x, y))]) }
}

/// The columns or the rows of a grid, one under the other: its number, its size, and a button that deletes it with what is in it.
/// A press on the number picks one, with ⌘ more and with ⇧ all in between; a size then goes for all of them. Dragged by the number they change places.
final class TrackList: NSStackView {
  private let node: Node, rows: Bool; private unowned let editor: Editor; private var desk: TrackDesk { editor.tracks }; private var lines: [NSStackView] = []
  /// Lists longer than this are cut until someone asks for all of it.
  private static let some = 8; private static var whole = false
  private var held: (at: Int, from: NSPoint, was: Bool)?
  private var gap: Int? { didSet { if gap != oldValue { needsDisplay = true } } }
  init(_ n: Node, _ r: Bool, _ e: Editor) {
    node = n; rows = r; editor = e; super.init(frame: .zero); orientation = .vertical; alignment = .leading; spacing = 4; let word = r ? "row" : "column", l = TrackDesk.all(n, r)
    let head = Group.row(label(r ? "Rows" : "Columns", 11), Button("", icon: "plus", .ghost, help: "Add \(word)") { [weak self] in guard let self else { return }; desk.add(node, rows, TrackDesk.all(node, rows).count) }); addArrangedSubview(head)
    let shown = Self.whole || l.count <= Self.some + 1 ? l.count : Self.some
    for i in 0..<shown { let f = Field(numeric: false, help: "\(TrackDesk.title(r, i)) size"); f.value = TrackDesk.word(l[i]); f.commit = { [weak self] t in self?.desk.type(n, r, i, t); f.value = TrackDesk.word(TrackDesk.all(n, r)[safe: i] ?? l[i]) }; f.options = { [weak self] in self?.desk.ways(n, r, i) ?? [] }
      let name = label(String(i + 1), 11); name.alignment = .center; name.widthAnchor.constraint(equalToConstant: 16).isActive = true; let less = Button("", icon: "minus", .ghost, help: "Delete \(word)") { [weak self] in guard let self else { return }; desk.remove(node, rows, desk.along(node, rows, i)) }; less.isEnabled = l.count > 1
      let main = NSStackView(views: [name, f]); main.spacing = 8; let row = Group.row(main, less); row.setAccessibilityElement(true); row.setAccessibilityRole(.group); row.setAccessibilityLabel(TrackDesk.title(r, i)); row.setAccessibilityCustomActions([NSAccessibilityCustomAction(name: "Select") { [weak self] in guard let self else { return false }; desk.pick(node, rows, i); return true }])
      lines.append(row); addArrangedSubview(row) }
    if shown < l.count { addArrangedSubview(Button("Show all \(l.count) \(word)s", .ghost, size: .compact) { [weak self] in guard let self else { return }; Self.whole = true; editor.fill(node) }) }
    for v in arrangedSubviews where Group.ends(v) { v.widthAnchor.constraint(equalTo: widthAnchor).isActive = true }; desk.join(self) }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  private func line(at p: NSPoint) -> Int? { lines.firstIndex { p.y >= $0.frame.minY - 2 && p.y < $0.frame.maxY + 2 } }
  override func mouseDown(with e: NSEvent) {
    let p = convert(e.locationInWindow, from: nil); guard let i = line(at: p) else { super.mouseDown(with: e); return }; window?.makeFirstResponder(editor.canvas); let f = e.modifierFlags.intersection([.command, .shift]), was = f.isEmpty && desk.picked(node, rows).contains(i); if !was { desk.pick(node, rows, i, f) }; held = (i, p, was) }
  override func mouseDragged(with e: NSEvent) { guard let h = held else { return }; let p = convert(e.locationInWindow, from: nil); guard gap != nil || abs(p.y - h.from.y) > 3 else { return }; NSCursor.closedHand.set(); gap = lines.filter { $0.frame.midY < p.y }.count }
  override func mouseUp(with e: NSEvent) { defer { held = nil; gap = nil }; guard let h = held else { return }; NSCursor.arrow.set(); if let g = gap { desk.move(node, rows, desk.along(node, rows, h.at), to: g) } else if h.was { desk.pick(node, rows, h.at) } }
  override func rightMouseDown(with e: NSEvent) { let p = convert(e.locationInWindow, from: nil); guard let i = line(at: p) else { super.rightMouseDown(with: e); return }; if !desk.picked(node, rows).contains(i) { desk.pick(node, rows, i) }; ContextMenu.show(desk.menu(node, rows, i), at: e, in: self) }
  override func draw(_ r: NSRect) {
    for i in desk.picked(node, rows) where i < lines.count { UI.tint.setFill(); NSRect(x: -Group.left, y: lines[i].frame.minY - 2, width: bounds.width + Group.left + Group.right, height: lines[i].frame.height + 4).fill() }
    if let g = gap { let y = g < lines.count ? lines[g].frame.minY - 2 : (lines.last?.frame.maxY ?? 0) + 2; UI.brand.setFill(); NSRect(x: 0, y: y - 1, width: bounds.width, height: 2).fill() } }
}
private extension Array { subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil } }
