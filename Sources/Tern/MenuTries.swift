import AppKit
import FigCodec

/// Menus that show on the canvas what a choice would do, before it is made. Nothing of that is written: it is gone when the pointer leaves, the list closes or something is chosen.
extension Editor {
  /// Every entry of a menu is tried on these layers. `change` is what choosing it does, so both always do the same. nil for an entry that does nothing.
  func tries(_ d: Dropdown, _ l: [Node], _ change: @escaping (Engine, Int) throws -> Step?) {
    d.tries = { [weak self] i in self?.hands.attempt(l) { g in try change(g, i) ?? Step() } }; d.untry = { [weak self] in self?.hands.stop() } }
  func tries(_ d: Dropdown, _ l: [Node], edits: @escaping (Int) -> [Edit]) {
    tries(d, l) { g, i in let e = edits(i); return e.isEmpty ? nil : try g.scene.change(l.map { ($0, e) }) } }
  /// The same for a row of pictures side by side, while the pointer rests on one that isn't chosen.
  func tries(_ s: Segmented, _ l: [Node], edits: @escaping (Int) -> [Edit]) {
    var turn = 0
    s.looked = { [weak self, weak s] in turn += 1; let t = turn
      guard let i = s?.hot, i != s?.index else { self?.hands.stop(); return }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self, weak s] in guard let self, let s, t == turn, s.hot == i, s.index != i, s.window != nil else { return }; hands.attempt(l) { g in try g.scene.change(l.map { ($0, edits(i)) }) } } } }
}
