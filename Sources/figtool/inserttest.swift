import Foundation
import CoreGraphics
import FigCodec

/// figtool folder inserttest : quick insert. Where an instance goes with a frame, a layer, a set or a component selected, and instances in place of other layers.
func insertTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("in.fig"), v = dir.appendingPathComponent("out.fig"); defer { for x in [u, v] { try? fm.removeItem(at: x) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p
  func tell(_ n: Node, _ e: Scene, _ d: Int = 0) -> String { let z = n.p.size ?? .zero, t = n.p.transform ?? .identity; return String(repeating: " ", count: d) + "\(n.p.type ?? "") \(n.p.name ?? "") \(n.p.text ?? "") \(Int(t.tx.rounded())),\(Int(t.ty.rounded())) \(Int(z.width.rounded()))x\(Int(z.height.rounded())) \(n.p.fills?.first?.color.map { Int($0 * 10) } ?? []) \(n.p.type == "INSTANCE" ? e.componentName(e.component(of: n) ?? 0) + "/" + (e.component(of: n).map(e.title) ?? "") : "")\n" + n.children.map { tell($0, e, d + 1) }.joined() }
  func whole(_ w: String, _ f: () throws -> Step) throws {
    let was = tell(p, s), st = try f(), now = tell(p, s), wrote = try tell(s.page(0), s); check(w + ": changes something", now != was); check(w + ": as written", wrote == now, "\n" + wrote + now)
    let back = s.revert(st, g.archive), old = tell(p, s); check(w + ": one undo", old == was, "\n" + old + was); _ = s.revert(back, g.archive); check(w + ": done again", tell(p, s) == now) }
  func refused(_ w: String, _ f: () throws -> Void) { do { try f(); check(w + ": refused", false) } catch { check(w, error is Refusal, "\(error)") } }
  func make(_ t: String, _ name: String, _ r: (Int, Int, Int, Int), in q: Node) throws -> Node { var n: Node!; _ = try s.recorded { n = try s.create(t, name: name, in: q, frame: CGRect(x: r.0, y: r.1, width: r.2, height: r.3)) }; return n }
  func words(_ t: String, _ name: String, in q: Node) throws -> Node { var m = TextModel(); m.base.size = 14; m.autoSize = 1; m.replace(0..<0, with: t, style: 0); var n: Node!; _ = try s.recorded { n = try s.createText(m, in: q, at: CGPoint(x: 8, y: 8)); _ = try s.change([(n, [.rename(name)])]) }; return n }
  func component(_ name: String, _ x: Int, _ c: [CGFloat]) throws -> Node { let f = try make("FRAME", name, (x, 0, 100, 40), in: p); _ = try s.change([(f, [.fill(c)])]); _ = try words("Hello", "Label", in: f); return try s.makeComponent([f]).1 }

  // A set whose first variant in the list isn't the one at the top left, and a component of its own
  let a = try component("Button/Large", 0, [1, 0, 0]), b = try component("Button/Small", 200, [0, 1, 0]), chip = try component("Chip", 500, [0, 0, 1]), set = try s.combine([a, b]).1
  let mains = set.children.filter { $0.p.type == "SYMBOL" }; _ = try s.change([(mains[0], [.move(CGPoint(x: 300, y: 200))])]); let first = mains[1]
  check("a set stands for the variant at its top left", s.standard(set.index) == first.index)
  _ = try s.describe(chip, note: "Small rounded label for tags"); check("what is written about a component", s.notes([chip.index, set.index]) == [chip.index: "Small rounded label for tags"])

  // Where it goes
  let board = try make("FRAME", "Board", (0, 400, 600, 400), in: p), box = try make("ROUNDED_RECTANGLE", "Box", (20, 20, 80, 60), in: board), top = try make("ROUNDED_RECTANGLE", "Top", (40, 30, 80, 60), in: board)
  func seat(_ l: [Node]) -> String { let q = s.seat(l, on: p); return (q.into.p.name ?? "-") + (q.above.map { "<" + ($0.p.name ?? "-") } ?? "") }
  let page = p.p.name ?? "-"
  check("nothing selected: the page", seat([]) == page, seat([])); check("a frame: into it", seat([board]) == "Board"); check("a layer: in front of it", seat([box]) == "Board<Box", seat([box])); check("a set: beside it", seat([set]) == page + "<" + (set.p.name ?? ""), seat([set])); check("a variant takes layers", seat([first]) == first.p.name)
  var made: Node!
  try whole("into a frame") { let (st, n) = try s.insertCopy(of: set.index, in: board, at: CGPoint(x: 300, y: 600)); made = n; return st }
  check("the top left variant, centered at the point", s.component(of: made) == first.index && made.parent === board && made.pageFrame.midX == 300 && made.pageFrame.midY == 600 && made.p.name == set.p.name, "\(made.pageFrame) \(made.p.name ?? "")"); check("in front", board.children.last === made)
  try whole("in front of a layer") { let (st, n) = try s.insertCopy(of: chip.index, in: board, above: box, at: CGPoint(x: 100, y: 450)); made = n; return st }; check("right in front of it", board.children.firstIndex { $0 === made } == 1 && board.children.last !== made && top.parent === board)
  try whole("with the component itself selected") { let (st, n) = try s.insertCopy(of: chip.index, in: chip, at: CGPoint(x: 550, y: 20)); made = n; return st }; check("beside it", made.parent === p && p.children.firstIndex { $0 === made } == p.children.firstIndex { $0 === chip }! + 1)
  try whole("into another component") { let (st, n) = try s.insertCopy(of: chip.index, in: first, at: CGPoint(x: first.pageFrame.midX, y: first.pageFrame.midY)); made = n; return st }; check("inside the variant", made.parent === first)
  try whole("a component that holds the other one") { let (st, n) = try s.insertCopy(of: set.index, in: chip, at: CGPoint(x: 550, y: 20)); made = n; return st }; check("the set shows a chip, so it goes beside", made.parent === p, made.parent?.p.name ?? "")

  // Into auto layout, after the selected layer
  let row = try make("FRAME", "Row", (0, 900, 300, 60), in: p); var cells: [Node] = []; for k in 0..<3 { cells.append(try make("ROUNDED_RECTANGLE", "Cell \(k)", (k * 60, 0, 50, 40), in: row)) }; _ = try s.change([(row, [.flow(.direction(1))])])
  try whole("into a row") { let (st, n) = try s.insertCopy(of: chip.index, in: row, above: cells[0], at: CGPoint(x: 0, y: 900)); made = n; return st }; check("second in the row", row.children.map { $0.p.name ?? "" } == ["Cell 0", "Chip", "Cell 1", "Cell 2"], "\(row.children.map { $0.p.name ?? "" })"); check("the others make room", cells[1].pageFrame.minX >= made.pageFrame.maxX)

  // Instead of other layers
  let sides = try s.placeCopy(of: chip.index, in: board, at: CGPoint(x: 400, y: 700)).1; _ = try s.changeText(sides.children[0]) { var m = try $0.textModel(sides.children[0]); m.replace(0..<m.chars.count, with: "Mine", style: 0); try $0.write(sides.children[0], m) }
  var out: [Node] = []
  try whole("an instance shows the other component") { let r = try s.putInstead([sides], set.index); out = r.1; return r.0 }; check("the same layer, with its words", out.first === sides && s.component(of: sides) == first.index && sides.children.first { $0.p.type == "TEXT" }?.p.text == "Mine", tell(sides, s))
  _ = try s.change([(box, [.flow(.hold(across: 2, down: 1))])]); let at = box.pageFrame, seatOf = board.children.firstIndex { $0 === box }
  try whole("a rectangle becomes an instance") { let r = try s.putInstead([box], chip.index); out = r.1; return r.0 }; check("at its place and in its order", out[0].p.type == "INSTANCE" && out[0].pageFrame.origin == at.origin && board.children.firstIndex { $0 === out[0] } == seatOf && !board.children.contains { $0 === box } && out[0].p.flow?.across == 2 && out[0].p.flow?.down == 1, "\(out[0].pageFrame) \(at)")
  try whole("a cell in a row") { let r = try s.putInstead([cells[2]], chip.index); out = r.1; return r.0 }; check("last in the row", row.children.last === out[0])
  try whole("an instance and a rectangle together") { let r = try s.putInstead([sides, top], chip.index); out = r.1; return r.0 }; check("both show it", out.count == 2 && out.allSatisfy { s.component(of: $0) == chip.index })
  refused("the component itself") { _ = try s.putInstead([chip], chip.index) }; refused("a variant") { _ = try s.putInstead([first], chip.index) }; refused("nothing selected") { _ = try s.putInstead([], chip.index) }; refused("a layer in an instance") { _ = try s.putInstead([sides.children[0]], chip.index) }
  refused("a frame that holds the component") { let f = try make("FRAME", "Holder", (900, 0, 300, 300), in: p); _ = try s.move([chip], into: f, at: 0); _ = try s.putInstead([f], chip.index) }

  let now = tell(p, s); try s.export(from: g.archive, to: v); let e = try Engine(v); defer { e.stop() }; let again = try tell(e.scene.page(0), e.scene); check("written and opened again", again == now, "\n" + again + now)
  print("inserttest: \(ok) ok, \(bad) bad"); return bad == 0 }
