import AppKit
import FigCodec

/// Test commands for cropping a picture.
extension Driver {
  func cropLine(_ w: [String]) -> Double {
    func say(_ s: String) { log += "   " + s + "\n" }; func n(_ v: CGFloat) -> String { Field.text(Double(v)) }; func box(_ r: CGRect) -> String { "\(n(r.minX)),\(n(r.minY)) \(n(r.width)) × \(n(r.height))" }
    // An undo step ends with the event it came from, and a hidden window gets none. This one does nothing else.
    defer { if let e = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) { NSApp.postEvent(e, atStart: false) } }
    func see() { guard let v = editor.cropping else { say("not cropping"); return }; let c = v.crop, s = editor.canvas.selected
      say("box \(box(c.box)), picture \(box(c.bounds)), turned \(n(atan2(c.place.b, c.place.a) * 180 / .pi)), zoom \(n(c.zoom)), layer \(s.map { box($0.pageFrame) } ?? "-"), mode \(s?.p.fills?.last?.scaleMode ?? -1), slowest \(String(format: "%.1f", CropView.slowest)) ms, bar \(v.bar.said)") }
    switch w[0] {
    case "crophand":     // crophand box|edge|turn|picture gx gy dx dy [hold] [alt ctrl shift] : takes hold of that and pulls it so far, in points of the window
      guard let v = editor.cropping, w.count > 5 else { say("not cropping"); return 0.1 }; let d = w[1...5].dropFirst().compactMap(Double.init).map { CGFloat($0) }, g = CGPoint(x: d[0], y: d[1]), p = v.hold(w[1], g), f = flags(Array(w.dropFirst(6)))
      func put(_ t: NSEvent.EventType, _ k: CGFloat, _ f: NSEvent.ModifierFlags) { mouse(t, v.convert(NSPoint(x: p.x + d[2] * k, y: p.y + d[3] * k), to: nil), f) }
      CropView.slowest = 0; put(.leftMouseDown, 0, f); for i in 1...12 { put(.leftMouseDragged, CGFloat(i) / 12, f) }; if !w.contains("hold") { put(.leftMouseUp, 1, f) }; see(); return 0.4
    case "cropspeed":    // cropspeed box|edge|turn|picture gx gy dx dy : there and back in 120 steps, one for each picture of the screen
      guard let v = editor.cropping, w.count > 5 else { say("not cropping"); return 0.1 }; let d = w.dropFirst(2).compactMap(Double.init).map { CGFloat($0) }, p = v.hold(w[1], CGPoint(x: d[0], y: d[1])); var i = 0; CropView.slowest = 0; v.down(p, [])
      Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { t in i += 1; let k = 1 - abs(1 - CGFloat(i) / 60); v.dragged(NSPoint(x: p.x + d[2] * k, y: p.y + d[3] * k), []); if i >= 120 { t.invalidate(); v.up(p, []); say("slowest step \(String(format: "%.1f", CropView.slowest)) ms") } }; return 2.6
    case "cropopen": if let n = editor.canvas.selected, let i = n.p.fills?.lastIndex(where: { $0.type == 5 }) { editor.showPaint(n, .fills, i) }; return 0.4
    case "cropend": if let v = editor.cropping { mouse(.leftMouseUp, v.convert(v.spot, to: nil), flags(w)) }; see(); return 0.3
    case "cropat": let q = NSPoint(x: Double(w[1])!, y: Double(w[2])!); say("\(editor.cropping.map { v in "\(v.grab(at: v.convert(at("\(q.x)", "\(q.y)"), from: nil)).map { "\($0)" } ?? "nothing")" } ?? "not cropping")"); return 0.1
    default: see(); return 0.1 } }
}
