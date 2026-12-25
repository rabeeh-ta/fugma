import AppKit
import FigCodec

/// The names of flows on the canvas: a click selects the frame, two rename, and a drag moves the start to another frame or takes it away.
/// https://help.figma.com/hc/en-us/articles/360039823894
extension LinkMode {
  private func frame(_ s: Int) -> Node? { tops().first { $0.index == s } }
  func selectFlow(_ s: Int) { guard let n = frame(s) else { return }; picks = []; if editor.picked.count != 1 || editor.canvas.selected !== n { editor.canvas.select([n]); editor.reveal(n); editor.fill(n) }; arrows.place() }
  func renameFlow(_ s: Int) {
    guard let n = frame(s), let f = flows.first(where: { $0.screen == s }) else { return }; editor.nameTyping.begin(f.name, help: "Name of this flow", at: { [weak self] in self?.arrows.label(of: s).map { CGRect(x: $0.minX + 6, y: $0.minY, width: $0.width - 28, height: $0.height) } }) { [weak self] v in if v != f.name { self?.apply(n, .start(v)) } } }
  /// The frame that the start would move to: the one that the pointer is over, unless it is the one it has.
  func flowGoal(_ s: Int, _ p: CGPoint) -> Node? { guard let g = editor.engine, let n = tops().last(where: { $0.pageFrame.contains(p) }), n.index != s, g.sync({ g.scene.canStart(n) }) else { return nil }; return n }
  /// Dropped on a frame it starts there, off all of them it is gone.
  func carryFlow(_ s: Int, to p: CGPoint) {
    guard let n = frame(s) else { return }; if isEmpty(p) { apply(n, .start(nil)); LinkArrows.tap(); return }; guard let to = flowGoal(s, p) else { arrows.place(); return }
    editor.act { g in (try g.scene.moveStart(n, to: to), [to]) }; editor.fill(editor.canvas.selected); arrows.place(); LinkArrows.tap() }
}
