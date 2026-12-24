import AppKit
import FigCodec

/// Test commands for what is drawn over the design.
extension Driver {
  func overlays(_ w: [String]) -> Double? {
    let c = editor.canvas
    switch w[0] {
    case "nameclash":   // pairs of names whose letters lie on each other
      let l = c.names.shown.map { $0.1.insetBy(dx: 0, dy: 3) }; var n = 0; for i in l.indices { for j in l.indices.dropFirst(i + 1) where l[i].intersects(l[j]) { n += 1 } }
      log += "   \(l.count) names, \(n) pairs overlap, dark page \(c.names.darkPage)\n"
    case "namecost":    // one step of the names while zooming, in milliseconds
      let z = c.zoom, o = c.origin; var l: [Double] = []
      for i in 0..<200 { c.zoom = z * (1 + CGFloat(i % 50) / 50); let t = CACurrentMediaTime(); c.names.update(); l.append((CACurrentMediaTime() - t) * 1000) }
      c.zoom = z; c.origin = o; c.names.update(); l.sort(); log += String(format: "   names step: middle %.3f ms, worst %.3f ms of %d\n", l[100], l[199], l.count)
    case "namehover":   // namehover n: as if the pointer was on the nth screen of the first section inside a section, or off for none
      var n = c.page?.children.first { $0.p.type == "SECTION" && $0.p.visible != false }; while let k = n?.children.first(where: { $0.p.type == "SECTION" }) { n = k }
      let l = n?.children.filter { $0.p.type == "FRAME" } ?? [], i = Int(w[1]) ?? -1; c.hover(l.indices.contains(i) ? l[i] : nil)
    case "grips":       // the squares around the selection, and what a press in its middle and on its corner takes hold of
      guard let f = c.selectionFrame else { log += "   nothing selected\n"; break }; func say(_ p: CGPoint?) -> String { p.map { "\($0.x),\($0.y)" } ?? "the layer" }
      let r = c.screen(f); log += "   \(Int(r.width))x\(Int(r.height)) on screen: \(c.grips(r).count) squares, middle takes \(say(c.grip(at: CGPoint(x: f.midX, y: f.midY)))), corner takes \(say(c.grip(at: CGPoint(x: f.maxX, y: f.maxY))))\n"
    default: return nil }
    return 0.3
  }
}
