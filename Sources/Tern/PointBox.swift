import AppKit
import FigCodec

/// The box around several chosen points. Its squares and sides stretch them, a drag just outside a corner turns them, and their handles go along.
extension PointEditor {
  enum BoxSpot: Equatable { case size(CGPoint), turn }
  /// A drag at the box: what was pressed, the box as it was and as it is, and how far Space has carried it.
  struct Haul { let spot: BoxSpot, box: CGRect; var now: CGRect, turned: CGFloat = 0, carried = CGPoint.zero, carrying = false, lined = false }
  /// The box stands a little outside the points, so that those on its corners can still be taken hold of.
  private static let room: CGFloat = 8

  /// The box around the chosen points, on the page. None for a single place.
  private var chosenBox: CGRect? {
    guard chosenCount > 1, node != nil, tool == .move || tool == .lasso else { return nil }; var r = CGRect.null; each { if let b = shape.net.box(of: chosen, toPage) { r = r.isNull ? b : CGRect(x: min(r.minX, b.minX), y: min(r.minY, b.minY), width: max(r.maxX, b.maxX) - min(r.minX, b.minX), height: max(r.maxY, b.maxY) - min(r.minY, b.minY)) } }
    return r.isNull || max(r.width, r.height) * canvas.zoom < 4 ? nil : r }
  private func framed(_ b: CGRect) -> CGRect { canvas.screen(b).insetBy(dx: -Self.room, dy: -Self.room) }
  private func flat(_ b: CGRect) -> (x: Bool, y: Bool) { (b.width * canvas.zoom < 0.01, b.height * canvas.zoom < 0.01) }
  /// Points in one line have squares only at the two ends of it: there is nothing to stretch the other way.
  private func grips(_ b: CGRect) -> [CGPoint] { let f = flat(b); return f.x ? [CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1)] : f.y ? [CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5)] : canvas.grips(framed(b)) }

  /// What a press at a place would do to the box. Whatever of the shape lies nearer goes first.
  func boxSpot(at p: CGPoint) -> BoxSpot? {
    guard grab == nil, !bends, tool != .paint, tool != .erase, let b = chosenBox else { return nil }; let r = framed(b), q = inView(p); guard r.insetBy(dx: -20, dy: -20).contains(q) else { return nil }
    func away(_ g: CGPoint) -> CGFloat { hypot(q.x - r.minX - r.width * g.x, q.y - r.minY - r.height * g.y) }; func off(_ c: CGPoint) -> CGFloat { hypot(q.x - c.x, q.y - c.y) }
    let i = point(at: p), h = handle(at: p), near = min(i.map { off(spot(shape.net.points[$0].at)) } ?? .infinity, h.map { h in let s = shape.net.pieces[h.piece]; return off(spot(shape.net.points[h.starts ? s.a : s.b].at + shape.net.handle(h.piece, h.starts))) } ?? .infinity)
    if let g = grips(b).map({ ($0, away($0)) }).filter({ $0.1 < 8 && $0.1 < near }).min(by: { $0.1 < $1.1 }) { return .size(g.0) }
    guard i == nil, h == nil, shape.net.nearest(own(p), within: 6 * unit) == nil else { return nil }; let f = flat(b)
    if let g = canvas.side(r, q) { return g.x == 0.5 ? f.y ? nil : .size(g) : f.x ? nil : .size(g) }
    guard !r.insetBy(dx: -4, dy: -4).contains(q), max(r.width, r.height) > 20 else { return nil }
    return [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 1)].contains { let d = away($0); return d >= 7 && d < 20 } ? .turn : nil }
  /// The pointer over a square, a side or just outside a corner looks as it does around a layer.
  func boxCursor() {
    guard grab == nil else { return }; var k = 0
    if let v = spotted, !canvas.hand, !canvas.space, let b = boxSpot(at: onPage(v)) { switch b { case .size(let g): k = 1 + Int(g.x * 2) + Int(g.y * 2) * 3; case .turn: k = 20 } }
    guard k != over else { return }; over = k; if k > 0 { Arranger.cursor(k).set() } else { (bends ? Self.bending : tool == .cut ? Self.scissors : tool == .lasso ? NSCursor.crosshair : .arrow).set() } }

  func showBox() {
    let l = CGMutablePath(), k = CGMutablePath(); defer { boxLine.path = l; squares.path = k }; let b: CGRect; var a: CGFloat = 0
    if let h = haul { b = h.now; a = h.turned } else { if let g = grab { guard case .points = g else { return } }; guard !bends, let c = chosenBox else { return }; b = c }
    let r = framed(b), t = BoxPull.turned(a, about: CGPoint(x: r.midX, y: r.midY)); l.addRect(r, transform: t)
    for g in grips(b) { k.addRect(CGRect(x: r.minX + r.width * g.x - 3.5, y: r.minY + r.height * g.y - 3.5, width: 7, height: 7), transform: t) } }

  // MARK: Dragging

  func take(_ s: BoxSpot) { guard let b = chosenBox else { return }; haul = Haul(spot: s, box: b, now: b); grab = .boxed; each { hold(chosen) }; show() }
  /// Space takes the points along with the pointer, until it is let go. Then the drag goes on as before.
  func carry(_ on: Bool) { haul?.carrying = on }
  func carry(from a: CGPoint?, to p: CGPoint) { guard haul?.carrying == true, let a else { return }; haul!.carried.x += p.x - a.x; haul!.carried.y += p.y - a.y }
  func pullBox(_ p: CGPoint, _ f: NSEvent.ModifierFlags) {
    guard var h = haul else { return }; if !h.lined { collect(moving: true); h.lined = true }; guides = []
    let free = f.contains(.control), shift = f.contains(.shift), b = h.box, c = free ? h.carried : CGPoint(x: h.carried.x.rounded(), y: h.carried.y.rounded()), q = CGPoint(x: p.x - h.carried.x, y: p.y - h.carried.y); var t: CGAffineTransform
    switch h.spot {
    case .turn: let m = CGPoint(x: b.midX, y: b.midY); h.turned = BoxPull.turn(about: m, from: start, to: q, steps: shift); t = BoxPull.turned(h.turned, about: m); h.now = b.offsetBy(dx: c.x, dy: c.y)
    case .size(let g):
      var to = CGPoint(x: b.minX + b.width * g.x + q.x - start.x, y: b.minY + b.height * g.y + q.y - start.y)
      if shift { if !free { to = CGPoint(x: to.x.rounded(), y: to.y.rounded()) } } else { let s = snap(CGPoint(x: to.x + c.x, y: to.y + c.y), f); to = CGPoint(x: s.x - c.x, y: s.y - c.y)
        // A side only lines up the way it moves.
        guides = guides.filter { g.x != 0.5 && $0.0.x == $0.1.x || g.y != 0.5 && $0.0.y == $0.1.y }.map { l in g.x == 0.5 ? (l.0, CGPoint(x: b.midX + c.x, y: l.1.y)) : g.y == 0.5 ? (l.0, CGPoint(x: l.1.x, y: b.midY + c.y)) : l } }
      t = BoxPull.stretch(b, g, to: to, even: shift, middle: f.contains(.option)); h.now = b.applying(t).offsetBy(dx: c.x, dy: c.y) }
    t = t.concatenating(CGAffineTransform(translationX: c.x, y: c.y)); each { back(); for i in chosen { shape.net.points[i] = base.net.points[i] }; shape.net.transform(chosen, by: toPage.concatenating(t).concatenating(toOwn)) }; haul = h }

  /// What was typed for points in different places, such as "Mixed + 10": worked out for each of them.
  func place(each g: (Double) -> Double, across: Bool) {
    guard chosenCount > 0 else { return }
    // Points of several shapes are counted from what holds the first of these, or each would mean something else.
    if parts.lazy.filter({ !$0.chosen.isEmpty }).count > 1 { let up = home.toPage, down = up.inverted()
      each { for i in chosen { var q = page(shape.net.points[i].at).applying(down); if across { q.x = CGFloat(g(Double(q.x))) } else { q.y = CGFloat(g(Double(q.y))) }; shape.net.points[i].at = own(q.applying(up)) } }; still.path = nil; commit(); return }
    if let i = parts.firstIndex(where: { !$0.chosen.isEmpty }) { active = i }; change { n in for i in self.chosen { if across { n.points[i].at.x = Float(g(Double(n.points[i].at.x))) } else { n.points[i].at.y = Float(g(Double(n.points[i].at.y))) } } }; commit() }
}
