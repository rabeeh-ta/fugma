import AppKit
import FigCodec

/// One width for a border, or one per side.
extension Editor {
  /// The sides of a border stay in view once someone asked for them.
  private static var apart = false
  /// The width of a stroke: one number, or one per side.
  func borderWidths(_ n: Node, _ one: NSView) -> [NSView] {
    guard n.hasSides else { return [one] }; let split = n.p.sided == true || Self.apart, w = n.borders
    let b = Button("", icon: split ? "square" : "square.dashed", .ghost, help: split ? "One width for all sides" : "A width for each side") { [weak self] in guard let self else { return }; Self.apart = !split; if split, n.p.sided == true { apply(n, .strokeWeight(w.max() ?? 1)) } else { rebuild() } }
    guard split else { one.setContentHuggingPriority(.init(1), for: .horizontal); let s = NSStackView(views: [one, b]); s.distribution = .fill; s.spacing = 4; return [s] }
    func side(_ i: Int, _ cap: String, _ name: String) -> Field { let f = Field(cap, range: 0...1000, help: "Border \(name)"), e = { (v: Double) in Edit.look(.sides((0..<4).map { $0 == i ? CGFloat(v) : nil })) }; f.value = Field.text(Double(w[i])); f.codes = Bound.sides[i]
      f.commit = { [weak self] t in if let v = Double(t) { self?.apply(n, e(v)) } }; f.scrubbing = { [weak self] v in self?.tryOut(n, [e(v)]) }; f.scrubbed = { [weak self] v in self?.apply(n, e(v)) }; return f }
    let l = Group.pair(side(3, "L", "left"), side(1, "R", "right")), t = Group.pair(side(0, "T", "top"), side(2, "B", "bottom")), s = NSStackView(views: [t, b]); s.distribution = .fill; s.spacing = 4; t.setContentHuggingPriority(.init(1), for: .horizontal)
    let low = NSStackView(views: [l, NSView()]); low.distribution = .fill; low.spacing = 4; low.arrangedSubviews[1].widthAnchor.constraint(equalToConstant: 30).isActive = true; l.setContentHuggingPriority(.init(1), for: .horizontal); return [s, low] }
}
