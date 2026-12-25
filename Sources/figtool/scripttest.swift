import Foundation
import CoreGraphics
import FigCodec

/// figtool folder scripttest : small caps, superscript and subscript, and the letters that show what a font can do.
func scriptTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("script.fig"), v = dir.appendingPathComponent("script-out.fig"); defer { for x in [u, v] { try? fm.removeItem(at: x) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p
  func text(_ t: String, _ f: String, _ st: String = "Regular") throws -> Node { var n: Node!; _ = try s.recorded { var m = TextModel(); m.base.family = f; m.base.style = st; m.base.size = 100; m.autoSize = 1; m.replace(0..<0, with: t, style: 0); n = try s.createText(m, in: p, at: .zero) }; return n }
  func set(_ n: Node, _ r: Range<Int>?, _ c: TextChange) throws -> Step { try s.changeText(n) { k in var m = try k.textModel(n); try k.restyle(&m, r, c); try k.write(n, m) } }
  /// How large each glyph is and how high it stands.
  struct Spot { let size: CGFloat, y: CGFloat }; func marks(_ n: Node) -> [Spot] { (n.p.glyphs ?? []).map { Spot(size: $0.size, y: $0.position.y) } }

  // A font without raised letters: smaller ones are made, by its own measures
  let made = try text("abcd", "Arial"), wide = made.p.size!, flat = marks(made); let up = try set(made, 2..<4, .position(2)), a = marks(made)
  guard a.count == 4, let now = made.p.size else { check("four glyphs", false, "\(a)"); return false }
  let sizes: [CGFloat] = a.map(\.size), heights: [CGFloat] = a.map(\.y); let less: Bool = sizes[2] > 30 && sizes[2] < 90; let same: Bool = sizes[3] == sizes[2], higher: Bool = heights[2] < heights[0] - 10, level: Bool = heights[3] == heights[2], narrow: Bool = now.width < wide.width, tall: Bool = now.height == wide.height
  check("two letters are smaller", sizes[0] == 100 && less && same, "\(a)"); check("and higher", higher && level, "\(a)"); check("the text gets narrower, not lower", narrow && tall, "\(now)")
  check("it says so", try s.textModel(made).looks(2..<4).allSatisfy { $0.position == 2 } && s.textModel(made).looks(0..<2).allSatisfy { $0.position == 0 })
  _ = try set(made, 2..<4, .position(1)); let b = marks(made); check("subscript stands lower", b[2].y > b[0].y + 3 && b[2].size < 90, "\(b)")
  _ = try set(made, 2..<3, .position(0)); let c = marks(made); check("one of them back on the line", c[2].size == 100 && c[2].y == c[0].y && c[3].size < 90, "\(c)")
  _ = try set(made, 2..<4, .position(0)); check("all back", Swift.zip(marks(made), flat).allSatisfy { $0.0.size == $0.1.size && $0.0.y == $0.1.y } && made.p.size! == wide); let left = try s.textModel(made); check("nothing left behind", left.looks(0..<4).allSatisfy { var q = $0; q.color = left.base.color; return q == left.base }, "\(left.looks(0..<4)) | \(left.base)"); _ = up
  let step = try set(made, 2..<4, .position(2)); _ = s.revert(step, g.archive); check("undo", marks(made).allSatisfy { $0.size == 100 } && made.p.size! == wide)

  // A font with raised numbers of its own
  let inter = "Inter"; if Fonts.styles(inter).isEmpty { check("Inter is among the test fonts", false) } else {
    let own = try text("x2", inter), was = own.p.size!.width; _ = try set(own, 1..<2, .position(2)); let q = marks(own); check("its own glyph, at full size", q.count == 2 && q[1].size == 100 && q[1].y == q[0].y && own.p.size!.width != was, "\(q) \(own.p.size!.width) \(was)")
    // One letter without such a glyph: then all are made, so that they look alike
    let mix = try text("x2%", inter); _ = try set(mix, 1..<3, .position(2)); let k = marks(mix); let both = k.count == 3 && (k[1].size < 90) == (k[2].size < 90); check("both the same way", both, "\(k)")
    check("samples: numbers for number settings", Fonts.letterings(TextStyle()).contains { $0.tag == "tnum" } && Fonts.sample(of: "tnum", TextStyle()).contains("0123456789"), Fonts.sample(of: "tnum", TextStyle()))
    for t in Fonts.letterings(TextStyle()) { let w = Fonts.sample(of: t.tag, TextStyle()); if w == "Preview" { print("   no letters found for", t.tag, t.name) } } }

  // Small caps
  let caps = try text("Small", inter); _ = try set(caps, nil, .textCase(4)); check("small caps", try s.textModel(caps).base.textCase == 4); let some = try text("Some words", inter); _ = try set(some, 0..<4, .textCase(4)); check("for some letters", try s.textModel(some).looks(0..<4).allSatisfy { $0.textCase == 4 && $0.features["smcp"] == 1 } && s.textModel(some).looks(5..<8).allSatisfy { $0.features["smcp"] == nil })
  _ = try set(caps, nil, .textCase(0)); check("off again", try s.textModel(caps).base.features["smcp"] == nil); _ = try set(caps, nil, .textCase(4))

  // Other settings leave the position alone, and a saved file has all of it
  _ = try set(made, 2..<4, .position(2)); _ = try set(made, nil, .feature("liga", false)); check("a feature leaves it alone", try s.textModel(made).looks(2..<4).allSatisfy { $0.position == 2 }); _ = try set(made, nil, .size(50)); let small = marks(made); check("size changes both", small[0].size == 50 && abs(small[2].size - a[2].size / 2) < 0.01, "\(small)")
  try s.export(from: g.archive, to: v); let e = try Engine(v), q = try e.scene.page(0); defer { e.stop() }; e.scene.shown = q; let x = q.children.first { $0.p.text == "abcd" }!, y = q.children.first { $0.p.text == "Small" }!
  check("opened again", try e.scene.textModel(x).looks(2..<4).allSatisfy { $0.position == 2 } && e.scene.textModel(y).base.textCase == 4); let z = (x.p.glyphs ?? []).map(\.size); check("drawn the same", z == small.map(\.size), "\(z)")
  print("scripttest: \(ok) checks passed, \(bad) failed"); return withExtendedLifetime((g, q)) { bad == 0 } }
