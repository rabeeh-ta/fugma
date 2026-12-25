import Foundation
import CoreGraphics
import ImageIO
import FigCodec

/// figtool folder detailtest : single settings of layers, each written, undone, done again and read back from a file: shadows behind see-through layers, miter angles, lists that begin at another number, layers made into pictures.
func detailTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("detail.fig"), v = dir.appendingPathComponent("detail-out.fig"); defer { try? fm.removeItem(at: u); try? fm.removeItem(at: v) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p
  func tell(_ n: Node, _ deep: Int = 0) -> String {
    let f = n.pageFrame, look = "\(n.p.effects?.map(\.behind) ?? []) \(n.p.miter ?? -1) \(n.p.fills?.first?.image ?? "") \(n.p.fills?.first?.color.map { ($0 * 100).rounded() } ?? []) \(n.p.text ?? "") \(n.p.stack ?? 0) \(((n.p.opacity ?? 1) * 100).rounded())"
    return String(repeating: " ", count: deep) + "\(n.p.type ?? "") \(n.p.name ?? "") \(f.minX.rounded()),\(f.minY.rounded()) \(f.width.rounded())x\(f.height.rounded()) \(look)\n" + n.children.map { tell($0, deep + 1) }.joined() }
  /// One step: shown as written, undone to what it was, and done again.
  func whole(_ w: String, _ f: () throws -> Step) throws {
    let was = tell(p), st = try f(), now = tell(p), wrote = tell(try s.page(0)); check(w + ": changes something", now != was || w.hasPrefix("quiet")); check(w + ": as written", wrote == now, wrote + now)
    let back: Step = s.revert(st, g.archive), old = tell(p); check(w + ": one undo", old == was, old + was); _ = s.revert(back, g.archive); let again = tell(p); check(w + ": done again", again == now, again + now) }
  func refused(_ w: String, _ f: () throws -> Void) { do { try f(); check(w + ": refused", false) } catch { check(w, true) } }
  func box(_ name: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat = 40, _ h: CGFloat = 40, in home: Node, _ type: String = "ROUNDED_RECTANGLE") throws -> Node { var n: Node!; _ = try s.recorded { n = try s.create(type, name: name, in: home, frame: CGRect(x: x, y: y, width: w, height: h)) }; return n }
  func word(_ t: String, _ x: CGFloat, _ y: CGFloat, in home: Node, _ name: String) throws -> Node { var m = TextModel(), n: Node!; m.base.size = 14; m.autoSize = 1; m.replace(0..<0, with: t, style: 0); _ = try s.recorded { n = try s.createText(m, in: home, at: CGPoint(x: x, y: y)) }; _ = try s.change([(n, [.rename(name)])]); return n }

  // Shadows
  let a = try box("A", 0, 0, 100, 100, in: p); _ = try s.change([(a, [.effect(.add(1))])]); try whole("shadow behind") { try s.change([(a, [.effect(.behind(0, true))])]) }; check("behind", a.p.effects?.first?.behind == true)
  try whole("and not") { try s.change([(a, [.effect(.behind(0, false))])]) }; check("not behind", a.p.effects?.first?.behind == false); _ = try s.change([(a, [.effect(.behind(0, true))])]); _ = try s.change([(a, [.effect(.radius(0, 7))])]); check("another change leaves it", a.p.effects?.first?.behind == true)

  // Miter angle
  check("28.96 degrees are 4 strokes", abs(Miter.angle(4) - 28.955) < 0.001 && abs(Miter.limit(28.955) - 4) < 0.001); check("90 degrees", abs(Miter.limit(90) - 2.0.squareRoot()) < 1e-9 && abs(Miter.limit(180) - 1) < 1e-9 && Miter.limit(0).isFinite && Miter.angle(0) == 180)
  let b = try box("B", 200, 0, 100, 100, in: p); _ = try s.change([(b, [.paint(.strokes, .add), .strokeWeight(20), .look(.side(2))])])
  func corner(_ n: Node) -> Bool { let f = n.pageFrame; guard let im = Painter(s, g.archive).draft(p, CGRect(x: f.minX - 19, y: f.minY - 19, width: 2, height: 2), scale: 1)?.image, let d = im.dataProvider?.data as Data? else { return false }; return d[0] < 100 }
  _ = try s.change([(b, [.paint(.strokes, .color(0, [0, 0, 0]))])]); check("a sharp corner reaches out", corner(b)); try whole("a miter of 120") { try s.change([(b, [.shape(.miter(120))])]) }; check("now it is cut off", !corner(b)); check("kept as a limit", abs((b.p.miter ?? 0) - 1 / sin(CGFloat.pi / 3)) < 1e-4)
  try whole("back to 80") { try s.change([(b, [.shape(.miter(80))])]) }; check("sharp again", corner(b))

  // Lists
  for (t, k, f) in [("-", 2, 1), ("*", 2, 1), ("1.", 1, 1), ("1)", 1, 1), ("5.", 1, 5), ("12)", 1, 12)] { check("begins a list: " + t, { let l = TextModel.listStart(t); return l?.kind == k && l?.from == f }()) }
  for t in ["", ".", ")", "a.", "1", "1-", "1.2.", "-1.", "--"] { check("begins none: " + t, TextModel.listStart(t) == nil) }
  let t = try word("one\ntwo\nthree", 0, 300, in: p, "List"); func marks() throws -> [String] { try s.textModel(t).marks }
  _ = try s.changeText(t) { s in var m = try s.textModel(t); _ = try s.adornment(&m, nil, .list(1)); try s.write(t, m) }; check("from 1", try marks() == ["1.", "2.", "3."], "\((try? marks()) ?? [])")
  _ = try s.changeText(t) { s in var m = try s.textModel(t); _ = try s.adornment(&m, 0..<1, .listFrom(5)); try s.write(t, m) }; check("from 5", try marks() == ["5.", "6.", "7."], "\((try? marks()) ?? [])")

  // Layers made into pictures
  let home = try box("Home", 400, 0, 300, 300, in: p, "FRAME"), under = try box("Under", 10, 10, in: home), dot = try box("Dot", 50, 60, 40, 30, in: home, "ELLIPSE"), over = try box("Over", 100, 10, in: home); _ = try s.change([(dot, [.fill([1, 0, 0])])])
  let was = dot.pageFrame, pic = try Painter(s, g.archive).raster(dot, scale: 2); check("twice as fine", pic.photo.size.width == 80 && pic.photo.size.height == 60 && pic.frame == was, "\(pic.photo.size) \(pic.frame)"); var made: [Node] = []
  try whole("rasterize") { let r = try s.rasterize([(dot, pic.photo, pic.frame)], g.archive); made = r.1; return r.0 }; check("in its place", home.children.map { $0.p.name ?? "" } == ["Under", "Dot", "Over"] && home.children[1].pageFrame == was && home.children[1].p.type == "ROUNDED_RECTANGLE" && home.children[1].p.fills?.first?.type == 5, "\(home.children.map { ($0.p.name, $0.pageFrame) })")
  func dots(_ d: Data) -> [UInt8] { guard let q = CGImageSourceCreateWithData(d as CFData, nil), let im = CGImageSourceCreateImageAtIndex(q, 0, nil) else { return [] }; var o = [UInt8](repeating: 0, count: im.width * im.height * 4); o.withUnsafeMutableBytes { b in CGContext(data: b.baseAddress, width: im.width, height: im.height, bitsPerComponent: 8, bytesPerRow: im.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(im, in: CGRect(x: 0, y: 0, width: im.width, height: im.height)) }; return o }
  let old = dots(pic.photo.data), new = dots(try Painter(s, g.archive).raster(home.children[1], scale: 2).photo.data), off = Swift.zip(old, new).map { abs(Int($0) - Int($1)) }.max() ?? 999; check("it looks the same", old.count == new.count && old.count == 80 * 60 * 4 && off < 12 && old[(30 * 80 + 40) * 4] > 200, "\(old.count) \(new.count) \(off)"); _ = (under, over)
  _ = try s.change([(home, [.flow(.direction(1))])]); let row = home.children.map(\.pageFrame.minX), last = home.children[2], shot = try Painter(s, g.archive).raster(last, scale: 1); try whole("in auto layout") { try s.rasterize([(last, shot.photo, shot.frame)], g.archive).0 }; check("the row keeps its places", home.children.map(\.pageFrame.minX) == row, "\(home.children.map(\.pageFrame.minX)) \(row)")

  // Signs from typed letters
  func typed(_ t: String) -> String { var m = TextModel(), at = 0; for c in t.unicodeScalars { m.replace(at..<at, with: String(c), style: 0); at += 1; if let q = m.smart(before: at) { m.replace(q.range, with: q.sign, style: 0); at += 1 - q.range.count } }; return m.text }
  for (a, b) in [("a -> b", "a → b"), ("<- b", "← b"), ("vv", "↓"), ("savvy", "savvy"), ("^^", "↑"), ("(c) (R) (tm)", "© ® ™"), ("(TM)", "™"), ("[ ]", "▢"), ("[]", "[]"), ("- >", "- >"), ("say \"yes\" now", "say “yes” now"), ("(\"a\")", "(“a”)"), ("it's", "it’s"), ("'a'", "‘a’"), ("\"'a'\"", "“‘a’”"), ("one\n\"two\"", "one\n“two”")] { check("typed " + a, typed(a) == b, typed(a)) }
  for (a, b) in [("https://example.com", true), (" http://example.com/a?b=c#d \n", true), ("HTTPS://example.com", true), ("example.com", false), ("https://", false), ("see https://example.com", false), ("https://a.com https://b.com", false), ("mailto:a@b.c", false), ("", false)] { check("an address: " + a, TextModel.isAddress(a) == b) }
  do { var m = TextModel(); m.replace(0..<0, with: "read this now", style: 0); try s.restyle(&m, 5..<9, .link("https://example.com")); check("the words of a link", m.linked(at: 5) == 5..<9 && m.linked(at: 7) == 5..<9 && m.linked(at: 9) == 5..<9 && m.linked(at: 4) == nil && m.linked(at: 12) == nil, "\(String(describing: m.linked(at: 7))) \(String(describing: m.linked(at: 9)))") }

  // Black or white, by what is behind
  let dark = try box("Dark", 0, 600, 200, 200, in: p, "FRAME"), light = try box("Light", 20, 20, 100, 100, in: dark, "FRAME"), clear = try box("Clear", 20, 20, 50, 50, in: light, "FRAME"); _ = try s.change([(dark, [.fill([0.1, 0.1, 0.12])])])
  check("white on dark", s.ink(on: dark) == [1, 1, 1, 1]); check("black on a light frame in it", s.ink(on: light) == [0, 0, 0, 1]); _ = try s.change([(clear, [.paint(.fills, .remove(0))])]); check("an empty frame shows what is behind", s.ink(on: clear) == [0, 0, 0, 1]); _ = try s.change([(light, [.paint(.fills, .remove(0))])]); check("through two", s.ink(on: clear) == [1, 1, 1, 1])
  _ = try s.change([(light, [.paint(.fills, .add), .paint(.fills, .opacity(0, 0.2))])]); check("a thin light veil stays dark", s.ink(on: clear) == [1, 1, 1, 1]); _ = try s.change([(light, [.paint(.fills, .opacity(0, 0.9))])]); check("a thick one doesn't", s.ink(on: clear) == [0, 0, 0, 1])
  check("black on the page", s.ink(on: p) == [0, 0, 0, 1]); let step = try s.recorded { try s.setPageColor(p, [0.1, 0.1, 0.1]) }; check("white on a dark page", s.ink(on: p) == [1, 1, 1, 1]); _ = s.revert(step, g.archive); check("undone", s.ink(on: p) == [0, 0, 0, 1])
  do { var net = Network(drawn: [CGPoint(x: 0, y: 0), CGPoint(x: 30, y: 10), CGPoint(x: 60, y: 0)], slack: 1), q = Shape(); net.transform(.identity); q.net = net; q.look.cap = 1; q.look.join = 2; var pen = PenLook(3), n: Node!; pen.color = [1, 1, 1, 1]; _ = try s.recorded { n = try s.create(Settled(q), in: dark, pen: pen) }
    check("a pencil line", n.p.strokeWeight == 3 && n.p.strokes?.first?.color.prefix(3) == [1, 1, 1], "\(n.p.strokeWeight ?? 0) \(n.p.strokes?.first?.color ?? [])"); check("the next one picks its own color", PenLook(of: n, start: [1, 1, 1, 1]).color == nil && PenLook(of: n, start: [1, 1, 1, 1]).weight == 3)
    _ = try s.change([(n, [.strokeWeight(7), .paint(.strokes, .color(0, [1, 0, 0]))])]); let l = PenLook(of: n, start: [1, 1, 1, 1]); check("it goes on as the last one looks", l.weight == 7 && l.color?.prefix(3) == [1, 0, 0]) }

  // The same layer in several frames
  do { func screen(_ name: String, _ x: CGFloat, in home: Node) throws -> (top: Node, bar: Node, one: Node, two: Node, title: Node) {
      let t = try box(name, x, 0, 300, 400, in: home, "FRAME"), bar = try box("Bar", 0, 0, 300, 50, in: t, "FRAME"), one = try box("Icon", 10, 10, 20, 20, in: bar), two = try box("Icon", 40, 10, 20, 20, in: bar); var m = TextModel(), n: Node!; m.base.size = 14; m.autoSize = 1; m.replace(0..<0, with: "Title of " + name, style: 0)
      _ = try s.recorded { n = try s.createText(m, in: bar, at: CGPoint(x: 80, y: 10)) }; return (t, bar, one, two, n) }
    let field = try box("Field", 2000, 0, 3000, 1000, in: p, "SECTION"), a = try screen("Home", 0, in: field), b = try screen("Cart", 400, in: field), c = try screen("Done", 800, in: field), out = try screen("Out", 6000, in: p)
    func has(_ w: String, _ l: [Node], _ want: [Node]) { let m = s.matching(l); check("matching: " + w, m.count == l.count + want.count && Swift.zip(m.dropFirst(l.count), want).allSatisfy { $0 === $1 }, "\(m.map { ($0.p.name ?? "", $0.index) }) for \(want.map(\.index))") }
    has("a frame in each", [a.bar], [b.bar, c.bar]); has("the second of two names", [a.two], [b.two, c.two]); has("the first", [b.one], [a.one, c.one]); has("not out of the section", [out.one], []); has("a top-level frame has none", [a.top], [])
    has("texts named after their words", [a.title], [b.title, c.title]); has("two at once", [a.one, a.two], [b.one, c.one, b.two, c.two]); has("one that is chosen already", [a.one, b.one], [c.one]); check("can match", s.canMatch([a.one]) && !s.canMatch([a.top]) && !s.canMatch([]))
    _ = try s.change([(b.bar, [.rename("Other")])]); has("the frame around it has another name", [a.one], [c.one]); _ = try s.change([(b.bar, [.rename("Bar")])]); _ = try s.change([(b.title, [.rename("Heading")])]); has("a text with a name of its own", [a.title], [c.title]); _ = try s.change([(a.title, [.rename("Heading")]), (c.title, [.rename("Heading")])]); has("all with that name", [a.title], [b.title, c.title])
    _ = try s.delete([c.one]); has("one icon less", [a.two], [b.two]); _ = try s.change([(b.top, [.rename("Anything")])]); has("the name of the top one doesn't count", [a.one], [b.one, c.two]) }

  let now = tell(p); try s.export(from: g.archive, to: v); let e = try Engine(v); defer { e.stop() }; let q = try e.scene.page(0); e.scene.shown = q; check("all of it is in the file", tell(q) == now, tell(q) + now)
  print(bad == 0 ? "PASS" : "FAIL", "checks passed: \(ok) failed: \(bad)"); return bad == 0
}
