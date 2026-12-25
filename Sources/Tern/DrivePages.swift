import AppKit
import FigCodec

/// Test commands for the page list. Pages are counted from 0.
extension Driver {
  func pageLine(_ w: [String]) -> Bool {
    let p = editor.pages, v = w.dropFirst().compactMap(Int.init)
    func say() { log += "pages: \(p.items.enumerated().map { "\($0.element)\($0.offset == p.index ? "*" : "")\(p.chosen.contains($0.offset) ? "+" : "")" }.joined(separator: ", ")) | \(editor.kids(editor.canvas.page).map { $0.p.name ?? "" }.joined(separator: ", "))\n" }
    switch w[0] {
    case "pagelist": say()
    case "pagepress": let on = p.choose(v[0], w.contains("cmd") ? .command : w.contains("shift") ? .shift : []); if !on { p.chosen = []; editor.pages.pick(v[0]) }; say()
    case "pagegroup": p.moveAll(p.chosen.sorted(), v[0]); say()
    case "pageoffer": log += "offers: \((p.groupMenu() ?? []).map { "\($0.title) \($0.usable ? "on" : "off")" })\n"
    case "pagedo": guard let l = p.groupMenu(), let e = l.first(where: { $0.title.lowercased().hasPrefix(w[1]) }), e.usable else { log += "NOT FOUND or off\n"; break }; e.run(); say()
    case "pagename": if let r = editor.renaming { r.to.value = w.dropFirst().joined(separator: " "); r.work(); log += "new names: \(r.new)\n"; r.apply() } else { log += "NOT FOUND window\n" }; say()
    case "sendto": editor.send(to: v[0]); say()
    case "sendoffer": log += "to: \((editor.pageItem().submenu?.items ?? []).map { "\($0.title) \($0.isEnabled ? "on" : "off")" }), \(editor.canSend ? "on" : "off")\n"
    default: return false }
    return true }
}
