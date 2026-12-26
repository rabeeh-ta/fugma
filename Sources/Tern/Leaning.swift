import AppKit
import FigCodec

/// The box of one layer that is turned or flipped, or lies in something that is. It stands as the layer does, and its squares pull along the layer's own sides.
struct Slant: Equatable {
  /// From the layer to the page.
  var to: CGAffineTransform, box: CGRect
  /// How much larger a length is on the page.
  var large: CGFloat { max(hypot(to.a, to.b), 1e-6) }
  var corners: [CGPoint] { [CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY), CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.minX, y: box.maxY)].map { $0.applying(to) } }
  func at(_ g: CGPoint) -> CGPoint { CGPoint(x: box.minX + box.width * g.x, y: box.minY + box.height * g.y).applying(to) }
  /// The direction on the page of something that points this way in the layer.
  func way(_ v: CGPoint) -> CGPoint { CGPoint(x: to.a * v.x + to.c * v.y, y: to.b * v.x + to.d * v.y) }
  /// A distance on the page, along the layer's own sides.
  func own(_ v: CGPoint) -> CGPoint { var t = to; t.tx = 0; t.ty = 0; return v.applying(t.inverted()) }
}

extension Canvas {
  /// The slanted box of what is selected, or nil where the box stands straight.
  var slant: Slant? {
    if let l = arranger.leaning { return l }; guard ghost == nil, marked.isEmpty, selection.count == 1, let n = selection.first, let z = n.p.size, n.p.type != "SECTION" else { return nil }
    let t = n.toPage; guard !Scene.straight(t), abs(t.a * t.d - t.b * t.c) > 1e-9 else { return nil }; return Slant(to: t, box: CGRect(origin: .zero, size: z)) }
  /// A single line has only its two ends.
  var isRule: Bool { selection.count == 1 && selection[0].p.type == "LINE" }
  /// The outline of a layer's own box on screen, as the layer stands.
  func edge(_ n: Node) -> CGPath { let t = n.toPage; guard !Scene.straight(t), let z = n.p.size else { return CGPath(rect: screen(n.pageFrame), transform: nil) }; let p = CGMutablePath(); p.addLines(between: Slant(to: t, box: CGRect(origin: .zero, size: z)).corners.map(spot)); p.closeSubpath(); return p }
  private func spot(_ p: CGPoint) -> CGPoint { screen(CGRect(origin: p, size: .zero)).origin }
  /// The outline of the box and its squares, on screen.
  func draw(_ s: Slant, _ lines: CGMutablePath, _ knobs: CGMutablePath?) {
    lines.addLines(between: s.corners.map(spot)); lines.closeSubpath(); guard let knobs else { return }; let l = s.large * zoom, x = s.way(CGPoint(x: 1, y: 0)), a = atan2(x.y, x.x)
    for g in grips(CGRect(x: 0, y: 0, width: s.box.width * l, height: s.box.height * l)) { let q = spot(s.at(g)); knobs.addRect(CGRect(x: -3.5, y: -3.5, width: 7, height: 7), transform: CGAffineTransform(translationX: q.x, y: q.y).rotated(by: a)) } }
  /// The box and a point of the page as they are on screen, laid straight.
  func laid(_ s: Slant, _ p: CGPoint) -> (CGRect, CGPoint) { let l = s.large * zoom, q = p.applying(s.to.inverted()); return (CGRect(x: 0, y: 0, width: s.box.width * l, height: s.box.height * l), CGPoint(x: (q.x - s.box.minX) * l, y: (q.y - s.box.minY) * l)) }
}

extension Arranger {
  /// The slanted box while one of its squares is dragged: where it goes, in the measure the layer had at the start.
  func lean(_ grip: CGPoint, _ d: CGPoint, _ keys: NSEvent.ModifierFlags, from s: Slant) -> Slant {
    let f = s.box, v = s.own(d); free(keys); var r = f; func side(_ x: CGFloat) -> CGFloat { max(1, landsWhole ? x.rounded() : (x * 100).rounded() / 100) }
    if grip.x != 0.5 { r.size.width = side(f.width + (grip.x == 0 ? -v.x : v.x)); if grip.x == 0 { r.origin.x = f.maxX - r.width } }
    if grip.y != 0.5, f.height > 0 { r.size.height = side(f.height + (grip.y == 0 ? -v.y : v.y)); if grip.y == 0 { r.origin.y = f.maxY - r.height } }
    if let q = even(r, f, grip, keys.contains(.shift)) { r = q }
    r = keys.contains(.option) ? held(fromMiddle(r, f), f, CGPoint(x: 0.5, y: 0.5)) : held(r, f, grip); return Slant(to: s.to, box: r) }
  /// Which way the pointer's arrows go for a square or side of a slanted box: 1 to 9, as in a grid of three by three.
  func pointer(_ g: CGPoint, _ s: Slant) -> Int {
    let v = s.way(CGPoint(x: (g.x - 0.5) * max(s.box.width, 1), y: (g.y - 0.5) * max(s.box.height, 1))), straight = g.x == 0.5 || g.y == 0.5, w = straight ? s.way(CGPoint(x: g.x - 0.5, y: g.y - 0.5)) : v
    let k = Int((atan2(w.y, w.x) / (.pi / 4)).rounded()), ways: [(Int, Int)] = [(2, 1), (2, 2), (1, 2), (0, 2), (0, 1), (0, 0), (1, 0), (2, 0)], q = ways[((k % 8) + 8) % 8]; return 1 + q.0 + q.1 * 3 }
}

extension Editor {
  /// What a layer becomes when its own box goes from one place to another.
  func leaning(_ n: Node, _ a: Slant, _ b: Slant) -> (Engine) throws -> Step {
    let still = canvas.arranger.staying; return { [unowned self] g in
      if still, g.scene.canCrop(n) { return try g.scene.resizeCropping(n, own: b.box) }
      let o = CGPoint(x: b.box.minX, y: b.box.minY).applying(b.to), was = CGPoint(x: a.box.minX, y: a.box.minY).applying(a.to), dx = o.x - was.x, dy = o.y - was.y
      return try g.scene.change([(n, (g.scene.seated(n) || dx == 0 && dy == 0 ? [] : [moved(n, dx, dy)]) + sides(n, b.box.size))]) } }
  func wireLeaning() {
    canvas.arranger.onLean = { [weak self] a, b, done in
      guard let self, let n = picked.first, picked.count == 1 else { return }; guard let b, b != a else { hands.stop(); return }
      if canvas.arranger.scaling { if done, let w = Arranger.scale(a.box, b.box) { scaler.run(w.k, w.about.applying(a.to)) }; return }
      let f = leaning(n, a, b); if done { act { g in (try f(g), nil) } } else { hands.attempt([n], f) } } }
}
