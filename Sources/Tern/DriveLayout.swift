import AppKit
import FigCodec

/// Test commands for auto layout: `lay tree` tells where everything on the page is and how it gets its size, `lay room` what would fill now, `lay label` what stands under the box,
/// `lay tracks` where the labels of a grid's columns and rows are, `lay press Words` presses a control or an entry with these words, `lay put Words = value` types in a field, `lay cell 3 2` picks a size in the grid picker, `lay panel` reads the fields of the panel.
extension Driver {
  /// Views on screen, those of an open menu or picker first.
  private func shown<T: NSView>(_ f: (T) -> Bool) -> [T] {
    func go(_ v: NSView) -> [T] { v.isHidden ? [] : ((v as? T).map { f($0) ? [$0] : [] } ?? []) + v.subviews.flatMap(go) }
    return ([Popup.current?.contentView, SideWindow.current?.contentView, editor.root] as [NSView?]).compactMap { $0 }.flatMap(go) }
  /// Presses a control or an entry of a menu by its words, as someone would who can't see it.
  private func press(_ t: String) -> Bool {
    if let m: MenuList = shown({ _ in true }).first, let e = m.rows.accessibilityChildren()?.compactMap({ $0 as? NSAccessibilityElement }).first(where: { $0.accessibilityLabel() == t }) { return e.accessibilityPerformPress() }
    if let s: Segmented = shown({ $0.items.contains { $0.help == t || $0.title == t } }).first, let i = s.items.firstIndex(where: { $0.help == t || $0.title == t }) { s.index = i; s.pick(i); return true }
    if let c: Control = shown({ $0.toolTip == t || ($0 as? Button)?.title == t }).first { return c.accessibilityPerformPress() }; return false }
  func layoutLine(_ w: [String], _ line: String) {
    let c = editor.canvas; func f(_ v: CGFloat) -> String { Field.text(Double(v)) }
    func tell(_ n: Node, _ deep: Int) {
      let t = n.p.transform ?? .identity, z = n.p.size ?? .zero, way = ["", " across", " down", " grid"][min(n.p.stack ?? 0, 3)], cell = n.parent?.isGrid == true ? Lattice.cells(n.parent!).first { $0.node === n }?.cell : nil
      log += "  " + String(repeating: "  ", count: deep) + "\(n.p.name ?? "") \(f(t.tx)),\(f(t.ty)) \(f(z.width))x\(f(z.height)) \(n.sizing(0))/\(n.sizing(1))\(way)\(n.p.flow?.wrap == true ? " wrap" : "")\(cell.map { " cell \($0.row),\($0.column) of \($0.rows)x\($0.columns)" } ?? "")" + (n.isGrid ? " columns \(n.gridColumns.map { "\($0.kind) \(f($0.value))" }) rows \(n.gridRows.map { "\($0.kind) \(f($0.value))" })\(n.gridAutoRows ? " auto" : "")\(n.gridFlows ? " flowing" : "")" : "") + "\n"
      for k in n.children { tell(k, deep + 1) } }
    switch w.count > 1 ? w[1] : "" {
    case "tree": editor.engine?.sync { for n in c.page?.children ?? [] { tell(n, 0) } }
    case "tracks": log += "   \(editor.tracks.view.told)\n"
    case "press": let t = w.dropFirst(2).joined(separator: " "); if !press(t) { log += "NOT FOUND \(t)\n" }
    case "put": let q = w.dropFirst(2).joined(separator: " ").components(separatedBy: " = "); if let v: Field = shown({ $0.toolTip == q[0] }).first, q.count == 2 { v.value = q[1]; if v.special?(q[1]) != true { v.commit(q[1]) } } else { log += "NOT FOUND field\n" }
    case "cell": if let v: GridCells = shown({ _ in true }).first, w.count > 3, let x = Int(w[2]), let y = Int(w[3]) { let p = v.convert(NSPoint(x: CGFloat(x) * GridCells.step - 10, y: CGFloat(y) * GridCells.step - 10), to: nil), k = v.window!
      for t in [NSEvent.EventType.mouseMoved, .leftMouseDown, .leftMouseUp].prefix(w.contains("over") ? 1 : 3) { if let e = NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: 0, windowNumber: k.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { switch t { case .mouseMoved: v.mouseMoved(with: e); case .leftMouseDown: v.mouseDown(with: e); default: v.mouseUp(with: e) } } } } else { log += "NOT FOUND cells\n" }
    case "panel": let l: [Field] = shown { _ in true }; log += "   " + l.map { "\($0.toolTip ?? "")=\($0.isMixed ? "Mixed" : $0.value)" }.joined(separator: "; ") + "\n"
      let b: [GridBox] = shown { _ in true }; if let b = b.first { log += "   size \(b.accessibilityValue() ?? "")\n" }
    case "hold": if let n = c.selected { editor.apply(flow: n, [.hold(across: Int(w[2]), down: Int(w[3]))]) }      // lay hold 2 0 : held to the right and the top
    case "columns": if let n = c.selected { var q = LayoutGrid(.columns); q.count = Int(w[2])!; q.gutter = CGFloat(Double(w[3])!); q.offset = CGFloat(Double(w[4])!); editor.act { g in (try g.scene.change(grids: n, .add(q)), nil) } }      // lay columns 4 20 0 : a layout guide that stretches
    case "room": log += "   \(c.arranger.full.text)\n"
    case "label": let l = (c.layer?.sublayers ?? []).compactMap { $0 as? CATextLayer }.first { !$0.isHidden && ($0.string as? String)?.contains("×") == true }; log += "   label \(l?.string as? String ?? "none")\n"
    default: log += "NOT FOUND lay \(w.dropFirst().joined(separator: " "))\n" } }
}
