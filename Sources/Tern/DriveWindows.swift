import AppKit
import FigCodec

/// Test commands for several windows.
///   windows              every window with its tabs, the one in front marked
///   window new|N         opens one more, or goes to the one with that number
///   tabout i             drags tab i out of all windows, so that it gets one of its own
///   tabinto i N x        drags tab i onto the tabs of window N, at x
///   half i x             drags tab i over the design in front, at a part x of its width, and lets it go there
///   splitat x            drags the handle between two halves to a part x of the width
///   tabmenu i            the menu of tab i, to choose from with `menupick`
///   closewindow          the red button of the window in front
///   menubar              who the commands of the menu bar go to
extension Driver {
  func windowed(_ w: [String]) -> Double? {
    func see() {
      for (n, e) in Desk.windows.enumerated() { let b = e.browser, t = b.shell.tabs, h = b.shell.halves
        log += "   window \(n + 1)\(e === Desk.front?.top ? "*" : ""): " + (b.strip.isEmpty ? "no files" : b.strip.enumerated().map { i, x in let s = x.session, l = b.lead(s); return "\(i == t.index ? "*" : i == t.mate ? "~" : "")\(s.title.prefix(8))\(l.pinned ? "^" : "")\(l.group.flatMap { g in b.groups.first { $0.id == g } }.map { "[\($0.name)]" } ?? "")\((s === x.browser.session ? x.browser.editor.unsaved : s.unsaved) ? "+" : "")" }.joined(separator: " "))
          + ", canvas \(Int(e.canvas.bounds.width)) wide, \(e.canvas.page.map { "\($0.children.count) layers" } ?? "empty"), undo \(e.undo.canUndo), \(Int(e.window.frame.width))x\(Int(e.window.frame.height))\n"
        if let p = b.split { let g = p.guest, r = g.window.firstResponder as? NSView; log += "   halves \(Int(h.widths.left)) + \(Int(h.widths.right)), second at the \(p.left ? "left" : "right"), used last: \(p.guestIn ? "second" : "first"), front \(Desk.front === g ? "second" : Desk.front === e ? "first" : "elsewhere"), keys \(r.flatMap { e.holder(of: $0) }.map { $0 === g ? "second" : "first" } ?? "nowhere"), small \(b.slim) \(g.browser.slim), second: canvas \(Int(g.canvas.bounds.width)) wide, \(g.canvas.page.map { "\($0.children.count) layers" } ?? "empty"), undo \(g.undo.canUndo), window “\(e.window.title)” \(e.window.isDocumentEdited ? "edited" : "saved")\n" } }
      log += "   kept: \(Prefs.tabs.files.count) in the first, \(Prefs.windows.map { "\($0.files.count)" }.joined(separator: ", ")) beside it\(Prefs.split.map { ", split \($0.left ? "left" : "right") \(($0.share * 100).rounded() / 100) \($0.used)" } ?? "")\n" }
    switch w[0] {
    case "windows": see()
    case "window": if w[1] == "new" { editor.browser.newWindow() } else if let n = Int(w[1]), Desk.windows.indices.contains(n - 1) { Desk.bring(Desk.windows[n - 1].half) } else { log += "FAILED: no window \(w[1])\n" }; see(); return 0.5
    case "tabout": let x = editor.top.browser.strip[Int(w[1])!]; TabLift.drop(x.session, x.browser.editor, .window, at: NSPoint(x: 500, y: 700)); see(); return 0.6
    case "tabinto": let x = editor.top.browser.strip[Int(w[1])!], e = x.browser.editor, s = x.session, to = Desk.windows[Int(w[2])! - 1], t = to.browser.shell.tabs; let q = TabLift.place(s, over: to, e, t.convert(NSPoint(x: Double(w[3])!, y: 19), to: nil)); log += "   \(q)\n"; TabLift.drop(s, e, q, at: .zero); see(); return 0.6
    case "half": let b = editor.top.browser, x = b.strip[Int(w[1])!]; b.pick(Int(w[1])!); let h = b.shell.halves, q = TabLift.place(x.session, over: b.editor, x.browser.editor, h.convert(NSPoint(x: h.bounds.width * Double(w[2])!, y: 300), to: nil))
      if case .half(_, let l) = q { h.mark(l) }; log += "   \(q), blue \(h.marked.map { "\(Int($0.minX))...\(Int($0.maxX))" } ?? "nowhere")\n"; if w.count > 3 { h.layoutSubtreeIfNeeded(); h.displayIfNeeded(); CATransaction.flush(); RunLoop.main.run(until: Date().addingTimeInterval(0.1)); shot(w[3]) }; h.mark(nil); TabLift.drop(x.session, x.browser.editor, q, at: .zero); see(); return 0.8
    case "splitat": let h = editor.top.browser.shell.halves; h.drag(to: h.bounds.width * Double(w[1])!); see()
    case "tabmenu": let b = editor.top.browser, t = b.shell.tabs, r = t.rect(Int(w[1])!); if let e = NSEvent.mouseEvent(with: .rightMouseDown, location: t.convert(NSPoint(x: r.midX, y: r.midY), to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: editor.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { b.tabMenu(e, Int(w[1])!) }
    case "closewindow": _ = editor.top.windowShouldClose(editor.window); see(); return 0.5
    case "spacedrag":    // spacedrag x y x y : a drag where the space bar goes down at the end, and is let go after the button
      func bar(_ t: NSEvent.EventType) -> NSEvent? { .keyEvent(with: t, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: editor.window.windowNumber, context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49) }
      let a = at(w[1], w[2]), b = at(w[3], w[4]); mouse(.leftMouseDown, a, []); mouse(.leftMouseDragged, b, []); if let e = bar(.keyDown) { send(e) }; mouse(.leftMouseUp, b, []); if let e = bar(.keyUp) { send(e) }
    case "menubar": let i = NSApp.mainMenu?.items.first { $0.submenu?.title == "Edit" }?.submenu?.items.first { $0.action == #selector(Editor.undoEdit) }; log += "   Undo goes to window \(Desk.windows.firstIndex { $0 === (i?.target as? Editor)?.top }.map { "\($0 + 1)" } ?? "none"), keys \(i.map { KeyMap.usual($0).key } ?? "-")\n"
    default: return nil }
    return 0.3 }
}
