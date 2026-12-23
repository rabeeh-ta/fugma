import Foundation
import CoreGraphics
import ImageIO
import FigCodec

/// figtool file tilecost page level [seconds] : draws the squares of a page one by one the way the canvas asks for them, and reports what each costs.
/// `level` is the canvas's zoom level: a square is 512 pixels wide and covers 512 / 2^level of the page.
func tileCost(_ u: URL, _ n: Int, _ level: Int, _ limit: Double) throws {
  let e = try Engine(u), (page, ids) = try e.sync { try e.scene.emptyPage(n) }
  let t0 = Date(); page.children = ids.compactMap { try? e.scene.layer($0) }
  print(String(format: "layers ready: %.0f ms, top layers %d", Date().timeIntervalSince(t0) * 1000, ids.count))
  let s = 512 / pow(2, CGFloat(level)), boxes = page.children.filter { $0.p.visible != false }.map { $0.extent.applying($0.p.transform ?? .identity) }
  let all = boxes.reduce(CGRect.null) { $0.union($1) }
  var keys: [CGRect] = []
  for y in Int(floor(all.minY / s))...Int(floor(all.maxY / s)) { for x in Int(floor(all.minX / s))...Int(floor(all.maxX / s)) {
    let r = CGRect(x: CGFloat(x) * s, y: CGFloat(y) * s, width: s, height: s); if boxes.contains(where: r.intersects) { keys.append(r) } } }
  // Spread over the page, so a short run still says something about all of it.
  let step = max(1, keys.count / 240), pick = stride(from: 0, to: keys.count, by: step).map { keys[$0] }
  var cost: [(first: Double, again: Double, r: CGRect)] = []; let start = Date()
  func time(_ r: CGRect) -> Double { let t = Date(); _ = e.sync { e.painter.render(page, r.insetBy(dx: -r.width / 512, dy: -r.width / 512), scale: 512 / r.width) }; return Date().timeIntervalSince(t) * 1000 }
  for r in pick { if Date().timeIntervalSince(start) > limit { break }; let a = time(r); cost.append((a, time(r), r)) }
  for (name, v) in [("first time", cost.map(\.first)), ("again", cost.map(\.again))] { let q = v.sorted(); guard !q.isEmpty else { return }
    print(String(format: "%@: %d of %d squares, median %.1f ms, 90%% %.1f, 99%% %.1f, worst %.1f, mean %.1f", name, q.count, keys.count, q[q.count / 2], q[q.count * 9 / 10], q[q.count * 99 / 100], q.last!, q.reduce(0, +) / Double(q.count))) }
  for c in cost.sorted(by: { $0.again > $1.again }).prefix(8) {
    let names = page.children.filter { $0.p.visible != false && $0.extent.applying($0.p.transform ?? .identity).intersects(c.r) }.map { $0.p.name ?? "?" }
    print(String(format: "  %.0f / %.0f ms at %.0f,%.0f", c.first, c.again, c.r.minX, c.r.minY), names.prefix(4)) }
}

/// figtool file viewtest page "text" zoom : jumps to the screen holding `text`, as after a long scroll, and times how the window fills, through the app's own queue.
func viewTest(_ u: URL, _ n: Int, _ text: String, _ zoom: CGFloat) throws {
  let e = try Engine(u), (page, ids) = try e.sync { try e.scene.emptyPage(n) }
  var spots: [Node] = []
  let t0 = Date(); page.children = ids.compactMap { try? e.scene.layer($0) }
  func look(_ n: Node) { if spots.count > 0 { return }; if n.p.text?.contains(text) == true { spots.append(n) }; if n.p.visible != false { n.children.forEach(look) } }
  e.sync { page.children.forEach(look) }
  guard let spot = spots.first else { print("text not found"); return }
  let c = e.sync { spot.pageFrame }; print(String(format: "found after %.0f ms at %.0f,%.0f", Date().timeIntervalSince(t0) * 1000, c.midX, c.midY))
  e.sync { e.painter.trim() }
  do { var up: Node? = spot; while let n = up { let fx = (n.p.effects ?? []).filter(\.visible); if !fx.isEmpty { print("  effects on", n.p.type ?? "", n.p.size ?? .zero, fx.map { String(format: "type %d radius %.0f offset %.0f spread %.0f alpha %.3f", $0.type, $0.radius, $0.offset.y, $0.spread, $0.color[3]) }) }; up = n.parent } }
  let v = CGSize(width: 1320 / zoom, height: 800 / zoom), s = 512 / pow(2, ceil(log2(zoom * 2) - 0.01))
  for (round, off) in [("first look", CGPoint.zero), ("one screen up", CGPoint(x: 0, y: -v.height)), ("one screen right", CGPoint(x: v.width, y: 0)), ("back again", .zero)] {
    let r = CGRect(x: c.midX - v.width / 2 + off.x, y: c.midY - v.height / 2 + off.y, width: v.width, height: v.height)
    var keys: [CGRect] = []; for y in Int(floor(r.minY / s))...Int(floor(r.maxY / s)) { for x in Int(floor(r.minX / s))...Int(floor(r.maxX / s)) { keys.append(CGRect(x: CGFloat(x) * s, y: CGFloat(y) * s, width: s, height: s)) } }
    let start = Date(), g = DispatchGroup(), lock = NSLock(); var first: [Double] = [], last: [Double] = []
    for k in keys { g.enter(); var seen = false
      e.tile(page, k.insetBy(dx: -k.width / 512, dy: -k.width / 512), scale: 512 / k.width, live: { true }) { out in
        let t = Date().timeIntervalSince(start) * 1000; lock.lock(); defer { lock.unlock() }
        if !seen { seen = true; first.append(t) }
        if case .draft = out { return }; last.append(t); g.leave() } }
    g.wait(); first.sort(); last.sort()
    print(String(format: "%@: %d squares, something in all of them after %.0f ms, half finished %.0f ms, all finished %.0f ms, memory %d MB", round, keys.count, first.last!, last[last.count / 2], last.last!, footprint() >> 20))
  }
  for round in ["rough picture, first look", "rough picture again"] {   // what the canvas asks for before the sharp squares
    if round.hasSuffix("look") { e.sync { e.painter.trim() } }
    let q = s * 4, r = CGRect(x: c.midX - v.width / 2, y: c.midY - v.height / 2, width: v.width, height: v.height), start = Date(), g = DispatchGroup(), lock = NSLock(); var n = 0, seen = Set<Int>(), all = 0.0
    for y in Int(floor(r.minY / q))...Int(floor(r.maxY / q)) { for x in Int(floor(r.minX / q))...Int(floor(r.maxX / q)) { g.enter(); let id = n; n += 1
      e.tile(page, CGRect(x: CGFloat(x) * q, y: CGFloat(y) * q, width: q, height: q), scale: 512 / q, live: { true }) { out in
        lock.lock(); if seen.insert(id).inserted, seen.count == n { all = Date().timeIntervalSince(start) * 1000 }; lock.unlock(); if case .draft = out { return }; g.leave() } } }
    g.wait(); print(String(format: "%@: %d squares, showing after %.0f ms, finished %.0f ms", round, n, all, Date().timeIntervalSince(start) * 1000))
  }
  var cost: [(Double, CGRect)] = []; let r = CGRect(x: c.midX - v.width / 2, y: c.midY - v.height / 2, width: v.width, height: v.height)
  for y in Int(floor(r.minY / s))...Int(floor(r.maxY / s)) { for x in Int(floor(r.minX / s))...Int(floor(r.maxX / s)) { let k = CGRect(x: CGFloat(x) * s, y: CGFloat(y) * s, width: s, height: s), t = Date()
    _ = e.sync { e.painter.render(page, k, scale: 512 / s) }; cost.append((Date().timeIntervalSince(t) * 1000, k)) } }
  cost.sort { $0.0 > $1.0 }; print("each square again, slowest first:", cost.prefix(12).map { String(format: "%.0f", $0.0) }.joined(separator: " "), "ms, median", String(format: "%.1f", cost[cost.count / 2].0))
  if let out = ProcessInfo.processInfo.environment["FIG_SAVE"] {   // the same view drawn the quick way and the exact way, compared pixel by pixel
    func shot(_ exact: Bool) -> CGImage? { Painter.exactShadows = exact; e.sync { e.painter.trim() }; return e.sync { e.painter.render(page, r, scale: zoom * 2) } }
    guard let a = shot(false), let b = shot(true), let x = a.dataProvider?.data as Data?, let y = b.dataProvider?.data as Data?, x.count == y.count else { return }
    var h = [Int](repeating: 0, count: 256); x.withUnsafeBytes { p in y.withUnsafeBytes { q in for i in 0..<p.count { h[abs(Int(p[i]) - Int(q[i]))] += 1 } } }
    print("quick against exact: same \(100 * h[0] / x.count)%, more than 2 levels off \(100 * Double(h[3...].reduce(0, +)) / Double(x.count))%, worst \(h.lastIndex { $0 > 0 } ?? 0) of 255")
    for (im, n) in [(a, "quick"), (b, "exact")] { if let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out + "_" + n + ".png") as CFURL, "public.png" as CFString, 1, nil) { CGImageDestinationAddImage(d, im, nil); CGImageDestinationFinalize(d) } }
    Painter.exactShadows = false
  }
  if ProcessInfo.processInfo.environment["FIG_SPIN"] != nil { let t = Date(); while Date().timeIntervalSince(t) < 12 { for (_, k) in cost { _ = e.sync { e.painter.render(page, k, scale: 512 / s) } } } }
}

/// figtool file shadowcheck page [size] : draws screens with wide shadows the quick way and the exact way and compares them.
func shadowCheck(_ u: URL, _ n: Int, _ most: Int) throws {
  let e = try Engine(u), (page, ids) = try e.sync { try e.scene.emptyPage(n) }; page.children = ids.compactMap { try? e.scene.layer($0) }
  var found: [String: Node] = [:], seen = 0
  func look(_ n: Node, _ d: Int) { seen += 1; guard seen < 60000, d < 14, n.p.visible != false else { return }
    for x in n.p.effects ?? [] where x.visible && x.type < 2 && x.radius > 8 { let k = "\(x.type) \(n.p.type ?? "") r\(Int(x.radius)) s\(Int(x.spread)) \(n.hasChildren) \((n.p.fills ?? []).filter(\.visible).isEmpty)"; if found[k] == nil { found[k] = n } }
    n.children.forEach { look($0, d + 1) } }
  e.sync { page.children.forEach { look($0, 0) } }
  var worst = 0, bad = 0, done = 0
  for (k, n) in found.sorted(by: { $0.key < $1.key }).prefix(most) {
    let box = e.sync { n.extent.applying(n.toPage) }, side = max(box.width, box.height), z = min(2, 1400 / max(side, 1)); guard side > 1, side.isFinite else { continue }
    func shot(_ x: Bool) -> Data? { Painter.exactShadows = x; defer { Painter.exactShadows = false }; return e.sync { e.painter.trim(); return e.painter.render(page, box, scale: z)?.dataProvider?.data as Data? } }
    guard let a = shot(false), let b = shot(true), a.count == b.count else { continue }; done += 1
    var h = [Int](repeating: 0, count: 256); a.withUnsafeBytes { p in b.withUnsafeBytes { q in for i in 0..<p.count { h[abs(Int(p[i]) - Int(q[i]))] += 1 } } }
    let top = h.lastIndex { $0 > 0 } ?? 0, share = 100 * Double(h[4...].reduce(0, +)) / Double(a.count); worst = max(worst, top)
    if share > 0.05 || top > 24 { bad += 1; print("  look at: \(k) #\(n.index) \(n.p.name ?? "") zoom \(z): worst \(top), \(share)% over 3") }
  }
  print("page \(n): \(done) kinds of wide shadow compared, \(bad) differ visibly, worst single difference \(worst) of 255")
}
