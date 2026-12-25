import AppKit
import FigCodec

extension Driver {
  /// The list of the file's styles, by the number of the row, from 0. Folders are rows too, the words over each kind aren't.
  ///   list                              what is there, with a star at what is chosen and a plus at what is in a chosen folder
  ///   listall, listdraw                 chooses every row of the first kind, and times how long drawing what is in view takes
  ///   listclick n [cmd|shift|gear|fold|twice]…   a click on a row, on its button, or on the triangle of a folder
  ///   listmenu n                        a right click
  ///   listdrag n m top|middle|bottom    drags row n over that part of row m; m can be "end"
  ///   listhold n m part, listhover n    the same without letting go, and only the pointer over it
  ///   listkey k [cmd|shift|alt]…        a key for the list
  ///   listname words                    types a name for a folder and presses Return; without words Escape
  ///   newstyle text|color|effect|layout [layer]   opens the window that makes one, from the plus or from the selected layer
  ///   stylename words, stylenote words  types into that window
  ///   stylefield n value                enters something in the n-th field of the open window, as stylewindow lists them
  ///   leftstyles                        the styles on the left, where the layers are
  ///   stylemaker name | description     types into the page of the color window
  ///   stylego                           "Create style" there, stylenew the one in the open picker
  func styleList(_ w: [String], _ line: String) -> Double? {
    guard ["list", "listall", "listdraw", "listclick", "listhover", "listmenu", "listdrag", "listhold", "listkey", "listname", "newstyle", "stylename", "stylenote", "stylego", "stylenew", "stylemaker", "stylefield", "stylewindow", "leftstyles"].contains(w[0]) else { return nil }
    let b = editor.pagePanel?.board, f = flags(Array(w.dropFirst(2)))
    func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }; func inside<T: NSView>(_ t: T.Type) -> [T] { SideWindow.current?.contentView.map { all($0).compactMap { $0 as? T } } ?? [] }
    func see() { log += "   \(editor.pagePanel?.board?.report ?? "no styles") | undo \(editor.undo.canUndo)\n" }
    func lost() -> Double { log += "FAILED: no such row\n"; return 0.1 }
    switch w[0] {
    case "list": see()
    case "listall": b?.chooseAll()
    case "listdraw": guard let b, let r = b.bitmapImageRepForCachingDisplay(in: b.visibleRect) else { return lost() }; var all: [Double] = []; for _ in 0..<9 { let t = CACurrentMediaTime(); b.cacheDisplay(in: b.visibleRect, to: r); all.append((CACurrentMediaTime() - t) * 1000) }; log += String(format: "   %d rows, %d in view, drawn in %.1f ms\n", b.count, Int(b.visibleRect.height / StyleBoard.tall), all.sorted()[4])
    case "listclick": guard let n = Int(w[1]), let p = w.contains("fold") ? b?.chevron(n) : b?.point(n, gear: w.contains("gear")) else { return lost() }; mouse(.mouseMoved, p, f); for k in 1...(w.contains("twice") ? 2 : 1) { mouse(.leftMouseDown, p, f, k); mouse(.leftMouseUp, p, f, k) }
    case "listhover": guard let n = Int(w[1]), let p = b?.point(n) else { return lost() }; mouse(.mouseMoved, p, [])
    case "listmenu": guard let n = Int(w[1]), let p = b?.point(n) else { return lost() }; mouse(.rightMouseDown, p, []); mouse(.rightMouseUp, p, [])
    case "listdrag", "listhold":
      let part: CGFloat = ["top": 0.1, "middle": 0.5, "bottom": 0.9][w.last ?? ""] ?? 0.5; guard let b, let n = Int(w[1]), let p = b.point(n), let q = w[2] == "end" ? b.point(b.count - 1, part: 1.4) : Int(w[2]).flatMap({ b.point($0, part: part) }) else { return lost() }
      mouse(.leftMouseDown, p, []); for i in 1...6 { let k = CGFloat(i) / 6; mouse(.leftMouseDragged, NSPoint(x: p.x + (q.x - p.x) * k, y: p.y + (q.y - p.y) * k), []) }; if w[0] == "listdrag" { mouse(.leftMouseUp, q, []) }
    // The app only hands a list the keys it asks for.
    case "listkey": if let b, let c = Self.codes[w[1]]?.0, editor.keeps(c, b) { key(w[1], f) } else { log += "FAILED: this key goes to the canvas\n" }
    case "listname": let t = b?.subviews.compactMap { $0 as? VariableEntry }.first; guard let t else { log += "FAILED: nothing asks for a name\n"; return 0.1 }; if w.count == 1 { _ = t.control(t, textView: NSTextView(), doCommandBy: #selector(NSResponder.cancelOperation(_:))) } else { let s = String(line.dropFirst(9)); t.currentEditor()?.string = s; t.stringValue = s; t.end() }
    case "newstyle": let k: StyleKind = ["text": .text, "effect": .effect, "layout": .grid][w[1]] ?? .fill
      if w.contains("layer") { if let p = editor.stylePanel, let v = editor.asides.values.first?.from ?? editor.extra.arrangedSubviews.last { _ = p; editor.newStyle(k.slot, editor.picked, from: v) } } else if let v = editor.pagePanel?.plus { editor.newStyle(k.slot, from: v) }
    case "stylename": let s = String(line.dropFirst(10)); if let t = inside(NSTextField.self).first(where: \.isEditable) { SideWindow.current?.makeFirstResponder(t); t.currentEditor()?.selectAll(nil); t.currentEditor()?.insertText(s) } else { log += "FAILED: no window\n" }
    case "stylenote": if let t = inside(NoteField.self).first { t.edit(); t.text?.insertText(String(line.dropFirst(10)), replacementRange: NSRange(location: NSNotFound, length: 0)) } else { log += "FAILED: no window\n" }
    case "stylemaker": let l = PaintWindow.current?.contentView.map(all) ?? [], p = line.dropFirst(11).split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }; if let t = l.compactMap({ $0 as? NSTextField }).first(where: \.isEditable), let n = l.compactMap({ $0 as? NoteField }).first, p.count == 2 { t.stringValue = p[0]; n.edit(); n.text?.insertText(p[1], replacementRange: NSRange(location: NSNotFound, length: 0)) } else { log += "FAILED: no page for a new color style\n" }
    case "stylefield": let l = inside(Field.self); if let i = Int(w[1]), l.indices.contains(i) { l[i].commit(w[2]) } else { log += "FAILED: no such field\n" }
    case "leftstyles": editor.browser.look(2)
    case "stylenew": if let v = StylePicker.current, let b = all(v).compactMap({ $0 as? Button }).first(where: { $0.title == "Create style" }) { _ = b.accessibilityPerformPress() } else { log += "FAILED: no picker\n" }
    case "stylego": if let b = inside(Button.self).first(where: { $0.title == "Create style" }) { log += "   button on: \(b.isEnabled)\n"; _ = b.accessibilityPerformPress() } else { log += "FAILED: no button\n" }
    default: log += "   window: \(SideWindow.current?.aside.title ?? "none") fields \(inside(Field.self).map(\.value)) button \(inside(Button.self).first { $0.title == "Create style" }.map { "\($0.isEnabled)" } ?? "none")\n" }
    return 0.4 }
}
