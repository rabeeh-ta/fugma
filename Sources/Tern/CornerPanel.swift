import AppKit
import FigCodec

/// Corners and stroke sides set one by one.
extension Editor {
  /// Whether the four corners are shown while they are all the same.
  static var cornersApart = false
  private func shared(_ l: [Node], _ i: Int, _ f: (Node) -> [CGFloat]) -> CGFloat? { let v = Set(l.map { f($0)[i] }); return v.count == 1 ? v.first : nil }
  private func radii(_ n: Node) -> [CGFloat] { n.p.radii ?? [0, 0, 0, 0] }

  /// How round the corners are, all together or one by one, and how gently they go over into the sides.
  func cornerRows(_ l: [Node], smooth: NSView) -> [NSView] {
    let differ = l.contains { Set(radii($0)).count > 1 }, apart = differ || Self.cornersApart
    let each = Toggle("Separate", isOn: apart, help: "Round each corner by itself")
    each.changed = { [weak self] on in guard let self else { return }; Self.cornersApart = on
      if !on, differ { change { n in [.radius(self.radii(n).max() ?? 0)] } } else { rebuild() } }
    guard apart else { return [Group.pair(smooth, each)] }
    let f = [("arrow.up.left", "Top left corner"), ("arrow.up.right", "Top right corner"), ("arrow.down.right", "Bottom right corner"), ("arrow.down.left", "Bottom left corner")].enumerated().map { i, k in
      amount(icon: k.0, shared(l, i, radii), 0...1e5, k.1) { v in .look(.corners((0..<4).map { $0 == i ? v : nil })) } }
    for (k, x) in f.enumerated() { x.codes = Bound.corner[k] }
    return [Group.pair(smooth, each), Group.pair(f[0], f[1]), Group.pair(f[3], f[2])] }

  /// The width of the stroke, for the whole outline or for each side.
  func widthRows(_ l: [Node]) -> [NSView] {
    let w = Set(l.flatMap(\.strokeSides)), all = amount("W", w.count == 1 ? w.first : nil, 0...1000, "Stroke width") { .strokeWeight($0) }; all.codes = Bound.strokeWidth
    guard l.allSatisfy(\.isSquare) else { return [all] }
    let on = Set(l.map { $0.p.sided == true }), each = Toggle("Separate", isOn: on.count == 1 ? on.first : nil, help: "A width for each side")
    each.changed = { [weak self] on in self?.change { n in [on ? .look(.sides([nil, nil, nil, nil])) : .strokeWeight(n.strokeSides.max() ?? 1)] } }
    guard on.contains(true) else { return [Group.pair(all, each)] }
    let f = [("arrow.up.to.line", "Stroke at the top"), ("arrow.right.to.line", "Stroke at the right"), ("arrow.down.to.line", "Stroke at the bottom"), ("arrow.left.to.line", "Stroke at the left")].enumerated().map { i, k in
      amount(icon: k.0, shared(l, i, \.strokeSides), 0...1000, k.1) { v in .look(.sides((0..<4).map { $0 == i ? v : nil })) } }
    for (k, x) in f.enumerated() { x.codes = Bound.sides[k] }
    return [Group.pair(all, each), Group.pair(f[3], f[1]), Group.pair(f[0], f[2])] }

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
