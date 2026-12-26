import AppKit
import FigCodec

extension Driver {
  /// Test commands for shared styles and text tools. Styles go by their number in the file, never by name.
  func styling(_ w: [String], _ line: String) -> Double? {
    func slot(_ s: String) -> StyleSlot { ["text": .text, "fill": .fill, "stroke": .stroke, "effect": .effect, "grid": .grid][s] ?? .fill }
    func see() { let p = editor.stylePanel, d = StyleDesk.of(editor); log += "   styles: \(p?.report ?? "no panel") | \(d.map { d in [StyleKind.fill, .text, .effect, .grid].map { "\(d.lists[$0]?.count ?? 0)" }.joined(separator: "/") } ?? "") undo \(editor.undo.canUndo)\n" }
    switch w[0] {
    // A hidden window gets no keys, so typing goes straight to the text.
    case "textedit": if let n = editor.canvas.selected { _ = editor.editText(n) }; return 0.3
    case "say": let t = editor.texting; for c in line.dropFirst(4) { t?.insertText(String(c), replacementRange: NSRange(location: NSNotFound, length: 0)) }; return 0.1
    case "textkey": editor.texting?.doCommand(by: NSSelectorFromString(w[1])); return 0.1
    case "textdrag":      // textdrag x1 y1 x2 y2 [clicks] : the pointer selects letters while typing
      if let t = editor.texting, w.count > 4 { let v = w.dropFirst().compactMap(Double.init), n = v.count > 4 ? Int(v[4]) : 1, a = at(w[1], w[2]), b = at(w[3], w[4])
        func made(_ k: NSEvent.EventType, _ p: NSPoint) -> NSEvent? { NSEvent.mouseEvent(with: k, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: editor.window.windowNumber, context: nil, eventNumber: 0, clickCount: n, pressure: 1) }
        for i in 1...5 { if a != b, let e = made(.leftMouseDragged, NSPoint(x: a.x + (b.x - a.x) * Double(i) / 5, y: a.y + (b.y - a.y) * Double(i) / 5)) { NSApp.postEvent(e, atStart: false) } }
        if let e = made(.leftMouseUp, b) { NSApp.postEvent(e, atStart: false) }; if let e = made(.leftMouseDown, a) { t.mouseDown(with: e) } }; return 0.2
    case "textall": editor.texting?.selectAll(nil); return 0.05
    case "textend": editor.texting?.finish(); return 0.4
    case "textdo": let v = Int(w.last ?? "") ?? 0, c: TextChange = ["list": .list(v), "indent": .indent(v), "case": .textCase(v), "line": .decoration(v), "most": .maxLines(v), "link": .link(.web(w.count > 2 ? w[2] : ""))][w[1]] ?? .decoration(0); editor.textPanel?.change(c); return 0.3
    case "textinfo": if let g = editor.engine, let n = editor.canvas.selected, let m = editor.texting?.model ?? (try? g.sync { try g.scene.textModel(n) }) { log += "   kinds \(m.paras.map { "\($0.kind)/\($0.level)" }) letters \(m.chars.count) lines \(m.looks(nil).map(\.decoration)) most \(m.maxLines) size \(n.p.size ?? .zero)\n" }; return 0.05
    case "undotime": let t = CACurrentMediaTime(); if w.last == "again" { editor.undo.redo() } else { editor.undo.undo() }; log += String(format: "   took %.1f ms\n", (CACurrentMediaTime() - t) * 1000); return 0.3
    default: break }
    guard let p = editor.stylePanel else { if w[0] == "styles" { see(); return 0.05 }; return nil }
    switch w[0] {
    case "styles": see()
    case "stylemake": p.make(slot(w[1]), w.dropFirst(2).joined(separator: " "))
    case "stylepick": p.choose(slot(w[1]), p.window == nil ? editor.extra.arrangedSubviews.last ?? p : p)
    case "stylefind": StylePicker.current?.type(w.dropFirst().joined(separator: " ")); log += "   listed \(StylePicker.current?.count ?? -1)\n"
    case "styleuse": guard let d = StyleDesk.of(editor), let s = d.lists.values.joined().first(where: { $0.node == Int(w[2]) }) else { log += "NO SUCH STYLE\n"; return 0.05 }; p.use(slot(w[1]), s)
    case "styledetach": p.detach(slot(w[1]))
    case "styleopen": if let t = p.used(slot(w[1])) { StyleDesk.of(editor)?.open = (t.id, slot(w[1])); editor.wantsAside = "style"; editor.rebuild() }
    case "stylecolor": if let t = p.used(slot(w[1])) { p.change(t, .paint(.color(0, w.dropFirst(2).prefix(3).map { CGFloat(Double($0) ?? 0) }))) }
    case "stylesize": if let t = p.used(.text) { p.change(t, .text(.size(CGFloat(Double(w[1]) ?? 12)))) }
    case "styleblur": if let t = p.used(.effect) { p.change(t, .effect(.radius(0, CGFloat(Double(w[1]) ?? 0)))) }
    case "stylewait":
      // Until every layer has followed.
      func again(_ n: Int) { let g = editor.engine, more = g?.sync { g!.scene.stylesPending } ?? false; if !more || n > 400 { let d = StyleDesk.of(editor); log += String(format: "   followed after %.0f ms, %d turns, longest %.1f ms, %d records\n", (d?.took ?? 0) * 1000, d?.turns ?? 0, (d?.worst ?? 0) * 1000, g?.sync { g!.scene.spreadCount.done } ?? 0); held = false } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { again(n + 1) } } }
      held = true; again(0)
    default: return nil }
    return 0.3
  }
}
