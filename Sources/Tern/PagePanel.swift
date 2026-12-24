import AppKit
import FigCodec

/// The right panel with nothing selected: the color of the page, the file's own styles and the page's exports. With the frame tool in hand it lists ready sizes instead.
final class PagePanel: NSStackView {
  private unowned let editor: Editor; private let page: Group, presets: Group, vars: Group, out: Group; private var styles: Group?, board: StyleBoard?, shown = "", asked: ObjectIdentifier?
  init(_ e: Editor) {
    editor = e; page = Group("Page", [e.hands.pageRow], accessory: e.modes.pageButton)
    presets = Group("Frame", Editor.sizes.map { n, _, z in SizeRow(n, z) { [weak e] in e?.addScreen(n, z) } }); presets.spacing = 0
    vars = Group("Variables", [], accessory: Button("", icon: "slider.horizontal.3", .ghost, help: "Open variables") { [weak e] in e?.modes.variables() })
    out = Group("Export", [], accessory: Button("", icon: "plus", .ghost, help: "Export every layer on this page that has export settings") { [weak e] in e?.helpers.exportPage() })
    super.init(frame: .zero); orientation = .vertical; alignment = .leading; spacing = 0; for v in [page, presets, vars, out] { put(v, arrangedSubviews.count) } }
  required init?(coder: NSCoder) { nil }
  private func put(_ v: NSView, _ at: Int) { insertArrangedSubview(v, at: at); v.widthAnchor.constraint(equalTo: widthAnchor).isActive = true }
  /// Called whenever nothing is selected.
  func show() {
    editor.hands.showPage(); let drawing = editor.canvas.page != nil && editor.canvas.shape == "FRAME"; presets.isHidden = !drawing; page.isHidden = drawing; out.isHidden = drawing; vars.isHidden = drawing
    guard let g = editor.engine, let d = StyleDesk.of(editor) else { styles?.isHidden = true; return }
    if !d.ready, asked != ObjectIdentifier(g) { asked = ObjectIdentifier(g); if editor.complete { d.read { [weak self] in if let self, editor.engine === g { list(d) } } } else { asked = nil } }; list(d); styles?.isHidden = drawing || styles?.isHidden == true }
  private func list(_ d: StyleDesk) {
    let kinds: [(StyleKind, String)] = [(.text, "Text styles"), (.fill, "Color styles"), (.effect, "Effect styles")]; var l: [StyleBoard.Line] = []
    for (k, t) in kinds { let own = (d.lists[k] ?? []).filter(\.isOwn); if own.isEmpty { continue }; l.append(.head(t)); var folder = ""; for s in own { if s.folder != folder { folder = s.folder; if !folder.isEmpty { l.append(.folder(folder)) } }; l.append(.style(s)) } }
    let state = l.map(\.mark).joined(separator: "\n"); if state == shown, styles != nil { styles!.isHidden = l.isEmpty; board?.open = d.alone ? d.open?.id : nil; return }; shown = state
    styles?.removeFromSuperview(); styles = nil; board = nil; guard !l.isEmpty else { return }
    let b = StyleBoard(l, editor), g = Group("Styles", [b]); board = b; styles = g; put(g, 3); g.isHidden = !presets.isHidden; b.open = d.alone ? d.open?.id : nil }
  /// Where the row of a style is, for the window that opens beside it.
  func place(_ id: GUID) -> (NSView, NSRect)? { guard let b = board, let r = b.rect(id) else { return nil }; return (b, r) }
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
    let inset: CGFloat = hovering || pressed || focused ? 8 : 0; write(name, UI.font(), UI.ink, in: NSRect(x: inset, y: 0, width: 110, height: bounds.height)); write(detail, UI.font(11), UI.dim, in: NSRect(x: bounds.width - 100 - inset, y: 0, width: 100, height: bounds.height), .right) }
  override func mouseDown(with e: NSEvent) { if press(in: bounds, { pressed = $0 }) { run() } }
  override func keyDown(with e: NSEvent) { if [36, 49].contains(e.keyCode) { run() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { run(); return true }
}

/// The file's own styles in one drawing, so a file with hundreds of them is as quick as one with five. A click opens a style's settings, a right click what else can be done.
final class StyleBoard: Control {
  enum Line { case head(String), folder(String), style(SharedStyle)
    var tall: CGFloat { switch self { case .head: return 28; default: return 28 } }
    var mark: String { switch self { case .head(let t): return "h " + t; case .folder(let t): return "f " + t; case .style(let s): return "s \(s.id) \(s.name) \(StyleLook.words(s)) \(s.note)" } } }
  private let lines: [Line]; private weak var editor: Editor?; private var tops: [CGFloat] = [0]
  private var hot: Int? { didSet { if hot != oldValue { needsDisplay = true } } }
  var open: GUID? { didSet { if open != oldValue { needsDisplay = true } } }
  init(_ l: [Line], _ e: Editor) { lines = l; editor = e; for x in l { tops.append(tops.last! + x.tall) }; super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.list); setAccessibilityLabel("Styles") }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: tops.last!) }
  override var acceptsFirstResponder: Bool { takesFocus }
  private func row(_ i: Int) -> NSRect { NSRect(x: -8, y: tops[i], width: bounds.width + 16, height: tops[i + 1] - tops[i]) }
  func rect(_ id: GUID) -> NSRect? { lines.firstIndex { if case .style(let s) = $0 { return s.id == id }; return false }.map(row) }
  private func style(_ i: Int?) -> SharedStyle? { if let i, lines.indices.contains(i), case .style(let s) = lines[i] { return s }; return nil }
  private func at(_ e: NSEvent) -> Int? { let y = convert(e.locationInWindow, from: nil).y; return lines.indices.first { y >= tops[$0] && y < tops[$0 + 1] } }
  override func draw(_ r: NSRect) {
    for (i, l) in lines.enumerated() where tops[i + 1] > r.minY && tops[i] < r.maxY { let y = tops[i], h = tops[i + 1] - y
      switch l {
      case .head(let t): write(t, UI.font(11), UI.dim, in: NSRect(x: 0, y: y, width: bounds.width, height: h))
      case .folder(let t): write(t, UI.font(11, .semibold), UI.ink, in: NSRect(x: 0, y: y, width: bounds.width, height: h))
      case .style(let s): let lit = i == hot || s.id == open
        if lit { let p = NSBezierPath(roundedRect: NSRect(x: -8, y: y + 2, width: bounds.width + 16, height: h - 4), xRadius: UI.radius, yRadius: UI.radius); (s.id == open ? UI.tint : UI.field).setFill(); p.fill(); if focused, i == hot { UI.brand.setStroke(); p.stroke() } }
        StyleLook.sample(s, NSRect(x: 0, y: y + (h - 16) / 2, width: 16, height: 16)); let f = UI.font(), w = min(width(s.title, f), bounds.width - 24 - (lit ? 20 : 0)); write(s.title, f, UI.ink, in: NSRect(x: 24, y: y, width: w + 1, height: h))
        if s.kind == .text, bounds.width - 24 - w > 60 { let z = s.text, n = Field.text(Double(z.size)) + (z.line.units == 1 ? "/" + Field.text(Double(z.line.value)) : ""); write("· " + n, UI.font(11), UI.dim, in: NSRect(x: 24 + w + 5, y: y, width: bounds.width - 24 - w - 5 - (lit ? 20 : 0), height: h)) }
        if lit { symbol("slider.horizontal.3", 12, UI.ink)?.paint(in: NSRect(x: bounds.width - 18, y: y, width: 24, height: h)) } } } }
  override var clipsToBounds: Bool { get { false } set {} }
  override func mouseMoved(with e: NSEvent) { guard !isCovered else { hot = nil; return }; let i = at(e); hot = style(i) == nil ? nil : i; let t = style(hot).map { $0.note.isEmpty ? StyleLook.words($0) : $0.note }; if t != toolTip { toolTip = t; Tooltip.hide(); if let h = hot, let t { Tooltip.schedule(t, for: row(h), in: self) } } }
  override func mouseEntered(with e: NSEvent) { mouseMoved(with: e) }
  override func mouseExited(with e: NSEvent) { hot = nil; toolTip = nil; super.mouseExited(with: e) }
  override func mouseDown(with e: NSEvent) { guard let i = at(e), let s = style(i) else { return }; if press(in: row(i), { _ in }) { edit(s) } }
  override func rightMouseDown(with e: NSEvent) { guard let s = style(at(e)), let l = editor?.entries(s, self, NSRect(origin: convert(e.locationInWindow, from: nil), size: NSSize(width: 1, height: 1))) else { return }; Tooltip.hide(); ContextMenu.show(l, at: e, in: self) }
  private func edit(_ s: SharedStyle) { Tooltip.hide(); if open == s.id { SideWindow.current?.close() } else { editor?.edit(style: s, s.kind == .text ? .text : s.kind == .effect ? .effect : .fill) } }
  override func keyDown(with e: NSEvent) {
    func step(_ d: Int) { var i = (hot ?? (d > 0 ? -1 : lines.count)) + d; while lines.indices.contains(i), style(i) == nil { i += d }; if lines.indices.contains(i) { hot = i; scrollToVisible(row(i)) } }
    switch e.keyCode { case 125: step(1); case 126: step(-1); case 36, 49, 76: if let s = style(hot) { edit(s) }; default: super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { guard let s = style(hot) else { return false }; edit(s); return true }
  override func accessibilityChildren() -> [Any]? { kept(lines.indices.compactMap { i in style(i).map { s in Part(self, .button, s.name + ", " + StyleLook.words(s), { [weak self] in self?.row(i) ?? .zero }) { [weak self] in self?.edit(s) } } }) }
}
