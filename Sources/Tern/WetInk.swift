import AppKit
import FigCodec

/// The line the pencil or the brush paints while it moves, as it will look once it is let go of: the same fitting, the same brush, and chance that starts from the same number.
/// It is worked out beside the main thread, always for the newest state only.
final class WetInk {
  let layer = CAShapeLayer(); private(set) var seed: UInt64 = 1, sketch: StrokeLook?; private var look: StrokeLook?, turn = 0, busy = false, wanted = false
  /// For tests: how long the slowest state took to work out, how long the main thread was busy with it at most, and with putting the last line in the file, on the clock and in work alone.
  static var slowest = 0.0, held = 0.0, landing = 0.0, work = 0.0
  init() { layer.fillRule = .nonZero; layer.strokeColor = nil; layer.actions = ["path": NSNull(), "hidden": NSNull(), "contents": NSNull(), "fillColor": NSNull(), "mask": NSNull()] }
  /// Whether the last state took so long that the line shouldn't be made ready on the main thread.
  private(set) var heavy = false
  var shows: Bool { look != nil && layer.path != nil }

  func begin(_ p: PointEditor) {
    wipe(); guard let g = p.editor.engine else { return }; seed = UInt64(UInt32.random(in: 1...UInt32.max)); Self.slowest = 0; Self.held = 0; let l = PenStroke.look(p.tool.kind, in: g), c = NSColor(l.color ?? p.ink(g)).withAlphaComponent(l.opacity)
    let (s, k) = g.sync { () -> (StrokeLook, CGFloat) in let t = p.home.toPage; return (g.scene.sketch(l, seed: seed), sqrt(abs(t.a * t.d - t.b * t.c))) }; guard s.weight > 0, l.opacity > 0 else { return }
    sketch = s; heavy = false; var big = s; big.weight *= k; big.dash = s.dash.map { $0 * k }; look = big; layer.fillColor = c.seen(in: Desk.profile(of: p.canvas)).cgColor
    // A frame that cuts off what is in it does so already now, also one with nothing in it yet.
    if ["FRAME", "SYMBOL"].contains(p.home.p.type ?? ""), p.home.p.noClip != true, !p.home.isGroup { let m = CAShapeLayer(); var t = p.home.toPage.concatenating(Self.view(p)); m.path = CGPath(rect: CGRect(origin: .zero, size: p.home.p.size ?? .zero), transform: &t); layer.mask = m } }
  private static func view(_ p: PointEditor) -> CGAffineTransform { CGAffineTransform(translationX: -p.canvas.origin.x, y: -p.canvas.origin.y).concatenating(.init(scaleX: p.canvas.zoom, y: p.canvas.zoom)) }
  /// The line has grown.
  func follow(_ p: PointEditor) {
    guard let ink = look else { return }; if busy { wanted = true; return }; let runs = p.runs, forces = p.forces, feels = p.tool == .pencil && (ink.rough == nil || ink.rough!.hasWidths), at = turn, zoom = p.canvas.zoom; var t = Self.view(p); guard runs.reduce(0, { $0 + $1.points.count }) > 1 else { return }; busy = true; wanted = false
    p.side.async { let t0 = CACurrentMediaTime(), one = CGSize(width: 1, height: 1); var ink = ink; if feels { let w = PointEditor.felt(runs, forces); if !w.isEmpty { ink = ink.wide(w) } }
      let path = Network(hand: runs, zoom: zoom).stroke(one, ink).flatMap { $0.copy(using: &t) }, ms = (CACurrentMediaTime() - t0) * 1000
      DispatchQueue.main.async { [weak self, weak p] in guard let self else { return }; busy = false; guard at == turn, let p else { return }; let t1 = CACurrentMediaTime(), was = shows; layer.path = path; if !was { p.next.path = nil }; heavy = ms > 3; Self.slowest = max(Self.slowest, ms); Self.held = max(Self.held, (CACurrentMediaTime() - t1) * 1000); if wanted { follow(p) } } } }
  func wipe() { turn += 1; look = nil; sketch = nil; layer.path = nil; layer.mask = nil; wanted = false }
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
