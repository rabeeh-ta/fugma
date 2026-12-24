import AppKit
import FigCodec

/// Test commands for how viewing feels. They need no display: a timer moves the canvas 60 times a second.
///   visit <page>             changes the page, and says when the design shows everywhere, when it is sharp, and when all of it has been read and drawn
///   whereabouts              where the canvas is
///   pan <dx> <dy> <frames>   scrolls by so many points per frame. zoomby <factor> <frames> zooms about the middle
///   leap <x> <y> <zoom>      goes to a place at once, and times it like a visit
///   places on|off            whether pages remember where they were left
extension Driver {
  /// Follows the picture until it is finished.
  private func watch(_ name: String, _ t: CFTimeInterval, _ act: Double) {
    let c = editor.canvas; held = true; var whole: Double?, sharp: Double?
    func look() {
      let ms = (CACurrentMediaTime() - t) * 1000, k = c.coverage, there = !c.blank || editor.complete && c.page?.children.isEmpty == true
      if there, whole == nil, k.any > 0.999 { whole = ms }; if there, sharp == nil, k.sharp > 0.999 { sharp = ms }
      if there && editor.complete && c.idle && k.sharp > 0.999 || ms > 20000 {
        log += String(format: "   %@: main thread %.1f ms, showing everywhere %.0f ms, sharp %.0f ms, finished %.0f ms, memory %d MB\n", name, act, whole ?? -1, sharp ?? -1, ms, Self.memory); held = false; return }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.003) { look() } }
    look()
  }
  /// Seconds to wait afterwards, or nil when it is not one of these.
  func viewing(_ w: [String], _ line: String) -> Double? {
    let c = editor.canvas
    switch w[0] {
    case "visit": guard w.count > 1, let i = Int(w[1]) else { return nil }
      let t = CACurrentMediaTime(); editor.browser.goPage(i); watch(line, t, (CACurrentMediaTime() - t) * 1000)
    case "leap": guard w.count > 3, let x = Double(w[1]), let y = Double(w[2]), let z = Double(w[3]) else { return nil }
      let t = CACurrentMediaTime(); c.zoom = z; c.origin = CGPoint(x: x - c.bounds.width / 2 / z, y: y - c.bounds.height / 2 / z); c.arrange(); watch(line, t, (CACurrentMediaTime() - t) * 1000)
    case "whereabouts": log += String(format: "   place: page %d at %.1f,%.1f zoom %.4f\n", editor.pageIndex, c.origin.x, c.origin.y, c.zoom)
    case "places": Places.on = w.last != "off"
    case "pan", "zoomby": guard w.count > 2, let a = Double(w[1]), let n = Int(w.last!), n > 0 else { return nil }
      held = true; let dy = w.count > 3 ? Double(w[2]) ?? 0 : 0, zooms = w[0] == "zoomby", frame = 1.0 / 60
      var left = n, seen: [(any: Double, sharp: Double)] = [], cost: [Double] = [], gaps: [Double] = [], last = CACurrentMediaTime()
      let timer = DispatchSource.makeTimerSource(flags: .strict, queue: .main); timer.schedule(deadline: .now() + frame, repeating: frame, leeway: .nanoseconds(0))
      timer.setEventHandler { [self] in
        let t = CACurrentMediaTime(); gaps.append((t - last) * 1000); last = t
        guard left > 0 else {
          timer.cancel(); let s = cost.sorted(), g = gaps.dropFirst().sorted(), any = seen.map(\.any), sharp = seen.map(\.sharp), m = Double(n)
          log += String(format: "   %@: main thread middle %.2f, worst %.2f ms, frames over 16 ms %d, longest wait between frames %.1f ms | frames with grey %d of %d, least showing %.0f%% | sharp on average %.0f%%, least %.0f%% | memory %d MB\n", line, s[n / 2], s[n - 1], s.filter { $0 > 16 }.count, g.last ?? 0, any.filter { $0 < 0.999 }.count, n, (any.min() ?? 1) * 100, sharp.reduce(0, +) / m * 100, (sharp.min() ?? 1) * 100, Self.memory)
          watch("   after it", last, 0); return }
        left -= 1; seen.append(c.coverage); let from = CACurrentMediaTime()
        if zooms { c.setZoom(c.zoom * a, at: CGPoint(x: c.bounds.midX, y: c.bounds.midY)) } else { c.origin.x += a / c.zoom; c.origin.y += dy / c.zoom; c.arrange() }
        CATransaction.flush(); cost.append((CACurrentMediaTime() - from) * 1000) }
      timer.resume()
    default: return nil }
    return 0.02
  }
}
