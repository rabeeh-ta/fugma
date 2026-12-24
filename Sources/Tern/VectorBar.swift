import AppKit
import FigCodec

/// The small bar over the tools while the points of a shape are edited: moving and drawing points, cutting and joining the line, and leaving.
final class VectorBar: FloatingCard {
  private unowned let editor: Editor; private var move: Button!, pen: Button!, cut: Button!, join: Button!; private var bottom: NSLayoutConstraint!
  init(_ e: Editor) {
    editor = e; super.init(); isHidden = true
    move = Button("", icon: "tern.point.move", .ghost, help: "Move (V)") { [weak e] in e?.dock.use("MOVE") }; pen = Button("", icon: "pencil.tip", .ghost, help: "Pen (P)") { [weak e] in e?.dock.use("PEN") }
    cut = Button("", icon: "tern.point.cut", .ghost, help: "Cut the line at the chosen point") { [weak e] in e?.points?.open() }; join = Button("", icon: "tern.point.join", .ghost, help: "Join selection (⌘J)") { [weak e] in e?.points?.join() }
    let done = Button("", icon: "xmark", .ghost, help: "Exit vector edit mode (Esc)") { [weak e] in e?.leavePoints() }; func line() -> NSView { let v = e.edge(); v.heightAnchor.constraint(equalToConstant: 40).isActive = true; return v }
    let s = NSStackView(views: [move, pen, line(), cut, join, line(), done]); s.spacing = 8; s.translatesAutoresizingMaskIntoConstraints = false; addSubview(s)
    NSLayoutConstraint.activate([heightAnchor.constraint(equalToConstant: 40), s.centerYAnchor.constraint(equalTo: centerYAnchor), s.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8), s.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8)])
    setAccessibilityElement(true); setAccessibilityRole(.toolbar); setAccessibilityLabel("Vector tools") }
  required init?(coder: NSCoder) { nil }
  func attach(_ root: NSView, over dock: NSView) { translatesAutoresizingMaskIntoConstraints = false; root.addSubview(self, positioned: .below, relativeTo: dock); bottom = bottomAnchor.constraint(equalTo: dock.topAnchor, constant: -8); NSLayoutConstraint.activate([centerXAnchor.constraint(equalTo: dock.centerXAnchor), bottom]) }
  /// Shows while there are points, with the tool in hand chosen.
  func follow(_ p: PointEditor?) {
    guard let p else { isHidden = true; return }; move.chosen = p.tool == .move; pen.chosen = p.tool == .pen; cut.isEnabled = p.chosen.count == 1; join.isEnabled = !p.chosen.isEmpty; guard isHidden else { return }; isHidden = false
    guard !UI.calm else { return }; alphaValue = 0; NSAnimationContext.runAnimationGroup { c in c.duration = 0.12; c.timingFunction = CAMediaTimingFunction(name: .easeOut); animator().alphaValue = 1 } }
  override func scrollWheel(with e: NSEvent) { editor.canvas.scrollWheel(with: e) }
  override func magnify(with e: NSEvent) { editor.canvas.magnify(with: e) }
  func covers(_ p: NSPoint) -> Bool { !isHidden && superview != nil && bounds.contains(convert(p, from: nil)) }
}
