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
    case "playwalk": // playwalk 40 : uses that many links one after the other, whatever starts them, and tells numbers only: no names
      guard let p, let g = editor.engine, let most = Int(w[1]) else { log += "   not playing\n"; break }; var tally: [String: Int] = [:], seen = Set([p.now.stage.index]), k = 0, worst = 0.0
      func next() {
        guard k < most, editor.browser.player === p else { log += "   walked \(k), screens \(seen.count), longest step \(Int(worst)) ms, made again \(p.renewTimes.count) times, " + tally.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", ") + "\n"; return }
        let l = p.now.spots.flatMap { q in q.links.map { (q.node, $0) } }.filter { !$0.1.every.contains { if case .url = $0.kind { return true }; return false } }; k += 1; guard !l.isEmpty else { tally["no links here", default: 0] += 1; if k < most { p.goBack() }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: next); return }
        let (n, x) = l[(k * 13) % l.count], t = CACurrentMediaTime(); if let n { let did = p.run(x, n); tally["\(x.event) \(x.every.map { "\($0.kind)".prefix(5) }.joined(separator: "+"))\(did ? "" : " nothing")", default: 0] += 1 }; worst = max(worst, (CACurrentMediaTime() - t) * 1000); seen.insert(p.now.stage.index)
        let ok = g.sync { p.now.stage.holds(p.now.stage.screen) }; if !ok { tally["LOST", default: 0] += 1 }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: next) }
      next(); return Double(most) * 0.6 + 1
    case "playrare": // playrare 10 14 : looks for that many seconds which kinds of links the page has, then uses one of each kind on its own screen, at most 14
      guard let p, let g = editor.engine, let long = Double(w[1]), let most = Int(w[2]) else { log += "   not playing\n"; break }; typealias Found = (screen: Int, kind: String); var found: [String: Found] = [:], looked = 0, broken = 0; let end = Date().addingTimeInterval(long)
      func kind(_ x: Link) -> String { "\(x.event) " + x.every.map { "\($0.kind)".prefix(5) + ($0.curve.contains("SPRING") ? " spring" : $0.curve == "CUSTOM_CUBIC" ? " curve" : "") + ($0.resetsPlaces ? " resets" : "") + ($0.older ? " older" : "") }.joined(separator: "+") }
      for i in g.sync({ g.scene.screens(g.scene.pages[editor.pageIndex]) }) { guard Date() < end else { break }; looked += 1; autoreleasepool { g.sync { guard let st = try? Stage(g.scene, screen: i, ground: g.scene.pages[editor.pageIndex]) else { broken += 1; return }; st.each { n in for x in st.links(n) where !x.every.contains(where: { if case .url = $0.kind { return true }; return false }) { let q = kind(x); if found[q] == nil { found[q] = (i, q) } }; return true } } } }
      let l = found.values.sorted { $0.kind < $1.kind }.prefix(most); var said: [String] = [], k = 0
      func next() { guard k < l.count, editor.browser.player === p else { log += "   looked at \(looked) screens, \(broken) can't be played, kinds \(found.count): " + said.joined(separator: "; ") + "\n"; return }; let x = l[l.startIndex + k]; k += 1; p.restart(at: x.screen)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { let was = p.now.stage.index, s = p.now.spots.lazy.compactMap { q in q.links.first { kind($0) == x.kind }.map { (q.node, $0) } }.first; if let s, let n = s.0 { let did = p.run(s.1, n); said.append("\(x.kind): \(did ? "yes" : "nothing")\(p.now.stage.index != was ? ", another screen" : "")") } else { said.append("\(x.kind): not found") }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: next) } }
      next(); return Double(l.count) * 1.35 + 1
    case "playsame": // whether everything on the screen is up to date: a picture of it, everything drawn again, and another picture
      guard let p, let l = p.now.canvas.layer else { log += "   not playing\n"; break }; let c = p.now.canvas
      func shot() -> [UInt8] { c.inOrder(); CATransaction.flush(); let w = Int(l.bounds.width), h = Int(l.bounds.height); guard let q = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let d = q.data else { return [] }; l.render(in: q); return Array(UnsafeBufferPointer(start: d.assumingMemoryBound(to: UInt8.self), count: w * h * 4)) }
      let a = shot(); c.invalidate([.infinite]); DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { let b = shot(), n = a.count == b.count ? Swift.zip(a, b).reduce(0) { $0 + (abs(Int($1.0) - Int($1.1)) > 8 ? 1 : 0) } : -1; self.log += "   drawn again: \(n) bytes differ of \(a.count)\n" }; return 1
    case "playvalues": // what the prototype changed, what the screen has for it, and how long that took
      guard let p, let g = editor.engine else { log += "   not playing\n"; break }; log += "   " + g.sync { "values \(p.values?.words(g.scene.modes) ?? []), screen has them \(p.now.stage.values === p.values)" } + String(format: ", made again %d times, longest %.1f ms\n", p.renewTimes.count, p.renewTimes.max() ?? 0)
    case "playsee": // playsee Path/To_layer ... : what these layers show
      guard let p, let g = editor.engine else { log += "   not playing\n"; break }; for q in w.dropFirst() { guard let n = layer(q) else { log += "   NOT FOUND \(q)\n"; continue }; log += "   " + g.sync { let f = n.pageFrame; return "\(q): \(n.p.visible == false ? "hidden " : "")\(n.p.text.map { "\"\($0)\" " } ?? "")\(p.now.stage.state(n).map { g.scene.title($0) + " " } ?? "")\(n.p.fills?.first.map { "#" + $0.color.prefix(3).map { String(format: "%02X", Int(($0 * 255).rounded())) }.joined() + " " } ?? "")\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height))" } + "\n" }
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
