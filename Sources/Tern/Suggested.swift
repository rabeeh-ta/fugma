import AppKit
import FigCodec

/// Suggest auto layout, and the blue dots that show in the layer list which frames it made.
extension Editor {
  private static let made = NSMapTable<Engine, NSMutableIndexSet>.weakToStrongObjects()
  /// Frames a suggestion made that nobody has picked since.
  func isSuggested(_ n: Node) -> Bool { !n.insideInstance && engine.flatMap { Self.made.object(forKey: $0) }?.contains(n.index) == true }
  @objc func suggestLayout() {
    if multi.stops() { return }; let l = picked; guard let g = engine else { return }; guard !l.isEmpty else { say(Refusal("Select a frame, or the layers to arrange")); return }; var made: [Int] = [], top: Node?
    act { g in let (s, t, m) = try g.scene.suggestLayout(l); made = m.filter { $0 !== t }.map(\.index); top = t; return (s, [t]) }
    guard top != nil else { return }; let set = NSMutableIndexSet(); made.forEach(set.add); Self.made.setObject(set, forKey: g); layers.reloadData(); if let top { layers.expandItem(top); layers.selectRowIndexes(IndexSet(integer: max(layers.row(forItem: top), 0)), byExtendingSelection: false) } }
  /// A frame somebody picked is not new any more.
  func seen(_ l: [Node]) {
    guard let g = engine, let set = Self.made.object(forKey: g), set.count > 0 else { return }
    for n in l where set.contains(n.index) { set.remove(n.index); let r = layers.row(forItem: n); if r >= 0 { (layers.rowView(atRow: r, makeIfNecessary: false) as? LayerRow)?.isNew = false } } }
}
