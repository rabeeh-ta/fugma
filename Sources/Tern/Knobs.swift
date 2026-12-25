import AppKit
import FigCodec

/// Points on the canvas that can be dragged: where a gradient runs, its colours, the two ends of a line, and what a shape is made of.
/// Lies over the design and lets every press through that is not on a point.
final class Knobs: NSView {
  struct Dot { enum Shape { case end, side, start, colour(NSColor, Bool) }; var at: CGPoint, shape: Shape, help: String }
  /// Points and the lines between them, on the page.
  var dots: () -> [Dot] = { [] }, lines: () -> [(CGPoint, CGPoint)] = { [] }
  /// A point moved to a place on the page. `done` comes once, at the end; nil means the drag was called off.
  var drag: (Int, CGPoint, NSEvent.ModifierFlags, _ done: Bool) -> Void = { _, _, _, _ in }, cancel: () -> Void = {}, add: ((CGPoint) -> Bool)?
  /// Where the pointer has to be for the points to show. Without it they always do.
  var inside: ((CGPoint) -> Bool)?
  private unowned let canvas: Canvas; private var held: Int?, moved = false, from = CGPoint.zero, pointer: CGPoint?, near: Int?
  private var shown: Bool { held != nil || inside.map { f in pointer.map(f) ?? false } ?? true }
  /// The points that are there now. For tests.
  var live: [Dot] { shown ? dots() : [] }
  /// The pointer is at a place on the page, or gone. True while it is on a point.
  @discardableResult func point(_ p: CGPoint?) -> Bool {
    guard held == nil else { return true }; let was = shown, old = near; pointer = p; near = p.flatMap { usable && shown ? dot(spot($0)) : nil }; if shown != was || near != old { needsDisplay = true }; return near != nil }
  /// The drag turned out to be about another point than the one that was pressed.
  func took(_ i: Int) { if held != nil { held = i } }
  init(_ c: Canvas) { canvas = c; super.init(frame: c.bounds); autoresizingMask = [.width, .height]; c.addSubview(self); c.knobs = self }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  func clear() { dots = { [] }; lines = { [] }; add = nil; inside = nil; held = nil; near = nil; needsDisplay = true }
  private func spot(_ p: CGPoint) -> CGPoint { canvas.screen(CGRect(origin: p, size: .zero)).origin }
  private var usable: Bool { canvas.shape == nil && !canvas.hand && canvas.only == nil && !canvas.texting && canvas.ghost == nil && !canvas.arranger.scaling }
  private func dot(_ p: NSPoint) -> Int? { let l = dots(); return l.indices.map { ($0, hypot(spot(l[$0].at).x - p.x, spot(l[$0].at).y - p.y)) }.filter { $0.1 < 10 }.min { $0.1 < $1.1 }?.0 }
  override func hitTest(_ p: NSPoint) -> NSView? { let q = convert(p, from: superview); return usable && (held != nil || shown(at: q) && dot(q) != nil) ? self : nil }
  private func shown(at q: NSPoint) -> Bool { inside.map { $0(canvas.pagePoint(convert(q, to: nil))) } ?? true }
  private func page(_ e: NSEvent) -> CGPoint { canvas.pagePoint(e) }
  override func mouseDown(with e: NSEvent) { held = dot(convert(e.locationInWindow, from: nil)); moved = false; from = e.locationInWindow; window?.makeFirstResponder(canvas); if let h = held { drag(h, page(e), [.function], false) } }
  override func mouseDragged(with e: NSEvent) {
    guard let h = held else { return }; if !moved, hypot(e.locationInWindow.x - from.x, e.locationInWindow.y - from.y) < 2 { return }
    moved = true; drag(h, page(e), e.modifierFlags.intersection([.shift, .option]), false); needsDisplay = true }
  override func mouseUp(with e: NSEvent) { guard let h = held else { return }; held = nil; if moved { drag(h, page(e), e.modifierFlags.intersection([.shift, .option]), true) } else { cancel() }; needsDisplay = true }
  /// Escape during a drag puts everything back.
  func stop() -> Bool { guard held != nil else { return false }; held = nil; cancel(); needsDisplay = true; return true }
  override func draw(_ r: NSRect) {
    guard usable || held != nil else { return }; let l = live; guard !l.isEmpty else { return }
    let p = NSBezierPath(); for (a, b) in lines() { p.move(to: spot(a)); p.line(to: spot(b)) }
    NSColor.black.withAlphaComponent(0.35).setStroke(); p.lineWidth = 3; p.stroke(); NSColor.white.setStroke(); p.lineWidth = 1.5; p.stroke()
    for d in l { let c = spot(d.at)
      switch d.shape {
      case .end: ring(NSBezierPath(ovalIn: NSRect(x: c.x - 5, y: c.y - 5, width: 10, height: 10)), .white, UI.accent, 2)
      case .side: ring(NSBezierPath(ovalIn: NSRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)), .white, UI.accent, 1.5)
      case .start: ring(NSBezierPath(ovalIn: NSRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)), .white, UI.accent, 1.5); UI.accent.setFill(); NSBezierPath(ovalIn: NSRect(x: c.x - 1.5, y: c.y - 1.5, width: 3, height: 3)).fill()
      case .colour(let col, let on): let q = NSRect(x: c.x - 8, y: c.y - 8, width: 16, height: 16), o = NSBezierPath(roundedRect: q, xRadius: 5, yRadius: 5)
        ring(o, .white, on ? UI.accent : NSColor.black.withAlphaComponent(0.35), on ? 2 : 1); let i = NSBezierPath(roundedRect: q.insetBy(dx: 3, dy: 3), xRadius: 3, yRadius: 3); Checker.draw(under: col, i, q); col.seen.setFill(); i.fill() } }
    if inside != nil, let i = held ?? near, l.indices.contains(i) { say(l[i].help, beside: spot(l[i].at)) }
  }
  /// What the point under the pointer stands for, and its value.
  private func say(_ s: String, beside c: CGPoint) {
    let t = NSAttributedString(string: s, attributes: [.font: UI.font(11, .semibold), .foregroundColor: NSColor.white]), w = ceil(t.size().width) + 10; var r = NSRect(x: (c.x + 12).rounded(), y: (c.y + 8).rounded(), width: w, height: 18)
    if r.maxX > bounds.maxX { r.origin.x = c.x - 12 - w }; if r.maxY > bounds.maxY { r.origin.y = c.y - 26 }; Look.mark.setFill(); NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4).fill(); t.draw(at: NSPoint(x: r.minX + 5, y: r.minY + ((18 - t.size().height) / 2).rounded())) }
  private func ring(_ p: NSBezierPath, _ fill: NSColor, _ edge: NSColor, _ w: CGFloat) { fill.setFill(); p.fill(); edge.setStroke(); p.lineWidth = w; p.stroke() }
}

extension Editor {
  /// Turns a direction to the nearest eighth of a circle.
  static func straight(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
    let d = CGPoint(x: b.x - a.x, y: b.y - a.y), t = (atan2(d.y, d.x) / (.pi / 4)).rounded() * .pi / 4, l = d.x * cos(t) + d.y * sin(t)
    return CGPoint(x: a.x + l * cos(t), y: a.y + l * sin(t)) }
  /// Handles for what is being edited: the open gradient, or else the ends of a selected line.
  func showKnobs() {
    tracks.refresh()
    hands.handles.refresh(); let k = work.knobs ?? { let k = Knobs(canvas); work.knobs = k; return k }(); k.clear()
    guard picked.count == 1, let n = canvas.selected else { return }; if n.insideInstance { if work.open == nil { shapeKnobs(k, n) }; return }
    if let o = work.open, paints(n, o.list).indices.contains(o.at), paints(n, o.list)[o.at].type == 5 { return }
    if let o = work.open, paints(n, o.list).indices.contains(o.at), paints(n, o.list)[o.at].isGradient { gradientKnobs(k, n, o.list, o.at) } else if blurKnobs(k, n) {} else if n.p.type == "LINE" { lineKnobs(k, n) } else if n.p.type == "ELLIPSE" { arcKnobs(k, n) } else { shapeKnobs(k, n) }
  }
  func paints(_ n: Node, _ l: PaintList) -> [Paint] { (l == .fills ? n.p.fills : n.p.strokes) ?? [] }

  private func gradientKnobs(_ k: Knobs, _ n: Node, _ list: PaintList, _ i: Int) {
    let size = n.p.size ?? .zero, w = max(size.width, 0.001), h = max(size.height, 0.001)
    func paint() -> Paint { let p = paints(n, list); return p.indices.contains(i) ? p[i] : Paint() }
    func page(_ u: CGPoint) -> CGPoint { CGPoint(x: u.x * w, y: u.y * h).applying(n.toPage) }
    func unit(_ p: CGPoint) -> CGPoint { let q = p.applying(n.toPage.inverted()); return CGPoint(x: q.x / w, y: q.y / h) }
    let first = paint(), type = first.type, wide = type != 1, ends = wide ? 3 : 2; var hold = CGPoint.zero
    /// A colour sits a little beside the line, so it never covers an end.
    func spots(_ p: Paint) -> [CGPoint] {
      let g = GradientLine(p), a = page(g.from), b = page(g.to), l = max(hypot(b.x - a.x, b.y - a.y), 0.001), off = 16 / canvas.zoom, side = CGPoint(x: (b.y - a.y) / l * off, y: -(b.x - a.x) / l * off)
      return p.stops.map { s in type == 3 ? { let c = page(g.from), t = s.1 * 2 * .pi, u = CGPoint(x: g.from.x + (g.to.x - g.from.x) * cos(t) + (g.side.x - g.from.x) * sin(t), y: g.from.y + (g.to.y - g.from.y) * cos(t) + (g.side.y - g.from.y) * sin(t)), q = page(u), m = max(hypot(q.x - c.x, q.y - c.y), 0.001)
        return CGPoint(x: q.x + (q.x - c.x) / m * off, y: q.y + (q.y - c.y) / m * off) }() : CGPoint(x: a.x + (b.x - a.x) * s.1 + side.x, y: a.y + (b.y - a.y) * s.1 + side.y) } }
    k.lines = { let g = GradientLine(paint()); return [(page(g.from), page(g.to))] + (wide ? [(page(g.from), page(g.side))] : []) }
    k.dots = { [unowned self] in let p = paint(), g = GradientLine(p)
      return [.init(at: page(g.from), shape: .end, help: "Start"), .init(at: page(g.to), shape: .end, help: "End")] + (wide ? [.init(at: page(g.side), shape: .side, help: "Width")] : [])
        + zip(spots(p), p.stops).enumerated().map { .init(at: $1.0, shape: .colour(NSColor($1.1.0), $0 == self.work.stop), help: "Color") } }
    k.cancel = { [unowned self] in endTrial(); showKnobs() }
    k.drag = { [unowned self] d, at, keys, done in
      // The point keeps its distance from the pointer, so a press never makes it jump.
      if keys.contains(.function) { let l = k.dots(); hold = CGPoint(x: l[d].at.x - at.x, y: l[d].at.y - at.y); if d >= ends { work.stop = d - ends; work.bar?.at = work.stop; work.showStop?() }; return }
      let p = CGPoint(x: at.x + hold.x, y: at.y + hold.y), edit: Edit
      if d >= ends {
        var s = first.stops; let g = GradientLine(first), a = page(g.from), b = page(g.to); guard s.indices.contains(d - ends) else { return }
        if type == 3 { let u = p.applying(n.toPage.inverted()), v = CGPoint(x: u.x / w, y: u.y / h).applying(first.transform); let t = atan2(v.y - 0.5, v.x - 0.5) / (2 * .pi); s[d - ends].1 = t < 0 ? t + 1 : t }
        else { let l = pow(b.x - a.x, 2) + pow(b.y - a.y, 2); s[d - ends].1 = l > 0 ? min(max(((p.x - a.x) * (b.x - a.x) + (p.y - a.y) * (b.y - a.y)) / l, 0), 1) : 0 }
        if done { setStops(n, list, i, s); return }; edit = .paint(list, .stops(i, s))
      } else {
        var g = GradientLine(first)
        if d == 0 { if wide { let q = unit(p), m = CGPoint(x: q.x - g.from.x, y: q.y - g.from.y); g.from = q; g.to.x += m.x; g.to.y += m.y; g.side.x += m.x; g.side.y += m.y } else { g.turn(size, from: unit(keys.contains(.shift) ? Self.straight(page(g.to), p) : p)) } }
        else if d == 1 { g.turn(size, to: unit(keys.contains(.shift) ? Self.straight(page(g.from), p) : p)) } else { g.side = unit(p) }
        guard let t = g.transform(type) else { if done { endTrial() }; return }
        if done { apply(n, .paint(list, .transform(i, t))); return }; edit = .paint(list, .transform(i, t))
      }
      tryOut(n, [edit]); k.needsDisplay = true
    }
  }
  /// Colours always go to the file from start to end. The chosen one stays chosen.
  func setStops(_ n: Node, _ list: PaintList, _ i: Int, _ s: [([CGFloat], CGFloat)]) {
    let order = s.indices.sorted { (s[$0].1, $0) < (s[$1].1, $1) }; work.stop = order.firstIndex(of: work.stop) ?? 0; if let c = PaintWindow.current, let w = c.seat.loose { w.change(.stops(0, order.map { s[$0] })); c.picker.back(); return }; apply(n, .paint(list, .stops(i, order.map { s[$0] }))) }

  private func lineKnobs(_ k: Knobs, _ n: Node) {
    guard engine?.scene.obstacle(n) == nil else { return }; let up = n.parent?.toPage ?? .identity, first = Scene.ends(n)
    k.dots = { let e = Scene.ends(n); return [.init(at: e.0.applying(up), shape: .end, help: "Start"), .init(at: e.1.applying(up), shape: .end, help: "End")] }
    k.cancel = { [unowned self] in endTrial(); showKnobs() }
    k.drag = { [unowned self] d, at, keys, done in
      if keys.contains(.function) { return }
      let other = (d == 0 ? first.1 : first.0).applying(up), p = (keys.contains(.shift) ? Self.straight(other, at) : at).applying(up.inverted()), e = Edit.line(.ends(d == 0 ? p : first.0, d == 0 ? first.1 : p))
      if done { apply(n, e) } else { tryOut(n, [e]); canvas.drawSelection() } }
  }
}
extension NSColor {
  convenience init(_ c: [CGFloat]) { self.init(srgbRed: c[0], green: c[1], blue: c[2], alpha: c.count > 3 ? c[3] : 1) }
  var parts: [CGFloat] { let c = usingColorSpace(.sRGB) ?? .black; return [c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent] }
}
