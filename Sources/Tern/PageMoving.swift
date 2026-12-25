import AppKit
import FigCodec

/// Layers go to another page of the file. https://help.figma.com/hc/en-us/articles/360038511293
extension Editor {
  /// The pages, with the one on screen switched off. Dividers can't hold layers.
  private var otherPages: [(at: Int, name: String, here: Bool)] { pages.items.enumerated().filter { !PageList.isDivider($0.element) }.map { ($0.offset, $0.element, $0.offset == pageIndex) } }
  var canSend: Bool { !picked.isEmpty && picked.allSatisfy(\.isLoose) && otherPages.count > 1 }
  func pageItem() -> NSMenuItem {
    let i = NSMenuItem(title: "Move to page", action: nil, keyEquivalent: ""), m = NSMenu(title: i.title); m.autoenablesItems = false
    for p in otherPages { let k = m.addItem(withTitle: String(p.name.prefix(60)), action: #selector(sendPicked(_:)), keyEquivalent: ""); k.target = self; k.tag = p.at; k.isEnabled = !p.here; k.state = p.here ? .on : .off }
    i.submenu = m; i.isEnabled = canSend; return i }
  /// The same from Actions, where there is no menu to open to the side.
  func choosePage() {
    guard canSend else { NSSound.beep(); return }; if multi.stops() { return }; let f = canvas.selectionFrame.map(canvas.screen) ?? canvas.bounds, q = CGPoint(x: min(max(f.midX, 40), canvas.bounds.maxX - 240), y: min(max(f.midY, 40), canvas.bounds.maxY - 240))
    MenuList.show(otherPages.map { p in MenuEntry(String(p.name.prefix(60)), checked: p.here, enabled: !p.here) { [weak self] in self?.send(to: p.at) } }, from: NSRect(origin: q, size: CGSize(width: 1, height: 1)), in: canvas) }
  @objc func sendPicked(_ i: NSMenuItem) { send(to: i.tag) }
  func send(to at: Int) {
    guard let g = engine, g.scene.pages.indices.contains(at) else { NSSound.beep(); return }; let page = g.scene.pages[at], name = pages.items.indices.contains(at) ? pages.items[at] : ""; var made: Step?
    act { g in let s = try g.scene.send(self.picked, to: page); made = s; return (s, []) }
    // The other page is read anew when it is opened, so from here on the step only speaks of records.
    guard let s = made, !s.isEmpty else { return }; g.sync { g.scene.loosen(s) }; if let root { Toast.show("Moved to “\(name)”", .done, in: root) } }
}
