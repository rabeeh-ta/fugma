import Foundation
import CoreGraphics
import FigCodec
import simd

/// figtool folder erasetest : the Eraser tool on regions and lines, in pure points and in a file; what is left, the new points, fills, corners, undo, written and opened again.
func eraseTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  typealias V = SIMD2<Float>; let one = CGSize(width: 1, height: 1); func net(_ p: [V], _ l: [(Int, Int)], closed: Bool = false) -> Network { var n = Network(); n.points = p.map { .init(at: $0) }; for (a, b) in l { n.connect(a, b) }; if closed { n.areas = [.init(loops: [Array(n.pieces.indices)])] }; return n }
  func ring(_ r: CGRect) -> Network { let x = Float(r.minX), y = Float(r.minY), w = Float(r.width), h = Float(r.height); return net([V(x, y), V(x + w, y), V(x + w, y + h), V(x, y + h)], [(0, 1), (1, 2), (2, 3), (3, 0)], closed: true) }
  func way(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ n: Int = 20) -> [CGPoint] { (0...n).map { let t = CGFloat($0) / CGFloat(n); return CGPoint(x: x0 + (x1 - x0) * t, y: y0 + (y1 - y0) * t) } }
  func rule(_ e: Bool) -> CGPathFillRule { e ? .evenOdd : .winding }
  /// How the fills of the rest differ from the old ones without the brush, as a part of the old, looked at in many places.
  func wrong(_ a: Network, _ e: CGPath, _ b: Network) -> Double {
    let f = a.fills(one, StrokeLook()), g = b.fills(one, StrokeLook()), box = f.reduce(CGRect.null) { $0.union($1.path.boundingBoxOfPath) }.insetBy(dx: -3, dy: -3); var off = 0, all = 0
    for i in 0..<120 { for j in 0..<120 { let p = CGPoint(x: box.minX + box.width * (CGFloat(i) + 0.47) / 120, y: box.minY + box.height * (CGFloat(j) + 0.53) / 120), was = f.last { $0.path.contains(p, using: rule($0.evenOdd)) }.map(\.style), now = g.last { $0.path.contains(p, using: rule($0.evenOdd)) }.map(\.style); if was != nil { all += 1 }; if (e.contains(p) ? nil : was) != now { off += 1 } } }
    return Double(off) / Double(max(all, 1)) }
  func fits(_ w: String, _ a: Network, _ l: [CGPoint], _ b: Eraser = Eraser(), limit: Double = 0.012) -> Network? {
    let e = b.swath(l, slack: b.slack); guard let r = a.erased(e, closing: true, slack: b.slack) else { check(w + ": something goes", false); return nil }; let o = wrong(a, e, r.net); check(w + ": what is left is right", o < limit, String(format: "%.4f %d points", o, r.net.points.count))
    check(w + ": every line has its points", r.net.pieces.allSatisfy { r.net.points.indices.contains($0.a) && r.net.points.indices.contains($0.b) } && r.net.areas.allSatisfy { $0.loops.allSatisfy { $0.allSatisfy(r.net.pieces.indices.contains) } } && Set(r.net.pieces.flatMap { [$0.a, $0.b] }).count == r.net.points.count); return r.net }

  // The brush
  let dot = Eraser(weight: 20).swath([CGPoint(x: 10, y: 10)], slack: 0.2); check("a round spot", dot.boundingBoxOfPath == CGRect(x: 0, y: 0, width: 20, height: 20) && !dot.contains(CGPoint(x: 1, y: 1))); check("a square one", Eraser(weight: 20, square: true).swath([CGPoint(x: 10, y: 10)], slack: 0.2).contains(CGPoint(x: 1, y: 1)))
  let bar = Eraser(weight: 20).swath(way(0, 0, 100, 0), slack: 0.2).boundingBoxOfPath; check("a way with round ends", abs(bar.width - 120) < 0.5 && abs(bar.height - 20) < 0.5, "\(bar)")
  // Regions
  let box = ring(CGRect(x: 0, y: 0, width: 100, height: 100))
  if let n = fits("a bite from the side", box, way(100, 50, 80, 50)) { check("one region with new points along the bite", n.areas.count == 1 && n.regions().count == 1 && n.points.count > 6 && n.points.count < 16, "\(n.points.count)"); check("the corners stay", [V(0, 0), V(100, 0), V(100, 100), V(0, 100)].allSatisfy { p in n.points.contains { $0.at == p } }) }
  if let n = fits("all the way across", box, way(-20, 50, 120, 50)) { check("two regions in one drawing", n.areas.count == 2 && n.points.count == 8, "\(n.areas.count) \(n.points.count)"); check("nothing curved in them", n.pieces.allSatisfy(\.isStraight)) }
  if let n = fits("a hole in the middle", box, [CGPoint(x: 50, y: 50)]) { check("one region with a hole", n.areas.count == 1 && n.areas[0].loops.count == 2, "\(n.areas)") }
  if let n = fits("a square bite", box, way(100, 50, 80, 50), Eraser(weight: 20, square: true)) { check("with straight sides", n.pieces.allSatisfy(\.isStraight) && n.points.count == 8, "\(n.points.count)") }
  if let n = fits("over a corner", box, [CGPoint(x: 100, y: 100)]) { check("that corner is gone", !n.points.contains { $0.at == V(100, 100) } && n.areas.count == 1) }
  if let n = fits("a winding way", box, (0...60).map { CGPoint(x: 10 + CGFloat($0) * 1.4, y: 50 + 25 * sin(CGFloat($0) / 6)) }, Eraser(weight: 8)) { check("with few points", n.points.count < 50, "\(n.points.count)") }
  if let n = fits("a way that crosses itself", box, (0...80).map { let t = CGFloat($0) / 80 * 2 * .pi; return CGPoint(x: 50 + 30 * sin(t), y: 50 + 30 * sin(t) * cos(t)) }, Eraser(weight: 6)) { check("three parts", n.areas.count == 3, "\(n.areas.count)") }
  var round = box; round.bend([0, 1, 2, 3], true); _ = fits("a round shape", round, way(50, -40, 50, 60)); _ = fits("a star", Network(around: CGSize(width: 100, height: 100), count: 5, inner: 0.4), way(20, 80, 90, 20), Eraser(weight: 12))
  do { var d = box; d.areas = []; d.add(ring(CGRect(x: 30, y: 30, width: 40, height: 40))); d.areas = [.init(evenOdd: true, loops: [[0, 1, 2, 3], [4, 5, 6, 7]])]; if let n = fits("a ring", d, way(50, 60, 50, 120)) { check("an open ring is one region", n.areas.count == 1 && n.areas[0].loops.count == 1, "\(n.areas)") }; _ = fits("a ring, only on its band", d, [CGPoint(x: 15, y: 50)], Eraser(weight: 10)) }
  do { // a line that two regions share, each with a style of its own
    var p = net([V(0, 0), V(50, 0), V(100, 0), V(100, 100), V(50, 100), V(0, 100)], [(0, 1), (1, 2), (2, 3), (3, 4), (4, 5), (5, 0), (1, 4)]); p.areas = [.init(style: 1, loops: [[0, 6, 4, 5]]), .init(style: 2, loops: [[1, 2, 3, 6]])]
    if let n = fits("over the line between two", p, way(30, 50, 70, 50)) { check("both keep their style", Set(n.areas.map(\.style)) == [1, 2] && n.areas.count == 2, "\(n.areas)") }; if let n = fits("across both", p, way(-20, 50, 120, 50)) { check("four parts, two of each", n.areas.map(\.style).sorted() == [1, 1, 2, 2], "\(n.areas)") }
    var q = box; q.add({ var r = ring(CGRect(x: 50, y: 50, width: 100, height: 100)); r.areas[0].style = 3; return r }()); if let n = fits("where two lie over each other", q, way(20, 75, 130, 75), Eraser(weight: 10)) { check("both are cut", Set(n.areas.map(\.style)) == [0, 3], "\(n.areas.map(\.style))") } }
  do { // a five-pointed star drawn with five lines that cross without points
    let s = (0..<5).map { i -> V in let t = Float(i) * 0.8 * .pi; return V(50 + 50 * sin(t), 50 - 50 * cos(t)) }; var p = net(s, [(0, 1), (1, 2), (2, 3), (3, 4), (4, 0)], closed: true); _ = fits("lines that cross", p, way(-10, 60, 110, 60), Eraser(weight: 10)); p.areas[0].evenOdd = true; _ = fits("lines that cross, with an empty middle", p, way(-10, 60, 110, 60), Eraser(weight: 10)) }
  check("everything", box.erased(Eraser(weight: 400).swath([CGPoint(x: 50, y: 50)], slack: 0.5), closing: true, slack: 0.5)?.net.pieces.isEmpty == true); check("beside it, nothing", box.erased(Eraser().swath(way(200, 0, 200, 100), slack: 0.2), closing: true, slack: 0.2) == nil); check("near it, but outside", net([V(0, 0), V(100, 100)], [(0, 1)]).erased(Eraser().swath([CGPoint(x: 80, y: 20)], slack: 0.2), closing: true, slack: 0.2) == nil)
  // Lines
  func cutLine(_ n: Network, _ l: [CGPoint], _ closing: Bool = true, _ w: CGFloat = 20) -> Network? { n.erased(Eraser(weight: w).swath(l, slack: 0.2), closing: closing, slack: 0.2)?.net }
  if let n = cutLine(net([V(0, 0), V(100, 0)], [(0, 1)]), way(50, -30, 50, 30)) { let x = n.points.map(\.at.x).sorted(); check("a gap in a line", n.pieces.count == 2 && n.areas.isEmpty && x.count == 4 && abs(x[1] - 40) < 0.1 && abs(x[2] - 60) < 0.1, "\(x)") } else { check("a gap in a line", false) }
  if let n = cutLine(net([V(0, 0), V(100, 0)], [(0, 1)]), [CGPoint(x: 100, y: 0)]) { check("its end", n.pieces.count == 1 && abs((n.points.map(\.at.x).max() ?? 0) - 90) < 0.1) } else { check("its end", false) }
  do { var c = net([V(0, 0), V(100, 0)], [(0, 1)]); c.pieces[0].out = V(30, -60); c.pieces[0].into = V(-30, -60); if let n = cutLine(c, way(50, -100, 50, 30)) { let old = (0...8000).map { c.place(0, Float($0) / 8000) }; var off: Float = 0; for i in n.pieces.indices { for k in 0...10 { let p = n.place(i, Float(k) / 10); var d: Float = 9; for o in old { d = min(d, simd_length(o - p)) }; off = max(off, d) } }; check("a curve stays on its way", n.pieces.count == 2 && off < 0.02, "\(off)") } else { check("a curve stays on its way", false) } }
  if let n = cutLine(box, way(100, 50, 80, 50), false) { check("a closed line without a fill gets a gap", n.areas.isEmpty && n.regions().isEmpty && n.points.count == 6 && n.pieces.count == 5, "\(n.points.count) \(n.pieces.count)") } else { check("a closed line without a fill gets a gap", false) }
  do { let many = Network(around: CGSize(width: 900, height: 900), count: 200, inner: 0.9), b = Eraser(weight: 30), l = (0...400).map { CGPoint(x: 100 + CGFloat($0) * 1.7, y: 450 + 300 * sin(CGFloat($0) / 40)) }; let t = Date(), e = b.swath(l, slack: b.slack), t1 = Date(), r = many.erased(e, closing: true, slack: b.slack); print("  400 points, a long way:", Int(t1.timeIntervalSince(t) * 1000), "ms for the brush,", Int(Date().timeIntervalSince(t1) * 1000), "ms for the rest,", r?.net.points.count ?? 0, "points left"); check("a big one", r.map { wrong(many, e, $0.net) < 0.012 } ?? false) }

  // In a file
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("erase.fig"), v = dir.appendingPathComponent("erase-out.fig"); defer { for x in [u, v] { try? fm.removeItem(at: x) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, page = try s.page(0); defer { g.stop() }; s.shown = page; var steps: [Step] = []
  func state() -> String { func go(_ n: Node) -> String { "\(n.p.type ?? "") \(n.p.name ?? "") \(n.pageFrame) \((try? s.shape(n.index)).flatMap { $0 }.map { "\($0.net)" } ?? "")\n" + n.children.map(go).joined() }; return page.children.map(go).joined() }
  func make(_ n: Network, _ home: Node, _ name: String, _ t: CGAffineTransform, filled: Bool = true) throws -> Node { var q = Shape(); q.net = n; let k = try s.create(Settled(q), in: home, filled: filled); try s.edit(k, .rename(name)); try s.edit(k, .transform(t)); return k }
  var f: Node!, a: Node!, b: Node!; steps.append(try s.recorded { f = try s.create("FRAME", name: "Turned", in: page, frame: CGRect(x: 0, y: 0, width: 400, height: 400)); try s.edit(f, .transform(CGAffineTransform(a: cos(0.4), b: sin(0.4), c: -sin(0.4), d: cos(0.4), tx: 200, ty: 100)))
    a = try make(box, f, "Box", CGAffineTransform(a: cos(0.3), b: sin(0.3), c: -sin(0.3), d: cos(0.3), tx: 120, ty: 40)); b = try make(net([V(0, 0), V(150, 0)], [(0, 1)]), page, "Line", CGAffineTransform(translationX: 500, y: 50), filled: false); try s.edit(a, .radius(12)) })
  func here(_ n: Node, _ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y).applying(n.toPage) }
  /// Whether a place in a layer shows its fill.
  func full(_ s: Scene, _ n: Node, _ x: CGFloat, _ y: CGFloat) -> Bool { s.touches(n, at: CGPoint(x: x, y: y), within: 0) }
  do { let was = state(), l = [here(a, 100, 50), here(a, 70, 50)], r = try s.erase([a, b], along: l, Eraser(weight: 16)); check("only the layer under the brush", r?.1.count == 1); if let r { steps.append(r.0) }; check("a bite out of a turned layer", !full(s, a, 90, 50) && full(s, a, 20, 50) && full(s, a, 90, 20))
    let q = try s.points(of: a); check("new corners are sharp, the others round", q.net.points.indices.filter { q.radius(of: $0) == 12 }.count == 4 && q.net.points.indices.filter { q.radius(of: $0) == 0 }.count == q.net.points.count - 4, "\(q.net.points.indices.map { q.radius(of: $0) })")
    let back = s.revert(r!.0, g.archive); check("undone", state() == was); let again = s.revert(back, g.archive); check("and done again", state() != was && !full(s, a, 90, 50)); steps[steps.count - 1] = again }
  do { let l = [here(a, 50, -30), here(a, 50, 130)], r = try s.erase([a], along: l, Eraser(weight: 10)); if let r { steps.append(r.0) }; check("all the way across it is still one layer", f.children.count == 1 && !full(s, a, 50, 20) && full(s, a, 20, 20) && full(s, a, 80, 20)) }
  do { let r = try s.erase([b], along: [CGPoint(x: 575, y: 0), CGPoint(x: 575, y: 100)], Eraser(weight: 30, square: true)); if let r { steps.append(r.0) }; let q = try s.points(of: b); check("the line has a gap", q.net.pieces.count == 2 && q.net.points.count == 4, "\(q.net.points.count)") }
  let miss = try s.erase([a, b], along: [CGPoint(x: -500, y: -500)], Eraser()); check("beside everything", miss == nil)
  do { var c: Node!; steps.append(try s.recorded { c = try make(ring(CGRect(x: 0, y: 0, width: 20, height: 20)), page, "Small", CGAffineTransform(translationX: 700, y: 0)) }); let r = try s.erase([c, b], along: [CGPoint(x: 710, y: 10)], Eraser(weight: 60)); if let r { steps.append(r.0) }; check("a layer nothing is left of goes", !page.children.contains { $0.p.name == "Small" }); check("the other one is part of the same step or untouched", page.children.contains { $0.p.name == "Line" }) }
  let now = state(); try s.export(from: g.archive, to: v); let e = try Engine(v), p2 = try e.scene.page(0); defer { e.stop() }; e.scene.shown = p2; let m = p2.children[0].children[0]
  check("opened again", !full(e.scene, m, 90, 50) && full(e.scene, m, 20, 50) && !full(e.scene, m, 50, 20) && full(e.scene, m, 80, 20)); let n1 = try e.scene.points(of: m), n0 = try s.points(of: a); check("with the same points", n1.net.points.count == n0.net.points.count && n1.net.areas.count == n0.net.areas.count)
  try NetworkCheck.survey(e.scene, e.archive, quiet: true) { check("outline fits the points", $0 < 0.02, "\($0) \($1)") }
  for st in steps.reversed() { _ = s.revert(st, g.archive) }; check("all undone", page.children.isEmpty && !s.doc.hasChanges, "\(page.children.count) layers left"); _ = now
  print(ok, "passed,", bad, "failed"); return bad == 0
}
