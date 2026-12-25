import Foundation
import CoreGraphics
import ImageIO
import FigCodec

/// One small design with every effect and special line in several strengths, each with a label. Everything in it is made here.
struct EffectSheet {
  let engine: Engine, page: Node; private(set) var cells: [(name: String, node: Node, box: CGRect)] = []
  private var s: Scene { engine.scene }
  init(_ u: URL) throws { try Blank.write(to: u); engine = try Engine(u); page = try engine.scene.page(0); engine.scene.shown = page; try build() }
  private func text(_ t: String, _ up: Node, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ c: [CGFloat] = [0.1, 0.1, 0.12]) throws -> Node { var m = TextModel(); m.base.size = size; m.autoSize = 1; m.replace(0..<0, with: t, style: 0); let n = try s.createText(m, in: up, at: CGPoint(x: x, y: y)); _ = try s.change([(n, [.fill(c)])]); return n }
  static func wave(_ w: CGFloat, _ h: CGFloat) -> CGPath { let p = CGMutablePath(); p.move(to: CGPoint(x: 0, y: h / 2)); p.addCurve(to: CGPoint(x: w / 2, y: h / 2), control1: CGPoint(x: w * 0.15, y: -h * 0.4), control2: CGPoint(x: w * 0.35, y: -h * 0.4)); p.addCurve(to: CGPoint(x: w, y: h / 2), control1: CGPoint(x: w * 0.65, y: h * 1.4), control2: CGPoint(x: w * 0.85, y: h * 1.4)); return p }
  private mutating func build() throws {
    let blue: [CGFloat] = [0.16, 0.4, 0.9], ink: [CGFloat] = [0.1, 0.1, 0.12, 1]; var made: [(String, Node, CGRect)] = []; let wide: CGFloat = 220, high: CGFloat = 210
    func set(_ v: EffectSetting) -> Edit { .effect(.set(0, v)) }
    func grid(_ f: Node) throws { for i in 0..<8 { let a = try s.create("ROUNDED_RECTANGLE", name: "Stripe", in: f, frame: CGRect(x: 10 + CGFloat(i) * 24, y: 10, width: 12, height: 130)); _ = try s.change([(a, [.fill([[0.9, 0.25, 0.3], [0.1, 0.55, 0.45], [0.2, 0.3, 0.85], [0.1, 0.1, 0.12]][i % 4])])]) }
      let l = try text("Behind", f, 40, 62, 36, [1, 1, 1]); _ = l }
    func cell(_ col: Int, _ row: Int, _ name: String, _ f: (Node) throws -> Node) throws {
      let box = CGRect(x: CGFloat(col) * wide, y: CGFloat(row) * high, width: 200, height: 150), n = try s.create("FRAME", name: name, in: page, frame: box); _ = try s.change([(n, [.fill([1, 1, 1])])]); let k = try f(n); _ = try text(name, page, box.minX, box.maxY + 8, 10); made.append((name, k, box)) }
    func shape(_ f: Node, _ r: CGRect = CGRect(x: 40, y: 25, width: 120, height: 100), _ round: CGFloat = 20, _ c: [CGFloat]? = nil, _ e: [Edit]) throws -> Node { let n = try s.create("ROUNDED_RECTANGLE", name: "Shape", in: f, frame: r); _ = try s.change([(n, [.fill(c ?? blue), .radius(round)] + e)]); return n }
    func plain(_ f: Node, _ e: [Edit]) throws -> Node { try shape(f, CGRect(x: 40, y: 25, width: 120, height: 100), 20, nil, e) }
    func line(_ f: Node, _ w: CGFloat, _ e: [RoughChange], cap: Int = 1) throws -> Node { let n = try s.createVector(Self.wave(160, 90), evenOdd: false, fill: nil, stroke: ink, weight: w, cap: cap, join: 2, name: "Line", in: f, at: CGPoint(x: 20, y: 30)); _ = try s.change([(n, e.map { .shape(.rough($0)) })]); return n }
    _ = try s.recorded {
      for (i, v) in [(1, 0.5, 1.0), (1, 2.0, 0.5), (2, 1.0, 1.0), (0, 1.0, 1.0), (0, 3.0, 0.7)].enumerated() { let name = ["One colour", "Two colours", "Many colours"][v.0 == 0 ? 2 : v.0 - 1]
        try cell(i, 0, "Noise, \(name.lowercased()), size \(v.1), density \(Int(v.2 * 100))") { try plain($0, [.effect(.add(7)), set(.noise(v.0)), set(.grain(x: v.1, y: v.1)), set(.density(v.2))]) } }
      for (i, v) in [(1.0, 4.0, false), (1.0, 16.0, false), (4.0, 10.0, false), (2.0, 12.0, true)].enumerated() { try cell(i, 1, "Texture, size \(v.0), radius \(v.1)\(v.2 ? ", clipped" : "")") { try plain($0, [.effect(.add(6)), set(.grain(x: v.0, y: v.0)), .effect(.radius(0, v.1)), set(.clip(v.2))]) } }
      for (i, v) in [(0.0, 20.0, "down"), (0.0, 60.0, "down"), (10.0, 0.0, "right")].enumerated() { try cell(i, 2, "Gradual layer blur \(Int(v.0)) to \(Int(v.1)), \(v.2)") { try plain($0, [.effect(.add(2)), .effect(.radius(0, v.1)), set(.progressive(true)), set(.start(v.0))] + (v.2 == "right" ? [set(.line(CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5)))] : [])) } }
      try cell(4, 2, "Even layer blur 60") { try plain($0, [.effect(.add(2)), .effect(.radius(0, 60))]) }
      try cell(3, 2, "Gradual background blur 0 to 30") { try grid($0); return try shape($0, CGRect(x: 20, y: 15, width: 160, height: 120), 12, [1, 1, 1], [.paint(.fills, .opacity(0, 0.15)), .effect(.add(3)), .effect(.radius(0, 30)), set(.progressive(true))]) }
      for (i, v) in [(1.0, 0.65, 0.2, 8.0, -45.0, 0.8), (20.0, 0.8, 0.0, 0.0, -45.0, 0.5), (20.0, 0.8, 1.0, 0.0, -45.0, 0.5), (40.0, 1.0, 0.5, 4.0, 45.0, 1.0), (30.0, 0.5, 0.3, 12.0, 0.0, 0.3)].enumerated() {
        try cell(i, 3, "Glass depth \(Int(v.0)) refr \(Int(v.1 * 100)) disp \(Int(v.2 * 100)) frost \(Int(v.3))") { try grid($0); return try shape($0, CGRect(x: 20, y: 15, width: 160, height: 120), 40, [1, 1, 1], [.paint(.fills, .opacity(0, 0.1)), .effect(.add(8)), set(.depth(v.0)), set(.bend(v.1)), set(.parting(v.2)), .effect(.radius(0, v.3)), set(.angle(v.4)), set(.light(v.5))]) } }
      for (i, v) in [(1.5, 0.2, 1.0, 4.0), (0.26, 0.11, 0.0, 6.0), (4.0, 1.0, 1.0, 4.0), (3.0, 1.0, 0.0, 3.0)].enumerated() { try cell(i, 4, "Hand-drawn freq \(v.0) wiggle \(Int(v.1 * 100)) smooth \(Int(v.2 * 100))") { try line($0, v.3, [.drawn((frequency: CGFloat(v.0), wiggle: CGFloat(v.1), smoothen: CGFloat(v.2)))]) } }
      for (i, v) in Rough.shapes.dropFirst().enumerated() { try cell(i, 5, "Width: \(v.name.lowercased())") { try line($0, 16, [.widths(v.stops)], cap: 0) } }
      for i in Scene.ownBrushes.indices { try cell(i, 6, "Brush: \(Scene.ownBrushes[i].lowercased())") { let n = try line($0, 14, []); _ = try s.paint([n], brush: nil, own: i); return n } }
      for (i, v) in [(0.0, 0.5), (0.25, 0.75), (0.6, 1.0)].enumerated() { try cell(i, 7, "Trim \(Int(v.0 * 100)) to \(Int(v.1 * 100))") { try line($0, 8, [.trim(v.0, v.1)]) } }
      try cell(3, 7, "Hand-drawn box") { let n = try plain($0, [.paint(.strokes, .add), .strokeWeight(5), .look(.side(0))]); _ = try s.change([(n, [.shape(.rough(.drawn((frequency: 2, wiggle: 0.5, smoothen: 1)))), .fill([0.85, 0.9, 1])])]); return n }
      for (i, v) in [(true, 6, 0), (true, 3, 0), (false, 4, 0), (false, 3, 1)].enumerated() { try cell(i, 8, v.0 ? "Repeat around, \(v.1)" : v.2 == 0 ? "Repeat across, \(v.1)" : "Repeat down, \(v.1)") { let n = try shape($0, CGRect(x: v.0 ? 88 : 15, y: v.0 ? 20 : 15, width: 24, height: 34), 8, nil, []); var c = Copies(); c.radial = v.0; c.count = v.1; c.axis = v.2; return try s.repeated([n], c, far: v.0 ? 72 : 42).1 } } }
    cells = made.map { ($0.0, $0.1, $0.2) } }
}
func savePicture(_ im: CGImage, _ u: URL) { guard let d = CGImageDestinationCreateWithURL(u as CFURL, "public.png" as CFString, 1, nil) else { return }; CGImageDestinationAddImage(d, im, nil); CGImageDestinationFinalize(d) }
/// figtool out.fig effectsheet [picture.png]
func effectSheet(_ u: URL, _ picture: URL?) throws {
  let fm = FileManager.default, t = u.deletingLastPathComponent().appendingPathComponent("sheet-\(getpid()).fig"); defer { try? fm.removeItem(at: t) }; try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); let x = try EffectSheet(t); defer { x.engine.stop() }
  try x.engine.scene.export(from: x.engine.archive, to: u); print(x.cells.count, "cells written"); if let picture, let im = x.engine.painter.render(x.page, CGRect(x: -20, y: -20, width: 1140, height: 1900), scale: 1.5) { savePicture(im, picture) } }

/// figtool folder effectstest [design.fig] : draws, changes, takes back, saves and opens every effect and special line on layers made here. With a design: times it and compares its hand-drawn lines.
func effectsTest(_ dir: URL, _ design: URL?) throws {
  var ok = 0, bad = 0; func check(_ w: String, _ b: Bool) { if b { ok += 1 } else { bad += 1; print("FAIL", w) } }
  func now() -> Double { CFAbsoluteTimeGetCurrent() }; func ms(_ t: Double) -> Double { ((now() - t) * 10000).rounded() / 10 }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("fx.fig"), v = dir.appendingPathComponent("fx-out.fig"); defer { for f in [u, v] { try? fm.removeItem(at: f) } }
  let x = try EffectSheet(u), g = x.engine, s = g.scene, all = x.cells
  func pixels(_ im: CGImage?) -> [UInt8] { im?.dataProvider?.data.map { [UInt8]($0 as Data) } ?? [] }
  func shot(_ e: Engine, _ p: Node, _ r: CGRect, _ k: CGFloat) -> CGImage? { e.painter.render(p, r, scale: k) }
  func far(_ a: [UInt8], _ b: [UInt8]) -> (most: Int, share: Double) { guard a.count == b.count, !a.isEmpty else { return (255, 1) }; var m = 0, n = 0; for i in a.indices { let d = abs(Int(a[i]) - Int(b[i])); m = max(m, d); if d > 6 { n += 1 } }; return (m, Double(n) / Double(a.count)) }
  // In pieces it looks as it does whole, at any size.
  for (name, _, r) in all { for k in [0.5, 2, 5] as [CGFloat] {
    let q = CGRect(x: r.minX, y: r.minY, width: 200, height: 144), t = now(); guard let whole = shot(g, x.page, q, k) else { check("\(name) is drawn", false); continue }; let took = ms(t); if took > 400 { print("   slow: \(name) at \(k)x \(took) ms") }
    let w = Int(100 * k), h = Int(72 * k); var worst = (most: 0, share: 0.0)
    for (i, j) in [(0, 0), (1, 0), (0, 1), (1, 1)] { guard let piece = shot(g, x.page, CGRect(x: q.minX + CGFloat(i) * 100, y: q.minY + CGFloat(j) * 72, width: 100, height: 72), k), let cut = whole.cropping(to: CGRect(x: i * w, y: j * h, width: w, height: h)), let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: piece.bytesPerRow, space: piece.colorSpace!, bitmapInfo: piece.bitmapInfo.rawValue) else { continue }
      c.setBlendMode(.copy); c.draw(cut, in: CGRect(x: 0, y: 0, width: w, height: h)); let d = far(pixels(c.makeImage()), pixels(piece)); if d.share > worst.share { worst = d } }
    check("\(name) at \(k)x has no seams (\(worst.most), \(worst.share))", worst.share < 0.002) } }
  // Small turned words: the quick way has to look like the exact one.
  if let n = x.page.children.first(where: { $0.p.type == "TEXT" }), let t = n.p.transform { let at = CGRect(x: t.tx - 30, y: t.ty - 30, width: 200, height: 200)
    for a in [0, 0.4, 1.3] as [CGFloat] { let st = try s.change([(n, [.transform(CGAffineTransform(a: cos(a), b: sin(a), c: -sin(a), d: cos(a), tx: t.tx, ty: t.ty))])]); let quick = pixels(shot(g, x.page, at, 1)); Painter.exact(true); g.painter.trim(); let exact = pixels(shot(g, x.page, at, 1)); Painter.exact(false); g.painter.trim()
      let d = Swift.zip(quick, exact).filter { abs(Int($0) - Int($1)) > 60 }.count; check("words turned by \(a) (\(d))", d < 40); _ = s.revert(st, g.archive) } }
  // As much is painted as on pictures of the same cells in the format's own app.
  func share(_ name: String, _ part: CGRect, _ full: Double) -> Double { guard let c = all.first(where: { $0.name.hasPrefix(name) }), let im = shot(g, x.page, part.offsetBy(dx: c.box.minX, dy: c.box.minY), 3) else { return -1 }
    let p = pixels(im), w = Int(part.width * 3), h = Int(part.height * 3); var t = 0.0; for y in 0..<h { for i in 0..<w { t += Double(p[y * im.bytesPerRow + i * 4]) } }; return (229.5 - t / Double(w * h)) / full }   // blue comes first
  let mid = CGRect(x: 55, y: 38, width: 90, height: 74); for (n, full, want, off) in [("Noise, one colour, size 2", 57.4, 0.155, 0.03), ("Noise, two", 57.4 + 6.4, 0.40, 0.03), ("Noise, many colours, size 3", 57.4, 0.208, 0.05), ("Noise, one colour, size 0.5", 57.4, 0.5, 0.03)] { let v = share(n, mid, full); check("\(n) covers \(v), not \(want)", abs(v - want) < max(off, 0.025)) }
  // Texture: painted share this far outside the left and right sides. White is 255 and the box 229.5 in blue.
  for (n, d, want, off) in [("Texture, size 1.0, radius 16", 4.0, 0.15, 0.05), ("Texture, size 1.0, radius 16", 0, 0.53, 0.07), ("Texture, size 1.0, radius 16", -4, 0.89, 0.05), ("Texture, size 4.0", 2, 0.19, 0.1), ("Texture, size 4.0", -4, 0.96, 0.05), ("Texture, size 2.0, radius 12", -1, 1, 0.01), ("Texture, size 2.0, radius 12", 1, 0, 0.01)] {
    let v = [40 - d - 0.5, 160 + d - 0.5].map { 1 + share(n, CGRect(x: $0, y: 50, width: 1, height: 50), 25.5) }.reduce(0, +) / 2 ; check("\(n) covers \(v) at \(d), not \(want)", abs(v - want) < max(off, 0.025)) }
  if let c = all.first(where: { $0.name.hasPrefix("Repeat down") }) { check("a repeat down keeps its step in x", c.node.p.copies?.first.map { $0.axis == 1 && $0.step.x > 0 && $0.step.y == 0 } == true) }
  // Around a closed line every brush meets itself where the line starts, and is nowhere further apart there than elsewhere.
  let round = CGMutablePath(); round.move(to: CGPoint(x: 0, y: 0)); round.addLine(to: CGPoint(x: 80, y: 10)); round.addCurve(to: CGPoint(x: 30, y: 80), control1: CGPoint(x: 90, y: 50), control2: CGPoint(x: 60, y: 80)); round.closeSubpath()
  for own in Scene.ownBrushes.indices { for kind in ["rectangle", "ellipse", "pen"] { for side in [0, 1, 2] { try autoreleasepool { let f = CGRect(x: 2000, y: 0, width: 80, height: 80); var n: Node!
    let made = try s.recorded { n = kind == "pen" ? try s.createVector(round, evenOdd: false, fill: nil, stroke: [0, 0, 0, 1], weight: 8, cap: 0, join: 0, name: "Pen", in: x.page, at: f.origin) : try s.create(kind == "ellipse" ? "ELLIPSE" : "ROUNDED_RECTANGLE", name: "Round", in: x.page, frame: f)
      if kind != "pen" { _ = try s.change([(n, [.paint(.fills, .visible(0, false)), .paint(.strokes, .add), .paint(.strokes, .color(0, [0, 0, 0, 1])), .strokeWeight(8)])]) }; _ = try s.change([(n, [.shape(.align(side))])]); _ = try s.paint([n], brush: nil, own: own) }
    // The start: a corner of the rectangle and the pen path, the right end of the ellipse. In and out are measured from there.
    let start = kind == "ellipse" ? CGPoint(x: 80, y: 40) : .zero, out = kind == "ellipse" ? CGPoint(x: 1, y: 0) : CGPoint(x: -0.707, y: -0.707), along = kind == "ellipse" ? [CGPoint(x: 0, y: 1), CGPoint(x: 0, y: -1)] : kind == "pen" ? [CGPoint(x: 0.99, y: 0.12), CGPoint(x: 0.35, y: 0.94)] : [CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1)]
    let area = f.insetBy(dx: -20, dy: -20), im = shot(g, x.page, area, 4)!, p = pixels(im), back = Int(p[2]); func ink(_ q: CGPoint) -> Bool { let i = Int((q.x + 20) * 4), j = Int((q.y + 20) * 4); return back - Int(p[j * im.bytesPerRow + i * 4 + 2]) > 90 }
    // Whatever side the line was on, a brush puts it on the edge.
    check("brush \(own) on a \(kind), \(side), is centred", n.p.strokeAlign == 0); let to: CGFloat = 0; var holes = 0, seen = 0
    if own == 3 || own == 4 { // stamps: looks for any within a step and a half of the start
      var any = 0; for j in stride(from: -9, through: 9, by: 0.5) { for i in stride(from: -9, through: 9, by: 0.5) where ink(CGPoint(x: start.x + i, y: start.y + j)) { any += 1 } }; check("brush \(own) on a \(kind), \(side), starts with a mark", any > 20) } else {
      for d in along { for l in stride(from: 0, through: 9, by: 0.5) as StrideThrough<CGFloat> { let c = CGPoint(x: start.x + d.x * l, y: start.y + d.y * l), bow = kind == "ellipse" ? l * l / 80 : 0, m = kind == "ellipse" ? out : CGPoint(x: d.y * (d.x > d.y ? 1 : -1), y: d.x * (d.x > d.y ? -1 : 1)); seen += 1
        if !ink(CGPoint(x: c.x + m.x * (to - bow), y: c.y + m.y * (to - bow))) { holes += 1 } } }
      if !ink(CGPoint(x: start.x + out.x * to, y: start.y + out.y * to)) { holes += 1 }; check("brush \(own) on a \(kind), \(side), has \(holes) holes of \(seen) at its start", holes == 0) }
    _ = s.revert(made, g.archive) } } } }
  try lineSides(x, { Array(pixels(shot(g, x.page, CGRect(x: 1980, y: 480, width: 130, height: 130), 2)!)) }, check)
  // The effect is there.
  for (name, n, r) in all where n.p.effects?.isEmpty == false { let a = pixels(shot(g, x.page, r, 1)); let st = try s.change([(n, [.effect(.visible(0, false))])]), b = pixels(shot(g, x.page, r, 1)); check("\(name) shows", far(a, b).share > 0.004 || name.hasSuffix("clipped")); _ = s.revert(st, g.archive); check("\(name) is back after undo", far(a, pixels(shot(g, x.page, r, 1))).most == 0) }
  for (name, n, r) in all where s.rough(n)?.counts == true { let a = pixels(shot(g, x.page, r, 1)), st = try s.change([(n, [.shape(.rough(.drawn(nil))), .shape(.rough(.widths(nil))), .shape(.rough(.brush(nil))), .shape(.rough(.trim(0, 1)))])]); check("\(name) shows", far(a, pixels(shot(g, x.page, r, 1))).share > 0.004); check("\(name) is plain again", s.rough(n)?.counts != true); _ = s.revert(st, g.archive); check("\(name) is back after undo", far(a, pixels(shot(g, x.page, r, 1))).most == 0) }
  // Redrawing asks for everything that changes.
  for (name, n, r) in all where n.p.effects?.contains(where: { $0.type == 8 || $0.type == 3 }) == true { guard let f = page(x.page, r), let k = f.children.first else { continue }
    _ = shot(g, x.page, r, 1); let a = pixels(shot(g, x.page, r, 1)), box = k.extent.applying(k.toPage), t = k.p.transform!; let st = try s.change([(k, [.move(CGPoint(x: t.tx + 9, y: t.ty + 6))])]), b = pixels(shot(g, x.page, r, 1)), area = g.painter.affected(box.union(k.extent.applying(k.toPage))).offsetBy(dx: -r.minX, dy: -r.minY); var out = 0
    let w = Int(r.width), row = a.count / Int(r.height); for y in 0..<Int(r.height) { for i in 0..<w where !area.contains(CGPoint(x: CGFloat(i) + 0.5, y: CGFloat(y) + 0.5)) { for c in 0..<4 where abs(Int(a[y * row + i * 4 + c]) - Int(b[y * row + i * 4 + c])) > 3 { out += 1; break } } }
    check("\(name) redraws enough (\(out))", out == 0); check("\(name) follows what is behind", far(a, b).share > 0.01); _ = s.revert(st, g.archive) }
  // Lines work with the rest: size, width, ends, points.
  if let n = all.first(where: { $0.0.hasPrefix("Hand-drawn freq 4") })?.node { let steps: [[Edit]] = [[.strokeWeight(7)], [.shape(.cap(3))], [.shape(.dash([12, 6]))], [.resize(CGSize(width: 100, height: 40))], [.shape(.join(0))], [.radius(4)], [.shape(.rough(.again))]]; for e in steps { let old = n.p.strokeGeo?.first?.blob; do { let st = try s.change([(n, e)]); check("a hand-drawn line can change: \(e)", n.p.strokeGeo?.first?.blob != old && s.rough(n)?.isDrawn == true); _ = s.revert(st, g.archive) } catch { check("\(e): \(error)", false) } } }
  let half = Rough.reachForTests([.init(at: 0, up: 0.5, down: 0.5), .init(at: 1, up: 0, down: 0)], 0.5); check("half way it is half as wide", abs(half - 0.25) < 0.001)
  // Exports.
  for (name, n, _) in all where ["Noise", "Texture", "Glass", "Gradual"].contains(where: name.hasPrefix) { for f in [ExportSpec.Format.png, .svg, .pdf] { do { let o = try g.painter.export(n, ExportSpec(f)); check("\(name) as \(f)", o.data.count > 200 && o.different.isEmpty) } catch { check("\(name) as \(f): \(error)", false) } } }
  // Saved, opened and the same.
  let whole = CGRect(x: -20, y: -20, width: 1140, height: 1900), a = pixels(shot(g, x.page, whole, 1)); try s.export(from: g.archive, to: v); let e = try Engine(v), p = try e.scene.page(0); e.scene.shown = p; let d = far(a, pixels(shot(e, p, whole, 1))); check("the same after saving and opening (\(d.most), \(d.share))", d.share < 0.0005)
  func look(_ n: Node, _ s: Scene) -> String { "\(n.p.type ?? "") \((n.p.effects ?? []).map { f in "\(f.type) \(f.radius) \(f.extra.map { "\($0.progressive)\($0.from)\($0.to)\($0.startRadius)\($0.noise)\($0.grain)\($0.density)\($0.opacity)\($0.second)\($0.clip)\($0.depth)\($0.bend)\($0.parting)\($0.angle)\($0.light)" } ?? "")" }) \(String(describing: s.rough(n).map { "\($0.frequency ?? 0) \($0.wiggle ?? 0) \($0.smoothen ?? 0) \($0.stops ?? []) \($0.trim ?? .zero) \($0.brush ?? 0) \($0.scatter ?? .init())" })) \(n.p.copies ?? [])" }
  var mine: [String] = [], theirs: [String] = []; func walk(_ n: Node, _ s: Scene, _ o: inout [String]) { o.append(look(n, s)); for k in n.children { walk(k, s, &o) } }; walk(x.page, s, &mine); walk(p, e.scene, &theirs); check("every setting is kept", mine == theirs); e.stop(); g.stop()
  if let design { try picturesHeld(dir, design, check); try designTest(design, check, ms, now) }
  print(ok, "right,", bad, "wrong"); if bad > 0 { exit(1) }
  func page(_ p: Node, _ r: CGRect) -> Node? { p.children.first { $0.p.type == "FRAME" && $0.pageFrame.origin == r.origin } }
}
/// Hand-drawn lines and changing widths of a real design, made again here and measured against the outlines the file holds.
private func designTest(_ u: URL, _ check: (String, Bool) -> Void, _ ms: (Double) -> Double, _ now: () -> Double) throws {
  let g = try Engine(u), s = g.scene; defer { g.stop() }; var n = 0, off = 0, worst = 0.0, plain = 0, bad = 0, spent = 0.0
  for i in s.heads.indices where s.kind(i) == "VECTOR" { try autoreleasepool { let l = try s.layer(i); guard let r = s.rough(l), r.counts, let old = l.p.strokeGeo, !old.isEmpty, !l.insideInstance, n < 60 || r.hasWidths else { return }; let t = now(); guard let d = try s.drawingForTests(l) else { return }; spent += ms(t); n += 1
    // Another set of dice gives other bends, so areas are compared, not shapes.
    let a = d.0, b = d.1, gap = abs(a - b) / max(b, 1e-6); worst = max(worst, gap); if gap > 0.08 { off += 1 }; if r.hasWidths { plain += 1; if d.2 > 0.03 { bad += 1; print("   width differs #\(i)", d.2) } } } }
  print("   \(n) special lines made again in \(spent.rounded()) ms, largest difference in painted area \((worst * 1000).rounded() / 10)%, \(off) over 8%, \(plain) with changing width, \(bad) of them differ") ; check("hand-drawn lines cover what they did", off * 10 <= n); check("changing widths match the file", bad == 0) }
