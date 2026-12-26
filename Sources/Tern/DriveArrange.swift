import AppKit
import FigCodec

/// Where a held drag will be let go.
private var held2: (NSPoint, NSEvent.ModifierFlags)?
/// Test commands for selecting and arranging.
extension Driver {
  private func describe(_ n: Node) -> String {
    let f = n.pageFrame, name = (n.p.name ?? "").prefix(24), up = (n.parent?.p.name ?? "").prefix(24), at = n.parent?.children.firstIndex { $0 === n } ?? -1
    let box = [f.minX, f.minY, f.width, f.height].map { Field.text(Double($0)) }.joined(separator: ",")
    return "'\(name)' \(n.p.type ?? "") in '\(up)'#\(at) [\(box)]"
  }
  /// Returns false for a line it does not know.
  func arrange(_ w: [String], _ line: String) -> Bool {
    let c = editor.canvas, l = editor.layers
    func row(_ r: Int, _ part: Double, _ x: Double) -> NSPoint { let q = l.rect(ofRow: r); return l.convert(NSPoint(x: x, y: q.minY + q.height * part), to: nil) }
    switch w[0] {
    case "press":       // press x y, then drag to x y and hold: for pictures in the middle of a drag
      let a = at(w[1], w[2]), b = at(w[3], w[4]), f = flags(Array(w.dropFirst(5))); mouse(.leftMouseDown, a, f)
      for i in 1...12 { let k = Double(i) / 12; mouse(.leftMouseDragged, NSPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k), f) }
    case "move": mouse(.leftMouseDragged, at(w[1], w[2]), flags(Array(w.dropFirst(3))))
    case "wave": for i in 0..<120 { mouse(.leftMouseDragged, at("\(560 + i * 3)", "\(200 + (i * 7) % 300)"), []) }      // a long drag, for its smoothness
    case "keydown", "keyup":      // keydown space : a key held in the middle of a drag, until keyup
      guard w.count > 1, let k = Self.codes[w[1]], let e = NSEvent.keyEvent(with: w[0] == "keydown" ? .keyDown : .keyUp, location: .zero, modifierFlags: flags(Array(w.dropFirst(2))), timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: editor.window.windowNumber, context: nil, characters: k.1, charactersIgnoringModifiers: k.1, isARepeat: false, keyCode: k.0) else { log += "NOT FOUND key\n"; break }; send(e)
    case "release": mouse(.leftMouseUp, at(w[1], w[2]), flags(Array(w.dropFirst(3))))
    case "row": let p = row(Int(w[1])!, 0.5, 120), f = flags(Array(w.dropFirst(2))); l.scrollRowToVisible(Int(w[1])!); mouse(.leftMouseDown, p, f); mouse(.leftMouseUp, p, f)
    case "rowdrag":     // rowdrag from to part x : part 0 is the top edge of the row, 1 the bottom
      let a = row(Int(w[1])!, 0.5, 120), b = row(Int(w[2])!, Double(w[3])!, Double(w[4]) ?? 120); mouse(.leftMouseDown, a, [])
      for i in 1...10 { let k = Double(i) / 10; mouse(.leftMouseDragged, NSPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k), []) }; if w.last != "hold" { mouse(.leftMouseUp, b, []) }
    case "sel": let l = c.selection.prefix(12).map(describe); log += "selected \(c.selection.count): \(l.joined(separator: "; "))\n"
    case "guides": log += "guides: \(c.arranger.guideText)\n"
    case "cells":     // cells : where the names in the layers list are, and how wide everything around them is
      let l = editor.layers, clip = l.enclosingScrollView?.contentView.bounds ?? .zero; log += "list \(l.frame.width), column \(l.tableColumns.first?.width ?? 0), seen \(clip.minX)...\(clip.maxX), rows \(l.numberOfRows)\n"
      l.enumerateAvailableRowViews { v, r in let q = l.view(atColumn: 0, row: r, makeIfNecessary: false) as? NSTableCellView; log += "   \(r) row \(v.frame.width) cell \(q?.frame ?? .zero) name \(q?.textField?.frame ?? .zero) “\(q?.textField?.stringValue ?? "none")” hidden \(q?.isHiddenOrHasHiddenAncestor == true)\n" }
    case "fields":
      var l: [String] = []; for k in ["X", "Y", "Width", "Height", "Rotation", "Opacity", "Radius"] { let f = editor.fields[k]!, v = f.isMixed ? "Mixed" : f.value, off = f.isEnabled ? "" : " (off)"; l.append("\(k)=\(v)\(off)") }
      log += "fields: \(l.joined(separator: ", ")) | \(editor.kind.stringValue)\n"
    case "pull":        // pull i j part : drags the selected layer's child i to child j, part 0 is its start and 1 its end. `out x y` drags it to a point. `hold` keeps it there
      guard let p = c.selected, let k = p.children.indices.contains(Int(w[1])!) ? p.children[Int(w[1])!] : nil else { break }; c.select([k]); let a = c.convert(NSPoint(x: c.screen(k.pageFrame).midX, y: c.screen(k.pageFrame).midY), to: nil); var b = a
      if w[2] == "out" { b = at(w[3], w[4]) } else { let r = c.screen(p.children[Int(w[2])!].pageFrame), q = CGFloat(Double(w[3])!); b = c.convert(p.p.stack == 2 ? NSPoint(x: r.midX, y: r.minY + r.height * q) : NSPoint(x: r.minX + r.width * q, y: r.midY), to: nil) }
      let f = flags(w); mouse(.leftMouseDown, a, f); for i in 1...12 { let t = Double(i) / 12; mouse(.leftMouseDragged, NSPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t), f) }; if !w.contains("hold") { mouse(.leftMouseUp, b, f) } else { held2 = (b, f) }
    case "letgo": if let h = held2 { mouse(.leftMouseUp, h.0, h.1); held2 = nil }
    case "order": log += "order: " + (c.selected.map { n in (n.p.type == "TEXT" || !n.hasChildren ? n.parent! : n) }.map { n in "in '\(n.p.name ?? "")': " + n.children.map { "#\($0.index) \($0.p.name ?? "")" }.joined(separator: ", ") } ?? "") + "\n"
    case "textlike":    // textlike words … : selects the first text that starts like this, can grow, and is not covered by a hidden layer
      var hit: Node?; func look(_ n: Node) { if hit != nil || n.p.visible == false || n.p.type == "INSTANCE" { return }; if n.p.type == "TEXT", n.p.text?.hasPrefix(String(line.dropFirst(9))) == true, let m = try? editor.engine?.scene.textModel(n.index), m.maxLines == 0, n.p.flow?.autoSize == 2 { hit = n } else { n.children.forEach(look) } }
      editor.engine?.sync { c.page.map(look) }; if let n = hit { c.selected = n; editor.reveal(n); editor.fill(n); c.fit(n.pageFrame.insetBy(dx: -160, dy: -160)); log += "found #\(n.index)\n" } else { log += "no such text\n" }
    case "words":       // words … : sets the text of the selected layer, as typing would
      if let n = c.selected, var m = try? editor.engine?.sync({ try editor.engine!.scene.textModel(n.index) }) { m.replace(0..<m.chars.count, with: String(line.dropFirst(6)), style: m.ids.first ?? 0); editor.changeText(n) { try $0.write(n, m) }; log += String(format: "words: %.1f ms, of which layout and records %.1f\n", Editor.cost, Editor.wrote) }
    case "segment":     // segment One below the other : clicks that part of a row of choices
      let t = w.dropFirst().joined(separator: " "); func look(_ v: NSView) -> (Segmented, Int)? { if let q = v as? Segmented, let i = q.items.firstIndex(where: { $0.help == t }) { return (q, i) }; for k in v.subviews { if let r = look(k) { return r } }; return nil }
      if let (v, i) = look(editor.extra) { v.scrollToVisible(v.bounds); let p = v.convert(NSPoint(x: v.bounds.width * (CGFloat(i) + 0.5) / CGFloat(v.items.count), y: v.bounds.midY), to: nil); mouse(.mouseMoved, p, []); mouse(.leftMouseDown, p, []); mouse(.leftMouseUp, p, []); log += "segment \(t): \(i + 1) of \(v.items.count)\n" } else { log += "NOT FOUND \(t)\n" }
    case "side":        // side right 40 | side bottom -20 : drags that edge of the selected layer by so many points on screen
      guard let n = c.selected else { log += "NOT FOUND selection\n"; break }; let r = c.screen(n.pageFrame), v = CGFloat(Double(w[2])!), right = w[1] == "right"
      let a = c.convert(right ? NSPoint(x: r.maxX, y: r.midY) : NSPoint(x: r.midX, y: r.maxY), to: nil), b = c.convert(right ? NSPoint(x: r.maxX + v, y: r.midY) : NSPoint(x: r.midX, y: r.maxY + v), to: nil)
      mouse(.leftMouseDown, a, []); for i in 1...10 { let t = CGFloat(i) / 10; mouse(.leftMouseDragged, NSPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t), []) }; mouse(.leftMouseUp, b, [])
    case "slot": log += "slot: \(c.arranger.dropText)\n"; log += "   lift: \(c.arranger.lift.text)\n"
    case "flow": if let n = c.selected { log += "flow: \(Solver.show(n))\n" }
    case "stack": editor.autoLayout()
    case "set":         // set gap 24 | pad 0 24 | main 1 | cross 1 | way 2 | wrap 1 | even 1 | width hug | height fill | free 1
      guard let n = c.selected else { break }; let v = CGFloat(Double(w[2]) ?? 0), how: Sizing = w[2] == "hug" ? .hug : w[2] == "fill" ? .fill : .fixed; var e: FlowChange?
      switch w[1] { case "gap": e = .gap(v); case "pad": e = .pads((0..<4).map { $0 == Int(v) ? CGFloat(Double(w[3])!) : nil }); case "main": e = .align(main: Int(v), cross: nil); case "cross": e = .align(main: nil, cross: Int(v)); case "way": e = .direction(Int(v)); case "wrap": e = .wrap(v > 0)
      case "even": e = .between(v > 0); case "width": e = .size(0, how); case "height": e = .size(1, how); case "free": e = .absolute(v > 0); default: break }
      if let e { let t = CACurrentMediaTime(); var own = 0.0; editor.act { g in let u = CACurrentMediaTime(); defer { own = (CACurrentMediaTime() - u) * 1000 }; return (try g.scene.change([(n, [.flow(e)])]), nil) }
        log += String(format: "set %@: %.1f ms on the main thread, of which layout and records %.1f\n", w.dropFirst().joined(separator: " "), (CACurrentMediaTime() - t) * 1000, own) }
    case "dialog":      // dialog open|unsaved|message : shows one without waiting for an answer; dialog away puts it away
      if w[1] == "away" { Dialog.current?.answer(nil); break }; let a = NSAlert(); a.messageText = w[1] == "message" ? "2 files exported" : "“sample” has changes you haven’t saved"; a.informativeText = w[1] == "message" ? "These may look different: Card.\n\nThe rest stays vector." : "Save them now, or \(appName) can offer them when you open the design again."
      for t in w[1] == "message" ? ["OK", "Show in Finder"] : ["Save", "Cancel", "Keep for Next Time", "Delete Changes"] { a.addButton(withTitle: t).hasDestructiveAction = t.hasPrefix("Delete") }
      a.dialog { [weak self] in self?.log += "   answer \($0.map(String.init) ?? "none")\n" }.stand(over: editor.window)
    case "toastpress": editor.root?.subviews.compactMap { $0 as? Toast }.last?.press()     // the button of the message
    case "toast": log += "message: \(editor.root?.subviews.compactMap { ($0 as? Toast)?.accessibilityLabel() }.last ?? "none")\n"
    case "dropped": log += "drop: \(l.drags?.last ?? "")\n"
    case "figmacopy":     // figmacopy <path> : what another app gets of the copied layers, also written to a file. After it only that is on the clipboard, as if it came from Figma
      let b = Share.board, t = CACurrentMediaTime(), kinds = (b.types ?? []).map(\.rawValue).filter { !$0.hasPrefix("dyn") }; if let d = b.data(forType: .html) { try? d.write(to: URL(fileURLWithPath: String(line.dropFirst(10)))); b.clearContents(); b.setData(d, forType: .html); log += String(format: "   for Figma: %d bytes in %.0f ms, ", d.count, (CACurrentMediaTime() - t) * 1000) + "\(FigmaBoard.has ? "layers" : "nothing") on the clipboard, was \(kinds)\n" } else { log += "   nothing for Figma, only \(kinds)\n" }
    case "exportlist":     // exportlist : what the Export window shows; exportlist flip 0 ticks a row; exportlist run <folder> writes the files without asking
      guard let v = editor.exportWindow else { log += "no Export window\n"; break }; if w.count > 2, w[1] == "flip", let i = Int(w[2]) { v.list.flip(i) }
      if w.count > 2, w[1] == "run" { editor.shareOut.run(v.chosen, to: URL(fileURLWithPath: w[2])); break }
      log += "export window: \(v.told)\n"; for r in v.list.rows { log += "  \(r.on ? "[x]" : "[ ]") \(r.name) | \(ExportRows.told(r)) | \(r.file) | picture \(r.look != nil)\n" }
    case "copied":     // copied : what other apps would get, and how large a picture is
      let b = Share.board, k = b.data(forType: .png).flatMap { NSBitmapImageRep(data: $0) }; log += "copied: \((b.types ?? []).map(\.rawValue).filter { !$0.hasPrefix("dyn") }) \(k.map { "\($0.pixelsWide) × \($0.pixelsHigh) pixels" } ?? "no picture") \(b.string(forType: .string)?.count ?? 0) letters\n"
    case "clipfile": let b = Share.board; b.clearContents(); if let d = try? Data(contentsOf: URL(fileURLWithPath: String(line.dropFirst(9)))) { b.setData(d, forType: .html) }; log += "from Figma: \(FigmaBoard.has)\n"      // clipfile <path> : as if this HTML had been copied in Figma
    case "clip": let t = Share.board.string(forType: .string) ?? "none"; log += "clipboard text: \(t.prefix(60)), layers: \(Clip.ready != nil)\n"
    case "edits":
      let e = editor.engine?.scene.doc.edits ?? [:], gone = e.values.filter(\.isEmpty).count
      log += "edits: \(e.count - gone) removed: \(gone) undo=\(editor.undo.canUndo) redo=\(editor.undo.canRedo)\n"
    case "text": c.window?.makeFirstResponder(editor.search); (editor.search.window?.firstResponder as? NSTextView)?.insertText(String(line.dropFirst(5)), replacementRange: NSRange(location: 0, length: 0))
    case "show": if let f = c.selectionFrame { c.fit(f) }
    case "open": editor.unsaved = false; editor.open(URL(fileURLWithPath: String(line.dropFirst(5))))
    case "page" where w.count > 1: editor.pages.index = Int(w[1])!; editor.changePage(Int(w[1])!)
    case "many":        // many n : n small boxes on the page, to try long lists of neighbours
      guard let g = editor.engine, let p = c.page else { break }; let n = Int(w[1])!, o = c.visiblePage
      var made: [Node] = []
      g.sync { for i in 0..<n { let x = o.minX.rounded() + 20 + CGFloat(i % 25) * 30, y = o.minY.rounded() + 20 + CGFloat(i / 25) * 30
        if let q = try? g.scene.create("ROUNDED_RECTANGLE", name: "Box \(i + 1)", in: p, frame: CGRect(x: x, y: y, width: 20, height: 20)) { made.append(q) } } }
      l.reloadData(); c.select(made); editor.reveal(c.selected); editor.fill(c.selected); c.refresh(); c.invalidate(o)
    default: return instances(w, line) }
    return true
  }
}
