import AppKit
import FigCodec

/// The small bar over the tools while the points of a shape are edited: moving and drawing points, cutting, bending and joining the line, choosing points with a lasso, and leaving.
final class VectorBar: FloatingCard {
  private unowned let editor: Editor; private var move: Button!, pen: Button!, cut: Button!, join: Button!, bend: Button!, lasso: Button!, paint: Button!, erase: Button!, build: Button!, width: Button!; let well = FillWell(); private var bottom: NSLayoutConstraint!
  init(_ e: Editor) {
    editor = e; super.init(); isHidden = true
    move = Button("", icon: "tern.point.move", .ghost, help: "Move (V)") { [weak e] in e?.dock.use("MOVE") }; pen = Button("", icon: "pencil.tip", .ghost, help: "Pen (P)") { [weak e] in e?.dock.use("PEN") }
    cut = Button("", icon: "tern.point.cut", .ghost, help: "Cut (X)") { [weak e] in e?.pointTool(.cut) }; join = Button("", icon: "tern.point.join", .ghost, help: "Join selection (⌘J)") { [weak e] in e?.points?.join() }
    bend = Button("", icon: "tern.point.bend", .ghost, help: "Bend (hold ⌘)") { [weak e] in e?.pointTool(.bend) }; lasso = Button("", icon: "tern.point.lasso", .ghost, help: "Lasso (Q)") { [weak e] in e?.pointTool(.lasso) }
    build = Button("", icon: "tern.point.build", .ghost, help: "Shape builder") { [weak e] in e?.pointTool(.build) }
    width = Button("", icon: "tern.point.width", .ghost, help: "Variable width") { [weak e] in e?.pointTool(.width) }
    erase = Button("", icon: "tern.point.erase", .ghost, help: "Eraser (⇧E)") { [weak e] in e?.pointTool(.erase) }
    paint = Button("", icon: "tern.point.paint", .ghost, help: "Paint (⇧B)") { [weak e] in e?.pointTool(.paint) }; well.isHidden = true; well.changed = { [weak e] in e?.points?.retarget() }
    let done = Button("", icon: "xmark", .ghost, help: "Exit vector edit mode (Esc)") { [weak e] in e?.leavePoints() }; func line() -> NSView { let v = e.edge(); v.heightAnchor.constraint(equalToConstant: 40).isActive = true; return v }
    let s = NSStackView(views: [move, pen, line(), width, build, cut, bend, erase, lasso, paint, well, join, line(), done]); s.spacing = 8; s.translatesAutoresizingMaskIntoConstraints = false; addSubview(s)
    NSLayoutConstraint.activate([heightAnchor.constraint(equalToConstant: 40), s.centerYAnchor.constraint(equalTo: centerYAnchor), s.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8), s.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8)])
    setAccessibilityElement(true); setAccessibilityRole(.toolbar); setAccessibilityLabel("Vector tools") }
  required init?(coder: NSCoder) { nil }
  func attach(_ root: NSView, over dock: NSView) { translatesAutoresizingMaskIntoConstraints = false; root.addSubview(self, positioned: .below, relativeTo: dock); bottom = bottomAnchor.constraint(equalTo: dock.topAnchor, constant: -8); NSLayoutConstraint.activate([centerXAnchor.constraint(equalTo: dock.centerXAnchor), bottom]) }
  /// Shows while there are points, with the tool in hand chosen.
  func follow(_ p: PointEditor?) {
    guard let p else { if well.glows { PaintWindow.current?.close() }; isHidden = true; return }; let b = p.bends; move.chosen = p.tool == .move && !b; pen.chosen = p.tool == .pen && !b; bend.chosen = b; lasso.chosen = p.tool == .lasso && !b; bend.isEnabled = p.node != nil; lasso.isEnabled = p.node != nil; cut.chosen = p.tool == .cut && !b; cut.isEnabled = p.node != nil; join.isEnabled = p.chosenCount > 0; paint.chosen = p.tool == .paint && !b; paint.isEnabled = p.node != nil; erase.chosen = p.tool == .erase && !b; erase.isEnabled = p.node != nil; build.chosen = p.tool == .build && !b; build.isEnabled = p.node != nil; width.chosen = p.tool == .width && !b; width.isEnabled = p.node != nil; if p.tool == .paint, let g = editor.engine { well.ready(g, p.node) } else if well.glows { PaintWindow.current?.close() }; if well.isHidden == (p.tool == .paint) { well.isHidden = p.tool != .paint }; guard isHidden else { return }; isHidden = false
    guard !UI.calm else { return }; alphaValue = 0; NSAnimationContext.runAnimationGroup { c in c.duration = 0.12; c.timingFunction = CAMediaTimingFunction(name: .easeOut); animator().alphaValue = 1 } }
  override func scrollWheel(with e: NSEvent) { editor.canvas.scrollWheel(with: e) }
  override func magnify(with e: NSEvent) { editor.canvas.magnify(with: e) }
  func covers(_ p: NSPoint) -> Bool { !isHidden && superview != nil && bounds.contains(convert(p, from: nil)) }
}
