import AppKit
import FigCodec

/// What can be done to a whole vector: making a brush of it.
extension Editor {
  /// For the menu bar, and with it for Actions.
  func vectorMenus(_ item: (String, Selector, String, NSEvent.ModifierFlags) -> Void) {
    item("Stretch brush", #selector(stretchBrush), "", .command); item("Scatter brush", #selector(scatterBrush), "", .command) }
  /// For a right click on a layer.
  func vectorMenu(_ n: Node, _ own: Bool, _ item: (String, Selector, String, NSEvent.ModifierFlags, Bool) -> Void) {
    guard picked.count == 1, hasPoints(n), let g = engine else { return }; let on = own && g.sync { g.scene.brushProblem(n) } == nil
    item("Stretch brush", #selector(stretchBrush), "", .command, on); item("Scatter brush", #selector(scatterBrush), "", .command, on) }

  @objc func stretchBrush() { makeBrush(false) }
  @objc func scatterBrush() { makeBrush(true) }
  private func makeBrush(_ scatters: Bool) {
    guard picked.count == 1, let n = canvas.selected else { say(Refusal("Select one vector layer to make a brush of")); return }; leavePoints(); var made: GUID?
    act { g in let r = try g.scene.makeBrush(n, scatters: scatters); made = r.1; return (r.0, nil) }
    guard let made, let g = engine, let b = g.sync({ g.scene.allBrushes() }).first(where: { $0.id == made }), let r = root else { return }; Toast.show("Made the brush “\(b.name)”", .done, in: r) }
}
