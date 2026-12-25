import Foundation
import CoreGraphics
import FigCodec
import simd

/// figtool folder manyvectorstest : several vectors changed as one, in turned and flipped frames, undone in one step, written and opened again.
func manyVectorsTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  typealias V = SIMD2<Float>; func close(_ a: CGPoint, _ b: CGPoint, _ e: CGFloat = 0.05) -> Bool { hypot(a.x - b.x, a.y - b.y) <= e }
  func ring(_ p: [V]) -> Network { var n = Network(); n.points = p.map { .init(at: $0) }; for i in p.indices { n.connect(i, (i + 1) % p.count) }; n.areas = [.init(loops: [Array(p.indices)])]; return n }
  func line(_ p: [V]) -> Network { var n = Network(); n.points = p.map { .init(at: $0) }; for i in 1..<p.count { n.connect(i - 1, i) }; return n }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("many.fig"), v = dir.appendingPathComponent("many-out.fig"); defer { for x in [u, v] { try? fm.removeItem(at: x) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, page = try s.page(0); defer { g.stop() }; s.shown = page; var steps: [Step] = []
  func state() -> String { func go(_ n: Node) -> String { "\(n.p.type ?? "") \(n.p.name ?? "") \(n.pageFrame) \(s.covered(n).boundingBoxOfPath) \((try? s.shape(n.index)).flatMap { $0 }.map { "\($0.net)" } ?? "")\n" + n.children.map(go).joined() }; return page.children.map(go).joined() }
  func make(_ net: Network, _ home: Node, _ name: String, turn: CGFloat = 0, at p: CGPoint = .zero) throws -> Node {
    var q = Shape(); q.net = net; let n = try s.create(Settled(q), in: home, filled: !net.areas.isEmpty); try s.edit(n, .rename(name)); let t = turn * .pi / 180; try s.edit(n, .transform(CGAffineTransform(a: cos(t), b: sin(t), c: -sin(t), d: cos(t), tx: p.x, ty: p.y))); return n }
  /// Where the points of a layer lie on the page.
  func spots(_ n: Node) -> [CGPoint] { ((try? s.points(of: n))?.net.points ?? []).map { CGPoint(x: CGFloat($0.at.x), y: CGFloat($0.at.y)).applying(n.toPage) } }
  let square = ring([V(0, 0), V(100, 0), V(100, 100), V(0, 100)])

  // A plain layer, one in a turned frame, and a box that is no vector yet
  var a: Node!, b: Node!, c: Node!, f: Node!
  steps.append(try s.recorded { f = try s.create("FRAME", name: "Turned", in: page, frame: CGRect(x: 400, y: 0, width: 300, height: 300)); try s.edit(f, .transform(CGAffineTransform(a: cos(0.5), b: sin(0.5), c: -sin(0.5), d: cos(0.5), tx: 400, ty: 0))); a = try make(square, page, "Plain"); b = try make(square, f, "Inside", at: CGPoint(x: 60, y: 40))
    c = try s.create("ROUNDED_RECTANGLE", name: "Box", in: page, frame: CGRect(x: 0, y: 300, width: 80, height: 60)) })
  do { let was = state(), before = [a!, b!, c!].map(spots), d = CGPoint(x: 25, y: -10); var l: [(node: Node, made: Settled)] = []
    for n in [a!, b!, c!] { var q = try s.points(of: n); let back = n.toPage.inverted(), o = CGPoint.zero.applying(back), e = d.applying(back); q.net.points[1].at += V(Float(e.x - o.x), Float(e.y - o.y)); l.append((n, Settled(q))) }
    let (st, out) = try s.setPoints(l); steps.append(st); check("three layers come back", out.count == 3 && out[0] === a && out[1] === b && out[2].p.type == "VECTOR", "\(out.map { $0.p.type ?? "" })")
    var off = 0; for (i, n) in out.enumerated() { for (k, p) in spots(n).enumerated() { let to = k == 1 ? CGPoint(x: before[i][k].x + d.x, y: before[i][k].y + d.y) : before[i][k]; if !close(p, to) { off += 1; print("  ", n.p.name ?? "", k, p, to) } } }
    check("each point went the same way on the page, turned or not, and no other moved", off == 0); let now = state(), back = s.revert(st, g.archive); check("one undo for all three", state() == was); _ = s.revert(back, g.archive); check("and again", state() == now); c = out[2] }
  // One is given new points, another loses its last line
  do { let was = state(), count = page.children.count; var q = try s.points(of: a); q.net.points[2].at += V(9, 9); let (st, out) = try s.setPoints([(a, Settled(q))], without: [c]); check("the empty one goes", page.children.count == count - 1 && out.count == 1 && !page.children.contains { $0 === c })
    let back = s.revert(st, g.archive); check("it comes back in the same step", state() == was); steps.append(s.revert(s.revert(back, g.archive), g.archive)); if state() != was { check("state after redo", false) } }
  while let k = steps.last, steps.count > 2 { _ = k; steps.removeLast() }

  // Simpler, and moved outward, each by itself
  var w1: Node!, w2: Node!, open: Node!
  steps.append(try s.recorded { let many = (0..<80).map { i in let t = Float(i) / 80 * 2 * .pi; return V(50 + 50 * cos(t), 50 + 50 * sin(t)) }; w1 = try make(ring(many), page, "Round", at: CGPoint(x: 900, y: 0)); w2 = try make(ring(many), f, "Round inside", turn: 20, at: CGPoint(x: 100, y: 100))
    open = try make(line([V(0, 0), V(40, 10), V(80, 0)]), page, "Open", at: CGPoint(x: 900, y: 300)) })
  do { let was = state(), box = [w1.pageFrame, w2.pageFrame], (st, out) = try s.remake([w1, w2], .simplify(0.5)); steps.append(st); let k = try out.map { try s.points(of: $0).net.points.count }; check("both simpler", k.allSatisfy { $0 < 40 && $0 >= 2 }, "\(k)")
    check("in the same place", Swift.zip(out, box).allSatisfy { abs($0.pageFrame.midX - $1.midX) < 1 && abs($0.pageFrame.width - $1.width) < 2 }); let now = state(), back = s.revert(st, g.archive); check("one undo", state() == was); _ = s.revert(back, g.archive); check("and again", state() == now) }
  do { let was = state(), wide = [w1.p.size!.width, w2.p.size!.width], (st, out) = try s.remake([w1, w2], .offset(10, round: false)); steps.append(st); check("both ten larger all round", Swift.zip(out, wide).allSatisfy { abs($0.p.size!.width - $1 - 20) < 0.5 }, "\(out.map { $0.p.size!.width }) \(wide)")
    let back = s.revert(st, g.archive); check("one undo for the offset", state() == was); _ = s.revert(back, g.archive) }
  do { let was = state(), one = try s.remake([w1, w2, a], .offset(-55, round: false)); check("those of which nothing is left stay", state() != was && one.1.count == 3 && one.1[2] === a, "\(one.1.count)"); steps.append(one.0) }
  do { let was = state(); var no = false; do { _ = try s.remake([a, b], .offset(-500, round: false)) } catch { no = true }; check("nothing left of any of them is refused", no && state() == was); no = false; do { _ = try s.remake([Node](), .simplify(0.5)) } catch { no = true }; check("no layer is refused", no) }

  // One cut through three, one of them turned, and one that is missed
  do { var l: [Node] = []; steps.append(try s.recorded { for i in 0..<3 { l.append(try make(square, page, "Cut \(i)", at: CGPoint(x: 1500 + CGFloat(i) * 200, y: 0))) }; try s.edit(l[1], .transform(CGAffineTransform(a: cos(0.8), b: sin(0.8), c: -sin(0.8), d: cos(0.8), tx: 1770, ty: 0))); l.append(try make(square, page, "Far", at: CGPoint(x: 1500, y: 900))) })
    let was = state(), before = page.children.count, r = try s.cut(l, from: CGPoint(x: 1400, y: 40), to: CGPoint(x: 2200, y: 41))!; steps.append(r.step); check("three parts come loose", r.loose.count == 3 && page.children.count == before + 3, "\(r.loose.count)"); check("the missed one stays", r.left.count == 4 && r.left[3] === l[3])
    check("each part has its name", r.loose.allSatisfy { $0.p.name?.hasPrefix("Cut") == true }, "\(r.loose.map { $0.p.name ?? "" })"); let now = state(), back = s.revert(r.step, g.archive); check("one undo joins them all", state() == was); _ = s.revert(back, g.archive); check("cut again", state() == now)
    let miss = try s.cut(l, from: CGPoint(x: 1400, y: 5000), to: CGPoint(x: 2200, y: 5000)); check("a line through none", miss == nil && state() == now) }

  // Written and opened again
  try s.export(from: g.archive, to: v); let e = try Engine(v), p2 = try e.scene.page(0); defer { e.stop() }
  func same(_ x: Node, _ y: Node) throws -> Bool { let p = try s.shape(x.index)?.net, q = try e.scene.shape(y.index)?.net; guard x.p.type == y.p.type, x.p.name == y.p.name, close(x.pageFrame.origin, y.pageFrame.origin), p == q, x.children.count == y.children.count else { return false }; return try Swift.zip(x.children, y.children).allSatisfy { try same($0, $1) } }
  check("as many layers", page.children.count == p2.children.count); for (x, y) in Swift.zip(page.children, p2.children) { let same = try same(x, y); check("\(x.p.name ?? "") opens the same", same) }
  try NetworkCheck.survey(e.scene, e.archive, quiet: true) { check("outline fits the points", $0 < 0.02, "\($0) \($1)") }
  for st in steps.reversed() { _ = s.revert(st, g.archive) }; check("all undone", page.children.isEmpty && !s.doc.hasChanges, "\(page.children.count) layers left")
  print(ok, "passed,", bad, "failed"); return bad == 0
}
