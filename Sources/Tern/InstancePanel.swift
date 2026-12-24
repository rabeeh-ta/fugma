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
    let (d, main) = g.sync { (g.scene.differences(n), g.scene.component(of: n).map(g.scene.componentName)) }; var rows: [NSView] = []
    if n.p.type == "INSTANCE" {
      rows.append(ValueRow("Component", main ?? "Missing"))
      let go = Button("Go to Main", .secondary, help: "Show the main component") { [weak self] in self?.goToMain() }, cut = Button("Detach", .secondary, help: "Turn this copy into a plain frame") { [weak self] in self?.detachCopies() }
      go.isEnabled = main != nil; cut.isEnabled = main != nil && n.isLoose; let r = NSStackView(views: [go, cut]); r.spacing = 8; rows.append(r) }
    var at = 0
    func put(_ v: Group) { extra.insertArrangedSubview(v, at: at); at += 1; v.widthAnchor.constraint(equalTo: extra.widthAnchor).isActive = true }
    if !rows.isEmpty { put(Group("Component", rows)) }
    if let s = slotPanel(n) { put(s) }
    guard !d.isEmpty else { return }
    let most = 12, all = Button("Reset All", .ghost, help: "Take back every change here") { [weak self] in self?.takeBack(n, d) }
    var l: [NSView] = d.prefix(most).map { x in
      let name = label(x.layer.split(whereSeparator: \.isNewline).joined(separator: " "), 12, UI.ink), what = label(x.what, 12), b = Button("", icon: "arrow.uturn.backward", .ghost, help: "Reset \(x.what.lowercased())") { [weak self] in self?.takeBack(n, [x]) }
      for t in [name, what] { t.lineBreakMode = .byTruncatingTail }; name.setContentCompressionResistancePriority(.init(1), for: .horizontal); name.setContentHuggingPriority(.init(1), for: .horizontal)
      let r = NSStackView(views: x.layer.isEmpty || n.insideInstance && n.p.type != "INSTANCE" ? [what, NSView(), b] : [name, what, b]); r.spacing = 8; return r }
    if d.count > most { l.append(label("And \(d.count - most) more", 12)) }
    put(Group("Changed here", l, accessory: all)); for r in l { r.widthAnchor.constraint(equalTo: r.superview!.widthAnchor, constant: -24).isActive = true }
  }
  func takeBack(_ n: Node, _ d: [Difference]) { act(filling: false) { g in (try g.scene.reset(n, d), nil) } }

  func componentMenu(_ n: Node, _ item: (String, Selector, String, NSEvent.ModifierFlags, Bool) -> Void) {
    makingMenu(n, item); workMenu(n, item); slotMenu(n, item)
    guard n.insideInstance || n.p.type == "INSTANCE", let g = engine else { return }
    let differs = g.sync { !g.scene.differences(n).isEmpty }
    item("Go to Main Component", #selector(goToMain), "", .command, true); item("Reset All Changes", #selector(resetCopies), "", .command, differs)
    item("Detach", #selector(detachCopies), "b", [.command, .option], n.p.type == "INSTANCE" && n.isLoose)
  }
  @objc func goToMain() {
    guard let g = engine, let n = canvas.selected, let c = n.p.type == "INSTANCE" ? n : n.nearest else { say(Refusal("Select a component copy first")); return }
    guard let i = g.sync({ g.scene.component(of: c) }) else { say(Refusal("This copy's component isn't in the file")); return }
    switch g.sync({ g.scene.mainPlace(i) }) {
    case .page(let i): leave(copy: n); browser.visit(i)
    case .library: say(Refusal("The main component is in another file"))
    case .deleted: say(Refusal("The main component was deleted")) }
  }
  @objc func resetCopies() {
    let l = picked.filter { $0.insideInstance || $0.p.type == "INSTANCE" }; guard l.count == 1 else { say(Refusal(l.isEmpty ? "Select a component copy first" : "Select one copy to reset")); return }
    act(filling: false) { g in (try g.scene.reset(l[0], g.scene.differences(l[0])), nil) }
  }
  @objc func detachCopies() { let l = copies; act { g in let (s, n) = try g.scene.detach(l); return (s, n) } }
}
