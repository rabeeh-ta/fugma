import AppKit
import FigCodec

/// Behind the name of a layer that has a mode of its own: the picture of modes and the name of that mode. With several, pointing at it lists them.
/// https://help.figma.com/hc/en-us/articles/15343816063383
final class ModeTag: NSView {
  private var name = "", more = 0; private var plain: NSLayoutConstraint!, tied: [NSLayoutConstraint] = []; private static let most: CGFloat = 96
  private static let font = UI.font(10)
  /// Every mode with its collection, for whoever points at the tag.
  private(set) var told = ""; private var area: NSTrackingArea?
  init() { super.init(frame: .zero); translatesAutoresizingMaskIntoConstraints = false; isHidden = true; setAccessibilityElement(true); setAccessibilityRole(.staticText); for a in [NSLayoutConstraint.Orientation.horizontal] { setContentHuggingPriority(.required, for: a); setContentCompressionResistancePriority(.required, for: a) } }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  private var words: String { name + (more > 0 ? " +\(more)" : "") }
  override var intrinsicContentSize: NSSize { isHidden ? .zero : NSSize(width: min(Self.most, 20 + ceil(NSAttributedString(string: words, attributes: [.font: Self.font]).size().width) + 5), height: 16) }
  /// Between the name and what stands at the end of the row. `rest`: the constraint that lets the name reach up to there.
  func stand(after t: NSView, before s: NSView, instead rest: NSLayoutConstraint) {
    plain = rest; tied = [leadingAnchor.constraint(equalTo: t.trailingAnchor, constant: 4), trailingAnchor.constraint(lessThanOrEqualTo: s.leadingAnchor, constant: -4)]; heightAnchor.constraint(equalToConstant: 16).isActive = true }
  func show(_ l: [(home: String, mode: String)]) {
    let on = !l.isEmpty, was = (name, more, isHidden); name = l.first?.mode ?? ""; more = max(l.count - 1, 0); told = l.map { "\($0.home): \($0.mode)" }.joined(separator: "\n"); setAccessibilityLabel(on ? "Mode " + l.map(\.mode).joined(separator: ", ") : nil)
    guard was != (name, more, !on) else { return }; isHidden = !on
    if on { plain.isActive = false; NSLayoutConstraint.activate(tied) } else { NSLayoutConstraint.deactivate(tied); plain.isActive = true }; invalidateIntrinsicContentSize(); needsDisplay = true }
  // Presses go to the row, so it has to look for the pointer itself.
  override func updateTrackingAreas() { super.updateTrackingAreas(); if let a = area { removeTrackingArea(a) }; let a = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self); area = a; addTrackingArea(a) }
  override func mouseEntered(with e: NSEvent) { if !isHidden { Tooltip.schedule(told, for: bounds, in: self) } }
  override func mouseExited(with e: NSEvent) { Tooltip.hide() }
  /// A press on it means the row.
  override func hitTest(_ p: NSPoint) -> NSView? { nil }
  override func draw(_ r: NSRect) {
    let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4); UI.line.setStroke(); p.stroke(); UI.symbol("tern.modes", 10, UI.dim)?.paint(in: NSRect(x: 2, y: 0, width: 16, height: bounds.height))
    let cut = NSMutableParagraphStyle(); cut.lineBreakMode = .byTruncatingTail; let t = NSAttributedString(string: words, attributes: [.font: Self.font, .foregroundColor: UI.dim, .paragraphStyle: cut]), h = ceil(t.size().height); t.draw(in: NSRect(x: 19, y: ((bounds.height - h) / 2).rounded(), width: bounds.width - 22, height: h)) }
}
