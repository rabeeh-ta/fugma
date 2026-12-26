import AppKit
import FigCodec

/// Component copies in the window: what differs from the component, taking it back, going to the component, and detaching.
extension Editor {
  /// Copies that were built again since the last drawing, as areas to redraw.
  func fresher() -> [CGRect] {
    guard let g = engine else { return [] }; let page = canvas.page
    return g.sync { watch(g); if !g.scene.waiting.isEmpty { keepUp() }; let l = g.scene.renewed.filter { $0.root != nil && $0.root === page && !$0.rect.isNull }.map { g.painter.affected($0.rect) }; g.scene.renewed = []; return l }
  }
  private var copies: [Node] { picked.filter { $0.p.type == "INSTANCE" } }

  func copyPanel(_ n: Node) {
    inspector.again()
    guard n.insideInstance || n.p.type == "INSTANCE", let g = engine else { return }
    let (d, main) = g.sync { (g.scene.differences(n), g.scene.component(of: n).map(g.scene.componentName)) }
    if n.p.type == "INSTANCE" { inspector.add(Group(main ?? "", (docsNote(n).map { [$0] } ?? []) + (g.sync { g.scene.canRestore(n) } ? [Button("Restore component", icon: "arrow.uturn.backward", .secondary, help: "Bring the deleted main component back") { [weak self] in self?.restoreMain() }] : []) + settings(n, g) + limitRows(n), lead: partName([n], main))) }
    if let s = slotPanel(n) { inspector.add(s) }
    guard !d.isEmpty else { return }; let whole = n.insideInstance && n.p.type != "INSTANCE", most = 20
    // The name of a property keeps its letters: "Reset [slot name] property" (38231200344599).
    func words(_ x: Difference) -> String {
      if x.isProperty { return "Reset \(x.what) property" }; let t = "Reset " + x.what.lowercased(), name = x.layer.split(whereSeparator: \.isNewline).joined(separator: " "); if name.isEmpty || whole { return t }
      return t + " of " + (name.count > 28 ? String(name.prefix(27)) + "…" : name) }
    inspector.resets { [weak self] in
      var l = [MenuEntry("Reset all changes") { self?.takeBack(n, d) }, MenuEntry.separator]; for x in d.prefix(most) { l.append(MenuEntry(words(x)) { self?.takeBack(n, [x]) }) }
      if d.count > most { l.append(.header("And \(d.count - most) more")) }; return l }
  }
  /// Lights up the layers that a property of an instance is about, and the instance itself for a variant property.
  func glow(_ n: Node, _ id: GUID?, _ on: Bool) { guard on, let g = engine else { propertyGlow?.show([]); return }; propertyGlow?.show(id.map { i in g.sync { g.scene.layers(under: i, in: n) } } ?? [n]) }
  func takeBack(_ n: Node, _ d: [Difference]) { act(filling: false) { g in (try g.scene.reset(n, d), nil) } }

  func componentMenu(_ n: Node, _ item: (String, Selector, String, NSEvent.ModifierFlags, Bool) -> Void) {
    makingMenu(n, item); workMenu(n, item); slotMenu(n, item); partMenu(n, item)
    guard n.insideInstance || n.p.type == "INSTANCE", let g = engine else { return }
    let all = picked.filter { $0.insideInstance || $0.p.type == "INSTANCE" }, differs = all.count > 40 || g.sync { (all.isEmpty ? [n] : all).contains { !g.scene.differences($0).isEmpty } }
    if n.p.type == "INSTANCE" || n.nearest != nil, picked.count == 1, g.sync({ g.scene.canRestore(n) }) { item("Restore main component", #selector(restoreMain), "", .command, true) } else { item("Go to main component", #selector(goToMain), "", .command, true) }; item("Reset all changes", #selector(resetCopies), "", .command, differs)
    item("Detach instance", #selector(detachCopies), "b", [.command, .option], n.p.type == "INSTANCE")
  }
  @objc func restoreMain() {
    guard let n = canvas.selected, n.p.type == "INSTANCE" else { say(Refusal("Select an instance first")); return }; var back: Int?
    act { g in let r = try g.scene.restore(mainOf: n); back = r.index; return (r.step, nil) }; if let i = back { leave(copy: n); browser.visit(i) } }
  @objc func goToMain() {
    guard let g = engine, let n = canvas.selected, let c = n.p.type == "INSTANCE" ? n : n.nearest else { say(Refusal("Select an instance first")); return }
    guard let i = g.sync({ g.scene.component(of: c) }) else { say(Refusal("The main component isn't in this file")); return }
    switch g.sync({ g.scene.mainPlace(i) }) {
    case .page(let i): leave(copy: n); browser.visit(i)
    case .library: say(Refusal("The main component is in another file"))
    case .deleted: say(Refusal("The main component was deleted")) }
  }
  @objc func resetCopies() {
    let l = picked.filter { $0.insideInstance || $0.p.type == "INSTANCE" }; guard !l.isEmpty else { say(Refusal("Select an instance first")); return }
    act(filling: false) { g in (try g.scene.reset(l), nil) }
  }
  @objc func detachCopies() { let l = copies; act { g in let (s, n) = try g.scene.detach(l); return (s, n) } }
}
