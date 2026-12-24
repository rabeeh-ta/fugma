import AppKit
import FigCodec

/// New names for the selected layers, shown before they are given. Lies over the canvas, so the design stays in view.
final class RenamePanel: NSView {
  static let wide: CGFloat = 320
  private unowned let editor: Editor; let layers: [Node], old: [String]
  let way = Segmented([.init("New Names"), .init("Find and Replace")], index: 0, help: "How to rename"), base = Field("", numeric: false, help: "New name"), numbers = Toggle("Number them", isOn: true), first = Field("From", numeric: false, help: "First number. 01 keeps two digits")
  let order = Segmented([.init("Up"), .init("Down")], index: 0, help: "Which way the numbers go"), find = Field("", numeric: false, help: "Find in names"), with = Field("", numeric: false, help: "Replace with"), exact = Toggle("Match case"), note = label("", 11), box = QuickScroll()
  private(set) var go: Button!, new: [String] = []; private var captions: [NSTextField] = [], top: CGFloat = 0, watch: Timer?, keys: Any?
  private let page: Node?, revision: Int
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }

  init(_ e: Editor, _ l: [Node], height: CGFloat) {
    editor = e; layers = l; old = l.map { $0.p.name ?? "" }; page = e.canvas.page; revision = e.revision
    super.init(frame: NSRect(x: 0, y: 0, width: Self.wide, height: height)); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Rename Layers")
    shadow = NSShadow(); wantsLayer = true; layer?.shadowOpacity = 0.18; layer?.shadowRadius = 14; layer?.shadowOffset = CGSize(width: 0, height: -4)
    let t = label("Rename \(l.count.formatted()) \(l.count == 1 ? "layer" : "layers")", 12, UI.ink, .semibold); t.frame = NSRect(x: 12, y: 11, width: 240, height: 16); addSubview(t)
    let x = Button("", icon: "xmark", .ghost, size: .compact, help: "Close (Esc)") { [weak self] in self?.close() }; x.frame = NSRect(x: Self.wide - 32, y: 8, width: 22, height: 22); addSubview(x)
    way.frame = NSRect(x: 12, y: 44, width: Self.wide - 24, height: 28); way.pick = { [weak self] _ in self?.arrange(); self?.work() }; addSubview(way)
    for _ in 0..<2 { let l = label("", 11); captions.append(l); addSubview(l) }
    base.placeholder = "Keep the names"; base.toolTip = "Use # to say where the number goes"; first.value = "1"; find.placeholder = "Text to find"; with.placeholder = "New text"
    for f in [base, first, find, with] { f.typed = { [weak self] _ in self?.work() }; f.commit = { [weak self] _ in self?.work() } }; for t in [numbers, exact] { t.changed = { [weak self] _ in self?.arrange(); self?.work() } }; order.pick = { [weak self] _ in self?.work() }
    for v in [base, numbers, first, order, find, with, exact, note, box] as [NSView] { addSubview(v) }
    go = Button("Rename", .primary, help: "Give these names (Return)") { [weak self] in self?.apply() }; addSubview(go)
    let q = box.list; q.rowHeight = 40; q.name = "New names"; q.below = { _ in true }; q.make = { [weak self] i in guard let self, self.new.indices.contains(i) else { return QuickRow() }; let same = self.new[i] == self.old[i]; return QuickRow(title: self.new[i], detail: same ? "No change" : self.old[i], dim: same) }
    q.act = { [weak self] i in guard let self, self.layers.indices.contains(i) else { return }; let n = self.layers[i]; self.editor.canvas.fit(n.pageFrame) }
    arrange(); work()
    // The names belong to the layers as they are now: when the design changes underneath, the panel goes.
    let w = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in guard let self, self.window != nil else { return }; if self.editor.revision != self.revision || self.editor.canvas.page !== self.page || self.editor.browser.player != nil || self.editor.browser.showing != nil { self.close() } }; RunLoop.main.add(w, forMode: .common); watch = w }
  required init?(coder: NSCoder) { nil }
  deinit { watch?.invalidate() }
  override func draw(_ r: NSRect) {
    let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10); UI.popover.setFill(); p.fill(); UI.popoverEdge.setStroke(); p.stroke()
    UI.line.setFill(); for y in [37, top, bounds.height - 49] { NSRect(x: 1, y: y, width: bounds.width - 2, height: 1).fill() } }
  // Nothing under the panel may be pressed through it.
  override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(self) }; override func mouseUp(with e: NSEvent) {}; override func mouseMoved(with e: NSEvent) {}; override func scrollWheel(with e: NSEvent) {}; override func rightMouseDown(with e: NSEvent) {}
  override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }

  private func arrange() {
    let fresh = way.index != 1, a = Self.wide - 24; var y: CGFloat = 82
    for (v, on) in [(base as NSView, fresh), (numbers, fresh), (first, fresh), (order, fresh), (find, !fresh), (with, !fresh), (exact, !fresh)] { v.isHidden = !on }
    captions[1].isHidden = fresh
    let row: [Field] = fresh ? [base] : [find, with]
    for i in row.indices { let v = row[i]; captions[i].stringValue = fresh ? "Name" : i == 0 ? "Find" : "Replace"; captions[i].frame = NSRect(x: 12, y: y + 7, width: 52, height: 15); v.frame = NSRect(x: 66, y: y, width: a - 54, height: 28); y += 34 }
    y += 2; let t = fresh ? numbers : exact; t.frame = NSRect(x: 12, y: y, width: a, height: 26); y += 30
    if fresh { first.isEnabled = numbers.isOn == true; order.isEnabled = first.isEnabled; first.frame = NSRect(x: 12, y: y, width: (a - 8) / 2, height: 28); order.frame = NSRect(x: 12 + (a + 8) / 2, y: y, width: (a - 8) / 2, height: 28); y += 36 }
    y += 2; note.frame = NSRect(x: 12, y: y, width: a, height: 15); y += 23; top = y
    box.frame = NSRect(x: 1, y: y + 1, width: Self.wide - 2, height: max(40, bounds.height - 50 - y - 1)); go.frame = NSRect(x: Self.wide - 12 - 96, y: bounds.height - 38, width: 96, height: 28); needsDisplay = true }
  var plan: Renaming { var r = Renaming(); r.way = way.index == 1 ? .replace : .fresh; r.base = base.value; r.numbered = numbers.isOn == true; r.first = first.value; r.down = order.index == 1; r.find = find.value; r.with = with.value; r.matchCase = exact.isOn == true; return r }
  func work() {
    new = plan.names(old); let n = zip(new, old).filter { $0 != $1 }.count, away = editor.picked.count - layers.count; box.list.set(new.map { _ in .item })
    note.stringValue = (n == 0 ? "No names change" : "\(n.formatted()) \(n == 1 ? "name changes" : "names change")") + (away > 0 ? ", \(away.formatted()) in component copies stay" : ""); go.isEnabled = n > 0 }
  func apply() {
    guard go.isEnabled, editor.revision == revision else { NSSound.beep(); return }; let l = zip(layers, new).map { (node: $0, name: $1) }, e = editor; close()
    e.act { g in (try g.scene.rename(l), nil) } }
  func begin() {
    focus(base)
    keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
      guard let self, e.window === self.window, Popup.current == nil, let v = self.window?.firstResponder as? NSView, v.isDescendant(of: self) else { return e }
      if e.keyCode == 53 { self.close(); return nil }; if [36, 76].contains(e.keyCode), !(v is Button) { self.work(); self.apply(); return nil }; return e } }
  private func focus(_ f: Field) { if let t = f.subviews.compactMap({ $0 as? NSTextField }).first(where: \.isEditable) { window?.makeFirstResponder(t); t.currentEditor()?.selectAll(nil) } }
  func close() {
    watch?.invalidate(); watch = nil; if let k = keys { NSEvent.removeMonitor(k) }; keys = nil; let had = (window?.firstResponder as? NSView)?.isDescendant(of: self) == true || window?.firstResponder is NSText, w = window
    if editor.renaming === self { editor.renaming = nil }; removeFromSuperview(); if had { w?.makeFirstResponder(editor.canvas) } }
}
