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
    inspector.again()
    guard n.insideInstance || n.p.type == "INSTANCE", let g = engine else { return }
    let (d, main) = g.sync { (g.scene.differences(n), g.scene.component(of: n).map(g.scene.componentName)) }
    if n.p.type == "INSTANCE" { inspector.add(Group(main ?? "Missing component", (g.sync { g.scene.canRestore(n) } ? [Button("Restore component", icon: "arrow.uturn.backward", .secondary, help: "Bring the deleted main component back") { [weak self] in self?.restoreMain() }] : []) + settings(n, g) + limitRows(n), accessory: main == nil ? nil : swapButton(n))) }
    if let s = slotPanel(n) { inspector.add(s) }
    guard !d.isEmpty else { return }; let whole = n.insideInstance && n.p.type != "INSTANCE", most = 20
    inspector.resets { [weak self] in
      [MenuEntry("Reset all changes") { self?.takeBack(n, d) }, .separator] + d.prefix(most).map { x in
        let name = x.layer.split(whereSeparator: \.isNewline).joined(separator: " "); return MenuEntry("Reset " + x.what.lowercased() + (name.isEmpty || whole ? "" : " of " + (name.count > 28 ? name.prefix(27) + "…" : name))) { self?.takeBack(n, [x]) } } + (d.count > most ? [.header("And \(d.count - most) more")] : []) }
  }
  func takeBack(_ n: Node, _ d: [Difference]) { act(filling: false) { g in (try g.scene.reset(n, d), nil) } }

  func componentMenu(_ n: Node, _ item: (String, Selector, String, NSEvent.ModifierFlags, Bool) -> Void) {
    makingMenu(n, item); workMenu(n, item); slotMenu(n, item); partMenu(n, item)
    guard n.insideInstance || n.p.type == "INSTANCE", let g = engine else { return }
    let differs = g.sync { !g.scene.differences(n).isEmpty }
    if n.p.type == "INSTANCE" || n.nearest != nil, picked.count == 1, g.sync({ g.scene.canRestore(n) }) { item("Restore main component", #selector(restoreMain), "", .command, true) } else { item("Go to main component", #selector(goToMain), "", .command, true) }; item("Reset all changes", #selector(resetCopies), "", .command, differs)
    item("Detach instance", #selector(detachCopies), "b", [.command, .option], n.p.type == "INSTANCE" && n.isLoose)
  }
  @objc func restoreMain() {
    guard let n = canvas.selected, n.p.type == "INSTANCE" else { say(Refusal("Select an instance first")); return }; var back: Int?
    act { g in let r = try g.scene.restore(mainOf: n); back = r.index; return (r.step, nil) }; if let i = back { leave(copy: n); browser.visit(i) } }
  /// The components beside the one a copy shows, and all the others behind a search.
  func swapEntries(_ n: Node) -> [MenuEntry] {
    guard let g = engine, let now = g.sync({ g.scene.component(of: n) }) else { return [] }; let l = g.sync { g.scene.related(now).map { ($0, g.scene.title($0)) } }
    return l.map { i, t in MenuEntry(t) { [weak self] in guard let self else { return }; let l = self.picked.filter { $0.p.type == "INSTANCE" }; self.act { g in (try g.scene.swap(l, to: i), nil) } } } }
  func swapButton(_ n: Node) -> Button {
    var b: Button!; b = Button("", icon: "arrow.triangle.2.circlepath", .ghost, help: "Swap instance") { [weak self, weak b] in guard let self else { return }; let near = self.swapEntries(n)
      self.browser.parts { [weak self, weak b] l in guard let self, let b, b.window != nil else { return }
        let all = l.map { c in MenuEntry(c.name) { [weak self] in guard let self else { return }; let l = self.picked.filter { $0.p.type == "INSTANCE" }; self.act { g in (try g.scene.swap(l, to: c.node), nil) } } }
        MenuList.show((near.isEmpty ? [] : [.header("Related components")] + near + [.header("All components")]) + all, from: b.bounds, in: b, search: true) } }
    return b }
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
