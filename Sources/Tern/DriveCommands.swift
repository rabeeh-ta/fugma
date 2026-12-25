import AppKit
import FigCodec

/// Test commands for the command panel and for replacing.
extension Driver {
  func commands(_ w: [String], _ line: String) -> Bool {
    func rest(_ n: Int) -> String { w.dropFirst(n).joined(separator: " ") }
    let panel = Popup.current?.contentView?.subviews.first as? CommandPanel, r = editor.replacing
    switch w[0] {
    case "command": let t = String(line.dropFirst(8)); if let c = editor.allCommands(focus: editor.window.firstResponder).first(where: { $0.title == t }), c.on { switch c.kind { case .run(let f): f(); log += "ran \(t)\n"; case .menu(let i, let to): NSApp.sendAction(i.action!, to: to, from: i); log += "ran \(t)\n"; default: log += "NO COMMAND \(t)\n" } } else { log += "NO COMMAND \(t)\n" }
    case "commands":   // opens the panel and says how long until it is drawn
      let t0 = CACurrentMediaTime(), n = editor.allCommands(focus: editor.canvas).count; log += String(format: "   %d actions read in %.1f ms\n", n, (CACurrentMediaTime() - t0) * 1000)
      let t = CACurrentMediaTime(); editor.commandPanel(); let made = CACurrentMediaTime(); Popup.current?.displayIfNeeded(); CATransaction.flush(); log += String(format: "   panel: made in %.1f ms, drawn after %.1f ms\n", (made - t) * 1000, (CACurrentMediaTime() - t) * 1000)
    case "ask":        // types into it, one letter at a time
      guard let p = panel else { log += "FAILED: no command panel\n"; return true }; var worst = 0.0; let q = rest(1); p.input.stringValue = ""; p.filter()
      for n in 1...max(q.count, 1) { let t = CACurrentMediaTime(); p.input.stringValue = String(q.prefix(n)); p.filter(); p.displayIfNeeded(); worst = max(worst, CACurrentMediaTime() - t) }
      log += String(format: "   ask “%@”: %d rows, slowest letter %.2f ms: ", q, p.shown.count, worst * 1000) + p.shown.prefix(6).map { c in c.map { ($0.on ? "" : "(") + $0.title + ($0.keys.isEmpty ? "" : " " + $0.keys) + ($0.on ? "" : ")") } ?? "|" }.joined(separator: ", ") + "\n"
    case "listed": if let p = panel { log += "   listed: " + p.box.list.kinds.indices.prefix(Int(w.count > 1 ? w[1] : "") ?? 200).map { let q = p.box.list.make($0); return (p.box.list.kinds[$0] == .header ? "## " : "") + q.title + (q.detail.isEmpty ? "" : " <\(q.detail)>") + (q.checked ? " *" : "") }.joined(separator: ", ") + "\n" }
    case "answers":    // answers first result | typed words : the first answer has to be this
      guard let p = panel else { log += "FAILED: no command panel\n"; return true }; let l = rest(1).components(separatedBy: " | "); p.input.stringValue = l[1]; p.filter(); let got = p.shown.first??.title ?? "nothing"; if got != l[0] { log += "FAILED: “\(l[1])” gives \(got), not \(l[0])\n" } else { log += "   “\(l[1])” gives \(got)\n" }
    case "covers":     // every item of every menu is there
      let all = editor.allCommands(focus: editor.canvas).compactMap { c -> NSMenuItem? in if case .menu(let i, _) = c.kind { return i }; return nil }; var n = 0
      func go(_ m: NSMenu) { for i in m.items where !i.isSeparatorItem && !i.isHidden { if let s = i.submenu { go(s) } else if i.action != nil { n += 1; if !all.contains(where: { $0 === i }) { log += "   not in the panel: \(i.title)\n" } } } }; if let m = NSApp.mainMenu { go(m) }; log += "   covers: \(all.count) of \(n) items\n"
    case "choose": panel?.box.list.choose()
    case "arrow": if let p = panel { _ = p.control(p.input, textView: NSTextView(), doCommandBy: w[1] == "up" ? #selector(NSResponder.moveUp(_:)) : #selector(NSResponder.moveDown(_:))); log += "   on \(p.box.list.hot.map { p.box.list.make($0).title } ?? "nothing")\n" }
    case "menukey":    // menukey k cmd alt : sends the keys to the menus, like the window does with a shortcut
      var f: NSEvent.ModifierFlags = []; for m in w.dropFirst(2) { f.insert(m == "cmd" ? .command : m == "alt" ? .option : m == "shift" ? .shift : .control) }
      guard let e = Self.press(w[1], f) else { log += "FAILED: no key \(w[1])\n"; return true }
      let hit = NSApp.mainMenu?.performKeyEquivalent(with: e) == true; log += "   keys \(line.dropFirst(8)): \(hit ? "taken" : "FAILED, nobody took them"), command panel \(Popup.current?.contentView?.subviews.first is CommandPanel ? "open" : "closed"), replace \(editor.replacing == nil ? "closed" : "open")\n"
    case "recents": Editor.recentActions = []
    case "state": log += "   page \(editor.pageIndex), zoom \(String(format: "%.2f", editor.canvas.zoom)), selected \(editor.picked.count), panels \(editor.browser.panelsHidden ? "hidden" : "shown"), tool \(editor.canvas.shape ?? "move"), undo “\(editor.undo.undoActionName)” \(editor.undo.canUndo), unsaved \(editor.unsaved)\n"
    case "replace":    // replace open | text a | with b | case on | words on | page | file | colour RRGGBB RRGGBB | font old | newfont name | linked on | one | all | go n | say | close
      if w[1] == "open" { let t = CACurrentMediaTime(); editor.replaceAll(); editor.replacing?.displayIfNeeded(); CATransaction.flush(); log += String(format: "   replace: open after %.1f ms\n", (CACurrentMediaTime() - t) * 1000); return true }
      guard let r else { log += "FAILED: replace is not open\n"; return true }; let on = w.last == "on"
      func kind(_ k: Int) { if r.kind.index != k { r.kind.index = k; r.kind.pick(k) } }
      if ["text", "with"].contains(w[1]) { editor.window.makeFirstResponder(editor.canvas) }   // a field that is being typed in keeps its own text
      switch w[1] {
      case "text": kind(0); r.find.value = rest(2); r.search(); case "with": r.with.value = rest(2); r.count()
      case "case": r.exact.isOn = on; r.search(); case "words": r.words.isOn = on; r.search(); case "linked": r.linked.isOn = on; r.search()
      case "page": r.scope.index = 0; r.search(); case "file": r.scope.index = 1; r.search()
      case "colour": kind(1); r.from.set(ColorField.parse(w[2]), enabled: true); if w.count > 3 { r.to.set(ColorField.parse(w[3]), enabled: true) }; r.search()
      case "fonts": kind(2); case "newfont": if let i = r.new.items.firstIndex(of: rest(2)) { r.new.index = i; r.count() } else { log += "FAILED: no such font\n" }
      case "one": let t = CACurrentMediaTime(); r.replaceOne(); log += String(format: "   replaced one in %.0f ms, of that the change %.0f ms\n", (CACurrentMediaTime() - t) * 1000, r.took)
      case "all": let t = CACurrentMediaTime(); r.replaceAll(); log += String(format: "   replaced all in %.0f ms, of that the change %.0f ms: %d layers, %d matches, %d refused\n", (CACurrentMediaTime() - t) * 1000, r.took, r.last?.layers ?? -1, r.last?.hits ?? -1, r.last?.refused.count ?? -1)
      case "esc":      // presses Esc as soon as the change starts listening
        let was = editor.revision, e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: editor.window.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
        NSApp.postEvent(e, atStart: true); let t = CACurrentMediaTime(); r.replaceAll(); log += String(format: "   Esc: back after %.0f ms, ", (CACurrentMediaTime() - t) * 1000) + (editor.revision == was ? "nothing changed\n" : "FAILED, something changed\n")
      case "box": if let v = editor.root { let b = Waiting(1200); _ = b.show(Int(w[2])!, over: v); DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { b.removeFromSuperview() } }
      case "go": r.go(Int(w[2])!); case "close": r.close()
      case "say": log += "   replace: \(r.note.stringValue) | rows \(r.box.list.kinds.count), first after \(Int(r.times.first)) ms, all after \(Int(r.times.last)) ms\(r.busy ? ", busy" : "")\(r.all.isEnabled ? "" : ", all off") | " + r.box.list.kinds.indices.prefix(w.count > 2 ? Int(w[2])! : 0).map { let q = r.box.list.make($0); return q.title.prefix(40) + " <\(q.detail)>" }.joined(separator: ", ") + "\n"
      case "wait": held = true; func check(_ n: Int) { if !r.busy || n > 1000 { held = false } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { check(n + 1) } } }; check(0)
      default: log += "?? \(line)\n" }
    default: return false }
    return true
  }
}
