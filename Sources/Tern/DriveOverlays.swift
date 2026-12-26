import AppKit
import FigCodec

extension Driver {
  /// Test words for overlays on the canvas and for the window of an interaction, with real presses. nil for a line it does not know.
  func overlaying(_ w: [String]) -> Double? {
    guard w[0] == "ov", w.count > 1 else { return nil }; let e = editor, m = e.linker, r = m.arrows, c = e.canvas, rest = w.dropFirst(2).joined(separator: " ")
    func all<T: NSView>(_ v: NSView) -> [T] { v.subviews.flatMap { ($0 as? T).map { [$0] } ?? all($0) } }
    func layer(_ s: String) -> Node? { var n = c.page; for k in s.split(separator: "/") { let name = k.replacingOccurrences(of: "_", with: " "); n = n.flatMap { q in e.kids(q).last { $0.p.name == name } } }; return n }
    var held: NSView?
    func mouse(_ t: NSEvent.EventType, _ p: CGPoint) {
      let q = r.convert(p, to: nil); guard let v = NSEvent.mouseEvent(with: t, location: q, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: e.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
      switch t { case .leftMouseDown: held = e.window.contentView?.hitTest(q); held?.mouseDown(with: v); case .leftMouseDragged: held?.mouseDragged(with: v); case .leftMouseUp: held?.mouseUp(with: v); default: c.mouseMoved(with: v); r.mouseMoved(with: v) } }
    func tell() {
      let s = SideWindow.current, g = r.ghost, words = (all(e.handover.panel) as [Group]).map(\.title).filter { !$0.isEmpty }
      log += "   selected \(c.selection.map { $0.p.name ?? "" }), \(m.picks.count) chosen, window \(s?.aside.title ?? "none"), groups \(words)\n   signs \(r.signTiles.filter { $0.screen >= 0 && !$0.layer.isHidden }.map { t in m.tops().first { $0.index == t.screen }?.p.name ?? "?" }.sorted()), sign chosen \(m.signed != nil), overlay by hand \(g.isHidden ? "none" : "\(Int(g.frame.width))x\(Int(g.frame.height)) picture \(g.contents != nil)"), offset \(r.placing.map { "\(Int($0.offset.x)),\(Int($0.offset.y))" } ?? "-"), alike \(r.kin.compactMap(\.node).map { $0.p.name ?? "" }), \(Set(r.shown.map { ObjectIdentifier($0.node) }).count) layers with arrows, of the selected and in instances \(r.shown.filter { a in c.selection.contains { $0 === a.node } || a.node.insideInstance || a.node.p.type == "INSTANCE" }.map { $0.node.p.name ?? "" }), \(r.shown.filter(\.several).count) with several actions, keyboard \(type(of: e.window.firstResponder ?? e.window))/\(s.map { "\(type(of: $0.firstResponder ?? $0))" } ?? "-")\n" }
    switch w[1] {
    case "asked": log += "   asked: \(Sheet.asked.replacingOccurrences(of: "\n", with: " ")), opened \(Driver.opened)\n"     // the last question, and the web addresses that would have opened
    case "tell": tell()                                                               // what the prototype tab shows about overlays
    case "sign": if let t = layer(rest), let s = r.signTiles.first(where: { $0.screen == t.index && !$0.layer.isHidden }) { let p = CGPoint(x: s.layer.frame.midX, y: s.layer.frame.midY); mouse(.leftMouseDown, p); mouse(.leftMouseUp, p) } else { log += "   no such sign\n" }     // ov sign First : a press on it
    case "drag": if w.count > 3, let x = Double(w[2]), let y = Double(w[3]) { let f = r.ghost.frame, a = CGPoint(x: f.midX, y: f.midY), z = c.zoom; mouse(.leftMouseDown, a); for i in 1...10 { let k = CGFloat(i) / 10; mouse(.leftMouseDragged, CGPoint(x: a.x + x * z * k, y: a.y + y * z * k)) }; mouse(.leftMouseUp, CGPoint(x: a.x + x * z, y: a.y + y * z)) }     // ov drag 30 -10 : the overlay that is placed by hand, so far on the page
    case "point": if let n = layer(rest) { let f = c.screen(n.pageFrame); mouse(.mouseMoved, CGPoint(x: f.midX, y: f.midY)) } else { log += "   NOT FOUND \(rest)\n" }     // ov point One/Title : the pointer rests there
    case "button":                                                                   // ov button Add action=Back : presses it in the panel or the window, then picks that from its list
      let q = rest.components(separatedBy: "="), l = (all(e.handover.panel) as [Button]) + (SideWindow.current?.contentView.map { all($0) as [Button] } ?? []); guard let b = l.first(where: { $0.toolTip == q[0] || $0.title == q[0] }) else { log += "   no such button\n"; break }; _ = b.accessibilityPerformPress()
      if q.count > 1 { let v = Popup.current?.contentView.flatMap { (all($0) as [MenuRows]).first }; if let x = v?.entries.first(where: { $0.title == q[1] }) { Popup.current?.close(); x.run() } else { log += "   not in the list: \(v?.entries.map(\.title) ?? [])\n" } }
    case "choices": let l = (all(e.handover.panel) as [Dropdown]) + (SideWindow.current.map { all($0.page) as [Dropdown] } ?? []); if let d = l.first(where: { $0.toolTip == rest }) { log += "   \(rest): \(d.custom?().map { ($0.checked ? "*" : "") + $0.title } ?? d.items)\n" } else { log += "   no such list\n" }     // ov choices Action : what a list offers
    case "pull": if w.count > 3, let x = Double(w[2]), let y = Double(w[3]), let g = SideWindow.current.flatMap({ s in (all(s.page) as [Control]).first { $0 is SpringBox || $0 is CurveBox } }) {     // ov pull 40 0 [-50 -50] : the curve in the window, from its middle or from so far beside that
        func send(_ t: NSEvent.EventType, _ p: NSPoint) { if let v = NSEvent.mouseEvent(with: t, location: g.convert(p, to: nil), modifierFlags: [], timestamp: 0, windowNumber: g.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { switch t { case .leftMouseDown: g.mouseDown(with: v); case .leftMouseDragged: g.mouseDragged(with: v); default: g.mouseUp(with: v) } } }
        let o = w.count > 5 ? (Double(w[4]) ?? 0, Double(w[5]) ?? 0) : (0, 0), a = NSPoint(x: g.bounds.midX + o.0, y: g.bounds.midY + (g.isFlipped ? -o.1 : o.1)); send(.leftMouseDown, a); send(.leftMouseDragged, NSPoint(x: a.x + x, y: a.y + (g.isFlipped ? -y : y))); send(.leftMouseUp, a) } else { log += "   no curve\n" }
    default: log += "   ?? ov \(w[1])\n" }
    return 0.7 }
}
