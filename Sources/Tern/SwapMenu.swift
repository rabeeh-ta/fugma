import AppKit
import FigCodec

/// The related components in the right-click menu of an instance, looked up when the list opens.
/// "Right-click on the instance in the canvas. Hover over the Swap Instance option. Select an instance from the list of related components."
/// https://help.figma.com/hc/en-us/articles/360039150413
final class SwapMenu: NSObject, NSMenuDelegate {
  private weak var editor: Editor?; private let node: Node; private var filled = false
  init(_ e: Editor, _ n: Node) { editor = e; node = n }
  func menuNeedsUpdate(_ m: NSMenu) {
    guard !filled, let e = editor, let g = e.engine else { return }; filled = true
    let l = g.sync { g.scene.component(of: node).map { g.scene.related($0).map { ($0, g.scene.title($0)) } } ?? [] }
    for (i, t) in l { let k = m.addItem(withTitle: String(t.prefix(60)), action: #selector(Editor.swapRelated(_:)), keyEquivalent: ""); k.target = e; k.tag = i }
    if l.isEmpty { m.addItem(withTitle: "No related components", action: nil, keyEquivalent: "").isEnabled = false } }
}
extension Editor {
  func swapItem(_ n: Node) -> NSMenuItem? {
    guard n.p.type == "INSTANCE", let g = engine, g.sync({ g.scene.component(of: n) }) != nil else { return nil }
    let i = NSMenuItem(title: "Swap instance", action: nil, keyEquivalent: ""), m = NSMenu(title: i.title), l = SwapMenu(self, n); m.autoenablesItems = false; m.delegate = l; i.representedObject = l; i.submenu = m; return i }
  @objc func swapRelated(_ i: NSMenuItem) { let l = picked.filter { $0.p.type == "INSTANCE" }; guard !l.isEmpty else { return }; act { g in (try g.scene.swap(l, to: i.tag), nil) } }
}
