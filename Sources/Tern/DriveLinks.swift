import AppKit
import FigCodec

extension Driver {
  /// Test commands for making prototypes and for what moves while one plays. nil for a line it does not know.
  func linking(_ w: [String]) -> Double? {
    let e = editor, m = e.linker, r = m.arrows, h = e.handover
    func spot(_ p: CGPoint) -> NSPoint { r.convert(p, to: nil) }
    func middle(_ v: [Double]) -> String { let s = v.sorted(); return s.isEmpty ? "-" : String(format: "%.2f/%.2f of %d", s[s.count / 2], s.last!, s.count) }
    func drops(_ v: NSView) -> [Dropdown] { v.subviews.flatMap { ($0 as? Dropdown).map { [$0] } ?? drops($0) } }
    func rows(_ v: NSView) -> [LinkRow] { v.subviews.flatMap { ($0 as? LinkRow).map { [$0] } ?? rows($0) } }
    func fields(_ v: NSView) -> [Field] { v.subviews.flatMap { ($0 as? Field).map { [$0] } ?? fields($0) } }
    func toggles(_ v: NSView) -> [Toggle] { v.subviews.flatMap { ($0 as? Toggle).map { [$0] } ?? toggles($0) } }
    // A hidden window gets no mouse events, so they go straight to the view that a press there would reach.
    var held: NSView?
    func mouse(_ t: NSEvent.EventType, _ p: NSPoint, _ f: NSEvent.ModifierFlags) {
      guard let v = NSEvent.mouseEvent(with: t, location: p, modifierFlags: f, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: e.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
      switch t { case .leftMouseDown: held = e.window.contentView?.hitTest(p); held?.mouseDown(with: v); case .leftMouseDragged: held?.mouseDragged(with: v); case .leftMouseUp: held?.mouseUp(with: v); default: break } }
    let rest = w.dropFirst(2).joined(separator: " ")
    // Undo steps are told apart by events, and there are none here.
    if let v = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) { NSApp.postEvent(v, atStart: false) }
    switch w[0] {
    case "linkmode": h.choose(w[1] == "on" ? 2 : 0); return 0.6
    case "links":    // what is shown, and what it cost: middle and most, in milliseconds
      log += "   links: \(r.shown.count) arrows, \(r.shown.filter(\.strong).count) strong, handle \(r.handle.map { "\(Int($0.x)),\(Int($0.y))" } ?? "none"), panel \(rows(h.panel).map { "\($0.when) > \($0.to)" }); placing \(middle(r.placed)), reading step \(middle(m.steps)), panel \(String(format: "%.1f", m.filled))\n   choices: \((drops(h.panel) + (SideWindow.current.map { drops($0.page) } ?? [])).map { d in d.items.indices.contains(d.index) ? d.items[d.index] : "-" }), fields \((fields(h.panel) + (SideWindow.current.map { fields($0.page) } ?? [])).map(\.value)), switches \((toggles(h.panel) + (SideWindow.current.map { toggles($0.page) } ?? [])).map(\.isOn))\n"
    case "linkdrag": // linkdrag layer [stay]: pulls the handle to the middle of that screen, like a person does
      guard let a = r.handle, let t = m.tops().first(where: { w[1] == "other" ? $0 !== e.canvas.selected.map(m.top) : $0.index == Int(w[1]) }) else { log += "   no handle or no such screen\n"; break }
      let f = e.canvas.screen(t.pageFrame).intersection(r.bounds), b = CGPoint(x: f.midX, y: f.midY)
      mouse(.leftMouseDown, spot(a), []); for i in 1...12 { let k = Double(i) / 12; mouse(.leftMouseDragged, spot(CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)), []) }; if w.last != "stay" { mouse(.leftMouseUp, spot(b), []) }; return 0.6
    case "linkclick": // linkclick n: clicks the nth arrow
      let l = r.shown.filter { $0.to != nil }, i = Int(w[1]) ?? 0; guard l.indices.contains(i) else { log += "   no such arrow\n"; break }; let q = l[i], p = CGPoint(x: (q.a.x + 3 * q.b.x + 3 * q.c.x + q.d.x) / 8, y: (q.a.y + 3 * q.b.y + 3 * q.c.y + q.d.y) / 8)
      mouse(.leftMouseDown, spot(p), []); mouse(.leftMouseUp, spot(p), []); return 0.6
    case "linkpick": // linkpick n words: picks that choice in the nth list of the panel
      let l = (drops(h.panel) + (SideWindow.current.map { drops($0.page) } ?? [])), i = Int(w[1]) ?? 0; guard l.indices.contains(i), let k = l[i].items.firstIndex(of: rest) else { log += "   no such choice\n"; break }; l[i].pick(k); return 0.6
    case "linkfield": let l = (fields(h.panel) + (SideWindow.current.map { fields($0.page) } ?? [])), i = Int(w[1]) ?? 0; if l.indices.contains(i) { l[i].commit(rest) } else { log += "   no such field\n" }; return 0.6
    case "linkswitch": let l = (toggles(h.panel) + (SideWindow.current.map { toggles($0.page) } ?? [])), i = Int(w[1]) ?? 0; if l.indices.contains(i) { l[i].changed(l[i].isOn != true) } else { log += "   no such switch\n" }; return 0.6
    case "linkpan":   // moves the canvas sixty times and tells what one step costs
      var l: [Double] = []; for i in 0..<60 { let t = CACurrentMediaTime(); e.canvas.origin.x += (i < 30 ? 6 : -6) / e.canvas.zoom; e.canvas.arrange(); l.append((CACurrentMediaTime() - t) * 1000) }; log += "   moving the canvas: \(middle(l)) ms\n"
    case "linkcancel": log += "   called off: \(r.stop())\n"
    case "linkdelete": log += "   removed: \(m.removeChosen())\n"; return 0.6
    case "playhold": e.browser.player?.motion.held = w[1] == "off" ? nil : Double(w[1])   // keeps every movement at that share of its time
    case "playglide": // a scroll of 300 ms: how many steps it had, and where it ended
      guard let q = e.browser.player else { break }; var a = Link.Action(kind: .scroll), n = 0, at: CGFloat = 0; a.move = "SCROLL_ANIMATE"; a.time = 0.3; q.motion.glide(q.now, a) { n += 1; at = $0; return true }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.log += String(format: "   glided in %d steps to %.3f\n", n, at) }; return 0.7
    case "playmotion": if let q = e.browser.player?.motion { log += "   motion: running \(q.running.map { "\($0.show.count) parts \(Int($0.show.pace.time * 1000)) ms: \($0.show.places)" }), ready \(q.spent.map { String(format: "%.1f", $0) }), noted \(q.noted.map { String(format: "%.2f", $0) }), nothing to move \(q.skipped), last \(q.told), longest to put up \(String(format: "%.1f", q.laid)) ms\n" }
    case "playnow":  // playnow name: a picture of the player with everything where it is at this moment
      e.browser.player?.now.canvas.inOrder(); CATransaction.flush(); guard let l = e.browser.player?.layer, let q = l.presentation(), let c = CGContext(data: nil, width: Int(l.bounds.width), height: Int(l.bounds.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { log += "   not playing\n"; break }
      c.translateBy(x: 0, y: CGFloat(c.height)); c.scaleBy(x: 1, y: -1); if !l.isGeometryFlipped { c.translateBy(x: 0, y: CGFloat(c.height)); c.scaleBy(x: 1, y: -1) }; q.render(in: c)
      if let i = c.makeImage(), let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: "\(base)_\(w[1]).png") as CFURL, "public.png" as CFString, 1, nil) { CGImageDestinationAddImage(d, i, nil); CGImageDestinationFinalize(d) }
    default: return fixPlay(w) }
    return 0.3 }
}
