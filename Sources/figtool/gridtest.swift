import Foundation
import CoreGraphics
import FigCodec

/// figtool folder gridtest : layers that find their own cells, rows that come and go, and what people do to whole rows and columns.
func gridTest(_ dir: URL) throws -> Bool {
  let b = try LayoutBench(dir, "grid"), s = b.s; func check(_ w: String, _ q: Bool, _ more: @autoclosure () -> String = "") { b.check(w, q, more()) }
  /// Names by cell, row after row: "AB/C" with a dot for an empty cell.
  func map(_ n: Node) -> String {
    var out = Array(repeating: Array(repeating: ".", count: n.gridColumns.count), count: n.gridRows.count)
    for a in Lattice.cells(n) { for y in a.cell.row..<(a.cell.row + a.cell.rows) { for x in a.cell.column..<(a.cell.column + a.cell.columns) { if out.indices.contains(y), out[y].indices.contains(x) { out[y][x] = out[y][x] == "." ? a.node.p.name ?? "?" : "!" } else { return "out of the grid" } } } }
    return out.map { $0.joined() }.joined(separator: "/") }
  func cells(_ n: String, _ size: CGFloat = 40, x: CGFloat = 0, y: CGFloat = 0) throws -> [Node] { try n.enumerated().map { try b.box(String($1), size, size, x: x + CGFloat($0) * (size + 10), y: y) } }
  func grid(_ names: String, _ columns: Int, w: CGFloat = 320, h: CGFloat = 320, x: CGFloat = 0, y: CGFloat = 0) throws -> (Node, [String: Node]) {
    let l = try cells(names, x: x, y: y), f = try b.frame("Grid " + names, w, h, x: x, y: y, way: 3, gap: 20, pad: 10, l); try b.set(f, .columns(columns)); return (f, Dictionary(uniqueKeysWithValues: Swift.zip(names.map(String.init), l))) }
  func anchors(_ n: Node) throws -> Bool { try Lattice.cells(n).allSatisfy { a in let f = try s.fields(a.node.index, ["gridRowAnchor", "gridColumnAnchor"]); return "\(f["gridRowAnchor"] ?? "")" == id(n.gridRows[a.cell.row].id) && "\(f["gridColumnAnchor"] ?? "")" == id(n.gridColumns[a.cell.column].id) } }
  func id(_ g: GUID) -> String { "\(g >> 32):\(g & 0xffff_ffff)" }

  // MARK: Automatic positioning
  let (a, k) = try grid("ABCDE", 3); check("a new grid finds the cells itself", a.gridFlows && a.gridAutoRows && map(a) == "ABC/DE.", map(a)); check("rows share the height", a.gridRows.allSatisfy { $0.kind == .flex && $0.value == 1 }); try check("the cells are written too", anchors(a))
  check("as large as their share", abs((Solver.lines(a).rows[0].upperBound - 10) - 140) < 0.01, "\(Solver.lines(a).rows)")
  try b.whole("deleting one") { try s.delete([k["B"]!]) }; check("the others close up", map(a) == "ACD/E..", map(a)); try b.whole("deleting two more") { try s.delete([k["C"]!, k["D"]!]) }; check("and the row that is empty goes", map(a) == "AE.", map(a)); check("one row stays", a.gridRows.count == 1)
  let extra = try cells("FGHIJ", y: 600); try b.whole("putting layers in") { try s.move(extra, into: a, at: 1) }; check("in the order of the list", map(a) == "AFG/HIJ/E..", map(a)); check("three rows now", a.gridRows.count == 3)
  try b.whole("two columns") { try s.change([(a, [.flow(.columns(2))])]) }; check("they flow on", map(a) == "AF/GH/IJ/E.", map(a)); try b.whole("four") { try s.change([(a, [.flow(.columns(4))])]) }; check("and back", map(a) == "AFGH/IJE.", map(a))
  try b.whole("hiding one") { try s.change([(extra[0], [.visible(false)])]) }; check("a hidden layer has no cell", map(a) == "AGHI/JE..", map(a)); try b.whole("showing it") { try s.change([(extra[0], [.visible(true)])]) }; check("it is back where it was", map(a) == "AFGH/IJE.", map(a))
  try b.whole("out of the flow") { try s.change([(extra[1], [.flow(.absolute(true))])]) }; check("nor has one placed by hand", map(a) == "AFHI/JE..", map(a)); try b.set(extra[1], .absolute(false))
  try b.whole("a wide one") { try s.change([(extra[2], [.flow(.span(rows: nil, columns: 3))])]) }; check("goes to the next row when it doesn't fit", map(a) == "AFG./HHHI/JE..", map(a)); try b.whole("a high one") { try s.change([(extra[0], [.flow(.span(rows: 2, columns: nil))])]) }; check("others flow around it", map(a) == "AFG./.F../HHHI/JE..", map(a))
  try b.set(extra[0], .span(rows: 1, columns: nil)); try b.set(extra[2], .span(rows: nil, columns: 1)); check("as before", map(a) == "AFGH/IJE.", map(a)); check("in order", b.tidy(a))
  // Keys and dragging
  try b.whole("one to the right") { try s.nudge([k["A"]!], 1, 0) }; check("past the next one", map(a) == "FAGH/IJE.", map(a)); try b.whole("one down") { try s.nudge([k["A"]!], 0, 1) }; check("a row further", map(a) == "FGHI/JAE.", map(a)); check("no further than the end", try s.nudge([k["E"]!], 1, 0).isEmpty && s.nudge([extra[0]], -1, 0).isEmpty)
  func at(_ n: Node, _ x: CGFloat, _ y: CGFloat) -> CGPoint { let f = n.pageFrame; return CGPoint(x: f.minX + x, y: f.minY + y) }
  let mark = s.spot(in: a, at: at(a, 100, 60), moving: [k["E"]!]); check("a place between two", mark.map { a.children[$0.index].p.name } == "G", "\(String(describing: mark))"); try b.whole("dropping there") { try s.drop([k["E"]!], into: a, at: mark!.index, by: .zero, copy: false).0 }; check("it stands there", map(a) == "FEGH/IJA.", map(a))
  let past = s.spot(in: a, at: at(a, 300, 300), moving: [k["E"]!]); check("behind the last one", past?.index == a.children.count, "\(String(describing: past))"); try b.whole("a copy there") { try s.drop([k["E"]!], into: a, at: past!.index, by: .zero, copy: true).0 }; check("a layer more", map(a) == "FEGH/IJAE", map(a)); try b.whole("another by ⌘D") { try s.duplicate([k["E"]!], by: .zero).0 }; check("next to it", map(a) == "FEEG/HIJA/E...", map(a))
  try b.saved("a grid that flows"); let mark2 = s.spot(in: try b.frame("Empty", 200, 200, x: 900, way: 3, []), at: CGPoint(x: 950, y: 50), moving: []); check("an empty one takes the first", mark2?.index == 0)

  // MARK: Off, and on again
  try b.whole("off") { try s.change([(a, [.flow(.flowing(false))])]) }; check("nobody moves", map(a) == "FEEG/HIJA/E..." && !a.gridFlows && a.gridAutoRows, map(a)); try check("the cells are written", anchors(a)); try b.whole("deleting one leaves a hole") { try s.delete([extra[1]]) }; check("an empty cell", map(a) == "FEE./HIJA/E...", map(a))
  try b.whole("over the hole") { try s.nudge([Lattice.cells(a).first { $0.cell.row == 0 && $0.cell.column == 2 }!.node], 1, 0) }; check("into the empty cell", map(a) == "FE.E/HIJA/E...", map(a)); try b.whole("onto another") { try s.nudge([extra[0]], 0, 1) }; check("they change places", map(a) == "HE.E/FIJA/E...", map(a))
  try b.saved("a grid with holes"); try b.whole("on again") { try s.change([(a, [.flow(.flowing(true))])]) }; check("in the order of the list again", a.gridAutoRows && !map(a).dropLast(4).contains("."), map(a))

  // MARK: Rows that come and go
  let (r, q) = try grid("ABCD", 2, x: 500); try b.whole("five rows") { try s.change([(r, [.flow(.rows(5))])]) }; check("a number turns it off", !r.gridAutoRows && map(r) == "AB/CD/../../..", map(r)); try b.whole("one row") { try s.change([(r, [.flow(.rows(1))])]) }; check("never fewer than its layers need", map(r) == "AB/CD", map(r)); try b.set(r, .rows(4))
  try b.whole("by themselves") { try s.change([(r, [.flow(.autoRows(true))])]) }; check("empty ones are gone", map(r) == "AB/CD" && r.gridAutoRows, map(r)); try b.set(r, .flowing(false)); try b.whole("deleting a whole row") { try s.delete([q["A"]!, q["B"]!]) }; check("takes the row away", map(r) == "CD", map(r))
  try b.set(r, .rows(3)); try b.set(r, .autoRows(false)); try b.whole("moving in a set grid") { try s.nudge([q["C"]!], 0, 2 - 1) }; check("the rows stay", map(r) == ".D/C./..", map(r)); try b.set(r, .autoRows(true)); check("then the last goes", map(r) == ".D/C.", map(r)); _ = try s.change([(q["C"]!, [.visible(false)])]); check("a hidden layer keeps its row", r.gridRows.count == 2, map(r)); _ = try s.change([(q["C"]!, [.visible(true)])]); check("and its cell", map(r) == ".D/C.", map(r))

  // MARK: Fewer tracks: the layers stay
  let (m, z) = try grid("ABCDEFGHI", 3, x: 1000); try b.set(m, .flowing(false), .autoRows(false)); try b.whole("a column less") { try s.change([(m, [.flow(.columns(2))])]) }; check("no layer is lost", Set(map(m).filter { $0 != "/" && $0 != "." }) == Set("ABCDEFGHI") && !map(m).contains("!"), map(m)); check("the others stay", map(m).hasPrefix("AB/DE/GH"), map(m)); check("in order", b.tidy(m))
  try b.set(m, .columns(4)); check("empty columns", map(m).hasPrefix("AB../DE../GH.."), map(m)); try b.whole("three rows") { try s.change([(m, [.flow(.rows(3))])]) }; check("to the nearest cells", m.gridRows.count == 3 && Set(map(m).filter { $0 != "/" && $0 != "." }) == Set("ABCDEFGHI"), map(m))
  try b.set(z["A"]!, .span(rows: 2, columns: 3)); check("those in the way go elsewhere", !map(m).contains("!") && map(m).filter { $0 == "A" }.count == 6, map(m)); try b.whole("narrower than a layer") { try s.change([(m, [.flow(.columns(2))])]) }; check("the layer gets narrower", z["A"]!.spans.columns == 2 && !map(m).contains("!") && Set(map(m).filter { $0 != "/" && $0 != "." }) == Set("ABCDEFGHI"), map(m)); try b.saved("fewer tracks")

  // MARK: Sizes of several
  let (t, y) = try grid("ABCDEF", 3, w: 340, x: 1500); try b.whole("two columns at once") { try s.change([(t, [.flow(.tracks(row: false, [0, 2], .fixed, nil))])]) }; check("each keeps its size", t.gridColumns.map(\.kind) == [.fixed, .flex, .fixed] && t.gridColumns[0].value == t.gridColumns[2].value && abs(t.gridColumns[0].value - 93) <= 1, "\(t.gridColumns.map(\.value))")
  try b.whole("one number for both") { try s.change([(t, [.flow(.tracks(row: false, [0, 2], .fixed, 60))])]) }; let w = Solver.lines(t).columns.map { $0.upperBound - $0.lowerBound }; check("the third takes the rest", w == [60, 160, 60], "\(w)"); try b.whole("as large as the layers") { try s.change([(t, [.flow(.tracks(row: true, [0, 1], .hug, nil))])]) }; check("rows of 40", Solver.lines(t).rows.map { $0.upperBound - $0.lowerBound } == [40, 40])
  b.refused("a column that isn't there") { try b.set(t, .tracks(row: false, [1, 3], .flex, 1)) }; try b.set(t, .tracks(row: false, [0, 1, 2], .flex, nil), .tracks(row: true, [0, 1], .flex, nil)); check("shares of one", (t.gridColumns + t.gridRows).allSatisfy { $0.kind == .flex && $0.value == 1 })

  // MARK: Another order
  try b.set(t, .flowing(false)); try b.set(t, .tracks(row: false, [0], .fixed, 50)); let ids = t.gridColumns.map(\.id); try b.whole("the first column to the end") { try s.moveTracks([0], rows: false, to: 3, of: t).step }; check("with its layers and its size", map(t) == "BCA/EFD" && t.gridColumns.map(\.id) == [ids[1], ids[2], ids[0]] && t.gridColumns[2].value == 50, map(t))
  try b.whole("two together") { try s.moveTracks([1, 2], rows: false, to: 0, of: t).step }; check("both in front", map(t) == "CAB/FDE", map(t)); check("nothing to do", try s.moveTracks([0], rows: false, to: 1, of: t).step.isEmpty && s.moveTracks([0], rows: false, to: 0, of: t).step.isEmpty)
  try b.whole("rows") { try s.moveTracks([1], rows: true, to: 0, of: t).step }; check("the second first", map(t) == "FDE/CAB", map(t)); try b.set(t, .columns(4)); try s.nudgeAway(t, y["E"]!, 3); try b.set(y["D"]!, .span(rows: nil, columns: 2)); check("a wide layer", map(t) == "FDDE/CAB.", map(t))
  check("its tracks go together", s.movable([1], rows: false, to: 4, of: t) == (tracks: [1, 2], to: 4)); let go = try s.moveTracks([1], rows: false, to: 4, of: t); check("to the end", map(t) == "FEDD/C.AB" && go.now == [2, 3], map(t)); _ = s.revert(go.step, b.g.archive); check("nothing comes between them", s.movable([0], rows: false, to: 2, of: t).to == 3 || s.movable([0], rows: false, to: 2, of: t).to == 1); try b.set(y["D"]!, .span(rows: nil, columns: 1))
  try b.set(t, .flowing(true)); check("in the order of the list", map(t).filter { $0 != "/" }.hasPrefix("ABCDEF"), map(t)); try b.whole("moving a column in a grid that flows") { try s.moveTracks([0], rows: false, to: 2, of: t).step }; check("the layers go with it", map(t) == "BACD/FE.." || map(t) == "BACD/FE..", map(t)); try b.saved("another order")

  // MARK: Adding and deleting
  let (d, e) = try grid("ABCDEF", 3, x: 2000); try b.set(d, .flowing(false)); try b.set(d, .autoRows(false)); try b.whole("a column in between") { try s.addTrack(rows: false, at: 1, of: d) }; check("empty", map(d) == "A.BC/D.EF" && d.gridColumns[1].kind == .flex, map(d)); try b.whole("a row in front") { try s.addTrack(rows: true, at: 0, of: d) }; check("empty too", map(d) == "..../A.BC/D.EF", map(d))
  try b.whole("deleting a column") { try s.removeTracks([2], rows: false, of: d) }; check("with what is in it", map(d) == ".../A.C/D.F", map(d)); try b.set(e["A"]!, .span(rows: nil, columns: 2)); try b.whole("deleting under a wide layer") { try s.removeTracks([0], rows: false, of: d) }; check("the layer gets smaller", map(d) == "../AC/.F" && e["A"]!.spans.columns == 1, map(d))
  try b.whole("two rows") { try s.removeTracks([0, 2], rows: true, of: d) }; check("one is left", map(d) == "AC", map(d)); try b.whole("all columns") { try s.removeTracks([0, 1], rows: false, of: d) }; check("one stays, empty", map(d) == "." && d.children.isEmpty, map(d))
  let (o, _) = try grid("ABCDEFG", 3, x: 2500); try b.whole("a column of a grid that flows") { try s.removeTracks([1], rows: false, of: o) }; check("the rest closes up", map(o) == "AC/DF/G.", map(o)); try b.whole("and a row") { try s.removeTracks([0], rows: true, of: o) }; check("a row less", map(o) == "DF/G.", map(o)); try b.whole("adding a row") { try s.addTrack(rows: true, at: 2, of: o) }; check("rows are counted now", !o.gridAutoRows && map(o) == "DF/G./..", map(o)); try b.saved("tracks gone")

  // MARK: Inside a component, and what a copy may not do
  let (c, _) = try grid("ABCD", 2, w: 200, h: 200, x: 3000); let (st, main) = try s.makeComponent([c]); _ = st; let (_, copies) = try s.duplicate([main], by: CGPoint(x: 300, y: 0)); let copy = copies[0]; check("a copy", copy.p.type == "INSTANCE" && copy.gridFlows && copy.gridAutoRows, copy.p.type ?? ""); b.refused("tracks of a copy") { _ = try s.removeTracks([0], rows: false, of: copy) }; b.refused("its positioning") { try b.set(copy, .flowing(false)) }
  try b.whole("a layer less in the component") { try s.delete([main.children[0]]) }; check("the copy follows", copy.children.count == 3 && b.tidy(copy) && copy.children.map { $0.p.transform!.tx } == main.children.map { $0.p.transform!.tx }, b.look(copy))
  // Around it a frame that is as large as its contents
  let (h, _) = try grid("ABCDE", 2, w: 200, h: 200, x: 3600); try b.set(h, .size(1, .hug)); let tall = h.p.size!.height; check("three rows of 40", tall == 20 + 120 + 40, "\(tall)"); try b.whole("one layer less") { try s.delete([h.children[0]]) }; check("the frame gets a row smaller", h.p.size!.height == tall - 60, "\(h.p.size!)"); try b.saved("everything")
  return b.end("grids") }

private extension Scene {
  /// Moves a layer to another column of its row, for the tests.
  func nudgeAway(_ p: Node, _ n: Node, _ column: Int) throws { while let c = Lattice.cells(p).first(where: { $0.node === n })?.cell.column, c < column { _ = try nudge([n], 1, 0) } } }
