import AppKit
import FigCodec

/// Test commands for borders per side, variables behind numbers, sections, grids and letter shapes.
extension Driver {
  private func search<T: NSView>(_ v: NSView, _ f: (T) -> Bool) -> T? { if let t = v as? T, f(t) { return t }; for k in v.subviews { if let r: T = search(k, f) { return r } }; return nil }
  private var rows: MenuRows? { Popup.current?.contentView.flatMap { search($0) { _ in true } } }
  func gaps(_ w: [String], _ line: String) -> Double? {
    let rest = w.dropFirst().joined(separator: " "), e = editor
    switch w[0] {
    case "fieldmenu":      // fieldmenu Help : opens the small menu at the end of a field
      guard let r = e.root, let v: Field = search(r, { ($0.toolTip ?? "").hasPrefix(rest) && !$0.isHiddenOrHasHiddenAncestor }) else { log += "NOT FOUND field\n"; break }; v.scrollToVisible(v.bounds); _ = v.accessibilityPerformShowMenu(); return 0.6
    case "named":          // named Card : selects the first layer on the page with that name
      var hit: Node?; func go(_ n: Node) { for k in e.kids(n) where hit == nil { if k.p.name == rest { hit = k; return }; go(k) } }; if let p = e.canvas.page { go(p) }
      if let n = hit { _ = e.seek(n.index) } else { log += "NOT FOUND layer\n" }; return 0.7
    case "entries": log += "entries: \(rows?.entries.prefix(24).map { ($0.kind == .header ? "# " : "") + $0.title + ($0.checked ? " *" : "") + ($0.shortcut.isEmpty ? "" : " [\($0.shortcut)]") }.joined(separator: ", ") ?? "none open")\n"
    case "entry":          // entry Title : picks that line of the open menu
      guard let r = rows, let i = r.entries.firstIndex(where: { $0.usable && $0.title.hasPrefix(rest) }) else { log += "NOT FOUND entry\n"; break }; r.choose(i); return 0.6
    case "run":            // run Title : a command of the menu bar
      func go(_ m: NSMenu) -> Bool { for i in m.items { if i.title == rest, let a = i.action { return NSApp.sendAction(a, to: i.target, from: i) }; if let s = i.submenu, go(s) { return true } }; return false }
      if NSApp.mainMenu.map(go) != true { log += "NOT FOUND command\n" }; return 0.4
    case "tell":           // tell : what the format says about the selected layer
      guard let n = e.canvas.selected, let g = e.engine else { log += "tell: nothing\n"; break }
      let b = g.sync { g.scene.bindings(n) }.sorted { $0.key < $1.key }.map { k, v in "\(k):\(g.scene.modes.name(v) ?? "?")" }
      let t = CACurrentMediaTime(); for _ in 0..<20 { e.wireVariables([n]) }; let wired = (CACurrentMediaTime() - t) * 50, q = CACurrentMediaTime(); for _ in 0..<20 { _ = g.sync { g.scene.handoff(n) } }; let marked = (CACurrentMediaTime() - q) * 50
      log += "tell: \(n.p.type ?? "") \(n.p.name ?? "") in \(n.parent?.p.name ?? "") \(n.parent?.p.type ?? ""), borders \(n.strokeSides), links \(b), columns \(n.gridColumns.count) rows \(n.gridRows.count) spans \(n.spans), mark \(g.sync { g.scene.handoff(n) }), fill \(n.p.fills?.first?.colorLink.flatMap { g.scene.modes.name($0) } ?? "own"), pages \(g.scene.pages.count), \(String(format: "variables %.2f ms, mark %.2f ms", wired, marked))\n"
    default: return nil }
    return 0.25 }
}
