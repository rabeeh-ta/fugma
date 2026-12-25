import Foundation
import CoreGraphics
import FigCodec

/// figtool folder pulltest : the handles that round corners, and those of stars and polygons.
func pullTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("pull.fig"); defer { try? fm.removeItem(at: u) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p
  func shape(_ t: String, _ w: CGFloat, _ h: CGFloat) throws -> Node { var n: Node!; _ = try s.recorded { let f = CGRect(x: 0, y: 0, width: w, height: h); n = t == "STAR" ? try s.create(true, in: p, frame: f) : t == "REGULAR_POLYGON" ? try s.create(false, in: p, frame: f) : try s.create(t, name: t, in: p, frame: f) }; return n }
  func near(_ a: CGFloat, _ b: CGFloat, _ e: CGFloat = 0.01) -> Bool { abs(a - b) < e }; func on(_ c: CornerPull, _ d: CGFloat) -> CGPoint { CGPoint(x: c.corner.x + c.way.x * d, y: c.corner.y + c.way.y * d) }

  let r = try shape("ROUNDED_RECTANGLE", 100, 60), l = s.pulls(r); check("four corners", l.count == 4); guard l.count == 4 else { return false }
  check("half the shorter side at most", l.allSatisfy { near($0.most, 30) }, "\(l.map(\.most))"); check("in the order of the radii", l.map(\.corner) == [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 60), CGPoint(x: 0, y: 60)])
  let rest: CGFloat = 17; let a = l[0].place(0, rest: rest); check("a sharp corner's handle rests inside", near(a.x, 12.02, 0.1) && near(a.y, 12.02, 0.1), "\(a)"); let b = l[2].place(25, rest: rest); check("then it is the middle of the round part", near(b.x, 75) && near(b.y, 35), "\(b)")
  check("not moved, not changed", l.allSatisfy { c in [0, 3, 8, 20, 30].allSatisfy { v in near(c.radius(at: c.place(v, rest: rest), from: v, rest: rest), v) } })
  check("far in: as round as can be", l[1].radius(at: CGPoint(x: 0, y: 200), from: 0, rest: rest) == 30); check("out over the corner: sharp", l[1].radius(at: CGPoint(x: 130, y: -20), from: 20, rest: rest) == 0)
  var last: CGFloat = -1, jumps = 0, back = 0; for i in 0...200 { let v = l[0].radius(at: on(l[0], 17 + CGFloat(i) * 0.25), from: 0, rest: rest); if v < last { back += 1 }; if v > last + 1, last >= 0 { jumps += 1 }; last = v }; check("it grows evenly from rest", jumps == 0 && back == 0 && last == 30, "\(jumps) \(back) \(last)")
  check("later the handle is under the pointer", near(l[0].radius(at: CGPoint(x: 28, y: 28), from: 0, rest: rest), 28)); let odd = try shape("ROUNDED_RECTANGLE", 67, 67); check("an odd size ends at its half", s.pulls(odd)[0].radius(at: CGPoint(x: 60, y: 60), from: 0, rest: rest) == 33.5)

  // Stars and polygons: past `most` nothing changes any more
  for (t, w, h) in [("REGULAR_POLYGON", 100.0, 100.0), ("STAR", 100, 100), ("STAR", 180, 90)] {
    let n = try shape(t, w, h), c = s.pulls(n); check("\(t): the top corner", c.count == 1 && near(c[0].corner.x, w / 2) && near(c[0].corner.y, 0) && near(c[0].way.x, 0) && near(c[0].way.y, 1), "\(c.map(\.corner))"); guard let q = c.first else { continue }
    func box(_ v: CGFloat) throws -> CGRect { _ = try s.change([(n, [.radius(v)])]); return try s.points(of: n).net.fills(CGSize(width: 1, height: 1), s.look(n)).first?.path.boundingBoxOfPath ?? .zero }
    let least = try box(0), some = try box(q.most * 0.8), most = try box(q.most), more = try box(q.most * 2); check("\(t): rounder up to there", most.minY > some.minY + 0.05 && some.minY > least.minY + 0.05, "\(least) \(some) \(most)"); check("\(t): and no further", near(more.minY, most.minY, 0.02), "\(most) \(more)") }
  let z = CGSize(width: 180, height: 120), k = StarPull(z); for n in 3...60 where k.count(at: k.count(n, inset: 12)) != n { check("\(n) points stay \(n)", false, "\(k.count(at: k.count(n, inset: 12)))") }; check("left of the top: as many as can be", k.count(at: CGPoint(x: 80, y: 0)) == 60); check("round the other way: three", k.count(at: CGPoint(x: 20, y: 110)) == 3); check("straight down: three", k.count(at: CGPoint(x: 90, y: 120)) == 3)
  for v in [0.01, 0.38, 0.8, 1] { check("inner points at \(v)", near(k.ratio(at: k.ratio(5, v), 5), v, 0.001)) }; check("not past the middle", k.ratio(at: CGPoint(x: 0, y: 120), 5) == 0.01); check("not past the edge", k.ratio(at: CGPoint(x: 400, y: -300), 5) == 1)
  check("no handles for other layers", s.pulls(try shape("ELLIPSE", 50, 50)).isEmpty && s.pulls(p).isEmpty)
  print("pulltest: \(ok) checks passed, \(bad) failed"); return withExtendedLifetime(g) { bad == 0 } }
