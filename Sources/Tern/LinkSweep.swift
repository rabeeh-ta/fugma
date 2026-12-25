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
  /// After undo or redo of that, every screen has other links than were read.
  func recheck() {
    guard let g = editor.engine, !swept.isEmpty else { return }; var hit = false
    swept = swept.filter { $0.engine === g }.map { s in let now = g.sync { g.scene.doc.edits[s.layer] }; hit = hit || now != s.seen; return Sweep(engine: g, layer: s.layer, seen: now) }; if hit { reread() } }
}
extension LinkArrows {
  /// What a right click on a connection offers. Beside one, the layer has its own menu.
  override func rightMouseDown(with e: NSEvent) { if !offer(e) { super.rightMouseDown(with: e) } }
  func offer(_ e: NSEvent) -> Bool {
    guard on(convert(e.locationInWindow, from: nil)) else { return false }
    ContextMenu.show([MenuEntry("Remove all interactions") { [weak self] in self?.mode?.removeAll() }], at: e, in: self); return true }
}
