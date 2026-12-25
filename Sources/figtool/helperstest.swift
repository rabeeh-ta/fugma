import Foundation
import CoreGraphics
import ImageIO
import FigCodec

/// figtool folder helperstest [design.fig] : copying a look, selecting what is alike, colours of a selection, renaming, export settings and contrast, each undone, done again, exported and opened again.
/// With a design, the same is done to part of it in memory, and every other record has to stay as it was.
func helpersTest(_ dir: URL, _ design: URL?) throws {
  var ok = 0, bad = 0; func check(_ w: String, _ b: Bool) { if b { ok += 1 } else { bad += 1; print("FAIL", w) } }
  func refused(_ w: String, _ f: () throws -> Void) { do { try f(); check(w + " is refused", false) } catch is Refusal { ok += 1 } catch { check(w + " is refused in words: \(error)", false) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true)
  let u = dir.appendingPathComponent("helpers.fig"), v = dir.appendingPathComponent("helpers-out.fig"), x = dir.appendingPathComponent("helpers-other.fig"); defer { for f in [u, v, x] { try? fm.removeItem(at: f) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); s.shown = p
  func r(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
  func hex(_ c: [CGFloat]?) -> [Int] { (c ?? []).prefix(3).map { Int(($0 * 255).rounded()) } }
  func tell(_ e: Engine, _ n: Node) -> String { let q = n.p, size = q.size ?? .zero
    return "\(q.type ?? "") \(q.name ?? "") \(q.text ?? "") \(Int(size.width))x\(Int(size.height)) \((q.fills ?? []).map { "\($0.type) \(hex($0.color)) \($0.opacity) \($0.stops.map { hex($0.0) })" }) \((q.strokes ?? []).map { hex($0.color) }) \(q.strokeWeight ?? 1) \(q.strokeAlign ?? 1) \(q.dash ?? []) \(q.radii ?? []) \((q.effects ?? []).map { "\($0.type) \($0.radius) \($0.offset)" }) \(q.opacity ?? 1) \(q.font ?? []) \(q.fontSize ?? 0) \(e.scene.exports(n).map { "\($0.format) \($0.size) \($0.suffix)" })\n" + n.children.map { tell(e, $0) }.joined() }
  func now(_ e: Engine) throws -> String { try tell(e, e.scene.page(0)) }
  func did(_ w: String, _ x: Step) throws { check(w + " did something", !x.isEmpty); let after = try now(g); let redo = s.revert(x, g.archive), before = try now(g); check(w + " can be undone", before != after); _ = s.revert(redo, g.archive); check(w + " can be done again", try now(g) == after) }
  func text(_ t: String, _ n: Node, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat = 14) throws -> Node { var m = TextModel(); m.base.size = size; m.autoSize = 1; m.replace(0..<0, with: t, style: 0); return try s.createText(m, in: n, at: CGPoint(x: x, y: y)) }
  let red: [CGFloat] = [1, 0, 0], blue: [CGFloat] = [0, 0, 1], white: [CGFloat] = [1, 1, 1], black: [CGFloat] = [0, 0, 0], green: [CGFloat] = [0, 0.5, 0], yes = { true }

  var frame: Node!, a: Node!, b: Node!, c: Node!, dot: Node!, one: Node!, two: Node!
  _ = try s.recorded { frame = try s.create("FRAME", name: "Frame", in: p, frame: r(0, 0, 600, 400)); a = try s.create("ROUNDED_RECTANGLE", name: "A", in: frame, frame: r(10, 10, 80, 60)); b = try s.create("ROUNDED_RECTANGLE", name: "B", in: frame, frame: r(110, 10, 80, 60)); c = try s.create("ROUNDED_RECTANGLE", name: "C", in: frame, frame: r(210, 10, 80, 60)); dot = try s.create("ELLIPSE", name: "Dot", in: frame, frame: r(310, 10, 60, 60))
    one = try text("First words", frame, 10, 200, 28); two = try text("Second", frame, 10, 260) }
  _ = try s.change([(frame, [.fill(white)]), (a, [.fill(red), .radius(12), .paint(.strokes, .add), .strokeWeight(3), .effect(.add(EffectChange.order[0])), .opacity(0.5)]), (one, [.fill(blue)]), (two, [.fill(black)])])
  _ = try s.change([(a, [.paint(.strokes, .color(0, green))])])

  // The look of a layer
  let look = try s.look(copied: a), worn = try s.wear(look, on: [b, dot, two], g.archive); try did("a look on three layers", worn.step); check("nobody stayed", worn.refused.isEmpty)
  for n in [b!, dot!] { check("fill, stroke, effect and opacity go over", hex(n.p.fills?.first?.color) == [255, 0, 0] && hex(n.p.strokes?.first?.color) == hex(green) && n.p.strokeWeight == 3 && n.p.effects?.count == 1 && n.p.opacity == 0.5) }
  check("corners go over", b.p.radii == [12, 12, 12, 12]); check("size and name stay", b.p.size == CGSize(width: 80, height: 60) && b.p.name == "B")
  check("text takes the colour, not its size", hex(two.p.fills?.first?.color) == [255, 0, 0] && two.p.fontSize == 14 && two.p.text == "Second")
  try did("a text look", s.wear(s.look(copied: one), on: [two], g.archive).step); check("size and colour", two.p.fontSize == 28 && hex(two.p.fills?.first?.color) == [0, 0, 255] && two.p.text == "Second"); check("the text grew", (two.p.size?.height ?? 0) > 25)
  refused("the look of a page") { _ = try s.look(copied: p) }
  let (z1, st) = try s.newStyle("Brand", from: a, .fill); check("a style", !z1.isEmpty); try did("a look with a style", s.wear(s.look(copied: a), on: [c], g.archive).step); check("the style comes along", c.p.fillStyle != nil && c.p.fillStyle == a.p.fillStyle); _ = st
  do { try Blank.write(to: x); let h = try Engine(x), q = try h.scene.page(0); h.scene.shown = q; var n: Node!; _ = try h.scene.recorded { n = try h.scene.create("ROUNDED_RECTANGLE", name: "Far", in: q, frame: r(0, 0, 50, 50)) }
    let k = try s.look(copied: a); refused("a look that isn't packed") { _ = try h.scene.wear(k, on: [n], h.archive) }; try k.pack(g.archive); _ = try h.scene.wear(k, on: [n], h.archive)
    check("a look in another file", hex(n.p.fills?.first?.color) == [255, 0, 0] && n.p.fillStyle == nil && n.p.effects?.count == 1 && n.p.radii == [12, 12, 12, 12]); h.stop() }

  // Component copies
  let (m1, card) = try s.makeComponent([try { var k: Node!; _ = try s.recorded { k = try s.create("FRAME", name: "Card", in: p, frame: r(700, 0, 200, 100)); let i = try s.create("ROUNDED_RECTANGLE", name: "In", in: k, frame: r(10, 10, 40, 40)); _ = try s.change([(i, [.fill(red)]), (k, [.fill(white)])]); let t = try text("Label", k, 80, 20); _ = try s.change([(t, [.fill(red)])]) }; return k }()]); check("a component", !m1.isEmpty)
  let (_, copy) = try s.placeCopy(of: card.index, in: p, at: CGPoint(x: 800, y: 300)), (_, other) = try s.placeCopy(of: card.index, in: p, at: CGPoint(x: 800, y: 500)); func inside(_ n: Node, _ w: String) -> Node? { n.children.first { $0.p.name == w || $0.p.text == w } }
  try did("a look inside a copy", s.wear(s.look(copied: a), on: [inside(copy, "In")!], g.archive).step); check("only that copy", inside(copy, "In")?.p.opacity == 0.5 && inside(other, "In")?.p.opacity ?? 1 == 1 && inside(copy, "In")?.p.radii == [12, 12, 12, 12])

  // Alike
  check("same fill", Set((s.alike([a], .fill, on: p, yes) ?? []).map { $0.p.name ?? "" }).isSuperset(of: ["A", "B", "C", "Dot", "In"])); check("not another fill", !(s.alike([a], .fill, on: p, yes) ?? []).contains { $0 === frame || $0 === one })
  check("same font", s.alike([one], .font, on: p, yes)?.count == 5); check("same text style", s.alike([one], .text, on: p, yes)?.count == 2); check("same component", s.alike([copy], .component, on: p, yes)?.contains { $0 === other } == true)
  let d1 = try s.duplicate([a], by: CGPoint(x: 0, y: 900)).1[0], d2 = try s.duplicate([a], by: CGPoint(x: 0, y: 1000)).1[0]; _ = try s.change([(d2, [.strokeWeight(7), .paint(.strokes, .add)])]); let whole = s.alike([a], .all, on: p, yes) ?? []
  check("same properties", whole.contains { $0 === d1 } && !whole.contains { $0 === d2 }); check("a text is like another text", (s.alike([one], .all, on: p, yes) ?? []).allSatisfy { $0.p.type == "TEXT" }); _ = try s.delete([d1, d2])
  check("no effect, no result", s.alike([frame], .effect, on: p, yes)?.isEmpty == true); check("can be ended", s.alike([a], .fill, on: p, { false }) == nil || p.children.count < 32); check("a limit", s.alike([a], .fill, on: p, most: 2, yes)?.count == 2)

  // Colours
  let all = p.children, found = s.colours(in: all, yes)!; func colour(_ q: ColourSurvey, _ c: [CGFloat]) -> ColourSurvey.Colour? { q.colours.first { hex($0.rgb) == hex(c) } }
  check("red is counted", colour(found, red)?.layers == 10); check("some follow a style", (colour(found, red)?.linked ?? 0) >= 2); check("cut", s.colours(in: all, most: 3, yes)?.cut == true)
  let done = try s.recolour(colour(found, red)!, to: [0, 1, 1]); check("a new colour everywhere", done.count == 10 && done.stayed.isEmpty); try did("a new colour", done.step)
  let later = s.colours(in: all, yes)!; check("red is gone", colour(later, red) == nil && colour(later, [0, 1, 1])?.layers == 10); check("opacity stays", a.p.opacity == 0.5); check("the style is let go of", a.p.fillStyle == nil && s.sharedStyles(.fill).first.map { hex($0.paints.first?.color) } == [255, 0, 0])

  // Names
  func names(_ match: String, _ to: String, _ l: [String], first: Int = 1) -> [String] { var r = Renaming(); r.match = match; r.to = to; r.first = first; return r.names(l) }
  check("one name for all", names("", "Icon", ["a", "b"]) == ["Icon", "Icon"]); check("nothing asked", names("", "", ["a"]) == ["a"]); check("a prefix", names("", "Icon_$&", ["Home", "User"]) == ["Icon_Home", "Icon_User"])
  check("numbers", names("", "Item $n", ["a", "b", "c"], first: 9) == ["Item 9", "Item 10", "Item 11"]); check("three digits", names("", "$nnn", ["a", "b"]) == ["001", "002"] && names("", "x$nn-", ["a", "b"], first: 9) == ["x09-", "x10-"]); check("down", names("", "$NNN", ["a", "b", "c"]) == ["003", "002", "001"] && names("", "$N", ["a", "b"], first: 5) == ["6", "5"])
  check("a part of the name", names("Icon/", "Image/", ["Icon/Home", "Other"]) == ["Image/Home", "Other"]); check("parts in brackets", names("([a-zA-Z]+)_(\\d+)", "$2_$1", ["Icon_003", "none"]) == ["003_Icon", "none"]); check("before and after", names("b", "[$`|$'|$&]", ["abc"]) == ["a[a|c|b]c"])
  check("every place", names(" ", "-", ["a b c"]) == ["a-b-c"]); check("the whole name once", names(".*", "X", ["abc"]) == ["X"]); check("capitals count", names("OLD", "new", ["Old", "OLD"]) == ["Old", "new"]); check("never empty", names("OLD", "", ["OLD", "OLD x"]) == ["OLD", " x"])
  check("a dollar sign", names("", "$$5 $x $3", ["a"]) == ["$5 $x $3"]); check("twelve, or one and a 2", names("(a)", "$12", ["a"]) == ["a2"]); check("no expression", { var r = Renaming(); r.match = "("; r.to = "x"; return !r.isValid && r.names(["(a"]) == ["(a"] }()); check("a slow one gives up", names("(a+)+$", "x", [String(repeating: "a", count: 60) + "b"]).count == 1)
  check("which numbers", { var r = Renaming(); r.to = "$n $NN"; let both = r.counts; r.to = "$$n"; return both == (true, true) && r.counts == (false, false) }())
  check("order of the list", s.listed([a, c, b]).map { $0.p.name ?? "" } == ["C", "B", "A"]); try did("new names", s.rename([(a, "Item 1"), (b, "Item 2"), (inside(copy, "In")!, "Mine")])); check("named", a.p.name == "Item 1" && b.p.name == "Item 2" && inside(copy, "Mine") != nil)

  // Export settings
  let l = [ExportSpec(.png, .times(2), suffix: "@2x"), ExportSpec(.svg), ExportSpec(.jpg, .width(300), suffix: "-wide"), ExportSpec(.pdf)]
  try did("export settings", s.keep(exports: l, on: [a, copy])); check("read back", s.exports(a) == l && s.exports(copy) == l); check("the same again changes nothing", try s.keep(exports: l, on: [a]).isEmpty)
  try did("one less", s.keep(exports: [l[0], l[2]], on: [a])); check("two left", s.exports(a) == [l[0], l[2]]); try did("none on a copy", s.keep(exports: [], on: [copy])); check("none", s.exports(copy).isEmpty); check("found on the page", s.exportable(on: p, yes)?.map(\.specs.count) == [2])

  // Sizes as they are typed, and names that make folders
  for (t, z) in [("2", ExportSpec.Size.times(2)), ("2x", .times(2)), (" 1.5X ", .times(1.5)), ("0,5", .times(0.5)), ("512w", .width(512)), ("64H", .height(64))] { check("size \(t)", ExportSpec.Size(t) == z) }
  for t in ["", "x", "0", "-1", "0x", "abc", "2xx", "w512", "1e3", "inf", "2 2w w"] { check("no size: \(t)", ExportSpec.Size(t) == nil) }
  check("sizes in words", ExportSpec.Size.times(1).word == "1x" && ExportSpec.Size.times(0.75).word == "0.75x" && ExportSpec.Size.width(512).word == "512w" && ExportSpec.Size.height(20).word == "20h")
  func way(_ n: String, _ t: String = "") -> String { let p = ExportSpec.path(n, t); return (p.folders + [p.file]).joined(separator: "|") }
  check("folders from a name", way("button/pill/default", "@2x") == "button|pill|default@2x" && way(" a / b ") == "a|b" && way("a//b/") == "a|b"); check("never out of the folder", way("../../x") == "x" && way("/etc/x") == "etc|x" && way("..") == "Layer" && way("") == "Layer" && way(".git/hooks") == "Layer.git|hooks" && way("a:b\\c", "/x") == "a-b-c-x")

  // Exports: what is around a layer, empty room of a text, its own fill, the whole page
  do {
    func made(_ n: Node, _ e: ExportSpec) throws -> Exported { try Painter(s, g.archive).export(n, e) }
    func dot(_ e: Exported, _ x: Int, _ y: Int) -> [UInt8] { guard let src = CGImageSourceCreateWithData(e.data as CFData, nil), let im = CGImageSourceCreateImageAtIndex(src, 0, nil), let c = CGContext(data: nil, width: im.width, height: im.height, bitsPerComponent: 8, bytesPerRow: im.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
      c.draw(im, in: CGRect(x: 0, y: 0, width: im.width, height: im.height)); let b = c.data!.assumingMemoryBound(to: UInt8.self); return (0..<4).map { b[(y * im.width + x) * 4 + $0] } }
    var spec = ExportSpec(.png), big = ExportSpec(.png); big.box = true
    let whole = try made(two, big).size, tight = try made(two, spec).size; check("a text without its empty room: \(tight) in \(whole)", tight.width <= whole.width && tight.height < whole.height && tight.height > 4)
    spec.format = .svg; big.format = .svg; check("in an SVG too", try made(two, spec).size.height < made(two, big).size.height)
    check("an SVG and a PDF only come as large as they are", try made(a, ExportSpec(.svg, .times(3))).size == made(a, ExportSpec(.svg)).size && made(a, ExportSpec(.pdf, .width(999))).size == made(a, ExportSpec(.pdf)).size); check("a width", try made(a, ExportSpec(.png, .width(77))).size.width == 77)
    var ids = ExportSpec(.svg); ids.ids = true; let named = String(decoding: try made(frame, ids).data, as: UTF8.self), bare = String(decoding: try made(frame, ExportSpec(.svg)).data, as: UTF8.self); check("names in the SVG", named.contains("id=\"\(frame.p.name!)\"") && !bare.contains("id=\"\(frame.p.name!)\"")); check("still one whole document", XMLParser(data: Data(named.utf8)).parse())
    let q = try made(frame, ExportSpec(.png)), before = dot(q, Int(q.size.width) - 2, Int(q.size.height) - 2); let hid = try s.show(fills: false, inExportsOf: [frame]), redo = { check("fill left out", !hid.isEmpty && s.hidesFill(frame)); let k = s.revert(hid, g.archive); check("can be undone", !s.hidesFill(frame)); return k }(); _ = s.revert(redo, g.archive); check("kept in the file", s.hidesFill(frame)); let r = try made(frame, ExportSpec(.png)), after = dot(r, Int(r.size.width) - 2, Int(r.size.height) - 2); check("its own fill is gone \(before) \(after)", before.last == 255 && after.last == 0 && r.size == q.size)
    check("on the canvas it stays", { let f = frame.pageFrame, im = Painter(s, g.archive).draft(p, CGRect(x: f.maxX - 4, y: f.maxY - 4, width: 2, height: 2), scale: 1)?.image; return im != nil }()); check("and back", try !s.show(fills: true, inExportsOf: [frame]).isEmpty); let again = try made(frame, ExportSpec(.png)); check("shown again", !s.hidesFill(frame) && dot(again, Int(q.size.width) - 2, Int(q.size.height) - 2) == before)
    var over = ExportSpec(.png); over.alone = false; check("with the others the page is behind it", try dot(made(two, over), 0, 0).last == 255); over.format = .svg; check("others in an SVG", try made(two, over).data.count > made(two, ExportSpec(.svg)).data.count)
    try did("settings of the page", s.keep(exports: [ExportSpec(.png, .height(200), suffix: "-all")], on: [p])); check("the page keeps them", s.exports(p) == [ExportSpec(.png, .height(200), suffix: "-all")]); let all = p.children.filter { $0.p.visible != false }.map(\.pageFrame).reduce(CGRect.null) { $0.union($1) }, sheet = try made(p, ExportSpec(.png)); check("the whole page \(sheet.size) \(all.size)", sheet.size.width >= all.width - 1 && sheet.size.width < all.width + 60); check("as SVG", XMLParser(data: try made(p, ExportSpec(.svg)).data).parse())
    var set = ExportSpec(.svg, .times(1)); set.alone = false; set.box = true; set.ids = true; try did("all the switches", s.keep(exports: [set], on: [two])); check("switches are read back", s.exports(two) == [set]); set.alone = true; set.smooth = false; set.format = .jpg; try did("changed", s.keep(exports: [set], on: [two])); check("changed ones too", s.exports(two) == [set])
    check("a small picture for the panel", { let i = Painter(s, g.archive).preview(p, ExportSpec(.png, .times(4)), in: CGSize(width: 100, height: 100)); return i != nil && max(i!.width, i!.height) <= 101 }())
  }

  // Contrast
  check("black on white", abs(Contrast.between([0, 0, 0], [1, 1, 1]) - 21) < 0.001); check("a known grey", Contrast(Contrast.between([118.0 / 255, 118.0 / 255, 118.0 / 255], [1, 1, 1]), large: false).shown == 4.54)
  _ = try s.change([(two, [.opacity(1), .fill([118 / 255, 118 / 255, 118 / 255]), .effect(.clear)])]); let t1 = Painter(s, g.archive).contrast(two, yes); check("grey text on the white frame: \(t1?.shown ?? 0)", t1?.shown == 4.54 && t1?.large == true && t1?.aaa == true)
  _ = try s.change([(two, [.fill([118.4 / 255, 118.4 / 255, 118.4 / 255])])]); check("a colour between two codes counts as its code", Painter(s, g.archive).contrast(two, yes)?.shown == 4.54); _ = try s.change([(two, [.fill([118 / 255, 118 / 255, 118 / 255])])])
  _ = try s.change([(frame, [.fill([118 / 255, 118 / 255, 118 / 255])])]); check("nothing to read", Painter(s, g.archive).contrast(two, yes)?.shown == 1); check("not for shapes", Painter(s, g.archive).contrast(a, yes) == nil)

  // Outlines are drawn, and look different
  check("outlines", { let q = CGRect(x: 0, y: 0, width: 600, height: 400), k = Painter(s, g.archive), i = k.draft(p, q, scale: 1, wires: .on)?.image.dataProvider?.data, j = k.draft(p, q, scale: 1)?.image.dataProvider?.data; return i != nil && i != j }())

  let last = try now(g); try s.export(from: g.archive, to: v); let e = try Engine(v); check("all of it is in the file", try now(e) == last); e.stop(); g.stop()
  if let design {
    let g = try Engine(design), s = g.scene, p = try s.page(0); s.shown = p; let count = s.doc.nodes.count; func ms(_ w: String, _ t: Date) { print(String(format: "  %@: %.0f ms", w, Date().timeIntervalSince(t) * 1000)) }
    let l = p.children.filter { $0.p.visible != false }; var t = Date(); let q = s.colours(in: l, yes)!; ms("\(q.colours.count) colours in \(q.seen) layers\(q.cut ? ", cut" : "")", t)
    // A colour that is used often, in copies too, on one screen.
    let part = l.first { s.colours(in: [$0], most: 3000, yes)!.seen > 300 } ?? l[0], few = s.colours(in: [part], yes)!, k = few.colours[0]; var steps: [Step] = []
    t = Date(); let new: [CGFloat] = [26.0 / 255, 230.0 / 255, 77.0 / 255], done = try s.recolour(k, to: new)     // as the picker gives it: 0.9 would lie between two of 256 steps
    ms("a colour of \(k.layers) layers, \(done.stayed.count) stayed", t); steps.append(done.step); let after = s.colours(in: [part], yes)!
    check("the old colour is gone: \(colour(after, k.rgb)?.layers ?? 0) left", (colour(after, k.rgb)?.layers ?? 0) <= done.stayed.count); check("the new one is there", (colour(after, new)?.layers ?? 0) >= done.count)
    let own = after.colours.flatMap(\.holders).filter { !$0.insideInstance }; if own.count > 2 {
      steps.append(try s.rename([(own[1], "One"), (own[2], "Two")])); steps.append(try s.keep(exports: [ExportSpec(.png, .times(3), suffix: "@3x")], on: [own[1]])); check("settings are read back", s.exports(own[1]).first?.suffix == "@3x")
      if let w = try? s.wear(s.look(copied: own[0]), on: Array(own[1...min(own.count - 1, 20)]), g.archive) { steps.append(w.step); print("  a look on", min(own.count - 1, 20), "layers,", w.refused.count, "stayed") } }
    t = Date(); check("the same fill somewhere", s.alike([own.first ?? part], .fill, on: p, yes) != nil); ms("the same fill on the page", t)
    let r = try s.reopened(); print("  \(r.same) of \(count) records byte for byte the same, \(r.changed) changed, \(r.tidied) tidied"); check("no other record differs", r.wrong.isEmpty && r.same + r.changed + r.tidied == count)
    for x in steps.reversed() { _ = s.revert(x, g.archive) }; let u = try s.reopened(); check("undone, all \(count) are the same", u.same == count && u.wrong.isEmpty); g.stop() }
  print(ok, "passed,", bad, "failed"); if bad > 0 { exit(1) }
}
