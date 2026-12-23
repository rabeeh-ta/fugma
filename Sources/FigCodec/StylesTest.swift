import Foundation
import CoreGraphics

/// figtool file styletest out.fig [page] : makes, uses, changes, leaves and deletes styles, takes everything back, exports, opens again and compares every record.
/// Prints numbers only, never words or names from the file.
func stylesTest(_ out: URL, _ zip: Archive, _ s: Scene, _ at: Int) throws {
  var ok = 0, bad = 0; func check(_ w: String, _ b: Bool) { if b { ok += 1 } else { bad += 1; print("FAIL", w) } }
  func ms(_ t: Double) -> String { String(format: "%.1f ms", (CFAbsoluteTimeGetCurrent() - t) * 1000) }
  func now() -> Double { CFAbsoluteTimeGetCurrent() }
  var worst = 0.0, turns = 0, areas = 0
  /// What the app does in the background, in short turns.
  func settle() { while true { let t = now(), w = s.styleWork(0.006); let took = now() - t; if took > 0.016 { print("   long turn", String(format: "%.1f ms", took * 1000), s.styles.spreads.last?.last ?? "") }; worst = max(worst, took); turns += 1; switch w { case .idle: return; case .search(let f): let t = now(); f(); print("   looked through the file in", ms(t)); case .more(let r): areas += r.count } } }
  func paints(_ i: Int, _ f: String) -> Data? { try? s.own(i)[f] }
  func same(_ a: [Int: Data], _ b: [Int: Data]) -> Bool { func full(_ d: [Int: Data]) -> [Int: Data] { d.filter { !($0.key >= s.doc.nodes.count && $0.value.isEmpty) } }; return full(a) == full(b) }
  var t = now(); let page = try s.page(at); s.shown = page; print("page built in", ms(t)); t = now(); _ = s.findStyles(); print("styles found in", ms(t), s.findStyles().count)
  t = now(); let kinds: [StyleKind] = [.fill, .text, .effect], had = kinds.map { s.sharedStyles($0) }; print("listed in", ms(t), had.map(\.count), "own", had.map { $0.filter(\.isOwn).count })
  var plain: [Node] = [], texts: [Node] = [], copied: [Node] = [], todo = page.children
  while let n = todo.popLast() { if plain.count > 400, texts.count > 200, copied.count > 200 { break }; if n.p.visible == false { continue }; todo += n.children
    if n.p.type == "TEXT" { if let m = try? s.textModel(n), m.missingFonts.isEmpty, !m.hasLists, !m.trims, m.chars.count > 2 { if n.insideInstance { copied.append(n) } else if s.obstacle(n) == nil { texts.append(n) } } }
    else if !n.insideInstance, ["FRAME", "ROUNDED_RECTANGLE"].contains(n.p.type ?? ""), n.p.fills?.first?.type == 0 { plain.append(n) } }
  print("layers to try: \(plain.count) shapes, \(texts.count) texts, \(copied.count) texts in copies"); guard plain.count > 3, texts.count > 3 else { print("too few layers on this page"); exit(2) }
  var steps: [Step] = [], states: [[Int: Data]] = [s.doc.edits]
  func did(_ x: Step) { steps.append(x); states.append(s.doc.edits) }
  let red: [CGFloat] = [0.8, 0.1, 0.2]

  // Equal words are arranged once during one piece of work, but a list, a list with gaps and a trimmed text aren't equal to a plain one.
  try s.shelved { var m = TextModel(); m.replace(0..<0, with: "one\ntwo", style: 0); m.base = try s.textModel(texts[0]).base; m.autoSize = 1
    var list = m; for i in list.paras.indices { list.paras[i].kind = 2; list.paras[i].level = 1 }; var wide = list; wide.listGap = 30; var trim = m; trim.snug = true
    let all = [m, list, wide, trim], l = all.map { s.laid($0)?.size ?? .zero }, alone = all.map { TextLayout($0)?.size ?? .zero }
    check("equal texts share a layout, others don't", l == alone); check("a list is laid out as a list", l[1].width > l[0].width && l[2].height > l[1].height && l[3].height < l[0].height); if bad > 0 { print("   sizes", l, alone) } }

  // Lists, links, letter case, lines and cutting off, on texts with and without a shared style.
  var said: [Int: (paras: [TextParagraph], looks: [TextStyle], most: Int)] = [:]
  for shared in [true, false] { guard let n = texts.dropFirst(6).first(where: { n in said[n.index] == nil && (try? s.textModel(n))?.sharesStyle == shared }) else { print("no text with shared \(shared)"); continue }
    let was = s.doc.edits, first = try s.textModel(n), high = n.p.size?.height ?? 0; func edit(_ r: Range<Int>?, _ c: TextChange) throws { did(try s.changeText(n) { k in var m = try k.textModel(n); try k.restyle(&m, r, c); try k.write(n, m) }) }
    let start = steps.count; did(try s.changeText(n) { k in var m = try k.textModel(n); m.replace(0..<m.chars.count, with: "one\ntwo\nthree", style: 0); try k.write(n, m) })
    try edit(nil, .list(2)); try edit(4..<7, .indent(1)); var m = try s.textModel(n); check("bullets", m.paras.map(\.kind) == [2, 2, 2] && m.paras.map(\.level) == [1, 2, 1] && m.list(nil) == 2)
    var c = m; try s.restyle(&c, 9..<9, .indent(1)); check("a caret moves only its own item", c.paras.map(\.level) == [1, 2, 2]); try s.restyle(&c, 0..<0, .list(0)); check("a caret ends only its own item", c.paras.map(\.kind) == [0, 2, 2])
    let l = TextLayout(m); check("items stand in from the edge", l.map { $0.marks.filter(\.lead).count == 3 } ?? false)
    try edit(nil, .list(1)); m = try s.textModel(n); check("numbers", m.markers() == ["1.", "a.", "2."]); try edit(0..<3, .link("https://example.com")); try edit(4..<7, .decoration(2)); try edit(8..<13, .textCase(1))
    m = try s.textModel(n); check("link", s.address(m.looks(0..<3)[0]) == "https://example.com" && m.looks(0..<3).allSatisfy { $0.decoration == 1 }); check("struck", m.looks(4..<7).allSatisfy { $0.decoration == 2 }); check("upper case", m.looks(8..<13).allSatisfy { $0.textCase == 1 } && m.looks(0..<3).allSatisfy { $0.textCase == first.base.textCase })
    check("the style stays", m.sharesStyle == shared); try edit(nil, .autoSize(2)); try edit(nil, .maxLines(2)); m = try s.textModel(n); check("cut off after two lines", m.maxLines == 2 && (TextLayout(m)?.shown ?? -1) > 0)
    said[n.index] = (m.paras, m.looks(nil), m.maxLines); var back: [Step] = []; for x in steps[start...].reversed() { back.append(s.revert(x)) }; check("text goes back exactly", same(s.doc.edits, was) && n.p.size?.height == high); for (k, x) in back.reversed().enumerated() { steps[start + k] = s.revert(x) } }

  // A colour style: made, given to others, changed, and followed by a copy of a component.
  t = now(); let (s1, fill) = try s.newStyle("Check / Red", from: plain[0], .fill); did(s1); print("colour style made in", ms(t))
  check("listed", s.sharedStyles(.fill).contains { $0.id == fill.id && $0.isOwn && $0.title == "Red" && $0.folder == "Check" })
  if case .one(let u)? = s.styleUses(plain[0])[.fill] { check("the layer uses it", u.id == fill.id) } else { check("the layer uses it", false) }
  t = now(); did(try s.wear(Array(plain[1...3]), .fill, fill)); print("given to 3 in", ms(t)); did(try s.wear([plain[1]], .stroke, fill))
  check("same paint", paints(plain[2].index, "fillPaints") == paints(fill.node, "fillPaints") && paints(plain[1].index, "strokePaints") == paints(fill.node, "fillPaints"))
  t = now(); did(try s.change(fill, .paint(.color(0, red)), first: [plain[0]])); print("colour changed in", ms(t)); check("first layer at once", plain[0].p.fills?.first?.color.prefix(3).elementsEqual(red) { abs($0 - $1) < 1e-4 } == true)
  settle(); states[states.count - 1] = s.doc.edits; check("everyone follows", (0...3).allSatisfy { paints(plain[$0].index, "fillPaints") == paints(fill.node, "fillPaints") && plain[$0].p.fills?.first?.color.prefix(3).elementsEqual(red) { abs($0 - $1) < 1e-4 } == true })
  if let c = copied.first {
    did(try s.wear([c], .fill, fill)); if case .one(let u)? = s.styleUses(c)[.fill] { check("used inside a copy", u.id == fill.id) } else { check("used inside a copy", false) }; check("copy has the paint", c.p.fills?.first?.color.prefix(3).elementsEqual(red) { abs($0 - $1) < 1e-4 } == true)
    did(try s.change(fill, .paint(.color(0, [0.1, 0.5, 0.3])))); settle(); states[states.count - 1] = s.doc.edits; check("copy follows", abs((c.p.fills?.first?.color[1] ?? 0) - 0.5) < 1e-3)
    did(try s.leave([c], .fill)); check("copy left", { if case .one? = s.styleUses(c)[.fill] { return false }; return true }()); check("copy keeps its colour", abs((c.p.fills?.first?.color[1] ?? 0) - 0.5) < 1e-3) }
  did(try s.leave([plain[3]], .fill)); check("left", paints(plain[3].index, "styleIdForFill") == nil && paints(plain[3].index, "fillPaints") == paints(fill.node, "fillPaints"))

  // Effects.
  did(try s.change([(plain[0], [.effect(.clear), .effect(.add(1))])])); let (s2, shade) = try s.newStyle("Check shadow", from: plain[0], .effect); did(s2); did(try s.wear([plain[1], plain[2]], .effect, shade))
  did(try s.change(shade, .effect(.radius(0, 33)), first: [])); settle(); states[states.count - 1] = s.doc.edits; check("effects follow", (0...2).allSatisfy { plain[$0].p.effects?.first?.radius == 33 && paints(plain[$0].index, "effects") == paints(shade.node, "effects") })

  // A text style: made, used on a whole text and on part of one, changed.
  let (s3, words) = try s.newStyle("Check words", from: texts[0], .text); did(s3); check("text uses it", { if case .one(let u)? = s.styleUses(texts[0])[.text] { return u.id == words.id }; return false }())
  t = now(); did(try s.wear([texts[1]], .text, words)); print("text style given in", ms(t))
  let was = try s.textModel(texts[2]); did(try s.changeText(texts[2]) { k in var m = try k.textModel(texts[2]); try k.wear(&m, 0..<2, words); try k.write(texts[2], m) })
  if case .one(let u)? = s.styleUse(try s.textModel(texts[2]), 0..<2) { check("part uses it", u.id == words.id) } else { check("part uses it", false) }
  did(try s.change(words, .text(.size(31)), first: [texts[0]])); settle(); states[states.count - 1] = s.doc.edits; let a = try s.textModel(texts[0]), b = try s.textModel(texts[1]), c = try s.textModel(texts[2])
  check("texts follow", a.base.size == 31 && b.base.size == 31); check("part follows, the rest does not", c.looks(0..<2).allSatisfy { $0.size == 31 } && c.looks(2..<c.chars.count).map(\.size) == was.looks(2..<was.chars.count).map(\.size))
  check("box follows", b.autoSize != 1 || abs((texts[1].p.size?.height ?? 0) - (TextLayout(b)?.size.height ?? -1)) < 0.01)
  did(try s.changeText(texts[1]) { k in var m = try k.textModel(texts[1]); try k.restyle(&m, 0..<2, .decoration(1)); try k.write(texts[1], m) }); check("a line keeps the style", { if case .one(let u)? = s.styleUses(texts[1])[.text] { return u.id == words.id }; return false }())
  did(try s.change(words, .text(.size(22)))); settle(); states[states.count - 1] = s.doc.edits; let e = try s.textModel(texts[1]); check("lined letters follow too", e.looks(nil).allSatisfy { $0.size == 22 } && e.looks(0..<2).allSatisfy { $0.decoration == 1 })
  did(try s.leave([texts[0]], .text)); check("text left", (try? s.textModel(texts[0]))?.sharesStyle == false && (try? s.textModel(texts[0]))?.base.size == 22)
  did(try s.change(words, .name("Check / New name"))); check("renamed", s.style(at: words.node)?.title == "New name")

  // The style most texts use, inside components and on other pages too.
  if let big = had[1].filter({ $0.isOwn }).map({ st -> (SharedStyle, Int) in let r = StyleSpread(st.id, .text); StyleSearch(s, r).run(); return (st, r.found?.count ?? 0) }).filter({ TextModelCheck.usable(s, $0.0) }).max(by: { $0.1 < $1.1 }), big.1 > 0 {
    print("a style with \(big.1) records"); worst = 0; turns = 0; let old = big.0.text.size
    t = now(); did(try s.change(big.0, .text(.size(old + 3)))); print("   changed in", ms(t)); t = now(); let rest = now(); settle(); states[states.count - 1] = s.doc.edits
    print("   everything followed after", ms(rest), "in \(turns) turns, longest", String(format: "%.1f ms", worst * 1000), "records", s.spreadCount)
    t = now(); let there = s.doc.edits, back = s.revert(steps.removeLast()); print("   taken back in", ms(t)); settle(); check("a big change goes back exactly", same(s.doc.edits, states[states.count - 2]))
    t = now(); steps.append(s.revert(back)); print("   and again in", ms(t)); settle(); check("and comes again", same(s.doc.edits, there))
    // Taken back and done again halfway through.
    let half = try s.change(big.0, .text(.size(old + 5))); for _ in 0..<8 { if case .search(let f) = s.styleWork(0.006) { f() } }; let undone = s.revert(half); settle(); check("undo halfway", same(s.doc.edits, there))
    let more = s.revert(undone); settle(); check("goes on after redo", big.1 < 3 || s.style(at: big.0.node)?.text.size == old + 5 && s.spreadCount.done > 0)
    // Another change on top while the first is still on its way, then both back.
    let top = try s.change(big.0, .text(.size(old + 7))); for _ in 0..<5 { if case .search(let f) = s.styleWork(0.006) { f() } }; _ = s.revert(top); settle(); _ = s.revert(more); settle(); check("two on top of each other go back", same(s.doc.edits, there))
  } else { print("no text style of this file to change") }
  did(try s.delete(shade)); check("deleted", !s.sharedStyles(.effect).contains { $0.id == shade.id }); check("users keep the look", plain[1].p.effects?.first?.radius == 33)

  // Out, in again, and every record compared.
  s.finishStyles(); let final = try s.tidied(s.doc.changes); t = now(); try s.export(from: zip, to: out, changes: s.doc.changes); print("exported in", ms(t)); let z = try Archive(out); let again = try Scene(FigDocument(canvas: z.read("canvas.fig")!)); var differ = 0, touched = 0
  for i in s.heads.indices { let g = s.guid(of: i), d = s.doc.bytes(i); if d.isEmpty { continue }; guard let k = again.byGUID[g] else { differ += 1; continue }
    if final.edits[i] == nil { if again.doc.bytes(k) != d { differ += 1 } } else { touched += 1; if (final.edits[i] ?? d) != again.doc.bytes(k) { differ += 1 } } }
  check("\(differ) records differ after opening again", differ == 0); print("records changed:", touched)
  for (i, w) in said { let m = try again.textModel(again.byGUID[s.guid(of: i)]!); check("lists after opening", m.paras.map { [$0.kind, $0.level] } == w.paras.map { [$0.kind, $0.level] } && m.maxLines == w.most); check("letters after opening", m.looks(nil).map { [$0.decoration, $0.textCase] } == w.looks.map { [$0.decoration, $0.textCase] })
    if let l = TextLayout(m) { let d = try again.fields("DerivedTextData", again.own(again.byGUID[s.guid(of: i)]!)["derivedTextData"]!); check("glyphs in the file", try again.items("Glyph", d["glyphs"]).count == l.marks.filter { $0.emoji.isEmpty }.count) } }
  for i in 0...2 { let k = again.byGUID[s.guid(of: plain[i].index)]!; if let u = again.styleRecord(try again.own(k)["styleIdForFill"]) { check("still follows after opening", again.guid(of: u) == fill.id) } else { check("still follows after opening", false) } }
  for x in steps.reversed() { _ = s.revert(x, zip); settle() }; check("everything taken back", !s.doc.hasChanges); print(ok, "passed,", bad, "failed"); exit(bad == 0 ? 0 : 1)
}
enum TextModelCheck { static func usable(_ s: Scene, _ st: SharedStyle) -> Bool { (try? s.textModel(st.node))?.missingFonts.isEmpty == true } }
