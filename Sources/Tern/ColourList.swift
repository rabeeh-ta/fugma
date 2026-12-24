import AppKit
import FigCodec

/// Every colour in the selection and in what is inside it, at the end of the right panel. Changing one changes it everywhere in the selection.
/// Gathered beside the window after the panel is there, so selecting never waits for it.
final class ColourList {
  private unowned let home: Helpers; private var editor: Editor { home.editor }
  static let few = 8, most = 60, layers = 20_000
  private(set) var survey: ColourSurvey?, box: Group?, all = false; private var shownFor: [ObjectIdentifier] = []
  init(_ h: Helpers) { home = h }

  func fill(_ l: [Node]) {
    let ids = l.map(ObjectIdentifier.init), old = ids == shownFor ? box : nil; if ids != shownFor { all = false }; shownFor = ids; survey = nil; box = nil
    guard l.count > 1 || l.first?.hasChildren == true, l.allSatisfy({ $0.p.type != "CANVAS" }) else { _ = home.turn("colours"); return }
    if let old { add(old) }     // the last list stays until the new one is there, or the panel would jump
    // A moment later, so that going through layers with the arrow keys doesn't start it each time.
    home.beside("colours", after: 0.12, { g, pause in g.scene.colours(in: l, most: Self.layers, apart: true, pause) }) { [weak self] s in
      guard let self, self.editor.picked.elementsEqual(l, by: ===), !self.editor.handover.inspecting else { return }; self.survey = s; self.show() }
  }
  /// The layers are the same but look different, as in another mode. The list stays as it is when no colour in it changed.
  func refresh() {
    let l = editor.picked; guard !shownFor.isEmpty, shownFor == l.map(ObjectIdentifier.init), l.count > 1 || l.first?.hasChildren == true, l.first?.p.type != "CANVAS" else { return }
    home.beside("colours", { g, pause in g.scene.colours(in: l, most: Self.layers, apart: true, pause) }) { [weak self] s in
      guard let self, self.editor.picked.elementsEqual(l, by: ===), !self.editor.handover.inspecting else { return }; let old = self.survey; self.survey = s
      if old == nil || old!.colours.count != s.colours.count || !zip(old!.colours, s.colours).allSatisfy({ $0.rgb == $1.rgb && $0.source == $1.source && $0.layers == $1.layers }) { self.show() } } }
  private func show() {
    box?.removeFromSuperview(); box = nil; guard let s = survey, s.colours.count > 1 || s.seen > editor.picked.count && !s.colours.isEmpty else { return }     // the only colour of plain layers is above already
    let l = s.colours.prefix(all ? Self.most : Self.few), n = s.colours.count; var rows: [NSView] = l.enumerated().map { row($0, $1) }
    if n > Self.few { rows.append(Button(all ? "Show fewer" : n > Self.most ? "Show the \(Self.most) most used of \(n)" : "Show all \(n)", .ghost, size: .compact, help: "Colours used in the selection") { [weak self] in guard let self else { return }; self.all.toggle(); self.show() }) }
    if s.cut { let t = label("Only the first \(Self.layers.formatted()) layers are looked at and changed.", 11); t.lineBreakMode = .byWordWrapping; t.maximumNumberOfLines = 0; t.preferredMaxLayoutWidth = 230; rows.append(t) }
    add(Group("Colours in selection", rows))
  }
  private func add(_ g: Group) { let extra = editor.extra; box = g; extra.addArrangedSubview(g); g.widthAnchor.constraint(equalTo: extra.widthAnchor).isActive = true }
  private func row(_ i: Int, _ c: ColourSurvey.Colour) -> NSView {
    let f = ColorField(); f.alpha.isHidden = true; f.set(NSColor(srgbRed: c.rgb[0], green: c.rgb[1], blue: c.rgb[2], alpha: 1), enabled: true)
    f.hex.toolTip = "Used by \(c.layers.formatted()) \(c.layers == 1 ? "layer" : "layers")"; f.spot = PickSpot(follow: { [weak self] g in self?.follow(i, g) })
    switch c.source { case .variable(let g)?: f.source = editor.tag(g, c.rgb) { [weak self] in self?.loosen(i) }; case .style(let g)?: f.source = editor.tag(g, c.rgb) { [weak self] in self?.loosen(i) }; f.source?.isStyle = true; case nil: break }
    f.pick = { [weak self] x in self?.change(i, x) }; f.commit = { [weak self] x in self?.change(i, x) }
    let count = label(c.layers.formatted(), 11); count.alignment = .right; count.setContentHuggingPriority(.required, for: .horizontal); count.toolTip = f.hex.toolTip
    let pick = Button("", icon: "scope", .ghost, help: "Select the layers with this colour") { [weak self] in guard let self, let c = self.survey?.colours[i] else { return }; self.home.pick(c.holders) }
    f.setContentHuggingPriority(.init(1), for: .horizontal); let s = NSStackView(views: [f, count, pick]); s.spacing = 6; s.distribution = .fill; return s
  }
  /// One step for all of them. Styles and variables are let go of only on these layers.
  func change(_ i: Int, _ x: NSColor) {
    guard let c = survey?.colours[i], let q = x.usingColorSpace(.sRGB) else { return }; let to = [q.redComponent, q.greenComponent, q.blueComponent]
    guard ColorField.hex(q) != ColorField.hex(NSColor(srgbRed: c.rgb[0], green: c.rgb[1], blue: c.rgb[2], alpha: 1)) else { return }
    run { try $0.recolour(c, to: to) }
  }
  private func follow(_ i: Int, _ g: GUID) { guard let c = survey?.colours[i] else { return }; run { try $0.recolour(c, follow: g) } }
  /// The same colour, but nothing decides it from outside any more.
  private func loosen(_ i: Int) { guard let c = survey?.colours[i] else { return }; run { try $0.recolour(c, to: c.rgb) } }
  private func run(_ f: (Scene) throws -> (step: Step, count: Int, stayed: [Refusal])) {
    var no: [Refusal] = []; let from = CACurrentMediaTime(); editor.act { g in let r = try f(g.scene); no = r.stayed; return (r.step, nil) }; home.times["recolour"] = (CACurrentMediaTime() - from) * 1000; home.stayed(no)
  }
}
