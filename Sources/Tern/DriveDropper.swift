import AppKit
import FigCodec

extension Driver {
  /// dropsee | dropmove x y | droppress x y [shift cmd] | droptake [shift cmd] | dropspeed | dropstart | dropout x y | dropmake style|variable Name : the eyedropper, in points of the window. The hidden window gets no mouse and no keys of its own.
  func dropLine(_ w: [String]) -> Double {
    func say(_ s: String) { log += "   " + s + "\n" }
    func see() { guard let d = Dropper.current else { let s = editor.canvas.selected; say("not picking, copied \(Share.board.string(forType: .string) ?? "-"), fills \((s?.p.fills ?? []).map { p in ColorField.hex(NSColor(p.color)) + (p.colorLink == nil ? "" : " tied") }), style \(s?.p.fillStyle == nil ? "no" : "yes")"); return }
      say("picking \(d.picked.map { ColorField.hex($0.color) + " " + ($0.origin.map { ($0.isStyle ? "style " : "variable ") + $0.name } ?? "no name") } ?? "nothing"), card \(d.said)") }
    guard w[0] != "dropsee" else { see(); return 0.05 }
    if w[0] == "dropstart" { editor.pickColor(); return 0.2 }
    if w[0] == "dropmake" { func find(_ v: NSView) -> PickedMaker? { (v as? PickedMaker) ?? v.subviews.lazy.compactMap(find).first }; if let v = Popup.current?.contentView.flatMap(find) { v.fill(w[1] == "style" ? 0 : 1, w.dropFirst(2).joined(separator: " ")) } else { say("no window") }; return 0.3 }
    guard let d = Dropper.current else { say("not picking"); return 0.05 }
    switch w[0] {
    case "dropmove": d.look(d.convert(at(w[1], w[2]), from: nil)); see()
    case "droppress": let p = at(w[1], w[2]), f = flags(Array(w.dropFirst(3))); mouse(.leftMouseDown, p, f); mouse(.leftMouseUp, p, f); return 0.5
    case "dropout": let p = at(w[1], w[2]); if let e = NSEvent.mouseEvent(with: .leftMouseDown, location: p, modifierFlags: [], timestamp: 0, windowNumber: editor.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { say(d.seen(e) == nil ? "kept" : "passed on"); see() }
    case "droptake": if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags(Array(w.dropFirst())), timestamp: 0, windowNumber: editor.window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) { _ = d.key(e) }; return 0.5
    default:
      var most = 0.0, all = 0.0; let b = d.bounds, n = 240; for i in 0..<n { let k = CGFloat(i) / CGFloat(n), t = CACurrentMediaTime(); d.look(NSPoint(x: b.minX + 260 + (b.width - 560) * k, y: b.midY + sin(k * 25) * b.height * 0.25)); d.loupe.display(); let o = CACurrentMediaTime() - t; most = max(most, o); all += o }
      say(String(format: "slowest %.1f ms, usually %.2f ms", most * 1000, all / Double(n) * 1000)) }
    return 0.1 }
}
