import Foundation
import CoreGraphics
import FigCodec

/// figtool folder parttest : names inside instances, what a swap keeps, related components, deleted components that come back, slots made from layers, and auto layout taken away.
func partTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("part.fig"), v = dir.appendingPathComponent("part-out.fig"); defer { try? fm.removeItem(at: u); try? fm.removeItem(at: v) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p
  func tell(_ n: Node, _ deep: Int = 0) -> String {
    let f = n.pageFrame, look = "\(n.p.fills?.first?.color.map { ($0 * 100).rounded() } ?? []) \(n.p.text ?? "") \(n.p.stack ?? 0) \(((n.p.opacity ?? 1) * 100).rounded())"
    return String(repeating: " ", count: deep) + "\(n.p.type ?? "") \(n.p.name ?? "") \(f.minX.rounded()),\(f.minY.rounded()) \(f.width.rounded())x\(f.height.rounded()) \(look)\n" + n.children.map { tell($0, deep + 1) }.joined() }
  /// One step: shown as written, undone to what it was, and done again.
  func whole(_ w: String, _ f: () throws -> Step) throws {
    let was = tell(p), st = try f(), now = tell(p), wrote = tell(try s.page(0)); check(w + ": changes something", now != was || w.hasPrefix("quiet")); check(w + ": as written", wrote == now, wrote + now)
    let back: Step = s.revert(st, g.archive), old = tell(p); check(w + ": one undo", old == was, old + was); _ = s.revert(back, g.archive); let again = tell(p); check(w + ": done again", again == now, again + now) }
  func refused(_ w: String, _ f: () throws -> Void) { do { try f(); check(w + ": refused", false) } catch { check(w, true) } }
  func box(_ name: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat = 40, _ h: CGFloat = 40, in home: Node, _ type: String = "ROUNDED_RECTANGLE") throws -> Node { var n: Node!; _ = try s.recorded { n = try s.create(type, name: name, in: home, frame: CGRect(x: x, y: y, width: w, height: h)) }; return n }
  func word(_ t: String, _ x: CGFloat, _ y: CGFloat, in home: Node, _ name: String) throws -> Node { var m = TextModel(), n: Node!; m.base.size = 14; m.autoSize = 1; m.replace(0..<0, with: t, style: 0); _ = try s.recorded { n = try s.createText(m, in: home, at: CGPoint(x: x, y: y)) }; _ = try s.change([(n, [.rename(name)])]); return n }
  func kid(_ n: Node, _ name: String) -> Node { n.children.first { $0.p.name == name } ?? n }
  func color(_ n: Node) -> [CGFloat] { (n.p.fills?.first?.color ?? []).prefix(3).map { ($0 * 100).rounded() / 100 } }
  func place(_ i: Int, _ x: CGFloat, _ y: CGFloat) throws -> Node { try s.placeCopy(of: i, in: p, at: CGPoint(x: x, y: y)).1 }

  // Two variants: the boxes "Same" have one color in both, the boxes "Other" don't.
  let shelf = try box("Shelf", 0, 0, 600, 400, in: p, "FRAME"), one = try box("Step", 20, 20, 200, 100, in: shelf, "FRAME")
  _ = try s.change([(try box("Same", 10, 10, in: one), [.fill([0, 0, 1])]), (try box("Other", 60, 10, in: one), [.fill([0, 1, 0])])]); _ = try word("Next", 110, 20, in: one, "Label")
  let main = try s.makeComponent([one]).1, twin = try s.addVariant(main).1, set = main.parent!; check("a set", s.isVariantSet(set) && twin.parent === set); _ = try s.change([(kid(twin, "Other"), [.fill([1, 1, 1])])]); _ = try s.renameVariant(set, "Step")

  // Names inside an instance
  let a = try place(main.index, 900, 100), same = kid(a, "Same"); check("a layer in an instance can be renamed", s.canRename(same) && s.canRename(a))
  try whole("another name inside") { try s.rename([(same, "Mine")]) }; check("only there", kid(main, "Same").p.name == "Same" && a.children.contains { $0.p.name == "Mine" })
  check("listed as a change", s.differences(a).filter { $0.what == "Name" }.count == 1, "\(s.differences(a).map(\.what))"); check("the instance's own name is none", { _ = try? s.rename([(a, "My step")]); return s.differences(a).filter { $0.what == "Name" }.count == 1 && a.p.name == "My step" }())
  try whole("the name taken back") { let l = kid(a, "Mine"); return try s.reset(l, s.differences(l).filter { $0.what == "Name" }) }; check("the component's name again", a.children.contains { $0.p.name == "Same" })
  _ = try s.rename([(kid(main, "Same"), "Plain")]); check("follows the component", a.children.contains { $0.p.name == "Plain" }); _ = try s.rename([(kid(main, "Plain"), "Same"), (kid(twin, "Same"), "Same")])

  // What another variant keeps
  func dress(_ n: Node) throws { _ = try s.change([(kid(n, "Same"), [.fill([1, 0, 0])]), (kid(n, "Other"), [.fill([1, 0, 0])])]); let t = kid(n, "Label"); _ = try s.changeText(t) { s in var m = try s.textModel(t); m.replace(0..<m.chars.count, with: "Pay", style: m.ids.first ?? 0); try s.write(t, m) } }
  try dress(a); try whole("another variant") { try s.swap(a, to: twin.index) }
  check("kept where both agreed", color(kid(a, "Same")) == [1, 0, 0], "\(color(kid(a, "Same")))"); check("not where they didn't", color(kid(a, "Other")) == [1, 1, 1], "\(color(kid(a, "Other")))"); check("words always stay", kid(a, "Label").p.text == "Pay")
  // Another component keeps by name alone.
  let solo = try box("Solo", 300, 20, 200, 100, in: shelf, "FRAME"); _ = try s.change([(try box("Same", 10, 10, in: solo), [.fill([0, 0, 0])]), (try box("Other", 60, 10, in: solo), [.fill([0, 0, 0])])]); _ = try word("Solo", 110, 20, in: solo, "Label")
  let lone = try s.makeComponent([solo]).1, b = try place(main.index, 900, 300); try dress(b); try whole("another component") { try s.swap([b], to: lone.index) }
  check("a swap keeps by name", color(kid(b, "Same")) == [1, 0, 0] && color(kid(b, "Other")) == [1, 0, 0] && kid(b, "Label").p.text == "Pay", tell(b))

  // Related: the same frame, and the same path
  let far = try box("Icon/Arrow/Left", 0, 900, in: p, "FRAME"), near = try box("Icon/Arrow/Right", 100, 1100, in: p, "FRAME"), deep = try box("Icon/Arrow/Up/Small", 200, 1300, in: p, "FRAME"), apart = try box("Icon/Close", 300, 1500, in: p, "FRAME")
  let room = try box("Room", 0, 2000, 500, 500, in: p, "FRAME"), (l1, l2, l3, l4) = (try s.makeComponent([far]).1, try s.makeComponent([near]).1, try s.makeComponent([deep]).1, try s.makeComponent([apart]).1); _ = try s.move([l1], into: room, at: 0)
  check("the same path", s.related(l1.index).contains(l2.index) && !s.related(l1.index).contains(l3.index) && !s.related(l1.index).contains(l4.index), "\(s.related(l1.index).map(s.title))")
  check("the same frame, a set as one", s.related(lone.index) == [set.index] && s.related(twin.index) == [lone.index], "\(s.related(lone.index).map(s.title)) \(s.related(twin.index).map(s.title))")

  // The variant that takes the place of another
  let c1 = try box("Size=Small, State=Off", 0, 3000, in: p, "FRAME"), c2 = try box("Size=Large, State=Off", 0, 3100, in: p, "FRAME"), c3 = try box("Size=Large, State=On", 0, 3200, in: p, "FRAME"), first = try s.combine(try [c1, c2, c3].map { try s.makeComponent([$0]).1 }).1
  let d1 = try box("Size=Small, State=Off", 400, 3000, in: p, "FRAME"), d2 = try box("Size=Large, State=On", 400, 3100, in: p, "FRAME"), second = try s.combine(try [d1, d2].map { try s.makeComponent([$0]).1 }).1
  func variant(_ set: Node, _ t: String) -> Int { set.children.first { $0.p.name == t }!.index }
  let e = try place(variant(first, "Size=Large, State=On"), 900, 3000); try whole("quiet: a set in place of a set") { try s.swap([e], to: second.index) }; check("the same values", s.component(of: e) == variant(second, "Size=Large, State=On"), s.component(of: e).map(s.title) ?? "")
  _ = try s.swap([e], to: variant(second, "Size=Small, State=Off")); _ = try s.swap([e], to: first.index); check("back in the first", s.component(of: e) == variant(first, "Size=Small, State=Off"), s.component(of: e).map(s.title) ?? "")
  check("nothing in common: the one at the top left", s.counterpart(lone.index, in: first.index) == s.standard(first.index) && s.standard(first.index) == variant(first, "Size=Small, State=Off"))

  // Deleted and brought back
  check("nothing to bring back", !s.canRestore(b)); refused("a component that is there") { _ = try s.restore(mainOf: b) }
  _ = try s.delete([lone]); check("deleted", s.canRestore(b) && !shelf.children.contains { $0.index == lone.index }); try whole("brought back") { try s.restore(mainOf: b).step }
  check("in its old frame", shelf.children.contains { $0.index == lone.index } && !s.canRestore(b) && s.mainPlace(lone.index) != .deleted, tell(shelf)); check("the instance still shows it", s.component(of: b) == lone.index && kid(b, "Label").p.text == "Pay")
  _ = try s.delete([twin]); check("a variant deleted", s.canRestore(a) && set.children.count == 1); try whole("a variant brought back") { try s.restore(mainOf: a).step }; check("in its set again", set.children.contains { $0.index == twin.index } && s.variantGrid(set).first?.values.count == 2, "\(s.variantGrid(set).map(\.values))")
  _ = try s.delete([shelf]); check("a whole frame of them deleted", s.canRestore(b)); try whole("brought back without its frame") { try s.restore(mainOf: b).step }
  check("beside the instance", s.mainPlace(lone.index) != .deleted && p.children.contains { $0.index == lone.index && $0.pageFrame.minX > b.pageFrame.maxX }, tell(p)); check("as large as before", p.children.first { $0.index == lone.index }?.p.size == CGSize(width: 200, height: 100))

  // Slots
  let card = try box("Card", 0, 5000, 300, 300, in: p, "FRAME"), k1 = try box("One", 20, 20, in: card), k2 = try box("Two", 80, 20, in: card), hold = try box("Hold", 20, 100, 100, 100, in: card, "FRAME"), loose = try box("Loose", 500, 5000, in: p)
  check("not outside a component", !s.canWrapInSlot([loose]) && !s.canWrapInSlot([k1])); let main2 = try s.makeComponent([card]).1; check("inside one", s.canWrapInSlot([k1, k2]) && s.canWrapInSlot([k1]) && !s.canWrapInSlot([hold]) && !s.canWrapInSlot([main2]))
  check("a frame can be a slot", s.canBeSlot(hold) && !s.canBeSlot(k1) && !s.canBeSlot(main2)); var made: Node!; try whole("wrapped in a slot") { let r = try s.wrapInSlot([k1, k2]); made = r.1; return r.0 }
  if let w = main2.children.first(where: { $0.p.name == "Slot" }) { check("a slot around both", w.children.count == 2 && !s.canBeSlot(w) && s.mainProperties(main2).contains { $0.name == "Slot" }, "\(s.mainProperties(main2).map(\.name))") } else { check("a slot around both", false, tell(main2)) }; _ = made
  try whole("quiet: a frame turned into a slot") { try s.makeProperty(hold, .slot).0 }; check("only once", !s.canBeSlot(hold)); let copy = try place(main2.index, 900, 5000); check("an instance has both slots", s.slots(of: copy).count == 2, "\(s.slots(of: copy).count)")

  // Auto layout taken away
  let outer = try box("Outer", 0, 6000, 400, 200, in: p, "FRAME"), inner = try box("Inner", 10, 10, 150, 100, in: outer, "FRAME"); _ = try box("I1", 5, 5, in: inner); _ = try box("I2", 60, 5, in: inner); _ = try box("O2", 200, 10, in: outer)
  _ = try s.change([(inner, [.flow(.direction(1))]), (outer, [.flow(.direction(1))])]); check("both arrange", inner.arranges && outer.arranges); func spots() -> [CGRect] { [outer, inner].flatMap { [$0.pageFrame] + $0.children.map(\.pageFrame) } }; let was = spots()
  try whole("all auto layout away") { try s.unarrange([outer]) }; check("neither arranges, all stays", !inner.arranges && !outer.arranges && zip2(spots(), was).allSatisfy { abs($0.minX - $1.minX) < 0.02 && abs($0.minY - $1.minY) < 0.02 && abs($0.width - $1.width) < 0.02 }, "\(spots()) \(was)"); refused("none left") { _ = try s.unarrange([outer]) }

  // The same after saving and opening
  let now = tell(p); try s.export(from: g.archive, to: v); let e2 = try Engine(v); defer { e2.stop() }; let there = tell(try e2.scene.page(0)); check("the same after opening", there == now, there + now)
  print(bad == 0 ? "PASS" : "FAIL", "checks passed:", ok, "failed:", bad); return bad == 0
}
