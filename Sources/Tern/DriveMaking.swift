import AppKit
import FigCodec

/// Test commands for making components.
extension Driver {
  func making(_ w: [String], _ line: String) -> Bool {
    let e = editor, c = e.canvas; guard let g = e.engine else { return false }
    switch w[0] {
    case "putcopy":       // putcopy <name> : a copy of a component in the middle of the view
      e.browser.parts { l in if let k = l.first(where: { $0.name == String(line.dropFirst(8)) }) { e.place(k.node) } else { self.log += "no component of that name\n" } }
    case "dropin":        // dropin <x> <y> <name> : what letting go of a component from the list does at that place of the page
      let name = w.dropFirst(3).joined(separator: " "), p = CGPoint(x: Double(w[1]) ?? 0, y: Double(w[2]) ?? 0); e.browser.parts { l in if let k = l.first(where: { $0.name == name }) { e.place(k.node, at: p) } else { self.log += "no component of that name\n" } }
    case "named":         // named a,b : selects layers of the open page by name
      let want = line.dropFirst(6).split(separator: ",").map(String.init); var out: [Node] = []; func look(_ n: Node) { for k in e.kids(n) { if let x = k.p.name, want.contains(x), !out.contains(where: { $0.p.name == x }) { out.append(k) }; look(k) } }
      if let p = c.page { look(p) }; c.select(out); e.fill(c.selected); if out.count != want.count { log += "named: found \(out.count)\n" }
    case "about":
      for n in c.selection { log += g.sync { "about: \(n.p.type ?? "") '\(n.p.name ?? "")' main=\(g.scene.mainProperties(n).map { "\($0.name):\($0.links)" }) grid=\(g.scene.variantGrid(n).map { "\($0.name)=\($0.now)\($0.values)" }) copy=\(g.scene.variantAxes(n).map { "\($0.name)=\($0.now)" })\(g.scene.properties(n).map { "\($0.name)=\($0.value.map { "\($0)" } ?? "-")" })" } + "\n" }
    case "variant":       // variant <property> <value> : the choice in the panel of a copy
      guard let n = c.selected else { break }; e.act { g in guard let i = g.scene.variant(n, w[1..<w.count - 1].joined(separator: " "), w[w.count - 1]) else { throw Refusal("no such variant") }; return (try g.scene.swap(n, to: i), nil) }
    case "makeprop":      // makeprop <field> : a property from the selected layer
      guard let n = c.selected, let f = LinkField(rawValue: w[1]) else { break }; e.act { g in (try g.scene.makeProperty(n, f).0, nil) }
    default: return false }
    return true
  }
}
