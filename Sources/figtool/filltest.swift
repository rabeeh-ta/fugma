import Foundation
import CoreGraphics
import FigCodec

/// What the tests for auto layout share: a new file, layers in it, and checks of a change with undo and of the file as it is written.
final class LayoutBench {
  var ok = 0, bad = 0; let u: URL, v: URL, g: Engine, s: Scene, p: Node
  init(_ dir: URL, _ name: String) throws {
    setvbuf(stdout, nil, _IOLBF, 0); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); u = dir.appendingPathComponent(name + ".fig"); v = dir.appendingPathComponent(name + "-out.fig")
    try Blank.write(to: u); g = try Engine(u); s = g.scene; p = try s.page(0); s.shown = p }
  func end(_ what: String) -> Bool { g.stop(); for x in [u, v] { try? FileManager.default.removeItem(at: x) }; print("\(what): \(ok) checks passed, \(bad) failed"); return bad == 0 }
  func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  func refused(_ w: String, _ f: () throws -> Void) { do { try f(); check(w + ": refused", false) } catch { check(w, error is Refusal, "\(error)") } }
  func box(_ name: String, _ w: CGFloat, _ h: CGFloat, x: CGFloat = 0, y: CGFloat = 0, _ type: String = "ROUNDED_RECTANGLE") throws -> Node { var n: Node!; _ = try s.recorded { n = try s.create(type, name: name, in: p, frame: CGRect(x: x, y: y, width: w, height: h)) }; return n }
  /// A frame with these layers in it. 1 across, 2 down, 3 a grid.
  func frame(_ name: String, _ w: CGFloat, _ h: CGFloat, x: CGFloat = 0, y: CGFloat = 0, way: Int, gap: CGFloat = 10, pad: CGFloat = 20, _ kids: [Node]) throws -> Node {
    let f = try box(name, w, h, x: x, y: y, "FRAME"); if !kids.isEmpty { _ = try s.move(kids, into: f, at: 0) }
    var e: [Edit] = [.flow(way == 3 ? .grid : .direction(way))]; if way < 3 { e += [.flow(.gap(gap))] } else { e += [.flow(.gridGap(row: gap, column: gap))] }
    _ = try s.change([(f, e + [.flow(.pads([pad, pad, pad, pad])), .flow(.size(0, .fixed)), .flow(.size(1, .fixed)), .resize(CGSize(width: w, height: h))])]); return f }
  func set(_ n: Node, _ c: FlowChange...) throws { _ = try s.change([(n, c.map { .flow($0) })]) }
  /// Everything that counts about a layer and what is in it, in words.
  func look(_ n: Node, _ deep: Int = 0) -> String {
    func f(_ v: CGFloat) -> String { String(format: "%.2f", v) }; let t = n.p.transform ?? .identity, z = n.p.size ?? .zero, c = n.p.flow
    var o = String(repeating: " ", count: deep) + "\(n.p.type ?? "")\(n.isGroup ? " group" : "") \(n.p.name ?? "") \(f(t.tx)),\(f(t.ty)) \(f(z.width))x\(f(z.height)) \(n.sizing(0))/\(n.sizing(1)) stack \(n.p.stack ?? 0) gap \(n.p.gap ?? 0) pads \(n.pads) main \(c?.alignMain ?? 0) cross \(c?.alignCross ?? 0) wrap \(c?.wrap ?? false) between \(n.rowGap) spread \(c?.spread ?? 0) lines \(c?.borders ?? false) new \(c?.version ?? 0)\(n.p.absolute == true ? " free" : "")\(n.p.visible == false ? " hidden" : "") spans \(n.spans)"
    if n.isGrid { o += " columns \(n.gridColumns.map { "\($0.kind)\(f($0.value))" }) rows \(n.gridRows.map { "\($0.kind)\(f($0.value))" }) auto \(n.gridAutoRows) flowing \(n.gridFlows)" }
    if n.parent?.isGrid == true, let q = Lattice.cells(n.parent!).first(where: { $0.node === n })?.cell { o += " cell \(q.row),\(q.column)" }
    if n.p.type == "TEXT", let m = try? s.textModel(n) { o += " letters \(m.ids.allSatisfy { $0 == 0 } ? [] : m.ids) look \(m.raw.keys.sorted()) \(m.raw.values.map(\.count).sorted())" }
    if let l = n.p.fills, !l.isEmpty { o += " painted \(l.map { $0.color.map { String(format: "%.2f", $0) }.joined(separator: " ") })" }
    return o + "\n" + n.children.map { look($0, deep + 1) }.joined() }
  /// A change that has to be there, be written as it is shown, go away with one undo and come back.
  func whole(_ w: String, _ f: () throws -> Step) throws {
    let was = look(p), st = try f(), now = look(p), wrote = look(try s.page(0)); check(w + ": changes something", now != was); check(w + ": as written", wrote == now, "\n" + diff(wrote, now))
    let back: Step = s.revert(st, g.archive), old = look(p); check(w + ": one undo", old == was, "\n" + diff(old, was)); _ = s.revert(back, g.archive); check(w + ": done again", look(p) == now) }
  func diff(_ a: String, _ b: String) -> String { let x = a.split(separator: "\n"), y = b.split(separator: "\n"); return Swift.zip(x, y).filter { $0 != $1 }.prefix(4).map { "  \($0)\n  \($1)" }.joined(separator: "\n") + (x.count == y.count ? "" : "\n  \(x.count) and \(y.count) layers") }
  /// The page of the file after it was saved and opened again.
  func again(_ f: (Scene, Node) throws -> Void) throws { try s.export(from: g.archive, to: v); let e = try Engine(v); defer { e.stop() }; let q = try e.scene.page(0); try f(e.scene, q); withExtendedLifetime(e) {} }
  func saved(_ w: String) throws { let now = look(p); try again { _, q in let l = look(q); check(w + ": saved and opened again", l == now, "\n" + diff(l, now)) } }
  /// Every frame puts its layers where they stand.
  func tidy(_ n: Node) -> Bool { (n.p.stack ?? 0 == 0 || Solver.agrees(n)) && n.children.allSatisfy(tidy) }
}

/// figtool folder filltest : a layer in auto layout that is dragged to all the room there is fills the frame.
func fillTest(_ dir: URL) throws -> Bool {
  let b = try LayoutBench(dir, "fill"), s = b.s; func check(_ w: String, _ q: Bool, _ more: @autoclosure () -> String = "") { b.check(w, q, more()) }
  func same(_ x: CGFloat?, _ y: CGFloat?) -> Bool { guard let x, let y else { return x == nil && y == nil }; return abs(x - y) < 0.01 }
  func near(_ a: [CGFloat?], _ c: [CGFloat?]) -> Bool { a.count == c.count && Swift.zip(a, c).allSatisfy { same($0.0, $0.1) } }
  /// Resized by hand to that room, and then filling it: nothing else moves, and it is one step.
  func pull(_ w: String, _ n: Node, _ d: Int, _ to: CGFloat) throws {
    let z = n.p.size!, size = d == 0 ? CGSize(width: to, height: z.height) : CGSize(width: z.width, height: to), fixed = try s.change([(n, [.resize(size)])]), a = places(b.p); check(w + ": by hand it is fixed", n.sizing(d) == .fixed && abs((d == 0 ? n.p.size!.width : n.p.size!.height) - to) < 0.01, "\(n.sizing(d)) \(n.p.size!)"); _ = s.revert(fixed, b.g.archive)
    try b.whole(w) { try s.recorded { _ = try s.change([(n, [.resize(size)])]); _ = try s.change([(n, [.flow(.size(d, .fill))])]) } }; let c = places(b.p)
    check(w + ": it fills", n.sizing(d) == .fill, "\(n.sizing(d))"); check(w + ": and nothing moved", Swift.zip(a, c).allSatisfy { abs($0 - $1) < 0.011 } && a.count == c.count, "\n\(a)\n\(c)"); check(w + ": in order", b.tidy(b.p)) }
  func places(_ n: Node) -> [CGFloat] { let f = n.pageFrame; return [f.minX, f.minY, f.width, f.height] + n.children.flatMap(places) }

  // A column of a set size: across all of the inside, down what the others leave
  let a = try b.box("A", 100, 40), c = try b.box("B", 80, 60, y: 50), d = try b.box("C", 60, 30, y: 120), col = try b.frame("Column", 300, 400, way: 2, [a, c, d])
  check("the room in a column", near(s.full(a), [260, CGFloat(360 - 20 - 90)]), "\(s.full(a))"); check("where it is", s.roomBox(a) == CGRect(x: 20, y: 20, width: 260, height: 360))
  try pull("across a column", a, 0, 260); check("already filling", near([s.full(a)[0]], [260])); try pull("down a column", c, 1, 360 - 20 - 70); check("another fills already", s.full(a)[1] == nil && s.full(d)[1] == nil && near([s.full(c)[1]], [270]), "\(s.full(a)) \(s.full(c))")
  // The frame it fills gets another size
  try b.whole("the column gets wider") { try s.change([(col, [.resize(CGSize(width: 400, height: 500))])]) }; check("both follow", a.p.size == CGSize(width: 360, height: 40) && c.p.size == CGSize(width: 80, height: 370), "\(a.p.size!) \(c.p.size!)")

  // Automatic gap, alignment, hidden layers and layers placed by hand
  let e = try b.box("E", 50, 50), f = try b.box("F", 50, 50, x: 100), h = try b.box("H", 50, 50, x: 200), row = try b.frame("Row", 400, 120, x: 600, way: 1, gap: 12, pad: 10, [e, f, h]); try b.set(row, .align(main: 1, cross: 1))
  _ = try s.change([(h, [.visible(false)])]); check("a hidden layer takes no room", near(s.full(e), [CGFloat(380 - 50 - 12), 100]), "\(s.full(e))"); check("and has none", s.full(h) == [nil, nil]); _ = try s.change([(h, [.visible(true)])])
  try b.set(h, .absolute(true)); check("nor does one placed by hand", near(s.full(e), [CGFloat(380 - 50 - 12), 100]) && s.full(h) == [nil, nil]); try b.set(h, .absolute(false)); try b.set(row, .between(true)); check("with an automatic gap", near(s.full(e), [280, 100]), "\(s.full(e))"); try pull("along a spread row", e, 0, 280); try b.set(e, .size(0, .fixed)); _ = try s.change([(e, [.resize(CGSize(width: 50, height: 50))])])
  // Limits
  try b.set(row, .between(false)); try b.set(e, .limits(0, least: nil, most: 90)); check("a largest size stops it before", s.full(e)[0] == nil && s.full(e)[1] == 100, "\(s.full(e))"); try b.set(e, .limits(0, least: nil, most: 500)); check("a larger one doesn't", near([s.full(e)[0]], [CGFloat(380 - 100 - 24)]))
  try b.set(e, .limits(1, least: 200, most: nil)); check("nor does it count when the layer is larger than the room", s.full(e)[1] == nil); try b.set(e, .limits(1, least: 0, most: nil), .limits(0, least: nil, most: 0)); _ = try s.change([(e, [.resize(CGSize(width: 50, height: 50))])])
  // Frames that are as large as their layers, and lines that wrap
  try b.set(row, .size(1, .hug)); check("no room across a hugging frame", s.full(e)[1] == nil && s.full(e)[0] != nil, "\(s.full(e))"); try b.set(row, .size(0, .hug)); check("none at all", s.full(e) == [nil, nil]); try b.set(row, .size(0, .fixed), .wrap(true)); check("none in lines that wrap", s.full(e) == [nil, nil]); try b.set(row, .wrap(false))

  // A frame with auto layout in another, a text, a layer in proportion
  let k = try b.box("K", 30, 30), chip = try b.frame("Chip", 60, 50, x: 0, y: 700, way: 1, pad: 10, [k]); try b.set(chip, .size(0, .hug), .size(1, .hug)); let side = try b.box("Side", 40, 40, y: 800), card = try b.frame("Card", 200, 300, y: 700, way: 2, pad: 16, [chip, side])
  check("a hugging frame can fill too", near(s.full(chip), [168, CGFloat(268 - 50)]), "\(s.full(chip))"); try pull("a frame in a frame", chip, 0, 168); check("the other way it still hugs", chip.sizing(1) == .hug && chip.p.size?.height == 50); try b.set(card, .size(1, .hug)); check("only across now", near(s.full(chip), [168, nil]), "\(s.full(chip))")
  _ = try s.change([(side, [.look(.locked(true))])]); try pull("in proportion", side, 0, 168); check("the height goes along", abs((side.p.size?.height ?? 0) - 168) < 0.01, "\(side.p.size!)")

  // In a grid the room is the cell
  let g1 = try b.box("G1", 40, 40), g2 = try b.box("G2", 40, 40, x: 60), grid = try b.frame("Grid", 320, 220, x: 600, y: 700, way: 3, gap: 20, pad: 10, [g1, g2]); try b.set(grid, .columns(2)); try b.set(grid, .track(row: true, 0, .flex, 1))
  check("the room in a cell", near(s.full(g1), [140, 200]), "\(s.full(g1)) \(b.look(grid))"); check("the cell itself", s.roomBox(g2) == CGRect(x: 170, y: 10, width: 140, height: 200), "\(String(describing: s.roomBox(g2)))"); try pull("in a cell", g2, 0, 140); try pull("and down", g2, 1, 200)
  // Over several cells: one that fills can be dragged to the next edge
  try b.set(g1, .size(0, .fill)); check("over one or two columns", s.spanRooms(g1, 0).map(\.count) == [1, 2] && s.spanRooms(g1, 0).map(\.size) == [140, 300], "\(s.spanRooms(g1, 0))"); check("only where it fills", s.spanRooms(g1, 1).isEmpty && s.spanRooms(e, 0).isEmpty)
  try b.whole("dragged over two") { try s.recorded { _ = try s.change([(g1, [.resize(CGSize(width: 300, height: g1.p.size!.height))])]); _ = try s.change([(g1, [.flow(.size(0, .fill)), .flow(.span(rows: nil, columns: 2))])]) } }; check("it takes both and fills them", g1.spans.columns == 2 && g1.sizing(0) == .fill && abs(g1.p.size!.width - 300) < 0.01, b.look(grid)); check("back to one", s.spanRooms(g1, 0).map(\.size) == [140, 300]); check("in order with it", b.tidy(b.p)); try b.saved("over two cells"); try b.set(g1, .span(rows: nil, columns: 1)); check("both in one row again", g2.p.size?.height == 200, b.look(grid))
  // Towards the cells before it, with its far side staying: in the order of the list, and with places of their own
  func cell(_ n: Node) -> String { Lattice.cells(n.parent!).first { $0.node === n }.map { "\($0.cell.column),\($0.cell.row) \($0.cell.columns)x\($0.cell.rows)" } ?? "none" }
  for flows in [true, false] {
    let l = try (0..<5).map { try b.box("C\($0)\(flows)", 40, 40, x: CGFloat($0) * 60) }, q = try b.frame("Back \(flows)", 340, 340, x: flows ? 1000 : 1400, y: 700, way: 3, gap: 20, pad: 0, l), last = l[4]; try b.set(q, .columns(3)); try b.set(q, .flowing(flows))
    try b.set(last, .size(0, .fill)); check("it stands in the second row", cell(last) == "1,1 1x1", cell(last)); let r = s.spanRooms(last, 0, back: true); check("one or two columns back", r.map(\.count) == [1, 2] && near(r.map(\.size), [100, 220]), "\(r)"); check("none in a direction it doesn't fill", s.spanRooms(last, 1, back: true).isEmpty)
    try b.whole("dragged back over two") { try s.change([(last, [.flow(.reach(rows: nil, columns: 2))])]) }
    check("it ends where it did", cell(last) == "0,1 2x1", cell(last)); check("whoever stood there makes room", cell(l[3]) == "2,1 1x1" && (0..<3).allSatisfy { cell(l[$0]) == "\($0),0 1x1" }, l.map(cell).joined(separator: " | ")); check("as wide as both", abs(last.p.size!.width - 220) < 0.01)
    try b.whole("smaller from the same side") { try s.change([(last, [.flow(.reach(rows: nil, columns: 1))])]) }; check("the last column of the two", flows || cell(last) == "1,1 1x1", cell(last)); if !cell(last).hasPrefix("0,") { try b.whole("no more cells than there are") { try s.change([(last, [.flow(.reach(rows: nil, columns: 9))])]) } }; check("up to the first column", cell(last).hasPrefix("0,"), cell(last))
    try b.set(last, .size(1, .fill)); try b.whole("up over two rows") { try s.change([(last, [.flow(.reach(rows: 2, columns: nil))])]) }; check("from the first row", cell(last).hasSuffix("x2") && cell(last).contains(",0 "), cell(last)); check("nobody lies over another", { let c = Lattice.cells(q).map(\.cell); return !c.indices.contains { i in c.indices.contains { $0 > i && c[$0].overlaps(c[i]) } } }(), l.map(cell).joined(separator: " | ")) }
  try b.set(grid, .track(row: false, 0, .hug, 1)); check("not in a column as wide as its layers", s.full(g1)[0] == nil && s.full(g1)[1] == 200, "\(s.full(g1))")
  // A row as wide as its contents, but never under 120, with a text that fills it.
  do {
    func line(_ t: String, _ x: CGFloat) throws -> Node { var m = TextModel(); m.base.size = 14; m.autoSize = 1; m.replace(0..<0, with: t, style: 0); var n: Node!; _ = try s.recorded { n = try s.createText(m, in: b.p, at: CGPoint(x: x, y: 5000)) }; return n }
    let long = "Send me a message as soon as it is done", want = try line(long, 0).p.size!.width, t = try line("Label", 400), tick = try b.box("Tick", 16, 16, x: 400, y: 5040), row = try b.frame("Least", 120, 40, x: 400, y: 5100, way: 1, gap: 12, pad: 0, [tick, t])
    try b.set(t, .size(0, .fill)); try b.set(row, .limits(0, least: 120, most: nil), .size(0, .hug), .size(1, .hug)); func at() -> [CGFloat] { [row.p.size!.width, t.p.size!.width] }; check("a short text takes what is left", near(at(), [120, 92]) && row.sizing(0) == .hug && t.sizing(0) == .fill, "\(at())")
    func say(_ n: Node, _ w: String) throws -> Step { try s.changeText(n) { k in var m = try k.textModel(n); m.replace(0..<m.chars.count, with: w, style: 0); try k.write(n, m) } }
    try b.whole("longer words in a row") { try say(t, long) }; check("a row grows with its words", near(at(), [want + 28, want]) && t.p.size!.height < 25, "\(at()) \(want)"); check("in order", b.tidy(row)); try b.saved("a row with longer words")
    try b.set(row, .limits(0, least: 120, most: 200)); check("up to its largest width", near(at(), [200, 172]) && t.p.size!.height > 25, "\(at()) \(t.p.size!)"); try b.set(row, .limits(0, least: 120, most: 0)); check("and on without one", near(at(), [want + 28, want]), "\(at())"); _ = try say(t, "Label"); check("short again", near(at(), [120, 92]), "\(at())")
    let main = try s.makeComponent([row]).1, copy = try s.placeCopy(of: main.index, in: b.p, at: CGPoint(x: 800, y: 5100)).1, own = copy.children.first { $0.p.type == "TEXT" }!; try b.whole("longer words in an instance") { try say(own, long) }; let now = copy.children.first { $0.p.type == "TEXT" }!
    check("an instance grows with its words", near([copy.p.size!.width, now.p.size!.width], [want + 28, want]) && near([main.p.size!.width], [120]), "\(copy.p.size!) \(now.p.size!)"); try b.saved("an instance with longer words") }
  // A mirrored layer follows the sides of its frame as any other does.
  do {
    for (how, wide, left) in [(4, CGFloat(80), CGFloat(20)), (3, 140, 10), (1, 40, 60), (2, 40, 110)] as [(Int, CGFloat, CGFloat)] { for flip in ["not mirrored", "mirrored", "upside down"] {
      let f = try b.box("Holder", 100, 100, x: 1200, y: 5000, "FRAME"), r = try b.box("Held", 40, 20, x: 1210, y: 5010); _ = try s.move([r], into: f, at: 0); let k = f.children[0]
      if flip == "mirrored" { _ = try s.change([(k, [.transform(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 50, ty: 10))])]) }; if flip == "upside down" { _ = try s.change([(k, [.transform(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 10, ty: 30))])]) }
      try b.set(k, .hold(across: how, down: 0)); try b.whole("\(flip), held by \(how)") { try s.change([(f, [.resize(CGSize(width: 200, height: 100))])]) }; let c = CGRect(origin: .zero, size: k.p.size!).applying(k.p.transform!)
      check("\(flip), held by \(how): where it is", abs(c.width - wide) < 0.01 && abs(c.minX - left) < 0.01 && abs(c.minY - 10) < 0.01 && abs(c.height - 20) < 0.01, "\(c)"); _ = try s.delete([f]) } } }
  // Rows that wrap, with automatic spacing: one that is alone on the last line stands at the start.
  do {
    let l = try (0..<3).map { try b.box("W\($0)", 60, 20, x: 2000 + CGFloat($0) * 70, y: 5000) }, row = try b.frame("Wraps", 180, 100, x: 2000, y: 5100, way: 1, gap: 10, pad: 10, l); try b.set(row, .newer(false)); try b.set(row, .align(main: nil, cross: 0), .wrap(true), .crossGap(10), .auto(.between))
    func at() -> [CGPoint] { row.children.map { CGPoint(x: $0.p.transform!.tx, y: $0.p.transform!.ty) }.sorted { ($0.y, $0.x) < ($1.y, $1.x) } }; let p = at(); check("two on a line, one below at the start", p.count == 3 && near([p[0].x, p[1].x, p[2].x], [10, 110, 10]) && p[2].y > p[0].y + 20, "\(p)"); check("in order as wrapped", b.tidy(row)) }
  // Where strokes count, older frames count those that reach out of the layers in them. Newer ones count only what is inside.
  do {
    let l = [try b.box("S1", 30, 30, x: 1600, y: 5000), try b.box("S2", 30, 30, x: 1640, y: 5000)]; _ = try s.change(l.map { ($0, [.paint(.strokes, .add), .strokeWeight(4), .look(.side(0))]) }); let row = try b.frame("Strokes", 100, 40, x: 1600, y: 5100, way: 1, gap: 10, pad: 0, l); try b.set(row, .align(main: 0, cross: 0), .size(0, .hug), .size(1, .hug)); try b.set(row, .newer(false)); try b.set(row, .borders(false))
    func at() -> [CGFloat] { let x = row.children.map { $0.p.transform!.tx }.sorted(); return x + [row.p.size!.width, row.p.size!.height] }; check("strokes that don't count", near(at(), [0, 40, 70, 30]), "\(at())")
    try b.whole("strokes that count") { try s.change([(row, [.flow(.borders(true))])]) }; check("half of a line on the edge", near(at(), [2, 46, 78, 34]) && b.tidy(row), "\(at())"); _ = try s.change(row.children.map { ($0, [.look(.side(2))]) }); check("all of a line outside", near(at(), [4, 52, 86, 38]), "\(at())"); _ = try s.change(row.children.map { ($0, [.look(.side(1))]) }); check("nothing of a line inside", near(at(), [0, 40, 70, 30]), "\(at())")
    _ = try s.change(row.children.map { ($0, [.look(.side(0))]) }); try b.set(row.children[0], .size(0, .fill)); _ = try s.change([(row, [.resize(CGSize(width: 178, height: 34))])]); let w = row.children.map { $0.p.size!.width }.sorted(); check("one that fills leaves room for them", near(w, [30, 130]), "\(w) \(at())"); try b.saved("strokes that count"); try b.set(row, .newer(true)); let now = row.children.map { $0.p.size!.width }.sorted(); check("the newer version doesn't count them", near(now, [30, 138]), "\(now) \(at())") }
  try b.saved("all of it"); return b.end("filling")
}
