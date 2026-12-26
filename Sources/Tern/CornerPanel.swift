import AppKit
import FigCodec

/// Corners and stroke sides set one by one.
extension Editor {
  private func shared(_ l: [Node], _ i: Int, _ f: (Node) -> [CGFloat]) -> CGFloat? { let v = Set(l.map { f($0)[i] }); return v.count == 1 ? v.first : nil }
  private func radii(_ n: Node) -> [CGFloat] { n.p.radii ?? [0, 0, 0, 0] }

  /// How round each corner is, and how gently corners go over into the sides, for the window beside the panel.
  func cornerRows(_ l: [Node]) -> [NSView] {
    let s = Set(l.map { Int((($0.p.smoothing ?? 0) * 100).rounded()) }), smooth = amount(icon: "tern.corner", s.count == 1 ? CGFloat(s.first!) : nil, 0...100, "Corner smoothing. 60 is what iPhone uses", suffix: "%", sum: .smoothing) { .look(.smoothing($0 / 100)) }
    let f = [("arrow.up.left", "Top left corner radius"), ("arrow.up.right", "Top right corner radius"), ("arrow.down.right", "Bottom right corner radius"), ("arrow.down.left", "Bottom left corner radius")].enumerated().map { i, k in
      amount(icon: k.0, shared(l, i, radii), 0...1e5, k.1, sum: .corner(i)) { v in .look(.corners((0..<4).map { $0 == i ? v : nil })) } }
    for (k, x) in f.enumerated() { x.codes = Bound.corner[k] }; wire(f, l)
    let bar = SmoothBar(s.count == 1 ? CGFloat(s.first!) / 100 : nil, { [weak self] v in self?.hands.attempt(l) { g in try g.scene.change(l.map { ($0, [.look(.smoothing(v))]) }) } }) { [weak self] v in self?.change { _ in [.look(.smoothing(v))] } }
    return [Group.pair(f[0], f[1]), Group.pair(f[3], f[2]), SideLine(), Setting("Corner smoothing", smooth, wide: 72), bar] }

  /// Position and weight of the stroke, a weight for each side, `more` under them, and behind a button everything else.
  func strokeGroup(_ l: [Node], _ more: [NSView] = []) -> [NSView] {
    // With one side only, the weight is that side's.
    let w = Set(l.flatMap(\.strokeSides)), way = StrokeSide.of(l), one = way?.place
    let all = one.map { i in amount(icon: "lineweight", shared(l, i, \.strokeSides), 0...1000, "Stroke weight", sum: .side(i)) { v in .look(.sides((0..<4).map { $0 == i ? v : nil })) } } ?? amount(icon: "lineweight", w.count == 1 ? w.first : nil, 0...1000, "Stroke weight", sum: .stroke) { .strokeWeight($0) }; all.codes = one.map { Bound.sides[$0] } ?? Bound.strokeWidth; var ends: [Button] = [], out: [NSView] = []
    if hasStrokeSettings(l) { ends.append(opener("slider.horizontal.3", "Advanced stroke settings", "stroke", "Stroke settings") { [weak self] in self?.strokeSettings(l) ?? [] }) }
    let square = l.allSatisfy(\.isSquare), on = Set(l.map { $0.p.sided == true })
    if square { ends.append(sideButton(l)) }
    for b in ends { b.widthAnchor.constraint(equalToConstant: 24).isActive = true; b.setContentHuggingPriority(.required, for: .horizontal) }
    let side = sideMenu(l), two = Group.pair(side ?? all, side == nil ? NSView() : all); two.setContentHuggingPriority(.init(1), for: .horizontal); let row = NSStackView(views: [two] + (ends.isEmpty ? [IconSlot()] : ends)); row.distribution = .fill; row.spacing = 4; row.setCustomSpacing(8, after: two)
    out.append(side == nil ? Captioned("Weight", row: row) : Captioned("Position", "Weight", row: row))
    if square, on.contains(true), one == nil {
      let f = [("arrow.up.to.line", "Top stroke weight"), ("arrow.right.to.line", "Right stroke weight"), ("arrow.down.to.line", "Bottom stroke weight"), ("arrow.left.to.line", "Left stroke weight")].enumerated().map { i, k in
        amount(icon: k.0, shared(l, i, \.strokeSides), 0...1000, k.1, sum: .side(i)) { v in .look(.sides((0..<4).map { $0 == i ? v : nil })) } }
      for (k, x) in f.enumerated() { x.codes = Bound.sides[k] }
      out += [Group.pair(f[3], f[1]), Group.pair(f[0], f[2])] }
    return out + more }

  /// The numbers at the top of the panel while something is dragged. `d`: how far a picture of the layers has gone, and into which frame they would go. `k`: how much larger it is, around a point of the page.
  func numbers(except k: String? = nil, by d: CGPoint = .zero, into home: Node? = nil, times s: CGFloat = 1, about c: CGPoint = .zero) {
    let l = picked; guard !l.isEmpty, l.count <= 300, !fields.isEmpty else { return }
    func set(_ w: String, _ v: (Node) -> Double) { guard w != k, let f = fields[w] else { return }; let a = Set(l.map { Field.text(v($0)) }); if a.count == 1 { if f.value != a.first! || f.isMixed { f.isMixed = false; f.value = a.first! } } else if !f.isMixed { f.value = ""; f.isMixed = true } }
    func place(_ n: Node) -> CGPoint { let t = n.framed; if d == .zero && home == nil && s == 1 { return CGPoint(x: t.tx, y: t.ty) }; let o = CGPoint.zero.applying(n.toPage); return CGPoint(x: c.x + (o.x - c.x) * s + d.x, y: c.y + (o.y - c.y) * s + d.y).applying((home ?? n.holder?.frame ?? n.parent)?.toPage.inverted() ?? .identity) }
    set("X") { Double(place($0).x) }; set("Y") { Double(place($0).y) }; set("Width") { Double(($0.p.size?.width ?? 0) * s) }; set("Height") { Double(($0.p.size?.height ?? 0) * s) }; set("Rotation") { angle($0.framed) } }
  /// Tries a number of the main fields while its label is dragged.
  func preview(_ k: String, _ v: CGFloat) {
    guard let n = canvas.selected else { return }; if k == "Opacity" || k == "Radius" { tryOut(n, edits(k, v, n)); canvas.drawSelection(); return }
    // Places and sizes are changed for real while the number is dragged, so what is inside and around goes along.
    guard n.isLoose else { return }; let l = picked; hands.attempt(l, tuning: k) { [unowned self] g in try g.scene.change(l.map { ($0, edits(k, v, $0)) }) }
  }
}
