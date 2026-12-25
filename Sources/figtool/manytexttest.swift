import Foundation
import CoreGraphics
import FigCodec

/// figtool folder manytexttest : the same words for several texts at once.
func manyTextTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("many.fig"), v = dir.appendingPathComponent("many-out.fig"); defer { for x in [u, v] { try? fm.removeItem(at: x) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p
  func text(_ t: String, _ size: CGFloat, in f: Node? = nil) throws -> Node { var m = TextModel(); m.base.family = "Inter"; m.base.style = "Regular"; m.base.size = size; m.autoSize = 1; m.replace(0..<0, with: t, style: 0); var n: Node!; _ = try s.recorded { n = try s.createText(m, in: f ?? p, at: .zero) }; return n }
  func say(_ l: [Node], _ t: String) throws -> Step { var o = TextModel(); o.replace(0..<0, with: t, style: 0); return try s.changeTexts(l.map { n in var m = try s.textModel(n); m.take(wordsOf: o); return (n, m) }) }
  func words(_ l: [Node]) throws -> [String] { try l.map { try s.textModel($0).text } }

  // Which letters keep their look
  let mixed = try text("Hello world", 20); _ = try s.changeText(mixed) { k in var m = try k.textModel(mixed); try k.restyle(&m, 6..<11, .size(40)); try k.write(mixed, m) }
  func sizes(_ n: Node) throws -> [CGFloat] { let m = try s.textModel(n); return m.ids.map { m.style($0).size } }
  _ = try say([mixed], "Hello big world"); var z = try sizes(mixed); check("new words look like the ones beside them", z == Array(repeating: 20, count: 10) + Array(repeating: 40, count: 5), "\(z)")
  _ = try say([mixed], "Hello big word"); z = try sizes(mixed); check("a letter less at the end", z.count == 14 && z.suffix(4).allSatisfy { $0 == 40 }, "\(z)"); _ = try say([mixed], ""); let none = try words([mixed]); check("nothing left", none == [""]); _ = try say([mixed], "Back"); let back0 = try words([mixed]); check("and words again", back0 == ["Back"])
  _ = try say([mixed], "aa"); _ = try say([mixed], "aaa"); let a3 = try words([mixed]); check("the same letter once more", a3 == ["aaa"], "\(a3)")

  // Several, each in its own size, one step
  let small = try text("Small", 10), large = try text("Something larger", 60), same = try text("Same", 30), l = [small, large, same]; let before = s.doc.edits, step = try say(l, "Same"); var w = try words(l); check("all say the same", w == ["Same", "Same", "Same"], "\(w)")
  z = try l.map { try sizes($0)[0] }; check("each in its own size", z == [10, 60, 30], "\(z)"); check("the boxes fit", small.p.size!.width < same.p.size!.width && same.p.size!.width < large.p.size!.width)
  let again = s.revert(step, g.archive); w = try words(l); check("one undo", w == ["Small", "Something larger", "Same"], "\(w)"); check("nothing left behind", before.allSatisfy { s.doc.edits[$0.key] == $0.value }); _ = s.revert(again, g.archive); w = try words(l); check("and again", w == ["Same", "Same", "Same"])

  // In auto layout the frames around them follow
  func row() throws -> (Node, Node) { var f: Node!; _ = try s.recorded { f = try s.create("FRAME", name: "Row", in: p, frame: CGRect(x: 0, y: 0, width: 200, height: 60)) }; let t = try text("Go", 20, in: f); _ = try s.change([(f, [.flow(.direction(1))])]); _ = try s.change([(f, [.flow(.size(0, .hug))])]); return (f, t) }
  let one = try row(), two = try row(), w1 = one.0.p.size!.width; let k = try say([one.1, two.1], "Go further than before"); check("both frames grow", one.0.p.size!.width > w1 + 50 && abs(one.0.p.size!.width - two.0.p.size!.width) < 0.01, "\(one.0.p.size!) \(two.0.p.size!)"); _ = s.revert(k, g.archive); check("and back", abs(one.0.p.size!.width - w1) < 0.01)

  // A main component and its copies
  let main = try s.makeComponent([one.0]).1; var copy: Node!; copy = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 0, y: 400)).1; var other: Node!; other = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 0, y: 600)).1
  func inner(_ n: Node) -> Node { n.children[0] }; let c = try say([inner(copy), inner(main)], "Both"); var q = try words([inner(main), inner(copy), inner(other)]); check("the main component and its copies", q == ["Both", "Both", "Both"], "\(q)")
  _ = try say([inner(main)], "Later"); q = try words([inner(main), inner(copy), inner(other)]); check("the copy still follows", q == ["Later", "Later", "Later"], "\(q)"); _ = c
  _ = try say([inner(copy), inner(other)], "Mine"); q = try words([inner(main), inner(copy), inner(other)]); check("only the copies", q == ["Later", "Mine", "Mine"], "\(q)")

  try s.export(from: g.archive, to: v); let e = try Engine(v), o = try e.scene.page(0); defer { e.stop() }; e.scene.shown = o; let n = o.children.filter { $0.p.text == "Same" }.count; check("opened again", n == 3, "\(n)")
  print("manytexttest: \(ok) checks passed, \(bad) failed"); return withExtendedLifetime((g, o)) { bad == 0 } }
