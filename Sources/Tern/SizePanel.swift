import AppKit
import FigCodec

/// A small picture of a layer in its frame. Each side of the frame can be held or let go.
final class HoldBox: Control {
  /// What the layer follows across and down, in the format's own numbers. nil when the selected layers differ.
  let across: Int?, down: Int?; var pick: (Int?, Int?) -> Void = { _, _ in }; private var hot: Int? { didSet { if hot != oldValue { needsDisplay = true } } }
  init(_ a: Int?, _ d: Int?) { across = a; down = d; super.init(frame: .zero); toolTip = "Click a side to hold the layer to it. Shift adds or takes away a side"; setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Constraints") }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: 88, height: 56) }
  static let order = [0, 2, 3, 1, 4], names = [["Left", "Right", "Left and right", "Center", "Scale"], ["Top", "Bottom", "Top and bottom", "Center", "Scale"]]
  /// Left, right, top and bottom.
  private var held: [Bool] { [across == 0 || across == 3, across == 2 || across == 3, down == 0 || down == 3, down == 2 || down == 3] }
  /// A side alone, or added to and taken from what is held. Letting go of the last one leaves the center.
  static func after(_ now: Int?, _ end: Bool, adding: Bool) -> Int {
    guard adding else { return end ? 2 : 0 }; var a = now == 0 || now == 3, b = now == 2 || now == 3; if end { b.toggle() } else { a.toggle() }; return a ? b ? 3 : 0 : b ? 2 : 1 }
  private func side(_ p: NSPoint) -> Int? { let x = p.x - bounds.midX, y = p.y - bounds.midY; return abs(x) < 10 && abs(y) < 8 ? nil : abs(x) / bounds.width > abs(y) / bounds.height ? x < 0 ? 0 : 1 : y < 0 ? 2 : 3 }
  override func draw(_ r: NSRect) {
    box(UI.field, nil, focus: false); let c = NSPoint(x: bounds.midX, y: bounds.midY), w = bounds.width / 2, h = bounds.height / 2
    let q = NSBezierPath(roundedRect: NSRect(x: c.x - 12, y: c.y - 8, width: 24, height: 16), xRadius: 2, yRadius: 2); UI.panel.setFill(); q.fill(); UI.lineHover.setStroke(); q.lineWidth = 1; q.stroke()
    for (i, on) in held.enumerated() { let d = [NSPoint(x: -1, y: 0), NSPoint(x: 1, y: 0), NSPoint(x: 0, y: -1), NSPoint(x: 0, y: 1)][i], a = i < 2 ? 14.0 : 10.0, b = i < 2 ? w - 5 : h - 5, l = NSBezierPath(); l.move(to: NSPoint(x: c.x + d.x * a, y: c.y + d.y * a)); l.line(to: NSPoint(x: c.x + d.x * b, y: c.y + d.y * b))
      l.lineWidth = on ? 2 : 1; l.lineCapStyle = .round; (on ? UI.brand : hot == i ? UI.ink : UI.lineHover).setStroke(); l.stroke() }
    // Center or scale: a mark inside the layer.
    for (i, v) in [across, down].enumerated() where v == 1 || v == 4 { let l = NSBezierPath(), n: CGFloat = i == 0 ? 8 : 5; l.move(to: NSPoint(x: c.x - (i == 0 ? n : 0), y: c.y - (i == 0 ? 0 : n))); l.line(to: NSPoint(x: c.x + (i == 0 ? n : 0), y: c.y + (i == 0 ? 0 : n))); l.lineWidth = 2; if v == 4 { l.setLineDash([2, 2], count: 2, phase: 0) }; UI.brand.setStroke(); l.stroke() }
  }
  override func mouseMoved(with e: NSEvent) { hot = side(convert(e.locationInWindow, from: nil)) }
  override func mouseExited(with e: NSEvent) { hot = nil; super.mouseExited(with: e) }
  override func mouseDown(with e: NSEvent) { settle() }
  override func mouseUp(with e: NSEvent) { let p = convert(e.locationInWindow, from: nil); guard bounds.contains(p) else { return }
    switch side(p) { case nil: pick(1, 1); case let i?: let more = e.modifierFlags.contains(.shift); i < 2 ? pick(Self.after(across, i == 1, adding: more), nil) : pick(nil, Self.after(down, i == 3, adding: more)) } }
}

extension Editor {
  /// A number for all selected layers that is drawn while it is dragged and recorded once.
  func amount(_ caption: String = "", icon: String? = nil, _ v: CGFloat?, _ range: ClosedRange<Double>, _ help: String, suffix: String = "", sum k: LayerNumber? = nil, _ e: @escaping (CGFloat) -> Edit) -> Field {
    let f = Field(caption, icon: icon, suffix: suffix, range: range, help: help); if let v { f.value = Field.text(Double(v)) } else { f.isMixed = true }
    if let k { f.each = sums(k) }
    f.commit = { [weak self] t in if let v = Double(t) { self?.change { _ in [e(CGFloat(v))] } } }; f.scrubbing = { [weak self] v in guard let self, let n = canvas.selected else { return }; tryOut(n, [e(CGFloat(v))]) }; f.scrubbed = { [weak self] v in self?.change { _ in [e(CGFloat(v))] } }; return f }
  private func same<T: Equatable>(_ l: [Node], _ f: (Node) -> T) -> T? { let a = f(l[0]); return l.allSatisfy { f($0) == a } ? a : nil }

  /// Inside, center or outside. nil for layers that have no sides to choose from.
  func sideMenu(_ l: [Node]) -> Dropdown? {
    guard l.allSatisfy({ $0.p.type != "LINE" && ($0.isBox || $0.isWords || $0.isShape) }) else { return nil }
    let s = Dropdown(help: "Stroke position"); s.items = ["Inside", "Center", "Outside"]; if let i = same(l, \.strokeSpot).flatMap({ [1, 0, 2].firstIndex(of: $0) }) { s.index = i } else { s.isMixed = true }
    if l.contains(where: \.p.centred) { s.isEnabled = false; s.toolTip = Refusal.centred.message }
    s.pick = { [weak self] i in self?.change { _ in [.look(.side([1, 0, 2][i]))] } }; tries(s, l) { [.look(.side([1, 0, 2][$0]))] }; return s }
  /// The dashes of the stroke.
  func strokeRows(_ l: [Node]) -> [NSView] {
    guard l.allSatisfy({ $0.isBox || $0.isWords || $0.p.type == "LINE" || $0.isShape }) else { return [] }; var out: [NSView] = []
    let d = same(l) { $0.p.dash ?? [] }, style = Dropdown(help: "Stroke style"); style.items = ["Solid", "Dashed", "Custom"]; if let d { style.index = d.allSatisfy { $0 == 0 } ? 0 : d.count > 2 ? 2 : 1 } else { style.isMixed = true }
    let dashes = { (k: Int) -> [Edit] in let a = max(d?.first ?? 0, 0) > 0 ? d![0] : 10, b = (d?.count ?? 0) > 1 ? d![1] : a; return [.look(.dash(k == 0 ? [] : k == 1 ? [a, b] : [a, b, a, b]))] }
    style.pick = { [weak self] k in self?.change { _ in dashes(k) } }; tries(style, l, edits: dashes)
    out.append(Setting("Stroke style", style, wide: 128)); if let d, d.allSatisfy({ $0 == 0 }) { return out }
    if let d, d.count > 2 {
      let f = Field("", numeric: false, help: "Lengths of dashes and gaps"); f.value = d.map { Field.text(Double($0)) }.joined(separator: ", ")
      f.commit = { [weak self] t in let v = t.split(whereSeparator: { ", ".contains($0) }).compactMap { Double($0).map { CGFloat($0) } }; self?.change { _ in [.look(.dash(v))] } }; out.append(Setting("Dashes", f, wide: 128))
    } else if d == nil {     // each keeps what isn't typed over
      out += [Setting("Dash", shared(.dash, l, 0...1000, "Length of a dash. 0 is a solid line"), wide: 128), Setting("Gap", shared(.gap, l, 0...1000, "Gap between dashes"), wide: 128)]
    } else {
      let on = d?.first ?? 0, off = (d?.count ?? 0) > 1 ? d![1] : on
      let a = amount(icon: nil, d == nil ? nil : on, 0...1000, "Length of a dash. 0 is a solid line") { .look(.dash($0 > 0 ? [$0, off > 0 ? off : $0] : [])) }
      let b = amount(icon: nil, d == nil ? nil : off, 0...1000, "Gap between dashes") { .look(.dash($0 > 0 ? [on > 0 ? on : $0, $0] : [])) }; out += [Setting("Dash", a, wide: 128), Setting("Gap", b, wide: 128)] }
    // The dashes of an open line in an instance end like the line itself.
    if l.contains(where: { n in n.insideInstance && (n.p.type == "LINE" || engine?.sync { engine!.scene.openEnds(n).isEmpty } == false) }) { return out }
    let cap = Dropdown(help: "Dash cap"); cap.items = ["None", "Round", "Square"]; if let c = same(l, { $0.p.dashCap }) { cap.index = c } else { cap.isMixed = true }; cap.pick = { [weak self] v in self?.change { _ in [.shape(.dashCap(v))] } }; tries(cap, l) { [.shape(.dashCap($0))] }; out.append(Setting("Dash cap", cap, wide: 128))
    return out
  }
}

/// Resizing by hand that keeps to a layer's proportions and limits.
extension Arranger {
  var one: Node? { canvas.selection.count == 1 ? canvas.selection[0] : nil }
  /// The box in proportion, or nil when its sides may change on their own. Dragging a side keeps the middle of the other two in place.
  func even(_ r: CGRect, _ f: CGRect, _ g: CGPoint, _ shift: Bool) -> CGRect? {
    if !shift, !scaling, NSEvent.modifierFlags.contains(.control) { return nil }     // free for this once
    guard shift || scaling || one.map({ $0.proportions != nil && !$0.sizesItself }) == true else { return nil }
    let kx = r.width / max(f.width, 1), ky = r.height / max(f.height, 1), k = g.x == 0.5 ? ky : g.y == 0.5 ? kx : max(kx, ky); return anchored(CGSize(width: f.width * k, height: f.height * k), f, g) }
  private func anchored(_ z: CGSize, _ f: CGRect, _ g: CGPoint) -> CGRect { CGRect(x: g.x == 0 ? f.maxX - z.width : g.x == 1 ? f.minX : f.midX - z.width / 2, y: g.y == 0 ? f.maxY - z.height : g.y == 1 ? f.minY : f.midY - z.height / 2, width: z.width, height: z.height) }
  /// The box kept within the layer's smallest and largest size.
  func held(_ r: CGRect, _ f: CGRect, _ g: CGPoint) -> CGRect {
    guard !scaling, let n = one, let s = canvas.engine?.scene, let z = first ?? n.p.size, z.width > 0, z.height > 0 else { return r }; let kx = f.width / z.width, ky = f.height / z.height
    let q = s.allowed(n, CGSize(width: r.width / kx, height: r.height / ky)), w = CGSize(width: q.width * kx, height: q.height * ky); if abs(w.width - r.width) < 0.001, abs(w.height - r.height) < 0.001 { return r }
    var o = anchored(w, f, g); if g.x == 0.5, w.width == r.width { o.origin.x = r.minX }; if g.y == 0.5, w.height == r.height { o.origin.y = r.minY }; return o }
}

/// The scale tool: dragging a corner or a side makes everything larger or smaller together.
final class Scaler {
  unowned let editor: Editor
  /// The point that stays while a number is typed: 0 to 2 from the left and from the top.
  var anchor = (x: 0, y: 0)
  var on: Bool { editor.canvas.arranger.scaling }
  init(_ e: Editor) { editor = e
    e.canvas.arranger.onScale = { [weak self] a, b in if let w = Arranger.scale(a, b) { self?.run(w.k, w.about) } }
    e.canvas.arranger.onScaling = { [weak self] k, about in self?.follow(k, about) } }
  /// The numbers of the panel while layers are scaled by hand.
  private func follow(_ k: CGFloat, _ about: CGPoint) {
    editor.numbers(times: k, about: about); guard let f = shown else { return }; f.times?.value = Field.text(Double(k)); f.wide?.value = Field.text(Double(f.size.width * k)); f.high?.value = Field.text(Double(f.size.height * k)) }
  struct Shown { weak var times: Field?, wide: Field?, high: Field?; let size: CGSize }
  var shown: Shown?
  /// Chosen like any other tool. Nothing else about the canvas changes.
  func use(_ v: Bool) {
    if v { editor.tool() }; guard on != v else { return }; editor.canvas.arranger.scaling = v; if v { editor.dock.show("SCALE") }
    editor.canvas.drawSelection(); if !editor.picked.isEmpty { editor.fill(editor.canvas.selected) } }
  func run(_ k: CGFloat, _ about: CGPoint) {
    // The layers are read anew, so rows that were open are opened again.
    let open = editor.picked.map { editor.layers.isItemExpanded($0) }; let sets = editor.multi.turns(editor.picked, about: about); editor.act { g in var out: [Node] = []; let s = try g.scene.recorded { for m in sets { out += try g.scene.scale(m.layers, by: k, about: m.about).1 } }; return (s, out) }
    if editor.picked.count == open.count { for (n, o) in zip(editor.picked, open) where o { editor.layers.expandItem(n) } } }
  func canScale(_ n: Node) -> Bool { n.isLoose && editor.engine?.scene.unscalable(n) == nil }
}
