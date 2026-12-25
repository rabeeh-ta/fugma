import AppKit
import FigCodec

/// Test commands for components: quick insert, and what is on the page.
extension Driver {
  func partsLine(_ w: [String], _ line: String) -> Double? {
    let e = editor, c = e.canvas, panel = Popup.current?.contentView?.subviews.first as? CommandPanel
    switch w[0] {
    case "tree":          // tree [deep] : the layers of the page with their places and what instances show
      guard let g = e.engine, let p = c.page else { break }; let most = w.count > 1 ? Int(w[1]) ?? 9 : 9
      func go(_ n: Node, _ d: Int) { for k in e.kids(n) { let f = k.pageFrame, main = k.p.type == "INSTANCE" ? g.sync { g.scene.component(of: k).map { " shows " + g.scene.componentName($0) + "/" + g.scene.title($0) } } ?? "" : ""
        log += String(repeating: "  ", count: d + 1) + "\(k.p.type ?? "") '\(k.p.name ?? "")'\(k.p.text.map { " “\($0)”" } ?? "") \(Int(f.minX.rounded())),\(Int(f.minY.rounded())) \(Int(f.width.rounded()))x\(Int(f.height.rounded()))\(main)\(e.picked.contains { $0 === k } ? "  <-" : "")\n"; if d + 1 < most { go(k, d + 1) } } }
      go(p, 0)
    case "qi":            // qi [type words | keys up down left right return altreturn page tab | grid | tab n] : the Assets part of Actions
      guard let p = panel else { log += "   no actions panel\n"; break }
      switch w.count > 1 ? w[1] : "" {
      case "type": p.input.stringValue = String(line.dropFirst(8)); p.filter()
      case "keys": let all: [String: Selector] = ["up": #selector(NSResponder.moveUp(_:)), "down": #selector(NSResponder.moveDown(_:)), "left": #selector(NSResponder.moveLeft(_:)), "right": #selector(NSResponder.moveRight(_:)), "return": #selector(NSResponder.insertNewline(_:)), "altreturn": #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)), "other": #selector(NSWindow.selectNextKeyView(_:))]
        for k in w.dropFirst(2) { if let s = all[k] { _ = p.control(p.input, textView: NSTextView(), doCommandBy: s) } }
      case "grid": _ = p.assets?.look.accessibilityPerformPress()
      case "tab": p.tabs.pick(Int(w[2]) ?? 0)
      default: break }
      log += "   qi: \(p.tabs.index == 1 ? p.assets?.text ?? "-" : "all, \(p.shown.count) rows")\n"
    case "swapin":        // swapin [title] : what "Swap instance" in the right-click menu offers, and choosing one
      guard let n = c.selected, let m = e.menu(n).entries().first(where: { $0.title == "Swap instance" }).map({ $0.later?() ?? $0.more }) else { log += "   no such entry\n"; break }; let name = w.dropFirst().joined(separator: " ")
      if name.isEmpty { log += "   swap: \(m.map { $0.title + ($0.enabled ? "" : " (off)") })\n" } else if let k = m.first(where: { $0.title == name }) { k.run() } else { log += "   no \(name)\n" }
    case "putin":         // putin <place> <name> : lets go of what is selected on a row of the layers list. The list itself waits for a real pointer
      guard w.count > 2, let g = e.engine, let p = c.page, let n = Self.named(w.dropFirst(2).joined(separator: " "), in: p, e) else { log += "   no such layer\n"; break }
      if let r = g.sync({ g.scene.obstacle(into: n) ?? g.scene.unwelcome(e.picked, in: n) }) { log += "   refused: \(r.message)\n"; e.say(r) } else { e.place(e.picked, in: n, at: Int(w[1]) ?? 0) }
    case "multi":         // whether the variants are edited together, and what is selected in which of them
      func t(_ n: Node) -> String { "\(n.p.name ?? "") of \((n.p.type == "SYMBOL" ? n : n.ancestor("SYMBOL"))?.p.name ?? "the page")" }
      log += "   multi: \(e.multi.isOn ? "on" : "off"), \(e.multi.outlined) outlined, \(e.picked.count) selected\(c.selected.map { ", last " + t($0) } ?? ""), lead \(c.lead.map { $0.p.name ?? "" })\n"
    default: log += "?? \(line)\n" }
    return 0.3 }
  static func named(_ t: String, in p: Node, _ e: Editor) -> Node? { for k in e.kids(p) { if k.p.name == t { return k }; if let n = named(t, in: k, e) { return n } }; return nil }
}
