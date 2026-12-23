import Foundation
import CoreGraphics
import FigCodec

/// Seconds of work all threads have done so far. Steadier than the clock when the computer is busy with other things.
private func worked() -> Double { var u = rusage(); getrusage(RUSAGE_SELF, &u); return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6 }
private func peak() -> Int { var u = rusage(); getrusage(RUSAGE_SELF, &u); return u.ru_maxrss >> 20 }
/// The squares of a view, as the canvas asks for them.
private func keys(_ r: CGRect, _ level: Int) -> [CGRect] { let s = CanvasLevel.size(level); return (Int(floor(r.minY / s))...Int(floor(r.maxY / s))).flatMap { y in (Int(floor(r.minX / s))...Int(floor(r.maxX / s))).map { CGRect(x: CGFloat($0) * s, y: CGFloat(y) * s, width: s, height: s) } } }
private func open(_ e: Engine, _ n: Int) throws -> Node {
  let (page, ids) = try e.sync { e.scene.trim(); e.painter.trim(); return try e.scene.emptyPage(n) }; page.children = ids.compactMap { try? e.scene.layer($0) }; return page }

/// figtool file drawspeed from to [per level] : windows of squares through the app's queue, the rough and the sharp picture asked for together as the canvas does.
/// "new" has nothing kept, "next" is the view after scrolling half a window, "again" has everything kept, "edit" is after a change to the layer in the middle.
func drawSpeed(_ u: URL, _ a: Int, _ b: Int, _ each: Int) throws {
  let e = try Engine(u); var all: [String: [Double]] = [:], cpu: [String: Double] = [:], slow: [(Double, String)] = []
  for n in a...min(b, e.scene.pages.count - 1) {
    let page = try open(e, n)
    for zoom: CGFloat in [0.5, 0.12, 1, 0.25, 2, 0.05] { let v = CGSize(width: 1320 / zoom, height: 800 / zoom), level = CanvasLevel.level(zoom * 2)
      for spot in spreadOut(squares(page, CGFloat(level) / CanvasLevel.steps), each) {
        let r = CGRect(x: spot.midX - v.width / 2, y: spot.midY - v.height / 2, width: v.width, height: v.height)
        func go(_ name: String, _ r: CGRect) {
          let l = NSLock(), g = DispatchGroup(), t = Date(), w = worked(), rough = keys(r, level - CanvasLevel.rough), sharp = keys(r, level); var left = rough.count, first = 0.0
          for (i, k) in (rough + sharp).enumerated() { g.enter(); e.tile(page, k.insetBy(dx: -k.width / 512, dy: -k.width / 512), scale: 512 / k.width, rank: i < rough.count ? 0 : 1, live: { true }) { if case .draft = $0 { return }
            if i < rough.count { l.lock(); left -= 1; if left == 0 { first = Date().timeIntervalSince(t) }; l.unlock() }; g.leave() } }
          g.wait(); let s = Date().timeIntervalSince(t) * 1000, c = worked() - w
          all["\(name), rough", default: []].append(first * 1000); all["\(name), sharp", default: []].append(s); cpu[name, default: 0] += c
          all["\(name), sharp, zoom \(zoom)", default: []].append(s); slow.append((s, "\(name) page \(n) zoom \(zoom) at \(Int(r.midX)),\(Int(r.midY))")) }
        e.sync { e.painter.trim() }; go("new", r); go("next", r.offsetBy(dx: 0, dy: v.height / 2)); go("again", r)
        e.sync { var k = page, p = CGPoint(x: r.midX, y: r.midY)
          while let i = k.children.last(where: { $0.p.visible != false && ($0.p.transform ?? .identity).a != 0 && CGRect(origin: .zero, size: $0.p.size ?? .zero).contains(p.applying(($0.p.transform ?? .identity).inverted())) }) { p = p.applying((i.p.transform ?? .identity).inverted()); k = i }
          k.dirty() }
        go("edit", r) } } }
  for (k, v) in all.sorted(by: { $0.key < $1.key }) { print(k.padding(toLength: 26, withPad: " ", startingAt: 0), summary(v)) }
  print("work", cpu.sorted { $0.key < $1.key }.map { String(format: "%@ %.2f s", $0.key, $0.value) }.joined(separator: ", "), "| most memory \(peak()) MB, now \(footprint() >> 20) MB")
  for k in ["new", "next", "again", "edit"] { for s in slow.filter({ $0.1.hasPrefix(k + " ") }).sorted(by: { $0.0 > $1.0 }).prefix(4) { print(String(format: "  %.0f ms", s.0), s.1) } }
}

/// figtool file drawsum from to per-level out.txt : a checksum of the pixels of squares spread over the pages at every half zoom step, drawn by the queue. Compare the lists of two versions.
func drawSum(_ u: URL, _ a: Int, _ b: Int, _ each: Int, _ out: String) throws {
  let e = try Engine(u); var rows: [String] = []
  for n in a...min(b, e.scene.pages.count - 1) { let page = try open(e, n)
    for level in -12...6 { let list = autoreleasepool { spreadOut(squares(page, CGFloat(level) / CanvasLevel.steps), each) }, l = NSLock(), g = DispatchGroup(); var got = [Int: UInt64]()
      for (i, k) in list.enumerated() { g.enter(); e.tile(page, k.insetBy(dx: -k.width / 512, dy: -k.width / 512), scale: 512 / k.width, live: { true }) { o in if case .draft = o { return }
        if case .final(let im) = o { let h = bytes(im).withUnsafeBytes { p in var h: UInt64 = 14695981039346656037; for i in stride(from: 0, to: p.count - 7, by: 8) { h = (h ^ p.loadUnaligned(fromByteOffset: i, as: UInt64.self)) &* 1099511628211; h ^= h >> 31 }; return h }; l.lock(); got[i] = h; l.unlock() }; g.leave() } }
      g.wait(); for (i, k) in list.enumerated() { rows.append("\(n) \(level) \(k.minX) \(k.minY) \(got[i].map { String($0, radix: 16) } ?? "none")") } } }
  try rows.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8); print(rows.count, "squares")
}

/// figtool file plaincheck from to [per level] : squares with the insides of plain areas painted directly, against the same squares painted by Core Graphics alone.
func plainCheck(_ u: URL, _ a: Int, _ b: Int, _ each: Int) throws {
  let e = try Engine(u); var n = 0, bad = 0, quick = 0.0, slow = 0.0
  for p in a...min(b, e.scene.pages.count - 1) { let page = try open(e, p)
    for level in [-8, -5, -4, -2, -1, 0, 1, 2, 4, 6] { for r in autoreleasepool(invoking: { spreadOut(squares(page, CGFloat(level) / CanvasLevel.steps), each) }) { autoreleasepool {
      func shot(_ x: Bool) -> CGImage { Painter.exactPlains = x; defer { Painter.exactPlains = false }; let t = Date(); defer { if x { slow += Date().timeIntervalSince(t) } else { quick += Date().timeIntervalSince(t) } }
        return e.sync { e.painter.render(page, r.insetBy(dx: -r.width / 512, dy: -r.width / 512), scale: 512 / r.width)! } }
      let w = quick; _ = shot(false); quick = w; let x = shot(true), q = shot(false), d = differing(q, x, by: 0); n += 1
      if d.count > 0 { bad += 1; if bad < 30 { print("  page \(p) level \(level) at \(Int(r.minX)),\(Int(r.minY)): \(d.count) pixels, worst \(d.worst), first at \(d.at)") } } } } } }
  print(String(format: "%@ %d squares, %d differ, %.2f s against %.2f s", bad == 0 ? "PASS" : "FAIL", n, bad, quick, slow))
}
