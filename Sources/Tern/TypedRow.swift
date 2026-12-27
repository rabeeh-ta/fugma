import AppKit
import FigCodec

/// A new text has its row in the list of layers from the first letter, although the file only gets it when typing ends.
/// "If you take a look at the left sidebar, you'll notice that the layer name reflects the string of text on the canvas": https://help.figma.com/hc/en-us/articles/30938465113751
extension Editor {
  /// Called after every change to the letters. `n`: the layer that is typed in, nil for a new one in `p`.
  func typed(_ words: String, _ n: Node?, was: String, in p: Node) {
    let name = Scene.name(words)
    if let n {     // one that is named after its words
      guard n.p.name == Scene.name(was) else { return }; let r = layers.row(forItem: n); guard r >= 0, let v = layers.view(atColumn: 0, row: r, makeIfNecessary: false) as? NSTableCellView else { return }; v.textField?.stringValue = name; return }
    guard words.contains(where: { !$0.isWhitespace }) else { untyped(); return }
    quiet = true; defer { quiet = false }
    if let t = typedRow { if t.p.name != name { t.p.name = name; let r = layers.row(forItem: t); if r >= 0 { layers.reloadData(forRowIndexes: [r], columnIndexes: [0]) } }; return }
    // A list of search results holds only what was found.
    guard found == nil, engine != nil else { return }
    for q in sequence(first: p, next: \.parent).reversed() where q !== canvas.page && q.p.type != "CANVAS" && q !== p { layers.expandItem(q) }
    let t = Scene.unwritten("TEXT", name, in: p); typedRow = t
    if p === canvas.page { if let i = place(of: t, in: p) { layers.insertItems(at: [i], inParent: nil, withAnimation: []) } } else { layers.reloadItem(p, reloadChildren: true); layers.expandItem(p) }
    let r = layers.row(forItem: t); if r >= 0 { layers.selectRowIndexes([r], byExtendingSelection: false); layers.scrollRowToVisible(r) } }
  /// Typing ended: the row goes, and the real layer comes with the change that writes it.
  func untyped() {
    guard let t = typedRow else { return }; quiet = true; defer { quiet = false }; guard let p = t.parent else { typedRow = nil; layers.reloadData(); return }
    let i = place(of: t, in: p); typedRow = nil; if p === canvas.page, let i { layers.removeItems(at: [i], inParent: nil, withAnimation: []) } else { layers.reloadItem(p, reloadChildren: true) }; layers.deselectAll(nil) }
  private func place(of t: Node, in p: Node) -> Int? { let l = kids(p === canvas.page ? nil : p); return l.lastIndex { $0 === t }.map { l.count - 1 - $0 } }
  /// The layers of `p` with the one that is being typed, where it will be: in front of what was selected, or else of all.
  func withTyped(_ l: [Node], _ p: Node) -> [Node] {
    guard let t = typedRow, t.parent === p else { return l }; var l = l; let i = p.arranges ? nil : l.lastIndex { k in TextEditing.beneath.contains { $0 === k } }; l.insert(t, at: i.map { $0 + 1 } ?? l.count); return l }
}
