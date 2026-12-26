import Foundation
import CoreGraphics
import FigCodec
import simd

/// figtool folder widthtest : lines whose width changes along the way: places on them, width points added, moved, widened and taken away, pen pressure, undo, written and opened again.
func widthTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  typealias V = SIMD2<Float>; func net(_ p: [V], _ l: [(Int, Int)]) -> Network { var n = Network(); n.points = p.map { .init(at: $0) }; for (a, b) in l { n.connect(a, b) }; return n }
  func near(_ a: CGFloat, _ b: CGFloat, _ e: CGFloat = 0.01) -> Bool { abs(a - b) <= e }; func shape(_ n: Network, _ w: CGFloat = 10) -> Shape { var s = Shape(); s.net = n; s.look.weight = w; return s }
  func stop(_ a: CGFloat, _ h: CGFloat, _ d: CGFloat? = nil) -> Rough.Stop { .init(at: a, up: h, down: d ?? h) }

  // Places along a line of two pieces, the second three times as long
  let line = net([V(0, 0), V(100, 0), V(400, 0)], [(0, 1), (1, 2)]), way = WidthWay(shape(line)); check("points along it", way.knots.count == 3 && near(way.knots[1], 0.25), "\(way.knots)")
  if let s = way.nearest(CGPoint(x: 200, y: 7)) { check("the nearest place", near(s.at, 0.5) && near(s.point.x, 200, 0.1) && near(s.away, 7, 0.01) && near(abs(s.normal.y), 1)) } else { check("the nearest place", false) }
  check("snaps", Set(way.snaps([0.25, 0.75]).map { Int(($0 * 1000).rounded()) }) == [0, 250, 1000, 125, 625, 500], "\(way.snaps([0.25, 0.75]))"); let p = way.spot(0, 0.75).point; check("and back", near(p.x, 300, 0.1) && near(p.y, 0))
  do { var c = net([V(0, 0), V(100, 0)], [(0, 1)]); c.pieces[0].out = V(0, -80); c.pieces[0].into = V(0, -80); let w = WidthWay(shape(c)); if let s = w.nearest(CGPoint(x: 50, y: -90)) { check("the top of a curve", near(s.at, 0.5) && near(s.point.y, -60, 0.2), "\(s)") } }
  var turn = line; turn.transform(CGAffineTransform(rotationAngle: 1)); check("a turned line has the same places", WidthWay(shape(turn)).knots.elementsEqual(way.knots) { near($0, $1, 0.001) })

  // Width points of a shape
  var s = shape(line); check("one width at first", s.widths.isEmpty && s.reach(0.3) == (0.5, 0.5) && s.widthObstacle == nil); s.widths = [stop(0.5, 1), stop(0.2, 0.5)]; check("in order", s.widths.map(\.at) == [0.2, 0.5]); check("wide in the middle", near(s.reach(0.5).up, 1) && near(s.reach(0).up, 0.5) && s.reach(0.35).up > 0.5 && s.reach(0.35).up < 1); s.widths = []; check("none again", s.look.rough == nil)
  check("a line that branches", shape(net([V(0, 0), V(10, 0), V(20, 0), V(10, 10)], [(0, 1), (1, 2), (1, 3)])).widthObstacle != nil); do { var d = shape(line); d.look.dash = [4, 4]; check("a dashed one", d.widthObstacle != nil) }

  // Pressure
  check("pressed hard all the way it has its own weight", Rough.pressed((0...50).map { (CGFloat($0), 1) }).isEmpty && Rough.pressed([]).isEmpty)
  do { let l = (0...200).map { i -> (CGFloat, CGFloat) in let t = CGFloat(i) / 200; return (t * 300, 0.2 + 0.6 * sin(t * .pi) + (i % 2 == 0 ? 0.01 : -0.01)) }, w = Rough.pressed(l); check("few points for a swelling line", w.count >= 3 && w.count <= 9 && w.first?.at == 0 && w.last?.at == 1, "\(w.count)"); check("and close to it", l.allSatisfy { p in let r = Rough.reachForTests(w, p.0 / 300); return abs(r * 2 - p.1) < 0.12 }); check("widest in the middle", near(w.max { $0.up < $1.up }!.at, 0.5, 0.15)) }
  // Measured in an outline that another app stored: how far the line reaches to each side, in parts of its weight
  let five = [stop(0.0551, 1.5), stop(0.4225, 0.5), stop(0.6012, 1), stop(0.8128, 0.5), stop(1, 0.5)], measured: [(CGFloat, CGFloat)] = [(0.001, 0.534), (0.01, 0.828), (0.02, 1.094), (0.03, 1.297), (0.045, 1.465), (0.0551, 1.5), (0.07, 1.495), (0.1, 1.459), (0.15, 1.334), (0.25, 0.956), (0.35, 0.601), (0.4225, 0.5), (0.5, 0.705), (0.55, 0.903), (0.6012, 1), (0.7, 0.777), (0.8128, 0.5), (0.9, 0.5), (1, 0.5)]
  let offs = measured.map { abs(Rough.reachForTests(five, $0.0) - $0.1) }; print("  furthest from the measured widths: \(String(format: "%.4f", offs.max()!))"); check("as wide as measured everywhere", offs.allSatisfy { $0 < 0.02 }, "\(Swift.zip(measured, offs).filter { $1 >= 0.02 })")

  // In a file, turned, inside a turned frame
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("width.fig"), v = dir.appendingPathComponent("width-out.fig"); defer { for x in [u, v] { try? fm.removeItem(at: x) } }
  try Blank.write(to: u); let g = try Engine(u), e = g.scene, page = try e.page(0); defer { g.stop() }; e.shown = page; var f: Node!, n: Node!, steps: [Step] = []
  steps.append(try e.recorded { f = try e.create("FRAME", name: "Turned", in: page, frame: CGRect(x: 0, y: 0, width: 600, height: 600)); try e.edit(f, .transform(CGAffineTransform(rotationAngle: 0.5))); n = try e.create(Settled(shape(line)), in: f); try e.edit(n, .transform(CGAffineTransform(a: cos(0.3), b: sin(0.3), c: -sin(0.3), d: cos(0.3), tx: 50, ty: 60))); try e.edit(n, .strokeWeight(20)) })
  /// How wide the line is drawn at a place, measured across it.
  func wide(_ s: Scene, _ n: Node, _ at: CGFloat) -> CGFloat { var w: CGFloat = 0; for i in -400...400 where s.strokes(n, at: CGPoint(x: 400 * at, y: CGFloat(i) / 10), within: 0) { w += 0.1 }; return w }
  check("20 wide", near(wide(e, n, 0.5), 20, 0.4), "\(wide(e, n, 0.5))"); let now = e.doc.edits.count; _ = now
  do { let st = try e.setWidths([(n, [stop(0, 0.5), stop(0.5, 1, 0.25), stop(1, 0)])]).step; steps.append(st); let q = try e.points(of: n); check("each on its segment", try e.widthSegmentsForTests(n) == [0, 1, 1], "\((try? e.widthSegmentsForTests(n)) ?? [])"); check("written and read", q.widths == [stop(0, 0.5), stop(0.5, 1, 0.25), stop(1, 0)], "\(q.widths)"); check("wider in the middle, a point at the end", near(wide(e, n, 0.5), 25, 0.6) && wide(e, n, 0.98) < 3, "\(wide(e, n, 0.5)) \(wide(e, n, 0.98))")
    let back = e.revert(st, g.archive); check("undone", try e.points(of: n).widths.isEmpty && near(wide(e, n, 0.5), 20, 0.4)); steps[steps.count - 1] = e.revert(back, g.archive); check("and again", try e.points(of: n).widths.count == 3) }
  // The same line drawn, two pieces that meet where they did
  do { var q = shape(net([V(0, 0), V(593.3, 0), V(1000, 0)], [(0, 1), (1, 2)]), 40); q.look.cap = 0; var m: Node!; let st = try e.recorded { m = try e.create(Settled(q), in: page); try e.edit(m, .transform(CGAffineTransform(translationX: 0, y: 2000))); try e.edit(m, .strokeWeight(40)); m = try e.setWidths([(m, five)]).nodes[0] }; var worst: CGFloat = 0
    func half(_ x: CGFloat) -> CGFloat { var h: CGFloat = 0; while h < 80, e.strokes(m, at: CGPoint(x: x, y: h + 0.05), within: 0) { h += 0.1 }; return h / 40 }
    for (at, r) in measured where at > 0.005 && at < 0.995 { worst = max(worst, abs(half(at * 1000) - r)) }; check("and drawn so", worst < 0.02, "\(worst)"); _ = e.revert(st, g.archive) }
  // What was moved keeps its widths
  do { var q = try e.points(of: n); q.net.points[2].at.x += 100; let r = try e.setPoints(n, Settled(q)); steps.append(r.0); check("points move, widths stay", try e.points(of: n).widths.count == 3) }
  try e.export(from: g.archive, to: v); let o = try Engine(v), p2 = try o.scene.page(0); defer { o.stop() }; o.scene.shown = p2; let m = p2.children[0].children[0]; check("opened again", try o.scene.points(of: m).widths == [stop(0, 0.5), stop(0.5, 1, 0.25), stop(1, 0)])
  // A point from another app keeps the number it came with, unless it is changed itself
  do { let raw = try e.widthRecordsForTests(n, segments: [0, 2, 4]); let st = try e.setWidths([(n, [stop(0, 0.5), stop(0.3, 0.7), stop(0.5, 1, 0.25), stop(1, 0.4)])]).step; steps.append(st); let now = try e.widthRecordsForTests(n); check("what wasn't touched is the same to the last byte", now.count == 4 && now[0] == raw[0] && now[2] == raw[1] && now[3] != raw[2], "\(now.map { Array($0) })"); check("one made wider where it is keeps its number, a new one has that of its segment", try e.widthSegmentsForTests(n) == [0, 1, 2, 4], "\((try? e.widthSegmentsForTests(n)) ?? [])") }
  // Points come into the line and go: the numbers follow. One that never fitted the line stays.
  do { _ = try e.widthRecordsForTests(n, segments: [0, 1, 1, 7]); var q = try e.points(of: n); q.net.points.append(.init(at: q.net.points[0].at * 0.5 + q.net.points[1].at * 0.5)); let k = q.net.pieces.firstIndex { $0.a == 0 && $0.b == 1 }!; q.net.pieces.remove(at: k); q.net.connect(0, 3); q.net.connect(3, 1); let r = try e.setPoints(n, Settled(q)); steps.append(r.0); let w = WidthWay(q)
    check("the numbers follow the line", try e.widthSegmentsForTests(n) == [1, 0, 0, 7] && w.knots.count == 4, "\((try? e.widthSegmentsForTests(n)) ?? []) \(w.knots) \(q.net.pieces.map { "\($0.a)-\($0.b)" })"); check("and the places stay", try e.points(of: n).widths.map(\.at).elementsEqual([0, 0.3, 0.5, 1]) { near($0, $1, 1e-5) }) }
  // A star becomes a vector, which looks the same but for the width
  do { var star: Node!; steps.append(try e.recorded { star = try e.create("STAR", name: "Star", in: page, frame: CGRect(x: 700, y: 0, width: 200, height: 200)); _ = try e.change([(star, [.paint(.strokes, .add), .strokeWeight(6)])]) }); let r = try e.setWidths([(star, [stop(0.33, 1), stop(0.95, 1)])]); steps.append(r.step); check("a star with widths is a vector", r.nodes[0].p.type == "VECTOR" && r.nodes[0].p.name == "Star" && page.children.count == 2); check("on its ten segments", try e.widthSegmentsForTests(r.nodes[0]) == [3, 9], "\((try? e.widthSegmentsForTests(r.nodes[0])) ?? [])") }
  // A new vector out of a line, or out of several: each width point has the segment it is on there
  do { var q = Shape(); q.net = net([V(0, 0), V(100, 0), V(200, 0), V(300, 0), V(400, 0), V(500, 0)], [(0, 1), (1, 2), (2, 3), (3, 4), (4, 5)]); q.look.weight = 8; var kids: [Node] = []
    func line(_ y: CGFloat) throws -> Node { var m: Node!; steps.append(try e.recorded { m = try e.create(Settled(q), in: page); try e.edit(m, .transform(CGAffineTransform(translationX: 1000, y: y))); m = try e.setWidths([(m, [stop(0.1, 1), stop(0.9, 1)])]).nodes[0] }); return m }
    func fits(_ m: Node) throws -> Bool { let s = try e.points(of: m), l = try e.widthSegmentsForTests(m), w = WidthWay(s); return l.count == 2 && Swift.zip(l, s.widths).allSatisfy { w.piecesForTests(at: $1.at).first == $0 && $0 < s.net.pieces.count } }
    func told(_ m: Node) -> [Int] { (try? e.widthSegmentsForTests(m)) ?? [] }
    let a = try line(0); check("a line of five", try e.widthSegmentsForTests(a) == [0, 4]); if let r = try e.cut(a, from: CGPoint(x: 1250, y: -20), to: CGPoint(x: 1250, y: 20)) { steps.append(r.step); kids = [r.left] + [r.loose].compactMap { $0 } }; check("cut in two", try kids.count == 2 && kids.allSatisfy(fits), "\(kids.map(told))")
    let b = try line(100), c = try line(200), f = try e.flatten([b, c]); steps.append(f.0); check("two made one", try fits(f.1), "\(told(f.1))")
    var box: Node!; steps.append(try e.recorded { var z = Shape(); z.net = net([V(0, 0), V(60, 0), V(120, 0), V(120, 60), V(120, 120), V(60, 120), V(0, 120), V(0, 60)], (0..<8).map { ($0, ($0 + 1) % 8) }); z.net.areas = z.net.regions().map { .init(style: 0, loops: $0.loops) }; box = try e.create(Settled(z), in: page); try e.edit(box, .transform(CGAffineTransform(translationX: 1000, y: 400))); box = try e.setWidths([(box, [stop(0.1, 1), stop(0.95, 1)])]).nodes[0] }); check("a box of eight", try e.widthSegmentsForTests(box) == [0, 7], "\(told(box))")
    var three: Node!; steps.append(try e.recorded { var z = Shape(); z.net = net([V(0, 0), V(300, 0), V(150, 90)], [(0, 1), (1, 2), (2, 0)]); z.net.areas = z.net.regions().map { .init(style: 0, loops: $0.loops) }; three = try e.create(Settled(z), in: page); try e.edit(three, .transform(CGAffineTransform(translationX: 950, y: 440))) })
    let l = [box!, three!], y = Builder(try l.map { (try e.points(of: $0), $0.toPage) }); if let k = y.part(at: CGPoint(x: 1010, y: 410)), let r = y.take([k], keep: true) { let d = try e.build(l, r); steps.append(d.step); check("a part taken out of it", try d.new.map(fits) == true && fits(d.left[0]), "\(d.new.map(told) ?? []) \(told(d.left[0]))") } else { check("a part taken out of it", false) } }
  do { let st = try e.setWidths([(n, [])]).step; steps.append(st); check("one width again", try e.points(of: n).widths.isEmpty) }
  for st in steps.reversed() { _ = e.revert(st, g.archive) }; check("all undone", page.children.isEmpty && !e.doc.hasChanges)
  print(ok, "passed,", bad, "failed"); return bad == 0
}
