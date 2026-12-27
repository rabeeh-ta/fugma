import AppKit
import FigCodec

/// Shows how many columns and rows a grid has. Pressing it opens the grid picker.
final class GridBox: Control {
  let columns: Int?, rows: Int?, auto: Bool; var open: () -> Void = {}
  /// nil where the selected grids differ.
  init(columns: Int?, rows: Int?, auto: Bool) {
    self.columns = columns; self.rows = rows; self.auto = auto; super.init(frame: .zero); toolTip = "Number of columns and rows"
    setAccessibilityElement(true); setAccessibilityRole(.popUpButton); setAccessibilityLabel("Grid size"); setAccessibilityValue(text) }
  required init?(coder: NSCoder) { nil }
  private var text: String { "\(columns.map(String.init) ?? "Mixed") × \(auto ? "Auto" : rows.map(String.init) ?? "Mixed")" }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: UI.height * 2 + 8) }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) {
    box(pressed ? UI.fieldDown : UI.field, hovering || pressed ? UI.line : nil, focus: focused)
    // The grid itself, as far as there is room, and its size in words.
    let c = min(columns ?? 2, 8), l = min(rows ?? 2, 4), area = NSRect(x: 8, y: 7, width: bounds.width - 16, height: bounds.height - 31), gap: CGFloat = 2, w = min((area.width - gap * CGFloat(c - 1)) / CGFloat(c), 18), h = (area.height - gap * CGFloat(l - 1)) / CGFloat(l), from = area.midX - (w * CGFloat(c) + gap * CGFloat(c - 1)) / 2
    UI.faint.setFill(); for y in 0..<l { for x in 0..<c { NSBezierPath(roundedRect: NSRect(x: from + CGFloat(x) * (w + gap), y: area.minY + CGFloat(y) * (h + gap), width: w, height: h), xRadius: 1.5, yRadius: 1.5).fill() } }
    write(text, UI.font(11), UI.ink, in: NSRect(x: 4, y: bounds.height - 21, width: bounds.width - 8, height: 16), .center) }
  override func mouseDown(with e: NSEvent) { guard isEnabled else { return }; settle(); if press(in: bounds, { pressed = $0 }) { open() } }
  override func keyDown(with e: NSEvent) { switch e.keyCode { case 36, 49, 76: open(); case 53: if let c = Field.returnFocus { window?.makeFirstResponder(c) }; default: super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { guard isEnabled else { return false }; open(); return true }
}

/// Cells to choose a number of columns and rows from. The pointer or the arrow keys say how far, a press or Return takes it.
final class GridCells: Control {
  static let across = 10, down = 8, step: CGFloat = 20, edge: CGFloat = 4      // room for the focus ring
  var columns: Int { didSet { needsDisplay = true } }
  var rows: Int { didSet { needsDisplay = true } }
  var pick: (Int, Int) -> Void = { _, _ in }
  private var at: (columns: Int, rows: Int)? { didSet { needsDisplay = true; if at?.columns != oldValue?.columns || at?.rows != oldValue?.rows { told(at) } } }
  /// Says which size is under the pointer, nil when it is gone.
  var told: ((columns: Int, rows: Int)?) -> Void = { _ in }
  init(_ c: Int, _ r: Int) { columns = c; rows = r; super.init(frame: .zero); toolTip = nil; setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Columns and rows") }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: CGFloat(Self.across) * Self.step - 4 + Self.edge * 2, height: CGFloat(Self.down) * Self.step - 4 + Self.edge * 2) }
  override var acceptsFirstResponder: Bool { isEnabled }
  private func cell(_ e: NSEvent) -> (Int, Int)? { let p = convert(e.locationInWindow, from: nil); guard bounds.insetBy(dx: -4, dy: -4).contains(p) else { return nil }; return (min(max(Int((p.x - Self.edge) / Self.step), 0), Self.across - 1) + 1, min(max(Int((p.y - Self.edge) / Self.step), 0), Self.down - 1) + 1) }
  override func draw(_ r: NSRect) {
    let c = at?.columns ?? columns, l = at?.rows ?? rows
    for y in 0..<Self.down { for x in 0..<Self.across { let on = x < c && y < l, q = NSRect(x: Self.edge + CGFloat(x) * Self.step, y: Self.edge + CGFloat(y) * Self.step, width: Self.step - 4, height: Self.step - 4), o = NSBezierPath(roundedRect: q.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
      (on ? (pressed ? UI.tintDown : UI.tint) : UI.field).setFill(); o.fill(); if on { UI.accent.withAlphaComponent(0.6).setStroke(); o.stroke() } else if Enhanced.on { UI.line.setStroke(); o.stroke() } } }
    if focused { ring(6) } }
  override func mouseMoved(with e: NSEvent) { at = cell(e) }
  override func mouseExited(with e: NSEvent) { at = nil; super.mouseExited(with: e) }
  override func mouseDown(with e: NSEvent) { guard isEnabled else { return }; settle(); window?.makeFirstResponder(self); at = cell(e); pressed = true }
  override func mouseDragged(with e: NSEvent) { if pressed { at = cell(e) } }
  override func mouseUp(with e: NSEvent) { guard pressed else { return }; pressed = false; if let k = at { take(k.columns, k.rows) } }
  private func take(_ c: Int, _ r: Int) { at = nil; columns = c; rows = r; pick(c, r) }
  override func keyDown(with e: NSEvent) {
    let now = at ?? (min(columns, Self.across), min(rows, Self.down))
    switch e.keyCode {
    case 123: at = (max(now.columns - 1, 1), now.rows); case 124: at = (min(now.columns + 1, Self.across), now.rows); case 126: at = (now.columns, max(now.rows - 1, 1)); case 125: at = (now.columns, min(now.rows + 1, Self.down))
    case 36, 49, 76: if let k = at { take(k.columns, k.rows) }
    default: super.keyDown(with: e) } }
  override func accessibilityChildren() -> [Any]? { kept((0..<Self.down).flatMap { y in (0..<Self.across).map { x in part(x, y) } }) }
  private func part(_ x: Int, _ y: Int) -> Part {
    let on = x + 1 == columns && y + 1 == rows
    return Part(self, .button, "\(x + 1) by \(y + 1)", value: on ? 1 : 0, on: isEnabled, { NSRect(x: Self.edge + CGFloat(x) * Self.step, y: Self.edge + CGFloat(y) * Self.step, width: 16, height: 16) }) { [weak self] in self?.take(x + 1, y + 1) } }
}

/// The window behind that button: cells to choose from, and a field for each number.
enum GridPicker {
  static func show(_ l: [Node], _ e: Editor, from b: NSView) {
    guard let n = l.first else { return }; let cells = GridCells(n.gridColumns.count, n.gridRows.count), said = label("", 11)
    func shared<T: Equatable>(_ f: (Node) -> T) -> T? { let v = f(n); return l.allSatisfy { f($0) == v } ? v : nil }
    let across = Field(icon: "rectangle.split.3x1", range: 1...50, help: "Number of columns"), down = Field(icon: "rectangle.split.1x2", range: 1...200, help: "Number of rows")
    func fresh() { cells.columns = n.gridColumns.count; cells.rows = n.gridRows.count; said.stringValue = "\(cells.columns) × \(cells.rows)"
      if let v = shared({ $0.gridColumns.count }) { across.value = String(v) } else { across.isMixed = true }
      if shared(\.gridAutoRows) == true { down.value = "Auto" } else if let v = shared({ $0.gridAutoRows ? -1 : $0.gridRows.count }) { down.value = String(v) } else { down.isMixed = true } }
    func go(_ c: FlowChange...) { e.act { g in (try g.scene.change(l.map { ($0, c.map { .flow($0) }) }), nil) }; fresh() }
    across.commit = { t in if let v = Double(t) { go(.columns(Int(v.rounded()))) } }; across.scrubbed = { v in go(.columns(Int(v.rounded()))) }
    down.commit = { t in if let v = Double(t) { go(.rows(Int(v.rounded()))) } }; down.scrubbed = { v in go(.rows(Int(v.rounded()))) }
    // Two columns more in each, whatever they have.
    across.each = { f in e.act { g in (try g.scene.change(l.map { n in (n, [.flow(.columns(Int(f(Double(n.gridColumns.count)).rounded())))]) }), nil) }; fresh() }; down.each = { f in e.act { g in (try g.scene.change(l.map { n in (n, [.flow(.rows(Int(f(Double(n.gridRows.count)).rounded())))]) }), nil) }; fresh() }
    down.special = { t in guard ["auto", "a"].contains(t.trimmingCharacters(in: .whitespaces).lowercased()) else { return false }; if shared(\.gridAutoRows) != true { go(.autoRows(true)) }; return true }
    down.options = { let on = shared(\.gridAutoRows) == true, now = n.gridRows.count; return [MenuEntry("Auto", checked: on) { if !on { go(.autoRows(true)) } }, MenuEntry(String(now), checked: shared(\.gridAutoRows) == false) { if on { go(.rows(now)) } }] }
    cells.pick = { c, r in go(.columns(c), .rows(r)) }; cells.told = { k in said.stringValue = k.map { "\($0.columns) × \($0.rows)" } ?? "\(cells.columns) × \(cells.rows)" }; fresh()
    said.alignment = .center; let v = NSStackView(views: [cells, said, Captioned("Columns", "Rows", row: Group.pair(across, down))]); v.orientation = .vertical; v.alignment = .leading; v.spacing = 8; v.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 12, right: 12)
    for k in v.arrangedSubviews { k.widthAnchor.constraint(equalTo: v.widthAnchor, constant: -24).isActive = true }; v.translatesAutoresizingMaskIntoConstraints = true; v.frame = NSRect(origin: .zero, size: NSSize(width: cells.intrinsicContentSize.width + 24, height: v.fittingSize.height))
    v.setAccessibilityRole(.group); v.setAccessibilityLabel("Grid size"); Popup.show(v, from: b.bounds, in: b, focus: cells) }
}
