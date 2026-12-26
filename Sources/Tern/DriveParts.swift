import AppKit
import FigCodec

extension Driver {
  /// The list of components, and the window about one:
  ///   assets on | assets               opens the list; what is in it
  ///   assetclick n                     clicks row n
  ///   assetdrag n x y                  drags row n onto the page
  ///   partdrag x y                     drags the large picture there
  ///   partwindow                       what the window shows
  func parts(_ w: [String], _ line: String) -> Double? {
    guard ["assets", "assetclick", "assetdrag", "partdrag", "partwindow"].contains(w[0]) else { return nil }; guard let b = Optional(editor.browser) else { return nil }
    func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }; let list = all(b.library).compactMap { $0 as? QuickList }.first
    switch w[0] {
    case "assets": if w.count > 1 { b.look(1); return 1 }; log += "   assets: \((b.library.data?.components ?? []).map { $0.name })\n"
    // What follows the press waits in the queue before it begins, or the app would take it for itself.
    case "assetclick", "assetdrag":
      guard let list, let n = Int(w[1]) else { log += "FAILED: no list\n"; return 0.1 }; let r = list.rect(n), p = list.convert(NSPoint(x: r.midX, y: r.midY), to: nil)
      Self.held = flags(w); defer { Self.held = nil }     // assetdrag n x y alt cmd : with these keys down
      if w[0] == "assetclick" { let up = event(.leftMouseUp, p, editor.window); NSApp.postEvent(up, atStart: false); list.mouseDown(with: event(.leftMouseDown, p, editor.window)) } else { let q = at(w[2], w[3]); for i in 1...6 { NSApp.postEvent(event(.leftMouseDragged, NSPoint(x: p.x + (q.x - p.x) * CGFloat(i) / 6, y: p.y + (q.y - p.y) * CGFloat(i) / 6), editor.window), atStart: false) }; NSApp.postEvent(event(.leftMouseUp, q, editor.window), atStart: false); list.mouseDown(with: event(.leftMouseDown, p, editor.window)) }
    case "partdrag":
      guard let s = SideWindow.current, let v = s.contentView.map(all)?.compactMap({ $0 as? PartStage }).first else { log += "FAILED: no window\n"; return 0.1 }
      let p = v.convert(NSPoint(x: v.bounds.midX, y: v.bounds.midY), to: nil), to = s.convertPoint(fromScreen: editor.window.convertPoint(toScreen: at(w[1], w[2])))
      for i in 1...6 { NSApp.postEvent(event(.leftMouseDragged, NSPoint(x: p.x + (to.x - p.x) * CGFloat(i) / 6, y: p.y + (to.y - p.y) * CGFloat(i) / 6), s), atStart: false) }; NSApp.postEvent(event(.leftMouseUp, to, s), atStart: false); v.mouseDown(with: event(.leftMouseDown, p, s))
    default:
      guard let s = SideWindow.current, s.aside.stays, let v = s.contentView else { log += "   no window\n"; break }; let l = all(v), im = l.compactMap { $0 as? PartStage }.first?.image
      log += String(format: "   read in %.1f ms\n", PartDesk.took * 1000); log += "   window \"\(s.aside.title)\" \(Int(s.frame.width)) x \(Int(s.frame.height)) picture \(im.map { "\($0.width) x \($0.height)" } ?? "none") words \(l.compactMap { $0 as? NSTextField }.map(\.stringValue).filter { !$0.isEmpty }) choices \(l.compactMap { $0 as? Dropdown }.map { $0.items.indices.contains($0.index) ? $0.items[$0.index] : "?" }) switches \(l.compactMap { $0 as? Toggle }.map { "\($0.title) \($0.isOn == true)" })\n" }
    return 0.5 }
  private func event(_ t: NSEvent.EventType, _ p: NSPoint, _ w: NSWindow) -> NSEvent { NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
}
