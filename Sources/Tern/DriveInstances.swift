import AppKit
import FigCodec

/// Test commands for component copies.
extension Driver {
  func instances(_ w: [String], _ line: String) -> Bool {
    let e = editor, c = e.canvas; guard let g = e.engine else { return false }
    switch w[0] {
    case "inside":        // inside <id> : selects a layer by the id agents use, on the open page
      let hit = g.sync { (try? g.scene.lookUp(w[1])).flatMap { f -> [Int]? in var way: [Int] = [], k: Node? = f.node; while let n = k, n.insideInstance { way.insert(n.index, at: 0); k = n.parent }
        guard let host = k, let (chain, page) = g.scene.climb(host.index), page == e.pageIndex else { return nil }; return Array(chain.reversed().dropFirst()) + way } }
      guard var n = c.page, let hit else { log += "inside: not on this page\n"; break }
      for i in hit { guard let x = e.kids(n).first(where: { $0.index == i }) else { log += "inside: lost\n"; return true }; n = x }
      c.select([n]); e.reveal(n); e.fill(n); c.fit((n.outer ?? n).pageFrame.insetBy(dx: -40, dy: -40))
    case "copy":
      guard let n = c.selected else { log += "copy: nothing selected\n"; break }
      let d = g.sync { g.scene.differences(n) }
      log += "copy: \(g.sync { g.scene.id(n) }) \(n.p.type ?? "") text=\(n.p.text?.debugDescription ?? "-") fill=\(n.p.fills?.first?.color ?? []) opacity=\(n.p.opacity ?? 1) visible=\(n.p.visible != false) radius=\(n.p.radii?.first ?? 0) differs: \(d.map { "\($0.layer)/\($0.what)" }.joined(separator: ", "))\n"
    case "do":            // do <menu title> : the item in the Component menu
      if let m = NSApp.mainMenu?.items.compactMap(\.submenu).first(where: { $0.title == "Component" }), let i = m.items.firstIndex(where: { $0.title == String(line.dropFirst(3)) }) { m.performActionForItem(at: i) } else { log += "no such item\n" }
    default: return false }
    return true
  }
}
