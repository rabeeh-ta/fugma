import AppKit
import FigCodec

/// Test commands for several windows.
///   windows              every window with its tabs, the one in front marked
///   window new|N         opens one more, or goes to the one with that number
///   tabout i             drags tab i out of all windows, so that it gets one of its own
///   tabinto i N x        drags tab i onto the tabs of window N, at x
///   closewindow          the red button of the window in front
///   menubar              who the commands of the menu bar go to
extension Driver {
  func windowed(_ w: [String]) -> Double? {
    func see() {
      for (n, e) in Desk.editors.enumerated() { let b = e.browser
        log += "   window \(n + 1)\(e === Desk.front ? "*" : ""): " + (b.sessions.isEmpty ? "no files" : b.sessions.map { s in "\(s === b.session ? "*" : "")\(s.title.prefix(8))\(s.pinned ? "^" : "")\(s.group.flatMap { g in b.groups.first { $0.id == g } }.map { "[\($0.name)]" } ?? "")\((s === b.session ? e.unsaved : s.unsaved) ? "+" : "")" }.joined(separator: " "))
          + ", canvas \(e.canvas.page.map { "\($0.children.count) layers" } ?? "empty"), undo \(e.undo.canUndo), \(Int(e.window.frame.width))x\(Int(e.window.frame.height))\n" }
      log += "   kept: \(Prefs.tabs.files.count) in the first, \(Prefs.windows.map { "\($0.files.count)" }.joined(separator: ", ")) beside it\n" }
    switch w[0] {
    case "windows": see()
    case "window": if w[1] == "new" { editor.browser.newWindow() } else if let n = Int(w[1]), Desk.editors.indices.contains(n - 1) { Desk.bring(Desk.editors[n - 1]) } else { log += "FAILED: no window \(w[1])\n" }; see(); return 0.5
    case "tabout": let e = editor, s = e.browser.sessions[Int(w[1])!]; TabLift.drop(s, e, .window, at: NSPoint(x: 500, y: 700)); see(); return 0.6
    case "tabinto": let e = editor, s = e.browser.sessions[Int(w[1])!], to = Desk.editors[Int(w[2])! - 1], t = to.browser.shell.tabs; let q = TabLift.place(over: to, e, t.convert(NSPoint(x: Double(w[3])!, y: 19), to: nil)); log += "   \(q)\n"; TabLift.drop(s, e, q, at: .zero); see(); return 0.6
    case "closewindow": _ = editor.windowShouldClose(editor.window); see(); return 0.5
    case "spacedrag":    // spacedrag x y x y : a drag where the space bar goes down at the end, and is let go after the button
      func bar(_ t: NSEvent.EventType) -> NSEvent? { .keyEvent(with: t, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: editor.window.windowNumber, context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49) }
      let a = at(w[1], w[2]), b = at(w[3], w[4]); mouse(.leftMouseDown, a, []); mouse(.leftMouseDragged, b, []); if let e = bar(.keyDown) { send(e) }; mouse(.leftMouseUp, b, []); if let e = bar(.keyUp) { send(e) }
    case "menubar": let i = NSApp.mainMenu?.items.first { $0.submenu?.title == "Edit" }?.submenu?.items.first { $0.action == #selector(Editor.undoEdit) }; log += "   Undo goes to window \(Desk.editors.firstIndex { $0 === i?.target }.map { "\($0 + 1)" } ?? "none"), keys \(i.map { KeyMap.usual($0).key } ?? "-")\n"
    default: return nil }
    return 0.3 }
}
