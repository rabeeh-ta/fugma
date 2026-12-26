import AppKit
import FigCodec

/// The annotation tool, in Design and in Dev Mode: the layer that is clicked next gets an annotation. Escape, V and any other tool end it.
/// https://help.figma.com/hc/en-us/articles/20774752502935
final class NoteTool: NSView {
  private unowned let editor: Editor; private var canvas: Canvas { editor.canvas }; private var forward = false
  init(_ e: Editor) {
    editor = e; super.init(frame: e.canvas.bounds); autoresizingMask = [.width, .height]; setAccessibilityElement(true); setAccessibilityRole(.layoutArea); setAccessibilityLabel("Click a layer to annotate it")
    addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect, .cursorUpdate], owner: self)) }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }

  /// The picture of an annotation beside the point that counts.
  private static let pointer: NSCursor = {
    let im = NSImage(size: NSSize(width: 28, height: 28), flipped: false) { r in
      let ring = NSBezierPath(); ring.move(to: NSPoint(x: 6, y: 27)); ring.line(to: NSPoint(x: 6, y: 17)); ring.move(to: NSPoint(x: 1, y: 22)); ring.line(to: NSPoint(x: 11, y: 22)); NSColor.white.setStroke(); ring.lineWidth = 3; ring.stroke(); NSColor.black.setStroke(); ring.lineWidth = 1; ring.stroke()
      let b = NSRect(x: 11, y: 2, width: 15, height: 15); NSColor.white.setFill(); NSBezierPath(roundedRect: b.insetBy(dx: -1, dy: -1), xRadius: 5, yRadius: 5).fill(); UI.accent.setFill(); NSBezierPath(roundedRect: b, xRadius: 4, yRadius: 4).fill()
      if let m = UI.symbol("text.bubble", 9, .white) { m.draw(in: NSRect(x: b.midX - m.size.width / 2, y: b.midY - m.size.height / 2, width: m.size.width, height: m.size.height)) }; return true }
    return NSCursor(image: im, hotSpot: NSPoint(x: 6, y: 6)) }()
  private var cursor: NSCursor { canvas.hand || canvas.space ? .openHand : Self.pointer }
  override func resetCursorRects() { addCursorRect(bounds, cursor: cursor) }
  override func cursorUpdate(with e: NSEvent) { cursor.set() }

  /// What a click at this place would take: as when selecting, with ⌘ the deepest layer.
  private func under(_ e: NSEvent) -> Node? { let p = canvas.pagePoint(e); return canvas.names.hit(convert(e.locationInWindow, from: nil)) ?? canvas.press(p, deep: e.modifierFlags.contains(.command), deeper: false) }
  override func mouseMoved(with e: NSEvent) { canvas.hover(under(e)) }
  override func mouseExited(with e: NSEvent) { canvas.hover(nil) }
  override func mouseDown(with e: NSEvent) {
    window?.makeFirstResponder(canvas); if canvas.hand || canvas.space { forward = true; canvas.mouseDown(with: e); return }
    // An annotation that is there opens to be read.
    let p = convert(e.locationInWindow, from: nil); if let v = editor.extras.view, !v.isHidden, let i = v.note(at: p) { editor.tool(); v.show(note: i); return }
    guard let n = under(e) else { return }; take(n) }
  override func mouseDragged(with e: NSEvent) { if forward { canvas.mouseDragged(with: e) } }
  override func mouseUp(with e: NSEvent) { if forward { forward = false; canvas.mouseUp(with: e) } }
  /// A layer that can't have one leaves the tool on for another.
  private func take(_ n: Node) {
    if let g = editor.engine, let r = g.sync({ g.scene.noteRefusal(n) }) { editor.say(Refusal(r)); return }; editor.tool(); editor.pick([n]); editor.extras.write(n, new: true) }

  // Everything that moves the view goes on to the design.
  override func scrollWheel(with e: NSEvent) { canvas.scrollWheel(with: e) }
  override func magnify(with e: NSEvent) { canvas.magnify(with: e) }
  override func otherMouseDown(with e: NSEvent) { canvas.otherMouseDown(with: e) }
  override func otherMouseDragged(with e: NSEvent) { canvas.otherMouseDragged(with: e) }
  override func otherMouseUp(with e: NSEvent) { canvas.otherMouseUp(with: e) }
  override func rightMouseDown(with e: NSEvent) { canvas.rightMouseDown(with: e) }
  override func rightMouseDragged(with e: NSEvent) { canvas.rightMouseDragged(with: e) }
  override func rightMouseUp(with e: NSEvent) { canvas.rightMouseUp(with: e) }
}

extension Extras {
  /// ⇧T and the button in the bar. With one layer selected its annotation opens at once, otherwise the next click chooses the layer.
  func pickTool() {
    if editor.focusBoard.view != nil { editor.focusBoard.view?.annotate(); return }; guard editor.ready, editor.engine != nil, editor.browser.showing == nil else { return }
    if editor.picked.count == 1, let n = editor.canvas.selected { editor.tool(); write(n, new: true); return }
    editor.tool(); let t = NoteTool(editor); tool = t; editor.canvas.hover(nil); editor.canvas.addSubview(t); editor.dock.show("NOTE"); editor.window.makeFirstResponder(editor.canvas); editor.window.invalidateCursorRects(for: t); Spoken.say("Click a layer to annotate it", editor.canvas) }
  func dropTool() { guard let t = tool else { return }; tool = nil; editor.canvas.hover(nil); t.removeFromSuperview() }
  /// Escape and V end the tool. All other keys go on.
  func toolKey(_ e: NSEvent) -> Bool {
    guard tool != nil, Popup.current == nil else { return false }; let f = e.modifierFlags.intersection([.command, .option, .control, .shift]); guard f.isEmpty, e.keyCode == 53 || e.charactersIgnoringModifiers?.lowercased() == "v" else { return false }; editor.tool(); return true }

  // MARK: The card
  /// Opens the card to write an annotation beside its layer. `i`: one that is there, or nil for a new one.
  func card(_ n: Node, _ i: Int?, from r: NSRect? = nil, in v: NSView? = nil) {
    guard let g = editor.engine else { return }; let (l, kinds) = g.sync { (g.scene.notes(n.index), g.scene.noteCategories()) }; if let i, !l.indices.contains(i) { return }
    let c = editor.canvas, m = PageExtras.Mark(layer: n.index, box: n.pageFrame, notes: i.map { [l[$0]] } ?? []), o = ExtrasView.spot(m, c.screen(n.pageFrame), c.bounds.insetBy(dx: 4, dy: 4))
    let d = NoteDesk(self, n, i, i.map { l[$0] } ?? LayerNote(), kinds, g), t = TitledPanel(n.p.name ?? "Annotation", d)
    guard Popup.show(t, from: r ?? NSRect(x: o.x, y: o.y, width: 24, height: 24), in: v ?? c, onClose: { d.save() }) != nil else { return }; d.begin() }
}

/// The card an annotation is written in: its category, its words and the properties pinned to it. Everything is written down once, when the card closes, so it is one step to undo.
final class NoteDesk: NSView {
  static let wide: CGFloat = 280
  private unowned let extras: Extras; private let node: Node, at: Int?, was: LayerNote, kinds: [NoteCategory], engine: Engine
  private var note: LayerNote, field: NoteField, rows: NSStackView?, gone = false, over = false
  /// A usual category this file doesn't have yet. It comes with the annotation.
  private var kind: NoteCategory?
  override var isFlipped: Bool { true }
  init(_ x: Extras, _ n: Node, _ i: Int?, _ v: LayerNote, _ k: [NoteCategory], _ g: Engine) {
    extras = x; node = n; at = i; was = v; note = v; kinds = k; engine = g; field = NoteField(v.text); super.init(frame: NSRect(x: 0, y: 0, width: Self.wide, height: 10)); setAccessibilityElement(false); fill() }
  required init?(coder: NSCoder) { nil }
  /// Puts the keyboard into the words.
  func begin() { field.edit() }
  /// For the test driver.
  var report: String { "\((kind ?? kinds.first { $0.id != nil && $0.id == note.category })?.name ?? "No category"), “\(field.written)”, \(note.pins.map(Scene.pinName))" }

  private func fill() {
    if rows != nil { note.text = field.written; field = NoteField(note.text) }; rows?.removeFromSuperview(); let n = node, now = kind.flatMap { k in kinds.firstIndex { $0 == k } } ?? kinds.firstIndex { $0.id != nil && $0.id == note.category }
    field.ends = true; field.left = { Popup.current?.close() }; field.commit = { [weak self] s in self?.note.text = s }; field.grew = { [weak self] in self?.fit() }
    let bin = Button("", icon: "minus", .ghost, help: "Remove annotation") { [weak self] in self?.gone = true; Popup.current?.close() }
    let l = extras.form(n, note, kinds, now, engine, field, bin, pick: { [weak self] c in self?.kind = c?.id == nil ? c : nil; self?.note.category = c?.id; self?.fill() }, pins: { [weak self] p in self?.note.pins = p; self?.fill() }, edits: { [weak self] in guard let self else { return }; let x = extras; Popup.current?.close(); let c = x.editor.canvas; var a = Extras.categories(from: c, x); a.spot = NSRect(x: c.bounds.maxX, y: 48, width: 1, height: 1); SideWindow.open(a, x.editor) })
    let s = NSStackView(views: l); s.orientation = .vertical; s.alignment = .leading; s.spacing = 8; s.translatesAutoresizingMaskIntoConstraints = false; addSubview(s); rows = s
    for v in l { v.widthAnchor.constraint(equalToConstant: Self.wide - 28).isActive = true }; NSLayoutConstraint.activate([s.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14), s.topAnchor.constraint(equalTo: topAnchor, constant: 12)])
    let had = window?.firstResponder; fit(); if had != nil, window != nil { field.edit() } }
  /// As tall as what is in it.
  private func fit() {
    guard let s = rows else { return }; s.layoutSubtreeIfNeeded(); let h = ceil(s.fittingSize.height) + 24; guard h != frame.height else { return }; let z = NSSize(width: Self.wide, height: h)
    if let p = window as? Popup, let t = superview { setFrameSize(z); p.resize(NSSize(width: Self.wide, height: h + frame.minY)); t.needsDisplay = true } else { setFrameSize(z); (superview)?.setFrameSize(NSSize(width: Self.wide, height: h + frame.minY)) } }
  /// The card is closed. Without words and properties there is no annotation.
  func save() {
    guard !over else { return }; over = true; note.text = field.written; guard extras.editor.engine === engine else { return }
    if gone || note.isEmpty { if let at { extras.remove(note: at, node) }; return }; guard note != was || kind != nil else { return }
    extras.change(node, at.map { .set($0, note) } ?? .add(note), file: kind?.preset) }
}
