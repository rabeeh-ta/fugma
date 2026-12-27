import Foundation
import FigCodec

/// figtool folder canvastest [big.fig] : what hands do on the canvas: gaps and order of several layers, tidying up, copies that repeat a distance, digits for
/// opacity, numbered names and the colour of a page. With a big file, how long the searches in it take.
func canvasTest(_ dir: URL, big: URL? = nil) throws {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool) { if b { ok += 1 } else { bad += 1; print("FAIL", w) } }
  func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
  func same(_ a: [CGRect], _ b: [CGRect]) -> Bool { guard a.count == b.count else { return false }
    for (p, q) in Swift.zip(a, b) { let at: CGFloat = abs(p.minX - q.minX) + abs(p.minY - q.minY), size: CGFloat = abs(p.width - q.width) + abs(p.height - q.height); if at + size > 0.05 { return false } }; return true }

  wholeTest(check)

  // Rows and columns
  let row = Spacing([r(0, 0, 40, 40), r(100, 5, 40, 40), r(50, 0, 40, 40)])
  check("three in a row", row?.across == true && row?.down == false && row?.gap(across: true) == 10 && row?.gap(across: false) == nil)
  check("the order goes by place", row?.column == [0, 2, 1])
  let odd = Spacing([r(0, 0, 40, 40), r(60, 0, 40, 40), r(130, 0, 40, 40)])!
  check("unequal gaps are mixed", odd.gap(across: true) == nil && odd.gaps.map(\.size) == [20, 30])
  check("the gap lies between them", odd.gaps[0].area == r(40, 0, 20, 40))
  check("one gap for all", same(odd.spaced(across: 12, down: nil), [r(0, 0, 40, 40), r(52, 0, 40, 40), r(104, 0, 40, 40)]))
  check("a gap below nothing laps", same(odd.spaced(across: -10, down: nil), [r(0, 0, 40, 40), r(30, 0, 40, 40), r(60, 0, 40, 40)]))
  check("a stack", Spacing([r(0, 0, 40, 40), r(0, 50, 40, 40)])?.gap(across: false) == 10)
  let nine = (0..<9).map { r(CGFloat($0 % 3) * 60, CGFloat($0 / 3) * 70, 40, 50) }, grid = Spacing(nine)!
  check("rows and columns", grid.isGrid && grid.gap(across: true) == 20 && grid.gap(across: false) == 20 && grid.gaps.count == 4 && grid.isTidy)
  check("a grid with other gaps", same(grid.spaced(across: 5, down: 0), (0..<9).map { r(CGFloat($0 % 3) * 45, CGFloat($0 / 3) * 50, 40, 50) }))
  check("a last row that isn't full", Spacing(Array(nine.dropLast(2)))?.isGrid == true)
  check("stairs are no grid", Spacing([r(0, 0, 40, 40), r(60, 60, 40, 40), r(120, 120, 40, 40)]) == nil)
  check("on top of each other", Spacing([r(0, 0, 40, 40), r(5, 5, 40, 40)]) == nil)
  check("one alone", Spacing([r(0, 0, 40, 40)]) == nil)
  check("tidy: even gaps, the tops of a row stay", same(Spacing([r(0, 0, 40, 40), r(58, 3, 40, 40), r(120, 0, 40, 40)])!.tidied(), [r(0, 0, 40, 40), r(60, 3, 40, 40), r(120, 0, 40, 40)]))
  check("tidy: middles stay middles", same(Spacing([r(0, 0, 40, 40), r(50, 10, 20, 20), r(80, 0, 40, 40)])!.tidied(), [r(0, 0, 40, 40), r(50, 10, 20, 20), r(80, 0, 40, 40)]))
  let mess = Spacing.tidied([r(0, 0, 40, 40), r(60, 60, 40, 40), r(130, 7, 40, 40), r(10, 70, 40, 40)]); check("tidy: from no lines at all", Spacing(mess)?.isTidy == true && Spacing(mess)?.isGrid == true)
  check("first to last", same(odd.moved(0, to: 2), [r(130, 0, 40, 40), r(0, 0, 40, 40), r(60, 0, 40, 40)]))
  let wide = Spacing([r(0, 0, 10, 10), r(20, 0, 50, 10), r(80, 0, 10, 10)])!; check("other widths keep the gaps", same(wide.moved(0, to: 1), [r(60, 0, 10, 10), r(0, 0, 50, 10), r(80, 0, 10, 10)]))
  check("a grid changes two places", { let m = grid.moved(0, to: 4); return m[0] == nine[4] && m[4] == nine[0] && m[1] == nine[1] }())
  check("odd numbers", Spacing([.null, r(0, 0, 1, 1)]) == nil)

  try copiesTurn(dir, check)
  // Digits
  var d = DigitTyping(); func t(_ n: Int, _ at: Double) -> String { let x = d.type(n, at: at); return "\(x.value)\(x.again ? " again" : "")" }
  check("5 is half", t(5, 1) == "50"); check("then 5 at once", t(5, 1.3) == "55 again"); check("a third starts over", t(2, 1.5) == "20"); check("later is a new one", t(3, 9) == "30")
  check("0 is all of it", t(0, 20) == "100"); check("00 is nothing", t(0, 20.2) == "0 again"); check("05 is five", { _ = t(0, 30); return t(5, 30.2) == "5 again" }())

  // In a file
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true)
  let u = dir.appendingPathComponent("canvas.fig"), v = dir.appendingPathComponent("canvas-out.fig"); defer { try? fm.removeItem(at: u); try? fm.removeItem(at: v) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); s.shown = p
  func tell(_ n: Node, _ deep: Int = 0) -> String {
    let f = n.pageFrame; var o = String(repeating: " ", count: deep) + (n.p.type ?? "") + " " + (n.p.name ?? "") + " "
    if n.p.type == "CANVAS" { for v in n.p.background ?? [] { o += String(format: "%.3f ", Double(v)) } } else { o += String(format: "%.2f %.2f %.2f %.2f", Double(f.minX), Double(f.minY), Double(f.width), Double(f.height)) }
    o += String(format: " %.3f\n", Double(n.p.opacity ?? 1)); for k in n.children { o += tell(k, deep + 1) }; return o }
  func agree(_ w: String) throws { let a = tell(p), b = try tell(s.page(0)); check(w + ": what is shown is what the records say", a == b); if a != b { print(a, b) } }
  var steps: [Step] = []; func did(_ w: String, _ x: Step) throws { steps.append(x); check(w + " did something", !x.isEmpty); try agree(w) }
  let start = tell(p); var made: [Node] = [], turned: Node!
  check("the first name", s.numbered("Rectangle", near: p) == "Rectangle 1")
  try did("three layers", s.recorded { turned = try s.create("FRAME", name: s.numbered("Frame", near: p), in: p, frame: r(100, 100, 400, 300))
    for x in [0, 60, 130] as [CGFloat] { made.append(try s.create("ROUNDED_RECTANGLE", name: s.numbered("Rectangle", near: turned), in: turned, frame: r(x, 10, 40, 40))) } })
  check("numbered", made.map { $0.p.name } == ["Rectangle 1", "Rectangle 2", "Rectangle 3"] && turned.p.name == "Frame 1")
  let two = try s.duplicate([made[0]], by: CGPoint(x: 0, y: 140)); try did("a copy", two.0); check("a copy counts on", two.1.first?.p.name == "Rectangle 4" && s.numbered("Rectangle", near: p) == "Rectangle 5", "\(two.1.first?.p.name ?? "") \(s.numbered("Rectangle", near: p))")
  try did("a renamed one", s.change([(made[2], [.rename("Rectangle 41")])])); check("the number goes on from the highest", s.numbered("Rectangle", near: p) == "Rectangle 42")
  // A turned parent: distances stay those of the page.
  try did("turning the frame", s.change([(turned, [.transform(CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 400, ty: 100))])]))
  let q = s.spacing(made); check("a column on the page", q?.spacing.down == true && q?.spacing.across == false && q?.spacing.gap(across: false) == nil)
  if let q { try did("equal gaps", s.settle(q.layers, from: q.spacing.boxes, to: q.spacing.spaced(across: nil, down: 24))) }
  check("the gap is there", s.spacing(made)?.spacing.gap(across: false) == 24)
  if let q = s.spacing(made) { check("nothing to do is no step", try s.settle(q.layers, from: q.spacing.boxes, to: q.spacing.spaced(across: nil, down: 24)).isEmpty) }
  let auto = try s.autoLayout([turned]).0; try did("auto layout", auto); check("a frame that lines up its layers has its own gap", s.spacing(made) == nil)

  // A second copy as far as the first
  var trail = CopyTrail(); let one = made[1], from = one.pageFrame; let (k, l) = try s.duplicate([turned], by: .zero); steps.append(k); trail.made(from: turned.pageFrame, l, by: .zero, chosen: false)
  check("not moved: nothing to repeat", trail.next(l, at: l[0].pageFrame) == nil); check("other layers: nothing to repeat", trail.next([one], at: from) == nil)
  try did("dragging the copy", s.change([(l[0], [s.shifted(l[0], CGPoint(x: 140, y: 0))])])); let way = trail.next(l, at: l[0].pageFrame); check("the distance is known", way.map { abs($0.x - 140) < 0.01 && abs($0.y) < 0.01 } == true)
  let (k2, l2) = try s.duplicate(l, by: way ?? .zero); steps.append(k2); trail.made(from: l[0].pageFrame, l2, by: way ?? .zero, chosen: true)
  check("the third lies as far again", abs(l2[0].pageFrame.minX - l[0].pageFrame.minX - 140) < 0.01); check("and so does the one after", trail.next(l2, at: l2[0].pageFrame).map { abs($0.x - 140) < 0.01 } == true); try agree("copies")

  // The colour of the page
  check("a page starts with a colour that shows", { let c = s.pageColor(p); return c.shown && c.opacity == 1 }())
  try did("a page colour", s.recorded { try s.setPageColor(p, [1, 0, 0]) }); check("it is drawn", p.ground == [1, 0, 0, 1])
  try did("half of it", s.recorded { try s.setPageColor(p, [1, 0, 0], opacity: 0.5) }); check("half", abs(p.ground[0] - 0.95) < 0.001 && abs(p.ground[1] - 0.45) < 0.001 && abs(s.pageColor(p).opacity - 0.5) < 0.001)
  try did("hidden", s.recorded { try s.setPageColor(p, [1, 0, 0], opacity: 0.5, shown: false) }); check("the grey shows", abs(p.ground[0] - 0.9) < 0.001 && !s.pageColor(p).shown && s.pageColor(p).rgb == [1, 0, 0])
  let (pg, i) = try s.addPage("", at: 1); check("a new page shows its colour", s.pageBackground(i)?.last == 1); s.loosen(pg); _ = s.revert(pg)

  let end = tell(p); try s.export(from: g.archive, to: v); let w = try Engine(v); let there = try w.scene.page(0); check("saved and opened again", tell(there) == end && w.scene.pageColor(there).shown == false)
  var back: [Step] = []; for x in steps.reversed() { back.append(s.revert(x, g.archive)) }; check("undone", tell(p) == start && s.doc.edits.values.allSatisfy(\.isEmpty)); if tell(p) != start { print(start, tell(p)) }
  for x in back.reversed() { _ = s.revert(x, g.archive) }; check("and done again", tell(p) == end)

  // Which layer a press means
  do { try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); s.shown = p; var f: Node!, box: Node!, a: Node!, b: Node!, deep: Node!, far: Node!
    _ = try s.recorded { f = try s.create("FRAME", name: "Screen", in: p, frame: r(0, 0, 400, 400)); box = try s.create("FRAME", name: "Card", in: f, frame: r(50, 50, 200, 200)); a = try s.create("FRAME", name: "A", in: box, frame: r(10, 10, 80, 80)); b = try s.create("ROUNDED_RECTANGLE", name: "B", in: box, frame: r(100, 10, 80, 80)); deep = try s.create("ELLIPSE", name: "Deep", in: a, frame: r(5, 5, 20, 20)); far = try s.create("ROUNDED_RECTANGLE", name: "Far", in: p, frame: r(500, 0, 50, 50)) }
    check("a first press takes the card", deep.reach([]) === box); check("twice goes one level in", deep.reach([box], deeper: true) === a); check("and one more", deep.reach([a], deeper: true) === deep)
    check("a neighbour at that level", b.reach([a]) === b && b.reach([deep]) === b); check("another place starts at the top again", b.reach([far]) === box); check("deep enough to look", a.isNested && !box.isNested && !f.isNested)
    check("everything under a point", Scene.under(CGPoint(x: 70, y: 70), p) { $0.children }.map { $0.p.name ?? "" } == ["Deep", "A", "Card", "Screen"])
    let before = tell(p), t = try s.change(s.turned([b, a], by: .pi / 2, about: CGPoint(x: 150, y: 100))); check("two turn as one", { let q = b.pageFrame, w = a.pageFrame; return abs(q.midX - 150) < 0.01 && abs(q.midY - 140) < 0.01 && abs(w.midX - 150) < 0.01 && abs(w.midY - 50) < 0.01 }()); try { let x = tell(p), y = try tell(s.page(0)); check("turned as the records say", x == y) }(); _ = s.revert(t); check("turned back", tell(p) == before)
    check("from the middle", fromMiddle(r(0, 0, 120, 100), r(0, 0, 100, 100)) == r(-20, 0, 140, 100) && fromMiddle(r(90, 0, 10, 100), r(0, 0, 100, 100)).width == 1)
    let lock = try s.change([(box, [.look(.pinned(true))])]); check("locked", box.isLocked && deep.isLocked && !f.isLocked); check("the file says so", try s.page(0).children[0].children[0].p.pinned == true && s.fields(box.index, ["locked"])["locked"] as? Bool == true); _ = s.revert(lock); check("unlocked", !deep.isLocked && tell(p) == before)
    var round: Node!; let was = [f.pageFrame, far.pageFrame], took = try s.recorded { round = try s.create("FRAME", name: "Round", in: p, frame: r(-10, -10, 450, 450)); try s.adopt(round) }; check("a frame drawn around layers takes them in", f.parent === round && far.parent === p && [f.pageFrame, far.pageFrame] == was); _ = s.revert(took); check("and gives them back", tell(p) == before)

    // Drawings from elsewhere
    let code = "<?xml version=\"1.0\"?><svg width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" xmlns=\"http://www.w3.org/2000/svg\"><defs><linearGradient id=\"g\"><stop stop-color=\"#00ff00\"/><stop offset=\"1\" stop-color=\"red\"/></linearGradient><clipPath id=\"c\"><rect width=\"24\" height=\"24\"/></clipPath></defs><g transform=\"translate(2 0)\" stroke=\"#F00\" stroke-width=\"2\" stroke-linecap=\"round\"><path d=\"M2 2h8v8H2z\"/><circle cx=\"16\" cy=\"6\" r=\"4\" fill=\"rgb(0,0,255)\" stroke=\"none\" opacity=\".5\"/></g><rect x=\"2\" y=\"14\" width=\"8\" height=\"8\" rx=\"2\" fill=\"url(#g)\"/><line x1=\"14\" y1=\"14\" x2=\"22\" y2=\"22\" style=\"stroke: currentColor\"/><text>no</text></svg>"
    check("SVG is known", SVGDrawing.isLikely(code) && !SVGDrawing.isLikely("svg is a word")); let d = try SVGDrawing(code)
    check("its shapes", d.pieces.count == 4 && d.size == CGSize(width: 48, height: 48) && d.skipped.isEmpty)
    check("in place and twice the size", d.pieces[0].path.boundingBoxOfPath == r(8, 4, 16, 16) && d.pieces[0].weight == 4 && d.pieces[0].cap == 1 && d.pieces[0].fill == nil && d.pieces[0].stroke == [1, 0, 0, 1])
    check("colours", d.pieces[1].fill == [0, 0, 1, 0.5] && d.pieces[1].stroke == nil && d.pieces[2].fill == [0, 1, 0, 1] && d.pieces[3].stroke == [0, 0, 0, 1])
    let (x, n) = try s.place(d, at: CGPoint(x: 100, y: 100), in: p); check("placed", n.pageFrame == r(76, 76, 48, 48) && n.children.count == 3 && n.children[0].pageFrame.insetBy(dx: -0.1, dy: -0.1).contains(r(84, 80, 16, 16))); let all = tell(p); check("as the records say", try tell(s.page(0)) == all)
    try s.export(from: g.archive, to: v); check("saved", try { let w = try Engine(v); return try withExtendedLifetime(w) { try tell(w.scene.page(0)) } }() == all); _ = s.revert(x); check("taken back", tell(p) == before)
    for bad in ["<svg></svg>", "<svg><path d=\"M0 0", "hello", "<svg><rect width=\"0\"/></svg>", String(repeating: "<svg>", count: 5000) + "</svg>"] { do { _ = try SVGDrawing(bad); check("nonsense is refused", false) } catch is Refusal { ok += 1 } catch { check("nonsense is refused in words", false) } }
    check("turning in SVG", { let q = CGPoint(x: 1, y: 0).applying(SVGDrawing.transform("translate(10 0) rotate(90)")); return abs(q.x - 10) < 1e-6 && abs(q.y - 1) < 1e-6 }()) }

  var last = ""; do { try waysTest(u, v) { last = $0; check($0, $1) } } catch { check("after \"\(last)\": \((error as? Refusal)?.message ?? "\(error)")", false) }
  if let big { let g = try Engine(big), s = g.scene; var worst = 0.0, n = 0
    for i in s.pages.indices { let (p, _) = try s.emptyPage(i); for _ in 0..<2 { let from = Date(); _ = s.numbered("Rectangle", near: p); let t = -from.timeIntervalSinceNow * 1000; if t > worst { worst = t; n = i } } }
    print(String(format: "a name on the slowest page (%d): %.1f ms", n, worst))
    // What the pointer costs over a selection: its frame, looked up on every move.
    let p = try s.page(n); var deep: [Node] = []; func walk(_ k: Node, _ d: Int) { if deep.count < 200, d > 4, k.p.size != nil { deep.append(k) }; for c in k.children where deep.count < 200 { walk(c, d + 1) } }; walk(p, 0)
    for l in [Array(deep.prefix(1)), deep] where !l.isEmpty { var w: CGFloat = 0; let from = Date(); for _ in 0..<1000 { w += l.reduce(CGRect.null) { $0.union($1.pageFrame) }.width }; print(String(format: "frame of %d layers: %.1f microseconds", l.count, -from.timeIntervalSinceNow * 1000), w > 0) } }
  print(ok, "right,", bad, "wrong"); if bad > 0 { exit(1) }
}

/// A copy that is turned: the next ones turn as much again and go as far, from middle to middle.
private func copiesTurn(_ dir: URL, _ check: (String, Bool) -> Void) throws {
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("turning.fig"); defer { try? fm.removeItem(at: u) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p
  func turn(_ n: Node) -> CGFloat { let t = n.toPage; return atan2(t.b, t.a) * 180 / .pi }; func mid(_ n: Node) -> CGPoint { CGPoint(x: n.p.size!.width / 2, y: n.p.size!.height / 2).applying(n.toPage) }
  func again(_ t: CopyTrail, _ l: [Node]) throws -> (CGPoint, [Node], CGFloat) {
    let f = l.reduce(CGRect.null) { $0.union($1.pageFrame) }, d = t.next(l, at: f) ?? .zero, k = t.turn(l); var c: [Node] = []
    _ = try s.recorded { c = try s.duplicate(l, by: d).1; if let k { _ = try s.change(s.turned(c, by: k.angle, about: CGPoint(x: k.about.x + d.x, y: k.about.y + d.y))) } }; return (d, c, k?.angle ?? 0) }
  for (w, shift) in [("in place", CGPoint.zero), ("moved too", CGPoint(x: 80, y: 10))] {
    var n: Node!; _ = try s.recorded { n = try s.create("ROUNDED_RECTANGLE", name: "Leaf", in: p, frame: CGRect(x: 100, y: 100, width: 100, height: 20)) }
    let was = [CopyTrail.Place(n)], (_, l) = try s.duplicate([n], by: .zero); var t = CopyTrail(); t.made(from: n.pageFrame, l, by: .zero, chosen: false, was: was); check("\(w): nothing to repeat yet", t.next(l, at: l[0].pageFrame) == nil)
    let c = mid(l[0]); _ = try s.recorded { _ = try s.change(s.turned(l, by: .pi / 6, about: c)); if shift != .zero { _ = try s.change([(l[0], [s.shifted(l[0], shift)])]) } }
    let (d, third, a) = try again(t, l); check("\(w): turned as much again", abs(a - .pi / 6) < 1e-6 && abs(turn(third[0]) - 60) < 0.01); check("\(w): as far again", abs(d.x - shift.x) < 0.01 && abs(d.y - shift.y) < 0.01 && abs(mid(third[0]).x - mid(l[0]).x - shift.x) < 0.01 && abs(mid(third[0]).y - mid(l[0]).y - shift.y) < 0.01)
    var t2 = CopyTrail(); t2.made(from: l[0].pageFrame, third, by: d, chosen: true, was: l.map(CopyTrail.Place.init)); let (_, fourth, _) = try again(t2, third); check("\(w): and the one after", abs(turn(fourth[0]) - 90) < 0.01 && abs(mid(fourth[0]).x - mid(third[0]).x - shift.x) < 0.01) }
}
