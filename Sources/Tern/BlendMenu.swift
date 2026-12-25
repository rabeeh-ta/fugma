import AppKit
import FigCodec

/// The list of ways to blend, the same for layers, paints and effects. While the pointer or the arrow keys rest on one, the canvas shows it.
enum BlendMenu {
  /// `now`: the ones in use, several when layers differ. `pass`: with Pass through, which only layers can have.
  static func entries(_ now: Set<Int>, pass: Bool = false, tries: @escaping (Int) -> Void, pick: @escaping (Int) -> Void) -> [MenuEntry] {
    func entry(_ i: Int, _ t: String) -> MenuEntry { var m = MenuEntry(t, checked: now == [i]) { pick(i) }; m.tries = { tries(i) }; return m }
    return (pass ? [entry(0, "Pass through")] : []) + Array(Blend.groups.map { $0.map { entry($0.id, $0.name) } }.joined(separator: [.separator])) }
  /// The button for one effect. nil for kinds that can't have a blend mode.
  static func button(_ i: Int, _ e: Effect, tries: @escaping (EffectChange) -> Void, untry: @escaping () -> Void, send: @escaping (EffectChange) -> Void) -> Button? {
    guard EffectChange.canBlend(e.type) else { return nil }
    var b: Button!; b = Button("", icon: "drop", .ghost, help: "Apply blend mode" + (e.blend > 1 ? ": \(Blend.name(e.blend))" : "")) {
      MenuList.show(entries([max(e.blend, 1)], tries: { tries(.blend(i, $0)) }, pick: { if $0 != max(e.blend, 1) { send(.blend(i, $0)) } }), from: b.bounds, in: b, untry: untry) }
    b.chosen = e.blend > 1; return b }
}
extension MenuList {
  /// A list whose entries show on the canvas what they would do. `untry` takes that back, also when the list closes.
  @discardableResult static func show(_ entries: [MenuEntry], from r: NSRect, in v: NSView, search: Bool = false, untry: @escaping () -> Void) -> MenuList? {
    let m = show(entries, from: r, in: v, search: search, onClose: untry); m?.rows.untry = untry; return m }
}
