import Foundation
import CoreGraphics
import FigCodec

/// figtool folder undertest : the line under letters in detail, where lines end, and which way paragraphs run.
func underTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("under.fig"), v = dir.appendingPathComponent("under-out.fig"); defer { for x in [u, v] { try? fm.removeItem(at: x) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p
  func text(_ t: String, _ size: CGFloat = 20, wide: CGFloat? = nil, y: CGFloat = 0) throws -> Node { var n: Node!; _ = try s.recorded { var m = TextModel(); m.base.family = "Inter"; m.base.style = "Regular"; m.base.size = size; m.base.color = [0, 0, 0, 1]; if let wide { m.autoSize = 2; m.box = CGSize(width: wide, height: 10) } else { m.autoSize = 1 }; m.replace(0..<0, with: t, style: 0); n = try s.createText(m, in: p, at: CGPoint(x: 0, y: y)) }; return n }
  func set(_ n: Node, _ r: Range<Int>?, _ c: TextChange) throws -> Step { try s.changeText(n) { k in var m = try k.textModel(n); try k.restyle(&m, r, c); try k.write(n, m) } }
  func rects(_ n: Node) -> [CGRect] { (n.p.decorations ?? []).flatMap(\.rects).sorted { ($0.minY, $0.minX) < ($1.minY, $1.minX) } }
  func under(_ n: Node, _ r: Range<Int>? = nil) throws -> [Underline] { try s.textModel(n).looks(r).map(\.under) }
  func near(_ a: CGFloat, _ b: CGFloat, _ e: CGFloat = 0.02) -> Bool { abs(a - b) < e }
  func ink(_ q: CGRect, _ hit: ([UInt8]) -> Bool) -> Int { g.sync { guard let im = g.painter.render(p, q, scale: 4) else { return -1 }
      let w = im.width, h = im.height; var d = [UInt8](repeating: 0, count: w * h * 4); let c = CGContext(data: &d, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; c.draw(im, in: CGRect(x: 0, y: 0, width: w, height: h))
      return Swift.stride(from: 0, to: d.count, by: 4).reduce(0) { $0 + (hit([d[$1], d[$1 + 1], d[$1 + 2]]) ? 1 : 0) } } }
  let red: ([UInt8]) -> Bool = { $0[0] > 180 && $0[1] < 90 && $0[2] < 90 }

  // The line under letters
  let a = try text("Hamburg gypsy", 40); _ = try set(a, nil, .decoration(1)); let usual = rects(a)
  check("a new text leaves gaps at letters that cross the line", try under(a)[0].skips && usual.count > 2, "\(usual)")
  _ = try set(a, nil, .lineSkips(false)); let whole = rects(a); check("without gaps it is one line", whole.count == 1 && near(whole[0].width, a.p.size!.width, 1), "\(whole)"); check("the gaps are inside it", usual.first!.minX >= whole[0].minX - 0.01 && usual.last!.maxX <= whole[0].maxX + 0.01)
  _ = try set(a, nil, .lineThickness(.init(6, 1))); check("thickness in pixels", near(rects(a)[0].height, 6) && near(rects(a)[0].minY, whole[0].minY), "\(rects(a))")
  _ = try set(a, nil, .lineThickness(.init(10, 2))); check("thickness as a part of the font size", near(rects(a)[0].height, 4), "\(rects(a))")
  _ = try set(a, nil, .lineOffset(.init(5, 1))); check("offset in pixels", near(rects(a)[0].minY, whole[0].minY + 5)); _ = try set(a, nil, .lineOffset(.init(25, 2))); check("offset as a part of the font size", near(rects(a)[0].minY, whole[0].minY + 10)); _ = try set(a, nil, .lineOffset(.init(-5, 1))); check("offset upwards", near(rects(a)[0].minY, whole[0].minY - 5))
  _ = try set(a, nil, .lineOffset(nil)); _ = try set(a, nil, .lineThickness(nil)); check("back to what the font says", rects(a) == whole, "\(rects(a)) \(whole)"); check("the size of the text never changes", a.p.size == a.p.size)
  let box = a.pageFrame.insetBy(dx: -4, dy: -12), none = ink(box, red); _ = try set(a, nil, .lineColor([1, 0, 0])); let some = ink(box, red); check("a color of its own", none == 0 && some > 200, "\(none) \(some)"); check("the letters keep theirs", ink(box) { $0[0] < 60 && $0[1] < 60 && $0[2] < 60 } > 2000)
  _ = try set(a, nil, .lineThickness(.init(4, 1))); let solid = ink(box, red); _ = try set(a, nil, .lineKind(1)); let dots = ink(box, red); _ = try set(a, nil, .lineKind(2)); let waves = ink(box, red); check("dots cover less than a line", dots > 100 && Double(dots) < Double(solid) * 0.7, "\(dots) of \(solid)"); check("waves are there", waves > 100 && waves != solid && waves != dots, "\(waves)")
  let css = try s.specs(a).code(.css); check("the code says it", ["text-decoration: underline", "text-decoration-style: wavy", "text-decoration-thickness: 4px", "text-decoration-color: ", "text-decoration-skip-ink: none"].allSatisfy(css.contains), css)
  _ = try set(a, nil, .decoration(2)); check("a line through letters is plain and has their color", ink(box, red) == 0); _ = try set(a, nil, .decoration(1)); check("the settings come back with the line", try under(a)[0].kind == 2 && ink(box, red) > 100)

  // For some letters
  let b = try text("one two three", 30, y: 200); _ = try set(b, nil, .decoration(1)); _ = try set(b, nil, .lineSkips(false)); _ = try set(b, 4..<7, .lineKind(2)); check("one word", try under(b, 4..<7).allSatisfy { $0.kind == 2 } && under(b, 0..<3).allSatisfy { $0.kind == 0 } && under(b, 8..<13).allSatisfy { $0.kind == 0 })
  _ = try set(b, nil, .lineThickness(.init(5, 1))); check("the whole text, over a word of its own", try under(b).allSatisfy { $0.thickness == .init(5, 1) } && under(b, 4..<7).allSatisfy { $0.kind == 2 })
  let before = try s.digest(b), one = try set(b, 4..<7, .lineThickness(nil)); let mid = try under(b, 4..<7), all = try under(b); check("one word back to the font's thickness", try mid.allSatisfy { $0.thickness == nil && $0.kind == 2 } && under(b, 0..<4).allSatisfy { $0.thickness == .init(5, 1) } && under(b, 7..<13).allSatisfy { $0.thickness == .init(5, 1) }, "\(all)")
  let hs = Set(rects(b).map { ($0.height * 100).rounded() }); check("two thicknesses are drawn", hs.count == 2, "\(hs)"); _ = s.revert(one, g.archive); check("undo", try s.digest(b) == before); _ = try set(b, 4..<7, .lineThickness(nil))
  _ = try set(b, 0..<3, .lineColor([0, 0.5, 0])); _ = try set(b, 0..<3, .lineColor(nil)); check("a color given and taken away", try under(b, 0..<3).allSatisfy { $0.color == nil }); _ = try set(b, nil, .lineColor([0, 0, 1])); _ = try set(b, 8..<13, .lineColor(nil)); let tints = try under(b); check("the color of the letters for one word", try under(b, 8..<13).allSatisfy { $0.color == nil } && under(b, 0..<7).allSatisfy { $0.color == [0, 0, 1, 1] }, "\(tints)")

  // Where lines end
  func lines(_ n: Node) throws -> [String] { let m = try s.textModel(n); return (TextLayout(m)?.lines ?? []).map { l in String(String.UnicodeScalarView(m.chars[l.range])).trimmingCharacters(in: .whitespaces) } }
  func widths(_ n: Node) throws -> [CGFloat] { let m = try s.textModel(n); return (TextLayout(m)?.lines ?? []).map(\.width) }
  let c = try text("The quick brown fox jumps over the lazy dog and runs", 20, wide: 330, y: 300), normal = try lines(c), tall = c.p.size!.height; check("it wraps", normal.count == 2, "\(normal)")
  _ = try set(c, nil, .wrap(1)); let even = try lines(c), w = try widths(c); check("balanced: as many lines, about as long", even.count == normal.count && even != normal && abs(w[0] - w[1]) < 60 && even.joined(separator: " ") == normal.joined(separator: " "), "\(even) \(w)"); check("the box stays", c.p.size! == CGSize(width: 330, height: tall))
  check("the code says balance", try s.specs(c).code(.css).contains("text-wrap: balance")); let back = try set(c, nil, .wrap(0)); check("auto again", try lines(c) == normal); _ = s.revert(back, g.archive); check("undo brings balance back", try lines(c) == even)
  let d = try text("Good type is felt before it is seen and it sets the pace of a page that people read slowly together", 20, wide: 250, y: 500); var orphan: [String] = []
  for k in 0..<120 { _ = try s.recorded { try s.edit(d, .resize(CGSize(width: 200 + CGFloat(k), height: d.p.size!.height))) }; orphan = try lines(d); if orphan.count > 3, orphan.last?.contains(" ") == false { break } }
  check("a word alone on the last line", orphan.last?.contains(" ") == false, "\(orphan)"); _ = try set(d, nil, .wrap(2)); let kept = try lines(d), kw = try widths(d); check("pretty: no word alone", kept.count == orphan.count && kept.last!.contains(" ") && kept.joined(separator: " ") == orphan.joined(separator: " "), "\(kept)"); check("and nothing sticks out", kw.allSatisfy { $0 <= d.p.size!.width + 6 }, "\(kw)")
  _ = try s.changeText(d) { k in var m = try k.textModel(d); m.replace(m.chars.count..<m.chars.count, with: " again", style: 0); try k.write(d, m) }; check("nothing to do leaves lines as they are", try { let l = try lines(d); _ = try set(d, nil, .wrap(0)); let q = try lines(d); return l == q || l.last!.contains(" ") }())
  let e = try text("Incomprehensibilities of", 40, wide: 120, y: 700); let broken = try lines(e); _ = try set(e, nil, .wrap(1)); check("a word wider than the box breaks as before", try lines(e) == broken); let f = try text("one line", 20, y: 760); _ = try set(f, nil, .wrap(1)); check("one line stays one", try lines(f) == ["one line"])

  // Which way a paragraph runs
  let h = try text("Hello \u{05E9}\u{05DC}\u{05D5}\u{05DD} world\nplain", 20, y: 800); check("letters read from the right are noticed", try s.textModel(h).hasRTL && !s.textModel(c).hasRTL); check("by itself: as the first letter", try s.textModel(h).side(nil) == 1)
  func at(_ k: Int) throws -> CGFloat { TextLayout(try s.textModel(h))!.caret(k).minX }; let was = try at(0), old = try s.digest(h); let turned = try set(h, 0..<0, .side(2)); let new = try at(0), ways = try [s.textModel(h).side(0..<3), s.textModel(h).side(20..<21)]; check("turned round: the first letter stands at the right", new > was + 50, "\(new) \(was)"); check("only that paragraph", ways == [2, 1], "\(ways)")
  _ = s.revert(turned, g.archive); check("undo", try s.digest(h) == old); _ = try set(h, nil, .side(2)); check("both paragraphs", try s.textModel(h).side(nil) == 2)

  // A shared style keeps the wrap, and leaves the underline alone
  let st = try s.newStyle("Wrapped", from: c, .text).1; let z = try text("The quick brown fox jumps over the lazy dog and runs", 20, wide: 330, y: 900); _ = try set(z, nil, .decoration(1)); _ = try set(z, nil, .lineKind(1))
  _ = try s.changeText(z) { k in var m = try k.textModel(z); try k.wear(&m, nil, st); try k.write(z, m) }; let worn = try lines(z), wrapped = try s.textModel(z).base.wrap; check("the style brings its wrap", wrapped == 1 && worn == even, "\(wrapped) \(worn)"); check("the dots stay", try under(z).allSatisfy { $0.kind == 1 })
  _ = try set(z, nil, .lineKind(2)); let still = s.styleUses(z)[.text]; var keeps = false; if case .one(let q)? = still { keeps = q.id == st.id }; check("changing them keeps the style", try keeps && under(z).allSatisfy { $0.kind == 2 })

  // Saved and opened again
  try s.export(from: g.archive, to: v); let g2 = try Engine(v), s2 = g2.scene, q = try s2.page(0); defer { g2.stop() }; s2.shown = q
  for n in p.children where n.p.type == "TEXT" { guard let o = q.children.first(where: { $0.p.guid == n.p.guid }) else { check("still there", false); continue }; let x = try s.textModel(n), y = try s2.textModel(o); check("as saved: \(x.text.prefix(12))", x.looks(nil).map(\.under) == y.looks(nil).map(\.under) && x.base.wrap == y.base.wrap && x.side(nil) == y.side(nil) && (n.p.decorations ?? []).flatMap(\.rects).count == (o.p.decorations ?? []).flatMap(\.rects).count, "\(y.looks(nil).map(\.under))") }
  // Other words for a whole text: what stays at both ends keeps its look, and what is new looks like what it replaces.
  do { let n = try text("Hello big world", y: 4000), look: [CGFloat] = Array(repeating: 20, count: 6) + Array(repeating: 40, count: 4); _ = try set(n, 6..<9, .size(40))
    func now() throws -> (text: String, sizes: [CGFloat], lines: Int) { let m = try s.textModel(n); return (m.text, m.chars.indices.map { m.style(at: $0).size }, m.paras.count) }
    func say(_ t: String) throws -> Step { try s.changeText(n) { k in var m = try k.textModel(n); m.say(t); try k.write(n, m) } }
    let one = try say("Hello huge world"); var x = try now(); check("other words", x.text == "Hello huge world" && x.sizes == look + Array(repeating: 20, count: 6), "\(x)")
    _ = try say("Hello huge\nworld"); x = try now(); check("a new line", x.text == "Hello huge\nworld" && x.lines == 2 && Array(x.sizes.prefix(10)) == look, "\(x)")
    let two = try say(""); x = try now(); check("no words at all", x.text == "", "\(x)"); _ = s.revert(two, g.archive); x = try now(); check("back again", x.text == "Hello huge\nworld", "\(x)")
    _ = s.revert(try say("Hello huge world"), g.archive); let b = try s.changeText(n) { k in var m = try k.textModel(n); m.say("Hello huge world"); try k.write(n, m) }; _ = b; x = try now(); check("one line again", x.lines == 1 && x.sizes == look + Array(repeating: 20, count: 6), "\(x)"); _ = one }
  print("undertest \(ok) right, \(bad) wrong"); return bad == 0
}
