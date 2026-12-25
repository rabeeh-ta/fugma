import Foundation
import CoreGraphics
import FigCodec

/// figtool folder kindtest : frames, sections and groups turned into each other, where they are and with everything in them.
func kindTest(_ dir: URL) throws -> Bool {
  let b = try LayoutBench(dir, "kinds"), s = b.s; func check(_ w: String, _ q: Bool, _ more: @autoclosure () -> String = "") { b.check(w, q, more()) }
  func at(_ n: Node) -> CGRect { n.pageFrame }; func near(_ x: CGRect, _ y: CGRect) -> Bool { abs(x.minX - y.minX) < 0.01 && abs(x.minY - y.minY) < 0.01 && abs(x.width - y.width) < 0.01 && abs(x.height - y.height) < 0.01 }
  func made(_ x: CGFloat, way: Int = 0) throws -> (Node, [Node]) {
    let one = try b.box("One", 40, 30, x: x + 20, y: 20), two = try b.box("Two", 30, 50, x: x + 90, y: 40), f = try b.box("Card \(Int(x))", 200, 120, x: x, "FRAME"); _ = try s.move([one, two], into: f, at: 0); if way > 0 { try b.set(f, .direction(way)) }; return (f, [one, two]) }
  func turn(_ w: String, _ n: Node, _ k: HolderKind) throws { try b.whole(w) { try s.turn([n], into: k) }; check(w + ": the kind", s.holder(kind: n) == k, n.p.type ?? "") }

  // A frame with everything a frame can have.
  let (f, kids) = try made(0); _ = try s.change([(f, [.radius(12), .opacity(0.5), .effect(.add(1)), .paint(.strokes, .add)])]); let was = kids.map(at), id = f.index
  try turn("frame to group", f, .group); check("everything stays in its place", Swift.zip(kids, was).allSatisfy { near(at($0), $1) }, "\(kids.map(at)) \(was)"); check("as large as what is in it", near(at(f), was[0].union(was[1])), "\(at(f))")
  check("no fill, stroke or corners", (f.p.fills ?? []).isEmpty && (f.p.strokes ?? []).isEmpty && (f.p.radii ?? []).allSatisfy { $0 == 0 }); check("opacity and effects stay", f.p.opacity == 0.5 && f.p.effects?.count == 1); check("the same record", f.index == id)
  try turn("group to frame", f, .frame); check("still there", Swift.zip(kids, was).allSatisfy { near(at($0), $1) } && near(at(f), was[0].union(was[1]))); check("it cuts nothing off and shows nothing", !f.clips && (f.p.fills ?? []).isEmpty && !f.isGroup)
  try turn("frame without a fill to section", f, .section); check("in place", Swift.zip(kids, was).allSatisfy { near(at($0), $1) }); check("the look of a section, and what a section can't have is gone", f.p.type == "SECTION" && f.p.fills?.count == 1 && f.p.strokes?.count == 1 && (f.p.opacity ?? 1) == 1 && (f.p.effects ?? []).isEmpty)
  try turn("section to frame", f, .frame); check("keeps its fill", f.p.fills?.count == 1 && !f.clips); try turn("to section again", f, .section); try turn("section to group", f, .group); check("only what is in it", near(at(f), was[0].union(was[1])) && (f.p.fills ?? []).isEmpty); try turn("group to section", f, .section)

  // A fill of its own, auto layout.
  let (g, inside) = try made(300, way: 1); _ = try s.change([(g, [.fill([1, 0, 0, 1]), .radius(8)])]); let seats = inside.map(at), box = at(g)
  try turn("auto layout to section", g, .section); check("nothing moves", Swift.zip(inside, seats).allSatisfy { near(at($0), $1) } && near(at(g), box)); check("no auto layout, its own fill and corners", (g.p.stack ?? 0) == 0 && g.p.fills?.first?.color.prefix(3) == [1, 0, 0] && g.p.radii?.first == 8)
  let (h, more) = try made(600, way: 2); let spots = more.map(at); try turn("auto layout to group", h, .group); check("nothing moves in the group", Swift.zip(more, spots).allSatisfy { near(at($0), $1) }, "\(more.map(at)) \(spots)")

  // In auto layout: what comes after it moves up, and one that filled its place keeps the size of its contents.
  let row = try b.box("Row", 600, 160, x: 0, y: 400, "FRAME"); _ = try s.change([(row, [.flow(.direction(1))])]); let (r1, in1) = try made(0), after = try b.box("After", 50, 50, x: 0); _ = try s.move([r1, after], into: row, at: 0); _ = try s.change([(r1, [.flow(.size(0, .fill))])])
  let before = at(after).minX, wide = at(r1).width; try turn("filling, in auto layout", r1, .group); let two = in1.map(at)
  check("the next one follows it", at(after).minX < before - 1 && abs(at(after).minX - at(r1).maxX - (row.p.gap ?? 0)) < 0.01, "\(at(after).minX) \(at(r1).maxX) \(before)"); check("it fits its contents, which are as large as before", near(at(r1), two[0].union(two[1])) && at(r1).width < wide && two[0].width == 40, "\(at(r1)) \(two)")

  // Variables on what goes are let go of, others stay.
  let set = try s.modes.addSet("Sizes", modes: ["One"]).1, v = try s.modes.add([.init("eight", .number, [.number(8)])], to: set).1[0], (k, _) = try made(900); _ = try s.bind([k], Bound.radius, to: v); try turn("with a variable", k, .group); check("the variable is gone", s.bindings(k).isEmpty, "\(s.bindings(k))")

  // What can't be.
  let (outer, _) = try made(1200), (inner, _) = try made(1250); _ = try s.move([inner], into: outer, at: 0); b.refused("a section in a frame") { _ = try s.turn([inner], into: .section) }; try turn("a group in a frame", inner, .group)
  let empty = try b.box("Empty", 50, 50, x: 1500, "FRAME"); b.refused("an empty group") { _ = try s.turn([empty], into: .group) }; try turn("an empty section", empty, .section)
  let (turned, _) = try made(1600); _ = try s.change([(turned, [.transform(CGAffineTransform(translationX: 1600, y: 0).rotated(by: 0.3))])]); b.refused("a turned section") { _ = try s.turn([turned], into: .section) }; try turn("a turned group", turned, .group)
  let (low, _) = try made(1900), (high, _) = try made(1900); _ = try s.turn([low], into: .section); _ = try s.turn([high], into: .section); _ = try s.move([low], into: high, at: 0); check("one in the other", low.parent === high); b.refused("with a section in it") { _ = try s.turn([high], into: .frame) }; b.refused("nor a group") { _ = try s.turn([high], into: .group) }
  let plain = try b.box("Plain", 20, 20, x: 2200); check("a rectangle isn't one of them", s.holder(kind: plain) == nil); b.refused("and stays") { _ = try s.turn([plain], into: .frame) }

  // Several at once: those that can.
  let (p, _) = try made(2300), (q, _) = try made(2600); try b.whole("two at once") { try s.turn([p, q, empty], into: .group) }; check("both", p.isGroup && q.isGroup && empty.p.type == "SECTION")

  // In a component, and seen in its copy.
  let (part, bits) = try made(2900), holder = try b.box("Holder", 300, 200, x: 2880, y: -20, "FRAME"); _ = try s.move([part], into: holder, at: 0); let main = try s.makeComponent([holder]).1, copy = try s.placeCopy(of: main.index, in: b.p, at: CGPoint(x: 3400, y: 100)).1; let shift = copy.pageFrame.minX - main.pageFrame.minX, down = copy.pageFrame.minY - main.pageFrame.minY
  try turn("in a component", part, .group); let fresh = try s.page(0), seen = fresh.children.first { $0.index == copy.index }!, mine = seen.children[0]; check("the copy has it too", mine.p.type == "FRAME" && mine.isGroup, mine.p.type ?? ""); check("in the same place", Swift.zip(mine.children, bits).allSatisfy { near($0.pageFrame, $1.pageFrame.offsetBy(dx: shift, dy: down)) }, "\(mine.children.map(\.pageFrame)) \(bits.map(\.pageFrame)) \(shift)")
  check("a part of a copy stays as it is", s.holder(kind: mine) == nil)

  try b.again { t, page in func find(_ n: Node, _ w: String) -> Node? { n.p.name == w ? n : n.children.lazy.compactMap { find($0, w) }.first }
    check("after saving", find(page, "Card 0")?.p.type == "SECTION" && find(page, "Card 300")?.p.type == "SECTION" && find(page, "Card 600")?.isGroup == true); check("in the same places", find(page, "Card 0").map { near($0.pageFrame, at(f)) } == true) }
  return b.end("kindtest") }
