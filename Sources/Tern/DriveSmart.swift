import AppKit
import FigCodec

extension Driver {
  /// Says how the layers of an even selection stand, which are marked, and where their rings are on the page.
  func smartLine() {
    let c = editor.canvas, h = editor.hands.handles
    func t(_ r: CGRect) -> String { "\(Field.text(Double(r.minX))),\(Field.text(Double(r.minY))) \(Field.text(Double(r.width)))×\(Field.text(Double(r.height)))" }
    log += "smart: \(c.selection.count) selected, handles \(h.isHidden ? "hidden" : "shown"), marked \(h.marks.map { $0.p.name ?? "" })\n"
    for n in editor.engine?.scene.shown?.children ?? [] where n.p.size != nil { log += "   \(c.selection.contains { $0 === n } ? "*" : " ") \(n.p.name ?? "") \(t(n.pageFrame))\n" }
    if let g = c.gripFrame { log += "   squares around \(t(g))\n" } }
}
