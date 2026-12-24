import AppKit
import FigCodec

/// Corners and stroke sides set one by one.
extension Editor {
  /// Whether the four corners are shown while they are all the same.
  static var cornersApart = false
  private func shared(_ l: [Node], _ i: Int, _ f: (Node) -> [CGFloat]) -> CGFloat? { let v = Set(l.map { f($0)[i] }); return v.count == 1 ? v.first : nil }
  private func radii(_ n: Node) -> [CGFloat] { n.p.radii ?? [0, 0, 0, 0] }

  /// How round each corner is, and how gently corners go over into the sides.
  func cornerRows(_ l: [Node]) -> [NSView] {
    let s = Set(l.map { Int((($0.p.smoothing ?? 0) * 100).rounded()) }), smooth = amount(icon: "tern.corner", s.count == 1 ? CGFloat(s.first!) : nil, 0...100, "Corner smoothing. 60 is what iPhone uses", suffix: "%") { .look(.smoothing($0 / 100)) }
    let f = [("arrow.up.left", "Top left corner radius"), ("arrow.up.right", "Top right corner radius"), ("arrow.down.right", "Bottom right corner radius"), ("arrow.down.left", "Bottom left corner radius")].enumerated().map { i, k in
      amount(icon: k.0, shared(l, i, radii), 0...1e5, k.1) { v in .look(.corners((0..<4).map { $0 == i ? v : nil })) } }
    for (k, x) in f.enumerated() { x.codes = Bound.corner[k] }
    return [Group.pair(f[0], f[1]), Group.pair(f[3], f[2]), Captioned("Corner smoothing", row: Group.pair(smooth, NSView()))] }

  /// Whether the less common settings of the stroke are in view.
  private static var strokeOpen = false
  /// Position and weight of the stroke, a weight for each side, and behind a button everything else.
  func strokeGroup(_ l: [Node], _ more: [NSView]) -> [NSView] {
    let w = Set(l.flatMap(\.strokeSides)), all = amount(icon: "lineweight", w.count == 1 ? w.first : nil, 0...1000, "Stroke weight") { .strokeWeight($0) }; all.codes = Bound.strokeWidth; var ends: [Button] = [], out: [NSView] = []
    if !more.isEmpty { let b = Button("", icon: "slider.horizontal.3", .ghost, help: "Advanced stroke settings") { [weak self] in Self.strokeOpen.toggle(); self?.rebuild() }; b.chosen = Self.strokeOpen; ends.append(b) }
    let square = l.allSatisfy(\.isSquare), on = Set(l.map { $0.p.sided == true })
    if square { let b = Button("", icon: "square.dashed", .ghost, help: "Individual strokes") { [weak self] in self?.change { n in [on.contains(true) ? .strokeWeight(n.strokeSides.max() ?? 1) : .look(.sides([nil, nil, nil, nil]))] } }; b.chosen = on.contains(true); ends.append(b) }
    for b in ends { b.widthAnchor.constraint(equalToConstant: 24).isActive = true; b.setContentHuggingPriority(.required, for: .horizontal) }
    let side = sideMenu(l), two = Group.pair(side ?? all, side == nil ? NSView() : all); two.setContentHuggingPriority(.init(1), for: .horizontal); let row = NSStackView(views: [two] + (ends.isEmpty ? [IconSlot()] : ends)); row.distribution = .fill; row.spacing = 4; row.setCustomSpacing(8, after: two)
    out.append(side == nil ? Captioned("Weight", row: row) : Captioned("Position", "Weight", row: row))
    if square, on.contains(true) {
      let f = [("arrow.up.to.line", "Top stroke weight"), ("arrow.right.to.line", "Right stroke weight"), ("arrow.down.to.line", "Bottom stroke weight"), ("arrow.left.to.line", "Left stroke weight")].enumerated().map { i, k in
        amount(icon: k.0, shared(l, i, \.strokeSides), 0...1000, k.1) { v in .look(.sides((0..<4).map { $0 == i ? v : nil })) } }
      for (k, x) in f.enumerated() { x.codes = Bound.sides[k] }
      out += [Group.pair(f[3], f[1]), Group.pair(f[0], f[2])] }
    return out + (Self.strokeOpen ? more : []) }

  /// Shows a number of the main fields while its label is dragged. A new size shows as an outline, as it does when an edge is dragged on the canvas.
  func preview(_ k: String, _ v: CGFloat) {
    guard picked.count == 1, let n = canvas.selected else { return }
    if k == "Width" || k == "Height" {
      guard canvas.canResize(n), let s = n.p.size, case .resize(let z)? = edits(k, v, n).first else { return }
      let to = engine?.scene.allowed(n, z) ?? z, f = n.pageFrame, wide = s.width > 0 ? f.width / s.width : 1, tall = s.height > 0 ? f.height / s.height : 1
      sizing = true; canvas.ghost = CGRect(x: f.minX, y: f.minY, width: to.width * wide, height: to.height * tall); canvas.drawSelection(); return }
    tryOut(n, edits(k, v, n)); canvas.drawSelection()
  }
}
