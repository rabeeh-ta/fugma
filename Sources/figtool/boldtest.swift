import Foundation
import FigCodec

/// figtool folder boldtest : bold and italic letters over a text style, which stays in place.
func boldTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("bold.fig"), v = dir.appendingPathComponent("bold-out.fig"); defer { for x in [u, v] { try? fm.removeItem(at: x) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p; let family = "Helvetica Neue"
  func text(_ t: String, _ style: String = "Regular") throws -> Node { var n: Node!; _ = try s.recorded { var m = TextModel(); m.base.family = family; m.base.style = style; m.base.size = 20; m.autoSize = 1; m.replace(0..<0, with: t, style: 0); n = try s.createText(m, in: p, at: .zero) }; return n }
  func set(_ n: Node, _ r: Range<Int>?, _ c: TextChange) throws -> Step { try s.changeText(n) { k in var m = try k.textModel(n); try k.restyle(&m, r, c); try k.write(n, m) } }
  /// The faces of a text, letter by letter, as short words.
  func faces(_ q: Scene, _ n: Node) -> String { guard let m = try? q.textModel(n) else { return "?" }; var out: [String] = []; for i in m.chars.indices { let f = m.style(at: i).style; if out.last != f { out.append(f) } }; return out.joined(separator: " ") }
  func styled(_ q: Scene, _ n: Node, _ st: SharedStyle) -> Bool { if case .one(let x)? = q.styleUses(n)[.text] { return x.id == st.id }; return false }
  check("this Mac has the font", Fonts.styles(family).contains { $0.name == "Bold Italic" } && Fonts.styles(family).contains { $0.name == "Medium" }, family)

  // Without a style it is another font, as ever
  let loose = try text("Plain words"); _ = try set(loose, 0..<5, .emphasis(italic: false, on: true)); check("bold without a style", faces(s, loose) == "Bold Regular", faces(s, loose)); _ = try set(loose, nil, .emphasis(italic: true, on: true)); check("all of it slanted", faces(s, loose) == "Bold Italic Italic", faces(s, loose)); _ = try set(loose, nil, .emphasis(italic: false, on: true)); check("all of it bold", faces(s, loose) == "Bold Italic", faces(s, loose))

  let one = try text("Some words here"), body = try s.newStyle("Body", from: one, .text).1; check("the style is in use", styled(s, one, body))
  let step = try set(one, 0..<4, .emphasis(italic: false, on: true)); check("some letters bold", faces(s, one) == "Bold Regular", faces(s, one)); check("the style stays", styled(s, one, body)); check("the size too", try s.textModel(one).looks(nil).allSatisfy { $0.size == 20 })
  let was = one.p.size!.width; _ = s.revert(step, g.archive); check("undo", faces(s, one) == "Regular" && one.p.size!.width < was); _ = try set(one, 0..<4, .emphasis(italic: false, on: true))
  _ = try set(one, 0..<4, .emphasis(italic: true, on: true)); check("slanted as well", faces(s, one) == "Bold Italic Regular", faces(s, one)); _ = try set(one, 0..<4, .decoration(1)); _ = try set(one, 0..<4, .emphasis(italic: false, on: false)); let lined = try s.textModel(one).looks(0..<4).allSatisfy { $0.decoration == 1 }; check("not bold any more, but slanted and underlined", faces(s, one) == "Italic Regular" && lined, faces(s, one))
  _ = try set(one, 0..<4, .emphasis(italic: false, on: true)); check("the style is still there", styled(s, one, body))

  // The style changes: size and family follow, the bold stays
  _ = try s.change(body, .text(.size(30)), first: [one]); s.finishStyles(); check("size follows", try s.textModel(one).looks(nil).allSatisfy { $0.size == 30 } && faces(s, one) == "Bold Italic Regular", faces(s, one))
  _ = try s.change(body, .text(.font("Arial", "Regular")), first: [one]); s.finishStyles(); check("family follows", try s.textModel(one).looks(nil).allSatisfy { $0.family == "Arial" } && faces(s, one) == "Bold Italic Regular", faces(s, one))
  _ = try s.change(body, .text(.font(family, "Medium")), first: [one]); s.finishStyles(); check("weight of the rest follows", faces(s, one) == "Bold Italic Medium", faces(s, one))
  // Another style on the whole text
  let other = try text("Other", "Light"), light = try s.newStyle("Light", from: other, .text).1; let swap = try s.wear([one], .text, light); check("another style keeps the bold", faces(s, one) == "Bold Italic Light" && styled(s, one, light), faces(s, one)); _ = s.revert(swap, g.archive)

  // Off and on until nothing is left of it
  _ = try set(one, 0..<4, .decoration(0)); _ = try set(one, 0..<4, .emphasis(italic: true, on: false)); _ = try set(one, 0..<4, .emphasis(italic: false, on: false)); check("back to the style", faces(s, one) == "Medium", faces(s, one)); let left = try Set(s.textModel(one).ids); check("with nothing left behind", left == [0], "\(left)")
  // A style that is bold itself
  let head = try text("Heading words", "Bold"), title = try s.newStyle("Title", from: head, .text).1; _ = try set(head, 0..<7, .emphasis(italic: false, on: false)); check("less than a bold style", faces(s, head) == "Regular Bold" && styled(s, head, title), faces(s, head)); _ = try set(head, 0..<7, .emphasis(italic: false, on: true)); let clean = try Set(s.textModel(head).ids) == [0]; check("and back", faces(s, head) == "Bold" && clean, faces(s, head))
  _ = try set(head, nil, .emphasis(italic: true, on: true)); check("the whole text slanted, with its style", faces(s, head) == "Bold Italic" && styled(s, head, title), faces(s, head))
  // Choosing a font by hand leaves the style
  _ = try set(one, 5..<10, .emphasis(italic: false, on: true)); try s.export(from: g.archive, to: v); let e = try Engine(v), q = try e.scene.page(0); defer { e.stop() }; e.scene.shown = q; let a = q.children.first { $0.p.guid == one.p.guid }!, b = q.children.first { $0.p.guid == head.p.guid }!
  check("the same when opened again", faces(e.scene, a) == "Medium Bold Medium" && faces(e.scene, b) == "Bold Italic" && styled(e.scene, a, body) && styled(e.scene, b, title), faces(e.scene, a) + " / " + faces(e.scene, b))
  _ = try set(one, nil, .font("Arial", "Regular")); check("a font from the list takes it off", !styled(s, one, body)); check("then the letters are free", faces(s, one).hasPrefix("Regular"), faces(s, one))
  _ = try set(head, nil, .emphasis(italic: true, on: false)); _ = try set(head, 0..<3, .emphasis(italic: true, on: true)); _ = try s.leave([head], .text); check("taken off, the look stays", faces(s, head) == "Bold Italic Bold" && !styled(s, head, title), faces(s, head))
  print("boldtest: \(ok) checks passed, \(bad) failed"); return withExtendedLifetime(g) { bad == 0 } }
