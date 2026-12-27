import AppKit
import FigCodec

/// What is open in the right panel for the selected layers, so it stays open when the panel is made again.
final class Paintwork {
  var open: (list: PaintList, at: Int)?, stop = 0, knobs: Knobs?
  /// The effect whose settings are in the window beside the panel.
  var effect: Int? { SideWindow.current.flatMap { $0.aside.key.hasPrefix("effect ") ? Int($0.aside.key.dropFirst(7)) : nil } }
  /// What is highlighted, see PanelRow.
  var rows: RowPick?
  weak var bar: StopBar?; var showStop: (() -> Void)?
  private var of: [Int] = []
  /// Closes everything when other layers are selected.
  func keep(_ l: [Node]) { let k = l.map(\.index); if k != of { of = k; open = nil; stop = 0; rows = nil }; showStop = nil; PaintWindow.current?.check() }
}

/// A row that opens to show its settings: a sample of what it is, its name and a short summary.
final class SampleRow: Control, Pickable {
  let name: String, detail: String, folds: Bool; var sample: (NSRect) -> Void, run: () -> Void, isOpen: Bool
  /// Where the picker it opens belongs. Only for rows of paints, which don't fold out.
  var spot = PickSpot(); var source: ColourTag? { nil }; var chosen: NSColor { .white }; var sees: Bool { true }
  var glows = false { didSet { needsDisplay = true } }
  func show(picked c: NSColor) {}
  func finish(picked c: NSColor, from old: NSColor) {}
  override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil, !folds { PaintWindow.current?.lost(self) } }
  init(_ name: String, _ detail: String, open: Bool, dim: Bool = false, folds: Bool = true, sample: @escaping (NSRect) -> Void, run: @escaping () -> Void) {
    self.name = name; self.detail = detail; self.folds = folds; self.sample = sample; self.run = run; isOpen = open; super.init(frame: .zero); alphaValue = dim ? 0.55 : 1
    toolTip = folds && open ? "Close" : "Edit"; setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(detail.isEmpty ? name : "\(name) \(detail)"); if folds { setAccessibilityValue(open ? "Open" : "Closed") } }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: 90, height: UI.height) }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) {
    box(pressed || glows ? UI.fieldDown : hovering ? UI.fieldHover : UI.field, isOpen || glows ? UI.line : nil, focus: focused)
    sample(NSRect(x: 6, y: bounds.midY - 8, width: 16, height: 16))
    if folds { symbol(isOpen ? "chevron.up" : "chevron.down", 8, UI.dim)?.paint(in: NSRect(x: bounds.width - 19, y: 0, width: 12, height: bounds.height)) }
    let right = bounds.width - (folds ? 22 : 8), w = detail.isEmpty ? 0 : min(width(detail, UI.font(11)) + 1, 70), full = width(name, UI.font()) + 28, fits = full + w + 6 <= right
    write(name, UI.font(), UI.ink, in: NSRect(x: 28, y: 0, width: right - 28 - (fits ? w + 4 : 0), height: bounds.height)); if fits { write(detail, UI.font(11), UI.dim, in: NSRect(x: right - w, y: 0, width: w, height: bounds.height), .right) }
  }
  override func mouseDown(with e: NSEvent) { pressed = true }
  override func mouseUp(with e: NSEvent) { pressed = false; if bounds.contains(convert(e.locationInWindow, from: nil)) { run() } }
  override func keyDown(with e: NSEvent) { if [36, 49].contains(e.keyCode) { run() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { run(); return true }
}

extension Editor {
  /// Rows under one another, as wide as the panel.
  private func column(_ v: [NSView]) -> NSStackView { let s = NSStackView(views: v); s.orientation = .vertical; s.alignment = .leading; s.spacing = 8; for x in v { x.widthAnchor.constraint(equalTo: s.widthAnchor).isActive = true }; return s }
  private func tools(_ main: NSView, _ l: [NSView]) -> NSStackView { main.setContentHuggingPriority(.init(1), for: .horizontal); let s = NSStackView(views: [main] + l); s.distribution = .fill; s.spacing = 4; return s }
  private func rows(_ g: Group) { extra.addArrangedSubview(g); g.widthAnchor.constraint(equalTo: extra.widthAnchor).isActive = true }
  /// A number that is drawn while it is dragged and recorded once.
  private func number(_ n: Node, _ caption: String, _ v: CGFloat, _ range: ClosedRange<Double>, _ help: String, _ suffix: String = "", _ e: @escaping (CGFloat) -> Edit) -> Field {
    let f = Field(caption, suffix: suffix, range: range, help: help); f.value = Field.text(Double(v))
    f.commit = { [weak self] t in if let v = Double(t) { self?.apply(n, e(CGFloat(v))) } }; f.scrubbing = { [weak self] v in self?.tryOut(n, [e(CGFloat(v))]) }; f.scrubbed = { [weak self] v in self?.apply(n, e(CGFloat(v))) }; return f }
  /// The same for a number of an effect, which a variable can decide.
  private func knob(_ n: Node, _ i: Int, _ x: Effect, _ q: EffectNumber, _ caption: String, _ v: CGFloat, _ range: ClosedRange<Double>, _ help: String, _ suffix: String = "", _ c: @escaping (CGFloat) -> EffectChange) -> Field {
    let f = number(n, caption, v, range, help, suffix) { .effect(c($0)) }; wire(f, q, x, at: n) { [weak self] g in self?.apply(n, .effect(.bind(i, q, g))) }; return f }
  func rebuild() { fill(canvas.selected) }
  /// The layers a row about paints or effects speaks for: all that are selected.
  func meant(_ n: Node) -> [Node] { picked.count > 1 && picked.contains { $0 === n } ? picked : [n] }

  // MARK: Effects

  func effects(_ l: [Node]) {
    guard let n = l.last else { return }; let all = l.map { $0.p.effects ?? [] }
    func look(_ e: [Effect]) -> String { e.map { "\($0.type)|\($0.offset)|\($0.radius)|\($0.spread)|\($0.visible)|\($0.color)|\($0.blend)" + EffectKnobs.mark($0) }.joined(separator: ";") }
    let same = Set(all.map(look)).count == 1, list = all.last!, types = EffectChange.order
    let plus = Button("", icon: "plus", .ghost, help: same ? "Add an effect" : "Replace with one effect") { [weak self] in guard let self else { return }; let t = types.first { !same || EffectChange.fits($0, list) } ?? 1
      if same { apply(n, .effect(.add(t))) } else { change { _ in [.effect(.clear), .effect(.add(t))] } } }
    guard same else {
      let t = label("Click + to replace mixed content", 11); t.lineBreakMode = .byWordWrapping; t.maximumNumberOfLines = 0; t.preferredMaxLayoutWidth = 180; rows(Group("Effects", inSpace(l) + [t], accessory: styling(.effect, plus))); return }
    let space = inSpace(l); if let l = stylePanel?.rows(.effect) { rows(Group("Effects", space + l, accessory: styling(.effect, plus))); return }
    rows(Group("Effects", space + list.enumerated().reversed().map { effect(n, $0, $1) }, accessory: styling(.effect, plus)))
  }
  /// 3D transform and perspective, to read only: the layer is drawn flat, and this says so. Many layers at once aren't looked through.
  func inSpace(_ l: [Node]) -> [NSView] {
    guard l.count <= 50, let g = engine else { return [] }; let all = g.sync { l.map(g.scene.inSpace) }; guard let s = all.first, !s.isEmpty, all.allSatisfy({ $0 == s }) else { return [] }
    func row(_ title: String, _ icon: String, _ on: Bool) -> NSView {
      let kind = Dropdown(help: "\(title), which can’t be changed here yet"), mark = Button("", icon: icon, .ghost, help: "\(title), which can’t be changed here yet") {}; kind.items = [title]; kind.isEnabled = false; mark.isEnabled = false; kind.alphaValue = 0.5; var l: [NSView] = [mark, kind]
      if !on { let off = Button("", icon: "eye.slash", .ghost, help: "Hidden") {}; off.isEnabled = false; l.append(off) }; for b in l where b !== kind { b.widthAnchor.constraint(equalToConstant: 24).isActive = true }; kind.setContentHuggingPriority(.init(1), for: .horizontal); let r = NSStackView(views: l); r.distribution = .fill; r.spacing = 4
      r.setAccessibilityElement(true); r.setAccessibilityRole(.group); r.setAccessibilityLabel(on ? title : "\(title), hidden"); return r }
    var out: [NSView] = []; if s.turned { out.append(row("3D transform", "tern.space", s.shown)) }; if s.perspective { out.append(row("Perspective", "tern.perspective", s.looks)) }; if s.keeps { out.append(row("Keep nested layers 3D", "tern.space", true)) }
    // Switched off it is flat in Figma as well.
    guard s.turned && s.shown || s.perspective && s.looks || s.keeps else { return out }
    let t = label(l.count > 1 ? "Fugma shows these layers flat for now" : "Fugma shows this layer flat for now", 11); t.lineBreakMode = .byWordWrapping; t.maximumNumberOfLines = 0; t.preferredMaxLayoutWidth = 200; t.toolTip = "The 3D settings stay in the file as they are"; return out + [t] }
  /// "Applying a glass effect to a layer automatically changes the layer's fill opacity to 20%": https://help.figma.com/hc/en-us/articles/38456797147415. A fill that lets something through already stays.
  private func glass(_ n: Node, _ i: Int) {
    endTrial(); let l = picked.count > 1 && picked.contains { $0 === n } ? picked : multi.mates(n); act(on: l) { g in
      (try g.scene.change(l.map { k in (k, [.effect(.kind(i, 8))] + (k.p.fills ?? []).enumerated().filter { $0.element.visible && $0.element.opacity > 0.999 }.map { .paint(.fills, .opacity($0.offset, 0.2)) }) }), nil) } }
  private func effect(_ n: Node, _ i: Int, _ e: Effect) -> NSView {
    let known = EffectChange.names[e.type] != nil, title = EffectChange.names[e.type] ?? [7: "Noise", 8: "Glass", 9: "Shader"][e.type] ?? "Effect", order = EffectChange.order, kind = Dropdown(help: "Effect type")
    if known { kind.items = order.map { EffectChange.names[$0]! }; kind.index = order.firstIndex(of: e.type) ?? 0; kind.pick = { [weak self] k in if order[k] == 8 { self?.glass(n, i) } else { self?.apply(n, .effect(.kind(i, order[k]))) } }; tries(kind, meant(n)) { [.effect(.kind(i, order[$0]))] }
      // Kinds this layer has as many of as it can are gray.
      let rest = (n.p.effects ?? []).enumerated().filter { $0.offset != i }.map(\.element); kind.custom = { [weak kind] in guard let kind else { return [] }; return zip(kind.entries, order).map { e, t in var e = e; e.enabled = EffectChange.fits(t, rest); return e } } } else { kind.items = [title]; kind.isEnabled = false }
    let mix = { [weak self] in BlendMenu.button(i, e, tries: { c in guard let self, let g = self.engine else { return }; let l = self.meant(n); self.hands.attempt(l) { _ in try g.scene.change(l.map { ($0, [.effect(c)]) }) } }, untry: { self?.hands.stop() }, send: { self?.apply(n, .effect($0)) }) }
    let open = opener(EffectKnobs.icon(e.type), "Effect settings", "effect \(i)", title, more: mix() == nil ? nil : { mix()! }) { [weak self] in self?.effectRows(n, i, e) ?? [] }; open.isEnabled = known; kind.alphaValue = e.visible && known ? 1 : 0.5
    let see = Button("", icon: e.visible ? "eye" : "eye.slash", .ghost, help: e.visible ? "Hide" : "Show") { [weak self] in self?.apply(n, .effect(.visible(i, !e.visible))) }
    let gone = Button("", icon: "minus", .ghost, help: "Remove") { [weak self] in self?.apply(n, .effect(.remove(i))) }
    for b in [open, see, gone] { b.widthAnchor.constraint(equalToConstant: 24).isActive = true }; kind.setContentHuggingPriority(.init(1), for: .horizontal)
    let s = PanelRow(views: [open, kind, see, gone]).seat(.effect, i, self); s.distribution = .fill; s.spacing = 4; return s }
  /// The settings of one effect, for the window beside the panel.
  private func effectRows(_ n: Node, _ i: Int, _ e: Effect) -> [NSView] {
    guard e.type < 2 else { return EffectKnobs.rows(i, e, number: { [unowned self] q, c, v, r, h, s, f in knob(n, i, e, q, c, v, r, h, s, f) }, send: { [weak self] in self?.apply(n, .effect($0)) }, preview: { [weak self] in self?.tryOut(n, [.effect($0)]) }) }
    let c = NSColor(e.color), f = ColorField(); f.set(c.withAlphaComponent(1), enabled: true); f.alpha.value = Field.text(Double(e.color[3] * 100)); f.alpha.toolTip = "Opacity"
    f.pick = { [weak self] x in self?.apply(n, .effect(.color(i, Array(x.parts.prefix(3))))) }; f.preview = { [weak self] x in self?.tryOut(n, [.effect(.color(i, x.parts))]) }
    f.alpha.commit = { [weak self] t in if let v = Double(t) { self?.apply(n, .effect(.alpha(i, CGFloat(v) / 100))) } }; f.commit = { [weak self] x in self?.apply(n, .effect(.color(i, x.parts))) }
    f.spot = PickSpot(role: "effect \(i)", node: n, follow: { [weak self] g in self?.apply(n, .effect(.follow(i, g))) }); f.source = tag(e.colorLink, e.color) { [weak self] in self?.apply(n, .effect(.follow(i, nil))) }
    func row(_ t: String, _ v: NSView) -> Setting { Setting(t, v, wide: v is ColorField ? 144 : 128) }
    return [row("Position", knob(n, i, e, .x, "X", e.offset.x, -1000...1000, "Across") { .offset(i, x: $0, y: nil) }), row("", knob(n, i, e, .y, "Y", e.offset.y, -1000...1000, "Down") { .offset(i, x: nil, y: $0) }), row("Blur", knob(n, i, e, .blur, "", e.radius, 0...1000, "Blur") { .radius(i, $0) }),
      row("Spread", knob(n, i, e, .spread, "", e.spread, -1000...1000, Painter.spreads(n) ? "Spread" : "Spread. It shows once this frame has a fill and hides what sticks out") { .spread(i, $0) }), row("Color", f)] + (e.type == 1 ? [Self.behind(e.behind) { [weak self] v in self?.apply(n, .effect(.behind(i, v))) }] : []) }
  static func behind(_ on: Bool, _ f: @escaping (Bool) -> Void) -> Toggle { let t = Toggle("Show behind transparent areas", isOn: on, help: "Shows the shadow through parts of the layer that are see-through"); t.changed = f; return t }

  // MARK: Gradients

  static let kinds = ["Solid", "Linear", "Radial", "Angular", "Diamond"]
  static func paintSample(_ p: Paint, _ r: NSRect, radius: CGFloat = 4) {
    let o = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius); Checker.draw(under: NSColor(white: 0, alpha: 0.5), o, r)
    if let g = NSGradient(colors: p.stops.map { NSColor($0.0).seen }, atLocations: p.stops.map(\.1), colorSpace: Desk.profile(of: NSView.focusView) == .p3 ? .displayP3 : .sRGB) { if p.type == 1 || p.type == 0 { g.draw(in: o, angle: 0) } else { g.draw(in: o, relativeCenterPosition: .zero) } }
    UI.lineHover.setStroke(); o.lineWidth = 1; o.stroke() }
  // MARK: Lines

  func lineRows(_ n: Node) -> [NSView] {
    // The ends of a line belong to the component.
    guard let g = engine, !n.insideInstance else { return [] }; let c = g.sync { g.scene.caps(n.index) }; return [endPair(n, c.start, c.end, meant(n)) { .line(.caps(start: $0, end: $1)) }] }
}

/// The colours along a gradient. Press between two to add one, drag to move, pull one away or press Delete to remove it.
final class StopBar: DragControl {
  var stops: [([CGFloat], CGFloat)] { didSet { needsDisplay = true } }; var at: Int { didSet { needsDisplay = true } }
  var chosen: (Int) -> Void = { _ in }, preview: ([([CGFloat], CGFloat)]) -> Void = { _ in }, commit: ([([CGFloat], CGFloat)]) -> Void = { _ in }, remove: () -> Void = {}, twice: () -> Void = {}
  private var from = NSPoint.zero, began: [([CGFloat], CGFloat)] = [], moved = false, added = false, off = false
  init(_ s: [([CGFloat], CGFloat)], at: Int) { stops = s; self.at = at; super.init(frame: .zero); toolTip = "Click to add a color, drag to move one"; setAccessibilityElement(true); setAccessibilityRole(.slider); setAccessibilityLabel("Colors of the gradient")
    ended = { [weak self] in guard let self else { return }; if self.off { self.off = false; self.stops = self.began; self.remove() } else if self.moved || self.added { self.commit(self.stops) }; self.moved = false; self.added = false } }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 48) }
  private var track: NSRect { NSRect(x: 12, y: 16, width: bounds.width - 24, height: 32) }
  private func x(_ v: CGFloat) -> CGFloat { track.minX + track.width * v }
  override func mouseDown(with e: NSEvent) {
    let p = convert(e.locationInWindow, from: nil); from = p; began = stops; moved = false; added = false; off = false
    if let k = stops.indices.map({ ($0, abs(x(stops[$0].1) - p.x)) }).filter({ $0.1 < 11 }).min(by: { $0.1 < $1.1 })?.0 { at = k; from.x = p.x - x(stops[k].1) }
    else { let v = min(max((p.x - track.minX) / track.width, 0), 1); var q = Paint(); q.stops = stops; stops.append((q.color(at: v), v)); at = stops.count - 1; added = true; from.x = 0 }
    chosen(at); if e.clickCount == 2, !added { twice(); return }; super.mouseDown(with: e) }
  override func move(to p: NSPoint) {
    guard dragging, stops.indices.contains(at) else { return }; let v = min(max((p.x - from.x - track.minX) / track.width, 0), 1)
    if !moved, abs(v - stops[at].1) * track.width < 1.5, abs(p.y - from.y) < 20 { return }
    off = abs(p.y - bounds.midY) > 44 && began.count > 2 && !added; moved = true; stops[at].1 = v; preview(off ? stops.enumerated().filter { $0.offset != at }.map(\.element) : stops) }
  override func nudge(_ dx: CGFloat, _ dy: CGFloat) { guard stops.indices.contains(at) else { return }; began = stops; moved = true; stops[at].1 = min(max(stops[at].1 + dx, 0), 1); preview(stops) }
  override func keyDown(with e: NSEvent) { if [51, 117].contains(e.keyCode) { remove() } else { super.keyDown(with: e) } }
  override func draw(_ r: NSRect) {
    var p = Paint(); p.stops = stops.sorted { $0.1 < $1.1 }; Editor.paintSample(p, track, radius: UI.radius); if focused { let o = NSBezierPath(roundedRect: track.insetBy(dx: -1, dy: -1), xRadius: UI.radius + 1, yRadius: UI.radius + 1); UI.brand.setStroke(); o.lineWidth = 1.5; o.stroke() }
    for i in stops.indices.filter({ $0 != at }) + (stops.indices.contains(at) ? [at] : []) where !(off && i == at) {
      let s = stops[i], c = NSRect(x: x(s.1) - 11, y: 1, width: 22, height: 22), o = NSBezierPath(roundedRect: c, xRadius: 5, yRadius: 5), k = NSColor(s.0).seen, t = NSBezierPath(); t.move(to: NSPoint(x: c.midX - 6, y: c.maxY - 1)); t.line(to: NSPoint(x: c.midX, y: c.maxY + 5)); t.line(to: NSPoint(x: c.midX + 6, y: c.maxY - 1)); t.close()
      NSGraphicsContext.saveGraphicsState(); let d = NSShadow(); d.shadowBlurRadius = 2; d.shadowOffset = NSSize(width: 0, height: -0.5); d.shadowColor = NSColor.black.withAlphaComponent(0.3); d.set(); (i == at ? UI.brand : UI.thumb).setFill(); let all = NSBezierPath(); all.append(o); all.append(t); all.windingRule = .nonZero; all.fill(); NSGraphicsContext.restoreGraphicsState()
      let w = c.insetBy(dx: 4, dy: 4), q = NSBezierPath(roundedRect: w, xRadius: 2, yRadius: 2); Checker.draw(under: k, q, w); k.setFill(); q.fill(); (i == at ? NSColor.white : UI.line).setStroke(); q.lineWidth = 1; q.stroke() }
  }
}
