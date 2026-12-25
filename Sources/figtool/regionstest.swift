import Foundation
import CoreGraphics
import ImageIO
import FigCodec
import simd

/// figtool folder regionstest : closed parts of a drawing with fills of their own; found, painted, taken away, drawn, exported, undone, written and opened again.
func regionsTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  typealias V = SIMD2<Float>; func net(_ p: [V], _ l: [(Int, Int)]) -> Network { var n = Network(); n.points = p.map { .init(at: $0) }; for (a, b) in l { n.connect(a, b) }; return n }
  func ring(_ r: CGRect) -> Network { let x = Float(r.minX), y = Float(r.minY), w = Float(r.width), h = Float(r.height); return net([V(x, y), V(x + w, y), V(x + w, y + h), V(x, y + h)], [(0, 1), (1, 2), (2, 3), (3, 0)]) }
  func sizes(_ n: Network) -> [Int] { n.regions().map { Int($0.size.rounded()) }.sorted() }
  func close(_ a: CGFloat, _ b: CGFloat, _ e: CGFloat = 0.5) -> Bool { abs(a - b) <= e }

  // Which parts there are
  check("one square", sizes(ring(CGRect(x: 0, y: 0, width: 100, height: 100))) == [10_000]); check("an open line has none", sizes(net([V(0, 0), V(50, 0), V(50, 50)], [(0, 1), (1, 2)])) == []); check("no lines, no parts", sizes(Network()) == [])
  /// A square with a line down its middle.
  let pair = net([V(0, 0), V(50, 0), V(100, 0), V(100, 100), V(50, 100), V(0, 100)], [(0, 1), (1, 2), (2, 3), (3, 4), (4, 5), (5, 0), (1, 4)]); check("two halves", sizes(pair) == [5000, 5000], "\(sizes(pair))")
  let cross = net([V(0, 0), V(50, 0), V(100, 0), V(100, 50), V(100, 100), V(50, 100), V(0, 100), V(0, 50), V(50, 50)], [(0, 1), (1, 2), (2, 3), (3, 4), (4, 5), (5, 6), (6, 7), (7, 0), (1, 8), (3, 8), (5, 8), (7, 8)]); check("four quarters", sizes(cross) == [2500, 2500, 2500, 2500], "\(sizes(cross))")
  do { var a = pair; a.points.append(.init(at: V(25, 50))); a.connect(0, 6); check("a line that leads nowhere divides nothing", sizes(a) == [5000, 5000], "\(sizes(a))"); a.points.append(.init(at: V(200, 200))); a.connect(3, 7); check("nor one outside", sizes(a) == [5000, 5000]) }
  do { var a = ring(CGRect(x: 0, y: 0, width: 100, height: 100)); a.add(ring(CGRect(x: 25, y: 25, width: 50, height: 50))); a.add(ring(CGRect(x: 40, y: 40, width: 20, height: 20))); check("a ring, a ring and a middle", sizes(a) == [400, 2100, 7500], "\(sizes(a))"); let r = a.regions().first { $0.size > 5000 }!; check("the outer one has a hole", r.loops.count == 2 && !r.contains(CGPoint(x: 50, y: 30)) && r.contains(CGPoint(x: 10, y: 50)), "\(r.loops)")
    a.add(ring(CGRect(x: 300, y: 0, width: 10, height: 10))); check("and one beside it", sizes(a) == [100, 400, 2100, 7500]) }
  do { // two squares that touch in one point, and two islands joined by a bridge inside a frame
    let eight = net([V(0, 0), V(50, 0), V(50, 50), V(0, 50), V(100, 50), V(100, 100), V(50, 100)], [(0, 1), (1, 2), (2, 3), (3, 0), (2, 4), (4, 5), (5, 6), (6, 2)]); check("touching in a point", sizes(eight) == [2500, 2500], "\(sizes(eight))")
    var isle = ring(CGRect(x: 0, y: 0, width: 200, height: 100)); isle.add(net([V(20, 20), V(40, 20), V(40, 40), V(20, 40), V(100, 40), V(120, 40), V(120, 60), V(100, 60)], [(0, 1), (1, 2), (2, 3), (3, 0), (2, 4), (4, 5), (5, 6), (6, 7), (7, 4)])); check("islands on a bridge", sizes(isle) == [400, 400, 19_200], "\(sizes(isle))") }
  do { var a = ring(CGRect(x: 0, y: 0, width: 100, height: 100)); a.bend([0, 1, 2, 3], true); let round = sizes(a); check("a round one", round.count == 1 && round[0] > 10_000, "\(round)")
    var lens = net([V(0, 50), V(100, 50)], [(0, 1), (0, 1), (0, 1)]); lens.pieces[0].out = V(20, -60); lens.pieces[0].into = V(-20, -60); lens.pieces[2].out = V(20, 60); lens.pieces[2].into = V(-20, 60); let l = sizes(lens); check("three lines between two points make two parts", l.count == 2 && l[0] == l[1] && l[0] > 2000, "\(l)") }
  do { let many = Network(around: CGSize(width: 900, height: 900), count: 200, inner: 0.9); let t = Date(), r = many.regions(); check("a star with 400 points", r.count == 1 && many.points.count == 400, "\(r.count)"); print("  400 points in", Int(Date().timeIntervalSince(t) * 1000), "ms") }

  // In a file
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("regions.fig"), v = dir.appendingPathComponent("regions-out.fig"); defer { for x in [u, v] { try? fm.removeItem(at: x) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, page = try s.page(0); defer { g.stop() }; s.shown = page; var steps: [Step] = []
  func state() -> String { func go(_ n: Node) -> String { "\(n.p.type ?? "") \(n.p.name ?? "") \(n.pageFrame) \((try? s.shape(n.index)).flatMap { $0 }.map { "\($0.net)" } ?? "") \((n.p.styleTable ?? [:]).sorted { $0.key < $1.key }.map { "\($0.key) \($0.value.map(\.color))" }) \((n.p.fillGeo ?? []).map(\.style))\n" + n.children.map(go).joined() }; return page.children.map(go).joined() }
  /// What shows at places on the page, as red, green, blue, or "-" for the page itself.
  func seen(_ e: Engine, _ top: Node, _ l: [CGPoint]) -> [String] {
    let b = l.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }.insetBy(dx: -20, dy: -20).integral, done = DispatchSemaphore(value: 0); nonisolated(unsafe) var out: CGImage?
    e.tile(top, b, scale: 1, live: { true }) { t in if case .final(let i) = t { out = i; done.signal() } }; _ = done.wait(timeout: .now() + 20); guard let i = out else { return [] }
    return colors(i, l.map { CGPoint(x: ($0.x - b.minX) / b.width, y: ($0.y - b.minY) / b.height) }) }
  func colors(_ i: CGImage, _ l: [CGPoint]) -> [String] { let w = i.width, h = i.height; var d = [UInt8](repeating: 0, count: w * h * 4)
    d.withUnsafeMutableBytes { b in CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h)) }
    return l.map { p in let k = (min(max(Int(p.y * CGFloat(h)), 0), h - 1) * w + min(max(Int(p.x * CGFloat(w)), 0), w - 1)) * 4; func on(_ j: Int) -> Bool { d[k + j] > 128 }; if d[k + 3] < 100 { return "-" }; if d[k] == d[k + 1], d[k] == d[k + 2] { return d[k] > 235 ? "-" : d[k] < 20 ? "black" : "gray" }
      return [(on(0), "red"), (on(1), "green"), (on(2), "blue")].filter(\.0).map(\.1).joined(separator: "+") } }
  let red = try s.looseFill(color: [1, 0, 0]), green = try s.looseFill(color: [0, 1, 0]), blue = try s.looseFill(color: [0, 0, 1])
  func make(_ n: Network, _ home: Node, _ name: String, _ t: CGAffineTransform) throws -> Node { var q = Shape(); q.net = n; let k = try s.create(Settled(q), in: home, filled: true); try s.edit(k, .rename(name)); try s.edit(k, .transform(t)); return k }
  func paint(_ n: Node, _ p: CGPoint, _ f: LooseFill?) throws -> (Step, Node)? { let r = try s.fill(n, at: p, f); if let r { steps.append(r.0) }; return r }
  let quarters = [CGPoint(x: 25, y: 25), CGPoint(x: 75, y: 25), CGPoint(x: 75, y: 75), CGPoint(x: 25, y: 75)]

  // Four quarters of one square, turned, inside a turned frame
  var f: Node!, n: Node!; steps.append(try s.recorded { f = try s.create("FRAME", name: "Turned", in: page, frame: CGRect(x: 100, y: 100, width: 300, height: 300)); try s.edit(f, .transform(CGAffineTransform(a: cos(0.4), b: sin(0.4), c: -sin(0.4), d: cos(0.4), tx: 200, ty: 100)))
    n = try make(cross, f, "Quarters", CGAffineTransform(a: cos(0.3), b: sin(0.3), c: -sin(0.3), d: cos(0.3), tx: 120, ty: 40)) })
  func look(_ e: Engine, _ top: Node, _ n: Node) -> [String] { seen(e, top, quarters.map { $0.applying(n.toPage) }) }
  check("all in the layer's own fill", Set(look(g, page, n)).count == 1, "\(look(g, page, n))"); let own = look(g, page, n)[0]
  do { let was = state(); let r = try paint(n, quarters[1], red); check("one turns red", r != nil && look(g, page, n) == [own, "red", own, own], "\(look(g, page, n))"); _ = try paint(n, quarters[2], green); _ = try paint(n, quarters[3], blue); check("each its own", look(g, page, n) == [own, "red", "green", "blue"], "\(look(g, page, n))")
    let q = try s.points(of: n), all = q.net.regions(q.look); check("still four regions, three with a style", q.net.areas.count == 4 && Set(q.net.areas.map(\.style)).count == 4 && all.count == 4, "\(q.net.areas)"); check("the outlines say which", Set((n.p.fillGeo ?? []).map(\.style)) == Set(q.net.areas.map(\.style)) && n.p.fillGeo?.count == 4)
    check("a region knows its fill", s.wears(q, all.first { $0.contains(quarters[1]) }!, red, on: n) && !s.wears(q, all.first { $0.contains(quarters[1]) }!, green, on: n)); let again = try paint(n, quarters[1], red); check("the same again changes nothing", again == nil)
    let k = steps.suffix(3); for st in k.reversed() { _ = s.revert(st, g.archive) }; check("undone one by one", state() == was && look(g, page, n) == [own, own, own, own]); steps.removeLast(3); for (p, c) in [(1, red), (2, green), (3, blue)] { _ = try paint(n, quarters[p], c) } }
  // Taken away, and back
  do { _ = try paint(n, quarters[2], nil); check("one without a fill", look(g, page, n) == [own, "red", "-", "blue"], "\(look(g, page, n))"); let was = state(), none = try paint(n, quarters[2], nil); check("nothing more to take away", none == nil && state() == was)
    for i in [0, 1, 3] { _ = try paint(n, quarters[i], nil) }; check("the last one too", look(g, page, n) == ["-", "-", "-", "-"], "\(look(g, page, n))"); let q = try s.points(of: n); check("and it says so in the file", !q.net.areas.isEmpty && (n.p.styleTable ?? [:]).values.contains { !$0.contains(where: \.visible) })
    _ = try paint(n, quarters[2], green); check("painted again", look(g, page, n) == ["-", "-", "green", "-"], "\(look(g, page, n))"); let z = try s.points(of: n); check("nothing hidden is left", z.net.areas.count == 1 && n.p.styleTable?.count == 1, "\(z.net.areas) \(n.p.styleTable ?? [:])"); for (p, c) in [(0, red), (1, blue), (3, red)] { _ = try paint(n, quarters[p], c) }; check("two share a style", n.p.styleTable?.count == 3 && look(g, page, n) == ["red", "blue", "green", "red"], "\(n.p.styleTable?.count ?? 0)") }
  // Points moved, simpler, cut: the fills stay with their regions
  do { var q = try s.points(of: n); let i = q.net.points.firstIndex { simd_length($0.at - V(50, 50)) < 1 }!; q.net.points[i].at = V(60, 60); let (st, _) = try s.setPoints(n, Settled(q)); steps.append(st); check("moving a point keeps the fills", look(g, page, n) == ["red", "blue", "green", "red"], "\(look(g, page, n))") }
  // A gradient, see-through, and what can't be
  do { var h = try s.change(red, .kind(0, 1)); check("a gradient", h.paint.isGradient && h.paint.stops.count == 2); h = try s.change(h, .stops(0, [([0, 0, 1, 1], 0), ([0, 0, 1, 1], 1)])); _ = try paint(n, quarters[0], h); check("painted with it", look(g, page, n)[0] == "blue", "\(look(g, page, n))"); check("back to plain", try s.change(h, .kind(0, 0)).paint.type == 0)
    var no = false; do { _ = try s.change(red, .pattern(0, .kind(1))) } catch { no = true }; check("no pattern", no); check("see-through", close(try s.change(red, .opacity(0, 0.5)).paint.opacity, 0.5, 0.01)); let was = n.p.styleTable?.count ?? 0; _ = try paint(n, quarters[0], red); check("back to red, with nothing left over", n.p.styleTable?.count == was - 1 || n.p.styleTable?.count == was, "\(n.p.styleTable?.count ?? 0) \(was)") }
  // A donut: the hole gets a fill, the ring keeps its own; a star becomes a vector; a layer without a fill
  var donut: Node!, bare: Node!
  do { var a = ring(CGRect(x: 0, y: 0, width: 100, height: 100)); a.add(ring(CGRect(x: 30, y: 30, width: 40, height: 40))); steps.append(try s.recorded { donut = try make(a, page, "Donut", CGAffineTransform(translationX: 700, y: 0)) }); let at = [CGPoint(x: 750, y: 50), CGPoint(x: 710, y: 50)]
    let first = seen(g, page, at); _ = try paint(donut, CGPoint(x: 50, y: 50), blue); let then = seen(g, page, at); check("the hole is blue, the ring as before", then == ["blue", first[1]], "\(first) \(then)"); _ = try paint(donut, CGPoint(x: 10, y: 50), red); check("the ring is red, the hole stays", seen(g, page, at) == ["blue", "red"], "\(seen(g, page, at))")
    steps.append(try s.recorded { bare = try make(pair, page, "Bare", CGAffineTransform(translationX: 900, y: 0)); while !(bare.p.fills ?? []).isEmpty { try s.edit(bare, .paint(.fills, .remove(0))) } }); let half = [CGPoint(x: 925, y: 50), CGPoint(x: 975, y: 50)]; check("nothing to see", seen(g, page, half) == ["-", "-"]); _ = try paint(bare, CGPoint(x: 25, y: 50), green); check("one half of a layer without a fill", seen(g, page, half) == ["green", "-"], "\(seen(g, page, half))") }
  do { var st: Node!; steps.append(try s.recorded { st = try s.create(true, in: page, frame: CGRect(x: 1100, y: 0, width: 100, height: 100)) }); let r = try paint(st, CGPoint(x: 50, y: 50), red); check("a star becomes a vector", r?.1.p.type == "VECTOR" && seen(g, page, [CGPoint(x: 1150, y: 50)]) == ["red"]) }
  let miss = try paint(donut, CGPoint(x: 500, y: 500), red); check("beside every region", miss == nil)

  // Selection colors
  do { let c = s.colours(in: [n], { true })!; let find = { (r: CGFloat, g: CGFloat, b: CGFloat) in c.colours.first { $0.rgb == [r, g, b] } }; check("the colors of regions are listed", find(1, 0, 0) != nil && find(0, 1, 0) != nil && find(0, 0, 1) != nil, "\(c.colours.map(\.rgb))"); let was = state(), r = try s.recolour(find(1, 0, 0)!, to: [0, 0, 1]); steps.append(r.step); check("red becomes blue", look(g, page, n) == ["blue", "blue", "green", "blue"], "\(look(g, page, n))"); let back = s.revert(r.step, g.archive); check("undone", state() == was); steps[steps.count - 1] = s.revert(back, g.archive); steps[steps.count - 1] = r.step }
  // Export
  for format in [ExportSpec.Format.svg, .pdf, .png] { let d = try Painter(s, g.archive).export(n, ExportSpec(format)).data
    if format == .svg { let t = String(decoding: d, as: UTF8.self).lowercased(); check("each color in the SVG", t.contains("#0000ff") && t.contains("#00ff00"), String(t.prefix(500))) }
    if format == .png, let i = CGImageSourceCreateWithData(d as CFData, nil).flatMap({ CGImageSourceCreateImageAtIndex($0, 0, nil) }) { let r = n.pageFrame, l = colors(i, quarters.map { let q = $0.applying(n.toPage); return CGPoint(x: (q.x - r.minX) / r.width, y: (q.y - r.minY) / r.height) }); check("and in the PNG", l == look(g, page, n), "\(l)") } }

  // Written and opened again
  let now = state(), shows = look(g, page, n); try s.export(from: g.archive, to: v); let e = try Engine(v), p2 = try e.scene.page(0); defer { e.stop() }; e.scene.shown = p2; let m = p2.children[0].children[0]
  check("opened again it looks the same", look(e, p2, m) == shows, "\(look(e, p2, m)) \(shows)"); check("the hole too", seen(e, p2, [CGPoint(x: 750, y: 50), CGPoint(x: 710, y: 50), CGPoint(x: 925, y: 50), CGPoint(x: 975, y: 50)]) == ["blue", "red", "green", "-"])
  try NetworkCheck.survey(e.scene, e.archive, quiet: true) { check("outline fits the points", $0 < 0.02, "\($0) \($1)") }
  for st in steps.reversed() { _ = s.revert(st, g.archive) }; check("all undone", page.children.isEmpty && !s.doc.hasChanges, "\(page.children.count) layers left"); _ = now
  print(ok, "passed,", bad, "failed"); return bad == 0
}
