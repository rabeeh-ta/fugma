import Foundation
import CoreGraphics
import FigCodec

/// figtool folder insizetest : fixed, hug and fill for layers inside a copy of a component. The component stays as it is.
func insizeTest(_ dir: URL) throws -> Bool {
  let b = try LayoutBench(dir, "insize"), s = b.s; func check(_ w: String, _ q: Bool, _ more: @autoclosure () -> String = "") { b.check(w, q, more()) }
  func size(_ n: Node, _ w: CGFloat, _ h: CGFloat) -> Bool { abs(n.p.size!.width - w) < 0.01 && abs(n.p.size!.height - h) < 0.01 }
  func named(_ n: Node, _ t: String) -> Node { func go(_ n: Node) -> Node? { n.p.name == t ? n : n.children.lazy.compactMap(go).first }; return go(n)! }
  func look(_ n: Node) -> String { b.look(n) }
  // A card 300 wide, as high as its layers: a row as large as its two squares, a bar, and a free frame with a square in it.
  let a = try b.box("A", 40, 40), c = try b.box("B", 40, 30, x: 60), row = try b.frame("Row", 100, 50, way: 1, pad: 5, [a, c]); try b.set(row, .align(main: 0, cross: 0), .size(0, .hug), .size(1, .hug)); let bar = try b.box("Bar", 100, 20, y: 80), dot = try b.box("Dot", 10, 10, y: 200), free = try b.box("Free", 60, 60, y: 200, "FRAME"); _ = try s.move([dot], into: free, at: 0)
  let card = try b.frame("Card", 300, 200, way: 2, pad: 20, [row, bar, free]); try b.set(card, .align(main: 0, cross: 0), .size(1, .hug)); check("the card", size(card, 300, 40 + 50 + 20 + 60 + 20) && size(row, 100, 50), look(card))
  let (_, main) = try s.makeComponent([card]), copy = try s.duplicate([main], by: CGPoint(x: 400, y: 0)).1[0]; var was = look(main); func n(_ t: String) -> Node { named(copy, t) }
  check("what can change", s.canSize(n("Row")) && s.canSize(n("A")) && s.canSize(n("Bar")) && s.canSize(n("Free")) && !s.canSize(n("Dot")) && !s.canSize(row) && !s.canSize(copy)); check("the ways", n("Row").sizings(0) == [.fixed, .hug, .fill] && n("Bar").sizings(0) == [.fixed, .fill])
  func did(_ w: String, _ f: () throws -> Step) throws { try b.whole(w, f); check(w + ": the component stays", look(main) == was); let now = look(try s.layer(copy.index)); check(w + ": as written", now == look(copy), "\n" + b.diff(now, look(copy))) }

  try did("a bar that fills") { try s.change([(n("Bar"), [.flow(.size(0, .fill))])]) }; check("as wide as the card inside", size(n("Bar"), 260, 20) && n("Bar").sizing(0) == .fill, look(copy))
  try did("a row that fills") { try s.change([(n("Row"), [.flow(.size(0, .fill))])]) }; check("the row", size(n("Row"), 260, 50) && size(n("A"), 40, 40), look(copy))
  try did("a square that fills the row") { try s.change([(n("A"), [.flow(.size(0, .fill))])]) }; check("takes what is left", size(n("A"), 260 - 10 - 10 - 40, 40), look(copy)); try did("and its height") { try s.change([(n("A"), [.flow(.size(1, .fill))])]) }; check("the row keeps its height", n("Row").sizing(1) == .fixed && size(n("A"), 200, 40) && size(copy, 300, 190), look(copy))
  try did("a number") { try s.change([(n("Row"), [.resize(CGSize(width: 260, height: 80))])]) }; check("the row is higher, and the card", size(n("Row"), 260, 80) && size(n("A"), 200, 70) && size(copy, 300, 220) && n("Row").sizing(0) == .fill, look(copy))
  try did("a number for a filling side") { try s.change([(n("Bar"), [.resize(CGSize(width: 120, height: 20))])]) }; check("fixed now", n("Bar").sizing(0) == .fixed && size(n("Bar"), 120, 20), look(copy)); try b.saved("saved")
  // Wider copy: what fills follows
  try did("a wider copy") { try s.change([(copy, [.resize(CGSize(width: 400, height: 220))])]) }; check("the row follows, the bar doesn't", size(n("Row"), 360, 80) && size(n("Bar"), 120, 20) && size(n("A"), 300, 70), look(copy))
  try did("hug again") { try s.change([(n("A"), [.flow(.size(0, .fixed)), .flow(.size(1, .fixed)), .resize(CGSize(width: 50, height: 60))]), (n("Row"), [.flow(.size(0, .hug)), .flow(.size(1, .hug))])]) }; check("as large as its squares", size(n("Row"), 110, 70), look(copy))
  // The component changes: the copy takes that and keeps what is its own
  let st = try s.change([(main, [.flow(.pads([10, 10, 10, 10]))])]); check("less room at the sides", n("Bar").p.transform!.tx == 10 && copy.p.size!.height == 10 + 70 + 10 + 20 + 10 + 60 + 10, look(copy)); check("its own sizes stay", size(n("Bar"), 120, 20) && size(n("Row"), 110, 70) && n("Row").sizing(0) == .hug && copy.pads == [10, 10, 10, 10], look(copy)); let fresh = look(try s.layer(copy.index)); check("written like that", fresh == look(copy), "\n" + b.diff(fresh, look(copy))); _ = s.revert(st, b.g.archive)
  // The component stays as large, and something in it moves
  func keeps(_ w: String, _ l: [(Node, [Edit])], _ right: () -> Bool) throws { let was = look(copy), z = main.p.size!, st = try s.change(l); check(w, right() && main.p.size! == z, look(copy)); let now = look(try s.layer(copy.index)); check(w + ": written", now == look(copy), "\n" + b.diff(now, look(copy))); check(w + ": in order", b.tidy(b.p)); try b.saved(w); _ = s.revert(st, b.g.archive); check(w + ": undone", look(copy) == was, "\n" + b.diff(was, look(copy))) }
  try b.set(main, .size(1, .fixed)); was = look(main); let y = n("Bar").p.transform!.ty, m2 = named(main, "Bar")
  try keeps("another gap", [(main, [.flow(.gap(16))])]) { abs(n("Bar").p.transform!.ty - y - 6) < 0.01 }
  try keeps("another side", [(main, [.flow(.align(main: 0, cross: 2))])]) { abs(n("Bar").p.transform!.tx - (400 - 20 - 120)) < 0.01 }
  try keeps("a higher layer", [(named(main, "Free"), [.resize(CGSize(width: 60, height: 90))]), (named(main, "A"), [.resize(CGSize(width: 40, height: 44))])]) { size(n("Free"), 60, 90) && size(n("A"), 50, 60) }
  do { let was = look(copy), z = main.p.size!, st = try s.delete([m2]); check("a layer fewer", main.p.size! == z && abs(n("Free").p.transform!.ty - 100) < 0.01, look(copy)); check("a layer fewer: in order", b.tidy(b.p)); _ = s.revert(st, b.g.archive); check("a layer fewer: undone", look(copy) == was) }
  // Taking it back
  let list = s.differences(copy).filter { $0.what == "Size" }; check("listed", Set(list.map(\.layer)) == ["Row", "A", "Bar"], "\(list)"); _ = try s.reset(copy, list); check("as in the component", size(n("Row"), 100, 50) && size(n("A"), 40, 40) && size(n("Bar"), 100, 20) && s.differences(copy).allSatisfy { $0.what != "Size" }, look(copy)); check("in order", b.tidy(b.p)); try b.saved("taken back")
  // What stays closed
  b.refused("a free layer") { _ = try s.change([(n("Dot"), [.flow(.size(0, .fill))])]) }; b.refused("moving") { _ = try s.change([(n("Bar"), [.move(.zero)])]) }; b.refused("a number for a free layer") { _ = try s.change([(n("Dot"), [.resize(CGSize(width: 5, height: 5))])]) }
  // The copy itself: hug comes back after a set size
  try b.set(copy, .size(1, .fixed)); check("hug is still offered", copy.sizings(1).contains(.hug)); try did("and works") { try s.change([(copy, [.flow(.size(1, .hug))])]) }; check("as high as its layers", copy.sizing(1) == .hug && abs(copy.p.size!.height - 190) < 0.01, look(copy))
  // A copy in a copy
  let (_, page) = try s.autoLayout([try s.duplicate([main], by: CGPoint(x: 0, y: 600)).1[0]]), (_, outer) = try s.makeComponent([page]), two = try s.duplicate([outer], by: CGPoint(x: 900, y: 0)).1[0]; let deep = named(two, "Bar"), inner = two.children[0], base = look(outer)
  try b.whole("a bar in a copy in a copy") { try s.change([(deep, [.flow(.size(0, .fill))])]) }; check("fills there", size(named(two, "Bar"), 260, 20), look(two)); try b.whole("the inner copy") { try s.change([(inner, [.resize(CGSize(width: 350, height: inner.p.size!.height))])]) }; check("wider, and the one around it", size(named(two, "Bar"), 310, 20) && abs(two.p.size!.width - 370) < 0.01, look(two)); check("the outer component stays", look(outer) == base); try b.saved("nested")
  // Words
  var m = TextModel(); m.base.size = 14; m.autoSize = 1; m.replace(0..<0, with: "Send this to everyone who has asked for it", style: 0); var word: Node!; _ = try s.recorded { word = try s.createText(m, in: b.p, at: CGPoint(x: 2000, y: 0)) }
  let side = try b.box("Side", 30, 30, x: 2400), line = try b.frame("Line", 200, 60, x: 2000, way: 1, pad: 10, [word, side]); try b.set(line, .align(main: 0, cross: 0), .size(1, .hug)); let (_, lm) = try s.makeComponent([line]), lc = try s.duplicate([lm], by: CGPoint(x: 0, y: 300)).1[0], lwas = look(lm), one = lc.children[0].p.size!.height
  check("one line", lc.children[0].sizing(0) == .hug && one < 25, look(lc)); try b.whole("words that fill") { try s.change([(lc.children[0], [.flow(.size(0, .fill))])]) }; let w = lc.children[0]; check("as wide as the room, on more lines", abs(w.p.size!.width - 140) < 0.01 && w.p.size!.height > one * 1.9 && w.sizing(0) == .fill && w.sizing(1) == .hug, look(lc)); check("the copy is higher", abs(lc.p.size!.height - w.p.size!.height - 20) < 0.01, look(lc)); check("its letters too", Set((w.p.glyphs ?? []).map { ($0.position.y * 10).rounded() }).count > 1); check("the component's don't", look(lm) == lwas)
  let read = try s.layer(lc.index).children[0]; check("written as shown", Set((read.p.glyphs ?? []).map { ($0.position.y * 10).rounded() }) == Set((w.p.glyphs ?? []).map { ($0.position.y * 10).rounded() })); try b.saved("words"); try b.whole("a number for words") { try s.change([(w, [.resize(CGSize(width: 90, height: w.p.size!.height))])]) }; check("more lines still", w.p.size!.height > one * 2.9 && abs(lc.p.size!.height - w.p.size!.height - 20) < 0.01, look(lc))
  try b.whole("hugging words") { try s.change([(lc.children[0], [.flow(.size(0, .hug))])]) }; check("one line again", abs(lc.children[0].p.size!.height - one) < 0.01, look(lc))
  return b.end("sizes in copies") }
