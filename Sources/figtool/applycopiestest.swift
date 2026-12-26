import Foundation
import CoreGraphics
import ImageIO
import FigCodec

/// figtool folder applycopiestest : repeats made into layers of their own look the same as before, pixel by pixel, and are plain groups; undone, saved and opened again.
func applyCopiesTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("copies.fig"), v = dir.appendingPathComponent("copies-out.fig"); defer { for x in [u, v] { try? fm.removeItem(at: x) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, a = g.archive, p = try s.page(0); defer { g.stop() }; s.shown = p; let j = PartsCheck(s)
  func box(_ r: CGRect, _ c: [CGFloat], _ type: String = "ROUNDED_RECTANGLE") throws -> Node { var n: Node!; _ = try s.recorded { n = try s.create(type, name: type, in: p, frame: r); try s.edit(n, .paint(.fills, .color(0, c))) }; return n }
  func pixels(_ n: Node, _ e: Engine) throws -> [UInt8] { let d = try e.painter.export(n, ExportSpec(.png, .times(1))).data; guard let i = CGImageSourceCreateWithData(d as CFData, nil).flatMap({ CGImageSourceCreateImageAtIndex($0, 0, nil) }) else { return [] }; var b = [UInt8](repeating: 0, count: i.width * i.height * 4)
    b.withUnsafeMutableBytes { m in CGContext(data: m.baseAddress, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)) }; return b }
  /// How many of all pixels differ by more than a trace.
  func apart(_ a: [UInt8], _ b: [UInt8]) -> Int { a.count != b.count ? Int.max : stride(from: 0, to: a.count, by: 4).filter { k in (0..<4).contains { abs(Int(a[k + $0]) - Int(b[k + $0])) > 24 } }.count }
  var x: CGFloat = 0; func at(_ w: CGFloat, _ h: CGFloat) -> CGRect { x += 400; return CGRect(x: x, y: 0, width: w, height: h) }
  let cases: [(String, Int, (inout Copies) -> Void)] = [("a row", 3, { $0.count = 3 }), ("a column", 4, { $0.count = 4; $0.axis = 1 }), ("a circle", 6, { $0.radial = true; $0.count = 6 }), ("a circle with the first on top", 5, { $0.radial = true; $0.count = 5; $0.backwards = true }), ("a row that overlaps, the first on top", 4, { $0.count = 4; $0.backwards = true; $0.step = CGPoint(x: 12, y: 0) })]
  for (w, n, f) in cases {
    let r = at(40, 30), one = try box(r, [1, 0, 0]), two = try box(r.offsetBy(dx: 10, dy: 12), [0, 0, 1], "ELLIPSE"); var c = Copies(); f(&c); let group = try s.repeated([one, two], c, far: c.step.x == 0 ? nil : c.step.x).1, was = try pixels(group, g), frame = group.pageFrame, before = j.bytes()
    let (step, l) = try s.applyCopies([group]); check(w + ": \(n) times two layers", l.count == 1 && group.children.count == n * 2, "\(group.children.count)"); check(w + ": a plain group now", group.isGroup && group.p.copies == nil && group.p.type == "FRAME", group.p.type ?? ""); check(w + ": the first layers are still there", group.children.contains { $0 === one } && group.children.contains { $0 === two })
    let now = try pixels(group, g), d = apart(was, now), z = group.pageFrame; check(w + ": looks the same", d <= was.count / 4 / 200, "\(d) of \(was.count / 4) \(now.count / 4) \(frame) \(z)"); check(w + ": in the same place", abs(z.midX - frame.midX) < 1 && abs(z.midY - frame.midY) < 1 || w.contains("circle"), "\(frame) \(z)")
    let back = s.revert(step, a); check(w + ": undone", j.bytes() == before && group.p.type == "TRANSFORM" && group.children.count == 2, j.apart(before, j.bytes())); _ = s.revert(back, a); check(w + ": and again", group.children.count == n * 2 && group.isGroup) }
  do { let q = try box(at(20, 20), [0, 1, 0]); try { _ = try s.applyCopies([q]); check("a plain layer is refused", false) }() } catch { check("a plain layer is refused", error is Refusal) }
  // Two at once, one of them in a frame with auto layout
  do { var c = Copies(); c.count = 3; let r1 = try s.repeated([box(at(20, 20), [0, 1, 0])], c).1, r2 = try s.repeated([box(at(20, 20), [0, 1, 1])], c).1, home = try s.autoLayout([r2]).1; let q = try s.applyCopies([r1, r2]); check("two at once", q.1.count == 2 && r1.children.count == 3 && r2.children.count == 3 && r2.parent === home, "\(r1.children.count) \(r2.children.count)") }
  let wrong = j.faults(); check("written as in real files", wrong.isEmpty, "\(wrong)"); let tell = { (n: Node) in "\(n.p.type ?? "") \(n.children.count) \(Int(n.pageFrame.width.rounded()))" }, want = p.children.map(tell); try s.export(from: a, to: v); let e = try Engine(v), o = try e.scene.page(0); defer { e.stop() }; e.scene.shown = o; check("opened again", o.children.map(tell) == want, "\(o.children.map(tell)) \(want)")
  print("applycopiestest: \(ok) checks passed, \(bad) failed"); return withExtendedLifetime((g, o)) { bad == 0 } }
