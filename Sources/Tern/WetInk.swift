import AppKit
import FigCodec

/// The line the pencil or the brush paints while it moves, as it will look once it is let go of: the same fitting, the same brush, and chance that starts from the same number.
/// It is worked out beside the main thread, always for the newest state only.
final class WetInk {
  /// Holds the line, painted with a color or as a picture when it has a gradient.
  let layer = CALayer(); private let flat = CAShapeLayer(), toned = CALayer(); private(set) var seed: UInt64 = 1, sketch: StrokeLook?; private var look: StrokeLook?, shade: Paint?, painter: Painter?, turn = 0, busy = false, wanted = false
  /// For tests: how long the slowest state took to work out, how long the main thread was busy with it at most, and with putting the last line in the file, on the clock and in work alone.
  static var slowest = 0.0, held = 0.0, landing = 0.0, work = 0.0
  init() {
    flat.fillRule = .nonZero; flat.strokeColor = nil; toned.contentsGravity = .resize
    for l in [flat, toned, layer] { l.actions = Dictionary(uniqueKeysWithValues: ["path", "hidden", "contents", "fillColor", "mask", "position", "bounds", "sublayers"].map { ($0, NSNull()) }) }; layer.addSublayer(flat); layer.addSublayer(toned) }
  /// Where the line shows in the view. Nothing before there is one.
  var area: CGRect? { flat.path?.boundingBoxOfPath ?? (toned.contents == nil ? nil : toned.frame) }
  /// Whether the last state took so long that the line shouldn't be made ready on the main thread.
  private(set) var heavy = false
  var shows: Bool { look != nil && area != nil }

  func begin(_ p: PointEditor) {
    wipe(); guard let g = p.editor.engine else { return }; seed = UInt64(UInt32.random(in: 1...UInt32.max)); Self.slowest = 0; Self.held = 0; let l = PenStroke.look(p.tool.kind, in: g), c = NSColor(l.color ?? p.ink(g)).withAlphaComponent(l.opacity)
    let ink = p.ink(g), (s, f) = g.sync { (g.scene.sketch(l, seed: seed), try? g.scene.looseFill(of: l, ink: ink).paint) }; guard s.weight > 0, l.opacity > 0 else { return }
    sketch = s; heavy = false; look = s; shade = f.flatMap { $0.isGradient ? $0 : nil }; painter = shade == nil ? nil : Painter(g.scene, g.archive); flat.fillColor = c.seen(in: Desk.profile(of: p.canvas)).cgColor
    // A frame that cuts off what is in it does so already now, also one with nothing in it yet.
    if ["FRAME", "SYMBOL"].contains(p.home.p.type ?? ""), p.home.p.noClip != true, !p.home.isGroup { let m = CAShapeLayer(); var t = p.home.toPage.concatenating(Self.view(p)); m.path = CGPath(rect: CGRect(origin: .zero, size: p.home.p.size ?? .zero), transform: &t); layer.mask = m } }
  private static func view(_ p: PointEditor) -> CGAffineTransform { CGAffineTransform(translationX: -p.canvas.origin.x, y: -p.canvas.origin.y).concatenating(.init(scaleX: p.canvas.zoom, y: p.canvas.zoom)) }
  /// The line has grown.
  func follow(_ p: PointEditor) {
    guard let ink = look else { return }; if busy { wanted = true; return }; let runs = p.runs, forces = p.forces, feels = p.tool == .pencil && (ink.rough == nil || ink.rough!.hasWidths), at = turn, zoom = p.canvas.zoom, home = p.home.toPage, shade = shade, painter = painter, fine = p.window?.backingScaleFactor ?? 2, seen = p.bounds
    guard runs.reduce(0, { $0 + $1.points.count }) > 1 else { return }; var t = home.concatenating(Self.view(p)); busy = true; wanted = false
    p.side.async { let t0 = CACurrentMediaTime(), one = CGSize(width: 1, height: 1); var ink = ink; if feels { let w = PointEditor.felt(runs, forces); if !w.isEmpty { ink = ink.wide(w) } }
      // Worked out as the layer it will be, so that a gradient lies as it will.
      var net = Network(hand: runs, zoom: zoom); net.transform(home.inverted()); let own = net.stroke(one, ink), path = own.flatMap { $0.copy(using: &t) }; var picture: (CGImage, CGRect)?
      if let shade, let painter, let own, let path { let l = net.lines(one, StrokeLook()).boundingBoxOfPath, b = path.boundingBoxOfPath.intersection(seen).insetBy(dx: -1, dy: -1).integral
        if !b.isNull, b.width > 0, b.height > 0 { var back = CGAffineTransform(translationX: -l.minX, y: -l.minY); let to = CGAffineTransform(translationX: l.minX, y: l.minY).concatenating(t).concatenating(.init(translationX: -b.minX, y: -b.minY)).concatenating(.init(scaleX: fine, y: fine))
          if let q = own.copy(using: &back), let i = painter.ink(q, shade, size: l.size, to, pixels: CGSize(width: b.width * fine, height: b.height * fine)) { picture = (i, b) } } }
      let ms = (CACurrentMediaTime() - t0) * 1000, plain = shade == nil, made = picture
      DispatchQueue.main.async { [weak self, weak p] in guard let self else { return }; busy = false; guard at == turn, let p else { return }; let t1 = CACurrentMediaTime(), was = shows
        CATransaction.begin(); CATransaction.setDisableActions(true); if plain { flat.path = path } else if let made { toned.contents = made.0; toned.frame = made.1 }; CATransaction.commit(); if !was { p.next.path = nil }; heavy = ms > 3; Self.slowest = max(Self.slowest, ms); Self.held = max(Self.held, (CACurrentMediaTime() - t1) * 1000); if wanted { follow(p) } } } }
  func wipe() { turn += 1; look = nil; sketch = nil; shade = nil; painter = nil; flat.path = nil; toned.contents = nil; layer.mask = nil; wanted = false }
  /// The line is in the file now. This one stays until the canvas shows that.
  func dry(_ p: PointEditor) {
    turn += 1; look = nil; wanted = false; let at = turn; var left = 40
    func wait(_ p: PointEditor) { guard turn == at else { return }; left -= 1; if left < 0 || left < 38 && p.canvas.idle { wipe(); return }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.012) { [weak p] in if let p { wait(p) } } }
    wait(p) }
}
/// A line that was let go of, with the work that makes it ready for the file, and the widths it would have without the pressure of a pen.
final class FreeLine: @unchecked Sendable {
  private let make: () -> (DrawnLine, [[CGFloat]]?)?; private(set) var made: (DrawnLine, [[CGFloat]]?)??
  init(_ f: @escaping () -> (DrawnLine, [[CGFloat]]?)?) { make = f }
  func run() { made = .some(make()) }
}
