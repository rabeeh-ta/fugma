import AppKit
import FigCodec

/// Component copies in the window: what differs from the component, taking it back, going to the component, and detaching.
extension Editor {
  /// Copies that were built again since the last drawing, as areas to redraw.
  func fresher() -> [CGRect] {
    guard let g = engine else { return [] }; let page = canvas.page
    return g.sync { g.scene.shown = page; if g.scene.held == nil { g.scene.held = { [weak self] h in guard let self else { return false }; return self.layers.isItemExpanded(h) || self.picked.contains { $0.outer === h } }; g.scene.near = { [weak self] in self.map { $0.canvas.visiblePage.insetBy(dx: -200, dy: -200) } ?? .infinite } }; if !g.scene.waiting.isEmpty { keepUp() }; let l = g.scene.renewed.filter { $0.root != nil && $0.root === page && !$0.rect.isNull }.map { g.painter.affected($0.rect) }; g.scene.renewed = []; return l }
  }
  private var copies: [Node] { picked.filter { $0.p.type == "INSTANCE" } }

  func copyPanel(_ n: Node) {
    guard n.insideInstance || n.p.type == "INSTANCE", let g = engine else { return }
    let (d, main) = g.sync { (g.scene.differences(n), g.scene.component(of: n).map(g.scene.componentName)) }
    if n.p.type == "INSTANCE" { inspector.add(Group(main ?? "Missing component", settings(n, g))) }
    if let s = slotPanel(n) { inspector.add(s) }
    guard !d.isEmpty else { return }; let whole = n.insideInstance && n.p.type != "INSTANCE", most = 20
    inspector.resets { [weak self] in
      [MenuEntry("Reset all changes") { self?.takeBack(n, d) }, .separator] + d.prefix(most).map { x in
        let name = x.layer.split(whereSeparator: \.isNewline).joined(separator: " "); return MenuEntry("Reset " + x.what.lowercased() + (name.isEmpty || whole ? "" : " of " + (name.count > 28 ? name.prefix(27) + "…" : name))) { self?.takeBack(n, [x]) } } + (d.count > most ? [.header("And \(d.count - most) more")] : []) }
  }
  func takeBack(_ n: Node, _ d: [Difference]) { act(filling: false) { g in (try g.scene.reset(n, d), nil) } }

  func componentMenu(_ n: Node, _ item: (String, Selector, String, NSEvent.ModifierFlags, Bool) -> Void) {
    makingMenu(n, item); workMenu(n, item); slotMenu(n, item)
    guard n.insideInstance || n.p.type == "INSTANCE", let g = engine else { return }
    let differs = g.sync { !g.scene.differences(n).isEmpty }
    item("Go to main component", #selector(goToMain), "", .command, true); item("Reset all changes", #selector(resetCopies), "", .command, differs)
    item("Detach instance", #selector(detachCopies), "b", [.command, .option], n.p.type == "INSTANCE" && n.isLoose)
  }
  @objc func goToMain() {
    guard let g = engine, let n = canvas.selected, let c = n.p.type == "INSTANCE" ? n : n.nearest else { say(Refusal("Select an instance first")); return }
    guard let i = g.sync({ g.scene.component(of: c) }) else { say(Refusal("The main component isn't in this file")); return }
    switch g.sync({ g.scene.mainPlace(i) }) {
    case .page(let i): leave(copy: n); browser.visit(i)
    case .library: say(Refusal("The main component is in another file"))
    case .deleted: say(Refusal("The main component was deleted")) }
  }
  @objc func resetCopies() {
    let l = picked.filter { $0.insideInstance || $0.p.type == "INSTANCE" }; guard l.count == 1 else { say(Refusal(l.isEmpty ? "Select an instance first" : "Select one instance to reset")); return }
    act(filling: false) { g in (try g.scene.reset(l[0], g.scene.differences(l[0])), nil) }
  }
  @objc func detachCopies() { let l = copies; act { g in let (s, n) = try g.scene.detach(l); return (s, n) } }
}
