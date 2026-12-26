import AppKit
import FigCodec

/// The right panel with nothing selected: the color of the page and the file's own styles. The page's exports follow, see `ShareOut`. With the frame tool in hand it lists ready sizes instead.
final class PagePanel: NSStackView {
  private unowned let editor: Editor; private let page: Group, presets: Group, vars: Group; private var pen: Group?, styles: Group?, shown = "", seen: [Int] = [], asked: ObjectIdentifier?; private(set) var board: StyleBoard?, plus: Button?; let guides: GuideList
  init(_ e: Editor) {
    editor = e; guides = GuideList(e); page = Group("Page", [e.hands.pageRow], accessory: e.modes.pageButton)
    presets = Group("Frame", [SizeList(e)])
    vars = Group("Variables", [], accessory: Button("", icon: "slider.horizontal.3", .ghost, help: "Open variables") { [weak e] in e?.modes.variables() })
    super.init(frame: .zero); orientation = .vertical; alignment = .leading; spacing = 0; for v in [guides, page, presets, vars] { put(v, arrangedSubviews.count) } }
  required init?(coder: NSCoder) { nil }
  private func put(_ v: NSView, _ at: Int) { insertArrangedSubview(v, at: at); v.widthAnchor.constraint(equalTo: widthAnchor).isActive = true }
  /// Called whenever nothing is selected.
  func show() {
    editor.hands.showPage(); pen?.removeFromSuperview(); pen = nil; let rows = editor.penRows(), sizes = editor.canvas.page != nil && editor.canvas.shape == "FRAME", drawing = sizes || !rows.isEmpty; presets.isHidden = !sizes
    if !rows.isEmpty { let g = Group("Stroke", rows); pen = g; put(g, 0) }
    page.isHidden = drawing; vars.isHidden = drawing; guides.fill(); if drawing { guides.isHidden = true }
    guard let g = editor.engine, let d = StyleDesk.of(editor) else { styles?.isHidden = true; return }
    if !d.ready, asked != ObjectIdentifier(g) { asked = ObjectIdentifier(g); if editor.complete { d.read { [weak self] in if let self, editor.engine === g { list(d) } } } else { asked = nil } }; list(d) }
  /// The section is there without any style too: that is where the first one is made.
  private func list(_ d: StyleDesk) {
    // Hundreds of styles are only gone through when they are others than before.
    let now = [ObjectIdentifier(d).hashValue, d.stamp]; if seen != now || styles == nil { seen = now; rows(d) }
    styles?.isHidden = !presets.isHidden || pen != nil; board?.open = d.alone ? d.open?.id : nil }
  private func rows(_ d: StyleDesk) {
    let l = StyleBoard.lines(d), state = l.map(\.mark).joined(separator: "\n")
    if state != shown || styles == nil { shown = state; let had = board.map { $0.window?.firstResponder === $0 } == true
      styles?.removeFromSuperview(); board = l.isEmpty ? nil : StyleBoard(l, editor, d); var add: Button!; add = Button("", icon: "plus", .ghost, help: "Create style") { [weak self] in if let self, let b = plus { MenuList.show(editor.newStyles(b), from: b.bounds, in: b) } }; plus = add
      let g = Group("Styles", board.map { [$0] } ?? [], accessory: add); styles = g; put(g, (arrangedSubviews.firstIndex(of: vars) ?? 2) + 1); if had { if let board { board.focus() } else { editor.window.makeFirstResponder(editor.canvas) } }; board?.name() } }
  /// Where the row of a style is, for the window that opens beside it.
  func place(_ id: GUID) -> (NSView, NSRect)? { guard let b = board, let r = b.rect(id) else { return nil }; return (b, r) }
}

/// The ready sizes in groups that open and close, as while the frame tool is chosen. What is open stays so until the app quits.
final class SizeList: NSStackView {
  private static var open: Set<String> = ["Phone"]
  init(_ e: Editor) {
    super.init(frame: .zero); orientation = .vertical; alignment = .leading; spacing = 0
    for (name, l) in Editor.sizes {
      let box = NSStackView(views: l.map { n, z in SizeRow(n, z) { [weak e] in e?.addScreen(n, z) } }); box.orientation = .vertical; box.alignment = .leading; box.spacing = 0; for r in box.arrangedSubviews { r.widthAnchor.constraint(equalTo: box.widthAnchor).isActive = true }
      weak var row: ListHead?; let head = ListHead(name, []) { [weak box] in guard let row, let box else { return }; row.folded.toggle(); box.isHidden = row.folded; if row.folded { Self.open.remove(name) } else { Self.open.insert(name) } }
      row = head; head.folded = !Self.open.contains(name); box.isHidden = head.folded; for v in [head, box] as [NSView] { addArrangedSubview(v); v.widthAnchor.constraint(equalTo: widthAnchor).isActive = true } } }
  required init?(coder: NSCoder) { nil }
}

/// A ready size: its name, and how wide and tall it is.
final class SizeRow: Control {
  private let name: String, detail: String, run: () -> Void
  init(_ n: String, _ z: CGSize, _ f: @escaping () -> Void) { name = n; detail = "\(Int(z.width)) × \(Int(z.height))"; run = f; super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel("\(n), \(detail)"); setAccessibilityHelp("Add a frame of this size") }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 32) }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) {
    if hovering || pressed || focused { let p = NSBezierPath(roundedRect: NSRect(x: 0, y: 4, width: bounds.width, height: 24), xRadius: UI.radius, yRadius: UI.radius); (pressed ? UI.raisedDown : UI.field).setFill(); p.fill(); if focused { UI.brand.setStroke(); p.stroke() } }
    let inset: CGFloat = hovering || pressed || focused ? 8 : 0; write(name, UI.font(), UI.ink, in: NSRect(x: inset, y: 0, width: bounds.width - 76 - inset, height: bounds.height)); write(detail, UI.font(11), UI.dim, in: NSRect(x: bounds.width - 100 - inset, y: 0, width: 100, height: bounds.height), .right) }
  override func mouseDown(with e: NSEvent) { if press(in: bounds, { pressed = $0 }) { run() } }
  override func keyDown(with e: NSEvent) { if [36, 49].contains(e.keyCode) { run() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { run(); return true }
}
