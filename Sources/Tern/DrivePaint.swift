import AppKit
import FigCodec

extension Driver {
  /// Controls in the window by what they are called: tap Name, tapn 2 Name for the second one.
  func paintwork(_ w: [String], _ line: String) -> Bool {
    func called(_ s: String) -> [NSView] {
      func go(_ v: NSView) -> [NSView] { v.isHidden || v.alphaValue == 0 ? [] : ((v.accessibilityLabel() == s || v.toolTip == s || v.toolTip?.hasPrefix(s + "\n") == true || (v as? Button)?.title == s) && v is Control ? [v] : []) + v.subviews.flatMap(go) }
      let l = go((Popup.current ?? editor.window).contentView!); return l.isEmpty ? go(editor.window.contentView!) : l }
    func tap(_ v: NSView) { let p = v.convert(NSPoint(x: v.bounds.midX, y: v.bounds.midY), to: nil), n = v.window!.windowNumber
      for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { if let e = NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: n, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { NSApp.postEvent(e, atStart: false) } } }
    switch w[0] {
    case "look" where w.count > 1, "tap" where w.count > 2 && Double(w[1]) != nil && Double(w[2]) != nil: return false   // a place, not a name: other files know those
    case "tap", "tapn": let k = w[0] == "tap" ? 1 : Int(w[1])!, s = w.dropFirst(w[0] == "tap" ? 1 : 2).joined(separator: " "), l = called(s); if l.count >= k { let v = l[k - 1]; v.scrollToVisible(v.bounds); tap(v); log += "tap \(s): \(l.count) found\n" } else { log += "NOT FOUND \(s)\n" }
    case "place": let s = w.dropFirst().joined(separator: " "); for v in called(s) { let r = v.convert(v.bounds, to: nil), h = v.window!.contentView!.bounds.height; log += "place \(s): x \(Int(r.minX)) to \(Int(r.maxX)), y \(Int(h - r.maxY)) to \(Int(h - r.minY)), \(type(of: v))\n" }
    case "context": mouse(.rightMouseDown, at(w[1], w[2]), []); mouse(.rightMouseUp, at(w[1], w[2]), [])
    case "pagelist": if let g = editor.engine { log += "pages: \(g.sync { g.scene.pages.map(g.scene.title) }) at \(editor.pageIndex), undo=\(editor.undo.canUndo) redo=\(editor.undo.canRedo)\n" }
    case "look": for n in editor.canvas.selection { let e = (n.p.effects ?? []).map { "\($0.type) \($0.offset) r\($0.radius) s\($0.spread) \($0.visible ? "on" : "off") \($0.color.map { Float($0) })" }
      func q(_ l: [Paint]?) -> String { (l ?? []).map { "\($0.type) \($0.color.map { Float($0) }) \($0.stops.map { "\($0.0.map { ($0 * 100).rounded() / 100 })@\(($0.1 * 100).rounded() / 100)" })" }.joined(separator: "; ") }
      log += "look \(n.p.name ?? ""): effects \(e) fills \(q(n.p.fills)) strokes \(q(n.p.strokes)) w\(n.p.strokeWeight ?? -1)\(n.p.type == "LINE" ? " caps \(editor.engine!.sync { editor.engine!.scene.caps(n.index) }) ends \(Scene.ends(n))" : "")\n" }
    case "knobs": let c = editor.canvas; log += "knobs: \((editor.work.knobs?.dots() ?? []).map { let p = c.convert(c.screen(CGRect(origin: $0.at, size: .zero)).origin, to: nil); return "\($0.help) \(Int(p.x)),\(Int(editor.window.contentView!.bounds.height - p.y))" })\n"
    default: return false }
    return true
  }
}
