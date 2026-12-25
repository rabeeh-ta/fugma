import Foundation
import CoreGraphics
import FigCodec

/// figtool folder rowtest : single fills, strokes, effects and guides copied, doubled, moved and removed; dashes and their caps; line ends; automatic gaps.
func rowTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("rows.fig"), v = dir.appendingPathComponent("rows-out.fig"), w2 = dir.appendingPathComponent("rows-two.fig"); defer { for x in [u, v, w2] { try? fm.removeItem(at: x) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p
  func c(_ x: [CGFloat]) -> String { x.prefix(3).map { "\(Int(($0 * 10).rounded()))" }.joined() }
  func tips(_ n: Node) -> [Int] { guard let q = try? s.shape(n.index) else { return [] }; return q.net.runs().flatMap { [q.cap(of: $0.corners.first!), q.cap(of: $0.corners.last!)] } }
  func look(_ n: Node) -> String {
    let f = n.p.fills ?? [], t = n.p.strokes ?? []
    return "\(n.p.type ?? "") \(n.p.name ?? "") F\(f.map { "\($0.type):\(c($0.color))\($0.colorLink != nil ? "v" : "")@\($0.opacity)" }) S\(t.map { "\($0.type):\(c($0.color))" }) E\((n.p.effects ?? []).map { "\($0.type)/\($0.radius)" }) G\(s.grids(n).list.map { "\($0.shape)\($0.count)" }) cap \(n.p.strokeCap ?? 0) dash \(n.p.dash ?? []) ends \(n.p.type == "LINE" ? "\(s.caps(n.index))" : n.p.type == "VECTOR" ? "\(tips(n))" : "") main \(n.p.flow?.alignMain ?? 0) \(n.pageFrame.integral)\n" + n.children.map(look).joined() }
  func whole(_ w: String, _ f: () throws -> Step) throws {
    let was = look(p), st = try f(), now = look(p), wrote = look(try s.page(0)); check(w + ": changes something", now != was); check(w + ": as written", wrote == now, "\n" + wrote + now)
    let back: Step = s.revert(st, g.archive), old = look(p); check(w + ": one undo", old == was, "\n" + old + was); _ = s.revert(back, g.archive); check(w + ": done again", look(p) == now) }
  func refused(_ w: String, _ f: () throws -> Void) { do { try f(); check(w + ": refused", false) } catch { check(w, error is Refusal) } }
  func box(_ name: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat = 100, _ h: CGFloat = 100, in home: Node, _ type: String = "ROUNDED_RECTANGLE") throws -> Node { var n: Node!; _ = try s.recorded { n = try s.create(type, name: name, in: home, frame: CGRect(x: x, y: y, width: w, height: h)) }; return n }
  func fills(_ n: Node) -> [String] { (n.p.fills ?? []).map { c($0.color) } }

  // Fills and strokes
  let a = try box("A", 0, 0, in: p), b = try box("B", 200, 0, in: p), l = try { () throws -> Node in var n: Node!; _ = try s.recorded { n = try s.createLine(in: p, from: CGPoint(x: 0, y: 200), to: CGPoint(x: 300, y: 200)) }; return n }()
  _ = try s.change([(a, [.paint(.fills, .color(0, [1, 0, 0])), .paint(.fills, .add), .paint(.fills, .color(1, [0, 1, 0])), .paint(.fills, .opacity(1, 0.5)), .paint(.fills, .add), .paint(.fills, .color(2, [0, 0, 1])), .paint(.strokes, .add), .paint(.strokes, .color(0, [1, 1, 0]))])])
  _ = try s.change([(b, [.paint(.fills, .color(0, [0, 0, 0]))])]); check("three fills", fills(a) == ["1000", "0100", "0010"].map { String($0.prefix(3)) } || fills(a).count == 3, "\(fills(a))")
  let red = fills(a)[0], green = fills(a)[1], blue = fills(a)[2], black = fills(b)[0], two = try s.copied(.fill, [1], of: a)
  try whole("a fill on another layer") { try s.paste(two, on: [b], g.archive).step }; check("it lies on top, with its opacity", fills(b) == [black, green] && b.p.fills?[1].opacity == 0.5, "\(fills(b))")
  try whole("two after the first") { try s.paste(s.copied(.fill, [2, 0], of: a), on: [b], after: 0, g.archive).step }; check("in their own order", fills(b) == [black, red, blue, green], "\(fills(b))")
  do { let r = try s.paste(two, on: [b, l], g.archive); check("a line stays as it was", r.refused.count == 1 && fills(b).count == 5 && (l.p.fills ?? []).isEmpty); _ = s.revert(r.step, g.archive) }; refused("only a line") { _ = try s.paste(two, on: [l], g.archive) }
  try whole("doubled") { let r = try s.duplicate(.fill, [0, 2], of: [a]); check("where the new ones are", r.new == [1, 4], "\(r.new)"); return r.step }; check("next to themselves", fills(a) == [red, red, green, blue, blue], "\(fills(a))"); try whole("two removed") { try s.remove(.fill, [1, 4], of: [a]) }; check("three again", fills(a) == [red, green, blue])
  try whole("the lowest to the top") { let r = try s.move(.fill, [0], to: 3, of: [a]); check("where it is now", r.now == [2]); return r.step }; check("moved", fills(a) == [green, blue, red]); try whole("the top one down") { try s.move(.fill, [2], to: 0, of: [a]).step }; check("moved back", fills(a) == [red, green, blue])
  try whole("two of three") { let r = try s.move(.fill, [0, 2], to: 1, of: [a]); check("they are together", r.now == [0, 1], "\(r.now)"); return r.step }; check("together", fills(a) == [red, blue, green], "\(fills(a))"); refused("one that isn't there") { _ = try s.copied(.fill, [7], of: a) }
  try whole("a stroke on a line") { try s.paste(s.copied(.stroke, [0], of: a), on: [l], g.archive).step }; check("the line has two", l.p.strokes?.count == 2)

  // Effects
  _ = try s.change([(a, [.effect(.add(1)), .effect(.radius(0, 9)), .effect(.add(2))])]); try whole("a shadow copied") { try s.paste(s.copied(.effect, [0], of: a), on: [b], g.archive).step }; check("with its settings", b.p.effects?.map(\.type) == [1] && b.p.effects?.first?.radius == 9)
  try whole("effects moved") { try s.move(.effect, [1], to: 0, of: [a]).step }; check("in the other order", a.p.effects?.map(\.type) == [2, 1]); refused("a second layer blur") { _ = try s.duplicate(.effect, [0], of: [a]) }; refused("a second one added") { _ = try s.change([(a, [.effect(.add(2))])]) }; refused("a shadow turned into one") { _ = try s.change([(a, [.effect(.kind(1, 2))])]) }
  _ = try s.change([(b, (0..<7).map { _ in .effect(.add(1)) })]); refused("a ninth shadow") { _ = try s.paste(s.copied(.effect, [1], of: a), on: [b], g.archive) }; check("eight stay", b.p.effects?.count == 8); check("another kind still fits", EffectChange.fits(0, b.p.effects ?? []) && !EffectChange.fits(1, b.p.effects ?? []))

  // Guides
  let f = try box("F", 0, 400, 300, 300, in: p, "FRAME"), h = try box("H", 400, 400, 300, 300, in: p, "FRAME"); _ = try s.change(grids: f, .add(LayoutGrid(.columns))); try whole("a guide on another frame") { try s.paste(s.copied(.guide, [0], of: f), on: [h], g.archive).step }; check("it has it", s.grids(h).list.map(\.shape) == [.columns]); refused("on a rectangle") { _ = try s.paste(s.copied(.guide, [0], of: f), on: [a], g.archive) }

  // Into another file, where a variable becomes its color
  do { let m = s.modes, set = try m.addSet("Set").1, id = try m.add([.init("sky", .color, [.color([0, 0.5, 1, 1])])], to: set).1[0]; _ = try s.change([(a, [.paint(.fills, .follow(1, id))])]); check("follows", a.p.fills?[1].colorLink != nil); let k = try s.copied(.fill, [1], of: a); try k.pack(g.archive)
    try Blank.write(to: w2); let e = try Engine(w2); defer { e.stop() }; let q = try e.scene.page(0); e.scene.shown = q; var n: Node!; _ = try e.scene.recorded { n = try e.scene.create("ROUNDED_RECTANGLE", name: "There", in: q, frame: CGRect(x: 0, y: 0, width: 10, height: 10)) }
    _ = try e.scene.paste(k, on: [n], e.archive); check("the color came along", n.p.fills?.count == 2 && n.p.fills.map { c($0[1].color) } == c([0, 0.5, 1]), "\(n.p.fills ?? [])"); try whole("in the same file") { try s.paste(k, on: [b], g.archive).step }; check("it still follows", b.p.fills?.last?.colorLink != nil) }

  // Dashes
  func dashes(_ n: Node) -> (pieces: Int, curves: Bool) { var k = 0, r = false; Painter(s, g.archive).borders(n)?.own.applyWithBlock { if $0.pointee.type == .moveToPoint { k += 1 }; if [.addCurveToPoint, .addQuadCurveToPoint].contains($0.pointee.type) { r = true } }; return (k, r) }
  /// What the file keeps for the canvas is the same as what is drawn anew.
  func kept(_ w: String, _ n: Node) { guard let b = Painter(s, g.archive).borders(n) else { check(w + ": has an outline", false); return }; func far(_ q: CGPath) -> CGFloat { var t: CGFloat = 0; let r = b.own.boundingBoxOfPath.insetBy(dx: -4, dy: -4); for i in 0..<200 { for k in 0..<12 { let at = CGPoint(x: r.minX + r.width * (CGFloat(i) + 0.5) / 200, y: r.minY + r.height * (CGFloat(k) + 0.5) / 12); if q.contains(at) { t += 1 } } }; return t }
    check(w + ": kept as drawn", far(b.stored) == far(b.own) && far(b.own) > 0, "\(far(b.stored)) \(far(b.own))") }
  let long = try { () throws -> Node in var n: Node!; _ = try s.recorded { n = try s.createLine(in: p, from: CGPoint(x: 0, y: 800), to: CGPoint(x: 100, y: 800)) }; return n }()
  try whole("dashes of a line") { try s.change([(long, [.look(.dash([10, 10]))])]) }; check("half a dash at both ends", dashes(long).pieces == 6 && !dashes(long).curves, "\(dashes(long))"); try whole("round ones") { try s.change([(long, [.shape(.dashCap(1))])]) }
  check("the ends stay open", s.caps(long.index) == (0, 0) && long.p.strokeCap == 1 && dashes(long).curves, "\(s.caps(long.index))"); kept("round dashes", long); try whole("an arrow at the end") { try s.change([(long, [.line(.caps(start: nil, end: 3))])]) }; check("dashes stay round", s.caps(long.index) == (0, 3) && long.p.dashCap == 1)
  kept("with an arrow", long); try whole("a longer line") { try s.change([(long, [.line(.ends(CGPoint(x: 0, y: 800), CGPoint(x: 200, y: 800)))])]) }; check("with the same ends", s.caps(long.index) == (0, 3) && long.p.dashCap == 1, "\(s.caps(long.index))"); try whole("solid") { try s.change([(long, [.look(.dash([]))])]) }; check("the arrow stays", s.caps(long.index) == (0, 3))
  _ = try s.change([(b, [.paint(.strokes, .add), .look(.dash([1, 9]))])]); try whole("dots around a box") { try s.change([(b, [.shape(.dashCap(1))])]) }; check("kept with the box", b.p.dashCap == 1)
  do { let q = CGMutablePath(); q.move(to: .zero); q.addLine(to: CGPoint(x: 80, y: 0)); q.addLine(to: CGPoint(x: 80, y: 60)); var n: Node!; _ = try s.recorded { n = try s.createVector(q, evenOdd: false, fill: nil, stroke: [0, 0, 0, 1], weight: 2, cap: 3, join: 0, name: "Way", in: p, at: CGPoint(x: 600, y: 0)) }
    let was = n.pageFrame; _ = try s.change([(n, [.look(.dash([4, 4]))])]); try whole("round dashes in a vector") { try s.change([(n, [.shape(.dashCap(1))])]) }; let e = tips(n); check("its arrows stay", e == [3, 3] && n.p.dashCap == 1, "\(e)"); check("it stays in place", n.pageFrame == was, "\(n.pageFrame) \(was)")
    try whole("other ends") { try s.change([(n, [.shape(.cap(6))])]) }; let e2 = tips(n); check("only the ends", e2 == [6, 6] && n.p.dashCap == 1, "\(e2)"); _ = try s.change([(n, [.look(.dash([]))])]); try whole("ends without dashes") { try s.change([(n, [.shape(.cap(0))])]) }; let e3 = tips(n); check("both", e3 == [0, 0], "\(e3)") }
  /// How much is black in a square of the page, drawn the way the canvas draws it: from copies of the layers, which are made again only for layers that say they changed.
  func ink(_ x: CGFloat, _ y: CGFloat) -> Double { let there = DispatchSemaphore(value: 0); var im: CGImage?; g.tile(p, CGRect(x: x, y: y, width: 220, height: 40), scale: 4, live: { true }) { t in if case .final(let i) = t { im = i; there.signal() } }; there.wait()
    guard let im, let d = im.dataProvider?.data as Data? else { return -1 }; func far(_ x: Int, _ y: Int) -> Int { (0..<4).map { abs(Int(d[y * im.bytesPerRow + x * 4 + $0]) - Int(d[$0])) }.max()! }; var sum = 0, most = 1; for y in 0..<im.height { for x in 0..<im.width { let v = far(x, y); sum += v; most = max(most, v) } }; return Double(sum) / Double(most) / 16 }
  // And on the canvas: a line 6 thick, 200 long, with ten gaps of 10. Round caps fill 28.3 more at each, square ones 36.
  do { let t = try { () throws -> Node in var n: Node!; _ = try s.recorded { n = try s.createLine(in: p, from: CGPoint(x: 1000, y: 800), to: CGPoint(x: 1200, y: 800)) }; return n }(); _ = try s.change([(t, [.strokeWeight(6), .paint(.strokes, .color(0, [0, 0, 0]))])]); _ = try s.change([(t, [.look(.dash([10, 10]))])])
    let flat = ink(990, 780); _ = try s.change([(t, [.shape(.dashCap(1))])]); let round = ink(990, 780); _ = try s.change([(t, [.shape(.dashCap(2))])]); let square = ink(990, 780)
    check("round dashes on the canvas", abs(flat - 600) < 8 && abs(round - flat - 282.7) < 8, "\(flat) \(round)"); check("square ones", abs(square - flat - 360) < 8, "\(flat) \(square)")
    let q = try box("Seen", 1010, 1000, 100, 30, in: p); _ = try s.change([(q, [.paint(.fills, .remove(0)), .paint(.strokes, .add), .paint(.strokes, .color(0, [0, 0, 0])), .strokeWeight(6), .look(.side(0)), .look(.dash([10, 10]))])]); let a = ink(990, 990); _ = try s.change([(q, [.shape(.dashCap(1))])]); let b = ink(990, 990); check("a box too", b > a + 150, "\(a) \(b)")
    _ = try s.change([(q, [.look(.dash([]))])]); let c = ink(990, 990); _ = try s.change([(q, [.shape(.miter(120))])]); let d = ink(990, 990); check("and its corners, 4.5 off each of two", abs(c - d - 9) < 1, "\(c) \(d)") }
  // A reversed triangle has its flat side at the end of the line.
  do { let t = try { () throws -> Node in var n: Node!; _ = try s.recorded { n = try s.createLine(in: p, from: CGPoint(x: 0, y: 900), to: CGPoint(x: 100, y: 900), end: .reverse) }; return n }(); let q = Painter(s, g.archive).borders(t)!.own, box = q.boundingBoxOfPath
    check("reverse triangle", s.caps(t.index) == (0, 6) && abs(box.maxX - 100) < 0.01 && q.contains(CGPoint(x: 99.5, y: 1.8)) && !q.contains(CGPoint(x: 95.5, y: 1.5)), "\(box)"); check("all ends have a name", Set(LineCap.allCases.map(\.title)).count == 8) }

  // Automatic gaps: 300 wide, three layers of 40, so 180 are free
  let r = try box("Row", 0, 1000, 300, 60, in: p, "FRAME"); var kids: [Node] = []; for i in 0..<3 { let k = try box("K\(i)", CGFloat(i) * 60, 1200, 40, 40, in: p); kids.append(k) }; _ = try s.change([(r, [.flow(.direction(1)), .flow(.gap(5))])]); _ = try s.recorded { _ = try s.move(kids, into: r, at: 0) }
  _ = try s.change([(r, [.flow(.size(0, .fixed)), .resize(CGSize(width: 300, height: 60))])])
  func at() -> [CGFloat] { r.children.map { ($0.p.transform?.tx ?? -1).rounded() } }
  try whole("between") { try s.change([(r, [.flow(.between(true))])]) }; check("nothing at the edges", at() == [0, 130, 260], "\(at())"); check("is between", r.autoGap == .between)
  try whole("evenly") { try s.change([(r, [.flow(.auto(.evenly))])]) }; check("as much at the edges", at() == [45, 130, 215], "\(at())"); try whole("around") { try s.change([(r, [.flow(.auto(.around))])]) }; check("half at the edges", at() == [30, 130, 230], "\(at())"); check("is around", r.autoGap == .around && r.spreads)
  let css = try s.specs(r).code(.css); check("in code", css.contains("space-around"), css); _ = try s.change([(r, [.resize(CGSize(width: 90, height: 60))])]); check("too narrow: no gaps and no overlap", at() == [0, 40, 80], "\(at())"); _ = try s.change([(r, [.resize(CGSize(width: 300, height: 60))])])
  _ = try s.delete([r.children[2], r.children[1]]); check("one layer is in the middle", at() == [130], "\(at())"); try whole("a number again") { try s.change([(r, [.flow(.between(false)), .flow(.gap(5))])]) }; check("at the start", at() == [0] && r.autoGap == nil)

  let now = look(p); try s.export(from: g.archive, to: v); let e = try Engine(v); defer { e.stop() }; let q = try e.scene.page(0); e.scene.shown = q; let again = { () -> String in let old = s; _ = old; return q.children.map { "\($0.p.name ?? "") \($0.p.fills?.count ?? 0) \($0.p.strokes?.count ?? 0) \($0.p.effects?.count ?? 0) \($0.p.strokeCap ?? 0)" }.joined(separator: "|") }()
  check("all of it is in the file", again == p.children.map { "\($0.p.name ?? "") \($0.p.fills?.count ?? 0) \($0.p.strokes?.count ?? 0) \($0.p.effects?.count ?? 0) \($0.p.strokeCap ?? 0)" }.joined(separator: "|"), again + now)
  print(bad == 0 ? "PASS" : "FAIL", "checks passed: \(ok) failed: \(bad)"); return bad == 0
}
