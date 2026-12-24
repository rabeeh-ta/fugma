import AppKit
import FigCodec

/// The rows for fills and strokes. Each says what decides the paint and opens the picker, where everything about it is changed.
extension Editor {
  /// Several changes to one paint as one step, on everything selected.
  func apply(_ n: Node, _ e: [Edit]) { guard !e.isEmpty else { return }; let l = picked.count > 1 && picked.contains { $0 === n } ? picked : [n]; act { g in (try g.scene.change(l.map { ($0, e) }), nil) } }

  /// What the picker has to know about a fill or stroke.
  private func spot(_ n: Node, _ list: PaintList, _ i: Int) -> PickSpot {
    var s = PickSpot(role: "\(list.rawValue) \(i)", node: n, paint: (list, i), seen: true); s.follow = { [weak self] g in self?.apply(n, .paint(list, .follow(i, g))) }
    let slot: StyleSlot = list == .fills ? .fill : .stroke; if engine?.scene.slots(n).contains(slot) == true { s.wear = { [weak self] t in guard let self else { return }; let l = picked; styled { g in (try g.scene.wear(l, slot, t), nil) } } }; return s }
  private func recolour(_ n: Node, _ list: PaintList, _ i: Int, _ x: NSColor) {
    guard let p = paints(n, list).indices.contains(i) ? paints(n, list)[i] : nil else { return }; endTrial(); let q = x.parts, now = paints(n, list).indices.contains(i) ? paints(n, list)[i] : p
    // Only what differs is written, so a variable stays when just the opacity is another.
    var e: [Edit] = []; if ColorField.hex(x) != ColorField.hex(NSColor(now.color)) { e.append(.paint(list, .color(i, Array(q.prefix(3))))) }; if abs(q[3] - now.opacity) > 0.002 { e.append(.paint(list, .opacity(i, q[3]))) }; apply(n, e) }
  private func attempt(_ n: Node, _ list: PaintList, _ i: Int, _ x: NSColor) { let q = x.parts; tryOut(n, [.paint(list, .color(i, Array(q.prefix(3)))), .paint(list, .opacity(i, q[3]))]) }

  func paintRow(_ n: Node, _ list: PaintList, _ i: Int, _ p: Paint) -> NSView {
    let see = Button("", icon: p.visible ? "eye" : "eye.slash", .ghost, help: p.visible ? "Hide" : "Show") { [weak self] in self?.apply(n, .paint(list, .visible(i, !p.visible))) }
    let gone = Button("", icon: "minus", .ghost, help: "Remove") { [weak self] in self?.apply(n, .paint(list, .remove(i))) }; for b in [see, gone] { b.widthAnchor.constraint(equalToConstant: 23).isActive = true }
    let place = spot(n, list, i); let row: NSStackView
    if p.type == 0 {
      let c = ColorField(); c.set(NSColor(p.color).withAlphaComponent(1), enabled: true); c.alpha.value = Field.text(Double(p.opacity) * 100); c.spot = place
      c.commit = { [weak self] in self?.recolour(n, list, i, $0) }; c.pick = { [weak self] in self?.apply(n, .paint(list, .color(i, Array($0.parts.prefix(3))))) }; c.preview = { [weak self] in self?.attempt(n, list, i, $0) }
      c.alpha.commit = { [weak self] t in if let v = Double(t) { self?.apply(n, .paint(list, .opacity(i, CGFloat(v) / 100))) } }
      c.source = tag(p.colorLink, Array(p.color.prefix(3)) + [p.opacity]) { [weak self] in self?.apply(n, .paint(list, .follow(i, nil))) }
      c.extras = [(see, !p.visible), (gone, false)]; c.name.actions = [(p.visible ? "Hide" : "Show", { [weak self] in self?.apply(n, .paint(list, .visible(i, !p.visible))) }), ("Remove", { [weak self] in self?.apply(n, .paint(list, .remove(i))) })]
      c.setContentHuggingPriority(.init(1), for: .horizontal); row = NSStackView(views: [c, see, gone]); row.setCustomSpacing(4, after: c)
    } else {
      let head = SampleRow(p.isGradient ? Self.kinds[p.type] + " gradient" : [5: "Picture", 7: "Video", 8: "Pattern"][p.type] ?? "Other", p.type == 5 ? Self.modes.first { $0.0 == p.scaleMode }?.1 ?? "" : "", open: false, dim: !p.visible, folds: false, sample: { _ in }) {}
      head.sample = { [weak self, weak head] r in if p.isGradient { Self.paintSample(p, r) } else { self?.pictureSample(p, r) { head?.needsDisplay = true } } }
      head.spot = place; head.run = { [weak head] in if let head { PaintWindow.open(head) } }; head.setContentHuggingPriority(.init(1), for: .horizontal)
      let fade = amount("", p.opacity * 100, 0...100, "Opacity", suffix: "%") { .paint(list, .opacity(i, $0 / 100)) }; fade.widthAnchor.constraint(equalToConstant: 58).isActive = true
      row = NSStackView(views: [head, fade, see, gone]); row.setCustomSpacing(6, after: head); row.setCustomSpacing(4, after: fade) }
    row.distribution = .fill; if row.spacing != 2 { row.spacing = 2 }; return row }

  /// One row in place of the paints, when all of `l` wear the same style. nil when they don't.
  func styleRow(_ l: [Node], _ list: PaintList) -> NSView? {
    let slot: StyleSlot = list == .fills ? .fill : .stroke; guard let n = l.first, let g = engine, let id = list == .fills ? n.p.fillStyle : n.p.strokeStyle, l.allSatisfy({ (list == .fills ? $0.p.fillStyle : $0.p.strokeStyle) == id }) else { return nil }
    guard case .one(let t)? = g.sync({ g.scene.styleUses(n)[slot] }), let i = t.paints.indices.last else { return nil }
    let r = NameTag(), p = t.paints[i]; r.source = ColourTag(id: t.id, isStyle: true, name: t.name, worth: StyleLook.words(t)) { [weak self] in self?.stylePanel?.detach(slot) }
    r.sample = { StyleLook.sample(t, $0) }; r.spot = spot(n, list, i); r.colour = NSColor(Array(p.color.prefix(3)) + [p.opacity]); r.preview = { [weak self] in self?.attempt(n, list, i, $0) }; r.commit = { [weak self] in self?.recolour(n, list, i, $0) }
    r.open = { [weak r] in if let r { PaintWindow.open(r, library: true) } }
    var b: Button!; b = Button("", icon: "ellipsis", .ghost, help: "Edit, rename and more") { [weak self] in if let p = self?.stylePanel { MenuList.show(p.menu(slot, t, b), from: b.bounds, in: b) } }
    let s = NSStackView(views: [r, b]); s.distribution = .fill; s.spacing = 4; return s }

  /// Makes a colour variable and lets what `use` names follow it, as one step. The set with the most colours takes it; finding that reads every variable, so it is done beside the window.
  func makeVariable(_ name: String?, _ c: [CGFloat], _ use: @escaping (GUID) -> [(Node, [Edit])], then: @escaping (GUID) -> Void = { _ in }) {
    helpers.beside("new variable", { g, _ -> (GUID?, String) in let m = g.scene.modes, h = m.home(for: .color); return (h, name ?? h.map { m.freeName("Colour", in: $0) } ?? "Colour") }) { [weak self] home, title in
      guard let self else { return }; var made: GUID?
      act { g in let m = g.scene.modes; var id: GUID?
        let s = try g.scene.recorded { let to = try home ?? m.addSet("Variables").1, new = try m.add([.init(title, .color, [.color(c.count > 3 ? c : c + [1])])], to: to).1[0]; id = new; let l = use(new); if !l.isEmpty { _ = try g.scene.change(l) } }; made = id; return (s, nil) }
      guard let made else { return }; if let r = root { Toast.show("Made the variable “\(title)”", .done, in: r) }; then(made) } }

  /// Opens the picker for a paint that something else than its row asked for, such as a double-click on a picture. The panel may follow a moment later.
  func showPaint(_ n: Node, _ list: PaintList, _ i: Int, _ tries: Int = 12) {
    guard canvas.selected === n, let v = window.contentView else { return }; v.layoutSubtreeIfNeeded(); let role = "\(list.rawValue) \(i)"
    if let c = PaintWindow.current, c.seat.role == role, c.seat.node === n { return }
    if let p = PaintWindow.places(v).first(where: { $0.spot.role == role && $0.spot.node === n }) { PaintWindow.open(p) } else if tries > 1 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in self?.showPaint(n, list, i, tries - 1) } } }
}
