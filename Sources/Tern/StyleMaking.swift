import AppKit
import FigCodec

/// A style that is being put together in the window beside the panel. It is in the design once "Create style" is pressed.
final class StyleMaking {
  static let key = "new style"
  private(set) var draft: StyleDraft; let slot: StyleSlot
  /// The layers it was made from. They get it.
  let nodes: [Node]
  private weak var editor: Editor?, note: NoteField?, button: Button?; private var panel: StylePanel?
  init(_ d: StyleDraft, _ s: StyleSlot, _ l: [Node], _ e: Editor) { draft = d; slot = s; nodes = l; editor = e }

  func sheet(from v: NSView, at r: NSRect? = nil) -> Aside {
    var a = Aside(Self.key, "Create new \(slot.kind.word) style", from: v) { self.rows() }; a.spot = r
    a.closed = { [weak self, weak editor] in guard let e = editor, let d = StyleDesk.of(e), d.making === self else { return }; d.making = nil }; return a }
  /// The words that are being written, before the rows are made anew.
  private func keep() { if let n = note { draft.note = n.written } }
  private func rows() -> [NSView] {
    guard let e = editor, let d = StyleDesk.of(e) else { return [] }; keep(); let p = StylePanel(e, making: self, d); panel = p
    let go = Button("Create style", .primary) { [weak self] in self?.create() }; go.isEnabled = draft.isNamed; button = go; let room = NSView(); room.setContentHuggingPriority(.init(1), for: .horizontal); let last = NSStackView(views: [room, go]); last.spacing = 8
    return p.settings(slot, draft.look) + [last] }
  /// The fields for the name and the description, which don't ask for new rows.
  func hold(_ name: Field, _ n: NoteField) {
    name.value = draft.name; name.placeholder = "Name"; name.typed = { [weak self] in self?.named($0) }; name.commit = { [weak self] in self?.named($0) }; name.entered = { [weak self] in self?.create() }
    note = n; n.commit = { [weak self] in self?.draft.note = $0 } }
  private func named(_ s: String) { draft.name = s; if button?.isEnabled != draft.isNamed { button?.isEnabled = draft.isNamed } }

  func put(_ c: StyleChange) {
    guard let e = editor, let g = e.engine else { return }
    do { draft = try g.sync { try g.scene.draft(draft, c) } } catch { Editor.refusals += 1; e.say(error as? Refusal ?? Refusal("This style couldn't be changed")) }; renew() }
  /// The window takes on what the draft is now. A press on one of its buttons ends typing in a field first: that button has to stay until the press is over.
  private func renew() {
    if NSApp.currentEvent?.type == .leftMouseDown, !Driver.hidden { RunLoop.main.perform(inModes: [.default]) { [weak self] in self?.fresh() } } else { fresh() } }
  private func fresh() { guard let e = editor, StyleDesk.of(e)?.making === self, let w = SideWindow.current, w.aside.key == Self.key, let v = w.aside.from else { return }; e.asides[Self.key] = sheet(from: v, at: w.aside.spot); e.settle() }

  /// What is still being typed counts, and a description reaches the draft a moment after its field is left.
  func create() {
    keep(); SideWindow.current?.makeFirstResponder(nil)
    DispatchQueue.main.async { [self] in
      guard let e = editor, StyleDesk.of(e)?.making === self else { return }; guard draft.isNamed else { NSSound.beep(); return }
      var done = false; let d = draft, l = nodes, s = slot; e.styled { g in let r = try g.scene.newStyle(d, for: l, s); done = true; return (r.0, nil) }
      if done, let w = SideWindow.current, w.aside.key == Self.key { w.close() } } }
}

extension Editor {
  /// Opens the window for a new style. From a layer it begins with what the layer has, else with plain values.
  func newStyle(_ s: StyleSlot, _ l: [Node] = [], from v: NSView) {
    guard let g = engine, let d = StyleDesk.of(self) else { return }; endTrial()
    do { let x = try g.sync { try l.first.map { try g.scene.draft(s, from: $0) } ?? g.scene.draft(s.kind) }, m = StyleMaking(x, s, l, self), a = m.sheet(from: v)
      SideWindow.open(a, self); d.making = m; asides[a.key] = a; SideWindow.current?.type()
    } catch { say(error as? Refusal ?? Refusal("This style can't be made")) } }
  /// The four kinds, for the plus beside "Styles".
  func newStyles(_ b: NSView) -> [MenuEntry] { StyleKind.all.map { k in MenuEntry(k.title, icon: k.icon) { [weak self, weak b] in DispatchQueue.main.async { if let self, let b { self.newStyle(k.slot, from: b) } } } } }
  /// Called when a step was made, taken back or done again.
  func styleStep(_ s: Step) { guard let g = engine, let d = StyleDesk.of(self), d.ready, g.sync({ g.scene.touchesStyles(s) }) else { return }; d.read {} }
}

extension SideWindow {
  /// Puts the keyboard into its first field.
  func type() { makeKey(); if let f = stops().first(where: { !($0 is Button) }) { makeFirstResponder(f) } }
}
