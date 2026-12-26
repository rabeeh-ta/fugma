import AppKit
import FigCodec

/// Working in the slots of a copy as if their layers lay on the page.
extension Editor {
  /// Runs a change. Layers that a slot shows from its component become the copy's own first, in the same step. When nothing changed, they stay as they were.
  func fill(_ l: [Node], _ g: Engine, _ f: (Engine) throws -> (Step, [Node]?)) throws -> (Step, [Node]?) {
    guard g.scene.canTake(l) else { return try f(g) }
    var nothing = false; let r = try g.scene.filling(l) { () -> (Step, [Node]?) in let r = try f(g); nothing = r.0.isEmpty; return r }
    if nothing { _ = g.scene.revert(r.0, g.archive); return (Step(), nil) }; return r }
  /// What the maker of a slot wants for layers that come into it, as a part of the same step.
  func fillSlots(_ r: (Step, [Node]?), _ g: Engine) throws -> (Step, [Node]?) {
    do { try g.scene.fillSlots(r.0) } catch { _ = g.scene.revert(r.0, g.archive); throw error }; return r }
  /// The filled slot that is selected.
  private var chosenSlot: Node? { picked.count == 1 && picked[0].isSlot && picked[0].insideInstance && picked[0].isFilled ? picked[0] : nil }
  @objc func resetSlot() { guard let n = chosenSlot else { say(Refusal("Select a slot that has its own layers")); return }; act(filling: false) { g in (try g.scene.resetSlot(n), nil) } }
  /// "Clearing a slot will remove all layers within the slot so that you can start fresh. Click More actions and choose Delete contents": https://help.figma.com/hc/en-us/articles/38231200344599
  @objc func deleteContents() { guard picked.count == 1, let n = picked.first, n.isSlot, !n.children.isEmpty else { say(Refusal("Select a slot that has layers")); return }; let l = n.children; act(on: l) { g in (try g.scene.delete(l), [n]) } }
  func slotMenu(_ n: Node, _ item: (String, Selector, String, NSEvent.ModifierFlags, Bool) -> Void) { if n.isSlot { item("Delete contents", #selector(deleteContents), "", .command, picked.count == 1 && !n.children.isEmpty) }; if n.isSlot, n.insideInstance { item("Reset slot", #selector(resetSlot), "", .command, chosenSlot != nil) } }
  func slotPanel(_ n: Node) -> Group? {
    guard n.isSlot, n.insideInstance else { return nil }
    let t = label(n.isFilled ? "This instance has its own layers here." : "Drop layers here, or change the ones it shows. The component stays as it is.", 11); t.lineBreakMode = .byWordWrapping; t.maximumNumberOfLines = 0; t.preferredMaxLayoutWidth = 184
    return Group("Slot", [t] + (n.isFilled ? [Button("Reset slot", .secondary, help: "Show what the component has here") { [weak self] in self?.resetSlot() }] : []) + [addInstances(to: n)] + limitRows(n)) }
}
