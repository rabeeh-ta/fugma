import Foundation
import CoreGraphics
import CoreText
import FigCodec

/// figtool folder fonttest : fonts that a file asks for and this Mac doesn't have, found and replaced.
func fontTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); func file(_ n: String) -> URL { dir.appendingPathComponent(n + ".fig") }
  let all = ["plain", "gone", "after"].map(file); defer { for x in all { try? fm.removeItem(at: x) } }
  func find(_ g: Engine) -> (lacks: Bool, gaps: [FontGap]) { let f = g.sync { FileSearch(g.scene) }; f.prepare(); let l = g.sync { SwapFinder(g.scene, f) }; return (l.lacks(in: g) { true }, l.gaps(in: g) { true }) }
  let hel = "Helvetica Neue"; check("this Mac has the fonts", Fonts.has(hel, "Medium") && Fonts.has("Arial", "Italic")); let gone = "Axial"; check("and not the other one", Fonts.styles(gone).isEmpty)

  // macOS sets its own fonts closer at some sizes. A letter is as wide as the font says, at every size.
  do {
    let system = CTFontCreateUIFontForLanguage(.system, 17, nil)!, same = { (z: CGFloat) in CTFontCreateCopyWithAttributes(system, z, nil, CTFontDescriptorCreateWithAttributes([kCTFontVariationAttribute: [0x6f70737a: 17]] as CFDictionary)) }
    var u = Array("nox3".utf16), l = [CGGlyph](repeating: 0, count: 4); CTFontGetGlyphsForCharacters(system, &u, &l, 4); func wide(_ f: CTFont) -> [Double] { Fonts.widths(f, l).map { Double($0.width / CTFontGetSize(f)) } }
    let a = wide(same(10)), b = wide(same(17)); check("a letter is as wide at 10 as at 17", Swift.zip(a, b).allSatisfy { abs($0 - $1) < 0.0002 }, "\(a) \(b)")
    var theirs = [CGSize](repeating: .zero, count: 4); CTFontGetAdvancesForGlyphs(same(17), .horizontal, l, &theirs, 4); check("macOS sets it closer", theirs[0].width / 17 < b[0] - 0.01, "\(theirs[0].width / 17) \(b[0])")
    let plain = CTFontCreateWithName("Helvetica" as CFString, 20, nil); var h = [CGGlyph](repeating: 0, count: 4), hw = [CGSize](repeating: .zero, count: 4); CTFontGetGlyphsForCharacters(plain, &u, &h, 4); CTFontGetAdvancesForGlyphs(plain, .horizontal, h, &hw, 4); check("other fonts as before", Fonts.widths(plain, h) == hw)
    // The numbers are what the format holds for this font, where it is installed.
    if Fonts.has("SF Pro", "Semibold") { var m = TextModel(); m.base.family = "SF Pro"; m.base.style = "Semibold"; m.base.size = 17; m.autoSize = 1; m.replace(0..<0, with: "9:41", style: 0); if let t = TextLayout(m) { check("a line of SF Pro", abs(t.lines[0].width - 36.457) < 0.002, "\(t.lines[0].width)") } else { check("a line of SF Pro is set", false) } } }

  // A file made with Arial, whose name is then changed to one that nobody has
  try Blank.write(to: all[0])
  do {
    let g = try Engine(all[0]), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p; check("nothing is missing in an empty file", !find(g).lacks)
    func text(_ t: String, _ at: CGFloat, _ f: String, _ st: String, on page: Node? = nil) throws -> Node { var n: Node!; _ = try s.recorded { var m = TextModel(); m.base.family = f; m.base.style = st; m.base.size = 20; m.autoSize = 1; m.replace(0..<0, with: t, style: 0); n = try s.createText(m, in: page ?? p, at: CGPoint(x: 0, y: at)); _ = try s.rename([(node: n, name: t)]) }; return n }
    func set(_ n: Node, _ r: Range<Int>?, _ c: TextChange) throws { _ = try s.changeText(n) { k in var m = try k.textModel(n); try k.restyle(&m, r, c); try k.write(n, m) } }
    _ = try text("Here", 0, hel, "Regular"); _ = try text("Plain", 40, "Arial", "Regular"); _ = try text("Bold", 80, "Arial", "Bold"); let mixed = try text("Mixed words", 120, hel, "Regular"); try set(mixed, 0..<5, .font("Arial", "Bold"))
    let hidden = try text("Hidden base", 160, "Arial", "Regular"); try set(hidden, 0..<11, .font(hel, "Regular"))     // no letter shows the layer's own font
    let body = try s.newStyle("Body", from: try text("Styled", 200, "Arial", "Regular"), .text).1, also = try text("Follows", 240, hel, "Regular"); _ = try s.wear([also], .text, body)
    let main = try s.makeComponent([try text("Part", 280, "Arial", "Italic")]).1, copy = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 400, y: 280)).1; try set(copy.children[0], nil, .font("Arial", "Bold")); _ = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 400, y: 320))
    let second = try s.addPage("Two", at: 1).1; _ = second; let q = try s.page(1); s.shown = q; _ = try text("Far", 0, "Arial", "Regular", on: q); _ = try text("Style only", 40, hel, "Medium", on: q); check("nothing is missing yet", !find(g).lacks)
    let a = Data("Arial\0".utf8), b = Data((gone + "\0").utf8), c = Data((hel + "\0Medium\0").utf8), d = Data((hel + "\0Medixm\0").utf8)
    for (i, x) in s.doc.edits { var x = x; for (from, to) in [(a, b), (c, d)] { while let r = x.range(of: from) { x.replaceSubrange(r, with: to) } }; s.doc.edits[i] = x }
    try s.export(from: g.archive, to: all[1]) }

  let g = try Engine(all[1]), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p; let had = find(g), by = Dictionary(uniqueKeysWithValues: had.gaps.map { ($0.face, $0) }); check("something is missing", had.lacks)
  func count(_ f: String, _ st: String) -> Int { by[FontFace(f, st)]?.count ?? 0 }; let say = had.gaps.map { "\($0.face.name) \($0.count)" }.joined(separator: ", ")
  check("each font and style by itself", had.gaps.count == 4, say); check("layers with the plain one", count(gone, "Regular") == 4, say); check("bold: a layer, some letters, a copy", count(gone, "Bold") == 3, say); check("in the component only once", count(gone, "Italic") == 1, say); check("a style of a font that is here", count(hel, "Medixm") == 1, say)
  check("by page", by[FontFace(gone, "Regular")]?.ways[0]?.count == 3 && by[FontFace(gone, "Regular")]?.ways[1]?.count == 1); let ways = by[FontFace(gone, "Bold")]?.ways[0] ?? []; check("the way into a copy", ways.contains { $0.count == 2 }, "\(ways)")

  let map = [FontFace(gone, "Regular"): FontFace(hel, "Light"), FontFace(gone, "Bold"): FontFace(hel, "Bold"), FontFace(gone, "Italic"): FontFace("Arial", "Italic"), FontFace(hel, "Medixm"): FontFace(hel, "Medium")]
  let clean = s.doc.edits, f = g.sync { FileSearch(s) }; f.prepare(); let (step, r) = try g.sync { try s.replaceFonts(map, f) }; check("all of them changed", r.refused.isEmpty, "\(r.refused.compactMap(\.reason))"); check("told how many", r.layers == 9, "\(r.layers)"); let left = find(g); check("nothing is missing any more", !left.lacks && left.gaps.isEmpty, left.gaps.map(\.face.name).joined(separator: ", "))
  func faces(_ s: Scene, _ page: Int, _ name: String) throws -> String { let q = try s.page(page); func look(_ n: Node) -> Node? { n.p.type == "TEXT" && n.p.name == name ? n : n.children.lazy.compactMap(look).first }; guard let n = look(q) else { return "none" }; let m = try s.textModel(n); var out: [String] = []; for i in m.chars.indices { let x = m.style(at: i).face.name; if out.last != x { out.append(x) } }; return withExtendedLifetime(q) { out.joined(separator: ", ") } }
  func right(_ s: Scene, _ w: String) throws {
    for (n, page, want) in [("Plain", 0, hel + " Light"), ("Bold", 0, hel + " Bold"), ("Mixed words", 0, hel + " Bold, " + hel + " Regular"), ("Hidden base", 0, hel + " Regular"), ("Follows", 0, hel + " Light"), ("Styled", 0, hel + " Light"), ("Part", 0, "Arial Italic"), ("Far", 1, hel + " Light"), ("Style only", 1, hel + " Medium")] { let now = try faces(s, page, n); check("\(w): \(n)", now == want, now) }
    let q = try s.page(0), st = s.sharedStyles(.text).first { $0.name == "Body" }; for n in ["Styled", "Follows"] { let k = q.children.first { $0.p.name == n }!; var on = false; if case .one(let x)? = s.styleUses(k)[.text] { on = x.id == st?.id }; check("\(w): \(n) keeps its style", on) }
    let l = q.children.filter { $0.p.type == "INSTANCE" }.map { try? s.textModel($0.children[0]).base.face.name }; check("\(w): the copies", l.contains(hel + " Bold") && l.contains("Arial Italic"), "\(l)") }
  try right(s, "now"); let after = s.doc.edits; try s.export(from: g.archive, to: all[2]); do { let e = try Engine(all[2]); defer { e.stop() }; check("opened again: nothing is missing", !find(e).lacks); try right(e.scene, "opened again") }
  let back = g.sync { s.revert(step, g.archive) }; check("one undo", clean.allSatisfy { s.doc.edits[$0.key] == $0.value } && s.doc.edits.filter { clean[$0.key] == nil }.isEmpty); check("then it is missing again", find(g).gaps.count == 4); _ = g.sync { s.revert(back, g.archive) }; check("and done again", s.doc.edits == after); g.sync { s.finishStyles() }; for (i, d) in s.doc.edits where after[i] != d { check("nothing left to do then", false, "\(i) \(s.doc.edits[i]?.count ?? -1) for \(after[i]?.count ?? -1) \(s.kind(i))") }
  do { _ = try s.replaceFonts([FontFace(hel, "Light"): FontFace(gone, "Bold")], f); check("no font that isn't here", false) } catch let e as Refusal { check("no font that isn't here", e.message.contains(gone)) }
  // The two halves by themselves: what follows a style, and the letters that are changed one by one.
  struct Stop: Error {}
  func same(_ w: String, _ kept: [Int: Data], _ now: [Int: Data]) { let off = Set(now.keys).union(kept.keys).filter { now[$0] != kept[$0] }.sorted(); check(w, off.isEmpty, "\(off.map { "\($0) \((try? s.layer($0))?.p.name ?? "none") \(s.unlike(now[$0], kept[$0]))" })") }
  let calm = s.doc.edits, own = try s.sharedStyles(.text).filter(\.isOwn); for st in own { do { _ = try s.recorded { _ = try s.change(st, .text(.font("Arial", "Regular"))); s.finishStyles(); throw Stop() }; check("a style, stopped", false) } catch is Stop {}; same("a style, stopped: \(st.name)", calm, s.doc.edits) }
  let light = FontFace(hel, "Light"), arial = FontFace("Arial", "Regular"), places = SwapFinder(s, f).all([light: arial])
  for stop in 1...4 { var n = 0; do { let r = try s.swap(places, .faces([light: arial])) { _ in n += 1; return n < stop }; _ = s.revert(r.step, g.archive); same("letters, taken back", calm, s.doc.edits) } catch is CancellationError { same("letters, stopped at \(stop)", calm, s.doc.edits) } }
  var n = 0; let kept = s.doc.edits; do { _ = try s.replaceFonts([FontFace(hel, "Light"): FontFace("Arial", "Regular")], f) { _ in n += 1; return n < 3 }; check("stopped halfway", false) } catch is CancellationError { let now = s.doc.edits, off = Set(now.keys).union(kept.keys).filter { now[$0] != kept[$0] }.sorted(); check("stopped halfway: all as it was", off.isEmpty, "\(off.map { "\($0) \((try? s.layer($0))?.p.name ?? "none") \(s.kind($0)) \(now[$0]?.count ?? -1) for \(kept[$0]?.count ?? -1) \(s.unlike(now[$0], kept[$0]))" })") }
  print("fonttest: \(ok) checks passed, \(bad) failed"); return withExtendedLifetime(g) { bad == 0 } }
