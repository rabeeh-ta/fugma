import Foundation
import CoreGraphics
import FigCodec

/// figtool file whydiffer page level x y [folder] : one square drawn by one thread, by the app's queue, and by each of them again.
func whyDiffer(_ u: URL, _ p: Int, _ level: Int, _ x: CGFloat, _ y: CGFloat, _ dir: String?) throws {
  func open(_ e: Engine) throws -> Node { let (page, ids) = try e.sync { try e.scene.emptyPage(p) }; page.children = ids.compactMap { try? e.scene.layer($0) }; return page }
  let a = try Engine(u), b = try Engine(u), one = try open(a), two = try open(b), s = 512 / pow(2, CGFloat(level)), r = CGRect(x: x, y: y, width: s, height: s)
  func queue() -> CGImage { let g = DispatchSemaphore(value: 0); var out: CGImage!; a.tile(one, r, scale: 512 / s, live: { true }) { if case .final(let im) = $0 { out = im; g.signal() } }; g.wait(); return out }
  func plain() -> CGImage { b.sync { b.painter.render(two, r, scale: 512 / s)! } }
  let l = [("queue", queue()), ("queue again", queue()), ("plain", plain()), ("plain again", plain())]
  for (n, im) in l { let d = differing(im, l[1].1, by: 0); print(n, "against the second:", d.count, "worst", d.worst, "at", r.minX + d.at.x * s / 512, r.minY + d.at.y * s / 512); if let dir { save(im, "\(dir)/\(n).png") } }
  a.sync { a.painter.trim() }; let f = differing(queue(), l[1].1, by: 0); print("queue after forgetting:", f.count, f.worst)
}

/// figtool file spin page seconds level x y [level x y ...] : draws the same squares again and again, to look at with a profiler, and says how long each takes and what is in it.
func spin(_ u: URL, _ p: Int, _ seconds: Double, _ v: [Double]) throws {
  Painter.exactTints = ProcessInfo.processInfo.environment["EXACT_TINTS"] != nil
  let e = try Engine(u), (page, ids) = try e.sync { try e.scene.emptyPage(p) }; page.children = ids.compactMap { try? e.scene.layer($0) }
  for i in stride(from: 0, to: v.count - 2, by: 3) { let s = 512 / pow(2, v[i]), r = CGRect(x: v[i + 1], y: v[i + 2], width: s, height: s); var n = 0, best = Double.infinity
    _ = e.sync { e.painter.render(page, r, scale: 512 / s) }; e.painter.drawn = 0; e.painter.costs = [:]; let t0 = Date()
    while Date().timeIntervalSince(t0) < seconds { let t = Date(); autoreleasepool { _ = e.sync { e.painter.render(page, r, scale: 512 / s) } }; best = min(best, Date().timeIntervalSince(t) * 1000); n += 1; e.painter.measuring = n == 2 }
    print(String(format: "level %.0f at %.0f,%.0f: best %.1f ms, %d layers", v[i], v[i + 1], v[i + 2], best, e.painter.drawn / max(n, 1)), e.painter.costs.sorted { $0.value > $1.value }.prefix(9).map { "\($0.key) \(String(format: "%.1f", $0.value * 1000))" }.joined(separator: ", "))
  }
}

/// figtool file edgesat page x y [near] : layers with an edge at a point, without their names.
func edgesAt(_ u: URL, _ p: Int, _ x: CGFloat, _ y: CGFloat, _ near: CGFloat) throws {
  let e = try Engine(u), (page, ids) = try e.sync { try e.scene.emptyPage(p) }; page.children = ids.compactMap { try? e.scene.layer($0) }
  func look(_ n: Node, _ depth: Int) { let f = n.pageFrame, q = n.p
    if n !== page { if !f.insetBy(dx: -near, dy: -near).contains(CGPoint(x: x, y: y)) || q.visible == false { return }
      let edge = min(abs(f.minX - x), abs(f.maxX - x), abs(f.minY - y), abs(f.maxY - y)) <= near
      print(String(repeating: " ", count: depth), edge ? "*" : " ", q.type ?? "?", f, "opacity", q.opacity ?? 1, "blend", q.blend ?? 0, "clips", n.clips, "mask", q.mask ?? false, "fills", (q.fills ?? []).filter(\.visible).map { "\($0.type):\($0.opacity * ($0.color.last ?? 1))" }, "strokes", (q.strokes ?? []).filter(\.visible).count, "effects", (q.effects ?? []).filter(\.visible).map { "\($0.type):\($0.radius)" }, "radii", q.radii ?? [], "outlines", q.fillGeo?.count ?? -1) }
    for k in n.children { look(k, depth + 1) } }
  e.sync { look(page, 0) }
}
