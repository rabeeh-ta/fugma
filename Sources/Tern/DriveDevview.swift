import AppKit
import FigCodec

/// Test commands for looking at a design without changing it, and for the annotation tool.
extension Driver {
  /// Everything a person could have changed: what would be written, what is only tried, the pages, and what is open for editing.
  private func whole() -> String {
    guard let g = editor.engine, let p = editor.canvas.page else { return "nothing open" }
    let l = g.sync { p.children.map { n in "\(n.p.name ?? "") \(n.p.transform ?? .identity) \(n.p.size ?? .zero) \(n.p.opacity ?? 1) \(n.p.visible != false) \(n.p.pinned == true) \(n.p.text ?? "") \((n.p.fills ?? []).map { "\($0.color)" })" } + g.scene.pages.map(g.scene.title) }
    // The part before the colon is what the layers say. The rest also counts outlines that nothing uses any more, such as letters that were taken back.
    return ([g.sync { String(g.scene.fingerprint(written: true).prefix { $0 != ":" }) }] + l).joined(separator: "\n") }
  /// What is open that would change the design with the next press.
  private func opened() -> [String] {
    let e = editor; return [e.texting != nil ? "typing" : nil, e.points != nil ? "points" : nil, e.cropping != nil ? "crop" : nil, e.canvas.shape.flatMap { $0 == "NOTE" ? nil : "tool \($0)" }, e.nameTyping.isOpen ? "name" : nil, e.hands.isTrying || e.trial != nil ? "trying" : nil, e.renaming != nil ? "renaming" : nil, e.tuning != nil ? "bar" : nil, e.canvas.arranger.scaling ? "scale" : nil, e.multi.isOn ? "every variant" : nil].compactMap { $0 } }
  /// Back to the layers that were selected, with nothing open and the keyboard on the canvas.
  private func settleSweep(_ l: [Node], _ page: Int, mode: Int = 1) {
    let e = editor; Popup.current?.close(); PaintWindow.current?.close(); SideWindow.current?.close(); Tooltip.hide(); if e.browser.showing != nil { e.browser.present() }; if e.browser.player != nil { e.browser.player?.close() }; if e.browser.preview != nil { e.browser.preview?.close() }; Dropper.current?.stop(nil)
    if e.texting != nil { e.texting?.finish() }; if e.points != nil { e.leavePoints() }; if e.cropping != nil { e.leaveCrop() }; e.nameTyping.end(); e.endTrial(); e.renaming?.close(); e.exportWindow?.close(); e.modes.closeList(); if e.extras.list != nil { e.extras.toggleList() }; Comparison.current?.close(); if e.multi.isOn { e.multi.toggle() }
    if e.canvas.shape != nil || e.canvas.hand { e.canvas.hand = false; e.canvas.shape = nil; e.dock.show("MOVE") }; e.canvas.arranger.zooming = false; e.canvas.byKey.stop(); e.readyBoard.close(); e.focusBoard.close()
    if e.handover.mode != mode { e.handover.choose(mode) }; if e.browser.panelsHidden { e.browser.togglePanels() }
    if e.pageIndex == page { e.canvas.select(l); e.fill(l.last) }; e.window.makeFirstResponder(e.canvas) }
  /// Items that lead out of the design: other files, windows and the system.
  private static let away: Set<String> = ["New design file", "New from Sketch file…", "New from Sketch file", "Open…", "Open", "Close Tab", "Reopen Closed Tab", "New Window", "Move Tab to New Window", "Open in Split Tab", "Separate Tabs", "Next Tab", "Previous Tab", "Go to Tab", "Home", "Last Tab", "Tab 1", "Tab 2", "Tab 3", "Tab 4", "Tab 5", "Tab 6", "Tab 7", "Minimize", "Zoom", "Save", "Export…", "Export .fig…", "Export .fig", "Export selected", "Compare with", "Check for Updates", "Report a Problem"]

  /// One line of a test, or false.
  func devview(_ w: [String], _ line: String) -> Bool {
    let e = editor
    switch w[0] {
    case "sweepkeys":     // sweepkeys 0 60 : every key from the first to the last with every set of modifiers, while inspecting. Says which of them changed something
      let from = Int(w[1])!, to = Int(w[2])!, l = e.picked, page = e.pageIndex; held = true; var base = whole(), todo: [(Int, NSEvent.ModifierFlags)] = [], sent = 0, bad: [String] = [], left: [String] = []
      for k in from...to where !(54...63).contains(k) { for m in 0..<16 { var f: NSEvent.ModifierFlags = []; if m & 1 != 0 { f.insert(.shift) }; if m & 2 != 0 { f.insert(.option) }; if m & 4 != 0 { f.insert(.command) }; if m & 8 != 0 { f.insert(.control) }; todo.append((k, f)) } }
      // Home and the tabs lead away as well.
      todo.removeAll { k, f in f == .command && [18, 19, 20, 21, 22, 23, 25, 26, 28].contains(k) }
      // Quit, hide, close, new, open, save, minimize and full screen lead out of the design.
      todo.removeAll { k, f in f.contains(.command) && [12, 4, 13, 45, 31, 1, 46, 3, 36, 48, 50].contains(k) && !(k == 31 && f == [.command, .shift]) && !(k == 1 && f == [.command, .shift]) || f.contains(.control) && k == 48 || k == 53 && f.contains([.command, .option]) }
      settleSweep(l, page)
      func step() {
        guard !todo.isEmpty else { settleSweep(l, page); log += "keys \(from) to \(to) on \(l.count) layers: \(sent) sent, \(bad.count) changed the design: \(bad.joined(separator: ", ")); \(left.count) opened something: \(left.joined(separator: ", "))\n"; held = false; return }
        let (k, f) = todo.removeFirst(); sent += 1; func name() -> String { (f.contains(.control) ? "⌃" : "") + (f.contains(.option) ? "⌥" : "") + (f.contains(.shift) ? "⇧" : "") + (f.contains(.command) ? "⌘" : "") + KeyTurner.writes(KeyPress(UInt16(k))).uppercased() + "(\(k))" }
        guard let g = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(k), keyDown: true) else { step(); return }; g.flags = CGEventFlags(rawValue: UInt64(f.rawValue)); guard let ev = NSEvent(cgEvent: g) else { step(); return }
        send(ev); if let u = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(k), keyDown: false), let x = NSEvent(cgEvent: u) { send(x) }
        DispatchQueue.main.async { DispatchQueue.main.async { [self] in
          let now = whole(), o = opened(); if e.pageIndex == page, now != base { bad.append(name()); e.undo.undo(); base = whole() }; if !o.isEmpty { left.append(name() + " " + o.joined(separator: "+")) }
          if !e.handover.inspecting, !(f == .shift && (k == 2 || k == 14)), !o.isEmpty || now != base { left.append(name() + " left Dev Mode") }
          if e.pageIndex != page { e.changePage(page); DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.settleSweep(l, page); base = self.whole(); step() }; return }
          settleSweep(l, page); if e.canvas.page != nil, whole() != base { bad.append(name() + " after"); e.undo.undo(); base = whole() }; step() } } }
      step()
    case "sweepmenus":    // every item of the menu bar that is on, while inspecting
      let l = e.picked, page = e.pageIndex; held = true; settleSweep(l, page); var base = whole(), bad: [String] = [], left: [String] = [], n = 0
      var todo = Command.menus(NSApp.mainMenu ?? NSMenu(), focus: e.canvas, bars: e.focusBoard.bars).filter { $0.on && !Self.away.contains($0.title) && $0.place != appName }
      func step() {
        guard !todo.isEmpty else { settleSweep(l, page); log += "menu items on \(l.count) layers: \(n) pressed, \(bad.count) changed the design: \(bad.joined(separator: ", ")); \(left.count) opened something: \(left.joined(separator: ", "))\n"; held = false; return }
        let c = todo.removeFirst(); guard case .menu(let i, let t) = c.kind, let a = i.action else { step(); return }; n += 1; try? (log + "pressing \(c.title)\n").write(toFile: base + ".log", atomically: true, encoding: .utf8); NSApp.sendAction(a, to: t, from: i)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [self] in
          let now = whole(), o = opened(); if e.pageIndex == page, now != base { bad.append(c.title); e.undo.undo(); base = whole() }; if !o.isEmpty { left.append(c.title + " " + o.joined(separator: "+")) }
          if e.pageIndex != page { e.changePage(page); DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.settleSweep(l, page); base = self.whole(); step() }; return }
          settleSweep(l, page); if whole() != base { bad.append(c.title + " after"); e.undo.undo(); base = whole() }; step() } }
      step()
    case "sweepedit":     // sweepedit : every item of the menu bar on what is selected, while designing. Says what each one did, and whether undo brought everything back
      let page = e.pageIndex; func way(_ n: Node) -> [Int] { var w: [Int] = [], k = n; while let p = k.parent { w.insert(p.children.firstIndex { $0 === k } ?? -1, at: 0); k = p }; return w }
      let ways = e.picked.map(way); func back() -> [Node] { ways.compactMap { w in var n = e.canvas.page; for i in w { n = n.flatMap { $0.children.indices.contains(i) ? $0.children[i] : nil } }; return n } }
      func words() -> String? { e.root?.subviews.compactMap { ($0 as? Toast)?.accessibilityLabel() }.last }; func quiet() { e.root?.subviews.forEach { if $0 is Toast { $0.removeFromSuperview() } } }
      held = true; settleSweep(back(), page, mode: 0); quiet(); func records() -> [Int: Data] { e.engine.map { g in g.sync { g.scene.records() } } ?? [:] }; var base = whole(), kept = records(), out: [String] = []; let far: Set<String> = Self.away.union(["Place image…", "Place image", "Settings…", "Use Brush File…", "Preferences…", "Hide Others", "Hide Fugma", "Show All", "Quit Fugma", "About Fugma", "Undo", "Redo", "Duplicate file", "Rename file", "New design", "Save", "Save Local Copy…"])
      var todo = Command.menus(NSApp.mainMenu ?? NSMenu(), focus: e.canvas, bars: e.focusBoard.bars).filter { $0.on && !far.contains($0.title) && $0.place != appName && $0.place != "Window" && !$0.place.hasPrefix("File") && !$0.title.localizedCaseInsensitiveContains("page") && !$0.title.hasPrefix("Copy Setup") }
      if w.count > 1 { let q = w.dropFirst().joined(separator: " "); todo = todo.filter { $0.title.localizedCaseInsensitiveContains(q) } }
      func step() {
        guard !todo.isEmpty else { settleSweep(back(), page, mode: 0); log += "tried \(out.count) on \(ways.count) layers\n" + out.map { "   " + $0 + "\n" }.joined(); held = false; return }
        let c = todo.removeFirst(); guard case .menu(let i, let t) = c.kind, let a = i.action else { step(); return }; try? (log + "pressing \(c.title)\n").write(toFile: self.base + ".log", atomically: true, encoding: .utf8); quiet(); let steps = e.undo.canUndo; NSApp.sendAction(a, to: t, from: i)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
          let said = words(), o = opened(), pop = Popup.current != nil || SideWindow.current != nil; settleSweep(e.picked, page, mode: 0); let now = whole(); var r = now != base ? "changed, now \(e.picked.count) selected" : !o.isEmpty ? "opened " + o.joined(separator: "+") : pop ? "opened a window" : "nothing"; if let said { r += " | says: " + said }
          if now != base { e.undo.undo(); if case let left = whole(), left != base { let a = base.components(separatedBy: "\n"), b = left.components(separatedBy: "\n"); r += " | UNDO LEFT " + (a[0] != b[0] ? "what is written: " + (e.engine.flatMap { g in try? g.sync { try g.scene.differences(since: kept).map { "#\($0.key) \($0.value.sorted().prefix(8).joined(separator: " "))" }.sorted().prefix(3).joined(separator: "; ") } } ?? "") : "") + (a.dropFirst() != b.dropFirst() ? " layers or pages, \(a.count) and now \(b.count)" : ""); base = left; kept = records() } }; _ = steps
          out.append(c.place + " > " + c.title + ": " + r); if e.pageIndex != page { e.changePage(page) }; settleSweep(back(), page, mode: 0); step() } }
      step()
    case "menuson":       // the items of the menu bar that are on now
      log += "   on: " + Command.menus(NSApp.mainMenu ?? NSMenu(), focus: e.canvas, bars: e.focusBoard.bars).filter { $0.on }.map(\.title).joined(separator: ", ") + "\n"
    case "baritem":       // baritem Mark as ready for dev : presses that item of the menu bar, as long as it is on
      let t = w.dropFirst().joined(separator: " "); if let c = Command.menus(NSApp.mainMenu ?? NSMenu(), focus: e.canvas, bars: e.focusBoard.bars).first(where: { $0.title == t }), case .menu(let i, let to) = c.kind, let a = i.action { if c.on { NSApp.sendAction(a, to: to, from: i) } else { log += "   \(t) is off\n" } } else { log += "   NOT FOUND item \(t)\n" }
    case "popbutton":     // popbutton Remove status : presses the button with that title in the open popup
      let t = w.dropFirst().joined(separator: " "); func find(_ v: NSView) -> Button? { (v as? Button).flatMap { $0.title == t ? $0 : nil } ?? v.subviews.lazy.compactMap(find).first }; if let b = Popup.current?.contentView.flatMap(find) { _ = b.accessibilityPerformPress() } else { log += "   NOT FOUND button \(t)\n" }
    case "leftmenu":      // leftmenu style|part : what a right click on the first style of the Styles panel offers
      guard let d = StyleDesk.of(e) else { log += "   no styles\n"; break }; for (k, l) in d.lists { if let t = l.first { log += "   \(k): \(e.entries(t, e.canvas, .zero).map(\.title))\n" } }
    case "devlink":       // devlink https://example.com : adds a link for developers to the layer, as the field in Inspect does. devlink off takes the first one away
      if let n = e.canvas.selected, let g = e.engine { if w[1] == "off" { if let u = g.sync({ g.scene.devLinks(n).first?.url }) { e.focusBoard.writes { e.act { g in (try g.scene.remove(devLink: u, from: n), nil) } } } } else { e.focusBoard.writes { e.act { g in (try g.scene.add(devLink: w[1], to: n), nil) } } } }
    case "category":      // category New : gives the first category of one's own another name
      if let g = e.engine, let c = g.sync({ g.scene.noteCategories() }).first(where: { $0.preset == nil }) { e.extras.edit(.name(c, w[1])) } else { log += "   no category of one's own\n" }
    case "typename":      // typename : asks for a new name of the selected layer, in the list and on the canvas, as a double click there does
      if let n = e.canvas.selected { log += "   in the list \(e.layers.drags?.rename(n) == true ? "typing" : "no"), "; e.canvas.onName(n); log += "on the canvas \(e.nameTyping.isOpen ? "typing" : "no"), its page "; e.pages.edit(e.pageIndex); log += "\(e.window.firstResponder is NSText ? "typing" : "no")\n"; e.window.makeFirstResponder(e.canvas); e.nameTyping.end() }
    case "rightmenu":     // what a right click on the canvas offers, for the layer that is selected
      func words(_ m: NSMenu) -> String { m.items.map { $0.isSeparatorItem ? "|" : $0.title + ($0.submenu.map { "[" + words($0) + "]" } ?? "") + ($0.isEnabled ? "" : " (off)") }.joined(separator: ", ") }
      log += "   right click: " + ((e.canvas.selected.map(e.canvas.menuFor) ?? e.canvas.emptyMenu()).map(words) ?? "nothing") + "\n"
    case "framesteps": if w.count > 1 { e.handover.steps.press(Int(w[1])!) }; log += "   \(e.handover.steps.report)\n"     // steps : the arrows at the sides. steps 1 : presses the one at the right
    case "card":          // what the open card for an annotation says, whether the tool is on, and what the selected layer has
      func desk(_ v: NSView) -> NoteDesk? { v as? NoteDesk ?? v.subviews.lazy.compactMap(desk).first }; func read(_ v: NSView) -> NoteCard? { v as? NoteCard ?? v.subviews.lazy.compactMap(read).first }; let v = Popup.current?.contentView
      let had = e.canvas.selected.flatMap { n in e.engine.map { g in g.sync { g.scene.notes(n.index).map { "“\($0.text)” \($0.pins)\($0.category == nil ? "" : " filed")" } } } } ?? []
      log += "   card \(v.flatMap(desk)?.report ?? (v.flatMap(read).map { "to read, at \($0.at)" } ?? "closed")), tool \(e.extras.tool == nil ? "off" : "on"), dock \(e.dock.groups.filter { !$0.isHidden && $0.main.chosen }.map { $0.tools[$0.at].name }), \(e.handover.inspecting ? "Dev Mode" : "Design"), has \(had)\n"
    case "hint": log += "   \(e.canvas.hints.report)\n"     // hint : what the layer under the pointer says about itself
    case "golink":        // golink : opens the link on the clipboard, as a click on it elsewhere does. golink ? only says what it is
      let u = Share.board.string(forType: .string).flatMap(URL.init(string:)); log += "   link \(u.flatMap(LayerLink.init).map { "layer \($0.layer != nil), focus \($0.focus), plays \($0.plays)" } ?? "none")\n"; if w.count == 1, let u { e.open(u) }
    case "focussed": log += "   focus view \(e.focusBoard.view.map { "of \($0.node?.p.name ?? "?")" } ?? "closed"), list \(e.readyBoard.view == nil ? "closed" : "open"), \(e.handover.inspecting ? "Dev Mode" : "Design")\n"
    case "strip":         // strip [full|small] : whether the tabs show, as in a window that is as large as the screen or not
      if w.count > 1 { Browser.pretends = w[1] == "full"; if e.browser.player != nil { e.browser.stripAgain() } }; log += "   tabs \(e.top.browser.shell.bar.isHidden ? "away" : "shown"), playing \(e.browser.player != nil), presenting \(e.browser.showing != nil), wanted \(Prefs.tabsPresenting)\n"
    case "wholemark":     // wholemark a : remembers everything about the design. wholesame a : whether it is the same
      Self.marks[w[1]] = whole()
    case "wholesame": let o = opened(); log += "   \(Self.marks[w[1]] == whole() ? "the same" : "CHANGED"), \(e.handover.inspecting ? "Dev Mode" : "Design"), open: \(o.isEmpty ? "nothing" : o.joined(separator: "+")), said: \(e.root?.subviews.compactMap { ($0 as? Toast)?.accessibilityLabel() }.last ?? "nothing")\n"
    default: return false }
    return true }
  nonisolated(unsafe) private static var marks: [String: String] = [:]
}
