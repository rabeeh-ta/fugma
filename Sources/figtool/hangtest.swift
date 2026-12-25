import Foundation
import CoreGraphics
import FigCodec

/// figtool folder hangtest : quotation marks, bullets and numbers that stand outside the box of a text.
func hangTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("hang.fig"), v = dir.appendingPathComponent("hang-out.fig"); defer { for x in [u, v] { try? fm.removeItem(at: x) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p
  func text(_ t: String, box: CGFloat? = nil, align: Int = 0) throws -> Node {
    var m = TextModel(); m.base.family = "Inter"; m.base.style = "Regular"; m.base.size = 100; m.autoSize = 1; m.replace(0..<0, with: t, style: 0); var n: Node!; _ = try s.recorded { n = try s.createText(m, in: p, at: .zero) }
    if let box { _ = try set(n, .autoSize(2)); _ = try s.change([(n, [.resize(CGSize(width: box, height: n.p.size!.height))])]); _ = try set(n, .alignH(align)) }; return n }
  func set(_ n: Node, _ c: TextChange, _ r: Range<Int>? = nil) throws -> Step { try s.changeText(n) { k in var m = try k.textModel(n); try k.restyle(&m, r, c); try k.write(n, m) } }
  func xs(_ n: Node) -> [CGFloat] { (n.p.glyphs ?? []).map(\.position.x) }; func wide(_ n: Node) -> CGFloat { n.p.size!.width }; func near(_ a: CGFloat, _ b: CGFloat, _ d: CGFloat = 0.1) -> Bool { abs(a - b) <= d }

  // A mark at the start moves out by its own width, and the box gets that much narrower
  let one = try text("\u{201C}Hello\u{201D}"), a = xs(one), w = wide(one), mark = a[1] - a[0], step = try set(one, .hangMarks(true)), b = xs(one)
  check("the mark stands outside", near(b[0], -mark), "\(b) \(mark)"); check("the words start at the edge", near(b[1], 0), "\(b)"); check("the box is as wide as the rest", near(wide(one), w - mark, 1.01), "\(wide(one)) \(w) \(mark)")
  check("it says so", try s.textModel(one).hangsMarks); check("what is redrawn has the mark", one.extent.minX <= b[0] - 30, "\(one.extent)")
  _ = s.revert(step, g.archive); check("undo", xs(one) == a && wide(one) == w && one.p.hangs != true); _ = try set(one, .hangMarks(true)); _ = try set(one, .hangMarks(false)); check("off again", xs(one) == a && wide(one) == w)
  for t in ["(so)", "\"so\"", "'so'", "\u{AB}so\u{BB}", "\u{201E}so\u{201D}", "[so]"] { let n = try text(t); _ = try set(n, .hangMarks(true)); check("hangs: \(t)", xs(n)[0] < -5 && near(xs(n)[1], 0), "\(xs(n))") }
  for t in ["so", "-so", "\u{201C}", "\u{2014}so", "so \u{201C}so"] { let n = try text(t), was = xs(n); _ = try set(n, .hangMarks(true)); check("stays: \(t)", xs(n) == was, "\(xs(n))") }
  let pair = try text("\u{201C}\u{2018}so"); _ = try set(pair, .hangMarks(true)); check("two marks in a row", near(xs(pair)[2], 0) && xs(pair)[0] < xs(pair)[1], "\(xs(pair))")
  let two = try text("\u{201C}One\nand \u{201C}two\n\u{201C}three"); _ = try set(two, .hangMarks(true)); let q = xs(two); check("every paragraph, and only its start", q[0] < -5 && near(q[1], 0) && q.filter { $0 < -5 }.count == 2, "\(q)")

  // A box of its own width: where lines break and how they stand
  let left = try text("\u{201C}Hello", box: 600); _ = try set(left, .hangMarks(true)); check("in a box", near(xs(left)[1], 0) && wide(left) == 600, "\(xs(left))")
  let right = try text("\u{201C}Hello", box: 600, align: 2), r0 = xs(right); _ = try set(right, .hangMarks(true)); check("nothing changes on the right", Swift.zip(xs(right), r0).allSatisfy { near($0, $1) }, "\(xs(right)) \(r0)")
  let mid = try text("\u{201C}Hello", box: 600, align: 1), m0 = xs(mid); _ = try set(mid, .hangMarks(true)); check("centered without the mark", near(xs(mid)[1], m0[1] - mark / 2, 0.5), "\(xs(mid)) \(m0)")
  let tight = try text("\u{201C}Hello", box: w - mark - (a[7 - 1] - a[6 - 1]) + 1); let lines = try TextLayout(s.textModel(tight))!.lines.count; _ = try set(tight, .hangMarks(true)); check("room for one more letter", try TextLayout(s.textModel(tight))!.lines.count <= lines)

  // Lists
  let list = try text("One\nTwo\nThree"); _ = try set(list, .list(2)); _ = try set(list, .indent(1), 4..<5); let l0 = try TextLayout(s.textModel(list))!.lines.map(\.x), wasWide = wide(list), k = try set(list, .hangList(true)), l1 = try TextLayout(s.textModel(list))!.lines.map(\.x)
  check("the words of a list start at the edge", near(l1[0], 0) && near(l1[2], 0), "\(l0) \(l1)"); check("a deeper item keeps its distance", near(l1[1], l0[1] - l0[0]), "\(l0) \(l1)"); check("bullets stand outside", (xs(list).min() ?? 0) < -30, "\(xs(list))")
  check("the box is narrower", near(wide(list), wasWide - l0[0], 1.01), "\(wide(list)) \(wasWide) \(l0[0])"); check("redrawn as far as the bullets", list.extent.minX <= (xs(list).min() ?? 0) - 30)
  _ = s.revert(k, g.archive); check("undo of a list", try TextLayout(s.textModel(list))!.lines.map(\.x) == l0 && wide(list) == wasWide); _ = try set(list, .hangList(true)); _ = try set(list, .list(1)); check("numbers too", (xs(list).min() ?? 0) < -30)
  let both = try text("\u{201C}One"); _ = try set(both, .hangMarks(true)); _ = try set(both, .list(2)); let bx = try TextLayout(s.textModel(both))!.lines[0].x; check("in a list a mark stays with its words", near(bx, 150, 0.1), "\(bx)")

  // Letters written afterwards, and a saved file
  _ = try s.changeText(one) { k in var m = try k.textModel(one); try k.restyle(&m, nil, .hangMarks(true)); m.replace(1..<2, with: "J", style: 0); try k.write(one, m) }; check("other words, still outside", near(xs(one)[1], 0) && xs(one)[0] < -5)
  try s.export(from: g.archive, to: v); let e = try Engine(v), o = try e.scene.page(0); defer { e.stop() }; e.scene.shown = o; let x = o.children.first { $0.p.text?.contains("Jello") == true }!
  check("opened again", try e.scene.textModel(x).hangsMarks && xs(x) == xs(one) && x.p.hangs == true, "\(xs(x))"); check("and its area", x.extent.minX <= xs(x)[0] - 30)

  // Part of a text style
  let quote = try s.newStyle("Quote", from: one, .text).1, other = try text("\u{201C}Other"); _ = try s.wear([other], .text, quote); func worn() -> Bool { if case .one(let x)? = s.styleUses(other)[.text] { return x.id == quote.id }; return false }; let has = try s.textModel(other).hangsMarks; check("a text style has it", has && xs(other)[0] < -5, "\(xs(other))")
  check("in use", worn()); _ = try set(other, .hangMarks(false))
  let own = try !s.textModel(other).hangsMarks; check("a change of its own lets go of the style", own && !worn())
  print("hangtest: \(ok) checks passed, \(bad) failed"); return withExtendedLifetime((g, o)) { bad == 0 } }
