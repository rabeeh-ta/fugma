import Foundation
import CoreGraphics
import FigCodec
import simd

/// figtool folder brushdrawtest : the Brush tool. What shows while a line is drawn is what lands in the file, with every brush of our own; one step to undo; what the tool remembers; written and opened again.
func brushDrawTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("brush.fig"), v = dir.appendingPathComponent("brush-out.fig"); defer { for x in [u, v] { try? fm.removeItem(at: x) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, page = try s.page(0); defer { g.stop() }; s.shown = page; let black: [CGFloat] = [0, 0, 0, 1]
  /// A line drawn by hand: a wave, a little uneven.
  func hand(_ y: CGFloat, _ x: CGFloat = 0) -> [CGPoint] { (0...160).map { i in let t = CGFloat(i) / 160; return CGPoint(x: x + t * 420, y: y + sin(t * 7) * 38 + sin(t * 61) * 0.7) } }
  func draw(_ l: PenLook, _ p: [CGPoint], in home: Node, seed: UInt64) throws -> (Node, Network, Step) { let net = Network(hand: [(p, false)], zoom: 1); var q = Shape(), n: Node!; q.net = net; q.net.transform(home.toPage.inverted()); let st = try s.recorded { n = try s.draw(Settled(q), in: home, look: l, ink: black, seed: seed) }; return (n, net, st) }
  func pick(_ name: String) -> BrushChoice { s.brushChoices().first { $0.name == name }! }

  // The start
  let first = PenLook.brush; check("the tool starts with a brush", first.brush != nil && s.brush(for: first)?.own != nil); check("a brush is a choice", !s.brushChoices().isEmpty && s.brushChoices().allSatisfy { $0.scatters == ($0.marks != nil) })
  var plain = PenLook(4); plain.color = [1, 0, 0, 1]; plain.dash = [3, 3]; var mine = first; mine.take(pick("Sand")); let both = plain.painted(as: mine); check("color and weight of one, the brush of the other", both.weight == 4 && both.color == [1, 0, 0, 1] && both.brush == "Sand" && both.dash.isEmpty && both.marks?.count == 5)
  var gone = mine; gone.take(nil); check("without a brush again", gone.brush == nil && gone.marks == nil); gone.brush = "Brush from elsewhere"; check("a brush this file doesn't have", s.brush(for: gone) == nil)

  // Every brush, as it shows and as it lands
  var worst: (CGFloat, String) = (0, ""), slowest: (Double, String) = (0, "")
  for (i, name) in Scene.ownBrushes.enumerated() { try autoreleasepool { var l = PenLook(12); l.take(pick(name)); let seed = UInt64(1000 + i * 77), (n, net, st) = try draw(l, hand(0), in: page, seed: seed), t0 = Date(); _ = net.stroke(CGSize(width: 1, height: 1), s.sketch(l, seed: seed)); let ms = Date().timeIntervalSince(t0) * 1000; if ms > slowest.0 { slowest = (ms, name) }
    let d = s.apartForTests(n, net, l, seed: seed); if d > worst.0 { worst = (d, name) }; check("\(name): lands as it showed", d < 0.03, "\(d)"); let r = s.rough(n); check("\(name): with its brush", r?.hasBrush == true && r?.seed == seed && s.allBrushes().contains { $0.name == name }); check("\(name): on the middle of the line", n.p.strokeAlign == 0)
    let back = s.revert(st, g.archive); check("\(name): one step takes the line and the brush away", page.children.isEmpty && s.allBrushes().isEmpty); let again = s.revert(back, g.archive); check("\(name): and brings both back", page.children.count == 1 && s.rough(page.children[0])?.seed == seed); _ = s.revert(again, g.archive) } }
  print("  furthest apart: \(String(format: "%.4f", worst.0)) (\(worst.1)); slowest to show: \(String(format: "%.1f", slowest.0)) ms (\(slowest.1))")

  // Made ready beside the main thread it is the same line, to the last byte
  func ready(_ l: PenLook, _ p: [CGPoint], seed: UInt64) throws -> (Node, Double, Double, Step) { let net = Network(hand: [(p, false)], zoom: 1), k = s.sketch(l, seed: seed), t0 = Date(), d = DrawnLine(net, look: l, sketch: k), t1 = Date(); var n: Node!; let st = try s.recorded { n = try s.draw(d, in: page, ink: black, seed: seed) }; return (n, t1.timeIntervalSince(t0) * 1000, Date().timeIntervalSince(t1) * 1000, st) }
  var looks: [(String, PenLook)] = Scene.ownBrushes.map { n in var l = PenLook(12); l.take(pick(n)); return (n, l) }
  do { var l = PenLook(5); looks.append(("plain", l)); l.cap = 1; l.join = 2; looks.append(("round", l)); l.dash = [9, 5]; looks.append(("dashed", l)); l.dash = []; l.stops = [[0, 0.1, 0.1], [0.4, 0.7, 0.3], [1, 0, 0]]; looks.append(("with widths", l)); l.stops = []; l.drawn = [1.4, 0.3, 1]; looks.append(("by hand", l)); l.drawn = nil; l.cap = 4; looks.append(("with arrows", l)); l.cap = 0; l.join = 0; l.miter = 9; looks.append(("with sharp corners", l))
    l = PenLook(18); l.take(pick("Comet")); l.backward = true; l.color = [0, 0.5, 1, 1]; l.opacity = 0.4; looks.append(("backward", l)); l.take(pick("Sand")); l.marks = [1, 0.2, 30, 10, 0.5]; looks.append(("with marks of its own", l)) }
  for (name, l) in looks { let (a, _, s1) = try draw(l, hand(0), in: page, seed: 77), (b, _, _, s2) = try ready(l, hand(0), seed: 77); let d = try s.differForTests(a, b); check("\(name): the same when it was made ready before", d.isEmpty, "\(d)"); _ = s.revert(s2, g.archive); _ = s.revert(s1, g.archive) }
  do { let long = (0...1500).map { i -> CGPoint in let t = CGFloat(i) / 1500; return CGPoint(x: t * 640, y: sin(t * 7) * 180) }; for name in ["Spray", "Bristle", "Chalk", "Charcoal", "Splash"] { var l = PenLook(10); l.take(pick(name)); let (_, away, here, st) = try ready(l, long, seed: 3); print("  \(name), long: made ready in \(String(format: "%.1f", away)) ms, put in the file in \(String(format: "%.1f", here)) ms"); _ = s.revert(st, g.archive) } }

  // A gradient and a way of mixing, chosen before the line is drawn
  do { var l = PenLook(24); l.take(pick("Marker")); var f = try s.looseFill(of: l, ink: black); check("the paint of a plain look", f.paint.type == 0 && f.paint.color.prefix(3) == [0, 0, 0] && f.paint.blend <= 1); for c in [.kind(0, 1), .stops(0, [([1, 0, 0, 1], 0), ([0, 0, 1, 1], 1)]), .transform(0, CGAffineTransform(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0)), .blend(0, 4), .opacity(0, 0.8)] as [PaintChange] { f = try s.change(f, c) }
    l.take(f.paint, ink: black); check("a gradient in the look", l.shade != nil && l.color == nil && l.blend == 4 && abs(l.opacity - 0.8) < 1e-5); let kept = try JSONDecoder().decode(PenLook.self, from: JSONEncoder().encode(l)); check("kept in the settings", kept == l); let again = try s.looseFill(of: l, ink: black); check("and back", again.paint.isGradient && again.paint.blend == 4 && again.paint.stops.count == 2 && again == f)
    check("settings from before", (try? JSONDecoder().decode(PenLook.self, from: Data(#"{"weight":3,"opacity":1,"cap":1,"join":2,"miter":4,"dash":[],"backward":false,"stops":[]}"#.utf8)))?.weight == 3)
    let (n, net, st) = try draw(l, hand(0), in: page, seed: 8), p = n.p.strokes?.first; check("the line has it", p?.isGradient == true && p?.blend == 4 && abs((p?.opacity ?? 0) - 0.8) < 1e-5 && p?.stops.count == 2); let next = s.penLook(n, start: black); check("and the next line too", next.shade?.kind == 1 && next.blend == 4 && next.color == nil, "\(next)"); let (b, _, _, s2) = try ready(l, hand(0), seed: 8); check("also when it was made ready before", try s.differForTests(n, b).isEmpty, "\((try? s.differForTests(n, b)) ?? [])"); _ = s.revert(s2, g.archive)
    // What shows while it is drawn, against the layer: the same colors at the same places, for every kind and as a new gradient lies.
    _ = try s.change([(n, [.paint(.strokes, .blend(0, 1))])]); for kind in 0...4 { var f = f; if kind > 0 { f = try s.looseFill(of: PenLook(24), ink: black); for c in [.kind(0, kind), .stops(0, [([1, 0, 0, 1], 0), ([0, 0, 1, 1], 1)])] as [PaintChange] { f = try s.change(f, c) }; _ = try s.change([(n, [.paint(.strokes, .kind(0, kind)), .paint(.strokes, .stops(0, f.paint.stops)), .paint(.strokes, .transform(0, f.paint.transform)), .paint(.strokes, .opacity(0, 1))])]) }
    let area = n.pageFrame.insetBy(dx: -20, dy: -20).integral, one = CGSize(width: 1, height: 1); var back = CGAffineTransform(translationX: -n.p.transform!.tx, y: -n.p.transform!.ty); let ink = net.stroke(one, s.sketch(l, seed: 8))!.copy(using: &back)!
    let wet = Painter(s, g.archive).ink(ink, f.paint, size: n.p.size!, CGAffineTransform(translationX: n.p.transform!.tx - area.minX, y: n.p.transform!.ty - area.minY), pixels: area.size)!, done = DispatchSemaphore(value: 0); nonisolated(unsafe) var out: CGImage?; g.tile(page, area, scale: 1, live: { true }) { t in if case .final(let i) = t { out = i; done.signal() } }; _ = done.wait(timeout: .now() + 20)
    func bytes(_ i: CGImage, over: Bool) -> [UInt8] { var d = [UInt8](repeating: 0, count: Int(area.width * area.height) * 4); d.withUnsafeMutableBytes { q in let c = CGContext(data: q.baseAddress, width: Int(area.width), height: Int(area.height), bitsPerComponent: 8, bytesPerRow: Int(area.width) * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; if over { c.setFillColor(red: 0.93, green: 0.93, blue: 0.93, alpha: 1); c.fill(CGRect(origin: .zero, size: area.size)) }; c.draw(i, in: CGRect(origin: .zero, size: area.size)) }; return d }
    let x = bytes(wet, over: true), y = bytes(out!, over: true), off = stride(from: 0, to: x.count, by: 4).filter { i in (0..<3).contains { abs(Int(x[i + $0]) - Int(y[i + $0])) > 24 } }.count, inked = stride(from: 0, to: y.count, by: 4).filter { y[$0] != y[$0 + 1] }.count; check("shows as it lands, in color too, kind \(kind)", off * 100 < inked && inked > 2000, "\(off) of \(inked) pixels differ") }; _ = s.revert(st, g.archive) }

  // Chance starts from the number that was shown
  do { var l = PenLook(12); l.take(pick("Confetti")); let (n, net, st) = try draw(l, hand(0), in: page, seed: 5); check("another number is another line", s.apartForTests(n, net, l, seed: 6) > 0.2, "\(s.apartForTests(n, net, l, seed: 6))"); _ = s.revert(st, g.archive) }

  // A line that comes back to its start closes, on the way and in the file
  for name in ["Ink", "Rope", "Comet", "Dots", "Stars"] { var l = PenLook(14); l.take(pick(name)); let loop = (0...120).map { i -> CGPoint in let a = CGFloat(i) / 120 * 2 * .pi; return CGPoint(x: 300 + cos(a) * 140, y: 200 + sin(a) * 90 + (i == 120 ? 5 : 0)) }, (n, net, st) = try draw(l, loop, in: page, seed: 31), d = s.apartForTests(n, net, l, seed: 31)
    check("\(name): a loop is closed", try net.ends.isEmpty && s.points(of: n).net.ends.isEmpty); check("\(name): a loop lands as it showed", d < 0.03, "\(d)"); _ = s.revert(st, g.archive) }
  do { let near = Network(hand: [(hand(0), false)], zoom: 1), three = [CGPoint(x: 0, y: 0), CGPoint(x: 90, y: 0), CGPoint(x: 50, y: 80), CGPoint(x: 2, y: 3)]; check("a wave stays open", near.ends.count == 2)
    let ruled = Network(hand: Swift.zip(three, three.dropFirst()).map { ([$0, $1], true) }, zoom: 1); check("three straight parts close too", ruled.ends.isEmpty && ruled.pieces.count == 3, "\(ruled.pieces.count)"); check("not when it ends further off", !Network(hand: Swift.zip(three, three.dropFirst()).map { ([$0, $1], true) }, zoom: 4).ends.isEmpty) }

  // A brush of which the file has only the points
  do { var l = PenLook(12); l.take(pick("Leaf")); let (n, net, _) = try draw(l, hand(0), in: page, seed: 5), id = s.allBrushes()[0].id; try s.bareBrushForTests(id); let d = s.apartForTests(n, net, l, seed: 5); check("drawn from its points", d < 0.02, "\(d)"); _ = try s.delete([n]) }

  // The other looks of a pencil
  for (name, f) in [("plain", { l in l.cap = 1; l.join = 2 }), ("dashed", { l in l.dash = [14, 9] }), ("by hand", { l in l.drawn = [1.5, 0.3, 1] }), ("with widths", { l in l.stops = [[0, 0.1, 0.1], [0.4, 0.6, 0.6], [1, 0.1, 0.1]] })] as [(String, (inout PenLook) -> Void)] {
    var l = PenLook(9); f(&l); let (n, net, st) = try draw(l, hand(0), in: page, seed: 44), d = s.apartForTests(n, net, l, seed: 44); check("a pencil line \(name) lands as it showed", d < 0.03, "\(d)"); _ = s.revert(st, g.archive) }

  // In a turned frame, with settings of its own, backward, and in the file
  do { var f: Node!; _ = try s.recorded { f = try s.create("FRAME", name: "Home", in: page, frame: CGRect(x: 0, y: 0, width: 700, height: 500)); try s.edit(f, .transform(CGAffineTransform(rotationAngle: 0.4))) }; var a = PenLook(20), b = PenLook(16); a.take(pick("Comet")); a.backward = true; a.color = [0, 0.4, 1, 1]; a.opacity = 0.5; b.take(pick("Stars")); b.marks = [2, 0.3, 40, -20, 0.6]
    let (n, x, _) = try draw(a, hand(200, 40), in: f, seed: 9), (m, y, _) = try draw(b, hand(330, 40), in: f, seed: 10); check("in a turned frame", n.parent === f && s.apartForTests(n, x, a, seed: 9) < 0.03 && s.apartForTests(m, y, b, seed: 10) < 0.05, "\(s.apartForTests(n, x, a, seed: 9)) \(s.apartForTests(m, y, b, seed: 10))")
    func same(_ p: PenLook, _ q: PenLook) -> Bool { p.brush == q.brush && p.weight == q.weight && p.backward == q.backward && abs(p.opacity - q.opacity) < 1e-4 && p.color?.count == q.color?.count && Swift.zip(p.color ?? [], q.color ?? []).allSatisfy { abs($0 - $1) < 1e-4 } && (p.marks == nil) == (q.marks == nil) && Swift.zip(p.marks ?? [], q.marks ?? []).allSatisfy { abs($0 - $1) < 1e-4 } }
    check("the next line gets the same", same(s.penLook(n), a) && same(s.penLook(m, start: black), b), "\(s.penLook(n)) \(s.penLook(m, start: black))")
    try s.export(from: g.archive, to: v); let e = try Engine(v), p2 = try e.scene.page(0); defer { e.stop() }; e.scene.shown = p2; let l = p2.children[0].children; check("opened again", l.count == 2 && same(e.scene.penLook(l[0]), a) && same(e.scene.penLook(l[1], start: black), b)); let d = try l.map { try e.scene.drawingForTests($0)?.2 ?? 1 }; check("and drawn the same", d.allSatisfy { $0 < 0.01 }, "\(d)"); check("their brushes are in the file", Set(e.scene.allBrushes().map(\.name)).isSuperset(of: ["Comet", "Stars"])) }
  print(ok, "passed,", bad, "failed"); return bad == 0
}
