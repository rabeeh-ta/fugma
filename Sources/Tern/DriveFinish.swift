import AppKit
import FigCodec

extension NSWindow {
  /// Where a window that floats over this one starts, counted from the bottom left of the content.
  func contentLayoutOrigin(of k: NSWindow) -> CGPoint { let o = contentRect(forFrameRect: frame).origin; return CGPoint(x: k.frame.minX - o.x, y: k.frame.minY - o.y) }
}

/// Test commands for shortcuts and tooltips.
///   sheet          every ⌘ and ⌃ shortcut on the sheet must be in a menu, and every menu shortcut on the sheet; no menu item may use Option alone
///   tips           names every button without words that has no tooltip
///   alert          the text and buttons of the message that is open
extension Driver {
  func finish(_ w: [String]) -> Bool {
    switch w[0] {
    case "sheet":
      var menus: [String: String] = [:]
      func go(_ m: NSMenu) { for i in m.items where !["Start Dictation…", "Emoji & Symbols", "Enter Full Screen", "Exit Full Screen"].contains(i.title) { if let s = i.submenu { go(s) } else if !i.keyEquivalent.isEmpty { menus[Self.keys(i)] = i.title; if i.keyEquivalentModifierMask.intersection([.command, .control]).isEmpty { log += "FAILED: \(i.title) uses Option alone or no modifier\n" } } } }
      if let m = NSApp.mainMenu { go(m) }
      let list = ShortcutPanel.groups.flatMap { $0.1 }.flatMap { r in r.1.components(separatedBy: "  ").flatMap { $0.components(separatedBy: " – ") }.map { (r.0, $0) } }, own = ["⌃⌥H", "⌃⌥V", "⌘ scroll", "⌘ click", "⌃N", "⇧⌘<", "⇧⌘>", "⌥⌘<", "⌥⌘>"]     // ⌃N also moves down in a text, so it only counts on the canvas
      for (t, k) in list where k.contains("⌘") || k.contains("⌃") { if !own.contains(k), menus[k] == nil { log += "FAILED: \(t) \(k) is on the sheet but in no menu\n" } }
      let shown = Set(list.map(\.1)), skip: Set<String> = ["⌘Q", "⌘H"] ; for (k, t) in menus.sorted(by: { $0.key < $1.key }) where !shown.contains(k) && !skip.contains(k) && !(k.count == 2 && "2345678".contains(k.last!)) { log += "FAILED: \(t) \(k) is in a menu but not on the sheet\n" }
      log += "sheet: \(list.count) shortcuts, \(menus.count) in menus\n"
    case "keys":      // keys Layout : opens the shortcuts panel at that tab. keys : opens or closes it
      editor.browser.keysPanel(w.count > 1 ? w[1] : nil); log += "   panel \(editor.keysPanel.map { "\($0.tab), \(Int($0.frame.width))x\(Int($0.frame.height))" } ?? "closed"), canvas \(Int(editor.canvas.frame.height)) high, used \(KeyUse.used.sorted().joined(separator: " "))\n"
    case "keyboard":  // keyboard French [german|auto] : a keyboard of macOS instead of the one in use, and the layout chosen for shortcuts
      KeyMap.pretend = w[1]; if w.count > 2 { KeyMap.choice = KeyLayout(rawValue: w[2]) }; log += "   keyboard \(KeyMap.system.name), shortcuts \(KeyMap.turner.layout.name)\(KeyMap.mismatch ? ", mismatch" : ""), panels \(KeyMap.label("⌘\\")), forward \(KeyMap.label("⌘]"))\n"
    case "keyat":     // keyat 42 cmd : the key at that place, whatever is written on it
      func code(_ s: String) -> KeyPress.Mods { ["cmd": .command, "shift": .shift, "alt": .option, "ctrl": .control][s] ?? [] }; let m = w.dropFirst(2).reduce(KeyPress.Mods()) { $0.union(code($1)) }, k = UInt16(w[1])!, t = (m.contains(.shift) ? KeyMap.turner.board.shifted[k] : KeyMap.turner.board.plain[k]) ?? ""
      if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: KeyMap.flags(m), timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: editor.window.windowNumber, context: nil, characters: t, charactersIgnoringModifiers: t, isARepeat: false, keyCode: k) { send(e) }
    case "swatch":     // opens the color picker of the first color in the panel
      editor.window.stage?.layoutSubtreeIfNeeded(); if let v = editor.window.stage.map(PaintWindow.places)?.first { PaintWindow.open(v); if let k = PaintWindow.current { log += "   picker \(Int(k.frame.width))x\(Int(k.frame.height)) at \(Int(k.frame.minX - editor.window.frame.minX)),\(Int(editor.window.frame.maxY - k.frame.maxY)), inside \(Int(k.stage?.bounds.width ?? 0))\n" } } else { log += "FAILED: no color in the panel\n" }
    case "interface":     // interface 1.5 : how large everything is
      if let k = Double(w[1]) { editor.rescale(k) }; let c = editor.canvas; log += "   interface \(UI.scale), window \(Int(editor.window.frame.width))x\(Int(editor.window.frame.height)), least \(Int(editor.window.minSize.width)), inside \(Int(editor.browser.shell.bounds.width))x\(Int(editor.browser.shell.bounds.height)), canvas \(c.convert(c.bounds, to: nil)), middle \(Int(c.origin.x + c.bounds.width / 2 / c.zoom)),\(Int(c.origin.y + c.bounds.height / 2 / c.zoom)), fineness \(c.density)\n"
    case "over":      // whether a menu or a small window is open
      log += "   open over the app: \(Popup.current.map { $0.stage?.subviews.first.map { "\(type(of: $0))" } ?? "a window" } ?? "nothing")\n"
    case "tips":
      var n = 0; func go(_ v: NSView) { if v.isHidden { return }; if let b = v as? Button { n += 1; if b.title.isEmpty, b.toolTip?.isEmpty != false { log += "FAILED: a button without a tooltip, icon \(b.icon ?? "none")\n" } }; v.subviews.forEach(go) }
      if let v = editor.window.contentView { go(v) }; log += "tips: \(n) buttons\n"
    case "alert":
      if let v = NSApp.modalWindow?.contentView { func words(_ v: NSView) -> [String] { ((v as? NSTextField).map { [$0.stringValue] } ?? []) + ((v as? NSButton).map { ["[\($0.title)]"] } ?? []) + v.subviews.flatMap(words) }; log += "alert: " + words(v).filter { !$0.isEmpty }.joined(separator: " | ").replacingOccurrences(of: "\n", with: " ") + "\n" } else { log += "no alert\n" }
    default: return false }
    return true
  }
  private static func keys(_ i: NSMenuItem) -> String {
    let (k, f) = KeyMap.usual(i), named = ["\t": "⇥", "\r": "↩", "=": "+", "-": "−", "\u{F702}": "←", "\u{F703}": "→"]
    // The sheet writes ⌃⇧⇥, the order of the keys on the keyboard's left edge.
    let mods = (f.contains(.control) ? "⌃" : "") + (f.contains(.option) ? "⌥" : "") + (f.contains(.shift) ? "⇧" : "") + (f.contains(.command) ? "⌘" : "")
    return mods + (named[k] ?? k.uppercased()) }
}
