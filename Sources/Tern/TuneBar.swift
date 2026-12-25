import AppKit
import FigCodec

/// A line with a knob, from nothing at the left to all of it at the right.
final class AmountSlider: DragControl {
  private(set) var value: CGFloat; var changed: (CGFloat) -> Void = { _ in }, steps: CGFloat = 100
  init(_ v: CGFloat, help: String) { value = v; super.init(frame: .zero); toolTip = help; setAccessibilityElement(true); setAccessibilityRole(.slider); setAccessibilityLabel(help); tell() }
  required init?(coder: NSCoder) { nil }
  private func tell() { needsDisplay = true; setAccessibilityValue("\(Int((value * 100).rounded()))%") }
  func set(_ v: CGFloat) { let v = min(max((v * steps).rounded() / steps, 0), 1); guard v != value else { return }; value = v; tell() }
  private func put(_ v: CGFloat) { let was = value; set(v); if value != was { changed(value) } }
  override var intrinsicContentSize: NSSize { NSSize(width: 160, height: 24) }
  private var track: NSRect { NSRect(x: 6, y: bounds.midY - 1, width: max(bounds.width - 12, 1), height: 2) }
  override func move(to p: NSPoint) { put((p.x - track.minX) / track.width) }
  override func nudge(_ dx: CGFloat, _ dy: CGFloat) { put(value + dx + dy) }
  override func accessibilityPerformIncrement() -> Bool { nudge(0.05, 0); return true }
  override func accessibilityPerformDecrement() -> Bool { nudge(-0.05, 0); return true }
  override func draw(_ r: NSRect) {
    let t = track, x = t.minX + t.width * value, l = NSBezierPath(roundedRect: t, xRadius: 1, yRadius: 1); (hovering || pressed ? UI.lineHover : UI.raisedHover).setFill(); l.fill(); UI.ink.setFill(); NSRect(x: t.minX, y: t.minY, width: x - t.minX, height: t.height).fill()
    let k = NSBezierPath(ovalIn: NSRect(x: x - 6, y: t.midY - 6, width: 12, height: 12)); NSGraphicsContext.saveGraphicsState(); let d = NSShadow(); d.shadowBlurRadius = 2; d.shadowOffset = NSSize(width: 0, height: -0.5); d.shadowColor = NSColor.black.withAlphaComponent(0.35); d.set(); NSColor.white.setFill(); k.fill(); NSGraphicsContext.restoreGraphicsState()
    if focused && byKeys || pressed { UI.brand.setStroke(); k.lineWidth = 1.5; k.stroke() } }
}

/// The small bar over the tools for making an outline simpler, or moving it outward or inward. The shape shows each change at once; the file gets it with the check or Return.
final class TuneBar: FloatingCard {
  enum Kind { case simplify, offset }
  private unowned let editor: Editor; private weak var home: Engine?; let kind: Kind, node: Node; private let base: Shape; private var what: Remake
  private var field: Field!, slider: AmountSlider?, joins: Segmented?, done: Button!
  private let side = DispatchQueue(label: "outline", qos: .userInteractive); private var working = false, wanted: Remake?, closed = false
  private(set) var points = 0
  /// What was used last, for as long as the app runs.
  private static var last: (simple: CGFloat, by: Double, round: Bool) = (0.25, 8, false)

  init(_ e: Editor, _ k: Kind, _ n: Node, _ s: Shape) {
    editor = e; home = e.engine; kind = k; node = n; base = s; what = k == .simplify ? .simplify(Self.last.simple) : .offset(Self.last.by, round: Self.last.round); points = s.net.points.count; super.init(); var parts: [NSView] = []
    let name = NSTextField(labelWithString: k == .simplify ? "Simplify" : "Offset"); name.font = UI.font(11, .medium); name.textColor = UI.ink; parts.append(name)
    if k == .simplify {
      let s = AmountSlider(Self.last.simple, help: "How simple the outline becomes"); s.changed = { [weak self] v in self?.field.value = Field.text(Double(v) * 100); self?.go(.simplify(v)) }; slider = s; parts.append(s)
      field = Field(suffix: "%", range: 0...100, help: "How simple"); field.value = Field.text(Double(Self.last.simple) * 100); let put = { [weak self] (v: Double) in self?.slider?.set(v / 100); self?.go(.simplify(v / 100)) }; field.commit = { [weak self] in if let v = Double($0) { put(v); self?.entered() } }; field.scrubbing = put; field.scrubbed = put; field.widthAnchor.constraint(equalToConstant: 56).isActive = true
    } else {
      field = Field("Amount", range: -10_000...10_000, help: "How far the outline moves. Below 0 it moves inward"); field.value = Field.text(Self.last.by); let put = { [weak self] (v: Double) in guard let self else { return }; go(.offset(v, round: joins?.index == 1)) }; field.commit = { [weak self] in if let v = Double($0) { put(v); self?.entered() } }; field.scrubbing = put; field.scrubbed = put; field.widthAnchor.constraint(equalToConstant: 112).isActive = true
      let j = Segmented([.init("Square", help: "Square corners"), .init("Round", help: "Round corners")], index: Self.last.round ? 1 : 0, help: "Join"); j.pick = { [weak self] i in guard let self, case .offset(let d, _) = what else { return }; go(.offset(d, round: i == 1)) }; joins = j }
    parts.append(field); if let joins { parts.append(joins) }
    done = Button("", icon: "checkmark", .ghost, help: "Apply (⏎)") { [weak self] in self?.apply() }; let no = Button("", icon: "xmark", .ghost, help: "Cancel (Esc)") { [weak self] in self?.close() }
    let line = e.edge(); line.heightAnchor.constraint(equalToConstant: 40).isActive = true; parts += [line, done, no]
    let s = NSStackView(views: parts); s.spacing = 8; s.translatesAutoresizingMaskIntoConstraints = false; addSubview(s)
    NSLayoutConstraint.activate([heightAnchor.constraint(equalToConstant: 40), s.centerYAnchor.constraint(equalTo: centerYAnchor), s.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), s.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8)])
    setAccessibilityElement(true); setAccessibilityRole(.toolbar); setAccessibilityLabel(k == .simplify ? "Simplify vector" : "Offset vector") }
  required init?(coder: NSCoder) { nil }
  func attach(_ root: NSView, over dock: NSView) {
    translatesAutoresizingMaskIntoConstraints = false; root.addSubview(self, positioned: .below, relativeTo: dock); NSLayoutConstraint.activate([centerXAnchor.constraint(equalTo: dock.centerXAnchor), bottomAnchor.constraint(equalTo: dock.topAnchor, constant: -8)]); go(what)
    guard !UI.calm else { return }; alphaValue = 0; NSAnimationContext.runAnimationGroup { c in c.duration = 0.12; c.timingFunction = CAMediaTimingFunction(name: .easeOut); animator().alphaValue = 1 } }
  override func scrollWheel(with e: NSEvent) { editor.canvas.scrollWheel(with: e) }
  override func magnify(with e: NSEvent) { editor.canvas.magnify(with: e) }

  /// Return in the number field also keeps the change, as it does everywhere else in the bar.
  private func entered() { if let e = NSApp.currentEvent, e.type == .keyDown, e.keyCode == 36 || e.keyCode == 76 { DispatchQueue.main.async { [weak self] in self?.apply() } } }
  /// The slider and the buttons pass on the keys they don't know.
  override func keyDown(with e: NSEvent) { if !key(e) { super.keyDown(with: e) } }

  /// Works it out beside the main thread, and only for the newest number.
  private func go(_ m: Remake) { what = m; wanted = m; if !working { work() } }
  private func work() {
    guard let m = wanted, !closed else { working = false; return }; wanted = nil; working = true; let b = base
    side.async { let r = b.remade(m), s = r.map { Settled($0.shape) }; DispatchQueue.main.async { [weak self] in self?.paint(s, r?.shape.net.points.count ?? 0) } } }
  private func paint(_ s: Settled?, _ n: Int) {
    guard !closed, let g = editor.engine, g === home else { working = false; return }
    guard editor.canvas.idle else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.008) { [weak self] in guard let self else { return }; if wanted != nil { work() } else { paint(s, n) } }; return }
    points = n; done.isEnabled = s != nil; if let s { editor.show(node, as: s, g) } else { editor.endTrial(bar: true) }; work() }

  func apply() {
    window?.makeFirstResponder(editor.canvas); guard !closed, done.isEnabled || working else { return }; let m = what, n = node, e = editor
    if case .simplify(let v) = m { Self.last.simple = v }; if case .offset(let d, let r) = m { Self.last.by = d; Self.last.round = r }
    close(); if m == .simplify(0) || m == .offset(0, round: true) || m == .offset(0, round: false) { return }; e.act { g in let r = try g.scene.remake(n, m); return (r.0, [r.1]) } }
  /// Leaves the shape as it was.
  func close() {
    guard !closed else { return }; closed = true; wanted = nil; if editor.tuning === self { editor.tuning = nil }; editor.endTrial()
    if let w = window, let v = w.firstResponder as? NSView, v.isDescendant(of: self) || (v as? NSTextView)?.delegate.map({ ($0 as? NSView)?.isDescendant(of: self) == true }) == true { w.makeFirstResponder(editor.canvas) }; Tooltip.hide(); removeFromSuperview() }
  /// Return and Escape, wherever the keyboard is.
  func key(_ e: NSEvent) -> Bool { if e.keyCode == 53 { close(); return true }; if e.keyCode == 36 || e.keyCode == 76 { apply(); return true }; return false }
  /// Another selection, another page or an undone step ends it.
  func follow(_ n: Node?) { guard n === node, editor.picked.count == 1, let g = editor.engine, g.sync({ (try? g.scene.points(of: node))?.net == base.net }) else { close(); return }; go(what) }
}

extension Editor {
  @objc func simplifyVector() { tune(.simplify) }
  @objc func offsetVector() { tune(.offset) }
  private func tune(_ k: TuneBar.Kind) {
    leavePoints(); endTrial(); guard let g = engine, let root else { return }; guard picked.count == 1, let n = canvas.selected, hasPoints(n) else { say(Refusal("Select one vector layer")); return }
    if n.insideInstance { say(Refusal("Shapes in an instance can't be changed yet")); return }; if let o = g.sync({ g.scene.obstacle(n) ?? (g.scene.isRough(n) ? .rough : nil) }) { say(o); return }
    guard let s = g.sync({ try? g.scene.points(of: n) }) else { return }; if k == .offset, !s.isClosed { say(Refusal("Only closed shapes can be offset")); return }
    let b = TuneBar(self, k, n, s); tuning = b; b.attach(root, over: dock) }
  /// Shows a layer with other points. `endTrial` puts it back.
  func show(_ n: Node, as s: Settled, _ g: Engine) {
    if trial?.node !== n { endTrial(bar: true); trial = (n, g.sync { g.scene.state(n) }) }; guard let was = trial?.old else { return }; let before = area(n); g.preview(n, s, on: was.place ?? .identity); canvas.invalidate([before, area(n)]) }
  @objc func splitVector() { leavePoints(); let l = picked; act { g in let r = try g.scene.split(l); return (r.0, r.1) } }
}
