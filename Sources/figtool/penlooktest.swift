import Foundation
import CoreGraphics
import FigCodec

/// figtool folder penlooktest : the stroke the pen and the pencil draw with. Kept, taken from other layers, drawn, undone, written and opened again.
func penLookTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  typealias V = SIMD2<Float>; func net(_ p: [V], _ l: [(Int, Int)]) -> Network { var n = Network(); n.points = p.map { .init(at: $0) }; for (a, b) in l { n.connect(a, b) }; return n }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("pen.fig"), v = dir.appendingPathComponent("pen-out.fig"); defer { for x in [u, v] { try? fm.removeItem(at: x) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, page = try s.page(0); defer { g.stop() }; s.shown = page; var steps: [Step] = []; let black: [CGFloat] = [0, 0, 0, 1], white: [CGFloat] = [1, 1, 1, 1]
  func kept(_ l: PenLook) -> PenLook? { (try? JSONEncoder().encode(l)).flatMap { try? JSONDecoder().decode(PenLook.self, from: $0) } }
  func line(_ y: Float) -> Settled { var q = Shape(); q.net = net([V(0, y), V(120, y), V(120, y + 60)], [(0, 1), (1, 2)]); return Settled(q) }
  func draw(_ l: PenLook, _ y: Float, ink: [CGFloat] = [0, 0, 0, 1]) throws -> Node { var n: Node!; steps.append(try s.recorded { n = try s.draw(line(y), in: page, look: l, ink: ink) }); return n }
  /// The same look, whatever the brush is called inside this file.
  func same(_ a: PenLook, _ b: PenLook) -> Bool { var a = a, b = b; a.brushID = nil; b.brushID = nil; let near = { (x: [CGFloat], y: [CGFloat]) in x.count == y.count && Swift.zip(x, y).allSatisfy { abs($0 - $1) < 0.002 } }; guard near(a.color ?? [], b.color ?? []), near(a.drawn ?? [], b.drawn ?? []), near(a.marks ?? [], b.marks ?? []), near(a.stops.flatMap { $0 }, b.stops.flatMap { $0 }), near([a.miter, a.opacity], [b.miter, b.opacity]) else { return false }
    (a.color, a.drawn, a.marks, a.stops, a.miter, a.opacity) = (b.color, b.drawn, b.marks, b.stops, b.miter, b.opacity); return a == b }

  check("the pencil starts round and 3 wide", PenLook.pencil.weight == 3 && PenLook.pencil.cap == 1 && PenLook.pencil.join == 2 && PenLook.pencil.color == nil); check("the pen 1 wide", PenLook.pen.weight == 1 && PenLook.pen.cap == 0)
  var looks: [(String, PenLook)] = [("pen", .pen), ("pencil", .pencil)]
  do { var l = PenLook(6); l.color = [1, 0, 0, 1]; l.opacity = 0.5; l.dash = [12, 5]; l.join = 1; looks.append(("dashed red", l)); l = PenLook(4); l.color = [0, 0.4, 1, 1]; l.cap = 3; l.miter = 2; looks.append(("arrow", l)); l = PenLook(8); l.cap = 1; l.join = 2; l.drawn = [2, 0.6, 0.5]; looks.append(("by hand", l)); l = PenLook(10); l.stops = [[0, 0, 0], [0.5, 0.5, 0.5], [1, 0, 0]]; looks.append(("tapered", l))
    l = PenLook(14); l.brush = "Leaf"; l.backward = true; l.color = [0, 0.6, 0.3, 1]; looks.append(("stretched brush", l)); l = PenLook(12); l.brush = "Chalk"; l.marks = [0.7, 0.2, 90, 15, 0.8]; looks.append(("scattered brush", l)) }
  var made: [(String, PenLook, Node)] = []
  for (i, (name, l)) in looks.enumerated() {
    check("\(name): kept as it is", kept(l) == l, "\(String(describing: kept(l)))"); let n = try draw(l, Float(i) * 100); made.append((name, l, n)); let r = s.penLook(n, start: black)
    check("\(name): the line gets it", same(r, l), "\(r) for \(l)"); check("\(name): it lies where it was drawn", abs(n.pageFrame.minX) < 0.01 && abs(n.pageFrame.minY - CGFloat(i) * 100) < 0.01, "\(n.pageFrame)"); check("\(name): its color", n.p.strokes?.last.map { Swift.zip($0.color, l.color ?? black).prefix(3).allSatisfy { abs($0 - $1) < 0.001 } && abs($0.opacity - l.opacity) < 0.001 } == true, "\(n.p.strokes ?? [])"); check("\(name): its outline is as wide as it says", l.brush != nil || l.drawn != nil || (n.p.strokeGeo?.isEmpty == false && s.covered(n).boundingBoxOfPath.height >= 60 + l.weight / 2 - 0.1), "\(s.covered(n).boundingBoxOfPath)")
    // The next line from this one, drawn again
    let m = try draw(r, Float(i) * 100, ink: black); check("\(name): the next one is alike", same(s.penLook(m, start: black), l)); if l.brush == nil, l.drawn == nil { check("\(name): and looks alike", s.covered(m).boundingBoxOfPath.equalTo(s.covered(n).boundingBoxOfPath)) }; let undone = steps.removeLast(); _ = s.revert(undone, g.archive) }
  do { var q = Shape(), n: Node!, f: Node!; q.net = net([V(-40, 30), V(60, 90)], [(0, 1)]); let st = try s.recorded { f = try s.create("FRAME", name: "F", in: page, frame: CGRect(x: 300, y: -500, width: 200, height: 200)); n = try s.draw(Settled(q), in: f, look: .pencil, ink: black) }; check("in a frame it lies where it was drawn", n.pageFrame == CGRect(x: 260, y: -470, width: 100, height: 60), "\(n.pageFrame)"); _ = s.revert(st, g.archive) }
  check("a color of its own picks white on dark", try draw(.pencil, 900, ink: white).p.strokes?.last?.color.prefix(3) == [1, 1, 1]); _ = s.revert(steps.removeLast(), g.archive)
  do { var l = PenLook(5); l.brush = "No such brush"; let n = try draw(l, 900); check("a brush this file doesn't have leaves a plain line", s.rough(n) == nil && n.p.strokeWeight == 5 && s.brush(for: l) == nil); _ = s.revert(steps.removeLast(), g.archive) }
  check("a brush by its name", s.brush(for: made[7].1)?.id != nil && s.allBrushes().count == 2, "\(s.allBrushes())")

  // Taken from other layers
  do { var r: Node!, f: Node!, t: Node!; steps.append(try s.recorded { r = try s.create("ROUNDED_RECTANGLE", name: "Box", in: page, frame: CGRect(x: 300, y: 0, width: 100, height: 100)); f = try s.create("FRAME", name: "Plain", in: page, frame: CGRect(x: 500, y: 0, width: 100, height: 100)); t = try s.create("ELLIPSE", name: "Round", in: page, frame: CGRect(x: 700, y: 0, width: 100, height: 100)) })
    func over(_ n: Node, _ x: CGFloat, _ y: CGFloat, _ reach: CGFloat = 3) -> Bool { s.strokes(n, at: CGPoint(x: x, y: y), within: reach) }
    check("no stroke, nothing to take", !over(r, 0, 50) && !over(f, 0, 50)); steps.append(try s.change([(r, [.paint(.strokes, .add), .strokeWeight(8), .paint(.strokes, .color(0, [0.2, 0.4, 0.6])), .paint(.strokes, .opacity(0, 0.7)), .look(.dash([4, 2]))]), (t, [.paint(.strokes, .add), .strokeWeight(2)])]))
    let l = s.penLook(r); check("a border counts as one", l.weight == 8 && l.dash == [4, 2] && abs(l.opacity - 0.7) < 0.001 && l.color.map { abs($0[0] - 0.2) < 0.01 && abs($0[2] - 0.6) < 0.01 } == true, "\(l)"); check("on it, not inside", over(r, 0, 50) && !over(r, 50, 50) && over(t, 0, 50) && !over(t, 50, 50) && !over(t, 3, 3), "\(over(r, 0, 50)) \(over(r, 50, 50)) \(over(t, 0, 50)) \(over(t, 50, 50)) \(over(t, 3, 3))")
    check("on a drawn line and beside it", over(made[1].2, 60, 0) && over(made[1].2, 60, 4) && !over(made[1].2, 60, 20)); steps.append(try s.change([(r, [.paint(.strokes, .visible(0, false))])])); check("a hidden one doesn't", !over(r, 0, 50))
    let h = s.penLook(t); check("black is black when it is taken", h.color?.prefix(3) == t.p.strokes?.last?.color.prefix(3), "\(h)") }

  // Made from shapes: a leaf that lies slanted, a ring with a hole, a rounded box, and what can't be one
  var brushes: [(String, GUID, Bool)] = []
  do { var leaf: Node!, ring: Node!, box: Node!, open: Node!, t: Node!; var q = Shape(); q.net = net([V(0, 20), V(100, 20)], [(0, 1), (1, 0)]); q.net.pieces[0].out = V(20, -40); q.net.pieces[0].into = V(-20, -40); q.net.pieces[1].out = V(-20, 40); q.net.pieces[1].into = V(20, 40); q.net.areas = [.init(loops: [[0, 1]])]
    var h = Shape(); h.net = net([V(0, 0), V(60, 0), V(60, 60), V(0, 60), V(20, 20), V(40, 20), V(40, 40), V(20, 40)], []); h.net.pieces = [(0, 1), (1, 2), (2, 3), (3, 0), (4, 5), (5, 6), (6, 7), (7, 4)].map { .init(a: $0.0, b: $0.1) }; h.net.areas = [.init(evenOdd: true, loops: [[0, 1, 2, 3], [4, 5, 6, 7]])]
    steps.append(try s.recorded { leaf = try s.create(Settled(q), in: page, filled: true); try s.edit(leaf, .rename("Leaf shape")); ring = try s.create(Settled(h), in: page, filled: true); try s.edit(ring, .rename("Dots")); box = try s.create("ROUNDED_RECTANGLE", name: " ", in: page, frame: CGRect(x: 0, y: 1000, width: 40, height: 20)); try s.edit(box, .radius(10)); open = try s.draw(line(1200), in: page, look: .pen, ink: black); t = try s.create("FRAME", name: "F", in: page, frame: CGRect(x: 0, y: 1400, width: 40, height: 20)) })
    steps.append(try s.change([(leaf, [.transform(CGAffineTransform(rotationAngle: .pi / 2).concatenating(CGAffineTransform(translationX: 500, y: 1000)))])])); let had = s.allBrushes().count
    check("closed shapes can be a brush", s.brushProblem(leaf) == nil && s.brushProblem(ring) == nil && s.brushProblem(box) == nil); check("open lines and frames can't", s.brushProblem(open)?.message.contains("closed") == true && s.brushProblem(t) != nil)
    for n in [open!, t!] { var refused = false; do { _ = try s.makeBrush(n, scatters: true) } catch { refused = true }; check("and are refused", refused && s.allBrushes().count == had) }
    for (n, scatters, name) in [(leaf!, false, "Leaf shape"), (ring!, true, "Dots 2"), (box!, false, "Brush"), (leaf!, true, "Leaf shape 2")] { let layers = page.children.count, (st, id) = try s.makeBrush(n, scatters: scatters); steps.append(st); let b = s.allBrushes().first { $0.id == id }; check("\(name): made", b?.name == name && b?.scatters == scatters && page.children.count == layers, "\(String(describing: b))"); brushes.append((name, id, scatters)) }
    _ = s.revert(steps.last!, g.archive); check("one undo takes it away", s.allBrushes().count == had + 3); steps[steps.count - 1] = try s.makeBrush(leaf, scatters: true).0; brushes[3].1 = s.allBrushes().first { $0.name == "Leaf shape 2" }!.id
    // Drawn with
    func used(_ k: Int, _ y: Float) throws -> Node { let n = try draw(.pen, y); steps.append(try s.change([(n, [.strokeWeight(20)])])); steps.append(try s.paint([n], brush: brushes[k].1)); return n }
    let a = try used(0, 1600), b = try used(1, 1800), area = { (n: Node) -> CGPath in var t = n.toPage; return s.covered(n).copy(using: &t)! }; let ra = area(a), rb = area(b)
    check("stretched along the line, as the slanted leaf lies on the page", ra.contains(CGPoint(x: 60, y: 1600)) && ra.boundingBoxOfPath.height >= 60, "\(ra.boundingBoxOfPath)"); check("the ring leaves its hole open", rb.boundingBoxOfPath.width > 100 && !rb.isEmpty)
    made.append(("own stretched brush", s.penLook(a, start: black), a)); made.append(("own scattered brush", s.penLook(b, start: black), b)); check("the pencil can go on with it", s.penLook(a).brush == "Leaf shape" && s.brush(for: s.penLook(a))?.id == brushes[0].1)
    // Into another file, twice; the brush comes once and stays
    let w = dir.appendingPathComponent("pen-other.fig"); defer { try? fm.removeItem(at: w) }; try Blank.write(to: w); let o = try Engine(w), op = try o.scene.page(0); defer { o.stop() }; o.scene.shown = op; let parcel = try s.parcel(s.copied([a]), g.archive); var back: [Step] = []
    for i in 0..<2 { let r = try o.scene.paste(parcel, into: op, above: nil, o.archive) { $0.translatedBy(x: CGFloat(i) * 200, y: 0) }; back.append(r.0); check("pasted into another file it keeps its brush", o.scene.rough(r.1[0])?.hasBrush == true && !o.scene.isRough(r.1[0]) && abs(o.scene.covered(r.1[0]).boundingBoxOfPath.width - s.covered(a).boundingBoxOfPath.width) < 0.5) }
    check("the brush came once", o.scene.allBrushes().map(\.name) == ["Leaf shape"], "\(o.scene.allBrushes())"); back.append(try o.scene.delete(op.children)); check("and stays when the layers go", op.children.isEmpty && o.scene.allBrushes().count == 1); let k = try o.scene.create("ROUNDED_RECTANGLE", name: "K", in: op, frame: CGRect(x: 0, y: 0, width: 50, height: 50)); _ = k
    check("the file tells it by its name", o.scene.brush(for: s.penLook(a))?.id != nil) }

  // Written and opened again
  try s.export(from: g.archive, to: v); let e = try Engine(v), p2 = try e.scene.page(0); defer { e.stop() }
  for (name, l, n) in made { let m = p2.children[page.children.firstIndex { $0 === n }!]; let r = e.scene.penLook(m, start: black); check("\(name): opens the same", same(r, l), "\(r)") }
  for st in steps.reversed() { _ = s.revert(st, g.archive) }; check("all undone", page.children.isEmpty && !s.doc.hasChanges && s.allBrushes().isEmpty, "\(page.children.count) \(s.allBrushes())")
  print(ok, "passed,", bad, "failed"); return bad == 0
}
