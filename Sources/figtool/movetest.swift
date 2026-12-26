import Foundation
import CoreGraphics
import FigCodec

/// figtool folder movetest : which parent a layer gets when it is dragged over the page, and that it stays where it was let go.
func moveTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("move.fig"), v = dir.appendingPathComponent("move-out.fig"); defer { try? fm.removeItem(at: u); try? fm.removeItem(at: v) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p
  func tell(_ n: Node, _ deep: Int = 0) -> String { let f = n.pageFrame; return String(repeating: " ", count: deep) + String(format: "%@ %@ %.1f,%.1f %.1fx%.1f%@\n", n.p.type ?? "", n.p.name ?? "", f.minX, f.minY, f.width, f.height, n.p.absolute == true ? " free" : "") + n.children.map { tell($0, deep + 1) }.joined() }
  func box(_ name: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat = 40, _ h: CGFloat = 40, in home: Node? = nil, _ type: String = "ROUNDED_RECTANGLE") throws -> Node { var n: Node!; _ = try s.recorded { n = try s.create(type, name: name, in: home ?? p, frame: CGRect(x: x, y: y, width: w, height: h)) }; return n }
  func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
  func refused(_ w: String, _ f: () throws -> Void) { do { try f(); check(w, false, "was not refused") } catch { check(w, error is Refusal, "\(error)") } }
  func to(_ q: CGPoint, _ l: [Node], free: Bool = false, keep: Bool = false, any: Bool = false) -> Node? { s.destination(q, l, in: p, free: free, keep: keep, any: any)?.into }
  /// Drags from the middle of the first one to a point, as the canvas does, and looks at everything that has to hold.
  func drag(_ w: String, _ l: [Node], to q: CGPoint, into want: Node, copy: Bool = false, free: Bool = false, undone: Bool = true) throws {
    let f = l[0].pageFrame, d = CGPoint(x: q.x - f.midX, y: q.y - f.midY), was = tell(p), places = s.tops(l).map(\.pageFrame), old = l.map(\.parent)
    guard let t = s.destination(q, l, in: p, free: free) else { check(w + ": goes somewhere", false); return }; check(w + ": into \(want.p.name ?? "")", t.into === want, t.into.p.name ?? "")
    let (st, now) = try s.drop(l, into: t.into, at: t.at, by: d, copy: copy, free: t.free)
    check(w + ": is in it", now.count == places.count && now.allSatisfy { $0.parent === want }, tell(p)); if copy { check(w + ": the first one stays", Swift.zip(l, old).allSatisfy { $0.parent === $1 }) }
    if t.line == nil { check(w + ": is where it was let go", Swift.zip(now, places).allSatisfy { abs($0.pageFrame.minX - $1.minX - d.x) < 0.02 && abs($0.pageFrame.minY - $1.minY - d.y) < 0.02 }, tell(p)); check(w + ": in front", old.allSatisfy { $0 === want } || want.children.suffix(now.count).elementsEqual(now) { $0 === $1 }) }
    let after = tell(p), page = try s.page(0), wrote = tell(page); check(w + ": as written", wrote == after, wrote + after)
    let back: Step = s.revert(st, g.archive), undoneTree = tell(p); check(w + ": one undo", undoneTree == was, undoneTree + was)
    if !undone { _ = s.revert(back, g.archive); let again = tell(p); check(w + ": done again", again == after, again) } }

  let a = try box("A", 0, 0, 400, 400, "FRAME"), b = try box("B", 600, 0, 400, 400, "FRAME"), small = try box("Small", 300, 300, 50, 50, in: a, "FRAME"), r = try box("R", 20, 20, 100, 100, in: a), loose = try box("Loose", 0, 600, 60, 60)
  check("in its own frame", to(at(200, 200), [r]) == nil); check("half outside, the pointer still in it", to(at(395, 200), [r]) == nil)
  check("not into a frame that is smaller", to(at(320, 320), [r]) == nil && to(at(320, 320), [loose]) === a); check("but something small does go in", to(at(320, 320), [try box("Dot", 900, 900, 10, 10)]) === small)
  try drag("to another frame", [r], to: at(700, 200), into: b); try drag("out of a frame", [r], to: at(500, 700), into: p); try drag("into a frame", [loose], to: at(200, 200), into: a)
  try drag("a copy", [r], to: at(700, 200), into: b, copy: true); try drag("two with other parents", [r, loose], to: at(760, 200), into: b); check("two of which one is in it already", { let l = s.destination(at(760, 200), [b.children.first ?? loose, loose], in: p)?.into; return l === b }())
  let twin = try box("Twin", 0, 1000, 400, 400, "FRAME"), wide = try box("Wide", 1100, 0, 500, 60); check("a frame just as large is a neighbour", to(at(200, 200), [twin]) == nil); check("something larger", to(at(700, 50), [wide]) == nil)
  check("Space keeps the parent", to(at(700, 200), [r], keep: true) == nil && to(at(500, 700), [r], keep: true) == nil && to(at(200, 200), [loose], keep: true) == nil); check("Control changes nothing in an ordinary frame", to(at(700, 200), [r], free: true) === b)

  // Groups follow what is in them, and take nothing here
  let g1 = try box("G1", 40, 200, in: a), g2 = try box("G2", 100, 200, in: a), group = try s.group([g1, g2], frame: false).1; check("a group", group.isGroup && g1.parent === group)
  check("inside the same frame it stays in its group", to(at(300, 100), [g1]) == nil); check("a group takes nothing", to(at(90, 220), [try box("Bit", 900, 900, 5, 5)]) === a); try drag("out of a group and its frame", [g1], to: at(700, 100), into: b); try drag("everything in a group", [g1, g2], to: at(700, 100), into: b); try drag("the group itself", [group], to: at(700, 100), into: b)
  let g3 = try box("G3", 0, 1500), g4 = try box("G4", 60, 1500), free = try s.group([g3, g4], frame: false).1; check("a group on the page", to(at(20, 1700), [g3]) == nil); try drag("out of a group on the page", [g3], to: at(700, 100), into: b)
  check("one press takes the group on the page", g3.reach([]) === free && !free.isOpen && g3.isNested); check("two go into it", g3.reach([free], deeper: true) === g3); check("a frame on the page is open", r.reach([]) === r && a.isOpen)

  // Behind something that doesn't take it
  let top = try box("Top", 650, 50, 30, 30, "FRAME"); check("the frame behind a small one", to(at(660, 60), [loose]) === b); _ = try s.delete([top])
  _ = try s.change([(b, [.look(.pinned(true))])]); check("not into a locked frame", to(at(700, 200), [r]) === p); _ = try s.change([(b, [.look(.pinned(false))]), (b, [.visible(false)])]); check("nor a hidden one", to(at(700, 200), [r]) === p); _ = try s.change([(b, [.visible(true)])])
  let turned = try box("Turned", 1200, 300, 300, 300, "FRAME"); _ = try s.change([(turned, [.transform(CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1500, ty: 300))])]); try drag("into a turned frame", [loose], to: at(1350, 450), into: turned)

  // Sections
  let section = try s.createSection(in: p, frame: CGRect(x: 0, y: 2000, width: 1000, height: 600)).1, inner = try box("Inner", 50, 50, 300, 300, in: section, "FRAME"), other = try s.createSection(in: p, frame: CGRect(x: 1200, y: 2000, width: 300, height: 300)).1
  try drag("into a section", [loose], to: at(600, 2200), into: section); try drag("into a frame of a section", [loose], to: at(200, 2200), into: inner); try drag("out of a frame into its section", [try box("Q", 10, 10, in: inner)], to: at(600, 2200), into: section)
  check("a section doesn't go into a frame", to(at(200, 200), [other]) == nil && to(at(200, 2200), [other]) === section); try drag("a section into a section", [other], to: at(600, 2300), into: section); try drag("a frame into a section", [inner], to: at(300, 1900), into: p)
  let sg = try s.group([try box("S1", 700, 100, in: section), try box("S2", 760, 100, in: section)], frame: false).1; check("one press takes a group in a section", sg.children[0].reach([]) === sg && !sg.isOpen && inner.isOpen)

  // Auto layout
  let row = try s.autoLayout([box("L1", 0, 3000), box("L2", 60, 3000), box("L3", 120, 3000)]).1, tiny = try box("Tiny", 0, 3200, 20, 20), l1 = row.children[0], size = row.p.size!; let mid = at(row.pageFrame.midX, row.pageFrame.midY)
  check("into a row, at a place", s.destination(mid, [tiny], in: p).map { $0.into === row && $0.line != nil && !$0.free } == true); try drag("into a row", [tiny], to: mid, into: row); try drag("into a row with Control", [tiny], to: mid, into: row, free: true, undone: false)
  check("the row stays as it was", row.p.size == size && tiny.p.absolute == true && Solver.agrees(row), tell(row)); check("moving it in the row leaves it free", to(at(mid.x + 20, mid.y), [tiny]) == nil); try drag("free, to the page", [tiny], to: at(500, 700), into: p)
  try drag("out of a row", [l1], to: at(500, 700), into: p); try drag("Control in its own row", [l1], to: mid, into: row, free: true); check("Space in a row", to(at(500, 700), [l1], keep: true) === row)
  check("a row takes nothing larger, unless Command is held", to(mid, [wide]) == nil && to(mid, [wide], any: true) === row); check("Command changes nothing for an ordinary frame", to(at(320, 320), [r], any: true) == nil)

  // Components
  let main = try s.makeComponent([try box("Main", 0, 3500, 200, 200, "FRAME")]).1, copy = try s.duplicate([main], by: at(400, 0)).1[0]; check("a copy takes nothing", copy.p.type == "INSTANCE" && [nil, p].contains { $0 === to(at(500, 3600), [tiny]) }, to(at(500, 3600), [tiny])?.p.name ?? ""); try drag("into a main component", [loose], to: at(100, 3600), into: main)
  _ = try s.change([(copy, [.resize(CGSize(width: 80, height: 80))])]); check("a copy doesn't go into its own main component", to(at(100, 3600), [copy]) == nil)
  let set = try s.makeSet([try s.makeComponent([try box("V1", 0, 4000, 100, 100, "FRAME")]).1, try s.makeComponent([try box("V2", 0, 4200, 100, 100, "FRAME")]).1]).1, one = set.children[0]; check("into a variant", to(at(one.pageFrame.midX, one.pageFrame.midY), [loose]) === one); check("not between variants", to(at(set.pageFrame.minX + 1, set.pageFrame.minY + 1), [loose]) == nil)

  _ = try s.drop([r], into: b, at: b.children.count, by: at(600, 0), copy: false); _ = try s.drop([g3], into: a, at: a.children.count, by: at(100, -1400), copy: false); let end = tell(p); try s.export(from: g.archive, to: v); let e = try Engine(v); defer { e.stop() }; let there = tell(try e.scene.page(0)); check("saved and opened again", there == end, there + "---\n" + end)
  // The point a layer turns about is kept with it, as a share of its size
  do { let one = try box("Hand", 0, 6000, 40, 200), was = s.doc.edits; check("in the middle to begin with", one.p.turnsAbout == nil); let st = try s.setTurningPoint(one, CGPoint(x: 0.5, y: 1)); check("at its foot", one.p.turnsAbout == CGPoint(x: 0.5, y: 1)); check("the same again is no step", try s.setTurningPoint(one, CGPoint(x: 0.5, y: 1)).isEmpty)
    let back = s.revert(st, g.archive); check("one undo", one.p.turnsAbout == nil && s.doc.edits == was); _ = s.revert(back, g.archive); check("and again", one.p.turnsAbout == CGPoint(x: 0.5, y: 1))
    _ = try s.change([(one, [.resize(CGSize(width: 80, height: 100))])]); check("a share, so it stays at the foot of a larger layer", one.p.turnsAbout == CGPoint(x: 0.5, y: 1)); let two = try s.duplicate([one], by: at(200, 0)).1[0]; check("a copy has it too", two.p.turnsAbout == CGPoint(x: 0.5, y: 1))
    _ = try s.setTurningPoint(two, CGPoint(x: 0.5, y: 0.5)); check("back in the middle nothing is kept", two.p.turnsAbout == nil)
    let f = try box("Dial", 400, 6000, 100, 100, "FRAME"), hand = try box("Pointer", 440, 6010, 20, 40, in: f); _ = try s.setTurningPoint(hand, CGPoint(x: 0.5, y: 1)); let m = try s.makeComponent([f]).1, c = try s.placeCopy(of: m.index, in: p, at: at(700, 6050)).1
    check("a layer in an instance has the one of its component", c.children.first?.p.turnsAbout == CGPoint(x: 0.5, y: 1)); refused("but none of its own") { _ = try s.setTurningPoint(c.children[0], .zero) }
    try s.export(from: g.archive, to: v); let e = try Engine(v); defer { e.stop() }; let q = try e.scene.page(0); check("written and opened again", q.children.first { $0.p.name == "Hand" && $0.p.turnsAbout != nil }?.p.turnsAbout == CGPoint(x: 0.5, y: 1) && q.children.filter { $0.p.name == "Hand" }.count == 2); withExtendedLifetime(q) {} }
  print(bad == 0 ? "PASS" : "FAIL", "checks passed:", ok, "failed:", bad); return bad == 0
}
