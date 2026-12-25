import Foundation
import CoreGraphics
import FigCodec

/// figtool folder stretchtest : another size for turned and flipped layers, lines, and groups with everything in them.
func stretchTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("stretch.fig"), out = dir.appendingPathComponent("stretch2.fig"); defer { try? fm.removeItem(at: u); try? fm.removeItem(at: out) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p
  func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
  func near(_ a: CGRect, _ b: CGRect, _ d: CGFloat = 0.02) -> Bool { abs(a.minX - b.minX) < d && abs(a.minY - b.minY) < d && abs(a.width - b.width) < d && abs(a.height - b.height) < d }
  func near(_ a: CGPoint, _ b: CGPoint, _ d: CGFloat = 0.02) -> Bool { abs(a.x - b.x) < d && abs(a.y - b.y) < d }
  func box(_ name: String, _ f: CGRect, in home: Node, type: String = "ROUNDED_RECTANGLE") throws -> Node { try s.create(type, name: name, in: home, frame: f) }
  /// Turned about its own middle.
  func turned(_ n: Node, _ deg: CGFloat, flip: Bool = false) throws -> Node {
    let z = n.p.size!, t = n.p.transform!, m = CGPoint(x: z.width / 2, y: z.height / 2).applying(t); var q = CGAffineTransform(rotationAngle: deg * .pi / 180); if flip { q = CGAffineTransform(scaleX: -1, y: 1).concatenating(q) }
    let o = CGPoint(x: z.width / 2, y: z.height / 2).applying(q); q.tx = m.x - o.x; q.ty = m.y - o.y; _ = try s.change([(n, [.transform(q)])]); return n }
  func top(_ n: Node) -> CGPoint { CGPoint.zero.applying(n.toPage) }
  /// Changes, looks, takes it back and does it again.
  func does(_ w: String, _ n: Node, _ e: [Edit], _ look: (Node) -> Void) throws {
    let old = try s.digest(s.layer(n.index)), step = try s.change([(n, e)]); look(n)
    let after = try s.digest(s.layer(n.index)), back = s.revert(step, g.archive); check("\(w): one undo", try s.digest(s.layer(n.index)) == old); let more = s.revert(back, g.archive); check("\(w): and again", try s.digest(s.layer(n.index)) == after); _ = s.revert(more, g.archive); check("\(w): back at the start", try s.digest(s.layer(n.index)) == old) }

  // The sum on its own
  let q = Scene.stretched(CGAffineTransform(rotationAngle: .pi / 2).concatenating(CGAffineTransform(translationX: 50, y: 10)), CGSize(width: 40, height: 20), from: r(0, 0, 100, 100), to: r(0, 0, 200, 100))
  check("a quarter turn: its height follows the width", abs(q.size.width - 40) < 0.01 && abs(q.size.height - 40) < 0.01, "\(q.size)"); let even = Scene.stretched(CGAffineTransform(rotationAngle: 0.5).translatedBy(x: 9, y: 4), CGSize(width: 40, height: 20), from: r(0, 0, 100, 50), to: r(0, 0, 300, 150))
  check("the same on both sides: as if scaled", abs(even.size.width - 120) < 0.01 && abs(even.size.height - 60) < 0.01 && near(CGPoint.zero.applying(even.at), { let o = CGPoint.zero.applying(CGAffineTransform(rotationAngle: 0.5).translatedBy(x: 9, y: 4)); return CGPoint(x: o.x * 3, y: o.y * 3) }()))
  check("straight or not", Scene.straight(CGAffineTransform(translationX: 4, y: 5)) && !Scene.straight(CGAffineTransform(rotationAngle: 0.1)) && !Scene.straight(CGAffineTransform(scaleX: -1, y: 1)))

  // Turned, flipped, a line
  let lean = try turned(try box("Lean", r(0, 0, 100, 60), in: p), 30), at = top(lean)
  try does("turned", lean, [.resize(CGSize(width: 160, height: 60))]) { n in check("turned: wider along its own side", n.p.size == CGSize(width: 160, height: 60) && near(top(n), at) && abs(atan2(n.toPage.b, n.toPage.a) - .pi / 6) < 1e-4, "\(n.p.size ?? .zero) \(top(n))") }
  let wide = try s.create("FRAME", name: "Leaning frame", in: p, frame: r(400, 0, 200, 100)); let pin = try box("In it", r(20, 20, 160, 60), in: wide); _ = try s.change([(pin, [.flow(.hold(across: 3, down: nil))])]); let wf = try turned(wide, 45)
  try does("a turned frame", wf, [.resize(CGSize(width: 300, height: 100))]) { n in check("a turned frame: what is pinned follows", n.children.first?.p.size == CGSize(width: 260, height: 60), "\(n.children.first?.p.size ?? .zero)") }
  let flipped = try turned(try box("Flipped", r(0, 300, 80, 40), in: p), 0, flip: true), fa = top(flipped)
  try does("flipped", flipped, [.resize(CGSize(width: 120, height: 40))]) { n in check("flipped: grows to the other side", near(n.pageFrame, r(-40, 300, 120, 40)) && near(top(n), fa), "\(n.pageFrame)") }
  let line = try box("Line", r(300, 300, 100, 0), in: p, type: "LINE"); let l2 = try turned(line, 20), la = top(l2)
  try does("a line", l2, [.resize(CGSize(width: 250, height: 0))]) { n in check("a line: longer, same angle", n.p.size?.width == 250 && (n.p.size?.height ?? 1) == 0 && near(top(n), la), "\(n.p.size ?? .zero)") }

  // Groups
  let a = try box("A", r(1000, 0, 100, 50), in: p), b = try turned(try box("B", r(1100, 100, 100, 100), in: p, type: "ELLIPSE"), 30); var m = TextModel(); m.base.size = 14; m.autoSize = 1; m.replace(0..<0, with: "Words here", style: 0); let t = try s.createText(m, in: p, at: CGPoint(x: 1000, y: 150))
  let c = try box("C", r(1040, 60, 20, 20), in: p), d = try box("D", r(1070, 60, 20, 20), in: p), inner = try s.group([c, d], frame: false).1; let group = try s.group([a, b, t, inner], frame: false).1, f = group.pageFrame; check("a group", group.isGroup && group.children.count == 4 && group.children.contains { $0.isGroup }, "\(group.children.map { $0.p.name ?? "" })")
  func kid(_ n: Node, _ name: String) -> Node? { for k in n.children { if k.p.name == name { return k }; if let x = kid(k, name) { return x } }; return nil }
  func whole(_ n: Node) -> CGRect { n.children.reduce(CGRect.null) { $0.union($1.isGroup ? whole($1) : $1.pageFrame) } }
  func grown(_ x: CGRect, _ kx: CGFloat, _ ky: CGFloat) -> CGRect { r(f.minX + (x.minX - f.minX) * kx, f.minY + (x.minY - f.minY) * ky, x.width * kx, x.height * ky) }
  let was = ["A", "B", "C", "D"].map { kid(group, $0)!.pageFrame }, font = t.p.fontSize, words = t.p.size!.width
  try does("a group twice as large", group, [.resize(CGSize(width: f.width * 2, height: f.height * 2))]) { n in
    for (i, k) in ["A", "B", "C", "D"].enumerated() { let now = kid(n, k)!.pageFrame; check("a group twice as large: \(k)", near(now, grown(was[i], 2, 2), 0.1), "\(now) \(grown(was[i], 2, 2))") }
    check("a group: as large as its layers", near(n.pageFrame, whole(n), 0.1), "\(n.pageFrame) \(whole(n))"); let i = n.children.first { $0.isGroup }!; check("the one in it too", near(i.pageFrame, whole(i), 0.05) && near(i.pageFrame, grown(r(1040, 60, 50, 20), 2, 2), 0.1), "\(i.pageFrame)")
    let w = n.children.first { $0.p.type == "TEXT" }!; check("its text keeps its letters and gets a wider box", w.p.fontSize == font && abs((w.p.size?.width ?? 0) - words * 2) < 1.1, "\(w.p.size ?? .zero) \(words)") }
  try does("a group wider only", group, [.resize(CGSize(width: f.width * 1.5, height: f.height))]) { n in
    for (i, k) in ["A", "C", "D"].enumerated() { let now = kid(n, k)!.pageFrame; check("a group wider only: \(k)", near(now, grown(was[[0, 2, 3][i]], 1.5, 1), 0.1), "\(now)") }
    let e = kid(n, "B")!; check("the turned one keeps its angle and its middle", abs(atan2(e.toPage.b, e.toPage.a) - .pi / 6) < 1e-4 && near(CGPoint(x: e.pageFrame.midX, y: e.pageFrame.midY), CGPoint(x: grown(was[1], 1.5, 1).midX, y: was[1].midY), 0.1), "\(e.pageFrame)"); check("a group wider only: as large as its layers", near(n.pageFrame, whole(n), 0.1)) }
  try does("a group with its place", group, [.move(CGPoint(x: f.minX - 40, y: f.minY)), .resize(CGSize(width: f.width + 40, height: f.height))]) { n in check("a group from its left side", abs(n.pageFrame.maxX - f.maxX) < 0.01 && abs(kid(n, "A")!.pageFrame.minX - n.pageFrame.minX) < 0.01, "\(n.pageFrame) \(f)") }
  let g3 = try turned(group, 15), ga = top(g3); try does("a turned group", g3, [.resize(CGSize(width: f.width * 2, height: f.height * 2))]) { n in check("a turned group: twice as large from its corner", near(top(n), ga, 0.6) && abs((n.p.size?.width ?? 0) - f.width * 2) < 1.2, "\(top(n)) \(ga) \(n.p.size ?? .zero)") }

  // Saved
  _ = try s.change([(g3, [.resize(CGSize(width: f.width * 1.25, height: f.height * 1.25))]), (l2, [.resize(CGSize(width: 180, height: 0))])]); let now = [kid(p, g3.p.name ?? ""), kid(p, "Line"), kid(p, "B"), kid(p, "C")].map { $0! }, sizes = now.map { $0.p.size ?? .zero }, places = now.map(top)
  try s.export(from: g.archive, to: out); let e = try Engine(out); defer { e.stop() }; let pe = try e.scene.page(0), l = [kid(pe, g3.p.name ?? ""), kid(pe, "Line"), kid(pe, "B"), kid(pe, "C")]
  for (i, n) in l.enumerated() { let w: CGFloat = n?.p.size?.width ?? 0, at: CGPoint = n.map(top) ?? .zero; check("saved \(i)", abs(w - sizes[i].width) < 0.01 && near(at, places[i]), "\(w) \(sizes[i]) \(at) \(places[i])") }
  print("stretchtest \(ok) right, \(bad) wrong"); return withExtendedLifetime((g, e)) { bad == 0 }
}
