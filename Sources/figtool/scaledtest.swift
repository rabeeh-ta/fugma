import Foundation
import CoreGraphics
import FigCodec

/// figtool folder scaledtest : copies that show their component larger or smaller: words, looks of their own, layout and detaching.
func scaledTest(_ dir: URL) throws -> Bool {
  let k = try PartsKit("scaledtest", dir), s = k.s, p = k.p, all = CGRect(x: 0, y: 0, width: 1200, height: 900), times: CGFloat = 1.5
  /// Every length of `b` is that of `a` times k. The first difference, or nil. A text that was arranged anew is rounded up to whole pixels
  /// at the size it is drawn, so it, and what stands beside it, may be a little off.
  func unlike(_ b: Node, _ a: Node, _ k: CGFloat, _ way: String = "", root: Bool = true) -> String? {
    let at = way + "/" + (a.p.name ?? ""); func near(_ x: CGFloat, _ y: CGFloat) -> Bool { abs(x - y * k) < 0.03 }; func about(_ x: CGFloat, _ y: CGFloat) -> Bool { abs(x - y * k) < 3.1 }; func no(_ w: String, _ x: Any, _ y: Any) -> String { "\(at) \(w): \(x), component \(y)" }
    let x = b.p.size ?? .zero, y = a.p.size ?? .zero; if !about(x.width, y.width) || !about(x.height, y.height) { return no("size", x, y) }
    let t = b.p.transform ?? .identity, u = a.p.transform ?? .identity; if !root, !about(t.tx, u.tx) || !about(t.ty, u.ty) { return no("place", (t.tx, t.ty), (u.tx, u.ty)) }
    if !near(b.p.strokeWeight ?? 0, a.p.strokeWeight ?? 0) { return no("stroke", b.p.strokeWeight ?? 0, a.p.strokeWeight ?? 0) }
    func lengths(_ n: Node) -> [[CGFloat]] { let gaps: [CGFloat] = [n.p.gap ?? 0] + n.pads; return [n.p.radii ?? [], n.p.dash ?? [], gaps, [n.p.fontSize ?? 0]] }
    for (n, m) in Swift.zip(lengths(b), lengths(a)) where n.count != m.count || Swift.zip(n, m).contains(where: { !near($0, $1) }) { return no("lengths", n, m) }
    let e = b.p.effects ?? [], f = a.p.effects ?? []; if e.count != f.count || Swift.zip(e, f).contains(where: { !near($0.radius, $1.radius) || !near($0.offset.y, $1.offset.y) || !near($0.spread, $1.spread) }) { return no("effects", e.map(\.radius), f.map(\.radius)) }
    let g = b.p.glyphs ?? [], h = a.p.glyphs ?? []; if b.p.text != a.p.text { return no("words", b.p.text ?? "", a.p.text ?? "") }; if g.count != h.count || Swift.zip(g, h).contains(where: { !near($0.size, $1.size) || !about($0.position.x, $1.position.x) || !about($0.position.y, $1.position.y) }) { return no("letters", g.first.map { "\(g.count) \($0.size) \($0.position)" } ?? "none", h.first.map { "\(h.count) \($0.size) \($0.position)" } ?? "none") }
    if b.children.count != a.children.count { return no("layers", b.children.count, a.children.count) }; for (c, d) in Swift.zip(b.children, a.children) { if let w = unlike(c, d, k, at, root: false) { return w } }; return nil }
  /// The same picture, one larger than the other. Letters and corners differ by a shade along their edges.
  func pictures(_ b: Node, _ a: Node, _ k0: CGFloat) -> Int { let r = a.pageFrame.insetBy(dx: -20, dy: -20), q = CGRect(x: b.pageFrame.minX - 20 * k0, y: b.pageFrame.minY - 20 * k0, width: r.width * k0, height: r.height * k0); let x = k.picture(q), y = k.picture(r, scale: k0), n = PartsKit.differs(x, y, by: 60); if n >= 200 { let w = Int(q.width.rounded(.up)); for (i, d) in [x, y].enumerated() { PartsKit.save(d, w, dir.appendingPathComponent("differs\(i).png")) }; print("   looked at \(q) and \(r), \(x.count) \(y.count)") }; return n }
  func even(_ n: Node) throws { let o = n.pageFrame.origin, to = CGPoint(x: (o.x / 2).rounded() * 2, y: (o.y / 2).rounded() * 2); if to != o { _ = try s.change([(n, [.move(to)])]) } }
  func same(_ w: String, _ b: Node, _ a: Node, _ k0: CGFloat = 1.5) { let d = unlike(b, a, k0); k.check(w + ": as in the component, larger", d == nil, d ?? ""); if sizes(b).elementsEqual(sizes(a), by: { abs($0.width - $1.width * k0) < 0.03 && abs($0.height - $1.height * k0) < 0.03 }) { let n = pictures(b, a, k0); k.check(w + ": and drawn that way", n < 200, "\(n)") } }
  func sizes(_ n: Node) -> [CGSize] { [n.p.size ?? .zero] + n.children.flatMap(sizes) }
  /// A copy in its own measure next to one taken apart, made as large, and changed the same way: these have to be equal to the pixel.
  func twin(_ w: String, _ n: Node, _ ref: Node) { let a = sizes(n), b = sizes(ref); k.check(w + ": as large as the same frame made larger", a.count == b.count && Swift.zip(a, b).allSatisfy { abs($0.width - $1.width) < 0.01 && abs($0.height - $1.height) < 0.01 }, "\(a) \(b)")
    let d = PartsKit.differs(k.picture(n.pageFrame.insetBy(dx: -30, dy: -30)), k.picture(ref.pageFrame.insetBy(dx: -30, dy: -30))); k.check(w + ": the same picture", d == 0, "\(d)") }
  func at(_ n: Node, _ way: String...) -> Node { way.reduce(n) { q, w in q.children.first { $0.p.name == w }! } }

  // A button: a row with a round dot, a text and another text that a property decides
  let f = try k.make("FRAME", "Button", (20, 20, 200, 60)); _ = try s.change([(f, [.fill([0.9, 0.9, 1]), .radius(8), .paint(.strokes, .add), .strokeWeight(2), .effect(.add(1)), .flow(.direction(1)), .flow(.gap(10)), .flow(.pads([12, 8, 12, 8])), .flow(.size(0, .hug)), .flow(.size(1, .hug))])])
  let dot = try k.make("ELLIPSE", "Dot", (0, 0, 20, 20), in: f); _ = try s.change([(dot, [.fill([1, 0, 0]), .paint(.strokes, .add), .strokeWeight(2), .look(.dash([4, 2]))])])
  let label = try k.words("Label", "Label", in: f, size: 16), more = try k.words("More", "More", in: f, size: 12), star = try k.make("STAR", "Star", (0, 0, 24, 24), in: f); _ = try s.change([(star, [.fill([0, 0.5, 0])])]); _ = (label, more)
  let main = try s.makeComponent([f]).1; _ = try s.makeProperty(at(main, "More"), .text, name: "Info")
  let plain = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 40, y: 200)).1; func large(_ y: CGFloat) throws -> Node { let n = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 40, y: y)).1; return try s.scale([n], by: times, about: n.pageFrame.origin).1[0] }
  var big = try large(300); same("to begin with", big, plain)

  // Words
  try k.whole("other words") { try k.say("A longer label", at(big, "Label")) }; _ = try k.say("A longer label", at(plain, "Label")); same("other words", big, plain); k.check("the component keeps its own", at(main, "Label").p.text == "Label")
  k.check("the copy grew with them", big.p.size!.width > main.p.size!.width * times + 40, "\(big.p.size!)")
  try k.whole("words of a property") { try k.say("Info in more words", at(big, "More")) }; _ = try k.say("Info in more words", at(plain, "More")); same("words of a property", big, plain); try k.again(all)
  try k.whole("a color for the text") { try s.change([(at(big, "Label"), [.fill([0, 0, 1])])]) }; _ = try s.change([(at(plain, "Label"), [.fill([0, 0, 1])])]); same("a color for the text", big, plain)
  try k.whole("bold") { try s.changeTexts([at(big, "Label")]) { _ in .font("Inter", "Bold") } }; _ = try s.changeTexts([at(plain, "Label")]) { _ in .font("Inter", "Bold") }; same("bold", big, plain)

  // The same done to a frame of that size
  do { let at0 = CGPoint(x: 700, y: 300), n = try s.scale([s.placeCopy(of: main.index, in: p, at: at0).1], by: times, about: at0).1[0], loose = try s.detach([s.placeCopy(of: main.index, in: p, at: CGPoint(x: 700, y: 420)).1]).1[0], ref = try s.scale([loose], by: times, about: loose.pageFrame.origin).1[0]
    twin("next to a frame", n, ref); for l in [n, ref] { _ = try k.say("Typed in both, a bit longer", at(l, "Label")) }; twin("next to a frame, other words", n, ref)
    for l in [n, ref] { _ = try s.changeTexts([at(l, "Label")]) { _ in .font("Inter", "Bold") }; _ = try k.say("And this one", at(l, "More")) }; twin("next to a frame, bold", n, ref); try k.again(all); _ = try s.delete([n, ref]) }

  // The component changes afterwards
  try k.whole("another gap in the component") { try s.change([(main, [.flow(.gap(20))])]) }; same("another gap in the component", big, plain)
  try k.whole("other words in the component") { try k.say("Something else", at(main, "Label")) }; same("other words in the component", big, plain); k.check("the copies keep theirs", at(big, "Label").p.text == "A longer label")
  try k.whole("larger letters in the component") { try s.changeTexts([at(main, "Label")]) { _ in .size(20) } }; same("larger letters in the component", big, plain); try k.again(all)

  // Another component in its place, and words found and replaced
  let f2 = try k.make("FRAME", "Button 2", (300, 20, 200, 60)); _ = try s.change([(f2, [.fill([1, 0.9, 0.9]), .radius(12), .flow(.direction(1)), .flow(.gap(6)), .flow(.pads([20, 10, 20, 10])), .flow(.size(0, .hug)), .flow(.size(1, .hug))])]); _ = try k.words("Label", "Label", in: f2, size: 13); let main2 = try s.makeComponent([f2]).1
  let was = big.p.size!; try k.whole("another component") { try s.swap(big, to: main2.index) }; _ = try s.swap(plain, to: main2.index); same("another component", big, plain); k.check("with the words it had", at(big, "Label").p.text == "A longer label")
  _ = try s.swap(big, to: main.index); _ = try s.swap(plain, to: main.index); same("and back", big, plain); _ = try k.say("Info in more words", at(big, "More")); _ = try k.say("Info in more words", at(plain, "More")); k.check("as large as before", abs(big.p.size!.width - was.width) < 0.05, "\(big.p.size!) \(was)")
  // Replacing goes through the records, and the page is read anew afterwards
  try k.again(all) { e, _ in
    let what = Swap.text("longer", with: "much, much longer", matchCase: false, wholeWord: false); var hits: [Place] = []; let search = FileSearch(e.scene); search.prepare(); search.refresh(); SwapFinder(e.scene, search).find(what, only: nil, in: e, live: { true }) { hits += $0 }
    let (_, r) = try e.scene.swap(hits, what), l = try e.scene.page(0).children, a = l.first { $0.index == plain.index }!, b = l.first { $0.index == big.index }!
    k.check("words replaced, in both", r.layers == 2 && r.refused.isEmpty && at(b, "Label").p.text == "A much, much longer label" && at(a, "Label").p.text == at(b, "Label").p.text, "\(r)"); let d = unlike(b, a, times); k.check("words replaced: as in the component, larger", d == nil && b.p.size!.width > big.p.size!.width + 100, d ?? "\(b.p.size!)") }

  // What the copy itself looks like
  func other(_ e: [Edit], _ f: [Edit]) throws { _ = try s.change([(plain, f)]); _ = try s.change([(big, e)]) }
  try k.whole("a wider stroke for the copy") { try s.change([(big, [.strokeWeight(6)])]) }; _ = try s.change([(plain, [.strokeWeight(4)])]); same("a wider stroke for the copy", big, plain); try other([.radius(30)], [.radius(20)]); same("round corners", big, plain)
  let before = big.p.effects![0].radius, fx = try s.change([(big, [.effect(.radius(0, 24)), .effect(.offset(0, x: 0, y: 9)), .effect(.spread(0, 3))])]), back = s.revert(fx, k.g.archive); k.check("another shadow for the copy: one undo", big.p.effects![0].radius == before && before == 6, "\(before)"); _ = s.revert(back, k.g.archive); _ = try s.change([(plain, [.effect(.radius(0, 16)), .effect(.offset(0, x: 0, y: 6)), .effect(.spread(0, 2))])]); same("another shadow for the copy", big, plain); try k.again(all)
  big = try s.scale([big], by: 1 / times, about: big.pageFrame.origin).1[0]; same("back to its first size", big, plain, 1); big = try s.scale([big], by: times, about: big.pageFrame.origin).1[0]; same("and larger again", big, plain)
  // Lengths inside it, given as large as they are drawn. Real files keep them in the measure of the component.
  func both(_ w: String, _ way: [String], _ a: [Edit], _ b: [Edit]) throws { func n(_ q: Node) -> Node { way.reduce(q) { q, w in q.children.first { $0.p.name == w }! } }; try k.whole(w) { try s.change([(n(big), a)]) }; _ = try s.change([(n(plain), b)]); same(w, big, plain) }
  func letters(_ w: String, _ a: TextChange, _ b: TextChange) throws { try k.whole(w) { try s.changeTexts([at(big, "Label")]) { _ in a } }; _ = try s.changeTexts([at(plain, "Label")]) { _ in b }; same(w, big, plain) }
  try both("its gap", [], [.flow(.gap(45))], [.flow(.gap(30))]); try both("its padding", [], [.flow(.pads([30, 15, 36, 18]))], [.flow(.pads([20, 10, 24, 12]))])
  try both("dashes inside it", ["Dot"], [.look(.dash([9, 3]))], [.look(.dash([6, 2]))]); try both("a layer in it made larger", ["Dot"], [.resize(CGSize(width: 60, height: 48))], [.resize(CGSize(width: 40, height: 32))])
  try both("an effect inside it", ["Dot"], [.effect(.add(1)), .effect(.radius(0, 15)), .effect(.offset(0, x: 3, y: 6)), .effect(.spread(0, 3))], [.effect(.add(1)), .effect(.radius(0, 10)), .effect(.offset(0, x: 2, y: 4)), .effect(.spread(0, 2))]); try both("one number of it", ["Dot"], [.effect(.radius(0, 24))], [.effect(.radius(0, 16))])
  try letters("letters of another size", .size(36), .size(24)); try letters("lines of another height", .line(.init(60, 1)), .line(.init(40, 1))); try letters("room between letters", .spacing(.init(3, 1)), .spacing(.init(2, 1))); try letters("room in percent", .spacing(.init(5, 2)), .spacing(.init(5, 2)))
  k.check("typed and shown as they are drawn", abs(at(big, "Label").p.fontSize! - 36) < 0.01, "\(at(big, "Label").p.fontSize!)"); try both("a text of a width of its own", ["Label"], [.resize(CGSize(width: 150, height: 60))], [.resize(CGSize(width: 100, height: 40))]); try k.again(all)
  do { let r = try k.make("ROUNDED_RECTANGLE", "Glow", (1100, 20, 40, 40)); _ = try s.change([(r, [.effect(.add(1)), .effect(.radius(0, 12)), .paint(.strokes, .add), .strokeWeight(3), .look(.dash([5, 5]))])])
    let look = try s.look(copied: r); try k.whole("a look pasted into it") { try s.wear(look, on: [at(big, "Dot")], k.g.archive).step }; let d = at(big, "Dot"); k.check("as large as where it was copied", abs(d.p.effects![0].radius - 12) < 0.01 && d.p.dash?.allSatisfy { abs($0 - 5) < 1e-4 } == true && d.p.strokeWeight == 3, "\(d.p.effects!.map(\.radius)) \(d.p.dash ?? []) \(d.p.strokeWeight ?? 0)")
    let back = try s.look(copied: d); _ = try s.wear(back, on: [r], k.g.archive); k.check("and copied out of it again", abs(r.p.effects![0].radius - 12) < 0.01 && r.p.dash?.allSatisfy { abs($0 - 5) < 1e-4 } == true, "\(r.p.effects!.map(\.radius))"); _ = try s.wear(look, on: [at(plain, "Dot")], k.g.archive)
    let st = try s.newStyle("Shade", from: r, .effect).1; for (w, l) in [("an effect style inside it", ["Dot"]), ("an effect style on it", [])] { func n(_ q: Node) -> Node { l.reduce(q) { q, w in q.children.first { $0.p.name == w }! } }
      try k.whole(w) { try s.wear([n(big)], .effect, st) }; _ = try s.wear([n(plain)], .effect, st); let a = n(big).p.effects ?? [], b = n(plain).p.effects ?? []; k.check(w + ": grows with it, as everything in it", a.count == b.count && a.count == 1 && abs(a[0].radius - b[0].radius * times) < 0.01, "\(a.map(\.radius)) \(b.map(\.radius))") }
    try k.again(all); _ = try s.delete([r]) }
  try k.whole("reset") { try s.reset(big, s.differences(big)) }; let new = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 700, y: 200)).1; same("reset", big, new)

  // Held to the sides instead of in a row
  let card = try k.make("FRAME", "Card", (20, 500, 200, 100)); _ = try s.change([(card, [.fill([1, 1, 0.8])])]); let bar = try k.make("ROUNDED_RECTANGLE", "Bar", (10, 10, 180, 20), in: card), mark = try k.make("STAR", "Mark", (170, 70, 20, 20), in: card)
  _ = try s.change([(bar, [.flow(.hold(across: 3, down: 0))]), (mark, [.flow(.hold(across: 4, down: 4)), .fill([1, 0, 0])])]); let inner = try s.placeCopy(of: main.index, in: card, at: CGPoint(x: 30, y: 540)).1; _ = try s.scale([inner], by: 0.8, about: inner.pageFrame.origin); let cards = try s.makeComponent([card]).1
  let c1 = try s.placeCopy(of: cards.index, in: p, at: CGPoint(x: 700, y: 500)).1, c2 = try s.scale([s.placeCopy(of: cards.index, in: p, at: CGPoint(x: 700, y: 680)).1], by: times, about: CGPoint(x: 700, y: 680)).1[0]; same("a copy with a copy in it", c2, c1)
  try k.whole("a scaled copy gets wider") { try s.change([(c2, [.resize(CGSize(width: 390, height: 180))])]) }; _ = try s.change([(c1, [.resize(CGSize(width: 260, height: 120))])]); same("a scaled copy gets wider", c2, c1)
  try k.whole("words two copies deep") { try k.say("Deep down", at(c2, "Button", "Label")) }; _ = try k.say("Deep down", at(c1, "Button", "Label")); same("words two copies deep", c2, c1)
  _ = try s.change([(at(c2, "Button", "Dot"), [.strokeWeight(6)]), (at(c2, "Bar"), [.radius(9)]), (at(c2, "Button"), [.opacity(0.7)])]); _ = try s.change([(at(c1, "Button", "Dot"), [.strokeWeight(4)]), (at(c1, "Bar"), [.radius(6)]), (at(c1, "Button"), [.opacity(0.7)])]); same("other changes in it", c2, c1); try k.again(all)

  k.refused("a size where a copy was scaled inside another") { _ = try s.changeTexts([at(c2, "Button", "Label")]) { _ in .size(30) } }; k.refused("an effect there") { _ = try s.change([(at(c2, "Button", "Dot"), [.effect(.add(1))])]) }; k.refused("a gap there") { _ = try s.change([(at(c2, "Button"), [.flow(.gap(40))])]) }; same("nothing of that stays", c2, c1)

  // Detaching
  func detach(_ w: String, _ n: Node) throws -> Node {
    let r = n.pageFrame.insetBy(dx: -30, dy: -30), seen = k.picture(r), was = PartsKit.text(n, s).split(separator: "\n").dropFirst(); var out: Node!
    try k.whole(w) { let (st, l) = try s.detach([n]); out = l[0]; return st }; let d = PartsKit.differs(seen, k.picture(r)); k.check(w + ": the same picture", d == 0, "\(d)"); k.check(w + ": a frame", out.p.type == "FRAME" && out.children.allSatisfy { !$0.insideInstance })
    _ = was; return p.children.first { $0.p.type == "FRAME" && abs($0.pageFrame.minX - n.pageFrame.minX) < 0.01 && abs($0.pageFrame.minY - n.pageFrame.minY) < 0.01 }! }
  _ = try k.say("Apart", at(big, "Label")); _ = try k.say("Apart", at(new, "Label")); _ = try s.change([(big, [.effect(.radius(0, 30))])]); _ = try s.change([(new, [.effect(.radius(0, 20))])])
  // The component's strokes follow a style, and the copy has none: they don't come back with the style.
  do { let f = try k.make("FRAME", "Lined", (300, 700, 80, 40)); _ = try s.change([(f, [.fill([1, 1, 1]), .paint(.strokes, .add), .strokeWeight(4)])]); _ = try s.newStyle("Edge", from: f, .stroke); let m = try s.makeComponent([f]).1, n = try s.placeCopy(of: m.index, in: p, at: CGPoint(x: 420, y: 700)).1
    k.check("a stroke from the component", n.p.strokes?.isEmpty == false); _ = try s.emptyStrokes(of: n); k.check("the copy has none", n.p.strokes?.isEmpty != false); let q = try detach("detached without its strokes", n); k.check("none after detaching either", q.p.strokes?.isEmpty != false, "\(q.p.strokes?.count ?? -1)"); _ = try s.delete([q, m]) }
  let one = try detach("detached", big), two = try detach("detached at its own size", new); same("detached", one, two); k.check("the text is as large as it looked", abs(at(one, "Label").p.fontSize! - 30) < 0.01, "\(at(one, "Label").p.fontSize!)"); k.check("and the gap", abs(one.p.gap! - 30) < 0.01)
  _ = try k.say("Apart again", at(one, "Label")); _ = try k.say("Apart again", at(two, "Label")); k.check("changed afterwards, as any text", at(one, "Label").p.text == "Apart again" && abs(one.p.size!.width - two.p.size!.width * times) <= 3.1 && abs(at(one, "Label").p.fontSize! - 30) < 0.01, "\(one.p.size!) \(two.p.size!)")
  let d2 = try detach("a copy with a copy in it, scaled", c2), d1 = try detach("a copy with a scaled copy in it", c1); same("a copy with a copy in it", d2, d1); k.check("the copy in it stays one", at(d2, "Button").p.type == "INSTANCE" && abs(at(d2, "Button").p.factor! - 1.2) < 1e-4 && abs(at(d1, "Button").p.factor! - 0.8) < 1e-4)
  _ = try k.say("Still a copy", at(d2, "Button", "Label")); _ = try k.say("Still a copy", at(d1, "Button", "Label")); same("and takes words", d2, d1); try k.again(all)


  // Files from Figma also note how long everything in a scaled copy is drawn. A change, in the copy or in the component, must not stay hidden behind that.
  do { let o0 = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 1800, y: 200)).1, o = try s.scale([o0], by: times, about: o0.pageFrame.origin).1[0], f = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 1800, y: 360)).1; try even(o); try even(f)
    _ = try s.noteDrawnLengths(in: o); let had = try s.drawnLengths(of: at(o, "Label")), dots = try s.drawnLengths(of: at(o, "Dot")); k.check("lengths noted as in a file from Figma", dots.contains("strokeWeight") && had.contains("fontSize")); same("nothing looks different for it", o, f)
    try k.whole("a stroke where one was noted") { try s.change([(at(o, "Dot"), [.strokeWeight(9)])]) }; _ = try s.change([(at(f, "Dot"), [.strokeWeight(6)])]); same("a stroke where one was noted", o, f)
    let left = try s.drawnLengths(of: at(o, "Dot")), rest = try s.drawnLengths(of: at(o, "Label")); k.check("the note for it is gone, the others stay", left.isEmpty && rest == had, "\(left) \(rest)")
    try k.whole("letters where a size was noted") { try s.changeTexts([at(o, "Label")]) { _ in .size(27) } }; _ = try s.changeTexts([at(f, "Label")]) { _ in .size(18) }; same("letters where a size was noted", o, f)
    _ = try s.noteDrawnLengths(in: o); try k.whole("a stroke in the component, with notes in its copy") { try s.change([(at(main, "Dot"), [.effect(.add(1)), .effect(.radius(0, 7))])]) }; same("a stroke in the component, with notes in its copy", o, f)
    // The same in a file that already holds the notes: the component changes, and the copy is left alone.
    try k.again(all); _ = try s.noteDrawnLengths(in: o); let v = [1, 2].map { dir.appendingPathComponent("noted\($0).fig") }; defer { for u in v { try? FileManager.default.removeItem(at: u) } }
    func open(_ u: URL, _ f: (Engine, Node, (Node) -> Node) throws -> Void) throws { let e = try Engine(u), q = try e.scene.page(0); defer { e.stop() }; e.scene.shown = q; try f(e, q) { n in q.children.first { e.scene.id($0) == s.id(n) }! }; withExtendedLifetime(q) {} }
    try s.export(from: k.g.archive, to: v[0])
    try open(v[0]) { e, _, find in let t = e.scene, o2 = find(o), f2 = find(f), m2 = find(main); let has = try t.drawnLengths(of: at(o2, "Dot")); k.check("noted in the file", has.contains("effects") && has.contains("strokeWeight"), "\(has)")
      _ = try t.change([(at(m2, "Dot"), [.effect(.radius(0, 11))])]); let d = unlike(o2, f2, times); k.check("the copy follows its component", abs((at(o2, "Dot").p.effects?.last?.radius ?? 0) - 11 * times) < 0.01 && d == nil, "\(at(o2, "Dot").p.effects?.map(\.radius) ?? []) \(d ?? "")"); try t.export(from: e.archive, to: v[1]) }
    try open(v[1]) { e, _, find in let o3 = find(o), last = try e.scene.drawnLengths(of: at(o3, "Dot")); k.check("what no longer holds isn't written", !last.contains("effects") && last.contains("strokeWeight"), "\(last)"); k.check("and it looks right", abs((at(o3, "Dot").p.effects?.last?.radius ?? 0) - 11 * times) < 0.01) }
    _ = try s.delete([o, f]) }

  // What is hidden in a copy gives up its room, as in a frame, and gets it back. At its own size, larger, and in a copy inside another one.
  do { let row = try k.make("FRAME", "Row", (300, 600, 200, 40)); _ = try s.change([(row, [.fill([1, 1, 1]), .flow(.direction(1)), .flow(.gap(8)), .flow(.pads([8, 8, 8, 8])), .flow(.size(0, .hug)), .flow(.size(1, .hug))])])
    for (n, w) in [("A", 16), ("B", 24), ("C", 32)] { _ = try s.change([(try k.make("ELLIPSE", n, (0, 0, w, w), in: row), [.fill([1, 0, 0])])]) }; let m = try s.makeComponent([row]).1, yes = try s.makeProperty(at(m, "A"), .visible, name: "With A").1
    let outer = try k.make("FRAME", "Outer", (300, 660, 300, 60)); _ = try s.change([(outer, [.flow(.direction(1)), .flow(.gap(4)), .flow(.size(0, .hug)), .flow(.size(1, .hug))])]); _ = try s.placeCopy(of: m.index, in: outer, at: .zero); _ = try k.make("ELLIPSE", "End", (0, 0, 10, 10), in: outer); let om = try s.makeComponent([outer]).1
    let x: [(String, Node, [String])] = [("in a copy", try s.placeCopy(of: m.index, in: p, at: CGPoint(x: 700, y: 600)).1, []), ("in a copy in a copy", try s.placeCopy(of: om.index, in: p, at: CGPoint(x: 700, y: 660)).1, ["Row"]), ("in a larger copy", try s.scale([s.placeCopy(of: m.index, in: p, at: CGPoint(x: 900, y: 600)).1], by: 1.5, about: CGPoint(x: 900, y: 600)).1[0], [])]
    for (w, n, way) in x { let ref = try s.detach([s.placeCopy(of: (way.isEmpty ? m : om).index, in: p, at: CGPoint(x: 1000, y: 700)).1]).1[0], times: CGFloat = w.contains("larger") ? 1.5 : 1, first = PartsKit.text(n, s)
      func q(_ n: Node, _ l: String) -> Node { (way + [l]).reduce(n) { a, b in at(a, b) } }
      try k.whole("hidden " + w) { try s.change([(q(n, "B"), [.visible(false)])]) }; _ = try s.change([(q(ref, "B"), [.visible(false)])]); let d = unlike(n, ref, times); k.check("hidden " + w + ": the rest moves up", d == nil, d ?? ""); k.check("hidden " + w + ": smaller", (n.p.size?.width ?? 0) < (way.isEmpty ? m : om).p.size!.width * times - 20 * times, "\(n.p.size ?? .zero)")
      try k.whole("shown again " + w) { try s.change([(q(n, "B"), [.visible(true)])]) }; k.check("shown again " + w + ": as before", PartsKit.text(n, s) == first, PartsKit.apart(PartsKit.text(n, s), first))
      let near = way.reduce(n) { a, b in at(a, b) }; try k.whole("a property hides it " + w) { try s.setProperty(near, yes, .bool(false)) }; _ = try s.change([(q(ref, "B"), [.visible(true)])]); _ = try s.change([(q(ref, "A"), [.visible(false)])]); let e = unlike(n, ref, times); k.check("a property hides it " + w + ": the rest moves up", e == nil, e ?? ""); _ = try s.delete([ref]) }
    try k.again(all); _ = try s.delete(x.map(\.1) + [om, m]) }

  // Values that follow a variable: a color goes on following it, a length is a number of its own once it is as large as it was drawn
  let vars = try s.testVariables().1; let tag = try k.make("FRAME", "Tag", (20, 780, 80, 40)); _ = try s.change([(tag, [.fill([1, 1, 1]), .flow(.direction(1))])]); _ = try k.make("ELLIPSE", "Spot", (0, 0, 10, 10), in: tag); _ = try k.make("ELLIPSE", "Spot 2", (0, 0, 10, 10), in: tag)
  _ = try s.bind([tag], Bound.gap, to: vars.large); let tags = try s.makeComponent([tag]).1, t1 = try s.scale([s.placeCopy(of: tags.index, in: p, at: CGPoint(x: 160, y: 780)).1], by: 2, about: CGPoint(x: 160, y: 780)).1[0]
  k.check("a gap from a variable, twice as large", abs(t1.p.gap! - 48) < 0.01, "\(t1.p.gap!)")
  // Words that follow a variable, in a mode where they are longer: as large as the same copy in its own size
  do { let m = s.modes, set = try m.addSet("Tongue", modes: ["Short", "Long"]).1, ways = m.modes(of: set).map(\.id), v = try m.add([.init("greeting", .text, [.text("Hi"), .text("Good morning")])], to: set).1[0]
    let card = try k.make("FRAME", "Card", (600, 780, 80, 40)); _ = try s.change([(card, [.fill([1, 1, 1]), .flow(.direction(1)), .flow(.size(0, .hug)), .flow(.size(1, .hug))])]); let word = try k.words("Hi", "Word", in: card, at: .zero); _ = try s.bind([word], Bound.words, to: v); let whole = try s.makeComponent([card]).1
    let small = try s.placeCopy(of: whole.index, in: p, at: CGPoint(x: 1800, y: 600)).1, big0 = try s.placeCopy(of: whole.index, in: p, at: CGPoint(x: 1800, y: 780)).1, large = try s.scale([big0], by: 1.5, about: big0.pageFrame.origin).1[0]; try even(small); try even(large); same("words from a variable", large, small)
    _ = try m.choose(ways[1], for: set, on: [small, large]); Relook.all(s, p); k.check("the other words", at(large, "Word").p.text == "Good morning" || (at(large, "Word").p.glyphs?.count ?? 0) > 10, "\(at(large, "Word").p.glyphs?.count ?? 0)"); same("words from a variable in another mode", large, small); _ = try s.delete([small, large, whole]) }
  try k.whole("a blur from a variable, in the component") { try s.change([(at(tags, "Spot"), [.effect(.add(1)), .effect(.bind(0, .blur, vars.large))])]) }; k.check("twice as large in the copy", abs((at(t1, "Spot").p.effects?.first?.radius ?? 0) - 48) < 0.01, "\(at(t1, "Spot").p.effects?.map(\.radius) ?? [])")
  try k.whole("a blur from a variable, in the copy") { try s.change([(at(t1, "Spot 2"), [.effect(.add(1)), .effect(.bind(0, .blur, vars.large))])]) }; k.check("as large as in one that has it from the component", abs((at(t1, "Spot 2").p.effects?.first?.radius ?? 0) - 48) < 0.01, "\(at(t1, "Spot 2").p.effects?.map(\.radius) ?? [])")
  let t2 = try detach("a gap from a variable", t1); k.check("is a number after detaching", abs(t2.p.gap! - 48) < 0.01 && s.bindings(t2).isEmpty, "\(t2.p.gap!) \(s.bindings(t2))"); try k.again(all)

  // No file shows how large the contents of a slot are written in a scaled copy. What needs that is refused
  // before anything is lost, and everything else is shown as it is written.
  func can(_ w: String, _ f: () throws -> Step) throws { let was = k.now, st = try f(), new = k.now; let file = try PartsKit.text(s.page(0), s); k.check(w + ": as written", file == new, "\n" + PartsKit.apart(new, file)); _ = s.revert(st, k.g.archive); k.check(w + ": undone", k.now == was, "\n" + PartsKit.apart(k.now, was)) }
  func not(_ w: String, _ f: () throws -> Void) { let was = k.now; k.refused(w, f); k.check(w + ": nothing changed", k.now == was, "\n" + PartsKit.apart(k.now, was)) }
  let holder0 = try k.make("FRAME", "Holder", (20, 900, 200, 100)); _ = try s.change([(holder0, [.fill([1, 1, 1]), .flow(.direction(2)), .flow(.size(0, .hug)), .flow(.size(1, .hug))])]); let hole = try k.make("FRAME", "Hole", (0, 0, 120, 40), in: holder0); _ = try s.change([(hole, [.flow(.direction(2)), .flow(.size(0, .hug)), .flow(.size(1, .hug))])]); _ = try k.words("Default", "Default", in: hole)
  let holder = try s.makeComponent([holder0]).1; _ = try s.makeProperty(at(holder, "Hole"), .slot, name: "Content"); let h = try s.placeCopy(of: holder.index, in: p, at: CGPoint(x: 400, y: 900)).1
  let words = try k.words("In the slot", "Filled", in: p, at: CGPoint(x: 700, y: 950)), extra = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 800, y: 1000)).1, spare = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 800, y: 1100)).1; _ = try s.move([words, extra], into: s.slots(of: h)[0], at: 0)
  do { let h = try s.scale([h], by: 1.5, about: h.pageFrame.origin).1[0], hole = s.slots(of: h)[0], t = at(hole, "Filled"), c = hole.children.first { $0.p.type == "INSTANCE" }!
    let laid = try PartsKit.text(s.page(0), s); k.check("a larger copy with a filled slot is as written", k.now == laid, "\n" + PartsKit.apart(k.now, laid))
    k.check("a filled slot grows with its copy", abs(t.p.size!.height - 25.5) < 0.01, "\(t.p.size!)"); k.check("said before typing", s.closed(t) != nil && s.closed(at(c, "Label")) != nil && s.closed(t, text: false) == nil && s.unfit(t, .size(20)) != nil)
    not("words in the slot") { _ = try k.say("Typed", t) }; not("words in a copy in the slot") { _ = try k.say("Typed", at(c, "Label")) }; not("their size") { _ = try s.changeTexts([t]) { _ in .size(30) } }; not("a stroke in the slot") { _ = try s.change([(at(c, "Dot"), [.strokeWeight(5)])]) }; not("a property in the slot") { _ = try s.setProperty(c, s.properties(c)[0].id, .text("new")) }
    not("moving into the slot") { _ = try s.move([spare], into: hole, at: 0) }; not("deleting in the slot") { _ = try s.delete([t]) }; not("hiding in the slot") { _ = try s.change([(t, [.visible(false)])]) }; not("detaching in the slot") { _ = try s.detach([c]) }; not("detaching a scaled copy with a filled slot") { _ = try s.detach([h]) }
    try can("a color in the slot") { try s.change([(t, [.fill([1, 0, 0])])]) }; try can("a color in a copy in the slot") { try s.change([(at(c, "Label"), [.fill([1, 0, 0])])]) }; try can("a faint copy in the slot") { try s.change([(c, [.opacity(0.5)])]) }; try can("another component in the slot") { try s.swap(c, to: main2.index) }
    try can("a wider copy with a filled slot") { try s.change([(h, [.resize(CGSize(width: h.p.size!.width + 50, height: h.p.size!.height))])]) }; try can("other words in the component's slot") { try k.say("Longer default words", at(holder, "Hole", "Default")) }; try can("the slot emptied") { try s.resetSlot(hole) }; try k.again(CGRect(x: 0, y: 0, width: 1200, height: 1500), slots: true) }
  let mixed = try k.make("FRAME", "Mixed", (20, 1200, 200, 100)), sizes2 = try k.words("Large small", "Two", in: mixed); _ = try s.changeText(sizes2) { s in var m = try s.textModel(sizes2); try s.restyle(&m, 0..<5, .size(30)); try s.write(sizes2, m) }
  let styled = try k.words("Styled text", "Styled", in: mixed, at: CGPoint(x: 8, y: 60)); _ = try s.newStyle("Body", from: styled, .text); let mm = try s.makeComponent([mixed]).1, m1 = try s.scale([s.placeCopy(of: mm.index, in: p, at: CGPoint(x: 400, y: 1200)).1], by: 1.5, about: CGPoint(x: 400, y: 1200)).1[0]
  let m0 = try s.placeCopy(of: mm.index, in: p, at: CGPoint(x: 400, y: 1500)).1; k.check("texts with two sizes and with a style can be typed in", s.closed(at(m1, "Two")) == nil && s.closed(at(m1, "Styled")) == nil)
  func say(_ w: String, _ n: Node) throws -> Step { try s.changeText(n) { s in var m = try s.textModel(n); m.replace(3..<4, with: w, style: m.ids[3]); try s.write(n, m) } }
  try k.whole("a text with two sizes") { try say("xyz", at(m1, "Two")) }; _ = try say("xyz", at(m0, "Two")); same("a text with two sizes", m1, m0); k.check("still two", Set(at(m1, "Two").p.glyphs!.map { ($0.size * 10).rounded() }).count == 2)
  try can("words of a text with a style") { try k.say("Another", at(m1, "Styled")) }; k.check("nothing says no before it is made", s.unfit(at(m1, "Styled"), .font("Inter", "Bold")) == nil && s.unfit(at(m1, "Styled"), .color([1, 0, 0, 1])) == nil && s.unfit(at(d2, "Button", "Label"), .font("Inter", "Bold")) == nil)
  try k.whole("bold for a text with a style") { try s.changeTexts([at(m1, "Styled")]) { _ in .font("Inter", "Bold") } }; _ = try s.changeTexts([at(m0, "Styled")]) { _ in .font("Inter", "Bold") }; same("bold for a text with a style", m1, m0); try k.again(CGRect(x: 0, y: 1100, width: 1200, height: 700))
  return k.end()
}
