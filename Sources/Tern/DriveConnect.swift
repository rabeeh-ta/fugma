import AppKit
import FigCodec

extension Driver {
  /// Test commands for connections on the canvas: chosen, several at once, dragged, copied. nil for a line it does not know.
  func connecting(_ w: [String]) -> Double? {
    let e = editor, m = e.linker, r = m.arrows, c = e.canvas
    func title(_ n: Node?) -> String { n?.p.name ?? "-" }
    func spot(_ p: CGPoint) -> CGPoint { let q = c.screen(CGRect(origin: p, size: .zero)).origin; return r.convert(q, to: nil) }
    var held: NSView?
    func mouse(_ t: NSEvent.EventType, _ p: NSPoint, _ f: NSEvent.ModifierFlags = [], _ n: Int = 1) {
      guard let v = NSEvent.mouseEvent(with: t, location: p, modifierFlags: f, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: e.window.windowNumber, context: nil, eventNumber: 0, clickCount: n, pressure: 1) else { return }
      switch t { case .leftMouseDown: held = e.window.contentView?.hitTest(p); held?.mouseDown(with: v); case .leftMouseDragged: held?.mouseDragged(with: v); case .leftMouseUp: held?.mouseUp(with: v); default: break } }
    /// A place on the page: "Frame" for its middle, "empty" for a free one, or two numbers.
    func place(_ l: ArraySlice<String>) -> CGPoint? {
      guard let f = l.first else { return nil }; if let x = Double(f), l.count > 1, let y = Double(l[l.startIndex + 1]) { return CGPoint(x: x, y: y) }
      if f == "empty" { let v = c.visiblePage.insetBy(dx: 40 / c.zoom, dy: 90 / c.zoom); for y in 0..<30 { for x in 0..<30 { let p = CGPoint(x: v.minX + v.width * CGFloat(x) / 30, y: v.minY + v.height * CGFloat(y) / 30); if m.isEmpty(p), r.arrow(at: c.screen(CGRect(origin: p, size: .zero)).origin) == nil, !c.covered(spot(p)) { return p } } }; return nil }
      func find(_ n: Node) -> Node? { for k in e.kids(n) { if k.p.name == f { return k }; if let q = find(k) { return q } }; return nil }; return c.page.flatMap(find).map { CGPoint(x: $0.pageFrame.midX, y: $0.pageFrame.midY) } }
    func pull(_ a: NSPoint, _ b: NSPoint, _ f: NSEvent.ModifierFlags) { mouse(.leftMouseDown, a, f); for i in 1...10 { let k = CGFloat(i) / 10; mouse(.leftMouseDragged, NSPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k), f) } }
    // Undo steps are told apart by events, and there are none here.
    if let v = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) { NSApp.postEvent(v, atStart: false) }
    let f: NSEvent.ModifierFlags = w.contains("shift") ? .shift : []
    switch w[0] {
    case "noodles":    // every arrow with what it leads to, what is chosen, the panel and the window
      func rows(_ v: NSView) -> [LinkRow] { v.subviews.flatMap { ($0 as? LinkRow).map { [$0] } ?? rows($0) } }; let s = SideWindow.current, l = r.shown.enumerated().map { i, a in "\(i) \(title(a.node))>\(a.goal.map { t in e.engine?.sync { e.engine!.scene.title(t) } ?? "" } ?? a.icon)\(a.strong ? "*" : "")" }
      log += "   arrows: \(l.joined(separator: ", "))\n   chosen: \(m.picks.map { title($0.node) }), layers \(e.picked.map { title($0) }), panel \(rows(e.handover.panel).map { "\($0.when) > \($0.to)\($0.glows ? "*" : "")" }), window \(s.map { "\($0.aside.title)\($0.alphaValue < 1 ? " hidden" : "")" } ?? "none")\n"
    case "noodleset":  // noodleset 1 Dissolve : picks that from the nth list of the window
      func drops(_ v: NSView) -> [Dropdown] { v.subviews.flatMap { ($0 as? Dropdown).map { [$0] } ?? drops($0) } }; let l = SideWindow.current.map { drops($0.page) } ?? []; if w.count == 1 { log += "   lists: \(l.map { $0.isMixed ? "Mixed" : $0.items.indices.contains($0.index) ? $0.items[$0.index] : "-" })\n"; break }
      let i = Int(w[1]) ?? 0, name = w.dropFirst(2).joined(separator: " "); guard l.indices.contains(i), let k = l[i].items.firstIndex(of: name) else { log += "   no such choice: \(l.indices.contains(i) ? l[i].items : [])\n"; break }; l[i].pick(k); return 0.6
    case "noodlerows": // what was read, and which of them match
      log += m.rows.flatMap { r in zip(r.items, r.alike).map { i, k in "   \(title(r.node.map(m.top)))/\(title(r.node)) \(i.way) \(k.map { "\($0 & 0xffff)" } ?? "-") \(r.node.flatMap { n in e.engine?.sync { e.engine!.scene.likeness(n) } } ?? "-")\n" } }.joined()
    case "noodlepress": // noodlepress Select matching : a button of the window or the panel, by the start of its name
      func all(_ v: NSView) -> [Button] { v.subviews.flatMap { ($0 as? Button).map { [$0] } ?? all($0) } }; let name = w.dropFirst().joined(separator: " "), l = (SideWindow.current.map { all($0.contentView!) } ?? []) + all(e.handover.panel)
      if let b = l.first(where: { $0.title.hasPrefix(name) || ($0.toolTip ?? "").hasPrefix(name) }) { _ = b.accessibilityPerformPress() } else { log += "   NOT FOUND button: \(l.map { $0.title.isEmpty ? $0.toolTip ?? "" : $0.title })\n" }; return 0.6
    case "noodle":     // noodle 2 [shift] : clicks that arrow
      let l = r.shown, i = Int(w[1]) ?? 0; guard l.indices.contains(i) else { log += "   NOT FOUND arrow\n"; break }; let p = r.convert(l[i].points[13], to: nil); if e.window.contentView?.hitTest(p) !== r { log += "   not on it\n" }; mouse(.leftMouseDown, p, f); mouse(.leftMouseUp, p, f); return 0.6
    case "noodledrag": // noodledrag 2 Home [stay|esc] : drags that arrow there
      let l = r.shown, i = Int(w[1]) ?? 0; guard l.indices.contains(i), let to = place(w.dropFirst(2)) else { log += "   NOT FOUND\n"; break }
      pull(r.convert(l[i].points[20], to: nil), spot(to), []); if w.last == "esc" { log += "   called off: \(r.stop())\n" }; if w.last != "stay" { mouse(.leftMouseUp, spot(to)) }; return 0.6
    case "noodlebox":  // noodlebox x y x y [shift] [stay|esc] : a selection box over that part of the page
      guard let a = place(w[1...2]), let b = place(w[3...4]) else { break }; pull(spot(a), spot(b), f); if w.last == "esc" { log += "   called off: \(c.arranger.cancel())\n" }; if w.last != "stay" { mouse(.leftMouseUp, spot(b), f) }; return 0.6
    case "pointat":    // pointat Home|x y|off : the pointer is there, without a press
      guard w[1] != "off" else { r.point(nil); return 0.3 }; guard let p = place(w.dropFirst(1)) else { log += "   NOT FOUND\n"; break }; if let v = NSEvent.mouseEvent(with: .mouseMoved, location: spot(p), modifierFlags: [], timestamp: 0, windowNumber: e.window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) { c.mouseMoved(with: v); r.mouseMoved(with: v) }
    case "plugs":      // the circles that connections are dragged from
      log += "   plugs: \(r.knobs.map { k in "\(title(k.node)) \(k.side)\(r.pointer.flatMap(r.knob(at:))?.node === k.node ? " plus" : "")" })\n"
    case "plugdrag":   // plugdrag 0 Home [stay] : pulls that one there
      let i = Int(w[1]) ?? 0; guard r.knobs.indices.contains(i), let to = place(w.dropFirst(2)) else { log += "   NOT FOUND\n"; break }; let a = r.convert(r.knobs[i].at, to: nil); if e.window.contentView?.hitTest(a) !== r { log += "   not on it\n"; break }
      pull(a, spot(to), []); if w.last != "stay" { mouse(.leftMouseUp, spot(to)) }; return 0.6
    case "handledrag": // handledrag Home [stay] : a new connection from what is selected
      guard let h = r.handle, let to = place(w.dropFirst(1)) else { log += "   NOT FOUND\n"; break }; pull(r.convert(h, to: nil), spot(to), []); if w.last != "stay" { mouse(.leftMouseUp, spot(to)) }; return 0.6
    case "playroll": e.browser.player?.wheel(CGPoint(x: 300, y: 300), CGPoint(x: Double(w[1])!, y: Double(w[2])!))   // playroll dx dy: the wheel, also sideways
    case "pageat":     // pageat -200 -100 : that place of the page comes to the top left corner
      if let x = Double(w[1]), let y = Double(w[2]) { c.shiftView(x - c.origin.x, y - c.origin.y) }
    case "shifthold":  // shifthold on|off|press : Shift goes down or up, or something in the window is pressed
      guard let s = SideWindow.current else { log += "   no window\n"; break }
      if w[1] == "press" { if let v = NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 60, y: 60), modifierFlags: [], timestamp: 0, windowNumber: s.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { log += "   in the window: \(v.window === s)\n"; s.heard(v) } }
      else if let v = NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: w[1] == "on" ? .shift : [], timestamp: 0, windowNumber: e.window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 56) { s.heard(v) }
      log += "   \(s.alphaValue == 0 ? "hidden" : "shown"), \(s.ignoresMouseEvents ? "lets the pointer through" : "takes the pointer")\n"
    case "flows":      // the names of flows on the canvas
      log += "   flows: \(m.flows.map { f in "\(f.name)@\(e.engine?.sync { e.engine!.scene.title(f.screen) } ?? "")\(r.label(of: f.screen) == nil ? " hidden" : "")" }), layers \(e.picked.map { title($0) }), typing \(e.nameTyping.isOpen), playing \(e.browser.player != nil)\n"
    case "flowpress":  // flowpress 1 name|play [twice] : a press on that name, or on its sign for playing
      let l = m.flows, i = (Int(w[1]) ?? 1) - 1; guard l.indices.contains(i), let b = r.label(of: l[i].screen) else { log += "   NOT FOUND flow\n"; break }; let p = r.convert(CGPoint(x: w[2] == "play" ? b.maxX - 12 : b.minX + 12, y: b.midY), to: nil); if e.window.contentView?.hitTest(p) !== r { log += "   not on it\n" }
      guard e.window.contentView?.hitTest(p) === r else { break }; for k in 1...(w.contains("twice") ? 2 : 1) { mouse(.leftMouseDown, p, f, k); mouse(.leftMouseUp, p, f, k) }; return 0.6
    case "flowdrag":   // flowdrag 1 Home|empty|x y [stay|esc] : carries that name there
      let l = m.flows, i = (Int(w[1]) ?? 1) - 1; guard l.indices.contains(i), let b = r.label(of: l[i].screen), let to = place(w.dropFirst(2)) else { log += "   NOT FOUND\n"; break }
      let p = r.convert(CGPoint(x: b.minX + 12, y: b.midY), to: nil); guard e.window.contentView?.hitTest(p) === r else { log += "   not on it\n"; break }; pull(p, spot(to), []); if w.last == "esc" { log += "   called off: \(r.stop())\n" }; if w.last != "stay" { mouse(.leftMouseUp, spot(to)) }; return 0.6
    case "flowtype":   // flowtype Sign up : types over the name that is open and presses Return
      if let t = e.window.firstResponder as? NSTextView { t.insertText(w.dropFirst().joined(separator: " "), replacementRange: NSRange(location: 0, length: t.string.utf16.count)); t.insertNewline(nil) } else { log += "   nothing to type in\n" }; return 0.6
    case "pageclick":  // pageclick Home [shift] : a click there
      guard let p = place(w.dropFirst(1)) else { log += "   NOT FOUND\n"; break }; mouse(.leftMouseDown, spot(p), f); mouse(.leftMouseUp, spot(p), f); return 0.6
    default: return nil }
    return 0.3 }
}
