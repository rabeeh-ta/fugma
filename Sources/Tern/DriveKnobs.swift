import AppKit
import FigCodec

/// Test commands for the handles inside a shape. Places are on the page.
extension Driver {
  func handles(_ w: [String]) -> Bool {
    let v = w.dropFirst().compactMap(Double.init); guard let k = editor.work.knobs else { return ["knobsee", "knobpull"].contains(w[0]) }
    func numbers() -> String { let l = ["Corner radius"] + Editor.corners + ["Number of points", "How far out the inner points lie", "Where the arc starts", "How much of the ellipse there is", "Size of the hole"]; var out: [String] = []
      func look(_ x: NSView) { if let f = x as? Field, let t = f.toolTip, l.contains(t), !f.isHiddenOrHasHiddenAncestor { out.append("\(t) \(f.isMixed ? "Mixed" : f.value)") }; x.subviews.forEach(look) }; look(editor.root!); return out.joined(separator: ", ") }
    switch w[0] {
    case "knobsee":     // knobsee x y: what shows with the pointer there; without a place it is gone
      let on = k.point(v.count > 1 ? CGPoint(x: v[0], y: v[1]) : nil); log += "handles: \(k.live.map { "\($0.help) at \(Int($0.at.x.rounded())),\(Int($0.at.y.rounded()))" })\(on ? ", on one of them" : "")\n"
    case "knobpull":     // knobpull i dx dy [option] [hold]: pulls a handle by that much. With `hold` it is not let go of
      let l = k.dots(), i = Int(v[0]); guard l.indices.contains(i), v.count > 2 else { log += "NOT FOUND handle\n"; break }; let a = l[i].at, keys: NSEvent.ModifierFlags = w.contains("option") ? .option : []
      k.drag(i, a, .function, false); for n in 1...10 { let t = CGFloat(n) / 10; k.drag(i, CGPoint(x: a.x + v[1] * t, y: a.y + v[2] * t), keys, false) }; log += "while pulled: \(numbers())\n"
      if w.contains("hold") { break }; k.drag(i, CGPoint(x: a.x + v[1], y: a.y + v[2]), keys, true); log += "then: \(numbers())\n"
    case "knoboff": k.cancel(); log += "called off: \(numbers())\n"
    default: return false }
    return true }
}
