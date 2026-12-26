import Foundation
import CoreGraphics
import FigCodec
import ImageIO

/// figtool folder thintest : layers that are 0 wide or 0 high. They are drawn, saved and read again, and they can grow back.
func thinTest(_ dir: URL) throws -> Bool {
  let b = try LayoutBench(dir, "thin"), s = b.s, p = b.p, g = b.g; func check(_ w: String, _ q: Bool, _ more: @autoclosure () -> String = "") { b.check(w, q, more()) }
  func z(_ n: Node) -> CGSize { n.p.size ?? .zero }; func dress(_ n: Node) throws { _ = try s.change([(n, [.paint(.fills, .kind(0, 1)), .paint(.strokes, .add), .strokeWeight(4), .radius(10), .effect(.add(1)), .effect(.add(2))])]) }
  /// Every number in a layer and in what it holds.
  func sound(_ n: Node) -> Bool { let t = n.p.transform ?? .identity, v = [t.a, t.b, t.c, t.d, t.tx, t.ty, z(n).width, z(n).height]; return v.allSatisfy(\.isFinite) && z(n).width >= 0 && z(n).height >= 0 && n.children.allSatisfy(sound) }
  func draw() { for k in [0.1, 1, 3.7] { _ = g.painter.render(p, CGRect(x: -60, y: -60, width: 900, height: 700), scale: k) } }
  func all(_ n: Node) -> [Node] { [n] + n.children.flatMap(all) }
  /// To 0 across, down and both ways, each one drawn, written and taken back; then grown again from there.
  func thin(_ w: String, _ n: Node, floor: CGFloat = 0, same: Bool = true) throws {
    let was = z(n), full = b.look(n), line = n.p.type == "LINE", spot = n.pageFrame.insetBy(dx: -12, dy: -12), before = g.painter.render(p, spot, scale: 1)
    for (way, to) in [("0 wide", CGSize(width: 0, height: was.height)), ("0 high", CGSize(width: was.width, height: 0)), ("nothing", CGSize.zero)] where !line || way == "0 wide" {
      try b.whole("\(w), \(way)") { try s.change([(n, [.resize(to)])]) }
      check("\(w), \(way): the size", abs(z(n).width - max(to.width, floor)) < 1e-6 && abs(z(n).height - (line ? 0 : max(to.height, floor))) < 1e-6, "\(z(n))"); check("\(w), \(way): every number is one", sound(n)); draw()
      try b.again { e, q in let o = all(q).first { $0.index == n.index }!; check("\(w), \(way): in the file", abs(z(o).width - z(n).width) + abs(z(o).height - z(n).height) < 1e-6 && sound(o), "\(z(o))"); _ = e }
      _ = try s.change([(n, [.resize(was)])]); check("\(w), \(way): grows again", z(n) == was && sound(n), "\(z(n))")
      if same { let now = b.look(n); check("\(w), \(way): as it was", now == full, "\n" + b.diff(now, full)); check("\(w), \(way): looks as it did", (farApart(before, g.painter.render(p, spot, scale: 1))?.0 ?? 1) < 0.002) } } }

  let box = try b.box("Box", 80, 40, x: 0, y: 0); try dress(box); try thin("a rectangle", box)
  let round = try b.box("Round", 60, 60, x: 100, y: 0, "ELLIPSE"); try dress(round); try thin("an ellipse", round); let star = try b.box("Star", 60, 60, x: 200, y: 0, "STAR"); try dress(star); try thin("a star", star)
  let line = try b.box("Line", 60, 0, x: 300, y: 0, "LINE"); _ = try s.change([(line, [.strokeWeight(3)])]); try thin("a line", line)
  let bare = try b.box("Bare", 100, 60, x: 0, y: 100, "FRAME"); try dress(bare); try thin("an empty frame", bare)
  // Layers held at the start, the middle, the end and both sides. What is held at both sides can't be narrower than nothing, so it doesn't come back as it was.
  func holder(_ name: String, _ x: CGFloat, _ how: [Int]) throws -> Node { let f = try b.box(name, 100, 60, x: x, y: 200, "FRAME"); var l: [Node] = []; for (i, h) in how.enumerated() { let c = try b.box("H\(h)", 20, 10, x: x + 10 + CGFloat(i) * 25, y: 220); l.append(c) }; _ = try s.move(l, into: f, at: 0)
    for (c, h) in Swift.zip(f.children.sorted { $0.p.transform!.tx < $1.p.transform!.tx }, how) { try b.set(c, .hold(across: h, down: h)) }; return f }
  let held = try holder("Held", 0, [0, 1, 2]); try thin("a frame with held layers", held); try thin("a frame with a stretched layer", try holder("Wide", 150, [3]), same: false)
  let scales = try holder("Scales", 300, [4, 4]); try thin("a frame whose layers scale", scales, floor: 0.01)
  // Groups and combined shapes keep what is in them.
  let two = [try b.box("G1", 30, 30, x: 0, y: 320), try b.box("G2", 30, 30, x: 40, y: 330)], group = try s.group(two, frame: false).1; try thin("a group", group, floor: 0.01)
  let pair = [try b.box("U1", 30, 30, x: 150, y: 320), try b.box("U2", 30, 30, x: 170, y: 330)], union = try s.combine(pair, .union).1; try thin("a combined shape", union, floor: 0.01)
  // In auto layout: the gap stays, and the neighbor moves up.
  let row = try b.frame("Row", 200, 60, x: 0, y: 420, way: 1, gap: 10, pad: 10, [try b.box("A", 40, 20), try b.box("B", 40, 20)]), a = row.children.first { $0.p.name == "A" }!, c = row.children.first { $0.p.name == "B" }!, stood = c.p.transform!.tx
  let first = min(a.p.transform!.tx, stood), mover = a.p.transform!.tx == first ? c : a, thinned = mover === c ? a : c, at = mover.p.transform!.tx; let st = try s.change([(thinned, [.resize(CGSize(width: 0, height: 20))])]); check("the neighbor moves up", abs(at - mover.p.transform!.tx - 40) < 0.01 && b.tidy(row), "\(at) \(mover.p.transform!.tx)"); draw(); _ = s.revert(st, g.archive)
  // A component, and an instance that is 0 wide by itself. A component that is 0 high, with instances that follow it.
  let part = try b.box("Part", 100, 60, x: 300, y: 420, "FRAME"); _ = try s.move([try b.box("In it", 40, 20, x: 310, y: 430)], into: part, at: 0); let main = try s.makeComponent([part]).1, copy = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 500, y: 450)).1; try thin("an instance", copy)
  let sign = try holder("Sign", 600, [4]), mark = try s.makeComponent([sign]).1, shown = try s.placeCopy(of: mark.index, in: p, at: CGPoint(x: 700, y: 450)).1; try thin("an instance whose layers scale", shown, floor: 0.01)
  try b.whole("a component, 0 high") { try s.change([(main, [.resize(CGSize(width: 100, height: 0))])]) }; let q = p.children.first { $0.index == copy.index }!; check("its instance follows", z(q) == CGSize(width: 100, height: 0) && sound(q), "\(z(q))"); draw(); try b.saved("a component, 0 high")
  // The proportions of a layer are kept in the file, so they are there when it grows again.
  let kept = try b.box("Kept", 80, 40, x: 0, y: 520); _ = try s.change([(kept, [.look(.locked(true))])]); _ = try s.change([(kept, [.resize(CGSize(width: 0, height: 40))])]); check("in proportion", z(kept) == .zero, "\(z(kept))"); _ = try s.change([(kept, [.resize(CGSize(width: 80, height: 0))])]); check("and back", z(kept) == CGSize(width: 80, height: 40), "\(z(kept))")
  try spills(b)
  return b.end("thintest") }

/// A gradient or grain in something without any area stays there: nothing around it changes.
private func spills(_ b: LayoutBench) throws {
  let s = b.s, p = b.p, g = b.g, area = CGRect(x: 880, y: 0, width: 160, height: 160)
  func ink() -> [UInt8] { var d = [UInt8](repeating: 0, count: 160 * 160 * 4); if let i = g.painter.render(p, area, scale: 1) { d.withUnsafeMutableBytes { q in CGContext(data: q.baseAddress, width: 160, height: 160, bitsPerComponent: 8, bytesPerRow: 640, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: 160, height: 160)) } }; return d }
  let empty = ink()
  func strays() -> Int { let now = ink(); var n = 0; for y in 0..<160 { for x in 0..<160 where abs(x - 80) > 24 { let i = (y * 160 + x) * 4; for k in 0..<3 where abs(Int(now[i + k]) - Int(empty[i + k])) > 6 { n += 1; break } } }; return n }
  let way = CGMutablePath(); way.move(to: CGPoint(x: 960, y: 40)); way.addLine(to: CGPoint(x: 960, y: 120)); way.closeSubpath(); var shape = Shape(); shape.net = Network(way); let post = try s.create(Settled(shape), in: p), slim = try b.box("Slim", 40, 80, x: 960, y: 40); _ = try s.change([(slim, [.resize(CGSize(width: 0, height: 80))])])
  // The same when a frame that holds them is exported: the PDF looks like the picture.
  do { let st = try s.recorded { let f = try s.create("FRAME", name: "Out", in: p, frame: CGRect(x: 1100, y: 0, width: 160, height: 160)); let l = try s.duplicate([post, slim], by: CGPoint(x: 220, y: 0)).1; _ = try s.move(l, into: f, at: 0); _ = try s.change(l.map { ($0, [.paint(.fills, .add), .paint(.fills, .kind(0, 1))]) }) }, f = p.children.first { $0.p.name == "Out" }!, q = Painter(s, g.archive)
    let png = try q.export(f, ExportSpec(.png)), pdf = try q.export(f, ExportSpec(.pdf)), svg = try q.export(f, ExportSpec(.svg)), c = CGContext(data: nil, width: 160, height: 160, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!; c.drawPDFPage(CGPDFDocument(CGDataProvider(data: pdf.data as CFData)!)!.page(at: 1)!)
    let was = CGImageSourceCreateWithData(png.data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }, d = farApart(was, c.makeImage()); b.check("in a PDF", (d?.0 ?? 1) < 0.02, "\(d.map { "\($0)" } ?? "another size")"); b.check("in an SVG", !svg.data.isEmpty); _ = s.revert(st, g.archive) }
  for n in [post, slim] { let type = n.p.type ?? ""
    for (k, w) in ["a plain color", "linear", "radial", "angular", "diamond"].enumerated() { let st = try s.change([(n, [.paint(.fills, .add), .paint(.fills, .kind(0, k))])]), out = strays(); b.check("\(w) in \(type) 0 wide", out == 0, "\(out) pixels around it"); _ = s.revert(st, g.archive) }
    for t in EffectChange.order { let st = try s.change([(n, [.paint(.fills, .add), .effect(.add(t))])]), out = strays(); b.check("\(EffectChange.names[t] ?? "") on \(type) 0 wide", out == 0, "\(out) pixels around it"); _ = s.revert(st, g.archive) } }
}
