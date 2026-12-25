import Foundation
import CoreGraphics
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
    let was = look(n), st = try f(), now = look(n); check(w + ": changes something", now != was, now); check(w + ": as written", try! look(s.layer(n.index)) == now)
    let back: Step = s.revert(st, g.archive), old = look(n); check(w + ": one undo", old == was, "\(old) not \(was)"); _ = s.revert(back, g.archive); check(w + ": done again", look(n) == now, look(n)) }
  /// The design saved and opened again.
  func again(_ f: (Engine, Node) throws -> Void) throws { try s.export(from: g.archive, to: out); let e = try Engine(out), p = try e.scene.page(0); e.scene.shown = p; try f(e, p); e.stop() }
}

/// figtool folder effectmore : noise and texture with a width and a height.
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
  return x.done("more of effects")
}
