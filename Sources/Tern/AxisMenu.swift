import AppKit
import FigCodec

/// Under the styles of a variable font: how its axes are set elsewhere in this file.
enum AxisMenu {
  private final class Known { var uses: [String: [(axes: [TextStyle.Axis], count: Int)]] = [:]; var at = -1 }
  private static let known = NSMapTable<Engine, Known>.weakToStrongObjects()
  /// Looks through the file beside the window, once for each change of it at most, so the list opens at once.
  static func look(_ e: Editor, _ family: String) {
    guard let g = e.engine else { return }; let k = known.object(forKey: g) ?? Known(); known.setObject(k, forKey: g); if k.at != e.revision { k.at = e.revision } else if k.uses[family] != nil { return }
    e.helpers.beside("axes", after: 0.3, { g, pause in g.scene.axisUses(family, pause) }) { k.uses[family] = $0 } }
  static func uses(_ e: Editor, _ family: String) -> [(axes: [TextStyle.Axis], count: Int)] { e.engine.flatMap { known.object(forKey: $0)?.uses[family] } ?? [] }
  /// "Weight 450, Slant -5": what differs from how the font usually is, or everything when nothing does.
  static func title(_ a: [TextStyle.Axis], _ all: [FontAxis]) -> String {
    let l = a.compactMap { x in all.first { $0.tag == x.tag }.map { (axis: $0, value: x.value) } }, some = l.filter { abs($0.value - $0.axis.usual) > 0.01 }; return (some.isEmpty ? l : some).map { "\($0.axis.name) \(Field.text(Double($0.value)))" }.joined(separator: ", ") }
}
extension TextPanel {
  /// The styles of the font, and under them the settings of its axes that are used the most.
  func styleEntries(_ d: Dropdown, _ s: TextStyle) -> [MenuEntry] {
    guard let e = editor else { return d.entries }; let uses = AxisMenu.uses(e, s.family); guard !uses.isEmpty else { return d.entries }; let all = Fonts.axes(s)
    return d.entries + [.separator, .header("Used in this file")] + uses.map { u in
      let now = u.axes.allSatisfy { a in s.variations.first { $0.tag == a.tag }.map { abs($0.value - a.value) < 0.01 } ?? false }
      return MenuEntry(AxisMenu.title(u.axes, all), checked: now) { [weak self] in self?.change(axes: u.axes) } } }
  /// All of them at once, as one step.
  private func change(axes l: [TextStyle.Axis]) {
    guard let e = editor else { return }; let c = l.map { TextChange.axis($0.tag, $0.value) }; if let t = e.texting { t.change(c); return }; guard let n = targets else { NSSound.beep(); return }
    e.act { g in (try g.scene.recorded { for x in c { _ = try g.scene.changeTexts(n) { _ in x } } }, nil) } }
}
