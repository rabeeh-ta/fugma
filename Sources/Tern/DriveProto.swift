import AppKit
import FigCodec

extension Driver {
  /// Test commands for the actions of an interaction, for keys pressed together and for what the player shows around a prototype.
  func proto(_ w: [String]) -> Double? {
    let m = editor.linker, side = SideWindow.current, heads = side?.page.heads ?? []
    func event(_ t: NSEvent.EventType, _ p: NSPoint, _ v: NSView) -> NSEvent { NSEvent.mouseEvent(with: t, location: v.convert(p, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: v.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
    func key(_ k: String, _ f: NSEvent.ModifierFlags, _ v: NSView) { let c = Self.codes[k]!; if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: v.window?.windowNumber ?? 0, context: nil, characters: c.1, charactersIgnoringModifiers: c.1, isARepeat: false, keyCode: c.0) { v.keyDown(with: e) } }
    func head(_ i: Int) -> ActionHead? { guard let k = Int(w[i]), heads.indices.contains(k) else { log += "   NOT FOUND action \(w[i])\n"; return nil }; return heads[k] }
    // What the keyboard sends for keys pressed together: ⌃ ⌥ ⇧ ⌘ one after the other, then the key.
    let mods: [(String, UInt16, NSEvent.ModifierFlags)] = [("ctrl", 59, .control), ("alt", 58, .option), ("shift", 56, .shift), ("cmd", 55, .command)]
    func stroke(_ t: NSEvent.EventType, _ code: UInt16, _ s: String, _ f: NSEvent.ModifierFlags, _ v: NSWindow?) -> NSEvent? { NSEvent.keyEvent(with: t, location: .zero, modifierFlags: f, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: v?.windowNumber ?? 0, context: nil, characters: t == .flagsChanged ? "" : s, charactersIgnoringModifiers: t == .flagsChanged ? "" : s, isARepeat: false, keyCode: code) }
    func strokes(_ l: [String], up: Bool, _ v: NSWindow?) -> [NSEvent] {
      var out: [NSEvent?] = [], f: NSEvent.ModifierFlags = []; let held = mods.filter { l.contains($0.0) }, k = l.compactMap { Self.codes[$0] }
      for m in held { f.insert(m.2); out.append(stroke(.flagsChanged, m.1, "", f, v)) }; for c in k { out.append(stroke(.keyDown, c.0, c.1, f, v)) }
      if up { for c in k { out.append(stroke(.keyUp, c.0, c.1, f, v)) }; for m in held.reversed() { f.remove(m.2); out.append(stroke(.flagsChanged, m.1, "", f, v)) } }; return out.compactMap { $0 } }
    switch w[0] {
    case "linkkeys":  // linkkeys shift k [stay] : presses the button for the keys of a trigger, then those keys
      func find(_ v: NSView) -> Button? { if let b = v as? Button, b.toolTip == "Choose other keys" { return b }; for k in v.subviews { if let b = find(k) { return b } }; return nil }
      guard let b = side.flatMap({ find($0.page) }) else { log += "   NOT FOUND keys\n"; break }; if w.count > 1 { _ = b.accessibilityPerformPress(); for e in strokes(Array(w.dropFirst()), up: false, side) { _ = m.keyWait?.hear(e) } }; log += "   keys: \(b.title), waiting \(m.keyWait != nil)\n"; return 0.5
    case "playkeys":  // playkeys shift k | playkeys down k | playkeys up k | playkeys away : keys while a prototype plays
      // Also in the small window, once that has the keyboard.
      guard let p = editor.browser.player ?? editor.browser.preview.flatMap({ $0.hasKeys ? $0.player : nil }), let v = editor.window.firstResponder else { log += "   not playing\n"; break }; let was = p.now.stage.index
      if w[1] == "away" { NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: editor.window); break }; let one = w.count > 2 && (w[1] == "down" || w[1] == "up"), l = Array(w.dropFirst(one ? 2 : 1))
      for e in strokes(l, up: !one || w[1] != "down", editor.window) where !(one && w[1] == "up" && e.type == .keyDown) { switch e.type { case .keyDown: if !p.takes(e) { v.keyDown(with: e) }; case .keyUp: v.keyUp(with: e); default: v.flagsChanged(with: e) } }
      log += "   \(l.joined(separator: " ")): from #\(was) to \((editor.browser.player ?? editor.browser.preview?.player).map { "#\($0.now.stage.index)" } ?? "nothing")\n"; return 0.6
    case "playui":    // playui side | ui | keys | hints | options | flow 1 | tab 1 : what stands around a prototype, and what the options switch
      guard let p = editor.browser.player else { log += "   not playing\n"; break }; func all<T: NSView>(_ v: NSView, _ t: T.Type) -> [T] { v.subviews.flatMap { ($0 as? T).map { [$0] } ?? all($0, t) } }; let l = all(p, SideFlow.self), b = all(p, Button.self)
      switch w.count > 1 ? w[1] : "" { case "side": p.toggleSide(); case "ui": p.toggleUI(); case "keys": p.toggleKeys(); case "hints": p.hintsOff.toggle(); case "options": _ = b.first { $0.toolTip == "Options" }?.accessibilityPerformPress()
        case "flow": if let i = Int(w[2]), l.indices.contains(i) { _ = l[i].accessibilityPerformPress() }; case "tab": if let i = Int(w[2]), l.indices.contains(i) { editor.window.makeFirstResponder(l[i]) }; case "hover": if let i = Int(w[2]), l.indices.contains(i) { l[i].hovering = true }; default: break }
      return { log += "   ui: \(b.filter { !$0.isHiddenOrHasHiddenAncestor }.map { ($0.toolTip ?? $0.title) + ($0.chosen ? " *" : "") }), flows \(l.filter { !$0.isHiddenOrHasHiddenAncestor }.map { $0.flow.name + ($0.chosen ? " *" : "") }), prototype \(Int(p.touch.convert(p.touch.bounds, to: p).minX)),\(Int(p.touch.convert(p.touch.bounds, to: p).minY)) \(Int(p.touch.bounds.width))x\(Int(p.touch.bounds.height)), on #\(p.now.stage.index), keyboard \(editor.window.firstResponder.map { "\(type(of: $0))" } ?? "none")\n"; return 0.6 }()
    case "steps": log += "   actions: " + heads.map { "\($0.open ? "v" : ">") \($0.name)\($0.detail.isEmpty ? "" : " (\($0.detail))")" }.joined(separator: " | ") + ", arrows \(m.arrows.shown.count), window \(side.map { "\(Int($0.frame.width))x\(Int($0.frame.height))" } ?? "none")\n"
    case "linkrow":   // linkrow 0 : opens that interaction from the panel
      func rows(_ v: NSView) -> [LinkRow] { v.subviews.flatMap { ($0 as? LinkRow).map { [$0] } ?? rows($0) } }; let l = rows(editor.handover.panel), i = Int(w[1]) ?? 0; if l.indices.contains(i) { l[i].run() } else { log += "   NOT FOUND interaction\n" }; return 0.6
    case "linkright": // linkright 0 [pan|click] : a right click on that arrow. With pan or click while the right button moves the view: dragged, or not
      let r = m.arrows, l = r.shown, i = Int(w[1]) ?? 0; guard l.indices.contains(i) else { log += "   NOT FOUND arrow\n"; break }; let q = l[i], p = CGPoint(x: (q.a.x + 3 * q.b.x + 3 * q.c.x + q.d.x) / 8, y: (q.a.y + 3 * q.b.y + 3 * q.c.y + q.d.y) / 8)
      func e(_ t: NSEvent.EventType, _ dx: CGFloat = 0) -> NSEvent { NSEvent.mouseEvent(with: t, location: r.convert(CGPoint(x: p.x + dx, y: p.y), to: nil), modifierFlags: [], timestamp: 0, windowNumber: editor.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
      if r.hitTest(r.convert(p, to: r.superview)) !== r { log += "   not on it\n" }; let pan = w.count > 2, was = Prefs.rightPans, o = editor.canvas.origin; Prefs.rightPans = pan; defer { Prefs.rightPans = was }; r.rightMouseDown(with: e(.rightMouseDown))
      if pan { if w[2] == "pan" { for k in 1...8 { r.rightMouseDragged(with: e(.rightMouseDragged, CGFloat(k) * 10)) }; r.rightMouseUp(with: e(.rightMouseUp, 80)) } else { r.rightMouseUp(with: e(.rightMouseUp)) } }
      log += "   view moved by \(Int((editor.canvas.origin.x - o.x) * editor.canvas.zoom)), menu \(Popup.current != nil)\n"; return 0.6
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
    default: return pointing(w) ?? overlaying(w) ?? heavily(w) ?? keeping(w) }
    return 0.3 }
}
