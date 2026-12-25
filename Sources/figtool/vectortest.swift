import Foundation
import CoreGraphics
import FigCodec
import simd

/// figtool folder vectortest : lines bent by taking hold of them, handles pulled out of points, the lasso, straight lines of the pencil,
/// what shows under the pointer; in turned, flipped, scaled and arranged frames, undone, written and opened again.
func vectorTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  typealias V = SIMD2<Float>; func near(_ a: V, _ b: V, _ e: Float = 0.01) -> Bool { simd_length(a - b) <= e }; func close(_ a: CGPoint, _ b: CGPoint, _ e: CGFloat = 0.05) -> Bool { hypot(a.x - b.x, a.y - b.y) <= e }
  func net(_ p: [V], _ l: [(Int, Int)]) -> Network { var n = Network(); n.points = p.map { .init(at: $0) }; for (a, b) in l { n.connect(a, b) }; return n }

  // A line follows the pointer where it was taken hold of
  for t in stride(from: Float(0.05), through: 0.95, by: 0.05) { let d = V(13, -27)
    var a = net([V(0, 0), V(90, 30)], [(0, 1)]); let was = a.place(0, t); a.bow(0, at: t, by: d); check("a straight line bends through the pointer", near(a.place(0, t), was + d) && !a.pieces[0].isStraight, "\(t) \(a.place(0, t)) \(was + d)")
    let next = a.place(0, t); a.bow(0, at: t, by: V(-40, 8)); check("a curved one too", near(a.place(0, t), next + V(-40, 8)), "\(t)"); check("its ends stay", a.points[0].at == V(0, 0) && a.points[1].at == V(90, 30)) }
  do { var a = net([V(0, 0), V(90, 0)], [(0, 1)]); a.bow(0, at: 0.5, by: V(0, 30)); check("evenly from the middle", near(a.pieces[0].out, V(30, 40)) && near(a.pieces[0].into, V(-30, 40)), "\(a.pieces[0])")
    a = net([V(0, 0), V(90, 0)], [(0, 1)]); a.bow(0, at: 0.2, by: V(0, 30)); check("the nearer handle more", a.pieces[0].out.y > 3 * a.pieces[0].into.y && a.pieces[0].into.y > 0, "\(a.pieces[0])")
    let was = a; a.bow(0, at: 0.5, by: .zero); a.bow(7, at: 0.5, by: V(1, 1)); check("nothing for nothing", a == was) }
  // Its neighbors
  do { var a = net([V(0, 0), V(100, 0), V(200, 0)], [(0, 1), (1, 2)]); a.bend([1], true); let before = a, l = a.bow(0, at: 0.5, by: V(0, 30)) { $0 == 1 ? 2 : 0 }
    check("a smooth point stays smooth", near(a.pieces[1].out, -a.pieces[0].into) && l.isEmpty && a.pieces[1].into == before.pieces[1].into, "\(a.pieces)")
    a = before; a.pieces[1].out *= 2; let long = simd_length(a.pieces[1].out); a.bow(0, at: 0.5, by: V(0, 30)) { _ in 1 }; let u = simd_normalize(a.pieces[1].out), w = simd_normalize(-a.pieces[0].into); check("same angle, its own length", near(u, w, 0.001) && abs(simd_length(a.pieces[1].out) - long) < 0.01)
    a = before; a.bow(0, at: 0.5, by: V(0, 30)); check("free handles stay", a.pieces[1] == before.pieces[1])
    a = net([V(0, 0), V(100, 0), V(200, 0)], [(0, 1), (1, 2)]); let c = a.bow(0, at: 0.5, by: V(0, 30)) { _ in 2 }; check("a straight neighbor stays straight, and its point is told", a.pieces[1].isStraight && c == [1], "\(c) \(a.pieces)") }
  do { var a = net([V(0, 0), V(100, 0), V(200, 0), V(100, 100)], [(0, 1), (1, 2), (1, 3)]); a.pieces[1].out = V(20, 5); a.pieces[2].out = V(5, 20); let was = a, l = a.bow(0, at: 0.7, by: V(3, 40)) { _ in 2 }; check("where three lines meet only one bends", a.pieces[1] == was.pieces[1] && a.pieces[2] == was.pieces[2] && l.isEmpty && near(a.place(0, 0.7), was.place(0, 0.7) + V(3, 40))) }
  do { var a = net([V(0, 0), V(100, 0), V(100, 100), V(0, 100)], [(0, 1), (1, 2), (2, 3), (3, 0), (0, 2)]); check("two regions", a.areas.count == 2); let was = a; a.bow(4, at: 0.4, by: V(20, -10)) { _ in 2 }; a.bow(1, at: 0.6, by: V(30, 0)) { _ in 2 }
    check("both regions stay", a.areas == was.areas && a.fills(CGSize(width: 1, height: 1), StrokeLook()).count == 2 && a.pieces[0].isStraight) }
  do { var a = Network(); a.points = [.init(at: V(50, 50))]; a.connect(0, 0, out: V(40, -40), into: V(-40, -40)); check("a loop of one point", a.areas.count == 1); let was = a.place(0, 0.5); let l = a.bow(0, at: 0.5, by: V(0, -20)) { _ in 2 }; check("bends too", near(a.place(0, 0.5), was + V(0, -20)) && l.isEmpty) }
  // Handles without a change
  do { var a = net([V(0, 0), V(90, 30), V(90, 30)], [(0, 1), (1, 2)]); let was = (0...10).map { a.place(0, Float($0) / 10) }; check("a click gives handles", a.soften(0) && !a.pieces[0].isStraight && Swift.zip(was, 0...10).allSatisfy { near($0, a.place(0, Float($1) / 10)) }); check("only once", !a.soften(0)); check("not where there is no line", !a.soften(1) && !a.soften(9)) }
  // Pulled out of a point
  do { let a = net([V(0, 0), V(100, 0), V(200, 0)], [(1, 0), (1, 2)]); func sides(_ v: V) -> [Float] { a.pulled(1, towards: v).map(\.side) }; check("the line on that side goes with the pointer", sides(V(20, 5)) == [-1, 1] && sides(V(-20, 5)) == [1, -1])
    check("an end has one handle", a.pulled(0, towards: V(5, 5)).map(\.side) == [1]); let y = net([V(0, 0), V(100, 0), V(200, 0), V(100, 100)], [(0, 1), (1, 2), (1, 3)]); check("of three lines the one that way", y.pulled(1, towards: V(2, 30)).map(\.piece) == [2]); check("a lone point has none", net([V(0, 0)], []).pulled(0, towards: V(1, 1)).isEmpty) }

  // The pencil
  do { let a = Network(runs: [([CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 37)], true)], slack: 1); check("a straight line is one straight piece", a.points.count == 2 && a.pieces == [.init(a: 0, b: 1)] && a.points[1].at == V(100, 37))
    let wave = (0...100).map { CGPoint(x: CGFloat($0), y: 20 * sin(CGFloat($0) / 10)) }, end = wave.last!, far = CGPoint(x: 200, y: 80), back = (0...60).map { CGPoint(x: 200 + 30 * sin(CGFloat($0) / 12), y: 80 + CGFloat($0)) }
    let b = Network(runs: [(wave, false), ([end, far], true), (back, false)], slack: 1), k = b.points.firstIndex { near($0.at, V(Float(end.x), Float(end.y))) }, m = b.points.firstIndex { $0.at == V(200, 80) }
    check("free, straight, free", k != nil && m == k.map { $0 + 1 } && b.pieces.filter(\.isStraight).count == 1 && b.pieces.count == b.points.count - 1 && b.runs().count == 1 && b.ends.count == 2, "\(b.points.count) \(b.pieces.count)"); check("the straight part is the one that was drawn so", k.map { b.pieces[$0].isStraight && b.pieces[$0].a == $0 && b.pieces[$0].b == $0 + 1 } ?? false)
    let c = Network(runs: [([.zero, CGPoint(x: 50, y: 0)], true), ([CGPoint(x: 50, y: 0)], false), ([CGPoint(x: 50, y: 0), CGPoint(x: 50, y: 50)], true), ([CGPoint(x: 50, y: 50), CGPoint(x: 50, y: 50)], true)], slack: 1); check("two straight ones with a corner", c.points.map(\.at) == [V(0, 0), V(50, 0), V(50, 50)] && c.pieces.allSatisfy(\.isStraight) && c.pieces.count == 2)
    check("nothing from nothing", Network(runs: [], slack: 1).points.isEmpty && Network(runs: [([.zero], false), ([.zero, .zero], true)], slack: 1).pieces.isEmpty)
    let old = Network(drawn: wave, slack: 1); check("a free line is as before", Network(runs: [(wave, false)], slack: 1) == old) }

  // The lasso
  do { var seed: UInt64 = 7; func dice() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(seed >> 40) / CGFloat(1 << 24) }; var wrong = 0, some = 0
    let places = (0..<400).map { _ in CGPoint(x: dice() * 200, y: dice() * 200) }
    for _ in 0..<40 { let way = (0..<30).map { _ in CGPoint(x: dice() * 240 - 20, y: dice() * 240 - 20) }; var l = Lasso(around: places, from: way[0]); let p = CGMutablePath(); p.move(to: way[0])
      for (i, q) in way.enumerated().dropFirst() { l.add(q); p.addLine(to: q); if i % 7 == 0 || i == way.count - 1 { let c = p.mutableCopy()!; c.closeSubpath(); let want = Set(places.indices.filter { c.contains(places[$0], using: .winding) }); wrong += want.symmetricDifference(l.inside).count; some += want.count } } }
    check("the lasso takes what lies inside", wrong == 0 && some > 1000, "\(wrong) wrong of \(some)")
    var l = Lasso(around: [CGPoint(x: 5, y: 5), CGPoint(x: 15, y: 5)], from: .zero); check("a press takes nothing", l.inside.isEmpty); for _ in 0..<2 { for q in [CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 10), CGPoint(x: 0, y: 10), .zero] { l.add(q) } }; check("twice around is inside still", l.inside == [0]); for q in l.line.reversed() { l.add(q) }; check("all the way back is nothing", l.inside.isEmpty, "\(l.inside)")
    var big = Lasso(around: (0..<20_000).map { CGPoint(x: CGFloat($0 % 200), y: CGFloat($0 / 200)) }, from: .zero); let t0 = Date(); for i in 1...500 { let a = CGFloat(i) / 500 * 2 * .pi; big.add(CGPoint(x: 100 + 90 * cos(a), y: 50 + 45 * sin(a))) }; let ms = Date().timeIntervalSince(t0) * 1000 / 500; check("quick around many", ms < 8 && big.inside.count > 10_000, String(format: "%.2f ms a step", ms)) }

  // In a file: frames that are turned, flipped, stretched and arranged
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("vector.fig"), v = dir.appendingPathComponent("vector-out.fig"); defer { for x in [u, v] { try? fm.removeItem(at: x) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, page = try s.page(0); defer { g.stop() }; s.shown = page; var steps: [Step] = [], made: [(String, Node)] = []
  func state() -> String { func go(_ n: Node) -> String { "\(n.p.type ?? "") \(n.pageFrame) \(s.covered(n).boundingBoxOfPath) \((try? s.shape(n.index)).flatMap { $0 }.map { "\($0.net) \($0.net.points.indices.map($0.mirror(of:)))" } ?? "")\n" + n.children.map(go).joined() }; return page.children.map(go).joined() }
  let angle = CGFloat.pi / 5, turns: [(String, CGAffineTransform)] = [("plain", .init(translationX: 0, y: 0)), ("turned", .init(a: cos(angle), b: sin(angle), c: -sin(angle), d: cos(angle), tx: 900, ty: 0)), ("flipped", .init(a: -1, b: 0, c: 0, d: 1, tx: 1700, ty: 0))]
  for (name, t) in turns { var f: Node!, n: Node!
    steps.append(try s.recorded { f = try s.create("FRAME", name: name, in: page, frame: CGRect(x: 0, y: 0, width: 400, height: 400)) }); if t != .identity { steps.append(try s.change([(f, [.transform(t)])])) }
    var q = Shape(); q.look.weight = 2; q.net = net([V(50, 50), V(250, 50), V(250, 250), V(50, 250)], [(0, 1), (1, 2), (2, 3), (3, 0)]); steps.append(try s.recorded { n = try s.create(Settled(q), in: f) }); made.append((name, n))
    let was = state(), down = n.toPage.inverted(), from = CGPoint(x: 100, y: 0).applying(n.toPage), to = CGPoint(x: from.x + 14, y: from.y - 33); func own(_ p: CGPoint) -> V { let q = p.applying(down); return V(Float(q.x), Float(q.y)) }
    var x = try s.points(of: n); let hit = x.net.nearest(own(from), within: 1)!; check("\(name): the top line", hit.piece == 0 && abs(hit.t - 0.5) < 0.01); x.net.bow(hit.piece, at: hit.t, by: own(to) - own(from)); let st = try s.setPoints(n, Settled(x)).0; steps.append(st)
    let y = try s.points(of: n), at = y.net.place(0, 0.5), seen = CGPoint(x: CGFloat(at.x), y: CGFloat(at.y)).applying(n.toPage); check("\(name): it goes where the pointer went", close(seen, to), "\(seen) \(to)")
    let corner = CGPoint(x: CGFloat(y.net.points[2].at.x), y: CGFloat(y.net.points[2].at.y)).applying(n.toPage); check("\(name): the far corner stays", close(corner, CGPoint(x: 250, y: 250).applying(f.toPage)), "\(corner)"); check("\(name): still one region", y.net.areas.count == 1 && y.net.areas[0].loops[0].count == 4)
    let now = state(), back = s.revert(st, g.archive); check("\(name): one undo", state() == was); _ = s.revert(back, g.archive); check("\(name): done again", state() == now)
    // What shows there
    func over(_ p: CGPoint) -> Bool { s.touches(n, at: p.applying(n.toPage.inverted()), within: 6) }; check("\(name): its line is under the pointer", over(to) && over(CGPoint(x: 250, y: 150).applying(f.toPage)) && over(CGPoint(x: 254, y: 150).applying(f.toPage))); check("\(name): its empty middle isn't", !over(CGPoint(x: 150, y: 150).applying(f.toPage)) && !over(CGPoint(x: 270, y: 150).applying(f.toPage)))
    steps.append(try s.change([(n, [.fill([1, 0, 0])])])); check("\(name): filled it is", over(CGPoint(x: 150, y: 150).applying(f.toPage)))
    // The lasso looks at the page, whichever way the frame lies
    let z = try s.points(of: n), spots = z.net.points.map { CGPoint(x: CGFloat($0.at.x), y: CGFloat($0.at.y)).applying(n.toPage) }, c = CGPoint(x: 250, y: 150).applying(f.toPage); var l = Lasso(around: spots, from: CGPoint(x: c.x + 130, y: c.y)); for i in 1...40 { let a = CGFloat(i) / 40 * 2 * .pi; l.add(CGPoint(x: c.x + 130 * cos(a), y: c.y + 130 * sin(a))) }; check("\(name): two corners in the lasso", l.inside == [1, 2], "\(l.inside)") }
  // Beside others in auto layout: the frame makes room for what bends out
  do { var a: Node!, b: Node!, r: Node!; steps.append(try s.recorded { a = try s.create("ROUNDED_RECTANGLE", name: "A", in: page, frame: CGRect(x: 0, y: 600, width: 60, height: 60)); b = try s.create("ELLIPSE", name: "B", in: page, frame: CGRect(x: 80, y: 600, width: 60, height: 60)) })
    let (st, f) = try s.autoLayout([a, b]); steps.append(st); let wide = f.pageFrame.width, was = state(); let left = f.children.min { $0.pageFrame.minX < $1.pageFrame.minX }!, right = f.children.max { $0.pageFrame.minX < $1.pageFrame.minX }!, gap = right.pageFrame.minX - left.pageFrame.maxX
    var x = try s.points(of: left); let i = x.net.nearest(V(60, 30), within: 1)!; x.net.bow(i.piece, at: i.t, by: V(30, 0)); let (su, n) = try s.setPoints(left, Settled(x)); steps.append(su); r = n; made.append(("arranged", n))
    check("a box becomes a vector", r.p.type == "VECTOR" && r.parent === f); check("the frame grows with it", abs(f.pageFrame.width - wide - 30) < 0.1, "\(f.pageFrame.width) \(wide)"); check("the next one makes room", abs(right.pageFrame.minX - r.pageFrame.maxX - gap) < 0.1); let back = s.revert(su, g.archive); check("one undo brings the box back", state() == was); _ = s.revert(back, g.archive); made[made.count - 1].1 = f.children.first { $0.p.type == "VECTOR" } ?? n }
  // A star and a polygon don't fill their own box: the first change of a point leaves the others where they are
  for (type, t) in [("STAR", CGAffineTransform.identity), ("REGULAR_POLYGON", .identity), ("STAR", turns[1].1), ("REGULAR_POLYGON", turns[2].1)] { var f: Node!, n: Node!; steps.append(try s.recorded { f = try s.create("FRAME", name: "Holder", in: page, frame: CGRect(x: 0, y: 2000, width: 300, height: 300)); n = try s.create(type, name: type, in: f, frame: CGRect(x: 40, y: 50, width: 200, height: 200)) })
    if t != .identity { steps.append(try s.change([(f, [.transform(t.concatenating(CGAffineTransform(translationX: 0, y: 2000)))])])) }; func spots(_ n: Node) throws -> [CGPoint] { try s.points(of: n).net.points.map { CGPoint(x: CGFloat($0.at.x), y: CGFloat($0.at.y)).applying(n.toPage) } }
    let was = state(), old = try spots(n); var x = try s.points(of: n); x.net.points[1].at += V(3, 7); let (st, m) = try s.setPoints(n, Settled(x)); steps.append(st); let new = try spots(m), want = CGPoint(x: old[1].x, y: old[1].y), moved = CGPoint(x: 3, y: 7).applying(CGAffineTransform(a: f.toPage.a, b: f.toPage.b, c: f.toPage.c, d: f.toPage.d, tx: 0, ty: 0))
    check("\(type): the other points stay", old.count == new.count && old.indices.allSatisfy { $0 == 1 || close(old[$0], new[$0], 0.02) }, "\(old) \(new)"); check("\(type): the one goes", close(new[1], CGPoint(x: want.x + moved.x, y: want.y + moved.y), 0.02)); let back = s.revert(st, g.archive); check("\(type): undone", state() == was); _ = s.revert(back, g.archive) }
  // Mirroring of one point, kept in the file
  do { var q = Shape(), n: Node!; q.net = net([V(0, 0), V(100, 0), V(200, 0)], [(0, 1), (1, 2)]); q.net.bend([1], true); try s.restyle(&q, [1], mirror: 2); steps.append(try s.recorded { n = try s.create(Settled(q), in: page) }); var x = try s.points(of: n); let l = x.net.bow(0, at: 0.5, by: V(0, 40)) { x0 in [0, 2, 0][x0] }; steps.append(try s.setPoints(n, Settled(x)).0); let y = try s.points(of: n); check("still mirrored", l.isEmpty && y.mirror(of: 1) == 2 && near(y.net.pieces[1].out, -y.net.pieces[0].into)); made.append(("mirrored", n)) }

  // Written and opened again
  let now = state(); try s.export(from: g.archive, to: v); let e = try Engine(v), p2 = try e.scene.page(0); defer { e.stop() }
  func same(_ a: Node, _ b: Node) throws -> Bool { let x = try s.shape(a.index)?.net, y = try e.scene.shape(b.index)?.net; guard a.p.type == b.p.type, close(a.pageFrame.origin, b.pageFrame.origin, 0.01), x == y, a.children.count == b.children.count, NetworkCheck.apart(s.covered(a), .winding, e.scene.covered(b), .winding) < 0.001 else { return false }; return try Swift.zip(a.children, b.children).allSatisfy { try same($0, $1) } }
  check("as many layers", page.children.count == p2.children.count); for (a, b) in Swift.zip(page.children, p2.children) { let same = try same(a, b); check("\(a.p.name ?? "") opens the same", same) }
  try NetworkCheck.survey(e.scene, e.archive, quiet: true) { check("outline fits the points", $0 < 0.02, "\($0) \($1)") }
  for st in steps.reversed() { _ = s.revert(st, g.archive) }; check("all undone", page.children.isEmpty && !s.doc.hasChanges, "\(page.children.count) layers left"); _ = now
  print(ok, "passed,", bad, "failed"); return bad == 0
}
