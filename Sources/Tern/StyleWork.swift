import AppKit
import FigCodec

/// What can be done with a style from the list of the file's styles, without a layer that uses it.
extension Editor {
  private func shared(_ s: Library.Style, _ k: StyleKind) -> SharedStyle? { StyleDesk.of(self)?.lists[k]?.first { $0.name == s.name } }
  func styleMenu(_ s: Library.Style, _ k: StyleKind, _ e: NSEvent, _ v: NSView, _ then: @escaping () -> Void) {
    guard let d = StyleDesk.of(self) else { return }; if !d.ready { let p = v.convert(e.locationInWindow, from: nil); d.read { [weak self, weak v] in guard let self, let v, let t = shared(s, k) else { return }; MenuList.show(entries(t, v, NSRect(x: p.x, y: p.y, width: 1, height: 1)), from: NSRect(x: p.x, y: p.y, width: 1, height: 1), in: v) }; return }
    guard let t = shared(s, k) else { return }; let p = v.convert(e.locationInWindow, from: nil); ContextMenu.show(entries(t, v, NSRect(x: p.x, y: p.y, width: 1, height: 1)), at: e, in: v) }
  func entries(_ t: SharedStyle, _ v: NSView, _ at: NSRect) -> [MenuEntry] {
    let own = t.isOwn, slot: StyleSlot = t.kind == .text ? .text : t.kind == .effect ? .effect : .fill, fit = !picked.isEmpty && engine.map { g in picked.allSatisfy { g.scene.slots($0).contains(slot) } } == true
    func read() { StyleDesk.of(self)?.read {}; browser.refreshLibrary() }
    return [MenuEntry("Use on Selected Layers", enabled: fit) { [weak self] in guard let self else { return }; let l = picked; styled { g in (try g.scene.wear(l, slot, t), nil) } }, .separator,
      MenuEntry("Edit Style", enabled: own) { [weak self] in self?.edit(style: t, slot) }, MenuEntry("Duplicate Style", enabled: own) { [weak self] in self?.styled { g in (try g.scene.duplicate(style: t).0, nil) }; read() },
      MenuEntry("Move Up", enabled: own) { [weak self] in self?.styled { g in (try g.scene.moveStyle(t, by: -1), nil) }; read() }, MenuEntry("Move Down", enabled: own) { [weak self] in self?.styled { g in (try g.scene.moveStyle(t, by: 1), nil) }; read() }, .separator,
      MenuEntry("Count Uses") { [weak self] in self?.countStyle(t) },
      MenuEntry("Replace Everywhere…") { [weak self, weak v] in guard let self, let v else { return }; let l = (StyleDesk.of(self)?.lists[t.kind] ?? []).filter { $0.id != t.id }
        DispatchQueue.main.async { MenuList.show(l.map { n in MenuEntry(n.name) { self.replaceStyle(t, with: n) } }, from: at, in: v, search: true) } }, .separator,
      MenuEntry("Delete Style", enabled: own, destructive: true) { [weak self] in self?.styled { g in (try g.scene.delete(t), nil) }; read(); if let r = self?.root { Toast.show("Style deleted. Layers keep their look.", .done, in: r) } }] }
  /// Goes through the file beside the window.
  private func countStyle(_ t: SharedStyle) {
    guard let g = engine, let s = browser.session else { return }
    s.queue.async { let n = g.scene.styleUses(of: [t]) { f in g.shared { _ in f() } }.count(t); DispatchQueue.main.async { [weak self] in guard let self, engine === g, let root else { return }; Toast.show(n == 0 ? "Nothing uses “\(t.title)”" : "“\(t.title)” is used in \(n.formatted()) \(n == 1 ? "place" : "places")", .info, in: root) } } }
  func replaceStyle(_ t: SharedStyle, with n: SharedStyle) {
    guard let g = engine, let root else { return }; endTrial(); StyleDesk.of(self)?.ready(self)
    do { let r = try g.sync { try g.scene.replaceStyle(t, with: n) }; remember(r.step, "Replace Style"); agents.edits.forget(); land(r.step); Toast.show("“\(n.title)” is used in \(r.count.formatted()) \(r.count == 1 ? "layer" : "layers") now", .done, in: root, stay: 12, action: ("Undo", { [weak self] in self?.undoEdit() })) } catch { say(error as? Refusal ?? Refusal("This style couldn't be replaced")) } }
  /// Shows the settings of a style in the panel on the right, with nothing selected.
  func edit(style t: SharedStyle, _ slot: StyleSlot) { guard let d = StyleDesk.of(self) else { return }; handover.mode == 0 ? () : handover.choose(0); canvas.select([]); d.open = (t.id, slot); d.stop = 0; d.alone = true; wantsAside = "style"; fill(nil) }
  /// Called when nothing is selected: the style that is open, if one is.
  func loneStyle() {
    guard let d = StyleDesk.of(self), d.alone, let o = d.open, let g = engine, let t = g.sync({ g.scene.sharedStyles(o.slot.kind).first { $0.id == o.id } }) else { return }
    guard let (v, r) = pagePanel?.place(t.id) else { return }; offer(StylePanel(self, only: t, o.slot, d).sheet(o.slot, t, from: v, at: r)) }
}

/// Shared layout grids from the library list.
extension Editor {
  var canTakeGrid: Bool { guard let g = engine, picked.count == 1 else { return false }; return g.sync { g.scene.gridRefusal(picked[0]) } == nil }
  func follow(grid name: String) { guard let g = engine, let n = picked.first, let s = g.sync({ g.scene.sharedGrids().first { $0.name == name } }) else { return }; extras.change(n, .follow(s.id)) }
}
