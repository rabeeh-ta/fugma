import AppKit
import FigCodec

/// What the left panel adds in Dev Mode: the way to the list of designs with a status, a sign on the pages that hold some, and those of the open page.
final class ReadyBoard {
  private unowned let editor: Editor; let row: ReadyRow, here = NSStackView(); private var head: ListHead!; private let box = QuickScroll(); private var tall: NSLayoutConstraint!
  /// All of the file, and the ones that are ready on the open page.
  private(set) var list: [Scene.Marked] = [], near: [Scene.Marked] = []; private weak var known: Engine?; private var at = -1, page = -1
  private(set) var view: ReadyView?
  init(_ e: Editor) {
    editor = e; weak var me: ReadyBoard?; row = ReadyRow { me?.turn() }
    head = ListHead("Ready for development", []) { [weak box] in guard let b = me, let box else { return }; b.head.folded.toggle(); box.isHidden = b.head.folded }
    here.orientation = .vertical; here.spacing = 0; for v in [head, box] as [NSView] { here.addArrangedSubview(v); v.widthAnchor.constraint(equalTo: here.widthAnchor).isActive = true }; tall = box.heightAnchor.constraint(equalToConstant: 40); tall.isActive = true
    let l = box.list; l.rowHeight = 32; l.plain = true; l.name = "Ready for development"
    l.make = { i in guard let b = me, b.near.indices.contains(i) else { return QuickRow() }; return QuickRow(title: b.near[i].name) }
    l.help = { i in guard let b = me, b.near.indices.contains(i) else { return nil }; let m = b.near[i]; return m.mark.note.isEmpty ? m.name.count > 24 ? m.name : nil : m.mark.note }
    l.act = { i in guard let b = me, b.near.indices.contains(i) else { return }; b.go(b.near[i]) }
    me = self; row.isHidden = true; here.isHidden = true }
  /// Puts them in the panel: the way in above the pages, the designs above the layers.
  func install(in file: NSStackView, pages: NSView, layers: NSView) {
    guard row.superview == nil, let a = file.arrangedSubviews.firstIndex(of: pages) else { return }; file.insertArrangedSubview(row, at: a); if let b = file.arrangedSubviews.firstIndex(of: layers) { file.insertArrangedSubview(here, at: b) }
    for v in [row, here] as [NSView] { v.widthAnchor.constraint(equalTo: file.widthAnchor).isActive = true }; editor.pages.again = { [weak self] in self?.close() } }

  /// Runs with every selection, change and page: it only looks again when there is something new.
  func follow(_ n: Node?) {
    if view != nil, n != nil || known !== editor.engine || page != editor.pageIndex || !editor.handover.inspecting { close() }
    if known !== editor.engine { known = nil; list = []; at = -1; page = -1 }; if page != editor.pageIndex { page = editor.pageIndex; nearby() }
    guard editor.handover.inspecting, editor.engine != nil else { update(); return }; update(); guard known == nil || at != editor.revision else { return }; let now = editor.revision
    editor.helpers.beside("ready") { g, pause in g.scene.marked(pause) } then: { [weak self] l in guard let self else { return }; known = editor.engine; at = now; guard l != list else { view?.fill(); return }; list = l; nearby(); update(); if list.isEmpty { close() } else { view?.fill() } } }
  private func nearby() { near = list.filter { $0.page == page && $0.mark.status == .ready }; box.list.set(near.map { _ in .item }); tall.constant = min(box.list.total, 32 * 4.5) + 8 }
  private func update() {
    let on = editor.handover.inspecting && editor.engine != nil; row.count = list.filter { $0.mark.status == .ready }.count; row.chosen = view != nil
    if row.isHidden != (!on || list.isEmpty) { row.isHidden = !on || list.isEmpty }; if here.isHidden != (!on || near.isEmpty) { here.isHidden = !on || near.isEmpty }
    editor.pages.marks = on ? Set(list.lazy.filter { $0.mark.status == .ready }.map(\.page)) : [] }

  func turn() { if view == nil { open() } else { close() } }
  func open() {
    guard editor.ready, editor.browser.showing == nil, !list.isEmpty, view == nil, let root = editor.root else { return }
    editor.texting?.finish(); editor.endTrial(); editor.modes.closeList(); Popup.current?.close(); if !editor.picked.isEmpty { editor.canvas.select([]); editor.fill(nil) }; page = editor.pageIndex
    let v = ReadyView(self, editor), c = editor.canvas; v.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(v); view = v
    NSLayoutConstraint.activate([v.leadingAnchor.constraint(equalTo: c.leadingAnchor), v.trailingAnchor.constraint(equalTo: c.trailingAnchor), v.topAnchor.constraint(equalTo: c.topAnchor), v.bottomAnchor.constraint(equalTo: c.bottomAnchor)])
    root.layoutSubtreeIfNeeded(); v.fill(); update(); editor.window.makeFirstResponder(v) }
  func close() {
    guard let v = view else { return }; view = nil; Popup.current?.close(); let had = (editor.window.firstResponder as? NSView)?.isDescendant(of: v) == true || editor.window.firstResponder === v; v.stop(); v.removeFromSuperview(); update()
    if had, editor.canvas.window != nil { editor.window.makeFirstResponder(editor.canvas) } }
  /// Shows a design on its page.
  func go(_ m: Scene.Marked) { guard let g = editor.engine else { return }; let way = g.sync { g.scene.way(to: m.index) }; close(); editor.browser.go(along: way, page: m.page) }
  /// Its status opens as it does on the canvas. The design may be on another page, so it is read by itself.
  func status(_ m: Scene.Marked, _ from: NSView) { guard let g = editor.engine, let n = g.sync({ try? g.scene.layer(m.index) }) else { return }; StatusCard.open(n, m.mark, m.canMark, from, editor) }
}

/// "Ready for dev" above the pages, with how many there are.
final class ReadyRow: Control {
  private let run: () -> Void; var count = 0 { didSet { if count != oldValue { needsDisplay = true; say() } } }
  var chosen = false { didSet { if chosen != oldValue { needsDisplay = true; say() } } }
  init(_ f: @escaping () -> Void) { run = f; super.init(frame: .zero); toolTip = "Designs with a status, on all pages"; setAccessibilityElement(true); setAccessibilityRole(.button); say() }
  required init?(coder: NSCoder) { nil }
  private func say() { setAccessibilityLabel("Ready for dev" + (count > 0 ? ", \(count)" : "")); setAccessibilityValue(chosen ? "Open" : nil) }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 40) }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) {
    let q = NSRect(x: 8, y: 4, width: bounds.width - 12, height: 28), p = NSBezierPath(roundedRect: q, xRadius: UI.radius, yRadius: UI.radius)
    if chosen || hovering || pressed { (pressed ? UI.raisedDown : chosen ? UI.raised : UI.raised.withAlphaComponent(0.6)).setFill(); p.fill() }; if focused { UI.brand.setStroke(); NSBezierPath(roundedRect: q.insetBy(dx: 0.5, dy: 0.5), xRadius: UI.radius, yRadius: UI.radius).stroke() }
    symbol(Editor.markIcon, 11, UI.ink)?.paint(in: NSRect(x: 12, y: q.minY, width: 20, height: q.height)); var right = q.maxX - 8
    if count > 0 { let t = count.formatted(), w = max(width(t, UI.font(11, .medium)) + 10, 18); right -= w; UI.brand.setFill(); NSBezierPath(roundedRect: NSRect(x: right, y: q.midY - 8, width: w, height: 16), xRadius: 5, yRadius: 5).fill(); write(t, UI.font(11, .medium), UI.onAccent, in: NSRect(x: right, y: q.midY - 8, width: w, height: 16), .center) }
    write("Ready for dev", UI.font(11, .medium), UI.ink, in: NSRect(x: 38, y: q.minY, width: right - 46, height: q.height)) }
  override func mouseDown(with e: NSEvent) { settle(); if press(in: bounds, { pressed = $0 }) { run() } }
  override func keyDown(with e: NSEvent) { if [36, 49, 76].contains(e.keyCode) { run() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { run(); return true }
}
