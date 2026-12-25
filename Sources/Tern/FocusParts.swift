import AppKit
import FigCodec

/// The layers of the design in the focus view. They show while something is picked.
final class FocusLayers: NSView, NSOutlineViewDataSource, NSOutlineViewDelegate {
  private unowned let editor: Editor; private let list = LayerList(), scroll = PanelScroll(), title = label("Layers", 11, UI.ink, .semibold), line = NSView(); private var root: Node?, quiet = false
  /// Told what is chosen here, the last one last, and which row the pointer is on.
  var pick: ([[Int]]) -> Void = { _ in }, aim: (Node?) -> Void = { _ in }
  var isEmpty: Bool { root == nil }
  override var isFlipped: Bool { true }
  init(_ e: Editor) {
    editor = e; super.init(frame: .zero); fill(UI.panel); line.fill(UI.line); let col = NSTableColumn(identifier: .init("name")); list.addTableColumn(col); list.outlineTableColumn = col; list.autoresizesOutlineColumn = false; list.headerView = nil; list.dataSource = self; list.delegate = self; list.allowsMultipleSelection = true
    list.backgroundColor = UI.panel; list.rowHeight = 32; list.indentationPerLevel = 24; list.intercellSpacing = .zero; list.focusRingType = .none; list.style = .plain; list.setAccessibilityLabel("Layers of this design"); list.pointing.onAim = { [weak self] n, _ in self?.aim(n) }
    scroll.documentView = list; scroll.hasVerticalScroller = true; scroll.drawsBackground = false; scroll.verticalScroller = SlimScroller(); scroll.scrollerStyle = .overlay; scroll.automaticallyAdjustsContentInsets = false; for v in [title, scroll, line] as [NSView] { addSubview(v) } }
  required init?(coder: NSCoder) { nil }
  override func layout() { super.layout(); let w = bounds.width - 1; title.frame = NSRect(x: 16, y: 12, width: w - 32, height: 16); scroll.frame = NSRect(x: 0, y: 40, width: w, height: max(bounds.height - 40, 0)); line.frame = NSRect(x: w, y: 0, width: 1, height: bounds.height) }
  // Presses beside the rows do not reach the design under it.
  override func mouseDown(with e: NSEvent) {}
  override func rightMouseDown(with e: NSEvent) {}
  override func scrollWheel(with e: NSEvent) {}

  /// The design in the file. Rows that are open stay open.
  func show(_ n: Node?) { guard let n else { return }; let same = root === n; root = n; held = nil; quiet = true; let l = same ? open : []; list.reloadData(); for q in l { list.expandItem(q) }; if !list.isItemExpanded(n) { list.expandItem(n) }; quiet = false; if same { mark(marked) } }
  private var open: [Node] { (0..<list.numberOfRows).compactMap { list.item(atRow: $0) as? Node }.filter { list.isItemExpanded($0) } }
  private var marked: [Node] = []
  /// Lights the rows of what is picked, and opens what they are in.
  func mark(_ l: [Node]) {
    marked = l; guard root != nil else { return }; quiet = true; defer { quiet = false }; var shut: [Node] = []
    for n in l.prefix(1000) { var up: [Node] = [], k = n.parent; while let q = k, up.last !== root, q.p.type != "CANVAS" { up.append(q); k = q.parent }; for q in up.reversed() where !list.isItemExpanded(q) { shut.append(q) } }
    if !shut.isEmpty { NSAnimationContext.beginGrouping(); NSAnimationContext.current.duration = 0; list.beginUpdates(); for q in shut { list.expandItem(q) }; list.endUpdates(); NSAnimationContext.endGrouping() }
    let rows = IndexSet(l.map { list.row(forItem: $0) }.filter { $0 >= 0 }); if rows != list.selectedRowIndexes { list.selectRowIndexes(rows, byExtendingSelection: false) }; if let r = l.last.map({ list.row(forItem: $0) }), r >= 0 { list.scrollRowToVisible(r) } }
  func drop() { list.pointing.onAim = { _, _ in }; list.dataSource = nil; list.delegate = nil; root = nil; marked = []; held = nil }
  /// The list asks for one child at a time, so those of the last layer are kept until it has them all.
  private func kids(_ i: Any?) -> [Node] { guard let n = i as? Node else { return root.map { [$0] } ?? [] }; if let h = held, h.of === n { return h.l }; let l = editor.kids(n); held = (n, l); return l }
  private var held: (of: Node, l: [Node])?
  func outlineView(_ o: NSOutlineView, numberOfChildrenOfItem i: Any?) -> Int { kids(i).count }
  func outlineView(_ o: NSOutlineView, child x: Int, ofItem i: Any?) -> Any { let k = kids(i); return k[k.count - 1 - x] }
  func outlineView(_ o: NSOutlineView, isItemExpandable i: Any) -> Bool { (i as? Node)?.hasChildren ?? false }
  func outlineView(_ o: NSOutlineView, viewFor c: NSTableColumn?, item: Any) -> NSView? { editor.outlineView(o, viewFor: c, item: item) }
  /// Rows without the eye and the lock: here the design is only looked at.
  func outlineView(_ o: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? { let id = NSUserInterfaceItemIdentifier("row"); return o.makeView(withIdentifier: id, owner: nil) as? LayerRow ?? { let r = LayerRow(); r.identifier = id; return r }() }
  func outlineViewSelectionDidChange(_ n: Notification) {
    guard !quiet, let r = root else { return }; let last = list.item(atRow: list.selectedRow) as? Node; marked = list.selectedRowIndexes.compactMap { list.item(atRow: $0) as? Node }.filter { $0 !== last } + (last.map { [$0] } ?? [])
    pick(marked.map { n in var w: [Int] = [], k: Node? = n; while let q = k, q !== r { w.append(q.index); k = q.parent }; return w.reversed() }) }
  /// For the test driver.
  var told: String { "\(list.numberOfRows) rows, lit " + list.selectedRowIndexes.compactMap { (list.item(atRow: $0) as? Node)?.p.name }.joined(separator: ",") }
  func press(row i: Int) { if i < list.numberOfRows { list.selectRowIndexes([i], byExtendingSelection: false) } }
}

/// What can be tried on the design, under it: its size and the modes it follows, and one button to have it back as it was.
final class FocusBar: FloatingCard {
  var sized: (Int, CGFloat) -> Void = { _, _ in }, modes: () -> [MenuEntry] = { [] }, reset: () -> Void = {}, annotate: () -> Void = {}
  private(set) var pen: Button!; private let broad = Field("W", help: "Width to try"), high = Field("H", help: "Height to try"), line = NSView(); private var mode: Button!, undo: Button!; private(set) var wide: CGFloat = 40
  override init() {
    super.init(); setAccessibilityElement(true); setAccessibilityRole(.toolbar); setAccessibilityLabel("Try the design"); weak var me: FocusBar?; pen = Button("", icon: "text.bubble", .ghost, help: "Add annotation (⇧T)") { me?.annotate() }; undo = Button("", icon: "arrow.counterclockwise", .ghost, help: "Reset changes") { me?.reset() }
    mode = Button("", icon: "tern.modes", .ghost, help: "Variable modes") { if let v = me { MenuList.show(v.modes(), from: v.mode.bounds, in: v.mode) } }; me = self; line.fill(UI.line)
    for (d, f) in [broad, high].enumerated() { f.commit = { s in if let v = Double(s) { me?.sized(d, CGFloat(v)) } }; f.scrubbing = { me?.sized(d, CGFloat($0)) }; f.scrubbed = { me?.sized(d, CGFloat($0)) } }
    for v in [pen!, line, broad, high, mode!, undo!] as [NSView] { addSubview(v) }; fill(size: nil, sets: [], tried: false) }
  required init?(coder: NSCoder) { nil }
  /// `size` is nil for a design that keeps its size. `sets` are the names of the sets it follows and of their modes.
  func fill(size z: CGSize?, sets: [(String, String)], tried: Bool) {
    if let z { broad.value = Field.text(Double(z.width)); high.value = Field.text(Double(z.height)) }; for f in [broad, high] { f.isHidden = z == nil }; mode.isHidden = sets.isEmpty; line.isHidden = z == nil && sets.isEmpty; undo.isHidden = line.isHidden
    let names = sets.map(\.1).joined(separator: ", "); mode.title = sets.count < 3 && names.count < 28 ? names : "\(sets.count) modes"; mode.toolTip = "Variable modes: " + sets.map { "\($0.0) \($0.1)" }.joined(separator: ", "); mode.setAccessibilityLabel("Variable modes"); mode.setAccessibilityValue(names)
    if !tried, window?.firstResponder === undo { window?.makeFirstResponder(pen) }; undo.isEnabled = tried
    var x: CGFloat = 8; func put(_ v: NSView, _ w: CGFloat, _ h: CGFloat, _ gap: CGFloat) { guard !v.isHidden else { return }; v.frame = NSRect(x: x, y: (FocusView.foot - h) / 2, width: w, height: h); x += w + gap }
    put(pen, 24, 24, 8); put(line, 1, 24, 8); put(broad, 76, 28, 4); put(high, 76, 28, 8); put(mode, min(ceil(mode.intrinsicContentSize.width), 220), 24, 4); put(undo, 24, 24, 4); wide = x + 4; needsDisplay = true }
  /// For the test driver.
  var told: String { (broad.isHidden ? "no size" : "\(broad.value) x \(high.value)") + (mode.isHidden ? "" : " | \(mode.title)") + (undo.isEnabled && !undo.isHidden ? " | tried" : "") }
  func type(_ d: Int, _ s: String) { (d == 0 ? broad : high).commit(s) }
}

/// A handle at the right or lower edge of the design. Dragging it tries another width or height.
final class FocusHandle: Control {
  enum Move { case begin, by(CGFloat), end, cancel, step(CGFloat) }
  private let across: Bool, moved: (Move, Bool) -> Void; private var from: CGFloat?
  var value: CGFloat = 0 { didSet { if value != oldValue { setAccessibilityValue(Field.text(Double(value))) } } }
  init(across a: Bool, _ f: @escaping (Move, Bool) -> Void) { across = a; moved = f; super.init(frame: .zero); toolTip = a ? "Drag to try another width" : "Drag to try another height"; setAccessibilityElement(true); setAccessibilityRole(.slider); setAccessibilityLabel(a ? "Width" : "Height") }
  required init?(coder: NSCoder) { nil }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) {
    let q = across ? NSRect(x: 6, y: 8, width: 4, height: bounds.height - 16) : NSRect(x: 8, y: 6, width: bounds.width - 16, height: 4), on = pressed || hovering || focused; if focused { UI.brand.setStroke(); NSBezierPath(roundedRect: q.insetBy(dx: -3, dy: -3), xRadius: 5, yRadius: 5).stroke() }
    (pressed ? UI.brandDown : on ? UI.brand : UI.dim).setFill(); NSBezierPath(roundedRect: q, xRadius: 2, yRadius: 2).fill() }
  override func resetCursorRects() { addCursorRect(bounds, cursor: across ? .resizeLeftRight : .resizeUpDown) }
  private func at(_ e: NSEvent) -> CGFloat { across ? e.locationInWindow.x : -e.locationInWindow.y }
  override func mouseDown(with e: NSEvent) { settle(); Tooltip.hide(); from = at(e); pressed = true; moved(.begin, across) }
  override func mouseDragged(with e: NSEvent) { if let f = from { moved(.by((at(e) - f) / UI.scale), across) } }
  override func mouseUp(with e: NSEvent) { guard from != nil else { return }; from = nil; pressed = false; hovering = bounds.contains(convert(e.locationInWindow, from: nil)); moved(.end, across) }
  /// Escape in the middle of a drag takes it back.
  func stop() -> Bool { guard from != nil else { return false }; from = nil; pressed = false; moved(.cancel, across); return true }
  override func keyDown(with e: NSEvent) { let k = e.keyCode, s = CGFloat(e.modifierFlags.contains(.shift) ? Prefs.step : Prefs.small); if across ? k == 123 || k == 124 : k == 125 || k == 126 { moved(.step(k == 124 || k == 125 ? s : -s), across) } else if !(123...126).contains(k) { super.keyDown(with: e) } }
  override func accessibilityPerformIncrement() -> Bool { moved(.step(CGFloat(Prefs.step)), across); return true }
  override func accessibilityPerformDecrement() -> Bool { moved(.step(-CGFloat(Prefs.step)), across); return true }
}

/// The annotations beside their layers, as they stand on the canvas.
final class FocusDots: NSView {
  struct Dot { let way: [Int], mark: PageExtras.Mark, box: CGRect }
  /// The place in the list, and the marker itself.
  var press: (Int, NSView) -> Void = { _, _ in }; private var list: [Dot] = [], dots: [NoteDot] = []; private weak var art: ExtrasView?
  override var isFlipped: Bool { true }
  override func hitTest(_ p: NSPoint) -> NSView? { let v = super.hitTest(p); return v === self ? nil : v }
  func holds(_ p: NSPoint) -> Bool { dots.contains { !$0.isHidden && $0.frame.contains(p) } }
  func show(_ l: [Dot], _ v: ExtrasView?) {
    list = Array(l.prefix(300)); art = v; while dots.count > list.count { dots.removeLast().removeFromSuperview() }
    while dots.count < list.count { let i = dots.count, d = NoteDot { [weak self] v in self?.press(i, v) }; dots.append(d); addSubview(d) }
    for (d, x) in Swift.zip(dots, list) { d.art = { [weak self] on in self?.art?.stamp(x.mark, strong: on) }; d.toolTip = x.mark.notes.first?.text.split(whereSeparator: \.isNewline).first.map(String.init) ?? "Annotation"; d.needsDisplay = true } }
  func light(_ l: [[Int]]) { for (d, x) in Swift.zip(dots, list) { d.on = l.count == 1 && l[0] == x.way } }
  func place(_ c: Canvas) { let room = bounds.insetBy(dx: 4, dy: 4); for (d, x) in Swift.zip(dots, list) { let r = c.screen(x.box); d.isHidden = !r.insetBy(dx: -34, dy: -34).intersects(bounds); let o = ExtrasView.spot(x.mark, r, room), f = NSRect(x: o.x.rounded(), y: o.y.rounded(), width: 24, height: 24); if d.frame != f { d.frame = f } } }
  /// For the test driver.
  var told: [NSRect] { dots.filter { !$0.isHidden }.map(\.frame) }
  func press(_ i: Int) { if dots.indices.contains(i) { press(i, dots[i]) } }
}
final class NoteDot: Control {
  private let run: (NoteDot) -> Void; var art: (Bool) -> CGImage? = { _ in nil }; var on = false { didSet { if on != oldValue { needsDisplay = true } } }
  init(_ f: @escaping (NoteDot) -> Void) { run = f; super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel("Annotation") }
  required init?(coder: NSCoder) { nil }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) { if let im = art(on || hovering || pressed) { NSImage(cgImage: im, size: NSSize(width: 24, height: 24)).draw(in: bounds, from: .zero, operation: .sourceOver, fraction: pressed ? 0.8 : 1, respectFlipped: true, hints: nil) }; if focused { ring(8) } }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
  override func mouseDown(with e: NSEvent) { settle(); if press(in: bounds, { pressed = $0 }) { run(self) } }
  override func keyDown(with e: NSEvent) { if [36, 49, 76].contains(e.keyCode) { run(self) } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { run(self); return true }
}

/// A small card to write one annotation in.
final class NoteSheet: NSView {
  private let field: NoteField; override var isFlipped: Bool { true }
  init(_ title: String, _ f: NoteField) {
    field = f; super.init(frame: NSRect(x: 0, y: 0, width: 240, height: 100)); setAccessibilityElement(false); let t = label(title, 11, UI.ink, .semibold); t.lineBreakMode = .byTruncatingTail; let s = NSStackView(views: [t, f]); s.orientation = .vertical; s.alignment = .leading; s.spacing = 8; s.translatesAutoresizingMaskIntoConstraints = false; addSubview(s)
    for v in s.arrangedSubviews { v.widthAnchor.constraint(equalToConstant: 208).isActive = true }; NSLayoutConstraint.activate([s.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), s.topAnchor.constraint(equalTo: topAnchor, constant: 12)]); s.layoutSubtreeIfNeeded(); f.setFrameSize(NSSize(width: 208, height: f.frame.height)); fit(s); f.grew = { [weak self, weak s] in if let self, let s { fit(s) } } }
  required init?(coder: NSCoder) { nil }
  private func fit(_ s: NSStackView) { let h = ceil(s.fittingSize.height) + 28; guard h != frame.height else { return }; if let p = window as? Popup { p.resize(NSSize(width: 240, height: h)) } else { setFrameSize(NSSize(width: 240, height: h)) } }
}
