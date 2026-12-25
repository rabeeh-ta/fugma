import AppKit
import FigCodec

/// Every interaction of the page taken away at once: from the menu of a connection, or by name.
extension LinkMode {
  /// Where that happened: a layer of the page, as it was when last looked at.
  struct Sweep { weak var engine: Engine?; let layer: Int, seen: Data? }
  func removeAll() {
    guard let page = editor.canvas.page, editor.browser.player == nil else { return }; var n = 0, stays = false
    editor.act(sizes: false, filling: false) { [weak self] g in let r = try g.scene.removeLinks(page: page.index); n = r.count; stays = r.stays; self?.swept.append(Sweep(engine: g, layer: r.sample, seen: g.scene.doc.edits[r.sample])); return (r.step, nil) }
    guard n > 0 else { return }; reread(); editor.fill(editor.canvas.selected); if let v = editor.root { Toast.show((n == 1 ? "1 interaction removed" : "\(n) interactions removed") + (stays ? ". Those of components on other pages stay." : ""), .info, in: v) } }
  /// After undo or redo of that, every screen has other links than were read. Files in other tabs keep their place: that can be undone later as well.
  func recheck() {
    swept.removeAll { $0.engine == nil }; guard let g = editor.engine, swept.contains(where: { $0.engine === g }) else { return }; var hit = false
    g.sync { for i in swept.indices where swept[i].engine === g { let now = g.scene.doc.edits[swept[i].layer]; hit = hit || now != swept[i].seen; swept[i] = Sweep(engine: g, layer: swept[i].layer, seen: now) } }; if hit { reread() } }
}
extension LinkArrows {
  /// What a right click on a connection offers. Beside one, the layer has its own menu.
  override func rightMouseDown(with e: NSEvent) { rightAt = nil; guard on(convert(e.locationInWindow, from: nil)) else { return super.rightMouseDown(with: e) }; if Prefs.rightPans { rightAt = e } else { _ = offer(e) } }
  /// Where the right button moves the view, it does so from a connection too. Only a press that stays in place opens the menu.
  override func rightMouseDragged(with e: NSEvent) {
    if let d = rightAt { guard hypot(e.locationInWindow.x - d.locationInWindow.x, e.locationInWindow.y - d.locationInWindow.y) > 3 else { return }; rightAt = nil; super.rightMouseDown(with: d) }; super.rightMouseDragged(with: e) }
  override func rightMouseUp(with e: NSEvent) { if let d = rightAt { rightAt = nil; _ = offer(d) } else { super.rightMouseUp(with: e) } }
  func offer(_ e: NSEvent) -> Bool {
    guard on(convert(e.locationInWindow, from: nil)) else { return false }
    ContextMenu.show([MenuEntry("Remove all interactions") { [weak self] in self?.mode?.removeAll() }], at: e, in: self); return true }
}
