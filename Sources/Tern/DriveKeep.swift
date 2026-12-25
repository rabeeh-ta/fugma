import AppKit
import FigCodec

extension Driver {
  /// Test commands for what a prototype keeps, and for the boxes that say so. nil for a line it does not know.
  func keeping(_ w: [String]) -> Double? {
    func boxes(_ v: NSView) -> [Toggle] { v.subviews.flatMap { ($0 as? Toggle).map { [$0] } ?? boxes($0) } }
    func word(_ v: NSView) -> String? {
      if let t = v as? NSTextField { return t.stringValue }; if let t = v as? Toggle { let on = t.isOn; return (on == nil ? "(-) " : on == true ? "(x) " : "( ) ") + t.title }
      if let b = v as? Button { return "[" + (b.title.isEmpty ? b.toolTip ?? "" : b.title) + "]" }
      if let d = v as? Dropdown { return "<" + (d.isMixed ? "Mixed" : d.items.indices.contains(d.index) ? d.items[d.index] : "") + ">" }; return nil }
    func words(_ v: NSView) -> [String] { var out: [String] = []; for k in v.subviews where !k.isHidden { if let s = word(k) { out.append(s) } else { out += words(k) } }; return out }
    let p = editor.browser.player
    /// A layer on the screen that is played, by the names that lead there. The first one is anywhere, on top first.
    func layer(_ s: String) -> Node? { guard let p, let g = editor.engine else { return nil }; let l = s.split(separator: "/").map { $0.replacingOccurrences(of: "_", with: " ") }
      return g.sync { var hit: Node?; p.now.stage.each { if $0.p.name == l[0] { hit = $0 }; return true }; for k in l.dropFirst() { hit = hit?.children.first { $0.p.name == k } }; return hit } }
    func spot(_ n: Node) -> CGPoint { let f = p!.now.canvas.screen(n.pageFrame); return CGPoint(x: f.midX, y: f.midY) }
    switch w[0] {
    case "asidewords":      // all words in the window beside the panel, with its lists, boxes and buttons
      log += "   window: \(SideWindow.current.map { words($0.page).joined(separator: " | ") } ?? "none")\n"
    case "panelwords": log += "   panel: \(words(editor.handover.panel).joined(separator: " | "))\n"
    case "tickbox":       // tickbox Reset scroll position : presses that box in the window or the panel
      let name = w.dropFirst().joined(separator: " "), l = (SideWindow.current.map { boxes($0.page) } ?? []) + boxes(editor.handover.panel); if let b = l.first(where: { $0.title == name }) { b.changed(b.isOn != true) } else { log += "   NOT FOUND box: \(l.map(\.title))\n" }; return 0.6
    case "olderlinks": if let g = editor.engine { log += "   older interactions: \(g.sync { g.scene.olderLinks() })\n" }
    case "playkept":  // which screen, how far it is scrolled, and what on it isn't as in the design
      guard let p, let g = editor.engine else { log += "   not playing\n"; break }; let s = p.now!, t = s.stage; log += "   " + g.sync { "\(g.scene.title(t.index)) at \(Int(s.canvas.origin.x.rounded())),\(Int(s.canvas.origin.y.rounded())), turned \(t.turned.map { "\($0.p.name ?? "") > \(t.state($0).map(g.scene.title) ?? "")" }.sorted()), scrolled \(t.moved.map { "\($0.node.p.name ?? "") \(Int($0.at.x)),\(Int($0.at.y))" }.sorted()), over \(t.over.count)" } + ", ready \(p.kept.count)\n"
    case "protoground": // protoground 3366CC : types that color for around the prototypes. protoground open : opens the picker. Nothing: says it
      let f = editor.linker.ground.field; if w.count == 1 { log += "   background \(f.hex.value), shown \(f.window != nil)\n" } else if w[1] == "open" { f.swatch.open() } else { f.hex.commit(w[1]) }
    case "playlayers": // what lies on what at this moment, two levels deep
      guard let q = p?.layer?.presentation() else { log += "   not playing\n"; break }
      func tell(_ l: CALayer, _ deep: Int) { let b = l.backgroundColor?.components?.map { Int(($0 * 255).rounded()) } ?? []; log += "   " + String(repeating: "  ", count: deep) + "\(l.delegate.map { "\(type(of: $0))" } ?? "layer") \(l.isHidden ? "hidden " : "")\(l.opacity) \(b) \(Int(l.frame.minX)),\(Int(l.frame.minY)) \(Int(l.frame.width))x\(Int(l.frame.height))\(l.contents == nil ? "" : " picture")\n"; if deep < 3 { for k in l.sublayers ?? [] { tell(k, deep + 1) } } }
      tell(q, 0)
    case "playaround": // the color around the screens: what the page says, and what is there
      guard let p, let g = editor.engine else { log += "   not playing\n"; break }; let c = g.sync { g.scene.playSetting(editor.pageIndex).ground }, l = p.subviews.compactMap { v in v.layer?.backgroundColor.map { "\(type(of: v)) \($0.components?.map { Int(($0 * 255).rounded()) } ?? [])" } }
      log += "   page \(c.map { "\($0)" } ?? "none"), around \(p.around), layers \(p.layer?.backgroundColor?.components ?? []) \(l)\n"
    case "playon":    // playon Card/Inner_tick : a click on that layer
      guard let p, let n = layer(w[1]) else { log += "   NOT FOUND \(w[1])\n"; break }; let at = spot(n); p.move(at); p.down(at); p.up(at); return w.count > 2 ? 0.12 : 0.5   // playon Card now : goes on at once
    case "playover":  // playover To_two : the pointer goes there
      guard let p, let n = layer(w[1]) else { log += "   NOT FOUND \(w[1])\n"; break }; p.move(spot(n)); return 0.5
    case "playrollon": // playrollon List 0 -100 : the wheel over that layer
      guard let p, let n = layer(w[1]), let x = Double(w[2]), let y = Double(w[3]) else { log += "   NOT FOUND \(w[1])\n"; break }; p.wheel(spot(n), CGPoint(x: x, y: y)); return 0.4
    case "playwhere": // playwhere Head : where that layer is in the window
      guard let p, let n = layer(w[1]) else { log += "   NOT FOUND \(w[1])\n"; break }; let f = p.now.canvas.screen(n.pageFrame); log += "   \(w[1]) at \(Int(f.minX.rounded())),\(Int(f.minY.rounded())) \(Int(f.width.rounded()))x\(Int(f.height.rounded())), stuck \(Int(p.now.stage.stuck(n)))\n"
    default: return nil }
    return 0.3 }
}
