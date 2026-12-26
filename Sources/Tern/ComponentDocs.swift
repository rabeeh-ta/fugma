import AppKit
import FigCodec

/// What is written about a component: two lines of it under the name of an instance, all of it in a window, and the window where its maker writes it.
/// "Figma shows a preview of the description underneath the component / instance name. Click Show more to view the full description and link in the documentation window." https://help.figma.com/hc/en-us/articles/7938814091287
final class DocsNote: NSStackView {
  init(_ note: String, more: @escaping () -> Void) {
    super.init(frame: .zero); orientation = .vertical; alignment = .leading; spacing = 2
    let t = label(note.split(whereSeparator: \.isNewline).joined(separator: " "), 11, UI.dim); t.lineBreakMode = .byWordWrapping; t.cell?.truncatesLastVisibleLine = true; t.maximumNumberOfLines = 2; t.preferredMaxLayoutWidth = 184; t.setAccessibilityLabel("Description: " + note); t.setContentCompressionResistancePriority(.init(1), for: .horizontal)
    let b = WordButton("Show more", help: "Show the description and the link", run: more); if !note.isEmpty { addArrangedSubview(t); t.widthAnchor.constraint(equalTo: widthAnchor).isActive = true }; addArrangedSubview(b) }
  required init?(coder: NSCoder) { nil }
}
/// A word to press, without a ground of its own.
final class WordButton: Control {
  private let word: String, run: () -> Void
  init(_ w: String, help: String, run: @escaping () -> Void) { word = w; self.run = run; super.init(frame: .zero); toolTip = help; setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(w); setContentHuggingPriority(.required, for: .horizontal) }
  required init?(coder: NSCoder) { nil }
  override var acceptsFirstResponder: Bool { takesFocus }
  override var intrinsicContentSize: NSSize { NSSize(width: ceil(width(word, UI.font(11))) + 2, height: 18) }
  override func draw(_ r: NSRect) { write(word, UI.font(11), pressed ? UI.brandDown : UI.accent, in: NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height)); if hovering || focused { (focused ? UI.brand : UI.accent).setFill(); NSRect(x: 0, y: bounds.height - 3, width: bounds.width - 2, height: 1).fill() } }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
  override func mouseDown(with e: NSEvent) { guard isEnabled else { return }; settle(); if press(in: bounds, { pressed = $0 }) { run() } }
  override func keyDown(with e: NSEvent) { if [36, 49].contains(e.keyCode) { run() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { run(); return true }
}

extension Editor {
  /// The preview under the name of an instance. Nothing where nothing is written.
  func docsNote(_ n: Node) -> NSView? {
    guard let g = engine, let d = g.sync({ g.scene.documentation(n) }) else { return nil }
    let v = DocsNote(d.note) { [weak self] in guard let self, let a = asides["docs"] else { return }; SideWindow.toggle(a, self) }
    let name = g.sync { g.scene.component(of: n).map(g.scene.componentName) } ?? n.p.name ?? ""; var a = Aside("docs", name, from: v) { [weak self] in
      let t = NSTextField(wrappingLabelWithString: d.note); t.font = UI.font(11); t.textColor = UI.ink; t.isSelectable = true; t.preferredMaxLayoutWidth = 248; var out: [NSView] = d.note.isEmpty ? [] : [t]
      if !d.link.isEmpty { out.append(Button(d.link.replacingOccurrences(of: "https://", with: ""), icon: "link", .secondary, help: "Open \(d.link)") { [weak self] in self?.follow(docs: d.link) }) }; return out }
    a.wide = 280; offer(a); return v }
  /// Only a page on the web or a mail address is opened: a file could hold any other kind of link too.
  private func follow(docs s: String) { guard let u = URL(string: s), ["http", "https", "mailto"].contains(u.scheme?.lowercased() ?? "") else { say(Refusal("This link can’t be opened")); return }; NSWorkspace.shared.open(u) }

  /// The name of a component with what is written about it, and the button for the window where that is written.
  /// "Click to open the Component configuration details: Add a description for this component. Add a link to external documentation. Click anywhere outside the modal to apply changes."
  func configuration(_ n: Node) -> Group? {
    guard let g = engine, let a = g.sync({ g.scene.about(n) }) else { return nil }; let written = !a.note.isEmpty || !a.link.isEmpty
    let b = Button("", icon: "slider.horizontal.3", .ghost, help: "Component configuration") { [weak self] in guard let self, let a = asides["configuration"] else { return }; SideWindow.toggle(a, self) }; b.chosen = SideWindow.current?.aside.key == "configuration"; if written { b.setAccessibilityValue("Has a description") }
    var w = Aside("configuration", "Component configuration", from: b) { [weak self] in
      let note = NoteField(a.note, blank: "Describe what this component is for"), link = Field(icon: "link", numeric: false, help: "Link to documentation"); note.setAccessibilityLabel("Description"); note.commit = { [weak self] t in if t != a.note { self?.act { g in (try g.scene.describe(n, note: t), nil) } } }; note.grew = { SideWindow.current?.grow() }
      link.value = a.link; link.placeholder = "https://"; link.commit = { [weak self] t in let s = t.trimmingCharacters(in: .whitespaces); if s != a.link { self?.act { g in (try g.scene.describe(n, link: s.isEmpty || s.contains(":") ? s : "https://" + s), nil) } } }
      return [Setting.head("Description"), note, Setting.head("Link to documentation"), link] }
    w.wide = 268; offer(w); let name = g.sync { g.scene.componentName(n.index) }, head = label(name, 11, UI.ink, .semibold); head.lineBreakMode = .byTruncatingTail; head.toolTip = name; head.setContentCompressionResistancePriority(.init(1), for: .horizontal)
    return Group(name, docsNote(n).map { [$0] } ?? [], accessory: b, lead: head) }

  // MARK: Settings of instances inside a component
  /// The window with a box for each instance inside whose settings can stand beside those of the component.
  func exposeAside(_ n: Node, from v: NSView) -> Aside {
    var a = Aside("expose", "Expose nested instances", from: v) { [weak self] in
      guard let self, let g = engine else { return [] }; let l = g.sync { g.scene.nestedParts(n) }
      return l.map { p in let t = Toggle(p.component == p.name || p.component.isEmpty ? p.name : "\(p.name) (\(p.component))", isOn: p.shown, help: p.component); t.changed = { [weak self] on in self?.act { g in (try g.scene.expose(p.nodes, on), nil) } }; return t } }
    a.wide = 280; return a }
  /// The ones that are shown outside, each with a minus while the pointer is on it.
  func exposedRows(_ n: Node) -> [NSView] {
    guard let g = engine else { return [] }; let l = g.sync { g.scene.nestedParts(n) }.filter(\.shown); guard !l.isEmpty else { return [] }
    let t = label("Nested instances", 11, UI.dim); return [t] + l.map { p in let name = label(p.name, 11, UI.part, .medium); name.lineBreakMode = .byTruncatingTail; name.toolTip = p.component; name.setContentCompressionResistancePriority(.init(1), for: .horizontal)
      return HoverRow(name, Button("", icon: "minus", .ghost, help: "Don’t show the settings of \(p.name) here") { [weak self] in self?.act { g in (try g.scene.expose(p.nodes, false), nil) } }) } }
}

/// A round purple plus under a component set that is selected, or whose variant is.
/// "Select a component set and click just below the component set": https://help.figma.com/hc/en-us/articles/360056440594
final class SetPlus {
  private unowned let editor: Editor; private var canvas: Canvas { editor.canvas }; private var known: (node: ObjectIdentifier, revision: Int, set: Node?)?
  private(set) lazy var sign = SetSign { [weak self] in self?.editor.addVariant() }
  init(_ e: Editor) { editor = e; let was = canvas.onOverlay; canvas.onOverlay = { [weak self] in was(); self?.place() } }
  private var usable: Bool { canvas.shape == nil && !canvas.hand && !canvas.space && !canvas.inspecting && !canvas.texting && !canvas.pointing && !canvas.arranger.isDragging && !canvas.arranger.scaling && canvas.only == nil && canvas.selection.count == 1 && canvas.ghost == nil }
  private var set: Node? {
    guard let n = canvas.selected, n.p.type == "FRAME" || n.p.type == "SYMBOL", !n.insideInstance, let g = editor.engine else { return nil }; if let k = known, k.node == ObjectIdentifier(n), k.revision == editor.revision { return k.set }
    guard let s = g.brief(0.002, { () -> Node?? in .some(g.scene.isVariantSet(n) ? n : n.p.type == "SYMBOL" ? n.parent.flatMap { g.scene.isVariantSet($0) ? $0 : nil } : nil) }) else { return nil }; known = (ObjectIdentifier(n), editor.revision, s ?? nil); return s ?? nil }
  func place() {
    guard usable, let n = set else { if sign.superview != nil { sign.isHidden = true }; return }; let r = canvas.screen(n.pageFrame), side = SetSign.side, c = NSPoint(x: r.midX, y: r.maxY + (n === canvas.selected ? 44 : 20))
    guard r.width >= 24, r.height >= 16, canvas.bounds.insetBy(dx: 4, dy: 4).contains(c) else { sign.isHidden = true; return }
    if sign.superview !== canvas { canvas.addSubview(sign) }; sign.isHidden = false; sign.frame = NSRect(x: (c.x - side / 2).rounded(), y: (c.y - side / 2).rounded(), width: side, height: side) }
}
final class SetSign: Control {
  static let side: CGFloat = 24; private let run: () -> Void
  init(_ f: @escaping () -> Void) { run = f; super.init(frame: NSRect(x: 0, y: 0, width: Self.side, height: Self.side)); isHidden = true; toolTip = "Add variant"; setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel("Add variant") }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: Self.side, height: Self.side) }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
  override func draw(_ r: NSRect) {
    let o = NSBezierPath(ovalIn: bounds.insetBy(dx: 2, dy: 2)), base = NSColor(srgbRed: 0.541, green: 0.22, blue: 0.961, alpha: 1); (pressed ? base.blended(withFraction: 0.25, of: .black)! : hovering ? base.blended(withFraction: 0.12, of: .black)! : base).setFill(); o.fill()
    let c = NSPoint(x: bounds.midX, y: bounds.midY), p = NSBezierPath(); p.lineWidth = 1.5; p.lineCapStyle = .round; p.move(to: NSPoint(x: c.x - 4, y: c.y)); p.line(to: NSPoint(x: c.x + 4, y: c.y)); p.move(to: NSPoint(x: c.x, y: c.y - 4)); p.line(to: NSPoint(x: c.x, y: c.y + 4)); NSColor.white.setStroke(); p.stroke() }
  override func mouseDown(with e: NSEvent) { Tooltip.hide(); if press(in: bounds, { pressed = $0 }) { run() } }
  override func accessibilityPerformPress() -> Bool { run(); return true }
}

/// "When hovering over a property row, a light purple highlight appears around the corresponding object on canvas": https://help.figma.com/hc/en-us/articles/5579474826519
final class PropertyGlow {
  private unowned let canvas: Canvas; private let line = CAShapeLayer(); private var nodes: [Node] = []
  init(_ c: Canvas) { canvas = c; line.fillColor = nil; line.lineWidth = 2; line.strokeColor = NSColor(srgbRed: 0.78, green: 0.64, blue: 1, alpha: 1).cgColor; line.actions = ["path": NSNull(), "hidden": NSNull()]; let was = canvas.onOverlay; canvas.onOverlay = { [weak self] in was(); self?.draw() } }
  var count: Int { nodes.count }
  func show(_ l: [Node]) { nodes = l; draw() }
  private func draw() {
    guard !nodes.isEmpty else { if line.path != nil { line.path = nil }; return }; if line.superlayer == nil { canvas.layer?.addSublayer(line) }; let p = CGMutablePath()
    for n in nodes where n.p.visible != false { guard let z = n.p.size else { continue }; let l = [CGPoint.zero, CGPoint(x: z.width, y: 0), CGPoint(x: z.width, y: z.height), CGPoint(x: 0, y: z.height)].map { canvas.screen(CGRect(origin: $0.applying(n.toPage), size: .zero)).origin }; p.addLines(between: l); p.closeSubpath() }; line.path = p }
}
/// A row of settings that tells when the pointer is on it.
final class PointedRow: NSStackView {
  private let pointed: (Bool) -> Void
  init(_ v: NSView, _ f: @escaping (Bool) -> Void) { pointed = f; super.init(frame: .zero); addArrangedSubview(v); v.widthAnchor.constraint(equalTo: widthAnchor).isActive = true }
  required init?(coder: NSCoder) { nil }
  override func updateTrackingAreas() { super.updateTrackingAreas(); trackingAreas.filter { $0.owner === self }.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self)) }
  override func mouseEntered(with e: NSEvent) { pointed(true) }
  override func mouseExited(with e: NSEvent) { pointed(false) }
  override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { pointed(false) } }
}
