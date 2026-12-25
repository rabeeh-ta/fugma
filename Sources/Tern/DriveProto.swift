import AppKit
import FigCodec

extension Driver {
  /// Test commands for the actions of an interaction, for keys pressed together and for what the player shows around a prototype.
  func proto(_ w: [String]) -> Double? {
    let m = editor.linker, side = SideWindow.current, heads = side?.page.heads ?? []
    func event(_ t: NSEvent.EventType, _ p: NSPoint, _ v: NSView) -> NSEvent { NSEvent.mouseEvent(with: t, location: v.convert(p, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: v.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
    func key(_ k: String, _ f: NSEvent.ModifierFlags, _ v: NSView) { let c = Self.codes[k]!; if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: v.window?.windowNumber ?? 0, context: nil, characters: c.1, charactersIgnoringModifiers: c.1, isARepeat: false, keyCode: c.0) { v.keyDown(with: e) } }
    func head(_ i: Int) -> ActionHead? { guard let k = Int(w[i]), heads.indices.contains(k) else { log += "   NOT FOUND action \(w[i])\n"; return nil }; return heads[k] }
    switch w[0] {
    case "steps": log += "   actions: " + heads.map { "\($0.open ? "v" : ">") \($0.name)\($0.detail.isEmpty ? "" : " (\($0.detail))")" }.joined(separator: " | ") + ", arrows \(m.arrows.shown.count), window \(side.map { "\(Int($0.frame.width))x\(Int($0.frame.height))" } ?? "none")\n"
    case "linkrow":   // linkrow 0 : opens that interaction from the panel
      func rows(_ v: NSView) -> [LinkRow] { v.subviews.flatMap { ($0 as? LinkRow).map { [$0] } ?? rows($0) } }; let l = rows(editor.handover.panel), i = Int(w[1]) ?? 0; if l.indices.contains(i) { l[i].run() } else { log += "   NOT FOUND interaction\n" }; return 0.6
    case "linkmenu":  // linkmenu 2 : opens that list of the panel and the window
      func drops(_ v: NSView) -> [Dropdown] { v.subviews.flatMap { ($0 as? Dropdown).map { [$0] } ?? drops($0) } }; let l = drops(editor.handover.panel) + (side.map { drops($0.page) } ?? []), i = Int(w[1]) ?? 0; if l.indices.contains(i) { _ = l[i].accessibilityPerformPress() } else { log += "   NOT FOUND list\n" }; return 0.6
    case "stepclick": guard let h = head(1) else { break }; let p = NSPoint(x: 60, y: h.bounds.midY); h.mouseDown(with: event(.leftMouseDown, p, h)); h.mouseUp(with: event(.leftMouseUp, p, h)); return 0.5     // on its name: folds it
    case "stephover": guard let h = head(1) else { break }; h.mouseEntered(with: event(.mouseMoved, NSPoint(x: 6, y: h.bounds.midY), h))
    case "stepdrag":  // stepdrag 0 2 [stay|esc]: by its grip to before that action, one past the last is the end
      guard let h = head(1), let to = Int(w[2]) else { break }; let from = NSPoint(x: 6, y: h.bounds.midY); h.mouseEntered(with: event(.mouseMoved, from, h)); h.mouseDown(with: event(.leftMouseDown, from, h))
      let y = to < heads.count ? h.convert(NSPoint(x: 0, y: heads[to].bounds.maxY), from: heads[to]).y + 6 : h.convert(NSPoint(x: 0, y: 0), from: nil).y; for i in 1...10 { h.mouseDragged(with: event(.leftMouseDragged, NSPoint(x: 6, y: from.y + (y - from.y) * CGFloat(i) / 10), h)) }
      if w.last == "esc" { h.drop() }; if w.last != "stay" { h.mouseUp(with: event(.leftMouseUp, NSPoint(x: 6, y: y), h)) }; return 0.6
    case "stepkey": // stepkey 1 up alt: a key while that action has the keyboard
      guard let h = head(1) else { break }; side?.makeFirstResponder(h); key(w[2], flags(Array(w.dropFirst(3))), h); return 0.6
    case "stepfocus": log += "   keyboard: \((side?.firstResponder as? ActionHead).map { "action \($0.at) \($0.name)" } ?? side?.firstResponder.map { "\(type(of: $0))" } ?? "none")\n"
    case "stepdelete": guard let h = head(1), let b = h.subviews.first as? Button else { break }; _ = b.accessibilityPerformPress(); return 0.6
    default: return nil }
    return 0.3 }
}
