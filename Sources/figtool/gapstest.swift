import Foundation
import FigCodec

/// figtool folder gapstest [keep.fig] : borders per side, variables behind numbers and colours, sections, grids, letter shapes, lines between pages and marks for building,
/// each made from nothing, undone, done again, exported and opened again.
func gapsTest(_ dir: URL, keep: URL? = nil) throws {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool) { if b { ok += 1 } else { bad += 1; print("FAIL", w) } }
  func refused(_ w: String, _ f: () throws -> Void) { do { try f(); check(w + " is refused", false) } catch is Refusal { ok += 1 } catch { check(w + " is refused in words: \(error)", false) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true)
  let u = dir.appendingPathComponent("gaps.fig"), v = dir.appendingPathComponent("gaps-out.fig"); defer { try? fm.removeItem(at: u); try? fm.removeItem(at: v) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); s.shown = p
  func r(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
  func near(_ a: CGFloat?, _ b: CGFloat) -> Bool { a.map { abs($0 - b) < 0.02 } ?? false }
  func box(_ n: Node) -> CGRect { CGRect(origin: CGPoint(x: n.p.transform?.tx ?? 0, y: n.p.transform?.ty ?? 0), size: n.p.size ?? .zero) }
  func same(_ a: CGRect, _ b: CGRect) -> Bool { abs(a.minX - b.minX) + abs(a.minY - b.minY) + abs(a.width - b.width) + abs(a.height - b.height) < 0.05 }
  func tell(_ e: Engine, _ n: Node, _ deep: Int = 0) -> String { let b = box(n)
    var o = String(repeating: " ", count: deep) + "\(n.p.type ?? "") \(n.p.name ?? "") \(b.integral) sides \(n.strokeSides) \(n.p.sided == true) links \(e.scene.bindings(n).sorted { $0.key < $1.key }.map { "\($0.key)>\($0.value & 0xffffffff)" }) radius \(n.p.radii?.max() ?? 0) opacity \(n.p.opacity ?? 1) pads \(n.pads) gap \(n.p.gap ?? 0)"
    o += " fill \((n.p.fills ?? []).map { "\($0.color.map { ($0 * 100).rounded() }) \(($0.opacity * 100).rounded()) \($0.colorLink.map { $0 & 0xffffffff } ?? 0) \($0.stops.map { "\($0.0.map { ($0 * 100).rounded() }) \($0.1)" })" }) shadow \((n.p.effects ?? []).map { "\($0.color.map { ($0 * 100).rounded() }) \($0.colorLink.map { $0 & 0xffffffff } ?? 0)" })"
    if n.isGrid { o += " grid \(n.gridColumns.map { "\($0.kind) \($0.value)" }) \(n.gridRows.map { "\($0.kind) \($0.value)" }) \(n.gridGaps)" }; if n.parent?.isGrid == true { o += " cell \(Lattice.cells(n.parent!).first { $0.node === n }.map { "\($0.cell) \($0.stated)" } ?? "")" }
    o += " \(e.scene.handoff(n)) first on top \(n.p.flow?.reversed == true) lines count \(n.p.flow?.borders == true)"
    return o + "\n" + n.children.map { tell(e, $0, deep + 1) }.joined() }
  func now(_ e: Engine, _ page: Node? = nil) throws -> String { try tell(e, page ?? e.scene.page(0)) }
  func agree(_ w: String) throws { let a = try now(g, p), b = try now(g); check(w + ": what is shown is what the records say", a == b); if a != b { for (x, y) in Swift.zip(a.split(separator: "\n"), b.split(separator: "\n")) where x != y { print("  shown ", x, "\n  record", y); break } } }
  var steps: [Step] = []; func did(_ w: String, _ made: @autoclosure () throws -> Step) throws { let x: Step; do { x = try made() } catch let e as Refusal { check(w + ": \(e.message)", false); return }; steps.append(x); check(w + " did something", !x.isEmpty); try agree(w) }
  func edit(_ n: Node, _ e: Edit...) throws -> Step { try s.change([(n, e)]) }
  let start = try now(g)

  // Borders with a thickness per side
  var frame: Node!, a: Node!, b: Node!, c: Node!
  try did("drawing", s.recorded { frame = try s.create("FRAME", name: "Card", in: p, frame: r(0, 0, 300, 100)); a = try s.create("ROUNDED_RECTANGLE", name: "A", in: frame, frame: r(20, 20, 40, 40)); b = try s.create("ROUNDED_RECTANGLE", name: "B", in: frame, frame: r(70, 20, 40, 40)); c = try s.create("ROUNDED_RECTANGLE", name: "C", in: frame, frame: r(120, 20, 40, 40)) })
  try did("a stroke", edit(frame, .paint(.strokes, .add), .strokeWeight(2)))
  try did("only a line below", edit(frame, .look(.sides([0, 0, 4, 0])))); check("the sides", frame.strokeSides == [0, 0, 4, 0])
  try did("one side more", edit(frame, .look(.sides([nil, 6, nil, nil])))); check("others stay", frame.strokeSides == [0, 6, 4, 0])
  try did("one thickness again", edit(frame, .strokeWeight(3))); check("all the same", frame.strokeSides == [3, 3, 3, 3] && frame.p.sided != true)
  refused("sides on a circle") { let e = try s.create("ELLIPSE", name: "Circle", in: p, frame: r(900, 0, 10, 10)); defer { _ = try? s.remove(e) }; _ = try edit(e, .look(.sides([1, 1, 1, 1]))) }
  try did("auto layout", edit(frame, .flow(.start), .flow(.pads([10, 10, 10, 10])), .flow(.gap(10)))); check("lined up inside the stroke", same(box(a), r(13, 13, 40, 40)) && same(box(b), r(63, 13, 40, 40)))
  try did("strokes left out", edit(frame, .flow(.borders(false)))); check("lined up", same(box(a), r(10, 10, 40, 40)) && same(box(b), r(60, 10, 40, 40)))
  try did("borders take room", edit(frame, .flow(.borders(true)))); check("layers start inside the border", same(box(a), r(13, 13, 40, 40)))
  try did("a thicker left border", edit(frame, .look(.sides([nil, nil, nil, 9])))); check("pushes them", same(box(a), r(19, 13, 40, 40)))
  try did("first on top", edit(frame, .flow(.reversed(true)))); check("drawn the other way round", frame.stacked(frame.children).last === a); try did("last on top", edit(frame, .flow(.reversed(false)))); check("and back", frame.stacked(frame.children).last === c)
  try did("borders take no room", edit(frame, .flow(.borders(false)), .strokeWeight(1))); check("back at the padding", same(box(a), r(10, 10, 40, 40)))

  // Variables
  let (vs, kit) = try s.testVariables(); steps.append(vs)
  try did("a variable for the gap", s.bind([frame], Bound.gap, to: kit.small)); check("has its value", frame.p.gap == 8 && s.bindings(frame) == [5: kit.small])
  try did("another one", s.bind([frame], Bound.gap, to: kit.large)); check("takes its place", frame.p.gap == 24 && s.bindings(frame) == [5: kit.large])
  try did("for two paddings", s.bind([frame], [6, 8], to: kit.small)); check("both", frame.pads == [8, 10, 8, 10] && s.bindings(frame).count == 3)
  try did("one padding by hand", edit(frame, .flow(.pads([12, nil, nil, nil])))); check("lets go of that one only", Set(s.bindings(frame).keys) == [5, 8] && frame.pads[0] == 12)
  try did("for the corners", s.bind([a, b], Bound.radius, to: kit.small)); check("all four, on both", a.p.radii == [8, 8, 8, 8] && s.bindings(b).count == 4); try did("corners by hand", edit(a, .radius(3))); check("lets go", s.bindings(a).isEmpty && s.bindings(b).count == 4)
  try did("one corner", s.bind([a], Bound.corner[2], to: kit.large)); check("only that one", a.p.radii == [3, 3, 24, 3] && s.bindings(a) == [17: kit.large]); try did("another corner by hand", edit(a, .look(.corners([7, nil, nil, nil])))); check("keeps the variable", a.p.radii == [7, 3, 24, 3] && s.bindings(a) == [17: kit.large]); try did("all by hand", edit(a, .radius(3))); check("let go", s.bindings(a).isEmpty)
  try did("for a width", s.bind([b], Bound.width, to: kit.large)); check("wide as that", near(b.p.size?.width, 24) && near(c.p.transform?.tx, 12 + 40 + 24 + 24 + 24)); try did("a height by hand", edit(b, .resize(CGSize(width: 24, height: 50)))); check("the width stays", s.bindings(b)[12] == kit.large); try did("a width by hand", edit(b, .resize(CGSize(width: 30, height: 50)))); check("lets go of the width", s.bindings(b)[12] == nil && s.bindings(b).count == 4)
  try did("for the opacity", s.bind([a], Bound.opacity, to: kit.faint)); check("in percent", near(a.p.opacity, 0.5)); try did("let go", s.bind([a], Bound.opacity, to: nil)); check("keeps the value", near(a.p.opacity, 0.5) && s.bindings(a).isEmpty)
  refused("a colour for a gap") { _ = try s.bind([frame], Bound.gap, to: kit.red) }; refused("a number for a colour") { _ = try edit(a, .paint(.fills, .follow(0, kit.small))) }
  try did("a colour", edit(a, .paint(.fills, .follow(0, kit.red)))); check("its colour, see-through part in the opacity", a.p.fills?[0].colorLink == kit.red && near(a.p.fills?[0].color[0], 1) && near(a.p.fills?[0].opacity, 0.5))
  try did("a stroke colour", edit(frame, .paint(.strokes, .follow(0, kit.red)))); check("on the stroke", frame.p.strokes?[0].colorLink == kit.red); try did("a colour by hand", edit(a, .paint(.fills, .color(0, [0, 1, 0])))); check("lets go of the variable", a.p.fills?[0].colorLink == nil)
  try did("a colour once more", edit(a, .paint(.fills, .follow(0, kit.red)))); try did("letting go of it", edit(a, .paint(.fills, .follow(0, nil)))); check("the colour stays", a.p.fills?[0].colorLink == nil && near(a.p.fills?[0].color[0], 1))
  try did("a gradient", edit(b, .paint(.fills, .kind(0, 1)))); try did("a colour of it", edit(b, .paint(.fills, .followStop(0, 1, kit.red)))); check("the second colour follows", near(b.p.fills?[0].stops[1].0[0], 1) && near(b.p.fills?[0].stops[1].0[3], 0.5) && b.p.fills?[0].link(stop: 1) == kit.red && b.p.fills?[0].link(stop: 0) == nil)
  try did("letting go of that", edit(b, .paint(.fills, .followStop(0, 1, nil)))); check("is a plain colour", b.p.fills?[0].link(stop: 1) == nil && near(b.p.fills?[0].stops[1].0[0], 1))
  try did("a shadow", edit(c, .effect(.add(1)))); try did("its colour", edit(c, .effect(.follow(0, kit.red)))); check("follows", c.p.effects?[0].colorLink == kit.red && near(c.p.effects?[0].color[3], 0.5)); try did("a shadow by hand", edit(c, .effect(.alpha(0, 0.2)))); check("lets go", c.p.effects?[0].colorLink == nil)
  var text: Node!; try did("a text", s.recorded { var m = TextModel(); m.base.size = 14; m.autoSize = 1; m.replace(0..<0, with: "Heading 10", style: 0); text = try s.createText(m, in: p, at: CGPoint(x: 0, y: 300)) }); let wide = text.p.size!.width
  try did("a font size", s.bind([text], Bound.fontSize, to: kit.large)); check("is that large", try s.textModel(text).base.size == 24 && text.p.size!.width > wide * 1.4 && s.bindings(text)[32] == kit.large)
  try did("a line height", s.bind([text], Bound.line, to: kit.large)); check("in pixels", near(text.p.size?.height, 24)); func say(_ c: TextChange) throws -> Step { try s.changeText(text) { s in var m = try s.textModel(text); try s.restyle(&m, nil, c); try s.write(text, m) } }
  try did("a size by hand", say(.size(20))); check("keeps the line height", s.bindings(text) == [36: kit.large])
  // In a component and a copy of it
  let (cs, main) = try s.makeComponent([frame]); try did("a component", cs); check("its variables stay", s.bindings(main)[5] == kit.large)
  let (ps, copy) = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 150, y: 600)); try did("a copy", ps); let inner = copy.children[1]; check("a layer in the copy follows the same ones", s.bindings(inner).count == 4)
  try did("corners in the copy", s.bind([inner], Bound.radius, to: kit.large)); check("only there", inner.p.radii?.max() == 24 && s.bindings(copy.children[1])[14] == kit.large && s.bindings(b)[14] == kit.small)
  try did("by hand in the copy", edit(copy.children[1], .radius(5))); check("lets go in the copy", s.bindings(copy.children[1]).isEmpty && s.bindings(b).count == 4)
  func corners(_ n: Node) -> [Difference] { s.differences(n).filter { $0.what == "Corners" } }
  try did("taking that back", s.reset(copy.children[1], corners(copy.children[1]))); check("follows the component's variable again", copy.children[1].p.radii?.max() == 8 && s.bindings(copy.children[1])[14] == kit.small && corners(copy.children[1]).isEmpty)
  try did("the copy's own corners", s.bind([copy], Bound.radius, to: kit.small)); check("on the copy itself", copy.p.radii?.max() == 8 && s.bindings(copy)[14] == kit.small && s.bindings(main)[14] == nil)
  try did("taking those back", s.reset(copy, corners(copy).filter { $0.layer == copy.p.name })); check("no corners, no variable", (copy.p.radii?.max() ?? 0) == 0 && s.bindings(copy)[14] == nil && s.bindings(copy)[5] == s.bindings(main)[5]); try did("and tied again", s.bind([copy], Bound.radius, to: kit.small))
  try did("a shadow on the copy", edit(copy, .effect(.add(1)))); check("only there", copy.p.effects?.count == 1); try did("taking the shadow back", s.reset(copy, s.differences(copy).filter { $0.what == "Effects" })); check("no shadow", (copy.p.effects ?? []).isEmpty && copy.p.radii?.max() == 8)
  try did("a line below the copy", edit(copy, .look(.sides([0, 0, 2, 0])))); check("on the copy only", copy.strokeSides == [0, 0, 2, 0] && main.strokeSides == [1, 1, 1, 1])

  // Grids
  var grid: Node!, cells: [Node] = []
  try did("six boxes", s.recorded { grid = try s.create("FRAME", name: "Grid", in: p, frame: r(1000, 0, 320, 400)); for k in 0..<6 { cells.append(try s.create("ROUNDED_RECTANGLE", name: "\(k)", in: grid, frame: r(10 + 60 * (k % 3), 10 + 60 * (k / 3), 40, 40))) } })
  try did("a grid", edit(grid, .flow(.grid))); check("three columns, as they stood", grid.gridColumns.count == 3 && grid.gridRows.count == 2 && s.arranges(grid)); try check("every layer says its cell", grid.gridFlows && cells.allSatisfy { try s.fields($0.index, ["gridRowAnchor", "gridColumnAnchor"]).count == 2 })
  try did("its distances", edit(grid, .flow(.pads([10, 10, 10, 10])), .flow(.gridGap(row: 20, column: 10)))); check("shared out", same(box(cells[1]), r(10 + 93 + 10, 10, 40, 40).offsetBy(dx: 1 / 3, dy: 0)) && same(box(cells[3]), r(10, 10 + 180 + 20, 40, 40)))
  try did("two columns", edit(grid, .flow(.columns(2)))); check("a row more, nobody lost", grid.gridRows.count == 3 && Set(Lattice.cells(grid).map { $0.cell.row * 2 + $0.cell.column }).count == 6 && same(box(cells[1]), r(165, 10, 40, 40)))
  try did("a set width", edit(grid, .flow(.track(row: false, 0, .fixed, 60)))); check("the other takes the rest", same(box(cells[1]), r(80, 10, 40, 40)))
  try did("filling a cell", edit(cells[1], .flow(.size(0, .fill)))); check("as wide as the column", near(cells[1].p.size?.width, 230))
  try did("in the middle", edit(cells[0], .flow(.cellSide(across: 1, down: nil)))); check("of its column", same(box(cells[0]), r(20, 10, 40, 40)))
  try did("over two columns", edit(cells[0], .flow(.span(rows: nil, columns: 2)))); check("says so", cells[0].spans.columns == 2 && same(box(cells[0]), r(140, 10, 40, 40))); try did("over one again", edit(cells[0], .flow(.span(rows: nil, columns: 1)), .flow(.cellSide(across: 0, down: nil))))
  let was = Lattice.cells(grid).first { $0.node === cells[5] }!.cell; try did("one cell to the left or right", s.nudge([cells[5]], was.column == 0 ? 1 : -1, 0)); check("moved over", Lattice.cells(grid).first { $0.node === cells[5] }!.cell.column != was.column)
  try did("a layer more", s.duplicate([cells[2]], by: .zero).0); check("has a cell of its own", Set(Lattice.cells(grid).map { $0.cell.row * 2 + $0.cell.column }).count == 7 && grid.gridRows.count == 4)
  try did("a variable between rows", s.bind([grid], Bound.rowGap, to: kit.large)); check("as far apart", grid.gridGaps.row == 24 && s.arranges(grid))
  try did("dropping one elsewhere", s.move([cells[4]], into: p, at: 0)); try check("it forgets its cell", cells[4].p.flow?.grid?.rows.isEmpty ?? true && (try s.fields(cells[4].index, ["gridRowAnchor"])).isEmpty)
  try did("fitting its layers", edit(grid, .flow(.size(1, .hug)))); check("as high as the rows", grid.sizing(1) == .hug && s.arranges(grid)); try did("across again", edit(grid, .flow(.direction(1)))); try check("no grid any more", grid.p.stack == 1 && s.arranges(grid) && (try s.fields(cells[0].index, ["gridRowAnchor"])).isEmpty)
  try did("a grid from a row", edit(grid, .flow(.grid)))

  // Sections
  let (ss, sec) = try s.wrapInSection([grid]); try did("wrapping in a section", ss); check("around it", grid.parent === sec && sec.p.type == "SECTION" && same(box(grid), CGRect(x: 80, y: 80, width: grid.p.size!.width, height: grid.p.size!.height)) && near(sec.p.transform?.tx, 920))
  refused("a section around half a frame") { _ = try s.wrapInSection([cells[0]]) }; refused("a section in a frame") { _ = try s.createSection(in: grid, frame: r(0, 0, 10, 10)) }
  try did("its colour", edit(sec, .paint(.fills, .color(0, [0.9, 1, 0.9])))); try did("its name", edit(sec, .rename("Flows"))); check("both changed", sec.p.name == "Flows" && near(sec.p.fills?[0].color[0], 0.9))
  let (s2, two) = try s.createSection(in: p, frame: r(-50, 250, 600, 200)); try did("drawing a section", s2); check("takes what lies in it", text.parent === two && !two.children.contains { $0 === copy } && two.p.name == "Section 1")
  try did("ready to build", s.mark([sec, grid], .ready)); check("the section is marked, not what is in it", s.handoff(sec) == .ready && s.handoff(grid) == .none && s.handoff(two) == .none); try did("no mark", s.mark([sec], .none)); try did("done", s.mark([grid], .done)); check("one left", s.handoff(sec) == .none && s.handoff(grid) == .done); refused("marking a box") { _ = try s.mark([cells[0]], .ready) }

  // Letters
  func features() throws -> [String: Int] { try s.textModel(text).base.features }
  try did("a stylistic set", say(.feature("ss01", true))); try did("no ligatures", say(.feature("liga", false))); check("both kept", try features() == ["ss01": 1, "liga": 0]); try did("ligatures again", say(.feature("liga", true))); try did("the set off", say(.feature("ss01", false))); check("as before", try features() == [:])
  let high = text.p.size!.height; try did("trimmed to capitals", say(.trim(true))); try check("lower", text.p.size!.height < high && (try s.textModel(text).trimmed)); try did("a set for good", say(.feature("cv05", true)))
  let some = Fonts.letterings(try s.textModel(text).base); check("fonts say what they have", !some.isEmpty); print("  \(some.count) kinds of letters in \(try s.textModel(text).base.family): \(some.prefix(4).map(\.name).joined(separator: ", "))")

  // Pages
  let ground: [CGFloat] = [0.25, 0.5, 0.75]; try did("a page colour", s.recorded { try s.setPageColor(p, ground) }); let (pg, made) = try s.addPage("", at: 1); s.loosen(pg)
  try check("a new page has the colour of the one before", Swift.zip(s.pageBackground(made) ?? [], ground).allSatisfy { abs($0 - $1) < 0.001 } && s.pageBackground(made) != nil); _ = s.revert(pg)
  let d = try s.addDivider(at: 1); s.loosen(d); try check("a line between pages", s.pages.count == 2 && (try s.fields(s.pages[1], ["isPageDivider"])).count == 1)

  // There and back, twice
  let done = try now(g); try s.export(from: g.archive, to: v); if let keep { try? fm.removeItem(at: keep); try fm.copyItem(at: v, to: keep) }; let e = try Engine(v); try check("the same when opened again", try now(e) == done); try check("the divider too", e.scene.pages.count == 2 && (try e.scene.fields(e.scene.pages[1], ["isPageDivider"])).count == 1)
  check("grids in order when opened again", try { let q = try e.scene.page(0); var l: [Node] = []; func go(_ n: Node) { if n.isGrid { l.append(n) }; n.children.forEach(go) }; go(q); return !l.isEmpty && l.allSatisfy(Solver.agrees) }())
  let last = s.revert(d); check("the divider goes", s.pages.count == 1); _ = s.revert(last)
  for round in 1...2 { var back: [Step] = []; for x in steps.reversed() { back.append(s.revert(x)) }; check("undone completely \(round)", try now(g) == start); steps = []; for x in back.reversed() { steps.append(s.revert(x)) }; check("done again \(round)", try now(g) == done) }
  print("gaps: \(ok) checks passed, \(bad) failed"); if bad > 0 { exit(1) }
}
