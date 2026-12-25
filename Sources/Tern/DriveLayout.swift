import AppKit
import FigCodec

/// Test commands for auto layout: `lay tree` tells where everything on the page is and how it gets its size, `lay room` what would fill now, `lay label` what stands under the box.
extension Driver {
  func layoutLine(_ w: [String], _ line: String) {
    let c = editor.canvas; func f(_ v: CGFloat) -> String { Field.text(Double(v)) }
    func tell(_ n: Node, _ deep: Int) {
      let t = n.p.transform ?? .identity, z = n.p.size ?? .zero, way = ["", " across", " down", " grid"][min(n.p.stack ?? 0, 3)], cell = n.parent?.isGrid == true ? Lattice.cells(n.parent!).first { $0.node === n }?.cell : nil
      log += "  " + String(repeating: "  ", count: deep) + "\(n.p.name ?? "") \(f(t.tx)),\(f(t.ty)) \(f(z.width))x\(f(z.height)) \(n.sizing(0))/\(n.sizing(1))\(way)\(n.p.flow?.wrap == true ? " wrap" : "")\(cell.map { " cell \($0.row),\($0.column) of \($0.rows)x\($0.columns)" } ?? "")" + (n.isGrid ? " columns \(n.gridColumns.map { "\($0.kind) \(f($0.value))" }) rows \(n.gridRows.map { "\($0.kind) \(f($0.value))" })\(n.gridAutoRows ? " auto" : "")\(n.gridFlows ? " flowing" : "")" : "") + "\n"
      for k in n.children { tell(k, deep + 1) } }
    switch w.count > 1 ? w[1] : "" {
    case "tree": editor.engine?.sync { for n in c.page?.children ?? [] { tell(n, 0) } }
    case "room": log += "   \(c.arranger.full.text)\n"
    case "label": let l = (c.layer?.sublayers ?? []).compactMap { $0 as? CATextLayer }.first { !$0.isHidden && ($0.string as? String)?.contains("×") == true }; log += "   label \(l?.string as? String ?? "none")\n"
    default: log += "NOT FOUND lay \(w.dropFirst().joined(separator: " "))\n" } }
}
