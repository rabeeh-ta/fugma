import AppKit
import FigCodec

/// Test commands for the right panel. Their names start with "mk", so no other set of commands takes them first.
extension Driver {
  private func every<T: NSView>(_ v: NSView, _ f: (T) -> Bool) -> [T] { ((v as? T).map { f($0) ? [$0] : [] } ?? []) + v.subviews.flatMap { every($0, f) } }
  func rightPanel(_ w: [String], _ line: String) -> Bool {
    let e = editor, rest = w.dropFirst().joined(separator: " "), parts = rest.components(separatedBy: " = ")
    func field() -> Field? { every(e.root!) { (f: Field) in f.toolTip == parts[0] && !f.isHiddenOrHasHiddenAncestor }.first }
    switch w[0] {
    case "mkchoose":     // mkchoose Help text = title
      if let v = every(e.root!, { (d: Dropdown) in d.toolTip == parts[0] }).first, let i = v.items.firstIndex(of: parts[1]) { v.index = i; v.pick(i) } else { log += "NOT FOUND choice\n" }
    case "mkhold":       // mkhold Help text = value : the label has been dragged there and is still held
      if let f = field(), f.isEnabled { for i in 1...4 { f.scrubbing?(Double(parts[1])! * Double(i) / 4) } } else { log += "NOT FOUND field\n" }
    case "mkdrop":       // mkdrop Help text = value : lets go of it there
      if let f = field() { f.scrubbed(Double(parts[1])!) } else { log += "NOT FOUND field\n" }
    case "mkput":        // mkput Help text = value
      if let f = field(), f.isEnabled { f.value = parts[1]; f.commit(parts[1]) } else { log += "NOT FOUND field\n" }
    case "mkwide": e.rightWide.constant = CGFloat(Double(w[1])!)   // for this run only, nothing is saved
    case "mklook":       // everything these commands can change about the selected layers
      func num(_ v: CGFloat) -> String { Field.text(Double(v)) }
      for n in e.picked {
        let t = n.p.transform ?? .identity, s = n.p.size ?? .zero, f = n.p.fills?.last
        let place: String = "at \(num(t.tx)),\(num(t.ty)) size \(num(s.width))x\(num(s.height)) turned \(Field.text(angle(t)))"
        let look: String = "opacity \(n.p.opacity ?? 1) radii \(n.p.radii ?? []) stroke \(n.p.strokeWeight ?? 1)"
        let sides: String = n.p.sided == true ? "sides \(n.strokeSides)" : "sides same"
        let sizing: String = "sizing \(n.sizing(0)),\(n.sizing(1))"
        let fill: String = f.map { "fill \($0.type) \($0.color) \($0.opacity) mode \($0.scaleMode)" } ?? "no fill"
        log += "   " + [n.p.name ?? "", place, look, sides, sizing, fill, "trial \(e.trial != nil) undo \(e.undo.canUndo)"].joined(separator: " ") + "\n" }
    case "mkpanel":      // the words and values the panel shows
      let l: [Field] = every(e.root!) { (f: Field) in !f.isHiddenOrHasHiddenAncestor }
      let words: [String] = l.map { f in (f.toolTip ?? "") + "=" + (f.isMixed ? "Mixed" : f.value) }; log += "   panel: " + words.joined(separator: "; ") + "\n"
    case "mkexport":     // mkexport folder format ... : each of these formats at 1x
      let l = w.dropFirst(2).compactMap { ExportSpec.Format(rawValue: $0) }; e.shareOut.set(l.map { ExportSpec($0, .times(1)) }); e.shareOut.run(to: URL(fileURLWithPath: w[1]))
    default: return false }
    return true
  }
}
