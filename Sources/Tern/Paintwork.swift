import AppKit
import FigCodec

/// What is open in the right panel for the selected layers, so it stays open when the panel is made again.
final class Paintwork {
  var open: (list: PaintList, at: Int)?, effect: Int?, stop = 0, knobs: Knobs?
  weak var bar: StopBar?; var showStop: (() -> Void)?
  private var of: [Int] = []
  /// Closes everything when other layers are selected.
  func keep(_ l: [Node]) { let k = l.map(\.index); if k != of { of = k; open = nil; effect = nil; stop = 0 }; showStop = nil }
}

/// A row that opens to show its settings: a sample of what it is, its name and a short summary.
final class SampleRow: Control {
  let name: String, detail: String, sample: (NSRect) -> Void, run: () -> Void; var isOpen: Bool
  init(_ name: String, _ detail: String, open: Bool, dim: Bool = false, sample: @escaping (NSRect) -> Void, run: @escaping () -> Void) {
    self.name = name; self.detail = detail; self.sample = sample; self.run = run; isOpen = open; super.init(frame: .zero); alphaValue = dim ? 0.55 : 1
    toolTip = open ? "Close" : "Edit"; setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(detail.isEmpty ? name : "\(name) \(detail)"); setAccessibilityValue(open ? "Open" : "Closed") }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: 90, height: UI.height) }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) {
    box(pressed ? UI.fieldDown : hovering ? UI.fieldHover : UI.field, hovering ? UI.lineHover : isOpen ? UI.lineHover : UI.line, focus: showsFocus)
    sample(NSRect(x: 6, y: bounds.midY - 8, width: 16, height: 16))
    symbol(isOpen ? "chevron.up" : "chevron.down", 8, UI.dim)?.paint(in: NSRect(x: bounds.width - 19, y: 0, width: 12, height: bounds.height))
    let right = bounds.width - 22, w = detail.isEmpty ? 0 : min(width(detail, UI.font(11)) + 1, 70), full = width(name, UI.font()) + 28, fits = full + w + 6 <= right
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
  private func tools(_ main: NSView, _ l: [NSView]) -> NSStackView { main.setContentHuggingPriority(.init(1), for: .horizontal); let s = NSStackView(views: [main] + l); s.distribution = .fill; s.spacing = 2; s.setCustomSpacing(6, after: main); return s }
  private func rows(_ g: Group) { extra.addArrangedSubview(g); g.widthAnchor.constraint(equalTo: extra.widthAnchor).isActive = true }
  /// A number that is drawn while it is dragged and recorded once.
  private func number(_ n: Node, _ caption: String, _ v: CGFloat, _ range: ClosedRange<Double>, _ help: String, _ suffix: String = "", _ e: @escaping (CGFloat) -> Edit) -> Field {
    let f = Field(caption, suffix: suffix, range: range, help: help); f.value = Field.text(Double(v))
    f.commit = { [weak self] t in if let v = Double(t) { self?.apply(n, e(CGFloat(v))) } }; f.scrubbing = { [weak self] v in self?.tryOut(n, [e(CGFloat(v))]) }; f.scrubbed = { [weak self] v in self?.apply(n, e(CGFloat(v))) }; return f }
  func rebuild() { fill(canvas.selected) }

  // MARK: Effects

  func effects(_ l: [Node]) {
    guard let n = l.last else { return }; let all = l.map { $0.p.effects ?? [] }
    func look(_ e: [Effect]) -> String { e.map { "\($0.type)|\($0.offset)|\($0.radius)|\($0.spread)|\($0.visible)|\($0.color)" + EffectKnobs.mark($0) }.joined(separator: ";") }
    let same = Set(all.map(look)).count == 1, list = all.last!, types = EffectChange.order
    let add = { [weak self] (t: Int) in guard let self else { return }; work.effect = same ? list.count : 0
      if same { apply(n, .effect(.add(t))) } else { change { _ in [.effect(.clear), .effect(.add(t))] } } }
    var plus: Button!; plus = Button("", icon: "plus", .ghost, help: same ? "Add an effect" : "Replace with one effect") { MenuList.show(types.map { t in MenuEntry(EffectChange.names[t]!) { add(t) } }, from: plus.bounds, in: plus) }
    guard same else {
      let t = label("Mixed. Use + to give them all the same one.", 11); t.lineBreakMode = .byWordWrapping; t.maximumNumberOfLines = 0; t.preferredMaxLayoutWidth = 230; rows(Group("Effects", [t], accessory: plus)); return }
    rows(Group("Effects", list.enumerated().reversed().map { effect(n, $0, $1) }, accessory: plus))
  }
  private func effect(_ n: Node, _ i: Int, _ e: Effect) -> NSView {
    let known = EffectChange.names[e.type] != nil, open = work.effect == i && known, c = NSColor(e.color), t = { (v: CGFloat) in Field.text(Double(v)) }
    let head = SampleRow(EffectChange.names[e.type] ?? [7: "Noise", 8: "Glass"][e.type] ?? "Effect", e.type < 2 ? "\(t(e.offset.x)), \(t(e.offset.y)), \(t(e.radius))" : known ? EffectKnobs.brief(e) : "", open: open, dim: !e.visible, sample: { r in
      if e.type < 2 { let p = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4); Checker.draw(under: c, p, r); c.setFill(); p.fill(); UI.lineHover.setStroke(); p.stroke() } else { UI.symbol(EffectKnobs.icon(e.type), 12, UI.dim)?.paint(in: r) } }) { [weak self] in
        guard let self else { return }; if !known { say(Refusal("This effect can be hidden or removed, but not edited yet")); return }; work.effect = open ? nil : i; rebuild() }
    let bar = tools(head, [Button("", icon: e.visible ? "eye" : "eye.slash", .ghost, help: "Show or hide") { [weak self] in self?.apply(n, .effect(.visible(i, !e.visible))) },
      Button("", icon: "minus", .ghost, help: "Remove") { [weak self] in self?.work.effect = nil; self?.apply(n, .effect(.remove(i))) }])
    guard open else { return bar }
    let kind = Dropdown(help: "Kind of effect"), order = EffectChange.order; kind.items = order.map { EffectChange.names[$0]! }; kind.index = order.firstIndex(of: e.type) ?? 0; kind.pick = { [weak self] k in self?.apply(n, .effect(.kind(i, order[k]))) }
    var out: [NSView] = [bar, kind]; let blur = number(n, "B", e.radius, 0...1000, "Blur") { .effect(.radius(i, $0)) }
    if e.type < 2 {
      let f = ColorField(); f.set(c.withAlphaComponent(1), enabled: true); f.alpha.value = t(e.color[3] * 100); f.alpha.toolTip = "Opacity"
      f.pick = { [weak self] x in self?.apply(n, .effect(.color(i, Array(x.parts.prefix(3))))) }; f.preview = { [weak self] x in self?.tryOut(n, [.effect(.color(i, x.parts))]) }
      f.alpha.commit = { [weak self] t in if let v = Double(t) { self?.apply(n, .effect(.alpha(i, CGFloat(v) / 100))) } }; f.commit = { [weak self] x in self?.apply(n, .effect(.color(i, x.parts))) }
      out += [f] + [colourLink(n, e.colorLink, color: e.color) { [weak self] g in self?.apply(n, .effect(.follow(i, g))) }].compactMap { $0 } + [Group.pair(number(n, "X", e.offset.x, -1000...1000, "Across") { .effect(.offset(i, x: $0, y: nil)) }, number(n, "Y", e.offset.y, -1000...1000, "Down") { .effect(.offset(i, x: nil, y: $0)) }), Group.pair(blur, number(n, "S", e.spread, -1000...1000, Painter.spreads(n) ? "Spread" : "Spread. It shows once this frame has a fill and hides what sticks out") { .effect(.spread(i, $0)) })]
    } else { out += EffectKnobs.rows(i, e, number: { [unowned self] c, v, r, h, s, f in self.number(n, c, v, r, h, s) { .effect(f($0)) } }, send: { [weak self] in self?.apply(n, .effect($0)) }, preview: { [weak self] in self?.tryOut(n, [.effect($0)]) }) }
    return column(out)
  }

  // MARK: Gradients

  static let kinds = ["Solid", "Linear", "Radial", "Angular", "Diamond"]
  /// The menu that turns a colour into a gradient, or a gradient into another kind or a colour.
  func kindMenu(_ n: Node, _ list: PaintList, _ i: Int, _ type: Int) -> [MenuEntry] {
    Self.kinds.enumerated().map { k, t in MenuEntry(t, checked: k == type) { [weak self] in guard let self, k != type else { return }; work.open = k == 0 ? nil : (list, i); work.stop = 0; apply(n, .paint(list, .kind(i, k))) } } + [.separator, MenuEntry("Image…") { [weak self] in self?.choosePicture(n, list, i) }] }
  static func paintSample(_ p: Paint, _ r: NSRect, radius: CGFloat = 4) {
    let o = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius); Checker.draw(under: NSColor(white: 0, alpha: 0.5), o, r)
    if let g = NSGradient(colors: p.stops.map { NSColor($0.0) }, atLocations: p.stops.map(\.1), colorSpace: .sRGB) { if p.type == 1 || p.type == 0 { g.draw(in: o, angle: 0) } else { g.draw(in: o, relativeCenterPosition: .zero) } }
    UI.lineHover.setStroke(); o.lineWidth = 1; o.stroke() }
  func gradientRow(_ n: Node, _ list: PaintList, _ i: Int, _ p: Paint, _ end: [NSView]) -> NSView {
    let open = work.open.map { $0.list == list && $0.at == i } ?? false
    let head = SampleRow(Self.kinds[p.type], "", open: open, dim: !p.visible, sample: { Self.paintSample(p, $0) }) { [weak self] in guard let self else { return }; work.open = open ? nil : (list, i); work.stop = 0; rebuild() }
    let fade = number(n, "", p.opacity * 100, 0...100, "Opacity", "%") { .paint(list, .opacity(i, $0 / 100)) }; fade.widthAnchor.constraint(equalToConstant: 58).isActive = true
    let bar = tools(head, [fade] + end); bar.setCustomSpacing(6, after: fade); guard open else { return bar }
    let kind = Dropdown(help: "Kind of gradient"); kind.items = Self.kinds + ["Image…"]; kind.index = p.type; kind.pick = { [weak self] k in guard let self else { return }; if k == 5 { rebuild(); choosePicture(n, list, i); return }; if k == 0 { work.open = nil }; apply(n, .paint(list, .kind(i, k))) }
    let flip = Button("", icon: "arrow.left.arrow.right", .ghost, help: "Swap the colours around") { [weak self] in guard let self else { return }; work.stop = p.stops.count - 1 - work.stop; setStops(n, list, i, p.stops.reversed().map { ($0.0, 1 - $0.1) }) }
    let turn = Button("", icon: "rotate.right", .ghost, help: "Turn a quarter") { [weak self] in
      // A quarter about the middle of the layer, in the layer's own box.
      self?.apply(n, .paint(list, .transform(i, CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 1).concatenating(p.transform)))) }
    work.stop = min(max(work.stop, 0), p.stops.count - 1)
    let strip = StopBar(p.stops, at: work.stop), color = ColorField(), place = Field("At", suffix: "%", range: 0...100, help: "Place along the gradient"); work.bar = strip
    let less = Button("Remove", .secondary, help: "Remove this colour") { [weak self] in self?.removeStop(n, list, i) }; less.isEnabled = p.stops.count > 2
    let show = { [weak self, weak strip] in guard let self, let strip, strip.stops.indices.contains(self.work.stop) else { return }; let s = strip.stops[self.work.stop]; color.set(NSColor(s.0).withAlphaComponent(1), enabled: true); color.alpha.value = Field.text(Double(s.0[3]) * 100); place.value = Field.text(Double(s.1) * 100) }
    show(); work.showStop = show
    strip.chosen = { [weak self] k in self?.work.stop = k; show(); self?.work.knobs?.needsDisplay = true }; strip.preview = { [weak self] s in self?.tryOut(n, [.paint(list, .stops(i, s))]); show(); self?.work.knobs?.needsDisplay = true }
    strip.commit = { [weak self] s in self?.setStops(n, list, i, s) }; strip.remove = { [weak self] in self?.removeStop(n, list, i) }
    let with = { [weak self] (c: [CGFloat]) -> [([CGFloat], CGFloat)] in var s = p.stops; if let k = self?.work.stop, s.indices.contains(k) { s[k].0 = c }; return s }, now = { [weak self] in p.stops[min(self?.work.stop ?? 0, p.stops.count - 1)].0 }
    color.pick = { [weak self] x in self?.setStops(n, list, i, with(Array(x.parts.prefix(3)) + [now()[3]])) }; color.commit = { [weak self] x in self?.setStops(n, list, i, with(x.parts)) }
    color.preview = { [weak self, weak strip] x in let s = with(x.parts); strip?.stops = s; self?.tryOut(n, [.paint(list, .stops(i, s))]) }
    color.alpha.commit = { [weak self] t in if let v = Double(t) { self?.setStops(n, list, i, with(Array(now().prefix(3)) + [CGFloat(v) / 100])) } }
    place.commit = { [weak self] t in guard let self, let v = Double(t) else { return }; var s = p.stops; s[work.stop].1 = CGFloat(v) / 100; setStops(n, list, i, s) }
    place.scrubbing = { [weak self, weak strip] v in guard let self, p.stops.indices.contains(work.stop) else { return }; var s = p.stops; s[work.stop].1 = CGFloat(v) / 100; strip?.stops = s; tryOut(n, [.paint(list, .stops(i, s))]) }
    place.scrubbed = { [weak place] in place?.commit(Field.text($0)) }
    // The variable behind the chosen colour, made again when another one is chosen.
    let home = NSStackView(); home.orientation = .vertical; home.alignment = .leading; let tell = { [weak self, weak home] in guard let self, let home else { return }; let k = self.work.stop; home.arrangedSubviews.forEach { $0.removeFromSuperview() }
      if let v = colourLink(n, p.link(stop: k), color: p.stops.indices.contains(k) ? p.stops[k].0 : nil, { [weak self] g in self?.apply(n, .paint(list, .followStop(i, k, g))) }) { home.addArrangedSubview(v); v.widthAnchor.constraint(equalTo: home.widthAnchor).isActive = true } }
    tell(); let chose = strip.chosen; strip.chosen = { k in chose(k); tell() }
    return column([bar, tools(kind, [flip, turn]), strip, color, home, Group.pair(place, less)])
  }
  private func removeStop(_ n: Node, _ list: PaintList, _ i: Int) {
    var s = paints(n, list)[i].stops; guard s.count > 2, s.indices.contains(work.stop) else { NSSound.beep(); return }; s.remove(at: work.stop); work.stop = max(0, work.stop - 1); setStops(n, list, i, s) }

  // MARK: Lines

  func lineRows(_ n: Node) -> [NSView] {
    guard let g = engine else { return [] }; let c = g.sync { g.scene.caps(n.index) }, all = LineCap.allCases
    func end(_ v: Int, _ help: String, _ e: @escaping (Int) -> LineChange) -> Dropdown {
      let d = Dropdown(help: help), k = all.firstIndex { $0.rawValue == v }; d.items = all.map(\.title) + (k == nil ? ["Other"] : []); d.index = k ?? all.count; d.pick = { [weak self] i in if all.indices.contains(i) { self?.apply(n, .line(e(all[i].rawValue))) } }; return d }
    let swap = Button("", icon: "arrow.left.arrow.right", .ghost, help: "Swap the ends") { [weak self] in self?.apply(n, .line(.caps(start: c.end, end: c.start))) }
    let two = Group.pair(end(c.start, "Start of the line") { .caps(start: $0, end: nil) }, end(c.end, "End of the line") { .caps(start: nil, end: $0) }); return [tools(two, [swap])]
  }
}

/// The colours along a gradient. Press between two to add one, drag to move, pull one away or press Delete to remove it.
final class StopBar: DragControl {
  var stops: [([CGFloat], CGFloat)] { didSet { needsDisplay = true } }; var at: Int { didSet { needsDisplay = true } }
  var chosen: (Int) -> Void = { _ in }, preview: ([([CGFloat], CGFloat)]) -> Void = { _ in }, commit: ([([CGFloat], CGFloat)]) -> Void = { _ in }, remove: () -> Void = {}
  private var from = NSPoint.zero, began: [([CGFloat], CGFloat)] = [], moved = false, added = false, off = false
  init(_ s: [([CGFloat], CGFloat)], at: Int) { stops = s; self.at = at; super.init(frame: .zero); toolTip = "Click to add a colour, drag to move one"; setAccessibilityElement(true); setAccessibilityRole(.slider); setAccessibilityLabel("Colours of the gradient")
    ended = { [weak self] in guard let self else { return }; if self.off { self.off = false; self.stops = self.began; self.remove() } else if self.moved || self.added { self.commit(self.stops) }; self.moved = false; self.added = false } }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 40) }
  private var track: NSRect { NSRect(x: 9, y: 2, width: bounds.width - 18, height: 16) }
  private func x(_ v: CGFloat) -> CGFloat { track.minX + track.width * v }
  override func mouseDown(with e: NSEvent) {
    let p = convert(e.locationInWindow, from: nil); from = p; began = stops; moved = false; added = false; off = false
    if let k = stops.indices.map({ ($0, abs(x(stops[$0].1) - p.x)) }).filter({ $0.1 < 9 }).min(by: { $0.1 < $1.1 })?.0 { at = k; from.x = p.x - x(stops[k].1) }
    else { let v = min(max((p.x - track.minX) / track.width, 0), 1); var q = Paint(); q.stops = stops; stops.append((q.color(at: v), v)); at = stops.count - 1; added = true; from.x = 0 }
    chosen(at); super.mouseDown(with: e) }
  override func move(to p: NSPoint) {
    guard dragging, stops.indices.contains(at) else { return }; let v = min(max((p.x - from.x - track.minX) / track.width, 0), 1)
    if !moved, abs(v - stops[at].1) * track.width < 1.5, abs(p.y - from.y) < 20 { return }
    off = abs(p.y - bounds.midY) > 44 && began.count > 2 && !added; moved = true; stops[at].1 = v; preview(off ? stops.enumerated().filter { $0.offset != at }.map(\.element) : stops) }
  override func nudge(_ dx: CGFloat, _ dy: CGFloat) { guard stops.indices.contains(at) else { return }; began = stops; moved = true; stops[at].1 = min(max(stops[at].1 + dx, 0), 1); preview(stops) }
  override func keyDown(with e: NSEvent) { if [51, 117].contains(e.keyCode) { remove() } else { super.keyDown(with: e) } }
  override func draw(_ r: NSRect) {
    var p = Paint(); p.stops = stops.sorted { $0.1 < $1.1 }; Editor.paintSample(p, track, radius: 5)
    for (i, s) in stops.enumerated() where !(off && i == at) {
      let c = NSRect(x: x(s.1) - 7, y: 21, width: 14, height: 14), o = NSBezierPath(roundedRect: c, xRadius: 4, yRadius: 4), k = NSColor(s.0)
      let t = NSBezierPath(); t.move(to: NSPoint(x: c.midX - 4, y: c.minY + 1)); t.line(to: NSPoint(x: c.midX, y: c.minY - 4)); t.line(to: NSPoint(x: c.midX + 4, y: c.minY + 1)); (i == at ? UI.accent : UI.lineHover).setFill(); t.fill()
      NSColor.white.setFill(); o.fill(); let q = NSBezierPath(roundedRect: c.insetBy(dx: 2.5, dy: 2.5), xRadius: 2, yRadius: 2); Checker.draw(under: k, q, c); k.setFill(); q.fill(); (i == at ? UI.accent : UI.lineHover).setStroke(); o.lineWidth = i == at ? 2 : 1; o.stroke() }
  }
}
