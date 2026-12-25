import AppKit
import FigCodec

/// Test commands for what lies around the canvas:
///   answer with a button     reply Save | Cancel        what the next questions get
///   said                     the last question and how many there were
///   winsize                  size of the window and of the strip of tabs
///   movetab from to          as a drag does
///   setting n choice         the nth row of choices in the open settings; prefs says what is stored
///   seektext words           types into the open search panel
///   offmenus                 menu items that are off
extension Driver {
  func windowLine(_ w: [String], _ line: String) -> Double? {
    let b = editor.browser
    switch w[0] {
    case "reply": Sheet.answers = line.dropFirst(6).components(separatedBy: " | ")
    case "said": log += "   said (\(Driver.asked) so far): \(Sheet.asked.replacingOccurrences(of: "\n", with: " "))\n"
    case "winsize": log += "   window \(Int(editor.window.frame.width))x\(Int(editor.window.frame.height)), \(b.sessions.count) tabs in \(Int(b.shell.tabs.frame.width))\n"
    case "movetab": b.moveTab(Int(w[1])!, Int(w[2])!); log += "   order: " + b.shell.tabs.tabs.enumerated().map { ($0 == b.shell.tabs.index ? "*" : "") + $1.title }.joined(separator: " ") + "\n"
    case "setting":
      func all(_ v: NSView) -> [Segmented] { v.subviews.flatMap { ($0 as? Segmented).map { [$0] } ?? all($0) } }
      let l = Popup.current?.contentView.map(all) ?? []; guard let n = Int(w[1]), l.indices.contains(n), let i = Int(w[2]) else { log += "FAILED: no such setting\n"; return 0.1 }; l[n].index = i; l[n].pick(i)
    case "tabs":      // tabs : names, * in front, (group), [folded]
      log += "   tabs: " + b.sessions.map { s in let g = b.groups.first { $0.id == s.group }; return (s === b.session ? "*" : "") + s.title + (s.pinned ? "^" : "") + (g.map { $0.folded ? "[\($0.name)]" : "(\($0.name))" } ?? "") }.joined(separator: " ") + ", bar \(Int(b.shell.tabs.frame.width)) of \(Int(b.shell.tabs.wanted))\n"
    case "tabpull", "grouppull":     // tabpull 2 300 500 : presses the tab and drags it over these places of the bar. grouppull Name 300
      let t = b.shell.tabs, from = w[0] == "tabpull" ? t.rect(Int(w[1])!) : t.badge(b.groups.first { $0.name == w[1] }?.id ?? ""), y = t.bounds.midY
      func at(_ k: NSEvent.EventType, _ x: CGFloat) -> NSEvent? { NSEvent.mouseEvent(with: k, location: t.convert(NSPoint(x: x, y: y), to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: editor.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) }
      let way = w.dropFirst(2).compactMap { Double($0).map { CGFloat($0) } }; for x in way { if let e = at(.leftMouseDragged, x) { NSApp.postEvent(e, atStart: false) } }; if let e = at(.leftMouseUp, way.last ?? from.midX) { NSApp.postEvent(e, atStart: false) }; if let e = at(.leftMouseDown, from.midX) { t.mouseDown(with: e) }
    case "tabentry", "groupentry":   // tabentry 1 Add to Tab Group|New Tab Group : an entry of the menu of a tab. groupentry Name Ungroup
      let l = w[0] == "tabentry" ? b.groupEntries(b.sessions[Int(w[1])!]) : b.entries(group: b.groups.first { $0.name == w[1] }?.id ?? ""); var m = l, hit: MenuEntry?; for p in w.dropFirst(2).joined(separator: " ").components(separatedBy: "|") { hit = m.first { $0.title == p }; m = hit?.more ?? [] }
      if let hit { hit.run() } else { log += "FAILED: not in the menu: \(l.map(\.title))\n" }
    case "groupname": if let p = Popup.current?.contentView?.subviews.first as? TabGroupPanel { p.name.value = w[1]; p.name.typed?(w[1]); if w.count > 2 { p.colors.choose(Int(w[2])!) } } else { log += "FAILED: no window for a group\n" }
    case "bigstep": Prefs.step = Double(w[1])!
    case "prefs": log += "   look \(Theme.current.rawValue), reopens \(Prefs.reopens), step \(Prefs.step), agents \(Access.current), tabs \(Prefs.tabs.files.count) at \(Prefs.tabs.at)\n"
    case "seektext": if let p = Popup.current?.contentView?.subviews.first as? SearchPanel { p.input.stringValue = String(line.dropFirst(9)); p.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification)) } else { log += "FAILED: no search panel\n" }
    case "offmenus": log += "   off: " + editor.allCommands(focus: editor.canvas).filter { !$0.on }.map(\.title).joined(separator: ", ") + "\n"
    default: return nil }
    return 0.3
  }
}
