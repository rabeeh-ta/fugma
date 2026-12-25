import Foundation
import CoreGraphics
import FigCodec

/// figtool folder besidetest : a new frame beside another one, with its neighbors and the section around them.
func besideTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("beside.fig"), v = dir.appendingPathComponent("beside-out.fig"); defer { for x in [u, v] { try? fm.removeItem(at: x) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p
  func box(_ name: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat = 100, _ h: CGFloat = 100, in f: Node? = nil, type: String = "FRAME") throws -> Node { var n: Node!; _ = try s.recorded { n = try s.create(type, name: name, in: f ?? p, frame: CGRect(x: x, y: y, width: w, height: h)) }; return n }
  func x(_ n: Node) -> CGFloat { n.p.transform!.tx }; func all(_ l: [Node]) -> [CGFloat] { l.map(x) }

  // A row: the ones on that side move, the others stay
  let a = try box("A", 0, 0), b = try box("B", 140, 0), c = try box("C", 280, 0), far = try box("Below", 140, 400); _ = try box("Inner", 5, 5, 20, 20, in: b)
  let before = s.doc.edits, (step, new) = try s.addBeside(b, left: false, empty: false)
  check("a copy right of it, with the gap of the row", x(new) == 280 && new.p.size == b.p.size && new.p.name == "B" && new.children.count == 1, "\(x(new))"); check("the next one moves over", all([a, b, c, far]) == [0, 140, 420, 140], "\(all([a, b, c, far]))")
  let back = s.revert(step, g.archive); check("one undo", all([a, b, c, far]) == [0, 140, 280, 140] && p.children.count == 4 && before.allSatisfy { s.doc.edits[$0.key] == $0.value }); _ = s.revert(back, g.archive); check("and again", all([a, b, c]) == [0, 140, 420] && p.children.count == 5)
  let (l, first) = try s.addBeside(b, left: true, empty: true); check("on the left the left ones move", x(first) == 0 && all([a, b, c]) == [-140, 140, 420], "\(x(first)) \(all([a, b, c]))"); check("empty, of the same size", first.children.isEmpty && first.p.size == b.p.size && first.p.name?.hasPrefix("Frame") == true, first.p.name ?? ""); _ = s.revert(l, g.archive)

  // Alone, or with enough room
  let lone = try box("Lone", 0, 1000, 300, 200), (_, n1) = try s.addBeside(lone, left: false, empty: true); check("alone: the gap of a duplicate", x(n1) == 400, "\(x(n1))"); let small = try box("Small", 0, 1500), (_, n2) = try s.addBeside(small, left: true, empty: true); check("a small one stands closer", x(n2) == -120, "\(x(n2))")
  let q1 = try box("Q1", 0, 2000), q2 = try box("Q2", 140, 2000), q3 = try box("Q3", 900, 2000); _ = q1; let (_, n3) = try s.addBeside(q2, left: false, empty: true); check("where there is room nothing moves", x(n3) == 280 && x(q3) == 900, "\(x(n3)) \(x(q3))")
  // Something tall behind takes along what stands behind it, and nothing before it
  let t1 = try box("T1", 0, 3000), t2 = try box("T2", 140, 3000, 100, 600), t3 = try box("T3", 280, 3400), t4 = try box("T4", 110, 3400, 20, 100); _ = try s.addBeside(t1, left: false, empty: true); check("a tall one pushes on", all([t2, t3, t4]) == [280, 420, 110], "\(all([t2, t3, t4]))")

  // In a section
  let sec = try box("Section", 1000, 0, 400, 200, type: "SECTION"), s1 = try box("S1", 50, 50, in: sec), s2 = try box("S2", 190, 50, in: sec); let w0 = sec.p.size!.width, (k, s3) = try s.addBeside(s1, left: false, empty: false)
  check("in a section", x(s3) == 190 && x(s2) == 330 && s3.parent === sec, "\(all([s1, s3, s2]))"); check("the section grows by as much", sec.p.size!.width == w0 + 140 && sec.p.size!.height == 200 && x(sec) == 1000, "\(sec.p.size!)"); _ = s.revert(k, g.archive); check("and back", sec.p.size!.width == w0 && x(s2) == 190)
  func onPage(_ n: Node) -> CGFloat { n.pageFrame.minX }; let was = onPage(s1); let (_, s0) = try s.addBeside(s1, left: true, empty: false); check("to the left it grows on the left", onPage(s1) == was && onPage(s0) == was - 140 && x(sec) == 860 && sec.p.size!.width == w0 + 140, "\(onPage(s1)) \(onPage(s0)) \(x(sec)) \(sec.p.size!)")

  // What gets no plus
  check("nothing in a frame", !s.canAddBeside(b.children[0])); check("not a section", !s.canAddBeside(sec)); let rect = try box("R", 0, 4000, type: "ROUNDED_RECTANGLE"); check("not a rectangle", !s.canAddBeside(rect)); let turned = try box("Turned", 0, 5000); _ = try s.change([(turned, [.transform(CGAffineTransform(rotationAngle: 0.3))])]); check("not a turned frame", !s.canAddBeside(turned))
  try s.export(from: g.archive, to: v); let e = try Engine(v), o = try e.scene.page(0); defer { e.stop() }; check("opened again", o.children.count == p.children.count)
  print("besidetest: \(ok) checks passed, \(bad) failed"); return withExtendedLifetime((g, o)) { bad == 0 } }
