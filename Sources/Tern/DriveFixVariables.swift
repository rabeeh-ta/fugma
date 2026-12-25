import AppKit
import AgentKit
import FigCodec

/// Test commands for the list of variables (open it with vars):
///   vset, vmode, vnew color|number|text|bool     the buttons that make something
///   vtype words                                  types into the place that is open, and presses Return
///   vname n, vcell n k [swatch]                  chooses a row's name, or presses a value; entries and entry read and pick the menu
///   vmenu n k, vmodemenu k, vsetmenu n           opens a right-click menu
///   vkey code [alt|cmd|shift]                    a key, as the list gets it
///   vtable [n], vcost                            what is shown, and how long that took
///   vmany n                                      makes n colours in the open set
///   vlink                                        opens the menu of the first fill's colour variable
///   vagent tool {json}                           a change as an agent makes it, checked as its calls are
extension Driver {
  func variablesLine(_ w: [String], _ line: String) -> Double? {
    guard ["vset", "vmode", "vnew", "vtype", "vname", "vcell", "vmenu", "vmodemenu", "vsetmenu", "vkey", "vtable", "vcost", "vmany", "vlink", "vagent"].contains(w[0]) else { return tokensLine(w, line) }
    // An empty event closes the undo step, as the next press of a key or button would.
    defer { if let e = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) { NSApp.postEvent(e, atStart: false) } }
    if w[0] == "vlink" { guard let n = editor.canvas.selected, let p = n.p.fills?.last, let i = n.p.fills?.indices.last, let r = editor.root else { log += "FAILED: no fill\n"; return 0.1 }; VariablePicker.show(editor, colors: true, at: n, now: p.colorLink, from: r, color: Array(p.color.prefix(3)) + [p.opacity]) { [editor] v in editor.apply(n, .paint(.fills, .follow(i, v))) }; return 0.5 }
    if w[0] == "vagent" { let json = line.split(separator: " ", maxSplits: 2).last.map(String.init) ?? "{}"; guard let tool = Tool.named[w[1]], let g = editor.engine, let a = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? JSON else { log += "FAILED: no such call\n"; return 0.1 }
      if let p = problem(a, tool.schema) { log += "   refused: \(p)\n"; return 0.1 }; guard Driver.hidden, ProcessInfo.processInfo.environment["TERN_SETTINGS"] != nil else { log += "FAILED: only with settings of its own\n"; return 0.1 }; editor.agents.set(.write); held = true; let edits = editor.agents.edits, me = Agent("test", "Test", .systemTeal)
      DispatchQueue.global().async { let t: String; do { let r = try edits.run(me, g, w[1], a); t = ((r["content"] as? [JSON])?.first?["text"] as? String) ?? "\(r)" } catch { t = "refused: \((error as? AgentRefusal)?.text ?? "\(error)")" }; DispatchQueue.main.async { self.log += "   \(t)\n"; self.held = false } }; return 0.3 }
    guard let l = editor.modes.list else { log += "FAILED: the list is closed\n"; return 0.1 }; let k = w.count > 1 ? Int(w[1]) ?? 0 : 0, t = CACurrentMediaTime()
    func menu(_ e: [MenuEntry]) { MenuList.show(e, from: .zero, in: l.table) }
    func press(_ c: Int, _ s: Bool = false) { guard let v = l.table.rows.indices.contains(k) ? l.table.rows[k].item : nil else { log += "FAILED: no such row\n"; return }; l.window?.makeFirstResponder(l.table); l.table.chosen = (v.id, c); if c >= 0 { l.edit(k, c, swatch: s) } }
    switch w[0] {
    case "vset": l.newSet()
    case "vmode": l.newMode()
    case "vnew": let n = VariableList.kinds.first { "\($0.kind)" == w[1] }!; l.newVariable(n.kind, n.base)
    case "vtype": if !l.typeIn(String(line.dropFirst(6))) { log += "FAILED: nothing to type in\n" }
    case "vname": press(-1)
    case "vcell": press(Int(w[2])!, w.count > 3)
    case "vmenu": menu(l.menu(k, Int(w[2])!))
    case "vmodemenu": menu(l.modeMenu(k))
    case "vsetmenu": menu(l.setMenu(k))
    case "vkey": let f: NSEvent.ModifierFlags = w.contains("alt") ? .option : w.contains("cmd") ? .command : w.contains("shift") ? .shift : []; let c = ["2": "d", "3": "f", "46": "m", "0": "a", "8": "c", "7": "x", "9": "v", "5": "g"][w[1]] ?? ""
      if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: editor.window.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: UInt16(k)) { log += "   key taken \(l.takes(e))\n" }
    case "vtable":
      log += "   chosen: \(l.table.several.count), group \(l.folder.isEmpty ? "none" : l.folder), typing \(l.window?.firstResponder is NSText)\n   rows: \(l.table.rows.map { ($0.head ? "# " : "") + $0.title }.joined(separator: " | "))\n"
      let sets = l.groups.map { "\($0.name) (\($0.items.count))" }.joined(separator: ", "); log += "   \(l.state)\n   sets: \(sets); modes: \(l.head.titles.joined(separator: ", "))\n"
      for r in l.table.rows.prefix(k == 0 ? 14 : k) {
        guard let v = r.item else { log += "     # \(r.title)\n"; continue }; let cells = v.values.indices.map { c -> String in let x = l.table.cell(r, c); return (x.link ? "@" : "") + x.text }
        log += "     " + (v.id == l.table.chosen?.item ? "> " : "  ") + r.title + ": " + cells.joined(separator: " | ") + "\n" }
    case "vcost": log += String(format: "   list read in %.1f ms beside the main thread, put on screen in %.1f ms\n", l.took.read, l.took.shown); l.table.display(); let a = CACurrentMediaTime(); for _ in 0..<20 { l.table.displayIfNeeded(); l.table.needsDisplay = true; l.table.display() }; log += String(format: "   drawn in %.2f ms, ", (CACurrentMediaTime() - a) * 50); let b = CACurrentMediaTime(); l.search("colour 29"); log += String(format: "search %.1f ms for %d rows\n", (CACurrentMediaTime() - b) * 1000, l.table.rows.count); l.search("")
    case "vmany":
      guard let g = l.groups.first(where: { !$0.library }) else { break }
      let new = (0..<k).map { i -> Modes.New in let r = CGFloat(i % 256) / 255, q = CGFloat(i * 7 % 256) / 255; return Modes.New("more \(i / 25)/tone \(i)", .color, [.color([r, q, 0.5, 1])]) }
      editor.act { e in (try e.scene.modes.add(new, to: g.id).0, nil) }
    default: break }
    log += String(format: "   main thread %.1f ms\n", (CACurrentMediaTime() - t) * 1000); return 0.5 }
}
