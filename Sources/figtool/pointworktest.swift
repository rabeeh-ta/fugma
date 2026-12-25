import Foundation
import CoreGraphics
import FigCodec
import simd

/// figtool folder pointworktest : several points changed as one box; in turned and flipped frames, undone, written and opened again, and looked at as pixels.
func pointWorkTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  typealias V = SIMD2<Float>; func near(_ a: V, _ b: V, _ e: Float = 0.01) -> Bool { simd_length(a - b) <= e }; func close(_ a: CGPoint, _ b: CGPoint, _ e: CGFloat = 0.05) -> Bool { hypot(a.x - b.x, a.y - b.y) <= e }
  func alike(_ a: CGRect, _ b: CGRect, _ e: CGFloat = 0.001) -> Bool { abs(a.minX - b.minX) <= e && abs(a.minY - b.minY) <= e && abs(a.width - b.width) <= e && abs(a.height - b.height) <= e }
  func net(_ p: [V], _ l: [(Int, Int)]) -> Network { var n = Network(); n.points = p.map { .init(at: $0) }; for (a, b) in l { n.connect(a, b) }; return n }

  // The chosen points and their own handles go, everything else stays
  do { var a = net([V(0, 0), V(100, 0), V(100, 100), V(0, 100)], [(0, 1), (1, 2), (2, 3), (3, 0)]); a.bend([0, 1, 2, 3], true); let was = a; a.transform([1, 2], by: BoxPull.stretch(CGRect(x: 100, y: 0, width: 0, height: 100), CGPoint(x: 0.5, y: 1), to: CGPoint(x: 100, y: 200)))
    check("the chosen points go", a.points.map(\.at) == [V(0, 0), V(100, 0), V(100, 200), V(0, 100)], "\(a.points)"); check("handles of the others stay", a.pieces[0].out == was.pieces[0].out && a.pieces[2].into == was.pieces[2].into && a.pieces[3] == was.pieces[3], "\(a.pieces)")
    check("their own are stretched", near(a.pieces[0].into, was.pieces[0].into * V(1, 2)) && near(a.pieces[1].out, was.pieces[1].out * V(1, 2)) && near(a.pieces[2].out, was.pieces[2].out * V(1, 2)), "\(a.pieces)"); check("regions stay", a.areas == was.areas)
    check("both sides still in one line", abs(simd_dot(simd_normalize(a.pieces[1].into), simd_normalize(a.pieces[2].out)) + 1) < 1e-4); a = was; a.transform([], by: .init(scaleX: 3, y: 3)); a.transform([9], by: .init(scaleX: 3, y: 3)); check("nothing for no points", a == was)
    a.transform([0, 1, 2, 3], by: .init(translationX: 5, y: 7)); var all = was; all.transform(CGAffineTransform(translationX: 5, y: 7)); check("all of them, as the whole", a == all) }
  do { let a = net([V(10, 20), V(40, 20), V(25, 80)], [(0, 1), (1, 2)]); check("the box around some", a.box(of: [0, 1]) == CGRect(x: 10, y: 20, width: 30, height: 0) && a.box(of: [0, 2]) == CGRect(x: 10, y: 20, width: 15, height: 60) && a.box(of: []) == nil && a.box(of: [7]) == nil)
    check("seen from elsewhere", alike(a.box(of: [0, 1, 2], CGAffineTransform(scaleX: -2, y: 1))!, CGRect(x: -80, y: 20, width: 60, height: 60))) }
  // Pulling at the box
  do { let r = CGRect(x: 10, y: 20, width: 40, height: 80); func go(_ x: CGFloat, _ y: CGFloat, _ to: CGPoint, even: Bool = false, middle: Bool = false) -> CGRect { r.applying(BoxPull.stretch(r, CGPoint(x: x, y: y), to: to, even: even, middle: middle)) }
    check("a corner", alike(go(1, 1, CGPoint(x: 70, y: 60)), CGRect(x: 10, y: 20, width: 60, height: 40))); check("the first corner", alike(go(0, 0, CGPoint(x: 0, y: 0)), CGRect(x: 0, y: 0, width: 50, height: 100))); check("a side only one way", alike(go(1, 0.5, CGPoint(x: 90, y: 500)), CGRect(x: 10, y: 20, width: 80, height: 80)))
    check("from the middle", alike(go(1, 0.5, CGPoint(x: 60, y: 0), middle: true), CGRect(x: 0, y: 20, width: 60, height: 80))); check("a corner in proportion", alike(go(1, 1, CGPoint(x: 90, y: 110), even: true), CGRect(x: 10, y: 20, width: 80, height: 160)))
    check("a side in proportion", alike(go(0.5, 1, CGPoint(x: 0, y: 60), even: true), CGRect(x: 20, y: 20, width: 20, height: 40))); check("both", alike(go(0, 0, CGPoint(x: 20, y: 40), even: true, middle: true), CGRect(x: 20, y: 40, width: 20, height: 40), 0.01), "\(go(0, 0, CGPoint(x: 20, y: 40), even: true, middle: true))")
    let over = BoxPull.stretch(r, CGPoint(x: 1, y: 0.5), to: CGPoint(x: -30, y: 0)); check("pulled over the other side it is mirrored", over.a == -1 && over.d == 1 && alike(r.applying(over), CGRect(x: -30, y: 20, width: 40, height: 80)))
    let line = CGRect(x: 0, y: 50, width: 100, height: 0); check("a flat box stays flat", BoxPull.stretch(line, CGPoint(x: 1, y: 1), to: CGPoint(x: 200, y: 90)) == CGAffineTransform(a: 2, b: 0, c: 0, d: 1, tx: 0, ty: 0)); check("in proportion too", BoxPull.stretch(line, CGPoint(x: 1, y: 1), to: CGPoint(x: 200, y: 90), even: true).a == 2)
    check("a quarter turn", BoxPull.turn(about: .zero, from: CGPoint(x: 10, y: 0), to: CGPoint(x: 0.3, y: 25)) == 89 && BoxPull.turn(about: .zero, from: CGPoint(x: 10, y: 0), to: CGPoint(x: 0.3, y: 25), steps: true) == 90)
    check("the short way round", BoxPull.turn(about: .zero, from: CGPoint(x: -10, y: -1), to: CGPoint(x: -10, y: 1)) == -11, "\(BoxPull.turn(about: .zero, from: CGPoint(x: -10, y: -1), to: CGPoint(x: -10, y: 1)))"); check("turned about a place", close(CGPoint(x: 20, y: 10).applying(BoxPull.turned(90, about: CGPoint(x: 10, y: 10))), CGPoint(x: 10, y: 20))) }

  // In a file
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("points.fig"), v = dir.appendingPathComponent("points-out.fig"); defer { for x in [u, v] { try? fm.removeItem(at: x) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, page = try s.page(0); defer { g.stop() }; s.shown = page; var steps: [Step] = [], made: [(String, Node)] = []
  func state() -> String { func go(_ n: Node) -> String { "\(n.p.type ?? "") \(n.p.name ?? "") \(n.pageFrame) \(s.covered(n).boundingBoxOfPath) \((try? s.shape(n.index)).flatMap { $0 }.map { "\($0.net) \($0.net.points.indices.map($0.mirror(of:)))" } ?? "")\n" + n.children.map(go).joined() }; return page.children.map(go).joined() }
  /// What shows at places on the page, as red, green, blue.
  func seen(_ l: [CGPoint], _ r: CGRect) -> [[Int]] {
    let done = DispatchSemaphore(value: 0); nonisolated(unsafe) var out: CGImage?; g.tile(page, r, scale: 1, live: { true }) { t in if case .final(let i) = t { out = i; done.signal() } }; _ = done.wait(timeout: .now() + 20); guard let i = out else { return [] }
    let w = i.width, h = i.height; var d = [UInt8](repeating: 0, count: w * h * 4); d.withUnsafeMutableBytes { b in CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h)) }
    return l.map { p in let x = Int((p.x - r.minX) * CGFloat(w) / r.width), y = Int((p.y - r.minY) * CGFloat(h) / r.height); guard x >= 0, y >= 0, x < w, y < h else { return [] }; let k = (y * w + x) * 4; return [Int(d[k]), Int(d[k + 1]), Int(d[k + 2])] } }
  func red(_ c: [Int]) -> Bool { c.count == 3 && c[0] > 200 && c[1] < 60 }
  func spots(_ n: Node) throws -> [CGPoint] { try s.points(of: n).net.points.map { CGPoint(x: CGFloat($0.at.x), y: CGFloat($0.at.y)).applying(n.toPage) } }
  let angle = CGFloat.pi / 5, turns: [(String, CGAffineTransform)] = [("plain", .identity), ("turned", .init(a: cos(angle), b: sin(angle), c: -sin(angle), d: cos(angle), tx: 900, ty: 0)), ("flipped", .init(a: -1, b: 0, c: 0, d: 1, tx: 1700, ty: 0))]
  for (name, t) in turns { var f: Node!, n: Node!
    steps.append(try s.recorded { f = try s.create("FRAME", name: name, in: page, frame: CGRect(x: 0, y: 0, width: 400, height: 400)) }); if t != .identity { steps.append(try s.change([(f, [.transform(t)])])) }
    var q = Shape(); q.look.weight = 2; q.net = net([V(50, 50), V(250, 50), V(250, 250), V(50, 250)], [(0, 1), (1, 2), (2, 3), (3, 0)]); steps.append(try s.recorded { n = try s.create(Settled(q), in: f) }); steps.append(try s.change([(n, [.fill([1, 0, 0])])])); made.append((name, n))
    let was = state(), first = try spots(n); var x = try s.points(of: n); let b = x.net.box(of: [1, 2], n.toPage)!, turned = BoxPull.turned(30, about: CGPoint(x: b.midX, y: b.midY)); x.net.transform([1, 2], by: n.toPage.concatenating(turned).concatenating(n.toPage.inverted()))
    let st = try s.setPoints(n, Settled(x)).0; steps.append(st); let new = try spots(n); check("\(name): two points turn on the page", close(new[1], first[1].applying(turned)) && close(new[2], first[2].applying(turned)), "\(new)"); check("\(name): the others stay", close(new[0], first[0]) && close(new[3], first[3]), "\(new)")
    // Halfway between a point and where it was before: filled now, or not any more.
    let mid = CGPoint(x: (first[0].x + new[1].x) / 2, y: (first[0].y + new[1].y) / 2), c = CGPoint(x: new.map(\.x).reduce(0, +) / 4, y: new.map(\.y).reduce(0, +) / 4), inside = CGPoint(x: mid.x + (c.x - mid.x) * 0.1, y: mid.y + (c.y - mid.y) * 0.1), outside = CGPoint(x: mid.x - (c.x - mid.x) * 0.1, y: mid.y - (c.y - mid.y) * 0.1)
    let look = seen([inside, outside, c], f.pageFrame); check("\(name): the picture follows", look.count == 3 && red(look[0]) && !red(look[1]) && red(look[2]), "\(look)")
    let now = state(), back = s.revert(st, g.archive); check("\(name): one undo", state() == was); _ = s.revert(back, g.archive); check("\(name): done again", state() == now) }

  // Written and opened again
  let now = state(); try s.export(from: g.archive, to: v); let e = try Engine(v), p2 = try e.scene.page(0); defer { e.stop() }
  func same(_ a: Node, _ b: Node) throws -> Bool { let x = try s.shape(a.index)?.net, y = try e.scene.shape(b.index)?.net; guard a.p.type == b.p.type, a.p.name == b.p.name, close(a.pageFrame.origin, b.pageFrame.origin, 0.01), x == y, a.children.count == b.children.count else { return false }; for (c, d) in Swift.zip(a.children, b.children) { if try !same(c, d) { return false } }; return true }
  check("as many layers", page.children.count == p2.children.count); for (a, b) in Swift.zip(page.children, p2.children) { let same = try same(a, b); check("\(a.p.name ?? "") opens the same", same) }
  try NetworkCheck.survey(e.scene, e.archive, quiet: true) { check("outline fits the points", $0 < 0.02, "\($0) \($1)") }
  for st in steps.reversed() { _ = s.revert(st, g.archive) }; check("all undone", page.children.isEmpty && !s.doc.hasChanges, "\(page.children.count) layers left"); _ = now
  print(ok, "passed,", bad, "failed"); return bad == 0
}
