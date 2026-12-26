import Foundation
import CoreGraphics
import ImageIO
import FigCodec

/// A small design to paint in, with the pictures the canvas shows and the checks every change has to pass.
final class PaintLab {
  let g: Engine, s: Scene, page: Node, dir: URL; private(set) var ok = 0, bad = 0; private var file: URL, out: URL
  init(_ dir: URL, _ name: String) throws {
    setvbuf(stdout, nil, _IOLBF, 0); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); self.dir = dir; file = dir.appendingPathComponent(name + ".fig"); out = dir.appendingPathComponent(name + "-out.fig")
    try Blank.write(to: file); g = try Engine(file); s = g.scene; page = try s.page(0); s.shown = page }
  func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  func done(_ name: String) -> Bool { g.stop(); for u in [file, out] { try? FileManager.default.removeItem(at: u) }; print("\(name): \(ok) checks passed, \(bad) failed"); return bad == 0 }
  func box(_ r: CGRect, _ fill: [CGFloat], _ more: [Edit] = [], in home: Node? = nil, type: String = "ROUNDED_RECTANGLE") throws -> Node {
    var n: Node!; _ = try s.recorded { n = try s.create(type, name: "Box", in: home ?? page, frame: r) }; _ = try s.change([(n, [.fill(fill)] + more)]); return n }
  func set(_ n: Node, _ e: Edit...) throws { _ = try s.change([(n, e)]) }
  func refused(_ w: String, _ f: () throws -> Void) { do { try f(); check(w + " is refused", false) } catch { check(w, error is Refusal, "\(error)") } }

  // MARK: Pictures
  struct Shot { let w: Int, h: Int, d: [UInt8]
    /// Red, green and blue at a place of the picture, from 0 to 255.
    func at(_ x: Int, _ y: Int) -> [Int] { let i = (y * w + x) * 4; return [Int(d[i + 2]), Int(d[i + 1]), Int(d[i])] }
    /// The middle color of a part.
    func mean(_ r: CGRect? = nil) -> [Double] { let r = r ?? CGRect(x: 0, y: 0, width: w, height: h); var t = [0.0, 0, 0]
      for y in Int(r.minY)..<Int(r.maxY) { for x in Int(r.minX)..<Int(r.maxX) { let p = at(x, y); for k in 0..<3 { t[k] += Double(p[k]) } } }; return t.map { $0 / Double(r.width * r.height) } }
    /// How much neighbors differ along a row, and down a column.
    var steps: (across: Double, down: Double) { var a = 0.0, b = 0.0; for y in 0..<h - 1 { for x in 0..<w - 1 { let p = at(x, y)[0]; a += Double(abs(p - at(x + 1, y)[0])); b += Double(abs(p - at(x, y + 1)[0])) } }; let n = Double((w - 1) * (h - 1)); return (a / n, b / n) } }
  static func plain(_ im: CGImage) -> Shot { let w = im.width, h = im.height; var d = [UInt8](repeating: 0, count: w * h * 4)
    d.withUnsafeMutableBytes { p in if let c = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: im.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) { c.setBlendMode(.copy); c.draw(im, in: CGRect(x: 0, y: 0, width: w, height: h)) } }
    return Shot(w: w, h: h, d: d) }
  /// What the canvas shows, drawn the way the canvas draws it.
  func shot(_ r: CGRect, _ k: CGFloat = 1, _ e: Engine? = nil, _ p: Node? = nil) -> Shot {
    let done = DispatchSemaphore(value: 0); nonisolated(unsafe) var im: CGImage?; (e ?? g).tile(p ?? page, r, scale: k, live: { true }) { t in if case .draft = t { return }; if case .final(let i) = t { im = i }; done.signal() }
    _ = done.wait(timeout: .now() + 60); return im.map(Self.plain) ?? Shot(w: 1, h: 1, d: [0, 0, 0, 0]) }
  static func apart(_ a: Shot, _ b: Shot) -> Int { a.d.count == b.d.count ? Swift.zip(a.d, b.d).reduce(0) { max($0, abs(Int($1.0) - Int($1.1))) } : 255 }

  // MARK: Changing, undoing, saving
  /// A change that shows, is written as it looks, and goes away in one undo.
  func whole(_ w: String, _ n: Node, _ look: (Node) -> String, _ f: () throws -> Step) throws {
    let was = look(n), st = try f(), now = look(n); check(w + ": changes something", now != was, now); if !n.insideInstance { check(w + ": as written", try! look(s.layer(n.index)) == now) }
    let back: Step = s.revert(st, g.archive), old = look(n); check(w + ": one undo", old == was, "\(old) not \(was)"); _ = s.revert(back, g.archive); check(w + ": done again", look(n) == now, look(n)) }
  /// The design saved and opened again.
  func again(_ f: (Engine, Node) throws -> Void) throws { try s.export(from: g.archive, to: out); let e = try Engine(out), p = try e.scene.page(0); e.scene.shown = p; try f(e, p); e.stop() }
}

/// figtool folder effectmore : noise and texture with a width and a height, blend modes of shadows and noise, variables for the numbers of effects, choices that are only tried, pictures that stay while their layer is resized.
func effectMore(_ dir: URL) throws -> Bool {
  let x = try PaintLab(dir, "effects"), s = x.s; let ink: [CGFloat] = [0, 0, 0, 1]
  func set(_ v: EffectSetting) -> Edit { .effect(.set(0, v)) }
  func grain(_ n: Node) -> CGPoint { n.p.effects?.first?.extra?.grain ?? .zero }
  func near(_ a: CGPoint, _ x: CGFloat, _ y: CGFloat) -> Bool { abs(a.x - x) < 1e-4 && abs(a.y - y) < 1e-4 }

  // MARK: Noise size X and Y
  let r = CGRect(x: 0, y: 0, width: 120, height: 120), a = try x.box(r, [1, 1, 1], [.effect(.add(7)), .effect(.color(0, ink)), set(.density(1))])
  x.check("new noise is square", near(grain(a), 1, 1), "\(grain(a))")
  try x.whole("only the width", a, { "\(grain($0))" }) { try s.change([(a, [set(.grain(x: 6, y: nil))])]) }; x.check("the height stays", near(grain(a), 6, 1), "\(grain(a))")
  try x.whole("only the height", a, { "\(grain($0))" }) { try s.change([(a, [set(.grain(x: nil, y: 0.4))])]) }; x.check("the width stays", near(grain(a), 6, 0.4), "\(grain(a))")
  try x.set(a, set(.grain(x: 0, y: 1000))); x.check("kept within what can be drawn", near(grain(a), 0.1, 100), "\(grain(a))")
  func steps(_ gx: CGFloat, _ gy: CGFloat, _ k: CGFloat = 1) throws -> (across: Double, down: Double, ink: Double) { try x.set(a, set(.grain(x: gx, y: gy))); let p = x.shot(r.insetBy(dx: 10, dy: 10), k), t = p.steps; return (t.across, t.down, 1 - p.mean()[0] / 255) }
  for kind in [1, 2, 0] { try x.set(a, set(.noise(kind))); let name = ["many colors", "one color", "two colors"][kind]; if kind == 2 { try x.set(a, set(.second([1, 0, 0, 1]))) }; if kind == 0 { try x.set(a, set(.strength(1))) }
    let even = try steps(4, 4), wide = try steps(20, 4), high = try steps(4, 20); x.check("\(name): even grains have no direction", abs(even.across - even.down) < 0.35 * max(even.across, even.down), "\(even)")
    x.check("\(name): wide grains lie", wide.across * 1.8 < wide.down, "\(wide)"); x.check("\(name): high grains stand", high.down * 1.8 < high.across, "\(high)")
    // One side finer than the screen still leaves streaks, and as much is painted as with grains that can be seen.
    let thin = try steps(0.5, 20), flat = try steps(20, 0.5); x.check("\(name): thin streaks stand", thin.across > 2 && thin.down * 1.8 < thin.across, "\(thin)"); x.check("\(name): thin streaks lie", flat.down > 2 && flat.across * 1.8 < flat.down, "\(flat)")
    x.check("\(name): thin streaks cover as much", abs(thin.ink - even.ink) < 0.09 && abs(flat.ink - even.ink) < 0.09, "\(thin.ink) \(flat.ink) \(even.ink)")
    let dust = try steps(0.2, 0.2); x.check("\(name): dust is an even tint", dust.across < 0.5 && dust.down < 0.5 && abs(dust.ink - even.ink) < 0.09, "\(dust)") }
  // Joined from squares it looks as it does whole.
  try x.set(a, set(.noise(1)), set(.grain(x: 0.5, y: 20))); let all = x.shot(CGRect(x: 0, y: 0, width: 80, height: 80), 2); var gap = 0
  for (i, j) in [(0, 0), (1, 0), (0, 1), (1, 1)] { let q = x.shot(CGRect(x: i * 40, y: j * 40, width: 40, height: 40), 2); for yy in 0..<80 { for xx in 0..<80 { let m = q.at(xx, yy), o = all.at(i * 80 + xx, j * 80 + yy); gap = max(gap, abs(m[0] - o[0])) } } }; x.check("no seams between squares", gap <= 2, "\(gap)")

  let b = try x.box(CGRect(x: 200, y: 0, width: 120, height: 120), [0, 0, 0], [.effect(.add(6)), .effect(.radius(0, 12))]); x.check("new texture is square", near(grain(b), 1, 1))
  try x.whole("the texture's width", b, { "\(grain($0))" }) { try s.change([(b, [set(.grain(x: 0.5, y: nil))])]) }
  // Along an upright edge high grains make long teeth and wide ones short teeth.
  func edge(_ gx: CGFloat, _ gy: CGFloat) throws -> Double { try x.set(b, set(.grain(x: gx, y: gy))); return x.shot(CGRect(x: 310, y: 10, width: 20, height: 100)).steps.down }
  let short = try edge(20, 1), long = try edge(1, 20), fine = try edge(0.4, 20), soft = try edge(0.4, 0.4); x.check("teeth follow the sides", long * 2 < short, "\(long) \(short)"); x.check("fine on one side only is no blur", fine > soft * 2, "\(fine) \(soft)")

  // MARK: Saved and opened
  try x.set(a, set(.grain(x: 3, y: 0.7))); try x.set(b, set(.grain(x: 0.3, y: 9))); let area = CGRect(x: -20, y: -20, width: 380, height: 160), mine = x.shot(area)
  try x.again { e, p in let l = p.children; x.check("both sizes are kept", l.count == 2 && near(grain(l[0]), 3, 0.7) && near(grain(l[1]), 0.3, 9), "\(l.map(grain))"); x.check("the same after opening", PaintLab.apart(mine, x.shot(area, 1, e, p)) <= 1) }
  try effectBlends(x)
  try effectNumbers(x)
  try triedChoices(x)
  try resizedPictures(x)
  return x.done("more of effects")
}

/// Shadows and noise with a blend mode. Red multiplied with blue is black, screened it is magenta, and Normal it stays red.
private func effectBlends(_ x: PaintLab) throws {
  let s = x.s, red: [CGFloat] = [1, 0, 0, 1], y0: CGFloat = 1000
  func modes(_ n: Node) -> [Int] { (n.p.effects ?? []).map(\.blend) }
  /// A blue frame with one layer in it.
  func scene(_ k: Int, _ make: (Node) throws -> Node) throws -> (frame: Node, layer: Node, at: CGPoint) { let at = CGPoint(x: CGFloat(k) * 420, y: y0), f = try x.box(CGRect(x: at.x, y: at.y, width: 400, height: 200), [0, 0, 1], type: "FRAME"); return (f, try make(f), at) }
  func color(_ q: (frame: Node, layer: Node, at: CGPoint), _ px: CGFloat, _ py: CGFloat, _ k: CGFloat = 1) -> [Double] { x.shot(CGRect(x: q.at.x + px - 2, y: q.at.y + py - 2, width: 4, height: 4), k).mean() }
  func near(_ a: [Double], _ r: Double, _ g: Double, _ b: Double, _ off: Double = 10) -> Bool { abs(a[0] - r) < off && abs(a[1] - g) < off && abs(a[2] - b) < off }
  /// The three results that tell the modes apart, at two sizes.
  func three(_ w: String, _ q: (frame: Node, layer: Node, at: CGPoint), _ px: CGFloat, _ py: CGFloat, _ off: Double = 10, screens: Bool = true) throws {
    for k in [1, 3] as [CGFloat] { try x.set(q.layer, .effect(.blend(0, 1))); let a = color(q, px, py, k); x.check("\(w) at \(k)x: Normal", near(a, 255, 0, 0, off), "\(a)")
      try x.set(q.layer, .effect(.blend(0, 3))); let b = color(q, px, py, k); x.check("\(w) at \(k)x: Multiply", near(b, 0, 0, 0, off), "\(b)")
      if screens { try x.set(q.layer, .effect(.blend(0, 7))); let c = color(q, px, py, k); x.check("\(w) at \(k)x: Screen", near(c, 255, 0, 255, off), "\(c)") } } }
  func shadow(_ r: CGFloat, _ dx: CGFloat) -> [Edit] { [.effect(.add(1)), .effect(.color(0, red)), .effect(.offset(0, x: dx, y: 0)), .effect(.radius(0, r))] }

  let hard = try scene(0) { try x.box(CGRect(x: 40, y: 50, width: 100, height: 100), [1, 1, 1], shadow(0, 180), in: $0) }; try three("a hard shadow", hard, 270, 100)
  try x.whole("a blend mode", hard.layer, { "\(modes($0))" }) { try s.change([(hard.layer, [.effect(.blend(0, 12))])]) }
  let soft = try scene(1) { try x.box(CGRect(x: 40, y: 40, width: 120, height: 120), [1, 1, 1], shadow(40, 180), in: $0) }; try three("a wide shadow", soft, 280, 100, 14)
  let fine = try scene(2) { try x.box(CGRect(x: 40, y: 40, width: 120, height: 120), [1, 1, 1], shadow(6, 180), in: $0) }; try three("a fine shadow", fine, 280, 100)
  let inner = try scene(3) { try x.box(CGRect(x: 40, y: 40, width: 200, height: 120), [0, 0, 1], [.effect(.add(0)), .effect(.color(0, red)), .effect(.offset(0, x: 100, y: 0)), .effect(.radius(0, 0))], in: $0) }; try three("an inner shadow", inner, 80, 100)
  try x.set(inner.layer, .effect(.radius(0, 30))); try three("a wide inner shadow", inner, 60, 100, 14)
  // Without a fill of its own a frame casts what is in it.
  let group = try scene(4) { let f = try x.box(CGRect(x: 40, y: 40, width: 120, height: 120), [1, 1, 1], [.paint(.fills, .remove(0))] + shadow(4, 180), in: $0, type: "FRAME"); _ = try x.box(CGRect(x: 0, y: 0, width: 120, height: 120), [1, 1, 1], in: f); return f }; try three("the shadow of what is in a frame", group, 280, 100)
  try x.set(group.layer, .effect(.radius(0, 40))); try three("a wide shadow of what is in a frame", group, 280, 100, 14)
  // Noise has specks, so the whole surface counts: red is there with Normal and gone with Multiply.
  func specks(_ w: String, _ n: Node, _ r: CGRect) throws { try x.set(n, .effect(.blend(0, 1))); let a = x.shot(r).mean(); try x.set(n, .effect(.blend(0, 3))); let b = x.shot(r).mean()
    x.check("\(w): Normal is red", a[0] > 20, "\(a)"); x.check("\(w): Multiply is dark", b[0] < 6 && b[2] < 240 && abs(b[2] - a[2]) < 12, "\(b) \(a)") }
  let noise = try scene(5) { try x.box(CGRect(x: 40, y: 40, width: 200, height: 120), [0, 0, 1], [.effect(.add(7)), .effect(.color(0, red)), .effect(.set(0, .density(1))), .effect(.set(0, .grain(x: 3, y: 3)))], in: $0) }
  let on = CGRect(x: noise.at.x + 60, y: noise.at.y + 60, width: 160, height: 80); try specks("noise", noise.layer, on); try x.set(noise.layer, .effect(.set(0, .grain(x: 0.2, y: 0.2)))); try specks("noise finer than the screen", noise.layer, on)
  var m = TextModel(); m.base.size = 80; m.autoSize = 1; m.replace(0..<0, with: "HHHH", style: 0); let words = try scene(6) { f in var n: Node!; _ = try s.recorded { n = try s.createText(m, in: f, at: CGPoint(x: 20, y: 0)) }; _ = try s.change([(n, [.fill([0, 0, 1]), .effect(.add(1)), .effect(.color(0, red)), .effect(.offset(0, x: 0, y: 90)), .effect(.radius(0, 2))])]); return n }
  try specks("the shadow of words", words.layer, CGRect(x: words.at.x + 30, y: words.at.y + 110, width: 160, height: 70)); try x.set(words.layer, .effect(.remove(0)), .effect(.add(7)), .effect(.color(0, red)), .effect(.set(0, .density(1)))); try specks("noise on words", words.layer, CGRect(x: words.at.x + 30, y: words.at.y + 10, width: 160, height: 80))

  // Two shadows lie over each other in their order, whichever of them blends.
  let two = try scene(7) { try x.box(CGRect(x: 40, y: 50, width: 100, height: 100), [1, 1, 1], shadow(20, 180) + [.effect(.add(1)), .effect(.color(1, [0, 1, 0, 1])), .effect(.offset(1, x: 180, y: 0)), .effect(.radius(1, 20)), .effect(.blend(1, 7))], in: $0) }
  x.check("green screened over red", near(color(two, 270, 100), 255, 255, 0, 16), "\(color(two, 270, 100))"); try x.set(two.layer, .effect(.blend(1, 1)), .effect(.blend(0, 3))); x.check("green over red multiplied", near(color(two, 270, 100), 0, 255, 0, 16), "\(color(two, 270, 100))")
  // A layer blur shuts the blend in: the shadow only mixes with its own layer.
  try x.set(hard.layer, .effect(.blend(0, 3)), .effect(.add(2)), .effect(.radius(1, 2))); x.check("a blurred layer keeps it to itself", near(color(hard, 270, 100), 255, 0, 0), "\(color(hard, 270, 100))"); try x.set(hard.layer, .effect(.remove(1)))
  // The edge between two squares doesn't show.
  let r = CGRect(x: soft.at.x + 200, y: soft.at.y + 20, width: 160, height: 160); try x.set(soft.layer, .effect(.blend(0, 3))); let whole = x.shot(r), left = x.shot(CGRect(x: r.minX, y: r.minY, width: 80, height: 160)), right = x.shot(CGRect(x: r.midX, y: r.minY, width: 80, height: 160)); var gap = 0
  for v in 0..<160 { for u in 0..<80 { gap = max(gap, abs(whole.at(u, v)[2] - left.at(u, v)[2]), abs(whole.at(u + 80, v)[2] - right.at(u, v)[2])) } }; x.check("no seam in a blended shadow", gap <= 2, "\(gap)")

  // Kinds
  let n = fine.layer; try x.set(n, .effect(.blend(0, 3)), .effect(.kind(0, 0))); x.check("another shadow keeps the mode", modes(n) == [3]); try x.set(n, .effect(.kind(0, 7))); x.check("noise keeps it", modes(n) == [3]); try x.set(n, .effect(.kind(0, 2))); x.check("a blur has none", modes(n) == [1], "\(modes(n))")
  x.refused("a blend mode for a blur") { try x.set(n, .effect(.blend(0, 3))) }; x.refused("a blend mode for an effect that isn't there") { try x.set(n, .effect(.blend(4, 3))) }; try x.set(n, .effect(.kind(0, 1)), .effect(.blend(0, 0))); x.check("never Pass through", modes(n) == [1])

  // Exports
  try x.set(hard.layer, .effect(.blend(0, 3))); try x.set(inner.layer, .effect(.radius(0, 0)), .effect(.blend(0, 3)))
  func pixel(_ im: CGImage?, _ px: Int, _ py: Int) -> [Double] { im.map { PaintLab.plain($0) }.map { $0.at(px, py).map(Double.init) } ?? [-1, -1, -1] }
  for (name, q, px, py) in [("drop shadow", hard, 270, 100), ("inner shadow", inner, 80, 100)] {
    let png = try x.g.painter.export(q.frame, ExportSpec(.png)).data, im = CGImageSourceCreateWithData(png as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }; x.check("\(name) as PNG", near(pixel(im, px, py), 0, 0, 0), "\(pixel(im, px, py))")
    let svg = try x.g.painter.export(q.frame, ExportSpec(.svg)); x.check("\(name) as SVG", String(decoding: svg.data, as: UTF8.self).contains("multiply") && svg.different.isEmpty, "\(svg.different)")
    let pdf = try x.g.painter.export(q.frame, ExportSpec(.pdf)); x.check("\(name) as PDF has no surprises", pdf.different.isEmpty, "\(pdf.different)"); var drawn: CGImage?
    if let d = CGDataProvider(data: pdf.data as CFData).flatMap(CGPDFDocument.init), let p = d.page(at: 1), let c = CGContext(data: nil, width: 400, height: 200, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) { c.drawPDFPage(p); drawn = c.makeImage() }
    x.check("\(name) as PDF", near(pixel(drawn, px, py), 0, 0, 0, 14), "\(pixel(drawn, px, py))") }

  // Saved and opened
  let area = CGRect(x: 0, y: y0, width: 3360, height: 200), mine = x.shot(area, 0.5), all = x.page.children.map { f in f.children.map(modes) }
  try x.again { e, p in x.check("blend modes are kept", p.children.map { f in f.children.map(modes) } == all && all.joined().joined().contains(3)); x.check("blended effects look the same after opening", PaintLab.apart(mine, x.shot(area, 0.5, e, p)) <= 1) }
}

/// Numbers of effects that follow variables: their value, the modes, by hand again, larger, saved, and in a style.
private func effectNumbers(_ x: PaintLab) throws {
  let s = x.s, m = s.modes; func did<T>(_ r: (Step, T)) -> T { r.1 }
  EffectNumber.everywhere = true; defer { EffectNumber.everywhere = false }
  let set = did(try m.addSet("Kit", modes: ["Light", "Dark"])), way = m.modes(of: set), v = did(try m.add([.init("small", .number, [.number(6), .number(18)]), .init("large", .number, [.number(24), .number(3)]), .init("under", .number, [.number(-5), .number(500)]), .init("red", .color, [.color([1, 0, 0, 1])])], to: set)), small = v[0], large = v[1], under = v[2]
  let home = try x.box(CGRect(x: 0, y: 2000, width: 600, height: 300), [1, 1, 1], type: "FRAME")
  func look(_ n: Node) -> String { (n.p.effects ?? []).map { e in "\(e.type) \(e.offset) \(e.radius) \(e.spread) " + (e.extra.map { "\($0.startRadius) \($0.depth) \($0.angle) \($0.grain) \($0.density)" } ?? "") + " \((e.vars ?? []).map(\.0).sorted())" }.joined(separator: ";") }
  func value(_ q: EffectNumber, _ e: Effect) -> CGFloat { switch q { case .blur: e.radius; case .spread: e.spread; case .x: e.offset.x; case .y: e.offset.y; case .start: e.extra?.startRadius ?? -1; case .depth: e.extra?.depth ?? -1; case .angle: e.extra?.angle ?? -999; case .wide: e.extra?.grain.x ?? -1; case .high: e.extra?.grain.y ?? -1; default: -1 } }
  func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 0.01 }
  // Each kind with the numbers it has, and what typing a number by hand writes.
  let kinds: [(name: String, type: Int, first: [Edit], numbers: [(EffectNumber, (CGFloat) -> EffectChange)])] = [
    ("drop shadow", 1, [], [(.x, { .offset(0, x: $0, y: nil) }), (.y, { .offset(0, x: nil, y: $0) }), (.blur, { .radius(0, $0) }), (.spread, { .spread(0, $0) })]), ("inner shadow", 0, [], [(.x, { .offset(0, x: $0, y: nil) }), (.y, { .offset(0, x: nil, y: $0) }), (.blur, { .radius(0, $0) }), (.spread, { .spread(0, $0) })]),
    ("layer blur", 2, [.effect(.set(0, .progressive(true)))], [(.start, { .set(0, .start($0)) }), (.blur, { .radius(0, $0) })]), ("background blur", 3, [], [(.blur, { .radius(0, $0) })]),
    ("texture", 6, [], [(.wide, { .set(0, .grain(x: $0, y: nil)) }), (.high, { .set(0, .grain(x: nil, y: $0)) }), (.blur, { .radius(0, $0) })]), ("noise", 7, [], [(.wide, { .set(0, .grain(x: $0, y: nil)) }), (.high, { .set(0, .grain(x: nil, y: $0)) })]),
    ("glass", 8, [], [(.depth, { .set(0, .depth($0)) }), (.angle, { .set(0, .angle($0)) }), (.blur, { .radius(0, $0) })])]
  var made: [Node] = []
  for (k, kind) in kinds.enumerated() {
    let n = try x.box(CGRect(x: 20 + CGFloat(k) * 80, y: 40, width: 60, height: 60), [0.2, 0.4, 0.9], [.effect(.add(kind.type))] + kind.first, in: home); made.append(n); func now(_ q: EffectNumber) -> CGFloat { n.p.effects.map { value(q, $0[0]) } ?? -1 }; func link(_ q: EffectNumber) -> GUID? { n.p.effects?[0].link(q) }
    for (i, (q, _)) in kind.numbers.enumerated() { let g = i % 2 == 0 ? small : large, others = kind.numbers.map(\.0).filter { $0 != q }.map(now)
      try x.whole("\(kind.name): a variable for \(q)", n, look) { try s.change([(n, [.effect(.bind(0, q, g))])]) }; x.check("\(kind.name): \(q) has its value", near(now(q), i % 2 == 0 ? 6 : 24) && link(q) == g, "\(now(q))"); x.check("\(kind.name): \(q) alone", kind.numbers.map(\.0).filter { $0 != q }.map(now) == others) }
    x.check("\(kind.name): all at once", kind.numbers.allSatisfy { link($0.0) != nil }, look(n))
    // Another mode, and another value in this one.
    _ = try m.choose(way[1].id, for: set, on: [home]); Relook.all(s, x.page); x.check("\(kind.name): in the other mode", kind.numbers.enumerated().allSatisfy { near(now($1.0), $0 % 2 == 0 ? 18 : 3) }, look(n)); _ = try m.choose(way[0].id, for: set, on: [home]); Relook.all(s, x.page); x.check("\(kind.name): and back", kind.numbers.enumerated().allSatisfy { near(now($1.0), $0 % 2 == 0 ? 6 : 24) }, look(n))
    let st = try m.assign(.number(9), to: small, mode: way[0].id); Relook.all(s, x.page); x.check("\(kind.name): the variable has another value", near(now(kind.numbers[0].0), 9), look(n)); _ = s.revert(st, x.g.archive); Relook.all(s, x.page); x.check("\(kind.name): undone", near(now(kind.numbers[0].0), 6), look(n))
    // By hand: only that number lets go.
    for (i, (q, edit)) in kind.numbers.enumerated() { try x.whole("\(kind.name): \(q) by hand", n, look) { try s.change([(n, [.effect(edit(11 + CGFloat(i)))])]) }; x.check("\(kind.name): \(q) lets go, the rest doesn't", link(q) == nil && near(now(q), 11 + CGFloat(i)) && kind.numbers.dropFirst(i + 1).allSatisfy { link($0.0) != nil }, look(n)) }
    let q = kind.numbers[0].0; try x.set(n, .effect(.bind(0, q, large))); let v = now(q); try x.whole("\(kind.name): detached", n, look) { try s.change([(n, [.effect(.bind(0, q, nil))])]) }; x.check("\(kind.name): keeps the value", now(q) == v && link(q) == nil); try x.set(n, .effect(.bind(0, q, small))) }
  let (drop, blur, noise, glass) = (made[0], made[2], made[5], made[6])

  // Limits and refusals
  try x.set(drop, .effect(.bind(0, .blur, under))); x.check("no blur below nothing", drop.p.effects![0].radius == 0); try x.set(drop, .effect(.bind(0, .y, under))); x.check("a shadow can go up", drop.p.effects![0].offset.y == -5)
  // What Figma names, and nothing else.
  EffectNumber.everywhere = false
  for (w, n, q) in [("the depth of glass", glass, EffectNumber.depth), ("the frost of glass", glass, .blur), ("the angle of glass", glass, .angle), ("the size of noise", noise, .wide), ("the start of a blur", blur, .start), ("the spread of a blur", blur, .spread)] { x.refused(w) { try x.set(n, .effect(.bind(0, q, small))) } }
  for (n, q) in [(drop, EffectNumber.x), (drop, .y), (drop, .blur), (drop, .spread), (blur, .blur)] { x.check("\(q) can follow", n.p.effects![0].canFollow(q)) }
  EffectNumber.everywhere = true
  x.refused("a color for a number") { try x.set(drop, .effect(.bind(0, .blur, v[3]))) }; x.refused("a number for an effect that isn't there") { try x.set(drop, .effect(.bind(7, .blur, small))) }; x.refused("parts of a whole, until their scale is known") { try x.set(glass, .effect(.bind(0, .bend, small))) }; x.refused("the depth of a shadow") { try x.set(drop, .effect(.bind(0, .depth, small))) }
  try x.set(drop, .effect(.bind(0, .blur, small)), .effect(.bind(0, .x, large))); try x.set(drop, .effect(.color(0, [1, 0, 0, 1])), .effect(.visible(0, true)), .effect(.blend(0, 3))); x.check("other changes keep the links", drop.p.effects![0].link(.blur) == small && drop.p.effects![0].link(.x) == large)
  try x.set(drop, .effect(.kind(0, 0))); x.check("an inner shadow keeps them", drop.p.effects![0].link(.blur) == small); let gone = try s.change([(drop, [.effect(.kind(0, 8))])]); x.check("glass starts without", (drop.p.effects![0].vars ?? []).isEmpty, look(drop)); _ = s.revert(gone, x.g.archive); x.check("and undo brings them back", drop.p.effects![0].link(.blur) == small)
  try x.set(blur, .effect(.bind(0, .start, large))); try x.set(blur, .effect(.set(0, .progressive(false)))); x.check("an even blur has no start", blur.p.effects![0].link(.start) == nil, look(blur))
  x.check("offered as an effect", Bound.use([EffectNumber.blur.code]) == "EFFECT_FLOAT"); _ = try m.offer([large], in: ["GAP"]); x.check("not the ones for gaps", Modes.fitting(m.choices([.number], at: drop), for: "EFFECT_FLOAT").map(\.about.name) == ["small", "under"], "\(Modes.fitting(m.choices([.number], at: drop), for: "EFFECT_FLOAT").map(\.about.name))"); _ = try m.offer([large], in: [Modes.everywhere])

  // Larger: a length of its own again. An angle doesn't grow, so it goes on following.
  try x.set(glass, .effect(.bind(0, .depth, small)), .effect(.bind(0, .angle, large))); try x.set(noise, .effect(.bind(0, .wide, small))); let was = [look(glass), look(noise)], grown = try s.scale([glass, noise], by: 2, about: .zero), big = grown.1.first { $0.index == glass.index }!, coarse = grown.1.first { $0.index == noise.index }!; x.check("twice as large", near(big.p.effects![0].extra!.depth, 12) && near(coarse.p.effects![0].extra!.grain.x, 12), look(big) + look(coarse)); x.check("lengths let go, the angle doesn't", big.p.effects![0].link(.depth) == nil && big.p.effects![0].link(.angle) == large && coarse.p.effects![0].link(.wide) == nil, look(big)); _ = s.revert(grown.0, x.g.archive); x.check("undone", [look(glass), look(noise)] == was)

  // Copies of a component follow too, and can follow something else.
  let (_, main) = try s.makeComponent([drop]), (_, copy) = try s.placeCopy(of: main.index, in: x.page, at: CGPoint(x: 800, y: 2100)); let from = main.p.effects?.isEmpty == false ? main : main.children[0], to = copy.p.effects?.isEmpty == false ? copy : copy.children[0]
  x.check("a copy follows as its component", to.p.effects?[0].link(.blur) == small, look(to)); try x.whole("a copy with another variable", to, look) { try s.change([(to, [.effect(.bind(0, .blur, large))])]) }; x.check("only the copy", near(to.p.effects![0].radius, 24) && near(from.p.effects![0].radius, 6) && from.p.effects![0].link(.blur) == small, look(to) + look(from))

  // A style
  let (_, style) = try s.newStyle("Soft", from: from, .effect); func kept() -> SharedStyle { s.sharedStyles(.effect).first { $0.id == style.id }! }; x.check("a style takes the links over", kept().effects.first?.link(.blur) == small); _ = try s.change(kept(), .effect(.bind(0, .blur, large))); x.check("a style with another variable", kept().effects[0].link(.blur) == large && near(kept().effects[0].radius, 24)); _ = try s.change(kept(), .effect(.radius(0, 5))); x.check("and by hand", kept().effects[0].link(.blur) == nil && kept().effects[0].radius == 5)
  _ = try s.change(kept(), .effect(.blend(0, 7))); x.check("a style with a blend mode", kept().effects[0].blend == 7)

  // Saved and opened, also in the other mode.
  s.finishStyles()     // as saving does: a changed style has reached every layer that wears it
  func all(_ n: Node) -> [String] { [look(n)] + n.children.flatMap(all) }; let here = all(x.page)
  try x.again { e, p in x.check("links are kept", all(p) == here, "\(Swift.zip(all(p), here).filter { $0 != $1 }.prefix(2))"); let h = p.children.first { $0.pageFrame.minY == 2000 && $0.p.type == "FRAME" }!, k = h.children[6]
    let sets = e.scene.modes.groups(items: false); _ = try e.scene.modes.choose(sets[0].modes[1].id, for: sets[0].id, on: [h]); Relook.all(e.scene, p); x.check("and followed", near(h.children.last!.p.effects![0].extra?.depth ?? 0, 18) || near(k.p.effects![0].extra?.depth ?? 0, 18), look(k)) }
}

/// Everything a menu tries on the canvas: it shows, and after taking it back nothing is left, neither in the picture nor in what would be written.
private func triedChoices(_ x: PaintLab) throws {
  let s = x.s, r = CGRect(x: 0, y: 3000, width: 200, height: 160), under = try x.box(r, [0.9, 0.6, 0.3]), a = try x.box(CGRect(x: 40, y: 3040, width: 80, height: 60), [0.2, 0.4, 0.9], [.paint(.strokes, .add), .strokeWeight(12), .effect(.add(1))]), v = try s.create("LINE", name: "Line", in: x.page, frame: CGRect(x: 30, y: 3130, width: 140, height: 0)); _ = under
  _ = try s.change([(v, [.paint(.strokes, .add), .strokeWeight(8)])])
  // A brush that isn't in the file yet is made for the try. What is left is a record that nothing is written of.
  func tried(_ w: String, _ n: Node, same: Bool = false, makes: Bool = false, _ f: () throws -> Step) throws { let was = s.fingerprint(written: makes), old = x.shot(r), st = try f(), new = x.shot(r); if !same { x.check(w + ": shows", PaintLab.apart(old, new) > 8, "\(PaintLab.apart(old, new))") }; _ = s.revert(st, x.g.archive); let left = s.fingerprint(written: makes); x.check(w + ": nothing is left to write", left == was, "\(left) \(was)"); x.check(w + ": nothing is left to see", PaintLab.apart(old, x.shot(r)) == 0, "\(PaintLab.apart(old, x.shot(r)))") }
  for b in Blend.groups.flatMap({ $0 }) where b.id > 1 { try tried("blend \(b.name)", a, same: true) { try s.change([(a, [.look(.blend(b.id))])]) }; try tried("paint \(b.name)", a, same: true) { try s.change([(a, [.paint(.fills, .blend(0, b.id))])]) } }
  try tried("multiplied", a) { try s.change([(a, [.look(.blend(3))])]) }; try tried("shadow multiplied", a, same: true) { try s.change([(a, [.effect(.blend(0, 3))])]) }
  for (k, w) in [(1, "inside"), (2, "outside")] { try tried("stroke \(w)", a, same: Int(a.p.strokeAlign ?? 0) == k) { try s.change([(a, [.look(.side(k))])]) } }; try tried("dashes", a) { try s.change([(a, [.look(.dash([10, 10]))])]) }; try x.set(a, .look(.dash([10, 14]))); try tried("round dashes", a) { try s.change([(a, [.shape(.dashCap(1))])]) }; try x.set(a, .look(.dash([])))
  try tried("round corners", a) { try s.change([(a, [.look(.side(2)), .shape(.join(2))])]) }; for k in LineCap.allCases where k != .none { try tried("end \(k.title)", v, same: k == .square) { try s.change([(v, [.line(.caps(start: nil, end: k.rawValue))])]) } }
  for k in [0, 7, 2, 3, 6, 8] { try tried("effect \(k)", a) { try s.change([(a, [.effect(.kind(0, k))])]) } }
  for q in Rough.shapes.dropFirst() { try tried("width \(q.name)", v) { try s.change([(v, [.shape(.rough(.widths(q.stops)))])]) } }; for k in Scene.ownBrushes.indices { try tried("brush \(k)", v, makes: true) { try s.paint([v], brush: nil, own: k) } }
}

/// Resizing a layer around its picture: what was seen of the picture stays where it was, to the pixel.
private func resizedPictures(_ x: PaintLab) throws {
  let s = x.s, w = 160, h = 80; var d = [UInt8](repeating: 255, count: w * h * 4); for y in 0..<h { for q in 0..<w { let i = (y * w + q) * 4; d[i] = UInt8(q * 255 / w); d[i + 1] = UInt8(y * 255 / h); d[i + 2] = (q / 8 + y / 8) % 2 == 0 ? 40 : 200 } }
  let im = d.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()! }
  let png = NSMutableData(), to = CGImageDestinationCreateWithData(png, "public.png" as CFString, 1, nil)!; CGImageDestinationAddImage(to, im, nil); CGImageDestinationFinalize(to); let photo = try Photo(png as Data, name: "Colors")
  func put(_ at: CGPoint, _ size: CGSize, _ more: Edit..., in home: Node? = nil) throws -> Node { let n = try s.place([photo], at: at, in: home ?? x.page, x.g.archive).1[0]; _ = try s.change([(n, [.look(.locked(false)), .resize(size)] + more)]); return n }
  func look(_ n: Node) -> String { "\(n.p.size!) \(n.p.transform!) \(n.p.fills!.map { "\($0.scaleMode) \($0.transform)" })" }
  /// The part of the page both boxes share, a little inside, before and after.
  func still(_ w: String, _ n: Node, _ q: CGRect, inset: CGFloat = 3, within: Int = 6) throws { let f = n.pageFrame, both = f.intersection(q).insetBy(dx: inset, dy: inset).integral, old = x.shot(both, 2); try x.whole(w, n, look) { try s.resizeCropping(n, to: q) }
    let g = n.pageFrame; x.check(w + ": the box as dragged", abs(g.minX - q.minX) + abs(g.minY - q.minY) + abs(g.width - q.width) + abs(g.height - q.height) < 0.05, "\(g) \(q)"); x.check(w + ": a crop now", n.p.fills![0].scaleMode == 0); x.check(w + ": the picture stays", PaintLab.apart(old, x.shot(both, 2)) <= within, "\(PaintLab.apart(old, x.shot(both, 2)))") }
  var y: CGFloat = 4000
  for (name, more) in [("filled", []), ("fitted", [Edit.look(.picture(.fills, 0, .mode(1)))]), ("cropped", [Edit.look(.picture(.fills, 0, .crop(CGAffineTransform(a: 0.5, b: 0, c: 0, d: 0.6, tx: 0.2, ty: 0.1))))])] {
    for (part, q) in [("smaller", CGRect(x: 30, y: 25, width: 60, height: 50)), ("one corner", CGRect(x: 0, y: 0, width: 80, height: 70)), ("one side", CGRect(x: 40, y: 0, width: 80, height: 100)), ("larger", CGRect(x: -20, y: -10, width: 170, height: 140))] {
      let n = try put(CGPoint(x: 100, y: y), CGSize(width: 120, height: 100)); if let e = more.first { try x.set(n, e) }; let f = n.pageFrame; try still("\(name), \(part)", n, q.offsetBy(dx: f.minX, dy: f.minY)); y += 200 } }
  // Twice in a row, turned, and mirrored.
  let t = try put(CGPoint(x: 500, y: 4100), CGSize(width: 120, height: 100)), tf = t.pageFrame; try still("first", t, tf.insetBy(dx: 10, dy: 20)); try still("and again", t, tf.insetBy(dx: 25, dy: 25).offsetBy(dx: 5, dy: 0)); try still("and back", t, tf)
  let u = try put(CGPoint(x: 500, y: 4400), CGSize(width: 120, height: 100)); _ = try s.change(s.turned([u], by: .pi / 2, about: CGPoint(x: 500, y: 4400))); let uf = u.pageFrame
  let before = x.shot(uf.insetBy(dx: 8, dy: 8).integral, 2), st = try s.resizeCropping(u, to: uf.offsetBy(dx: 6, dy: 4)); x.check("turned and only moved: the picture stays", PaintLab.apart(before, x.shot(uf.insetBy(dx: 8, dy: 8).integral, 2)) <= 6, "\(PaintLab.apart(before, x.shot(uf.insetBy(dx: 8, dy: 8).integral, 2)))"); _ = s.revert(st, x.g.archive)
  // In auto layout the layer keeps its place, and shows the part that was dragged open.
  let row = try x.box(CGRect(x: 700, y: 4000, width: 400, height: 200), [1, 1, 1], type: "FRAME"); _ = try s.change([(row, [.flow(.start)])]); let k = try put(CGPoint(x: 800, y: 4100), CGSize(width: 120, height: 100), in: row), kf = k.pageFrame, part = x.shot(CGRect(x: kf.minX + 40, y: kf.minY + 5, width: 70, height: 90).integral, 2)
  _ = try s.resizeCropping(k, to: CGRect(x: kf.minX + 30, y: kf.minY, width: 90, height: 100)); let kn = k.pageFrame; x.check("in auto layout: the size", abs(kn.width - 90) < 0.05, "\(kn)"); x.check("in auto layout: the part", PaintLab.apart(part, x.shot(CGRect(x: kn.minX + 10, y: kn.minY + 5, width: 70, height: 90).integral, 2)) <= 6, "\(PaintLab.apart(part, x.shot(CGRect(x: kn.minX + 10, y: kn.minY + 5, width: 70, height: 90).integral, 2)))")
  // What isn't cropped
  let tile = try put(CGPoint(x: 1300, y: 4100), CGSize(width: 120, height: 100), .look(.picture(.fills, 0, .mode(3)))); x.check("tiles are not cropped", !s.canCrop(tile)); let plain = try x.box(CGRect(x: 1500, y: 4000, width: 50, height: 50), [1, 0, 0]); x.check("nor a color", !s.canCrop(plain)); x.refused("cropping a color") { _ = try s.resizeCropping(plain, to: plain.pageFrame.insetBy(dx: 5, dy: 5)) }
  let hidden = try put(CGPoint(x: 1300, y: 4400), CGSize(width: 120, height: 100)); try x.set(hidden, .paint(.fills, .visible(0, false))); x.check("nor a hidden picture", !s.canCrop(hidden))
  let mine = look(t), rect = t.pageFrame.insetBy(dx: 8, dy: 8).integral, seen = x.shot(rect, 2); try x.again { e, p in let n = p.children.first { $0.pageFrame == t.pageFrame }; x.check("a crop is kept", n.map(look) == mine, n.map(look) ?? "gone"); x.check("and looks the same", PaintLab.apart(seen, x.shot(rect, 2, e, p)) <= 1) }
}
