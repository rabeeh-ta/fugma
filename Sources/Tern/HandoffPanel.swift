import AppKit
import FigCodec

/// Telling developers what is ready, and what there is to know about it.
extension Editor {
  static let markIcon = "chevron.left.forwardslash.chevron.right"
  static func words(_ h: Scene.Handoff) -> String { h == .ready ? "Ready for dev" : h == .done ? "Completed" : "Mark as ready for dev" }
  /// In the head of the panel. One press marks a design; after that the button opens what it is marked as.
  func handoffRow(_ n: Node) { if let v = markButton(n) { v.identifier = .init("status"); inspector.addAct(v) } }
  /// nil when a design has no mark and can't get one.
  private func markButton(_ n: Node, named: Bool = false) -> Button? {
    guard let g = engine else { return nil }; let (now, can) = g.sync { (g.scene.handoff(n), g.scene.canMark(n)) }; guard can || now != .none else { return nil }; weak var b: Button?
    let v = Button(named ? Self.words(now) : "", icon: now == .done ? "checkmark" : Self.markIcon, named ? .secondary : .ghost, help: Self.words(now)) { [weak self] in if let b { self?.pressMark(n, b) } }
    b = v; v.chosen = now != .none; return v }
  /// What a press on any of the buttons for it does.
  func pressMark(_ n: Node, _ from: NSView) {
    guard let g = engine else { return }; let (m, can) = g.sync { (g.scene.handoffMark(n), g.scene.canMark(n)) }
    if m.status == .none { mark([n], .ready) } else { StatusCard.open(n, m, can, from, self) } }
  func mark(_ l: [Node], _ h: Scene.Handoff) { focusBoard.writes { act(on: l) { g in (try g.scene.mark(l, h), nil) } } }
  @objc func markReady() {
    guard let g = engine, !picked.isEmpty else { say(Refusal("Select a frame or section first")); return }; let all = g.sync { picked.allSatisfy { g.scene.handoff($0) == .ready } }, was = Self.refusals; mark(picked, all ? .none : .ready)
    if Self.refusals == was, let r = root { Toast.show(all ? "No longer marked as ready for dev" : "Marked as ready for dev", .done, in: r) } }
  /// What Inspect says under the name of a design.
  func markLines(_ n: Node) -> NSView? {
    guard let g = engine, let b = markButton(n, named: true) else { return nil }; let note = g.sync { g.scene.handoffMark(n) }.note, s = NSStackView(views: [b]); s.orientation = .vertical; s.alignment = .leading; s.spacing = 8; s.edgeInsets = NSEdgeInsets(top: 0, left: 16, bottom: 16, right: 16)
    if !note.isEmpty { let t = label(note, 11, UI.ink); t.lineBreakMode = .byWordWrapping; t.maximumNumberOfLines = 0; t.isSelectable = true; t.preferredMaxLayoutWidth = 208; t.setContentCompressionResistancePriority(.defaultLow, for: .horizontal); t.setAccessibilityLabel("Note"); s.addArrangedSubview(t); t.widthAnchor.constraint(equalTo: s.widthAnchor, constant: -32).isActive = true }
    return s }
}

/// What a design is marked as: a note for developers, and the other marks it can have.
final class StatusCard: NSView {
  let note: NoteField
  override var isFlipped: Bool { true }
  static func open(_ n: Node, _ m: Scene.HandoffMark, _ can: Bool, _ from: NSView, _ e: Editor) { let c = StatusCard(n, m, can, e); Popup.show(c, from: from.bounds, in: from) }
  private init(_ n: Node, _ m: Scene.HandoffMark, _ can: Bool, _ e: Editor) {
    note = NoteField(m.note, blank: "Add a note"); super.init(frame: NSRect(x: 0, y: 0, width: 240, height: 100)); let title = label(Editor.words(m.status), 11, UI.ink, .semibold); setAccessibilityElement(false)
    note.setAccessibilityLabel("Note for developers"); note.left = { Popup.current?.close() }; note.commit = { [weak e] s in e?.focusBoard.writes { e?.act(on: [n]) { g in (try g.scene.mark(n, note: s), nil) } } }
    // Closing first writes down what was typed. It comes back when the mark does.
    func to(_ h: Scene.Handoff, _ t: String) -> Button { Button(t, .secondary) { [weak e] in Popup.current?.close(); e?.mark([n], h) } }
    // Not in the focus view itself.
    let alone = e.focusBoard.view?.design == n.index ? [] : [Button("Show in focus view", .secondary) { [weak e] in Popup.current?.close(); e?.showFocus(n) }, Button("Copy link to focus view", .secondary) { [weak e] in Popup.current?.close(); e?.copyFocusLink(n) }]
    let s = NSStackView(views: [title, note] + alone + (can ? [m.status == .done ? to(.ready, "Mark as ready for dev") : to(.done, "Mark as completed")] : []) + [to(.none, "Remove status")] + (n.p.type == "SECTION" && !e.handover.inspecting ? [Button("Check designs", .secondary) { [weak e] in Popup.current?.close(); e?.pick([n]); e?.checkDesigns() }] : []))
    s.orientation = .vertical; s.alignment = .leading; s.spacing = 8; s.setCustomSpacing(12, after: note); s.translatesAutoresizingMaskIntoConstraints = false; addSubview(s)
    for v in s.arrangedSubviews { v.widthAnchor.constraint(equalToConstant: 208).isActive = true }; NSLayoutConstraint.activate([s.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), s.topAnchor.constraint(equalTo: topAnchor, constant: 12)])
    s.layoutSubtreeIfNeeded(); note.setFrameSize(NSSize(width: 208, height: note.frame.height)); fit(s); note.grew = { [weak self, weak s] in if let self, let s { fit(s) } } }
  required init?(coder: NSCoder) { nil }
  /// As tall as what is in it, also while the note grows.
  private func fit(_ s: NSStackView) { let h = ceil(s.fittingSize.height) + 28; guard h != frame.height else { return }; if let p = window as? Popup { p.resize(NSSize(width: 240, height: h)) } else { setFrameSize(NSSize(width: 240, height: h)) } }
}

/// The marks of designs on the canvas, beside their names. A selected design that has none can get one here.
final class StatusTags: NSView {
  private unowned let editor: Editor; private var marks: [ObjectIdentifier: Scene.Handoff] = [:], tags: [ObjectIdentifier: StatusTag] = [:]
  /// The way into the focus view, beside the status of designs that are selected or pointed at. `strips` are the names with what stands beside them.
  private var ways: [ObjectIdentifier: OpenTag] = [:], strips: [ObjectIdentifier: NSRect] = [:], area: NSTrackingArea?
  override var isFlipped: Bool { true }
  override func hitTest(_ p: NSPoint) -> NSView? { let v = super.hitTest(p); return v === self ? nil : v }
  init(_ e: Editor) { editor = e; let c = e.canvas; super.init(frame: c.bounds); autoresizingMask = [.width, .height]; setAccessibilityElement(false); c.addSubview(self); c.names.placed = { [weak self] in self?.place() }; c.names.renewed = { [weak self] in self?.read() } }
  required init?(coder: NSCoder) { nil }
  /// Reads the marks of all designs with a name, beside the window.
  func read() {
    let l = editor.canvas.names.layers; guard !l.isEmpty, editor.engine != nil else { marks = [:]; place(); return }
    editor.helpers.beside("marks") { g, _ in g.scene.handoffs(l) } then: { [weak self] r in self?.marks = Dictionary(Swift.zip(l.map(ObjectIdentifier.init), r).filter { $0.1 != .none }) { a, _ in a }; self?.place() } }
  /// Whether a design without a mark can get one, from what is known already: this runs with every selection.
  private func can(_ n: Node) -> Bool {
    guard !n.insideInstance, !n.isGroup, ["FRAME", "SECTION", "SYMBOL", "INSTANCE"].contains(n.p.type ?? ""), ["CANVAS", "SECTION"].contains(n.parent?.p.type ?? "") else { return false }
    var up = n.parent; while let q = up { if marks[ObjectIdentifier(q)] != nil { return false }; up = q.parent }; return true }
  /// Runs on every frame while the canvas moves.
  func place() {
    let c = editor.canvas, names = c.names; var keep = Set<ObjectIdentifier>(), open = Set<ObjectIdentifier>(); let hot = pointed(); strips = [:]; defer { watch() }
    if !names.hidden, editor.engine != nil, editor.handover.mode != 2, editor.points == nil {
      let one = c.selection.count == 1 ? c.selection[0] : nil, id = one.map(ObjectIdentifier.init)
      for n in names.layers { let k = ObjectIdentifier(n), h = marks[k] ?? .none; guard h != .none || k == id && can(n), let r = names.place(of: n) else { continue }
        // Components have it at their right end, everything else right after the name. Without room for the words only the icon stays.
        let edge = c.screen(n.pageFrame).maxX, on = k == id, way = h != .none && editor.handover.inspecting && (on || hot.contains(k)), side: CGFloat = way ? 24 : 0; var full = h != .none, w = StatusTag.width(h, full), x = r.maxX + 4
        if n.p.type == "SYMBOL" { if edge - w - side < x { full = false; w = StatusTag.width(h, false) }; x = max(x, edge - w - side) } else if x + w > edge, !on { full = false; w = StatusTag.width(h, false) }
        guard on || edge - r.minX >= 40 else { continue }; keep.insert(k)
        let t = tags[k] ?? { let t = StatusTag { [weak self] t in if let e = self?.editor { e.canvas.select([n]); e.fill(n); e.pressMark(n, t) } }; tags[k] = t; addSubview(t); return t }(); t.show(h, full); let f = NSRect(x: x, y: r.minY, width: w, height: 16); if t.frame != f { t.frame = f }
        guard way else { continue }; open.insert(k); let q = NSRect(x: f.maxX + 4, y: r.minY, width: 20, height: 16), b = ways[k] ?? { let b = OpenTag { [weak self] in self?.editor.showFocus(n) }; ways[k] = b; addSubview(b); return b }(); if b.frame != q { b.frame = q }; strips[k] = r.union(q) } }
    for (k, b) in ways where !open.contains(k) { b.removeFromSuperview(); ways[k] = nil }
    for (k, t) in tags where !keep.contains(k) { t.removeFromSuperview(); tags[k] = nil } }
  /// The designs around the layer that is pointed at. One stays pointed at while the pointer goes from it to the button.
  private func pointed() -> Set<ObjectIdentifier> {
    guard editor.handover.inspecting else { return [] }; var out = Set<ObjectIdentifier>(), k = editor.canvas.hovered; while let q = k { out.insert(ObjectIdentifier(q)); k = q.parent }
    if let w = window, !strips.isEmpty { let p = convert(w.mouseLocationOutsideOfEventStream, from: nil); for (k, r) in strips where r.insetBy(dx: -4, dy: -6).contains(p) { out.insert(k) } }; return out }
  /// Asks to be told when the pointer leaves the buttons, as the canvas says nothing then.
  private func watch() {
    let r = strips.values.reduce(NSRect.null) { $0.union($1) }.insetBy(dx: -4, dy: -6); guard area?.rect != r else { return }; if let a = area { removeTrackingArea(a); area = nil }
    if !strips.isEmpty { let a = NSTrackingArea(rect: r, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow], owner: self); area = a; addTrackingArea(a) } }
  override func mouseExited(with e: NSEvent) { DispatchQueue.main.async { [weak self] in self?.place() } }
  override func mouseMoved(with e: NSEvent) { if editor.canvas.hovered == nil { place() } }
  /// For the test driver.
  var opens: [OpenTag] { ways.values.sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) } }
  var shown: [StatusTag] { tags.values.sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) } }
}

/// Opens the design beside it in the focus view.
final class OpenTag: Control {
  private let run: () -> Void
  init(_ f: @escaping () -> Void) { run = f; super.init(frame: .zero); toolTip = "Open in focus view"; setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel("Open in focus view") }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) {
    (pressed ? UI.raisedDown : hovering ? UI.raisedHover : UI.panel).setFill(); NSBezierPath(roundedRect: bounds, xRadius: 4, yRadius: 4).fill(); UI.line.setStroke(); NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 3.5, yRadius: 3.5).stroke()
    symbol("arrow.up.left.and.arrow.down.right", 8, UI.ink)?.paint(in: NSRect(x: 0, y: -2, width: 20, height: 20)) }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
  override func mouseDown(with e: NSEvent) { settle(); if press(in: bounds, { pressed = $0 }) { run() } }
  override func accessibilityPerformPress() -> Bool { run(); return true }
}

final class StatusTag: Control {
  private var mark = Scene.Handoff.none, full = false; private let run: (StatusTag) -> Void
  init(_ f: @escaping (StatusTag) -> Void) { run = f; super.init(frame: .zero); wantsLayer = true; setAccessibilityElement(true); setAccessibilityRole(.button) }
  required init?(coder: NSCoder) { nil }
  private static let font = UI.font(11, .medium), wide = [Scene.Handoff.ready, .done].map { ceil(NSAttributedString(string: Editor.words($0), attributes: [.font: font]).size().width) }
  static func width(_ h: Scene.Handoff, _ full: Bool) -> CGFloat { full && h != .none ? 27 + wide[h == .ready ? 0 : 1] : 20 }
  func show(_ h: Scene.Handoff, _ f: Bool) { guard h != mark || f != full || toolTip == nil else { return }; mark = h; full = f; toolTip = Editor.words(h); setAccessibilityLabel(Editor.words(h)); needsDisplay = true }
  override func draw(_ r: NSRect) {
    let on = mark == .ready, back = on ? (pressed ? UI.brandDown : hovering ? UI.brandHover : UI.brand) : pressed ? UI.raisedDown : hovering ? UI.raisedHover : UI.panel, ink = on ? UI.onAccent : UI.ink
    back.setFill(); NSBezierPath(roundedRect: bounds, xRadius: 4, yRadius: 4).fill(); if !on { UI.line.setStroke(); NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 3.5, yRadius: 3.5).stroke() }
    if focused { let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 3, yRadius: 3); p.lineWidth = 2; (on ? UI.ink : UI.brand).setStroke(); p.stroke() }
    symbol(mark == .done ? "checkmark" : Editor.markIcon, 9, ink)?.paint(in: NSRect(x: 0, y: -2, width: 20, height: 20)); if full, mark != .none { write(toolTip ?? "", Self.font, ink, in: NSRect(x: 21, y: 0, width: bounds.width - 23, height: 16)) } }
  /// In a list Tab reaches it. On the canvas the panel has the same button.
  var keyed = false
  override var acceptsFirstResponder: Bool { keyed && takesFocus }
  override func keyDown(with e: NSEvent) { if [36, 49, 76].contains(e.keyCode) { run(self) } else { super.keyDown(with: e) } }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
  override func mouseDown(with e: NSEvent) { settle(); if press(in: bounds, { pressed = $0 }) { run(self) } }
  override func accessibilityPerformPress() -> Bool { run(self); return true }
}
