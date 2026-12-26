import AppKit
import FigCodec

/// Several instances selected: the settings all of them have, with Mixed where they differ. A change goes to every one of them, as one step.
extension Editor {
  func sharedPanel(_ l: [Node]) {
    inspector.again(); guard let g = engine, l.count > 1, !(multi.isOn && multi.single != nil), l.allSatisfy({ $0.p.type == "INSTANCE" }) else { return }
    // While variants are edited together, what matches in all of them has this group already.
    if multi.isOn, multi.single != nil { return }
    let names = Set(g.sync { l.map { g.scene.component(of: $0).map(g.scene.componentName) ?? "Missing component" } }); var rows = shared(l, g)
    // Instances inside them that show their settings here, each under its own name.
    for (name, nodes) in g.sync({ g.scene.sharedInside(l) }) { let r = shared(nodes, g); if !r.isEmpty { let t = label(name, 12, UI.part, .medium); t.lineBreakMode = .byTruncatingTail; rows.append(t); rows += r } }
    let name = names.count == 1 ? names.first! : "Mixed"; inspector.add(Group(name, rows, lead: partName(l, name)))
    // With many of them it isn't looked up beforehand whether one differs.
    if l.count > 40 || g.sync({ l.contains { !g.scene.differences($0).isEmpty } }) { inspector.resets { [weak self] in [MenuEntry("Reset all changes") { self?.resetCopies() }] } }
  }
  private func shared(_ l: [Node], _ g: Engine) -> [NSView] {
    let (q, parts) = g.sync { (g.scene.shared(l), Set(l.map { g.scene.component(of: $0) })) }
    let rows = settings(q.axes, q.properties, parts.count == 1 ? parts.first! : nil, g, turn: { [weak self] a, v in self?.act { g in (try g.scene.turn(l, a, v), nil) } }) { [weak self] id, v in
      guard let p = q.properties.first(where: { $0.id == id }) else { return }; self?.act { g in (try g.scene.setShared(l, p, v), nil) } }
    let mixed = q.axes.map { q.mixedAxes.contains($0.name) } + q.properties.map { q.mixed.contains($0.id) }; if rows.count == mixed.count { for (r, m) in zip(rows, mixed) where m { say(mixed: r) } }
    return rows
  }
  /// Every kind of control has its own way to say that the values differ.
  private func say(mixed v: NSView) {
    switch v { case let t as Toggle: t.isOn = nil; case let d as Dropdown: d.isMixed = true; case let f as Field: f.isMixed = true; case let b as Button: b.title = "Mixed"; default: v.subviews.forEach(say(mixed:)) } }
}
