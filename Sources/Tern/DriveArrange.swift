import AppKit
import FigCodec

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
    case "release": mouse(.leftMouseUp, at(w[1], w[2]), flags(Array(w.dropFirst(3))))
    case "row": let p = row(Int(w[1])!, 0.5, 120), f = flags(Array(w.dropFirst(2))); l.scrollRowToVisible(Int(w[1])!); mouse(.leftMouseDown, p, f); mouse(.leftMouseUp, p, f)
    case "rowdrag":     // rowdrag from to part x : part 0 is the top edge of the row, 1 the bottom
      let a = row(Int(w[1])!, 0.5, 120), b = row(Int(w[2])!, Double(w[3])!, Double(w[4]) ?? 120); mouse(.leftMouseDown, a, [])
      for i in 1...10 { let k = Double(i) / 10; mouse(.leftMouseDragged, NSPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k), []) }; if w.last != "hold" { mouse(.leftMouseUp, b, []) }
    case "sel": let l = c.selection.prefix(12).map(describe); log += "selected \(c.selection.count): \(l.joined(separator: "; "))\n"
    case "guides": log += "guides: \(c.arranger.guideText)\n"
    case "fields":
      var l: [String] = []; for k in ["X", "Y", "Width", "Height", "Rotation", "Opacity", "Radius"] { let f = editor.fields[k]!, v = f.isMixed ? "Mixed" : f.value, off = f.isEnabled ? "" : " (off)"; l.append("\(k)=\(v)\(off)") }
      log += "fields: \(l.joined(separator: ", ")) | \(editor.kind.stringValue)\n"
    case "slot": log += "slot: \(c.arranger.dropText)\n"
    case "flow": if let n = c.selected { log += "flow: \(Solver.show(n))\n" }
    case "stack": editor.autoLayout()
    case "set":         // set gap 24 | pad 0 24 | main 1 | cross 1 | way 2 | wrap 1 | even 1 | width hug | height fill | free 1
      guard let n = c.selected else { break }; let v = CGFloat(Double(w[2]) ?? 0), how: Sizing = w[2] == "hug" ? .hug : w[2] == "fill" ? .fill : .fixed; var e: FlowChange?
      switch w[1] { case "gap": e = .gap(v); case "pad": e = .pads((0..<4).map { $0 == Int(v) ? CGFloat(Double(w[3])!) : nil }); case "main": e = .align(main: Int(v), cross: nil); case "cross": e = .align(main: nil, cross: Int(v)); case "way": e = .direction(Int(v)); case "wrap": e = .wrap(v > 0)
      case "even": e = .between(v > 0); case "width": e = .size(0, how); case "height": e = .size(1, how); case "free": e = .absolute(v > 0); default: break }
      if let e { let t = CACurrentMediaTime(); editor.apply(flow: n, [e]); log += String(format: "set %@: %.1f ms on the main thread\n", w.dropFirst().joined(separator: " "), (CACurrentMediaTime() - t) * 1000) }
    case "toast": log += "message: \(editor.root?.subviews.compactMap { ($0 as? Toast)?.accessibilityLabel() }.last ?? "none")\n"
    case "dropped": log += "drop: \(l.drags?.last ?? "")\n"
    case "clip": let t = NSPasteboard.general.string(forType: .string) ?? "none"; log += "clipboard text: \(t.prefix(60)), layers: \(Clip.ready != nil)\n"
    case "edits":
      let e = editor.engine?.scene.doc.edits ?? [:], gone = e.values.filter(\.isEmpty).count
      log += "edits: \(e.count - gone) removed: \(gone) undo=\(editor.undo.canUndo) redo=\(editor.undo.canRedo)\n"
    case "text": c.window?.makeFirstResponder(editor.search); (editor.search.window?.firstResponder as? NSTextView)?.insertText(String(line.dropFirst(5)), replacementRange: NSRange(location: 0, length: 0))
    case "show": if let f = c.selectionFrame { c.fit(f) }
    case "open": editor.unsaved = false; editor.open(URL(fileURLWithPath: String(line.dropFirst(5))))
    case "page": editor.pages.index = Int(w[1])!; editor.changePage(Int(w[1])!)
    case "many":        // many n : n small boxes on the page, to try long lists of neighbours
      guard let g = editor.engine, let p = c.page else { break }; let n = Int(w[1])!, o = c.visiblePage
      var made: [Node] = []
      g.sync { for i in 0..<n { let x = o.minX.rounded() + 20 + CGFloat(i % 25) * 30, y = o.minY.rounded() + 20 + CGFloat(i / 25) * 30
        if let q = try? g.scene.create("ROUNDED_RECTANGLE", name: "Box \(i + 1)", in: p, frame: CGRect(x: x, y: y, width: 20, height: 20)) { made.append(q) } } }
      l.reloadData(); c.select(made); editor.reveal(c.selected); editor.fill(c.selected); c.refresh(); c.invalidate(o)
    default: return false }
    return true
  }
}
