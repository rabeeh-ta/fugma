import AppKit

/// Test commands for the tabs of files. pintab 1, unpintab 0, tablist [text], tabcross 1 (closes the n-th open file from the list), tabcard 1 (its picture on the window), tabsee.
extension Driver {
  func tabLine(_ w: [String]) -> Double {
    let b = editor.browser, i = Int(w.last ?? "") ?? 0
    switch w[0] {
    case "pintab", "unpintab": if b.sessions.indices.contains(i) { b.pin(b.sessions[i], w[0] == "pintab") }
    case "tablist": b.tabList(); if w.count > 1, let l = Popup.current?.contentView?.subviews.compactMap({ $0 as? MenuList }).first { l.input?.stringValue = w.dropFirst().joined(separator: " "); l.filter(l.input?.stringValue ?? "") }
    case "tabcross": if let l = Popup.current?.contentView?.subviews.compactMap({ $0 as? MenuList }).first, let f = l.rows.entries.filter({ $0.closes != nil }).dropFirst(i).first?.closes { l.rows.shut(f) } else { log += "   no list\n" }
    case "tabcard": b.picture(i) { [weak self] p in guard let self, let p, let v = editor.window.contentView else { self?.log += "   no picture\n"; return }; let c = TabCard(b.shell.tabs.tabs[i], p); c.setFrameOrigin(NSPoint(x: 120, y: v.isFlipped ? 44 : v.bounds.height - 44 - c.frame.height)); v.addSubview(c) }; return 0.8
    default: break }
    log += "   tabs \(b.shell.tabs.tabs.enumerated().map { "\($1.pinned ? "^" : "")\($0 == b.shell.tabs.index ? "*" : "")\($1.title)\($1.edited ? "." : "")" }.joined(separator: " ")) | list \(b.tabEntries().map { $0.kind == .header ? "[\($0.title)]" : $0.kind == .separator ? "|" : $0.title }.joined(separator: ", "))\n"; return 0.3 }
}
