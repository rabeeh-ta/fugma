import AppKit
import FigCodec

/// A small picture of a layer in its frame. Each side of the frame can be held or let go.
final class HoldBox: Control {
  /// What the layer follows across and down, in the format's own numbers. nil when the selected layers differ.
  let across: Int?, down: Int?; var pick: (Int?, Int?) -> Void = { _, _ in }; private var hot: Int? { didSet { if hot != oldValue { needsDisplay = true } } }
  init(_ a: Int?, _ d: Int?) { across = a; down = d; super.init(frame: .zero); toolTip = "Press a side to hold the layer to it"; setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Sides the layer is held to") }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: 64, height: 64) }
  /// Left, right, top and bottom.
  private var held: [Bool] { [across == 0 || across == 3, across == 2 || across == 3, down == 0 || down == 3, down == 2 || down == 3] }
  /// Holding both sides stretches the layer, holding none keeps it in the middle.
  static func after(_ now: Int?, _ end: Bool) -> Int { var a = now == 0 || now == 3, b = now == 2 || now == 3; if end { b.toggle() } else { a.toggle() }; return a ? b ? 3 : 0 : b ? 2 : 1 }
  private func side(_ p: NSPoint) -> Int? { let x = p.x - bounds.midX, y = p.y - bounds.midY; return max(abs(x), abs(y)) < 12 ? nil : abs(x) > abs(y) ? x < 0 ? 0 : 1 : y < 0 ? 2 : 3 }
  override func draw(_ r: NSRect) {
    box(UI.field, UI.line, focus: false); let c = NSPoint(x: bounds.midX, y: bounds.midY), inner = NSRect(x: c.x - 11, y: c.y - 11, width: 22, height: 22), edge = bounds.width / 2 - 6
    let q = NSBezierPath(roundedRect: inner, xRadius: 3, yRadius: 3); UI.raised.setFill(); q.fill(); UI.lineHover.setStroke(); q.lineWidth = 1; q.stroke()
    for (i, on) in held.enumerated() { let d = [NSPoint(x: -1, y: 0), NSPoint(x: 1, y: 0), NSPoint(x: 0, y: -1), NSPoint(x: 0, y: 1)][i], l = NSBezierPath(); l.move(to: NSPoint(x: c.x + d.x * 13, y: c.y + d.y * 13)); l.line(to: NSPoint(x: c.x + d.x * edge, y: c.y + d.y * edge))
      l.lineWidth = on ? 2.5 : 1.5; l.lineCapStyle = .round; (on ? UI.accent : hot == i ? UI.dim : UI.lineHover).setStroke(); l.stroke() }
    // In the middle, or in proportion: a mark inside the layer.
    for (i, v) in [across, down].enumerated() where v == 1 || v == 4 { let l = NSBezierPath(), n: CGFloat = v == 1 ? 6 : 8; l.move(to: NSPoint(x: c.x - (i == 0 ? n : 0), y: c.y - (i == 0 ? 0 : n))); l.line(to: NSPoint(x: c.x + (i == 0 ? n : 0), y: c.y + (i == 0 ? 0 : n))); l.lineWidth = 2; if v == 4 { l.setLineDash([2, 2], count: 2, phase: 0) }; UI.accent.setStroke(); l.stroke() }
  }
  override func mouseMoved(with e: NSEvent) { hot = side(convert(e.locationInWindow, from: nil)) }
  override func mouseExited(with e: NSEvent) { hot = nil; super.mouseExited(with: e) }
  override func mouseDown(with e: NSEvent) { settle() }
  override func mouseUp(with e: NSEvent) { let p = convert(e.locationInWindow, from: nil); guard bounds.contains(p) else { return }
    switch side(p) { case nil: pick(1, 1); case let i?: i < 2 ? pick(Self.after(across, i == 1), nil) : pick(nil, Self.after(down, i == 3)) } }
}

extension Editor {
  private static let order = [0, 2, 3, 1, 4], names = [["Left", "Centre", "Right", "Left and right", "In proportion"], ["Top", "Middle", "Bottom", "Top and bottom", "In proportion"]]
  private func put(_ g: NSView) { extra.addArrangedSubview(g); g.widthAnchor.constraint(equalTo: extra.widthAnchor).isActive = true }
  /// A number for all selected layers that is drawn while it is dragged and recorded once.
  func amount(_ caption: String = "", icon: String? = nil, _ v: CGFloat?, _ range: ClosedRange<Double>, _ help: String, suffix: String = "", _ e: @escaping (CGFloat) -> Edit) -> Field {
    let f = Field(caption, icon: icon, suffix: suffix, range: range, help: help); if let v { f.value = Field.text(Double(v)) } else { f.isMixed = true }
    f.commit = { [weak self] t in if let v = Double(t) { self?.change { _ in [e(CGFloat(v))] } } }; f.scrubbing = { [weak self] v in guard let self, let n = canvas.selected else { return }; tryOut(n, [e(CGFloat(v))]) }; f.scrubbed = { [weak self] v in self?.change { _ in [e(CGFloat(v))] } }; return f }
  private func same<T: Equatable>(_ l: [Node], _ f: (Node) -> T) -> T? { let a = f(l[0]); return l.allSatisfy { f($0) == a } ? a : nil }

  /// What layers do when their frame changes size, whether they keep their proportions, and how round their corners go over into the sides.
  func showShape(_ l: [Node]) {
    guard !l.isEmpty else { return }; var rows: [NSView] = []
    if l.allSatisfy(\.holdable) {
      let v = [same(l) { $0.hold(0) }, same(l) { $0.hold(1) }], sides = HoldBox(v[0], v[1])
      let set = { [weak self] (a: Int?, b: Int?) in self?.change { _ in [.flow(.hold(across: a, down: b))] }; return () }; sides.pick = set
      let menus = (0...1).map { d in let m = Dropdown(help: d == 0 ? "What it follows across when the frame changes size" : "What it follows down when the frame changes size"); m.icon = d == 0 ? "arrow.left.and.right" : "arrow.up.and.down"
        m.items = Self.order.map { Self.names[d][$0 == 0 ? 0 : $0 == 1 ? 1 : $0 == 2 ? 2 : $0] }; if let x = v[d] { m.index = Self.order.firstIndex(of: x) ?? 0 } else { m.isMixed = true }
        m.pick = { i in d == 0 ? set(Self.order[i], nil) : set(nil, Self.order[i]) }; return m }
      let two = NSStackView(views: menus); two.orientation = .vertical; two.spacing = 8; two.distribution = .fillEqually; for m in menus { m.widthAnchor.constraint(equalTo: two.widthAnchor).isActive = true }
      sides.setContentHuggingPriority(.required, for: .horizontal); sides.widthAnchor.constraint(equalToConstant: 64).isActive = true; sides.heightAnchor.constraint(equalToConstant: 64).isActive = true
      let all = NSStackView(views: [sides, two]); all.spacing = 8; rows.append(all) }
    if l.allSatisfy({ !$0.insideInstance && !["TEXT", "LINE", "SECTION"].contains($0.p.type ?? "") && !$0.isGroup }) {
      let t = Toggle("Keep proportions", isOn: same(l) { $0.proportions != nil }, help: "Width and height change together"); t.changed = { [weak self] on in self?.change { _ in [.look(.locked(on))] } }; rows.append(t) }
    if !rows.isEmpty { put(Group("Resizing", rows)) }
    if l.allSatisfy({ $0.isBox && !["ELLIPSE", "SECTION"].contains($0.p.type ?? "") }), l.contains(where: { ($0.p.radii?.max() ?? 0) > 0 || ($0.p.smoothing ?? 0) > 0 }) {
      let s = same(l) { Int((($0.p.smoothing ?? 0) * 100).rounded()) }, f = amount(icon: "tern.corner", s.map { CGFloat($0) }, 0...100, "How gently corners go over into the sides. 60 is what iPhone uses", suffix: "%") { .look(.smoothing($0 / 100)) }
      put(Group("Corners", cornerRows(l, smooth: f))) }
  }
  /// Where the stroke goes and its dashes, under its width.
  func strokeRows(_ l: [Node]) -> [NSView] {
    guard l.allSatisfy({ $0.isBox || ($0.p.type == "LINE" || $0.isShape) && !$0.insideInstance }) else { return [] }; var out: [NSView] = []
    if l.allSatisfy({ $0.p.type != "LINE" }) { let s = Segmented([.init("Inside"), .init("Centre"), .init("Outside")], index: same(l) { Int($0.p.strokeSide ?? 1) }.flatMap { [1, 0, 2].firstIndex(of: $0) }, help: "Where the stroke goes"); if l.contains(where: \.p.centred) { s.isEnabled = false; s.toolTip = Refusal.centred.message }; s.pick = { [weak self] i in self?.change { _ in [.look(.side([1, 0, 2][i]))] } }; out.append(s) }
    let d = same(l) { $0.p.dash ?? [] }
    if let d, d.count > 2 {
      let f = Field(icon: "line.horizontal.3", numeric: false, help: "Lengths of dashes and gaps"); f.value = d.map { Field.text(Double($0)) }.joined(separator: ", ")
      f.commit = { [weak self] t in let v = t.split(whereSeparator: { ", ".contains($0) }).compactMap { Double($0).map { CGFloat($0) } }; self?.change { _ in [.look(.dash(v))] } }; out.append(f)
    } else {
      let on = d?.first ?? 0, off = (d?.count ?? 0) > 1 ? d![1] : on
      let a = amount(icon: "rectangle.split.3x1", d == nil ? nil : on, 0...1000, "Length of a dash. 0 is a solid line") { .look(.dash($0 > 0 ? [$0, off > 0 ? off : $0] : [])) }
      let b = amount(icon: "arrow.left.and.right", d == nil ? nil : off, 0...1000, "Gap between dashes") { .look(.dash($0 > 0 ? [on > 0 ? on : $0, $0] : [])) }; out.append(Group.pair(a, b)) }
    return out
  }
}

/// Resizing by hand that keeps to a layer's proportions and limits.
extension Arranger {
  private var one: Node? { canvas.selection.count == 1 ? canvas.selection[0] : nil }
  /// The box in proportion, or nil when its sides may change on their own. Dragging a side keeps the middle of the other two in place.
  func even(_ r: CGRect, _ f: CGRect, _ g: CGPoint, _ shift: Bool) -> CGRect? {
    guard shift || scaling || one.map({ $0.proportions != nil && $0.p.type != "TEXT" }) == true else { return nil }
    let kx = r.width / max(f.width, 1), ky = r.height / max(f.height, 1), k = g.x == 0.5 ? ky : g.y == 0.5 ? kx : max(kx, ky); return anchored(CGSize(width: f.width * k, height: f.height * k), f, g) }
  private func anchored(_ z: CGSize, _ f: CGRect, _ g: CGPoint) -> CGRect { CGRect(x: g.x == 0 ? f.maxX - z.width : g.x == 1 ? f.minX : f.midX - z.width / 2, y: g.y == 0 ? f.maxY - z.height : g.y == 1 ? f.minY : f.midY - z.height / 2, width: z.width, height: z.height) }
  /// The box kept within the layer's smallest and largest size.
  func held(_ r: CGRect, _ f: CGRect, _ g: CGPoint) -> CGRect {
    guard !scaling, let n = one, let s = canvas.engine?.scene, let z = n.p.size, z.width > 0, z.height > 0 else { return r }; let kx = f.width / z.width, ky = f.height / z.height
    let q = s.allowed(n, CGSize(width: r.width / kx, height: r.height / ky)), w = CGSize(width: q.width * kx, height: q.height * ky); if abs(w.width - r.width) < 0.001, abs(w.height - r.height) < 0.001 { return r }
    var o = anchored(w, f, g); if g.x == 0.5, w.width == r.width { o.origin.x = r.minX }; if g.y == 0.5, w.height == r.height { o.origin.y = r.minY }; return o }
}

/// The scale tool: dragging a corner or a side makes everything larger or smaller together.
final class Scaler {
  private unowned let editor: Editor; private(set) var button: Button!
  var on: Bool { editor.canvas.arranger.scaling }
  init(_ e: Editor) { editor = e
    button = Button("", icon: "arrow.up.left.and.arrow.down.right", .ghost, help: "Scale with everything in it (K)") { [weak e] in e?.scaler.use(true) }
    e.canvas.arranger.onScale = { [weak self] a, b in guard let self, a.width > 0 || a.height > 0 else { return }; let k = a.width >= a.height ? b.width / a.width : b.height / a.height; guard abs(k - 1) > 1e-6 else { return }
      run(k, CGPoint(x: (b.minX - k * a.minX) / (1 - k), y: (b.minY - k * a.minY) / (1 - k))) } }
  /// Chosen like any other tool. Nothing else about the canvas changes.
  func use(_ v: Bool) {
    if v { editor.tool() }; guard on != v else { return }; editor.canvas.arranger.scaling = v; button.chosen = v; if v { editor.moveTool.chosen = false }
    editor.canvas.drawSelection(); if !editor.picked.isEmpty { editor.fill(editor.canvas.selected) } }
  func run(_ k: CGFloat, _ about: CGPoint) {
    // The layers are read anew, so rows that were open are opened again.
    let open = editor.picked.map { editor.layers.isItemExpanded($0) }; editor.act { g in let r = try g.scene.scale(editor.picked, by: k, about: about); return (r.0, r.1) }
    if editor.picked.count == open.count { for (n, o) in zip(editor.picked, open) where o { editor.layers.expandItem(n) } } }
  func canScale(_ n: Node) -> Bool { !n.insideInstance && editor.engine?.scene.unscalable(n) == nil }
  /// The factor, typed or picked, from the top left corner.
  func show() {
    guard on, !editor.picked.isEmpty, editor.picked.allSatisfy(canScale) else { return }
    let go = { [weak self] (k: CGFloat) in if let self, let f = editor.canvas.selectionFrame { run(k, f.origin) } }
    let f = Field(icon: "multiply", range: 0.01...100, help: "Times as large"); f.value = "1"; f.commit = { t in if let v = Double(t), v != 1 { go(CGFloat(v)) } }; f.scrubbed = { go(CGFloat($0)) }
    let half = Button("Half", .secondary, help: "Half as large") { go(0.5) }, double = Button("Double", .secondary, help: "Twice as large") { go(2) }, g = Group("Scale", [f, Group.pair(half, double)])
    editor.extra.addArrangedSubview(g); g.widthAnchor.constraint(equalTo: editor.extra.widthAnchor).isActive = true }
}
