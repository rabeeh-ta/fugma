import AppKit
import FigCodec

/// The fills used in the selection, in the panel. A change goes to every layer that has the fill, as one step.
/// https://help.figma.com/hc/en-us/articles/360042553434
final class ColourList {
  private unowned let home: Helpers; private var editor: Editor { home.editor }
  static let few = 8, most = 60, layers = 20_000
  /// With more layers than this the canvas follows only when the pointer is let go.
  static let live = 300
  private(set) var survey: SelectionFills?, box: Group?, all = false; private var shownFor: [ObjectIdentifier] = []
  /// Which row a fill has, so that an open color window finds its row again after the fill became another one, also after undo.
  private var roles: [AnyHashable: String] = [:], given = 0, hands: [String: SelectionPaint] = [:]
  init(_ h: Helpers) { home = h }

  func fill(_ l: [Node]) {
    let ids = l.map(ObjectIdentifier.init), old = ids == shownFor ? box : nil; if ids != shownFor { all = false; roles = [:]; let gone = hands; hands = [:]; DispatchQueue.main.async { _ = gone } }; shownFor = ids; survey = nil; box = nil
    guard l.count > 1 || l.first?.hasChildren == true, l.allSatisfy({ $0.p.type != "CANVAS" }) else { _ = home.turn("colours"); return }
    if let old { add(old) }     // the last list stays until the new one is there, or the panel would jump
    // A moment later, so that going through layers with the arrow keys doesn't start it each time.
    home.beside("colours", after: 0.12, { g, pause in g.scene.fills(in: l, most: Self.layers, pause) }) { [weak self] s in
      guard let self, self.editor.picked.elementsEqual(l, by: ===), !self.editor.handover.inspecting else { return }; self.survey = s; self.show() }
  }
  /// The layers are the same but look different, as in another mode. The list stays as it is when no colour in it changed.
  func refresh() {
    let l = editor.picked; guard !shownFor.isEmpty, shownFor == l.map(ObjectIdentifier.init), l.count > 1 || l.first?.hasChildren == true, l.first?.p.type != "CANVAS" else { return }
    home.beside("colours", { g, pause in g.scene.fills(in: l, most: Self.layers, pause) }) { [weak self] s in
      guard let self, self.editor.picked.elementsEqual(l, by: ===), !self.editor.handover.inspecting else { return }; let old = self.survey; self.survey = s
      if old == nil || old!.fills.count != s.fills.count || !zip(old!.fills, s.fills).allSatisfy({ $0.id == $1.id && $0.holders.count == $1.holders.count }) { self.show() } } }
  private func show() {
    box?.removeFromSuperview(); box = nil; guard let s = survey, s.fills.count > 1 || s.seen > editor.picked.count && !s.fills.isEmpty else { return }     // the only colour of plain layers is above already
    let l = s.fills.prefix(all ? Self.most : Self.few), n = s.fills.count; var used = Set<String>(), rows: [NSView] = []
    for f in l { var role = roles[f.id] ?? ""; if role.isEmpty || !used.insert(role).inserted { given += 1; role = "selection fill \(given)"; used.insert(role) }; roles[f.id] = role; let h = hands[role] ?? SelectionPaint(self, role); h.hold(f); hands[role] = h; rows.append(row(h)) }
    if n > Self.few { rows.append(Button(all ? "Show fewer" : n > Self.most ? "Show the \(Self.most) most used of \(n)" : "Show all \(n)", .ghost, size: .compact, help: "Colors used in the selection") { [weak self] in guard let self else { return }; self.all.toggle(); self.show() }) }
    if s.cut { let t = label("Only the first \(Self.layers.formatted()) layers are looked at and changed.", 11); t.lineBreakMode = .byWordWrapping; t.maximumNumberOfLines = 0; t.preferredMaxLayoutWidth = 230; rows.append(t) }
    add(Group("Selection colors", rows))
  }
  private func add(_ g: Group) { let extra = editor.extra; box = g; extra.addArrangedSubview(g); g.widthAnchor.constraint(equalTo: extra.widthAnchor).isActive = true }

  private func row(_ h: SelectionPaint) -> NSView {
    let f = h.of!, p = f.paint, n = f.holders.count, uses = "Used by \(n.formatted()) \(n == 1 ? "layer" : "layers")", main: any Pickable & NSView; var views: [NSView] = []
    if let s = f.source {
      // The name of a variable or style stands for all of it. A click shows the libraries, and Detach is at its end.
      let r = NameTag(), full = Array(p.color.prefix(3)) + [p.opacity], id: GUID = switch s { case .variable(let g), .style(let g): g }
      var t = editor.tag(id, p.isGradient ? [] : full) { [weak h] in h?.turn(.loosen) }; if case .style = s { t?.isStyle = true }; if p.isGradient { t?.worth = "" }; if let w = t?.worth { t?.worth = [w, uses].filter { !$0.isEmpty }.joined(separator: "\n") }
      r.source = t; r.sample = { q in if p.isGradient { Editor.paintSample(p, q) } else { let o = NSBezierPath(roundedRect: q.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4); Checker.split(NSColor(full), o, q); UI.lineHover.setStroke(); o.stroke() } }
      r.spot = h.spot; r.colour = NSColor(full); r.preview = { [weak h] in h?.attempt($0) }; r.commit = { [weak h] in h?.commit($0) }; r.open = { [weak r] in if let r { PaintWindow.open(r, library: true) } }; main = r; views = [r]
    } else if p.isGradient {
      let r = SampleRow(Editor.kinds[p.type], "", open: false, folds: false, sample: { Editor.paintSample(p, $0) }) {}; r.toolTip = "Edit\n" + uses; r.spot = h.spot; r.run = { [weak r] in if let r { PaintWindow.open(r) } }
      let fade = Field("", suffix: "%", range: 0...100, help: "Opacity"); fade.value = Field.text(Double(p.opacity) * 100); fade.widthAnchor.constraint(equalToConstant: 54).isActive = true
      let put = { [weak h] (v: Double) in h?.change(.opacity(0, CGFloat(v / 100))); return }; fade.commit = { if let v = Double($0) { put(v) } }; fade.scrubbed = put; fade.scrubbing = { [weak h] in h?.attempt(.opacity(0, CGFloat($0 / 100))) }; fade.untry = { [weak h] in h?.stop() }
      main = r; views = [r, fade]
    } else {
      let r = ColorField(); r.set(NSColor(p.color).withAlphaComponent(1), enabled: true); r.alpha.value = Field.text(Double(p.opacity) * 100); r.hex.toolTip = "Color\n" + uses; r.spot = h.spot
      r.preview = { [weak h] in h?.attempt($0) }; r.commit = { [weak h] in h?.commit($0) }; r.pick = { [weak h] c in h?.change(.color(0, Array(c.parts.prefix(3)))) }; r.alpha.commit = { [weak h] in if let v = Double($0) { h?.change(.opacity(0, CGFloat(v) / 100)) } }; r.alpha.untry = { [weak h] in h?.stop() }
      main = r.swatch; views = [r] }
    if f.source == nil { let b = Button("", icon: "circle.grid.2x2", .ghost, help: p.isGradient ? "Apply styles" : "Apply styles or variables") { [weak main] in if let main { PaintWindow.open(main, library: true) } }; b.widthAnchor.constraint(equalToConstant: 24).isActive = true; views.append(b) }
    let pick = Button("", icon: "scope", .ghost, help: "Select the layers with this color") { [weak self, weak h] in if let l = h?.of?.holders { self?.home.pick(l) } }; pick.widthAnchor.constraint(equalToConstant: 24).isActive = true; views.append(pick)
    views[0].setContentHuggingPriority(.init(1), for: .horizontal); let s = NSStackView(views: views); s.distribution = .fill; s.spacing = 4; if views.count == 4 { s.setCustomSpacing(1, after: views[0]) }; return s }

  /// One step for all layers that have this fill. `new` is what the row shows then.
  func run(_ h: SelectionPaint, _ t: FillTurn, new: AnyHashable?) -> Bool {
    guard let f = h.of else { return false }; let was = roles, k = Editor.refusals, from = CACurrentMediaTime(); if let new { roles[new] = h.role }; var no: [Refusal] = []
    editor.act { g in let r = try g.scene.change(f, t, g.archive); no = r.stayed; return (r.step, nil) }; home.times["recolour"] = (CACurrentMediaTime() - from) * 1000; home.stayed(no); if k != Editor.refusals { roles = was; return false }; return true }
  func make(_ h: SelectionPaint, style name: String, _ words: String) {
    guard let f = h.of else { return }; var no: [Refusal] = []; editor.styled { g in let r = try g.scene.newStyle(name, words, for: f, g.archive); no = r.stayed; self.roles[SelectionFills.id(style: r.id)] = h.role; return (r.step, nil) }; home.stayed(no); StyleDesk.of(editor)?.read {} }
  func make(_ h: SelectionPaint, variable name: String, _ c: [CGFloat], _ stop: Int?) {
    guard let f = h.of, let a = editor.engine?.archive else { return }; editor.makeVariable(name, c, { _ in [] }, also: { s, id in _ = try s.change(f, .paint([stop.map { .followStop(0, $0, id) } ?? .follow(0, id)]), a) }) { [weak self, weak h] id in if let h, let new = h.mark(following: id, stop) { self?.roles[new] = h.role } } }
  /// The canvas shows it while it is dragged.
  func attempt(_ h: SelectionPaint, _ l: [PaintChange]) { guard let f = h.of, f.holders.count <= Self.live else { return }; editor.hands.attempt(f.holders) { g in try g.scene.change(f, .paint(l), g.archive).step } }
  func stop() { editor.hands.stop() }
  func ask<T>(_ f: (Engine) throws -> T) -> T? { guard let g = editor.engine else { return nil }; return try? g.sync { try f(g) } }
  /// For the driver.
  func change(_ i: Int, _ x: NSColor) { if let f = survey?.fills[i], let r = roles[f.id] { hands[r]?.change(.color(0, Array(x.parts.prefix(3)))) } }
}

/// One of these fills in the color window. It changes on all its layers.
final class SelectionPaint: LoosePaint {
  let plain = false, role: String; private weak var list: ColourList?; private(set) var of: SelectionFills.Fill?
  private var base: LooseFill?, now: LooseFill?
  init(_ l: ColourList, _ r: String) { list = l; role = r }
  func hold(_ f: SelectionFills.Fill) { of = f; base = nil; now = nil }
  private var own: LooseFill? { if base == nil, let f = of { base = list?.ask { $0.scene.looseFill(f) } ?? nil }; return base }
  /// As it is now, also in the middle of a drag.
  var fill: LooseFill? { now ?? own }
  var spot: PickSpot { var s = PickSpot(role: role); s.node = of?.holders.first; s.paint = (.fills, 0); s.loose = self; s.follow = { [weak self] g in self?.change(.follow(0, g)) }; s.wear = { [weak self] t in self?.turn(.wear(t)) }; return s }
  private func made(_ l: [PaintChange]) -> LooseFill? { guard let b = own, let n = of?.holders.first else { return nil }; return list?.ask { g in try l.reduce(b) { try g.scene.change($0, $1, on: n) } } }
  func change(_ c: PaintChange) { put([c]) }
  /// Which fill it becomes when it follows a variable.
  func mark(following g: GUID, _ stop: Int?) -> AnyHashable? { made([stop.map { .followStop(0, $0, g) } ?? .follow(0, g)]).flatMap { SelectionFills.id($0.paint) } }
  private func put(_ l: [PaintChange]) { guard !l.isEmpty else { stop(); return }; let new = made(l); now = nil; if list?.run(self, .paint(l), new: new.flatMap { SelectionFills.id($0.paint) }) == true { base = new } }
  func change(picture c: PictureChange) { now = nil; if list?.run(self, .picture(c), new: nil) == true { base = nil } }
  func turn(_ t: FillTurn) { now = nil; var new: AnyHashable?; switch t { case .wear(let s): new = SelectionFills.id(style: s.id); case .loosen: new = own.flatMap { f in made(f.paint.colorLink == nil ? [] : [.follow(0, nil)]) }.flatMap { SelectionFills.id($0.paint) }; default: break }; if list?.run(self, t, new: new) == true { base = nil } }
  func attempt(_ c: PaintChange) { list?.attempt(self, [c]); if case .blend = c { return }; now = made([c]) }
  /// A color with its opacity, tried or put in place. Only what differs is written, so a variable stays when just the opacity is another.
  func attempt(_ c: NSColor) { let l = parts(c); list?.attempt(self, l); now = made(l) }
  func commit(_ c: NSColor) { put(parts(c)) }
  private func parts(_ c: NSColor) -> [PaintChange] { guard let p = own?.paint else { return [] }; let q = c.parts; var l: [PaintChange] = []; if p.type != 0 || ColorField.hex(c) != ColorField.hex(NSColor(p.color)) { l.append(.color(0, Array(q.prefix(3)))) }; if abs(q[3] - p.opacity) > 0.002 { l.append(.opacity(0, q[3])) }; return l }
  func stop() { now = nil; list?.stop() }
  /// Makes a style of it, and every layer that has it wears that.
  func style(_ name: String, _ words: String) { now = nil; list?.make(self, style: name, words) }
  /// Makes a variable of its color, or of one along the gradient, and lets all of them follow that.
  func variable(_ name: String, _ c: [CGFloat], stop k: Int?) { now = nil; list?.make(self, variable: name, c, k) }
}
