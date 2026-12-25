import Foundation
import CoreGraphics
import FigCodec

/// figtool folder pagecopytest : a page with main components, variants, instances and filled slots is duplicated. The copy looks the same and has nothing in common with the original.
func pageCopyTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("copy.fig"), v = dir.appendingPathComponent("copy-out.fig"); defer { for x in [u, v] { try? fm.removeItem(at: x) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene; defer { g.stop() }; let front = try s.page(0); s.shown = front
  func box(_ name: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ c: [CGFloat], in q: Node, type: String = "FRAME") throws -> Node { var n: Node!; _ = try s.recorded { n = try s.create(type, name: name, in: q, frame: CGRect(x: x, y: y, width: w, height: 40)) }; _ = try s.change([(n, [.fill(c)])]); return n }
  func words(_ t: String, _ q: Node) throws -> Node { var m = TextModel(); m.base.size = 14; m.autoSize = 1; m.replace(0..<0, with: t, style: 0); var n: Node!; _ = try s.recorded { n = try s.createText(m, in: q, at: CGPoint(x: 50, y: 10)) }; return n }
  func seen(_ e: Engine, _ q: Node) -> Data { Painter(e.scene, e.archive).render(q, CGRect(x: -20, y: -20, width: 1600, height: 900), scale: 1).flatMap(Painter.png) ?? Data() }
  func named(_ q: Node, _ n: String) -> Node { q.children.first { $0.p.name == n }! }
  // On the first page a component that both copies go on using
  let far = try s.makeComponent([box("Far", 0, 0, 40, [0.5, 0, 0.5], in: front)]).1, second = try s.addPage("Parts", at: 1).1, parts = try s.page(1); s.shown = parts
  // A chip with a dot in it that is a component of its own, a switch with two variants, a card with a slot
  let dot = try s.makeComponent([box("Dot", 0, 0, 20, [1, 0, 0], in: parts)]).1, chip = try s.makeComponent([box("Chip", 100, 0, 160, [0, 0, 1], in: parts)]).1; _ = try s.placeCopy(of: dot.index, in: chip, at: CGPoint(x: 30, y: 20)); _ = try words("Chip", chip)
  let one = try s.makeComponent([box("Switch", 400, 0, 60, [0, 1, 0], in: parts)]).1; _ = try box("Knob", 5, 5, 20, [1, 1, 1], in: one, type: "ROUNDED_RECTANGLE"); let two = try s.addVariant(one).1; _ = try s.change([(two, [.fill([0.2, 0.4, 0.2])])])
  let hold = try s.autoLayout([box("Default", 700, 200, 40, [0.8, 0.8, 0.8], in: parts, type: "ROUNDED_RECTANGLE")]).1, card = try s.makeComponent([s.autoLayout([hold]).1]).1; _ = try s.change([(card, [.rename("Card"), .move(CGPoint(x: 700, y: 200))])]); _ = try s.makeProperty(hold, .slot, name: "Content")
  let a = try s.placeCopy(of: chip.index, in: parts, at: CGPoint(x: 200, y: 300)).1; _ = try s.change([(a, [.rename("Used chip")])]); _ = try s.change([(a.children[0].children.first ?? a.children[0], [.fill([1, 1, 0])])]); _ = try s.changeText(a.children[1]) { s in var m = try s.textModel(a.children[1]); m.replace(0..<m.chars.count, with: "Mine", style: 0); try s.write(a.children[1], m) }
  let b = try s.placeCopy(of: two.index, in: parts, at: CGPoint(x: 500, y: 300)).1; _ = try s.change([(b, [.rename("Used switch")])]); let c = try s.placeCopy(of: far.index, in: parts, at: CGPoint(x: 600, y: 300)).1; _ = try s.change([(c, [.rename("Used far")])])
  let d = try s.placeCopy(of: card.index, in: parts, at: CGPoint(x: 900, y: 300)).1; _ = try s.change([(d, [.rename("Used card")])]); let filling = try s.placeCopy(of: dot.index, in: parts, at: CGPoint(x: 1200, y: 300)).1; _ = try s.move([filling], into: s.slots(of: d)[0], at: 0)
  check("the slot is filled", s.slots(of: d)[0].isFilled && s.slots(of: d)[0].children.count == 2)
  let was = seen(g, parts), count = parts.children.count, old = parts.children.map { s.digest($0) }, all = s.pages.count

  let q = try PageCopy(s, second); try q.make(); let (step, new) = try s.add(q); check("right after it, with its name", s.pages.count == all + 1 && s.pages[2] == new && s.title(new) == "Copy of Parts", s.title(new))
  s.shown = nil; var copy = try s.page(2); s.shown = copy; check("the same layers", copy.children.map { $0.p.name ?? "" } == parts.children.map { $0.p.name ?? "" } && copy.children.count == count); check("it looks the same", seen(g, copy) == was)
  check("its components are new ones", named(copy, "Dot").p.type == "SYMBOL" && named(copy, "Dot").index != dot.index && named(copy, "Chip").p.type == "SYMBOL"); let set = copy.children.first { s.isVariantSet($0) }; check("the set too", set?.children.count == 2 && set.map { x in !parts.children.contains { $0.index == x.index } } == true)
  let mine = Set(s.everything(in: new).map(s.guid)), theirs = Set(s.everything(in: second).map(s.guid)); check("no id used twice", mine.isDisjoint(with: theirs) && mine.count == theirs.count)
  check("instances belong to them", s.component(of: named(copy, "Used chip")) == named(copy, "Chip").index && s.component(of: named(copy, "Chip").children[0]) == named(copy, "Dot").index); check("a variant as well", s.component(of: named(copy, "Used switch")).map { k in set?.children.contains { $0.index == k } == true } == true)
  check("a component of another page stays", s.component(of: named(copy, "Used far")) == far.index); let slot = s.slots(of: named(copy, "Used card"))[0], theirsSlot = s.slots(of: named(try s.page(1), "Used card"))[0]
  check("what a slot holds is its own", slot.isFilled && slot.children.count == 2 && Set(slot.children.map(\.index)).isDisjoint(with: theirsSlot.children.map(\.index))); check("and belongs to the new component", slot.children.contains { s.component(of: $0) == named(copy, "Dot").index })
  check("what was changed in an instance is kept", named(copy, "Used chip").children[1].p.text == "Mine")

  // Changing a component on either page leaves the other one alone.
  func fill(_ n: Node) -> [CGFloat] { n.p.fills?.first.map { [$0.color[0], $0.color[1], $0.color[2]].map { ($0 * 100).rounded() / 100 } } ?? [] }
  let ch = try s.change([(named(copy, "Chip"), [.fill([0, 0.5, 0.5])])]); check("a new component changes its own instances", fill(named(copy, "Used chip")) == [0, 0.5, 0.5]); let olds = fill(named(try s.page(1), "Used chip")); check("not the old ones", olds == [0, 0, 1], "\(olds)"); _ = s.revert(ch, g.archive); check("undone", seen(g, copy) == was)
  let sl = try s.change([(slot.children[0], [.fill([0, 0, 0])])]); let held = fill(s.slots(of: named(try s.page(1), "Used card"))[0].children[0]); check("a change in a slot stays there", held != [0, 0, 0]); _ = s.revert(sl, g.archive)
  let sw = try s.swap([named(copy, "Used chip")], to: chip.index); check("changes stay when it goes back to the old component", named(copy, "Used chip").children[1].p.text == "Mine" && s.component(of: named(copy, "Used chip")) == chip.index); _ = s.revert(sw, g.archive)

  // Saved, taken back, done again
  try s.export(from: g.archive, to: v); do { let e = try Engine(v); defer { e.stop() }; let x = try e.scene.page(2); e.scene.shown = x; check("the same when opened again", seen(e, x) == was && e.scene.component(of: named(x, "Used chip")) == named(x, "Chip").index); let y = try e.scene.page(1); check("and the old page", seen(e, y) == was) }
  s.shown = nil; let back = s.revert(step, g.archive); check("taken back", s.pages.count == all && s.pages[1] == second); let still = try s.page(1); s.shown = still; check("the old page is as it was", still.children.map { s.digest($0) } == old && seen(g, still) == was)
  s.shown = nil; _ = s.revert(back, g.archive); copy = try s.page(2); s.shown = copy; check("done again", seen(g, copy) == was)
  let line = try s.addPage("---", at: 1).1, l = try PageCopy(s, line); try l.make(); let r = try s.add(l).1; check("a divider stays a divider", s.title(r) == "---", s.title(r))
  print("pagecopytest \(ok) right, \(bad) wrong"); return withExtendedLifetime((g, copy, parts, front)) { bad == 0 }
}
