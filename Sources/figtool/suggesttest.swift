import Foundation
import CoreGraphics
import FigCodec

/// figtool folder suggesttest : auto layout for a whole design at once. Nothing may move, and it has to follow another width.
func suggestTest(_ dir: URL) throws -> Bool {
  let b = try LayoutBench(dir, "suggest"), s = b.s; func check(_ w: String, _ q: Bool, _ more: @autoclosure () -> String = "") { b.check(w, q, more()) }
  func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
  func put(_ l: [Node], _ f: Node) throws { _ = try s.move(l, into: f, at: f.children.count) }
  func all(_ n: Node) -> [Node] { [n] + n.children.flatMap(all) }
  func same(_ a: CGRect, _ c: CGRect) -> Bool { max(abs(a.minX - c.minX), abs(a.minY - c.minY), abs(a.width - c.width), abs(a.height - c.height)) < 0.02 }
  func text(_ t: String, _ x: CGFloat, _ y: CGFloat, _ size: Double = 14) throws -> Node { var m = TextModel(); m.base.size = size; m.autoSize = 1; m.replace(0..<0, with: t, style: 0); var n: Node!; _ = try s.recorded { n = try s.createText(m, in: b.p, at: CGPoint(x: x, y: y)) }; return n }
  /// Nothing moves, every frame is in order, one undo, the file holds it.
  func did(_ w: String, _ l: [Node], new: Int) throws -> [Node] {
    let old = l.flatMap(all), was = old.map(\.pageFrame); var made: [Node] = []
    try b.whole(w) { let (st, _, m) = try s.suggestLayout(l); made = m; return st }
    let off = Swift.zip(old, was).filter { !same($0.pageFrame, $1) }; check(w + ": nothing moved", off.isEmpty, off.prefix(4).map { "\($0.p.name ?? "") \($1) -> \($0.pageFrame)" }.joined(separator: "; ") + "\n" + l.map { b.look($0) }.joined())
    let now = made.map { m in all(b.p).first { $0.index == m.index }! }; check(w + ": new frames", now.count == new, "\(now.count)\n" + l.map { b.look($0) }.joined()); check(w + ": in order", b.tidy(b.p)); try b.saved(w); return now }

  // A phone screen: a header with something at both ends, two cards and a button
  let logo = try b.box("Logo", 40, 40, x: 16, y: 16), menu = try b.box("Menu", 24, 24, x: 335, y: 24), screen = try b.box("Screen", 375, 600, "FRAME"); var cards: [[Node]] = []
  for k in 0..<2 { let y = 72 + CGFloat(k) * 96; cards.append([try b.box("Card \(k)", 343, 80, x: 16, y: y), try b.box("Picture \(k)", 48, 48, x: 32, y: y + 16), try text("Title \(k)", 92, y + 16, 16), try text("A line of words", 92, y + 40)]) }
  let button = try b.box("Button", 343, 48, x: 16, y: 264); try put([logo, menu] + cards.flatMap { $0 } + [button], screen)
  let made = try did("a screen", [screen], new: 1 + 2 + 2); let head = logo.parent!, card = cards[0][0].parent!
  check("a column", screen.way == 2 && screen.p.gap == 16 && screen.sizing(0) == .fixed && screen.children.count == 4, b.look(screen)); check("a header with a space that gives", head.way == 1 && head.spreads && head.sizing(0) == .fill && menu.parent === head, b.look(head))
  check("a card with its background", card.way == 1 && card.children[0] === cards[0][0] && cards[0][0].p.absolute == true && card.sizing(0) == .fill && card.sizing(1) == .hug, b.look(card)); check("words in a column", cards[0][2].parent === cards[0][3].parent && cards[0][2].parent!.way == 2, b.look(card)); check("names", Set(made.compactMap(\.p.name)).count == made.count && made.allSatisfy { $0.p.name!.hasPrefix("Frame ") }, "\(made.map(\.p.name))")
  let wide = try s.change([(screen, [.resize(CGSize(width: 475, height: 700))])]); check("wider: it follows", same(menu.pageFrame, r(435, 24, 24, 24)) && same(button.pageFrame, r(16, 264, 443, 48)) && same(cards[1][0].pageFrame, r(16, 168, 443, 80)) && same(logo.pageFrame, r(16, 16, 40, 40)), b.look(screen)); _ = s.revert(wide, b.g.archive)
  b.refused("a second time") { _ = try s.suggestLayout([screen]) }; do { _ = try s.suggestLayout([screen]) } catch { check("it says why", "\(error)".contains("already") || (error as? Refusal)?.message.contains("already") == true, "\(error)") }

  // Spaces of different widths, something further in, a badge, layers over each other
  let one = try b.box("One", 100, 20, x: 620, y: 20), two = try b.box("Two", 160, 16, x: 620, y: 44), go = try b.box("Go", 80, 32, x: 620, y: 84), far = try b.box("Far", 60, 20, x: 660, y: 140), f1 = try b.box("Uneven", 240, 180, x: 600, "FRAME"); try put([one, two, go, far].reversed(), f1)
  _ = try did("different spaces", [f1], new: 2); check("closer ones together", one.parent === two.parent && one.parent !== f1 && one.parent!.p.gap == 4 && go.parent === f1 && f1.p.gap == 24, b.look(f1)); check("further in", far.parent!.pads == [40, 0, 0, 0] && far.parent!.parent === f1, b.look(f1))
  let face = try b.box("Face", 60, 60, x: 920, y: 20), dot = try b.box("Dot", 14, 14, x: 970, y: 16), name = try b.box("Name", 80, 20, x: 1000, y: 40), f2 = try b.box("Person", 200, 100, x: 900, "FRAME"); try put([face, dot, name], f2)
  _ = try did("a badge", [f2], new: 1); check("it lies on top", f2.way == 1 && dot.p.absolute == true && dot.parent === face.parent && dot.parent!.children.last === dot && same(dot.parent!.pageFrame, face.pageFrame) && dot.parent!.p.noClip == true && f2.p.gap == 20 && f2.p.flow?.alignCross == 1, b.look(f2))
  let u = try b.box("U", 60, 60, x: 1220, y: 20), v = try b.box("V", 60, 60, x: 1250, y: 50), w = try b.box("W", 60, 40, x: 1220, y: 130), f3 = try b.box("Over", 130, 190, x: 1200, "FRAME"); try put([u, v, w], f3); _ = try did("over each other", [f3], new: 1); check("they stay together", u.parent === v.parent && u.parent!.way == nil && f3.way == 2, b.look(f3))
  let o = try b.box("Out", 60, 60, x: 1480, y: 60), i = try b.box("In", 40, 40, x: 1420, y: 20), j = try b.box("In too", 40, 40, x: 1420, y: 70), f4 = try b.box("Ends", 100, 130, x: 1400, "FRAME"); try put([i, j, o], f4); _ = try did("sticking out", [f4], new: 0); check("it goes its own way", o.p.absolute == true && i.p.absolute != true, b.look(f4))

  // From back to front it stays what it was: a shape behind the words that sticks out, a picture larger than its frame, a card smaller than its frame, a stroke
  let blob = try b.box("Blob", 80, 80, x: 1980, y: -20), h1 = try text("Over it", 2020, 20), h2 = try text("And below", 2020, 60), f10 = try b.box("Hero", 200, 100, x: 2000, "FRAME"); try put([blob, h1, h2], f10); _ = try did("a shape behind", [f10], new: 0); check("it stays behind", f10.children.first === blob && blob.p.absolute == true && f10.way == 2, b.look(f10))
  let n2 = try text("Last", 2320, 40), m1 = try b.box("M1", 80, 80, x: 2290, y: -20), n1 = try text("Between", 2320, 20), f11 = try b.box("Mixed up", 200, 100, x: 2300, "FRAME"); try put([n2, m1, n1], f11); let inside = f11.children.map(\.pageFrame); b.refused("no order that keeps the look") { _ = try s.suggestLayout([f11]) }; check("nothing happened", f11.way == nil && f11.children.map(\.pageFrame) == inside, b.look(f11))
  let big = try b.box("Large", 300, 200, x: 2550, y: -50), f12 = try b.box("Cropped", 200, 100, x: 2600, "FRAME"); try put([big], f12); b.refused("a picture larger than the frame") { _ = try s.suggestLayout([f12]) }
  let q0 = try b.box("Card", 160, 60, x: 2920, y: 20), q1 = try text("Words on it", 2932, 32), f13 = try b.box("Page", 200, 200, x: 2900, "FRAME"); try put([q0, q1], f13); _ = try did("one card", [f13], new: 1); check("the words are on the card", q1.parent === q0.parent && q0.parent !== f13 && q1.p.absolute != true && q0.p.absolute == true && q0.parent!.sizing(0) == .fill, b.look(f13))
  let e3 = try b.box("Edge", 200, 60, x: 3200), e4 = try b.box("Below", 100, 20, x: 3216, y: 70), f14 = try b.box("Lined", 200, 106, x: 3200, "FRAME"); _ = try s.change([(f14, [.paint(.strokes, .add), .strokeWeight(1), .look(.side(1))])]); try put([e3, e4], f14); _ = try did("under a stroke", [f14], new: 1); check("the stroke takes no room", f14.p.flow?.borders == false, b.look(f14))
  let w1 = try b.box("W1", 40, 40, x: 3500), w2 = try b.box("W2", 40, 40, x: 3560), gg = try s.group([w1, w2], frame: false).1; _ = try did("a group", [gg], new: 0); check("it became a frame", !w1.parent!.isGroup && w1.parent!.way == 1 && w1.parent!.p.gap == 20, b.look(w1.parent!))

  // A frame that lost its auto layout, with layers that filled it, and two in the middle of nothing in particular
  let c3 = try b.box("C3", 100, 20), c4 = try b.box("C4", 60, 20), once = try b.frame("Once", 200, 90, x: 3700, way: 2, gap: 10, pad: 10, [c3, c4]); try b.set(c3, .size(0, .fill)); try b.set(c4, .size(1, .fill)); _ = try s.unarrange([once]); _ = try s.change([(c3, [.resize(CGSize(width: 90, height: 20))]), (c4, [.resize(CGSize(width: 60, height: 20))])]); _ = try did("it had auto layout once", [once], new: 0); check("they keep their size", c3.sizing(0) != .fill && c4.sizing(1) != .fill, b.look(once))
  let c5 = try b.box("C5", 40, 40, x: 3920, y: 30), c6 = try b.box("C6", 40, 20, x: 3970, y: 40), low = try b.box("Low", 130, 75, x: 3900, "FRAME"); try put([c5, c6], low); _ = try did("in line, but not in the middle", [low], new: 0); check("their line", low.p.flow?.alignCross == 1, b.look(low))

  // Two cards beside each other share the row, a line of words beside a picture takes what is left
  var pair: [Node] = []; for k in 0..<2 { let x = 1620 + CGFloat(k) * 160; pair += [try b.box("Side \(k)", 140, 60, x: x, y: 20), try text("Word \(k)", x + 10, 30)] }; let f9 = try b.box("Pair", 340, 100, x: 1600, "FRAME"); try put(pair, f9); _ = try did("beside each other", [f9], new: 2)
  check("both fill", f9.children.count == 2 && f9.children.allSatisfy { $0.sizing(0) == .fill }, b.look(f9)); _ = try s.change([(f9, [.resize(CGSize(width: 440, height: f9.p.size!.height))])]); check("and share more room", same(pair[2].pageFrame, r(1830, 20, 190, 60)), b.look(f9))

  // Rows of rows, the middle, the end
  var cells: [Node] = []; for y in 0..<2 { for x in 0..<3 { cells.append(try b.box("Cell \(y)\(x)", 50, 50, x: 20 + CGFloat(x) * 60, y: 1020 + CGFloat(y) * 60)) } }; let f5 = try b.box("Cells", 210, 150, y: 1000, "FRAME"); try put(cells, f5); _ = try did("rows", [f5], new: 2); check("two rows of three", f5.way == 2 && f5.children.allSatisfy { $0.way == 1 && $0.children.count == 3 } && f5.sizing(0) == .fixed, b.look(f5))
  let c1 = try b.box("C1", 100, 20, x: 350, y: 1020), c2 = try b.box("C2", 60, 20, x: 370, y: 1050), f6 = try b.box("Middle", 200, 90, x: 300, y: 1000, "FRAME"); try put([c1, c2], f6); _ = try did("in the middle", [f6], new: 0); check("lined up there", f6.p.flow?.alignCross == 1, b.look(f6)); let was = f6.p.size!; _ = try s.change([(f6, [.resize(CGSize(width: was.width + 100, height: was.height))])]); check("and stays there", same(c1.pageFrame, r(400, 1020, 100, 20)), b.look(f6))
  let e1 = try b.box("E1", 100, 20, x: 780, y: 1020), e2 = try b.box("E2", 60, 20, x: 820, y: 1050), f7 = try b.box("End", 200, 90, x: 700, y: 1000, "FRAME"); try put([e1, e2], f7); _ = try did("at the end", [f7], new: 0); check("lined up at the end", f7.p.flow?.alignCross == 2, b.look(f7))

  // What stays as it is: a frame that arranges, a copy, a mask, an icon, hidden layers
  let g1 = try b.box("G1", 30, 30, x: 20, y: 1420), g2 = try b.box("G2", 30, 30, x: 60, y: 1420), ready = try b.frame("Ready", 100, 50, x: 10, y: 1410, way: 1, pad: 10, [g1, g2]); try b.set(ready, .gap(3)); let k1 = try b.box("K1", 30, 30, x: 300, y: 1420), k2 = try b.box("K2", 30, 30, x: 340, y: 1420), kf = try b.box("Kind", 100, 50, x: 290, y: 1410, "FRAME"); try put([k1, k2], kf); let (_, main) = try s.makeComponent([kf]), copy = try s.duplicate([main], by: CGPoint(x: -280, y: 60)).1[0]
  let gone = try b.box("Gone", 30, 30, x: 15, y: 1412); _ = try s.change([(gone, [.visible(false)])]); let mask = try b.box("Mask", 30, 30, x: 20, y: 1540), under = try b.box("Under", 60, 30, x: 10, y: 1540), mf = try b.box("Masked", 90, 50, x: 10, y: 1530, "FRAME"); try put([mask, under], mf); _ = try s.change([(mask, [.shape(.mask(true))])])
  let f8 = try b.box("Mixed", 260, 220, y: 1400, "FRAME"); try put([ready, copy, mf, gone], f8); let keep = [ready, copy, mf].map { b.look($0) }; _ = try did("what stays", [f8], new: 0); check("frames, copies and masks", [ready, copy, mf].map { b.look($0) }.map { $0.split(separator: "\n").dropFirst().joined() } == keep.map { $0.split(separator: "\n").dropFirst().joined() } && ready.p.gap == 3 && mf.way == nil && f8.way == 2, b.look(f8)); check("a hidden layer is still there", gone.parent === f8 && gone.p.visible == false)
  check("the component too", s.canSuggest([main])); try b.whole("a component") { try s.suggestLayout([main]).0 }; check("its copy follows", copy.way == 1 && b.tidy(copy), b.look(copy)); b.refused("a copy") { _ = try s.suggestLayout([copy]) }
  b.refused("an empty frame") { _ = try s.suggestLayout([try b.box("Empty", 10, 10, x: 3000, "FRAME")]) }; b.refused("a shape") { _ = try s.suggestLayout([g1]) }

  // A component that needs new frames, with copies that have something of their own: words, a hidden layer, another size
  func type(_ n: Node, _ t: String) throws { _ = try s.changeText(n) { s in var m = try s.textModel(n); m.replace(0..<m.chars.count, with: t, style: m.ids.first ?? 0); try s.write(n, m) } }
  func find(_ n: Node, _ t: String) -> Node? { n.p.name == t ? n : n.children.lazy.compactMap { find($0, t) }.first }
  let i1 = try b.box("Icon", 24, 24, x: 16, y: 2016), i2 = try b.box("Close", 24, 24, x: 260, y: 2016), i3 = try b.box("Back", 268, 80, x: 16, y: 2056), i4 = try b.box("Round", 48, 48, x: 32, y: 2072), i5 = try text("Heading", 92, 2075.5, 16), i6 = try text("Some more words", 92, 2099.5), kind = try b.box("Tile", 300, 152, y: 2000, "FRAME"); try put([i1, i2, i3, i4, i5, i6], kind)
  let (_, tile) = try s.makeComponent([kind]), bare = try s.duplicate([tile], by: CGPoint(x: 400, y: 0)).1[0], own = try s.duplicate([tile], by: CGPoint(x: 800, y: 0)).1[0], wideOne = try s.duplicate([tile], by: CGPoint(x: 1200, y: 0)).1[0]
  try type(find(own, "Heading")!, "Other"); _ = try s.change([(find(own, "Round")!, [.visible(false)])]); _ = try s.change([(wideOne, [.resize(CGSize(width: 380, height: 152))])])
  let parts = ["Icon", "Close", "Back", "Round", "Heading", "Some more words"]; func spots(_ n: Node) -> [CGRect] { parts.map { find(n, $0)?.pageFrame ?? .null } }; func alike(_ a: [CGRect], _ c: [CGRect]) -> Bool { Swift.zip(a, c).allSatisfy(same) }; let before = spots(bare)
  _ = try did("a component with copies", [tile], new: 3)
  check("a copy without changes looks the same", alike(spots(bare), before) && bare.way == 2, "\(spots(bare))\n\(before)\n" + b.look(bare)); check("its own words and what it hides are kept", find(own, "Heading")?.p.text == "Other" && find(own, "Round")?.p.visible == false && find(own, "Some more words")?.p.text == "Some more words", b.look(own))
  check("the larger copy keeps its size and follows", wideOne.p.size?.width == 380 && same(find(wideOne, "Close")!.pageFrame, r(1540, 2016, 24, 24)) && same(find(wideOne, "Back")!.pageFrame, r(1216, 2056, 348, 80)), b.look(wideOne)); check("copies in order", [bare, own, wideOne].allSatisfy(b.tidy), [bare, own, wideOne].map { b.look($0) }.joined())

  // Two that lie over each other: refused, and nothing is left of the frame that was made for them
  let y1 = try b.box("Y1", 60, 60, x: 3000, y: 1400), y2 = try b.box("Y2", 60, 60, x: 3030, y: 1430), page = b.look(b.p), order = b.p.children.map(\.index), count = b.p.children.count
  b.refused("two over each other") { _ = try s.suggestLayout([y1, y2]) }; check("they stay where they were", y1.parent === b.p && y2.parent === b.p && b.look(b.p) == page && b.p.children.map(\.index) == order && b.p.children.count == count, b.diff(b.look(b.p), page)); try b.saved("after a refusal"); try b.again { _, q in check("no frame in the file", q.children.count == count, "\(q.children.count) \(count)") }

  // Layers without a frame
  let l1 = try b.box("L1", 40, 40, x: 600, y: 1400), l2 = try b.box("L2", 40, 40, x: 650, y: 1400), l3 = try b.box("L3", 90, 20, x: 600, y: 1460); let m = try did("layers", [l1, l2, l3], new: 2); check("a frame around them", l3.parent!.parent === b.p && l3.parent!.way == 2 && l1.parent!.parent === l3.parent && m.contains { $0 === l3.parent }, b.look(l3.parent!))
  return b.end("suggested layout") }
private extension Node { var way: Int? { (p.stack ?? 0) == 0 ? nil : p.stack } }
/// figtool file suggestbig : suggests auto layout for frames of a real file, takes it back, and tells in numbers what moved and how long it took.
func suggestBig(_ from: URL) throws {
  let g = try Engine(from), s = g.scene; defer { g.stop() }; var tried = 0, right = 0, news = 0, undone = 0, slow = 0, off = 0, refused = 0, nothing = 0
  for k in s.pages.indices { let p = try s.page(k); s.shown = p
    for f in p.children.flatMap({ $0.p.type == "SECTION" ? $0.children.flatMap { [$0] + $0.children } : [$0] }) where ["FRAME", "SYMBOL"].contains(f.p.type ?? "") && f.p.visible != false && f.children.count > 1 { if tried >= 150 { break }
      func deep(_ n: Node) -> [Node] { [n] + n.children.flatMap(deep) }; let l = deep(f); if l.count > 1500 { continue }; tried += 1
      // Frames that are arranged lose it first, so that there is something to find out.
      let wrong = Set(l.filter { !Solver.agrees($0) }.map(\.index)), old = l.map(\.pageFrame), none = try? s.unarrange([f]); defer { if let none { _ = s.revert(none, g.archive); if l.map(\.pageFrame) != old { print("  frame \(tried): not as before") } } }
      guard s.canSuggest([f]) else { nothing += 1; continue }; let was = l.map(\.pageFrame), start = Date()
      guard let (st, _, m) = try? s.suggestLayout([f]) else { refused += 1; continue }; slow = max(slow, Int(Date().timeIntervalSince(start) * 1000)); news += m.count; if Date().timeIntervalSince(start) > 0.3 { print("  frame \(tried): \(l.count) layers, \(m.count) new, \(Int(Date().timeIntervalSince(start) * 1000)) ms") }
      let far = Swift.zip(l, was).filter { a, b in !a.insideInstance && max(abs(a.pageFrame.minX - b.minX), abs(a.pageFrame.minY - b.minY), abs(a.pageFrame.width - b.width), abs(a.pageFrame.height - b.height)) > 1.01 }
      if far.isEmpty { right += 1 } else { print("  frame \(tried): \(far.count) of \(l.count) moved, the first a \(far[0].0.p.type ?? "") in stack \(far[0].0.parent?.p.stack ?? 0), by \(Int(far[0].0.pageFrame.minX - far[0].1.minX)) \(Int(far[0].0.pageFrame.minY - far[0].1.minY)) \(Int(far[0].0.pageFrame.width - far[0].1.width)) \(Int(far[0].0.pageFrame.height - far[0].1.height))") }
      if let n = far.first?.0 { for (w, m) in [("it", n), ("its frame", n.parent ?? n)] { print("    \(w): \(m.p.type ?? "") \(m.sizing(0))/\(m.sizing(1)) stack \(m.p.stack ?? 0) pads \(m.pads) gap \(m.p.gap ?? 0) cross \(m.p.flow?.alignCross ?? 0) free \(m.p.absolute == true) least \(String(describing: m.p.flow?.least)) size \(Int(m.p.size?.width ?? 0))x\(Int(m.p.size?.height ?? 0)): " + m.children.prefix(8).map { k in "\(k.p.type?.prefix(5) ?? "") \(Int(k.p.transform?.tx ?? 0)),\(Int(k.p.transform?.ty ?? 0)) \(Int(k.p.size?.width ?? 0))x\(Int(k.p.size?.height ?? 0)) \(k.sizing(0))/\(k.sizing(1))\(k.p.absolute == true ? " free" : "")\(k.p.visible == false ? " hidden" : "")" }.joined(separator: "; ")) } }
      let bad = deep(f).filter { !wrong.contains($0.index) && !Solver.agrees($0) }; if let n = bad.first { print("  frame \(tried): not in order: stack \(n.p.stack ?? 0) new \(m.contains { $0 === n }) inside a copy \(n.insideInstance) ") }
      off += bad.count; _ = s.revert(st, g.archive); if l.map(\.pageFrame) == was { undone += 1 } } }
  // How long the right-click menu asks whether there is something to suggest, on the frames with the most layers.
  var ask = 0.0, most = 0; for k in s.pages.indices { let p = try s.page(k); s.shown = p; func many(_ n: Node) -> Int { n.children.reduce(1) { $0 + many($1) } }; for f in p.children { let c = many(f); let t = Date(); _ = s.canSuggest([f]); let v = Date().timeIntervalSince(t) * 1000; if v > ask { ask = v; most = c } } }
  print(String(format: "asking takes at most %.1f ms, for a frame with %d layers", ask, most))
  print("\(tried) frames: \(right) where nothing moved, \(news) new frames, \(off) not in order, \(nothing) with nothing to arrange, \(refused) refused, \(undone) undone, the slowest \(slow) ms") }
