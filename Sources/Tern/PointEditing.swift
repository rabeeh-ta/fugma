import AppKit
import FigCodec
import simd

/// The points of one shape, over the design. While it is open it takes every press on the canvas: to choose and move points and handles,
/// and with the pen and the pencil to draw new ones. The layer below shows each change as it will look; the file only gets it on release.
final class PointEditor: NSView {
  enum Tool { case move, pen, pencil, lasso, bend, cut
    /// Draws something new. The others work on what is there.
    var draws: Bool { self == .pen || self == .pencil } }
  typealias V = SIMD2<Float>
  struct Handle: Equatable { var piece: Int, starts: Bool }
  enum Grab { case points, handle(Handle), handles, box, pull(Int, Handle?), draw, lasso, curl(Int), bow(Int, Float), boxed, slice }
  unowned let editor: Editor; var canvas: Canvas { editor.canvas }
  /// The layer being changed. None before the first line of a new one is drawn.
  private(set) var node: Node?; private(set) var home: Node, pressed: CGPoint?; weak var host: NSStackView?
  private(set) var tool: Tool { didSet { if tool != oldValue { from = nil; pulled = .zero; pointer = nil; target = nil; show(); retarget(); if editor.points === self { editor.vectorBar.follow(self) }; window?.invalidateCursorRects(for: self) } } }
  /// Another tool. What is half done with the old one is finished or put back first, since it would end with the wrong one.
  func take(_ t: Tool) { guard t != tool else { return }; finish(); cancel(); tool = t }
  var shape = Shape(); private(set) var toPage = CGAffineTransform.identity, toOwn = CGAffineTransform.identity
  var chosen = Set<Int>() { didSet { if chosen != oldValue { picks = [] } } }
  /// Handles that were pressed. Several of them, chosen with Shift, move alike.
  var picks: [Handle] = []
  /// Where the pen goes on from, and the handle the next line starts with.
  private(set) var from: Int?; private var pulled = V.zero, pointer: CGPoint?, target: Int?
  var grab: Grab?, start = CGPoint.zero, base = Shape(), before = Set<Int>(), moved = false, onClick: (() -> Void)?; private var busy = false, forward = false
  /// What Escape goes back to in the middle of a drag: everything as it was before the press.
  private var pressedOn: (shape: Shape, chosen: Set<Int>, picks: [Handle], from: Int?, pulled: V)?
  /// The line of the pencil, in parts that are free or straight; what the lasso has gone around; the sides of a point that handles are pulled out to.
  private var runs: [(points: [CGPoint], straight: Bool)] = []; var lasso: Lasso?, sides: [(piece: Int, starts: Bool, side: Float)] = []
  var keys: NSEvent.ModifierFlags = [] { didSet { if keys.contains(.command) != oldValue.contains(.command) { if editor.points === self { editor.vectorBar.follow(self) }; window?.invalidateCursorRects(for: self) } } }
  /// Where the pointer is, in the view, and the keys that are held with it.
  var spotted: CGPoint?, aimed: Aim?, used = false; private var last: CGPoint?, watch: Any?
  private var xs: [(Float, CGPoint)] = [], ys: [(Float, CGPoint)] = []; var guides: [(CGPoint, CGPoint)] = []
  /// Nothing was collected yet to line up with.
  var unlined: Bool { xs.isEmpty }
  let still = CAShapeLayer(), stillDots = CAShapeLayer(), line = CAShapeLayer(), dots = CAShapeLayer(), full = CAShapeLayer(), arms = CAShapeLayer(), ends = CAShapeLayer(), next = CAShapeLayer(), mark = CAShapeLayer(), band = CAShapeLayer()
  /// The line or point the Bend tool would take hold of, and the distances that show with Option.
  let hot = CAShapeLayer(), gauge = PointGauge()
  /// The box around several chosen points with its squares, a drag at it, and the shape of the pointer over it.
  let boxLine = CAShapeLayer(), squares = CAShapeLayer(); var haul: Haul?, over = 0
  /// For tests: how long the slowest step of a drag took on the main thread, and what the work beside it took.
  static var slowest = 0.0, aside = 0.0, steps = 0

  init(_ e: Editor, _ n: Node?, in home: Node, _ t: Tool) {
    editor = e; node = n; self.home = home; tool = t; super.init(frame: e.canvas.bounds); autoresizingMask = [.width, .height]; wantsLayer = true; layerContentsRedrawPolicy = .onSetNeedsDisplay
    for l in [still, line, hot, arms, next, band, boxLine, squares, stillDots, dots, full, ends, mark] { l.fillColor = nil; l.actions = ["path": NSNull(), "hidden": NSNull(), "contents": NSNull()]; layer!.addSublayer(l) }
    layer!.addSublayer(gauge); e.canvas.pointing = true; e.canvas.onSpaceUp = { [weak self] in self?.carry(false) }
    colour(); e.canvas.addSubview(self); setAccessibilityElement(true); setAccessibilityRole(.layoutArea); setAccessibilityLabel("Points")
    addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    // The canvas has the keyboard, so keys that are only held are looked at here.
    watch = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] e in if let self, e.window === self.window, pane === Desk.front { self.held(e.modifierFlags) }; return e }; load() }
  required init?(coder: NSCoder) { nil }
  private func colour() {
    let a = Look.mark.cgColor, w = NSColor.white.cgColor
    for l in [still, line] { l.strokeColor = a; l.lineWidth = 1.2 }; for l in [stillDots, dots] { l.fillColor = w; l.strokeColor = a; l.lineWidth = 1.2 }
    full.fillColor = a; full.strokeColor = w; full.lineWidth = 1.2; arms.strokeColor = Look.mark.withAlphaComponent(0.7).cgColor; arms.lineWidth = 1; ends.fillColor = w; ends.strokeColor = a; ends.lineWidth = 1.2
    boxLine.strokeColor = a; boxLine.lineWidth = 1; squares.fillColor = w; squares.strokeColor = a; squares.lineWidth = 1
    next.strokeColor = a; next.lineWidth = 1.2; hot.strokeColor = a; hot.lineWidth = 2.5; hot.lineCap = .round; mark.strokeColor = Arranger.tint; mark.lineWidth = 1; band.fillColor = Look.mark.withAlphaComponent(0.1).cgColor; band.strokeColor = a; band.lineWidth = 1 }
  override var isFlipped: Bool { true }
  override var wantsUpdateLayer: Bool { true }
  override func updateLayer() { still.path = nil; show(); retarget() }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  /// Keys with Command would go to the menus, where Undo or Delete would work on what is just being changed. They wait until the button is let go.
  override func performKeyEquivalent(with e: NSEvent) -> Bool { grab != nil || super.performKeyEquivalent(with: e) }
  override func resetCursorRects() { if canvas.hand { addCursorRect(bounds, cursor: .openHand) } else if bends { addCursorRect(bounds, cursor: Self.bending) } else if samples { addCursorRect(bounds, cursor: Self.dropper) } else if tool == .cut { addCursorRect(bounds, cursor: Self.scissors) } else if tool != .move { addCursorRect(bounds, cursor: .crosshair) } }

  // MARK: Reading

  /// Reads the points again, after anything changed them.
  func load() {
    if let n = node, let g = editor.engine, let s = g.sync({ try? g.scene.points(of: n) }) { shape = s; toPage = n.toPage } else { shape = Shape(); shape.look.weight = 1; toPage = home.toPage }
    toOwn = abs(toPage.a * toPage.d - toPage.b * toPage.c) > 1e-12 ? toPage.inverted() : .identity
    chosen = chosen.filter { $0 < shape.net.points.count }; if let f = from, f >= shape.net.points.count || node == nil { from = nil }; if from == nil { pulled = .zero }
    picks = picks.filter { shape.net.pieces.indices.contains($0.piece) && shape.net.handle($0.piece, $0.starts) != .zero }
    pressedOn = nil; xs = []; ys = []; base = shape; still.path = nil; show(); retarget() }
  /// The selection changed, or an action was undone. False when these points are no longer what is being looked at.
  func follow(_ n: Node?) -> Bool {
    if busy { return true }; cancel()
    if let n, n === node { load(); return true }
    let there = node.map { k in k.parent?.children.contains { $0 === k } ?? false } ?? false
    if !there, let n, editor.hasPoints(n), editor.picked.count == 1 { node = n; load(); return true }
    if tool.draws, n == nil || node == nil { node = nil; chosen = []; from = nil; load(); return n == nil }
    return false }

  func own(_ p: CGPoint) -> V { let q = p.applying(toOwn); return V(Float(q.x), Float(q.y)) }
  func page(_ v: V) -> CGPoint { CGPoint(x: CGFloat(v.x), y: CGFloat(v.y)).applying(toPage) }
  func spot(_ v: V) -> CGPoint { let p = page(v); return CGPoint(x: (p.x - canvas.origin.x) * canvas.zoom, y: (p.y - canvas.origin.y) * canvas.zoom) }
  /// One point of the view, measured in the layer's units.
  var unit: Float { Float(1 / canvas.zoom / max(sqrt(abs(toPage.a * toPage.d - toPage.b * toPage.c)), 1e-9)) }
  func point(at p: CGPoint, _ reach: CGFloat = 8, but: Int? = nil) -> Int? {
    let q = own(p), r = Float(reach) * unit; var best: Int?, least = r * r
    // An end is easier to hit than a point in the middle of something.
    for (i, v) in shape.net.points.enumerated() where i != but { let d = simd_length_squared(v.at - q); if d < least { least = d; best = i } }; return best }
  /// Handles that show: those of the chosen points, and the ones facing them.
  private func handles() -> [(h: Handle, at: V, root: V)] {
    guard !chosen.isEmpty, chosen.count <= 60 else { return [] }; var out: [(Handle, V, V)] = []; let net = shape.net
    for (i, s) in net.pieces.enumerated() where !s.isStraight && (chosen.contains(s.a) || chosen.contains(s.b)) { let a = net.points[s.a].at, b = net.points[s.b].at
      if s.out != .zero { out.append((Handle(piece: i, starts: true), a + s.out, a)) }; if s.into != .zero { out.append((Handle(piece: i, starts: false), b + s.into, b)) } }
    return out }

  /// The handle under a place, the one on top when several lie there.
  func handle(at p: CGPoint) -> Handle? { let q = inView(p); return handles().last { let r = spot($0.at); return hypot(r.x - q.x, r.y - q.y) < 7 }?.h }
  /// Between places on the page and in the view.
  func inView(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - canvas.origin.x) * canvas.zoom, y: (p.y - canvas.origin.y) * canvas.zoom) }
  func onPage(_ v: CGPoint) -> CGPoint { CGPoint(x: canvas.origin.x + v.x / canvas.zoom, y: canvas.origin.y + v.y / canvas.zoom) }

  // MARK: Showing

  /// From the points straight to the view. Worked out once for all of them: a large shape has thousands.
  var sight: CGAffineTransform { let z = canvas.zoom, o = canvas.origin; return toPage.concatenating(CGAffineTransform(a: z, b: 0, c: 0, d: z, tx: -o.x * z, ty: -o.y * z)) }
  func curve(_ i: Int, _ p: CGMutablePath, _ seen: CGRect? = nil) { curve(shape.net, i, p, seen, sight) }
  private func curve(_ net: Network, _ i: Int, _ p: CGMutablePath, _ seen: CGRect?, _ t: CGAffineTransform) {
    func spot(_ v: V) -> CGPoint { CGPoint(x: t.a * CGFloat(v.x) + t.c * CGFloat(v.y) + t.tx, y: t.b * CGFloat(v.x) + t.d * CGFloat(v.y) + t.ty) }
    let s = net.pieces[i], a = net.points[s.a].at, b = net.points[s.b].at, x = spot(a), y = spot(b)
    if s.isStraight { if let seen, max(x.x, y.x) < seen.minX || min(x.x, y.x) > seen.maxX || max(x.y, y.y) < seen.minY || min(x.y, y.y) > seen.maxY { return }; p.move(to: x); p.addLine(to: y); return }
    let c = spot(a + s.out), d = spot(b + s.into); if let seen, max(x.x, y.x, c.x, d.x) < seen.minX || min(x.x, y.x, c.x, d.x) > seen.maxX || max(x.y, y.y, c.y, d.y) < seen.minY || min(x.y, y.y, c.y, d.y) > seen.maxY { return }
    p.move(to: x); p.addCurve(to: y, control1: c, control2: d) }
  /// Pieces and points a drag changes. Everything else is drawn once and stays.
  private(set) var live: (pieces: [Int], points: [Int])?
  func hold(_ points: Set<Int>) { live = (shape.net.pieces.indices.filter { points.contains(shape.net.pieces[$0].a) || points.contains(shape.net.pieces[$0].b) }, Array(points)); still.path = nil }
  func show() {
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    let seen = bounds.insetBy(dx: -8, dy: -8), net = shape.net; layer?.isHidden = canvas.only != nil
    let many = net.points.count > 1500, r: CGFloat = many ? 2.5 : 3.5, t = sight
    func add(_ i: Int, _ p: CGMutablePath, _ r: CGFloat) { let c = CGPoint(x: CGFloat(net.points[i].at.x), y: CGFloat(net.points[i].at.y)).applying(t); if seen.contains(c) { many ? p.addRect(CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)) : p.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)) } }
    if still.path == nil {
      let l = CGMutablePath(), d = CGMutablePath(), out = Set(live?.pieces ?? []), away = Set(live?.points ?? [])
      for i in net.pieces.indices where !out.contains(i) { curve(net, i, l, seen, t) }; for i in net.points.indices where !chosen.contains(i) && !away.contains(i) { add(i, d, r) }; still.path = l; stillDots.path = d }
    let l = CGMutablePath(), d = CGMutablePath(), f = CGMutablePath(); if let v = live { for i in v.pieces { curve(net, i, l, seen, t) }; for i in v.points where !chosen.contains(i) { add(i, d, r) } }
    for i in chosen { add(i, f, r + 0.5) }; line.path = l; dots.path = d; defer { full.path = f }
    let a = CGMutablePath(), e = CGMutablePath(); if !tool.draws || grab != nil || bends { for h in handles() { let x = spot(h.root), y = spot(h.at), on = picks.contains(h.h); a.move(to: x); a.addLine(to: y); (on ? f : e).addEllipse(in: CGRect(x: y.x - 3, y: y.y - 3, width: 6, height: 6).insetBy(dx: on ? -0.5 : 0, dy: on ? -0.5 : 0)) } }
    // What the next press of the pen will draw.
    let n = CGMutablePath(); if tool == .pen, let k = from, grab == nil || pulled != .zero {
      let p = net.points[k].at, x = spot(p); if pulled != .zero { let y = spot(p + pulled); a.move(to: x); a.addLine(to: y); e.addEllipse(in: CGRect(x: y.x - 3, y: y.y - 3, width: 6, height: 6)) }
      if grab == nil, let q = pointer { let y = spot(target.map { net.points[$0].at } ?? own(q)); n.move(to: x); if pulled == .zero { n.addLine(to: y) } else { n.addCurve(to: y, control1: spot(p + pulled), control2: y) } } }
    if case .draw? = grab { for q in runs where q.points.count > 1 { n.addLines(between: q.points.map(inView)) } }
    if tool == .pen, grab == nil, let t = target { let c = spot(net.points[t].at); n.addEllipse(in: CGRect(x: c.x - 7, y: c.y - 7, width: 14, height: 14)) }
    arms.path = a; ends.path = e; next.path = n; showBox()
    let m = CGMutablePath(); for g in guides { m.move(to: canvas.screen(CGRect(origin: g.0, size: .zero)).origin); m.addLine(to: canvas.screen(CGRect(origin: g.1, size: .zero)).origin) }; mark.path = m
  }

  // MARK: Lining up

  func collect(without: Set<Int>) {
    xs = []; ys = []; guard shape.net.points.count < 20_000 else { return }
    for (i, p) in shape.net.points.enumerated() where !without.contains(i) { let q = page(p.at); xs.append((Float(q.x), q)); ys.append((Float(q.y), q)) }; xs.sort { $0.0 < $1.0 }; ys.sort { $0.0 < $1.0 } }
  private func near(_ l: [(Float, CGPoint)], _ v: CGFloat, _ reach: CGFloat) -> CGPoint? {
    var lo = 0, hi = l.count; let t = Float(v); while lo < hi { let m = (lo + hi) / 2; if l[m].0 < t { lo = m + 1 } else { hi = m } }
    let c = [lo - 1, lo].filter { l.indices.contains($0) }.min { abs(l[$0].0 - t) < abs(l[$1].0 - t) }; return c.flatMap { abs(CGFloat(l[$0].0) - v) <= reach ? l[$0].1 : nil } }
  /// A place that lines up with other points, or else on whole numbers. Close up the steps get finer.
  func snap(_ p: CGPoint, _ f: NSEvent.ModifierFlags) -> CGPoint {
    guides = []; if f.contains(.control) { return p }; let r = 6 / canvas.zoom, grid: CGFloat = canvas.zoom >= 16 ? 0.1 : canvas.zoom >= 6 ? 0.5 : 1; var q = CGPoint(x: (p.x / grid).rounded() * grid, y: (p.y / grid).rounded() * grid)
    guard Prefs.snapsPoints else { return q }; if let x = near(xs, p.x, r) { q.x = x.x }; if let y = near(ys, p.y, r) { q.y = y.y }
    if let x = near(xs, p.x, r) { guides.append((x, q)) }; if let y = near(ys, p.y, r) { guides.append((y, q)) }; return q }

  // MARK: Pointer

  override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(canvas); if canvas.hand || canvas.space { forward = true; canvas.mouseDown(with: e); return }; down(canvas.pagePoint(e), e.modifierFlags, e.clickCount) }
  override func mouseDragged(with e: NSEvent) { if forward { canvas.mouseDragged(with: e); return }; dragged(canvas.pagePoint(e), e.modifierFlags) }
  override func mouseUp(with e: NSEvent) { if forward { forward = false; canvas.mouseUp(with: e); return }; up(canvas.pagePoint(e), e.modifierFlags) }
  override func mouseMoved(with e: NSEvent) { hover(canvas.pagePoint(e), e.modifierFlags) }
  override func rightMouseDown(with e: NSEvent) { let p = canvas.pagePoint(e); if let i = point(at: p), !chosen.contains(i) { chosen = [i]; tell() }; ContextMenu.show(entries(), at: e, in: self) }

  override func mouseExited(with e: NSEvent) { spotted = nil; retarget() }

  func hover(_ p: CGPoint, _ f: NSEvent.ModifierFlags) {
    spotted = inView(p); keys = f; retarget(); guard tool == .pen else { return }; if xs.isEmpty { collect(without: []) }
    if aimed != nil { target = nil; pointer = nil; show(); return }     // what would bend shows instead of the next line
    target = point(at: p, but: nil).flatMap { $0 == from ? nil : from != nil || shape.net.isEnd($0) ? $0 : nil }; pointer = target != nil ? p : aim(p, f); show() }
  /// A key that is held was pressed or let go, with the pointer where it was.
  func held(_ f: NSEvent.ModifierFlags) {
    guard f != keys else { return }; if grab != nil { keys = f; if moved, let p = last { dragged(p, f) }; return }
    if tool == .pen, let v = spotted { hover(onPage(v), f) } else { keys = f; retarget() } }
  /// Where the pen puts a point: in line with others, or with Shift in one of eight directions from the last.
  func aim(_ p: CGPoint, _ f: NSEvent.ModifierFlags) -> CGPoint { if f.contains(.shift), let k = from { guides = []; return Editor.straight(page(shape.net.points[k].at), p) }; return snap(p, f) }

  func down(_ p: CGPoint, _ f: NSEvent.ModifierFlags, _ clicks: Int = 1) {
    if grab != nil { up(last ?? p, keys) }; if tool == .pencil, f.contains(.command) { finish(); keys = f; sample(at: p); return }
    finish(); settle(at: p); start = p; last = p; spotted = inView(p); keys = f; base = shape; before = chosen; pressedOn = (shape, chosen, picks, from, pulled); moved = false; onClick = nil; free = []; sides = []; guides = []; Self.slowest = 0; Self.steps = 0; defer { retarget() }
    // The second press of a double-click that has just opened this shape still belongs to the first.
    let first = !used; used = true; if first, clicks > 1, f.contains(.command) { return }
    if let b = boxSpot(at: p) { take(b); return }
    switch tool {
    case .pencil: grab = .draw; runs = [([p], f.contains(.shift))]; return
    case .pen: if bends, let h = handle(at: p) { press(h, f); return }; if bends, bend(at: p) || from == nil && openOther(at: p) { return }; press(p, f); return
    case .lasso where !f.contains(.command): beginLasso(p, f); return
    case .cut where !f.contains(.command): grab = .slice; return
    case .move, .lasso, .bend, .cut: break }
    if let h = handle(at: p) { press(h, f); return }
    if bends { if bend(at: p) || f.contains(.command) && openOther(at: p) { return }; if tool == .move { grab = .box } else if !f.contains(.command) { choose([]) }; return }
    if let i = point(at: p) {
      if clicks == 2 { toggle(i); return }
      if f.contains(.shift) { if chosen.contains(i) { onClick = { [unowned self] in chosen.remove(i) } } else { chosen.insert(i) } } else if chosen.contains(i) { onClick = { [unowned self] in chosen = [i] } } else { chosen = [i] }
      grab = .points; tell(); return }
    if let s = shape.net.nearest(own(p), within: 6 * unit) {
      // The middle of a line gives a new point, anywhere else on it takes hold of the line.
      if abs(s.t - 0.5) < 0.08 || f.contains(.option) { var i = 0; change { i = $0.split(s.piece, f.contains(.option) ? s.t : 0.5) }; shape.net.points[i].style = 0; base = shape; chosen = [i]; added = true } else { let q = shape.net.pieces[s.piece]; chosen = (f.contains(.shift) ? chosen : []).union([q.a, q.b]) }
      grab = .points; tell(); return }
    if f.contains(.option), !f.contains(.shift), chosen.count == 1, let k = chosen.first { grab = .box; onClick = { [unowned self] in add(at: p, from: k, f) }; return }
    if clicks == 2 { editor.leavePoints(); return }
    grab = .box; if !f.contains(.shift) { chosen = [] }; tell() }
  private var added = false
  func ways(_ p: Int) -> [Int] { shape.net.pieces.flatMap { $0.a == p ? [$0.b] : $0.b == p ? [$0.a] : [] } }

  func dragged(_ p: CGPoint, _ f: NSEvent.ModifierFlags) {
    carry(from: last, to: p); guard let grab else { return }; last = p; spotted = inView(p); keys = f; if !moved { guard hypot(p.x - start.x, p.y - start.y) * canvas.zoom >= 2 else { return }; if case .points = grab { collect(without: chosen); hold(chosen) } else if case .handle = grab { collect(without: []) }; moved = true }
    let t0 = CACurrentMediaTime(); defer { let t = (CACurrentMediaTime() - t0) * 1000; Self.slowest = max(Self.slowest, t); Self.steps += 1 }
    switch grab {
    case .points:
      // The point nearest to the press leads: it lines up, and the others keep their distance from it.
      let lead = chosen.min { simd_length(base.net.points[$0].at - own(start)) < simd_length(base.net.points[$1].at - own(start)) }; guard let lead else { return }
      let at = page(base.net.points[lead].at); var to = CGPoint(x: at.x + p.x - start.x, y: at.y + p.y - start.y); if f.contains(.shift) { guides = []; to = Editor.straight(at, to) } else { to = snap(to, f) }
      let d = own(to) - base.net.points[lead].at; for i in chosen { shape.net.points[i].at = base.net.points[i].at + d }
    case .handle(let h):
      let s = base.net.pieces[h.piece], k = h.starts ? s.a : s.b, root = base.net.points[k].at; guides = []; let q = f.contains(.shift) ? Editor.straight(page(root), p) : p
      shape.net.turn(h.piece, h.starts, to: own(q) - root, mirror: f.contains(.option) ? 0 : tied(k)); free = f.contains(.option) ? [k] : []
    case .pull(let i, let h):
      let q = f.contains(.shift) ? Editor.straight(page(shape.net.points[i].at), p) : p, v = own(q) - shape.net.points[i].at; pulled = v
      if let h { shape.net.turn(h.piece, h.starts, to: f.contains(.option) ? shape.net.handle(h.piece, h.starts) : -v, mirror: 0) }
    case .handles: moveHandles(p, f)
    case .boxed: pullBox(p, f)
    case .curl(let i): curl(i, p, f)
    case .bow(let i, let t): bow(i, t, p, f)
    case .box:
      let r = CGRect(x: min(start.x, p.x), y: min(start.y, p.y), width: abs(p.x - start.x), height: abs(p.y - start.y)); band.path = CGPath(rect: canvas.screen(r), transform: nil)
      let got = Set(shape.net.points.indices.filter { r.contains(page(shape.net.points[$0].at)) }), new = f.contains(.shift) ? before.symmetricDifference(got) : got; if new != chosen { chosen = new; still.path = nil; show() }; return
    case .lasso: goAround(p, f); return
    case .slice: slice(p, f); return
    case .draw: draw(p, f.contains(.shift)); return }
    show(); preview() }
  /// Points whose handles were moved apart. They no longer mirror each other.
  var free = Set<Int>()
  func tied(_ p: Int) -> Int { shape.mirror(of: p) }

  func up(_ p: CGPoint, _ f: NSEvent.ModifierFlags) {
    guard let g = grab else { return }; if case .draw = g, moved, runs.last?.straight == true { draw(p, true) }; grab = nil; live = nil; lasso = nil; haul = nil; keys = f; defer { retarget() }; guides = []; band.path = nil; still.path = nil
    switch g {
    case .points:
      if !moved { onClick?(); onClick = nil; if added { added = false; commit() } else { show(); tell() }; return }; added = false
      // An end that lands on another end joins it.
      if chosen.count == 1, let i = chosen.first, shape.net.isEnd(i), let j = shape.net.points.indices.first(where: { $0 != i && simd_length(shape.net.points[$0].at - shape.net.points[i].at) < 0.5 * unit }), shape.net.isEnd(j) { shape.net.join(i, to: j); chosen = [j > i ? j - 1 : j] }
      commit()
    case .handle, .handles: if !moved { onClick?(); onClick = nil; show(); return }; loosen(); commit()
    case .pull(let i, _): if moved, pulled != .zero { mirror([i], f.contains(.option) ? 0 : 2) }; ended()
    case .boxed: if moved { commit() } else { show() }
    case .curl(let i): if moved { mirror([i], sides.count == 2 && !f.contains(.option) ? 2 : 0); commit() } else { toggle(i) }
    case .bow(let i, _): if moved { loosen(); commit() } else { soften(i) }
    case .box, .lasso: if !moved, let f = onClick { onClick = nil; f(); return }; show(); tell()
    case .draw: drawn()
    case .slice: if moved { sliced(p, f) } else { breakLine(at: start) } }
  }

  // MARK: Pen and pencil

  /// A new shape goes where it begins: into the frame under the pointer, or on the page beside it.
  private func settle(at p: CGPoint) {
    guard tool == .pencil || (tool == .pen && node == nil && shape.net.points.isEmpty) else { return }
    guard let n = canvas.container(p) else { return }; pressed = p; guard n !== home else { return }
    home = n; if node == nil { load() } }
  private func press(_ p: CGPoint, _ f: NSEvent.ModifierFlags) {
    let hit = point(at: p); if xs.isEmpty { collect(without: []) }; closes = false
    if let q = hit, let k = from {
      if q == k { pulled = .zero; from = nil; from = k; show(); return }     // pressing the last point again takes its handle away
      let i = shape.net.connect(k, q, out: pulled); closes = true; pulled = .zero; from = q; chosen = [q]; grab = .pull(q, Handle(piece: i, starts: false)); hold([k, q]); show(); return }
    if let q = hit { from = q; chosen = [q]; let w = shape.net.ways(q); pulled = w.count == 1 && shape.mirror(of: q) > 0 ? -shape.net.handle(w[0].piece, w[0].starts) : .zero; quiet = true; grab = .pull(q, nil); show(); return }
    if from == nil, let s = shape.net.nearest(own(p), within: 6 * unit) { let i = shape.net.split(s.piece, s.t); chosen = [i]; grab = nil; still.path = nil; commit(); return }
    let at = own(aim(p, f)), n = shape.net.points.count; shape.net.points.append(.init(at: at)); var h: Handle?
    if let k = from { h = Handle(piece: shape.net.connect(k, n, out: pulled), starts: false) }
    pulled = .zero; from = n; chosen = [n]; grab = .pull(n, h); hold(Set([n, from].compactMap { $0 }).union(ways(n))); show() }
  private var closes = false, quiet = false
  private func ended() {
    if closes { from = nil; pulled = .zero; closes = false }
    if quiet { quiet = false; if !moved { show(); return } }
    if shape.net.pieces.isEmpty || shape.net == base.net { show(); return }
    // A first point that waits for its line is not in the file yet.
    commit() }
  /// The pencil goes on. With Shift held one straight line runs from where that began to the pointer.
  private func draw(_ p: CGPoint, _ straight: Bool) {
    guard let l = runs.last, let q = l.points.last else { return }
    if l.straight != straight { if l.points.count == 1 { runs[runs.count - 1].straight = straight } else { runs.append(([q], straight)) } }; let k = runs.count - 1
    if straight { runs[k].points = [runs[k].points[0], p] } else { guard hypot(q.x - p.x, q.y - p.y) * canvas.zoom >= 1.5 else { show(); return }; runs[k].points.append(p) }; show() }
  private func drawn() {
    defer { runs = []; show() }; let all = runs.flatMap(\.points), ruled = runs.contains { $0.straight && $0.points.count > 1 }; guard moved, all.count > (ruled ? 1 : 2) else { return }
    let slack = 1.5 / canvas.zoom, t = home.toPage.inverted(), shut = hypot(all[0].x - all.last!.x, all[0].y - all.last!.y) * canvas.zoom < 10 && (all.count > 12 || ruled && runs.count > 1)
    var net = Network(runs: runs, slack: slack); guard !net.pieces.isEmpty else { return }; if shut, net.pieces.count > 1 { let a = 0, b = net.points.count - 1; net.join(b, to: a) }
    net.transform(t); var s = Shape(); s.net = net; s.look.cap = 1; s.look.join = 2; node = nil; shape = s; toPage = home.toPage; commit() }

  // MARK: Changing

  func change(_ f: (inout Network) -> Void) { f(&shape.net); still.path = nil }
  func mirror(_ l: [Int], _ v: Int) { guard let g = editor.engine else { return }; let need = l.filter { shape.mirror(of: $0) != v }; if !need.isEmpty { try? g.scene.restyle(&shape, need, mirror: v) } }

  private let side = DispatchQueue(label: "points", qos: .userInteractive); private var working = false, wanted: Shape?, ready: (net: Network, made: Settled)?, put: Snapshot?
  /// Shows the layer as it would look. Its outline is worked out beside the main thread, and only for the newest state.
  private func preview() {
    guard node != nil, editor.engine != nil else { return }; wanted = shape; if !working { work() } }
  private func work() {
    guard let s = wanted else { working = false; return }; wanted = nil; working = true
    side.async { let t = CACurrentMediaTime(), made = Settled(s), ms = (CACurrentMediaTime() - t) * 1000
      DispatchQueue.main.async { [weak self] in guard let self else { return }; Self.aside = ms; self.ready = (s.net, made); self.paint(made) } } }
  private func paint(_ m: Settled) {
    guard grab != nil, let n = node, let g = editor.engine else { working = false; wanted = nil; return }
    // One drawing at a time, so the pointer never waits.
    guard canvas.idle else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.008) { [weak self] in guard let self else { return }; if self.wanted != nil { self.work() } else { self.paint(m) } }; return }
    if put == nil { put = g.sync { g.scene.state(n) } }
    let was = editor.area(n); g.preview(n, m, on: (put!.place ?? .identity)); canvas.invalidate([was, editor.area(n)]); work() }
  private func unpaint() { guard let p = put, let n = node, let g = editor.engine else { return }; put = nil; let was = editor.area(n); g.sync { g.scene.restore(n, p) }; canvas.invalidate([was, editor.area(n)]) }

  /// Writes the points to the file, as one step. Big shapes are worked out beside the main thread first.
  func commit() {
    let s = shape; guard !s.net.pieces.isEmpty else { deleteAll(); return }
    if let r = ready, r.net == s.net { write(r.made); return }
    if s.net.points.count < 400 { write(Settled(s)); return }
    late = s; side.async { let m = Settled(s); DispatchQueue.main.async { [weak self] in guard let self, self.late != nil else { return }; self.late = nil; self.write(m) } } }
  private var late: Shape?
  /// For a change that does not come from the points here: the selection it leaves does not close them, and then they are read from the layer again.
  func quietly(_ f: () -> Void) { finish(); busy = true; f(); busy = false }
  func settled(on n: Node) { node = n; load(); tell() }
  /// Anything still being worked out is needed now.
  func finish() { if let s = late { late = nil; write(Settled(s)) } }
  private func write(_ m: Settled) {
    guard let g = editor.engine else { return }; let keep = put; put = nil; busy = true; defer { busy = false; ready = nil; load(); tell() }
    if let p = keep, let n = node { g.sync { g.scene.restore(n, p) } }
    let old = node, home = home; var made: Node?
    let pencil = tool == .pencil, look = PenStroke.look(pencil: pencil), ink = ink(g)
    editor.act { _ in if let n = old { let r = try g.scene.setPoints(n, m); made = r.1; return (r.0, [r.1]) }
      return try g.scene.landed(in: home, at: pressed) { var n: Node!; let s = try g.scene.recorded { n = try g.scene.draw(m, in: home, look: look, ink: ink) }; made = n; return (s, [n]) } }
    if let made { if old == nil { PenStroke.drew(made, g, ink: ink, pencil: pencil) }; node = made } }
  private func deleteAll() { guard let n = node, let g = editor.engine else { return }; unpaint(); busy = true; node = nil; editor.act { _ in (try g.scene.delete([n]), []) }; busy = false; if !tool.draws { editor.leavePoints() } else { load() } }
  /// Puts back what a drag that goes nowhere had changed.
  func cancel() {
    late = nil; guard grab != nil || put != nil else { return }; grab = nil; live = nil; lasso = nil; haul = nil; runs = []; sides = []; free = []; onClick = nil; added = false; closes = false; quiet = false
    if let b = pressedOn { shape = b.shape; chosen = b.chosen; picks = b.picks; from = b.from; pulled = b.pulled } else { shape = base; chosen = chosen.filter { $0 < shape.net.points.count } }
    still.path = nil; band.path = nil; guides = []; unpaint(); show(); retarget() }
  func close() { finish(); cancel(); if let w = watch { NSEvent.removeMonitor(w) }; watch = nil; canvas.hover(nil); canvas.pointing = false; canvas.onSpaceUp = {}; removeFromSuperview() }
  deinit { if let w = watch { NSEvent.removeMonitor(w) } }

  // MARK: Commands

  func straight() { run { $0.bend(self.list, false) } }
  func curved(_ m: Int) { let l = shape.net.sharp(list); if !l.isEmpty { change { $0.bend(l.sorted(), true) } }
    if m > 0 { let all = shape.net.ways(all: list); change { net in for i in list { if let l = all[i], let w = l.first { net.turn(w.piece, w.starts, to: net.handle(w.piece, w.starts), mirror: m, meets: l) } } } }; mirror(list, m); commit() }
  private var list: [Int] { chosen.sorted() }
  private func run(_ f: @escaping (inout Network) -> Void) { finish(); guard !chosen.isEmpty else { return }; change(f); commit() }
  func remove(mend: Bool) { guard !chosen.isEmpty else { return }; let l = chosen; from = nil; chosen = []; change { $0.remove(l, mend: mend) }; commit() }
  /// Two ends become one point when they lie together, or else get a line between them. With nothing chosen the only two ends there are.
  func join() {
    finish(); let e = shape.net.ends, l = chosen.isEmpty ? e : chosen.filter(e.contains); guard l.count == 2, let a = l.min(), let b = l.max() else { editor.say(Refusal("Choose two ends to join")); return }
    if simd_length(shape.net.points[a].at - shape.net.points[b].at) < 1 { change { $0.join(b, to: a) }; chosen = [a] } else { change { $0.connect(a, b) } }; commit() }
  /// Parts the line at a point.
  func open() { guard chosen.count == 1, let i = chosen.first else { editor.say(Refusal("Choose one point to open the line at")); return }; var n: Int?; change { n = $0.cut(i) }; if let n { chosen = [n]; commit() } else { editor.say(Refusal("The line already ends here")) } }
  func radius(_ r: CGFloat) { guard let g = editor.engine, !chosen.isEmpty else { return }; try? g.scene.restyle(&shape, list, radius: max(r, 0)); commit() }
  func place(x: CGFloat? = nil, y: CGFloat? = nil) { guard chosen.count > 0 else { return }; for i in chosen { if let x { shape.net.points[i].at.x = Float(x) }; if let y { shape.net.points[i].at.y = Float(y) } }; still.path = nil; commit() }
  func choose(_ l: Set<Int>) { chosen = l; still.path = nil; show(); tell() }
  /// The place of the chosen points in the layer, when they share one.
  var spotText: (x: Double?, y: Double?) { let l = list.map { shape.net.points[$0].at }; func one(_ v: [Float]) -> Double? { Set(v).count == 1 ? Double(v[0]) : nil }; return (one(l.map(\.x)), one(l.map(\.y))) }
  var kindOfChosen: Int? { let flat = shape.net.sharp(list), k = Set(list.map { i in flat.contains(i) ? 0 : [1, 2, 3][min(shape.mirror(of: i), 2)] }); return k.count == 1 ? k.first : nil }
  private func entries() -> [MenuEntry] {
    let some = !chosen.isEmpty; return [MenuEntry("Straight", enabled: some) { [weak self] in self?.straight() }, MenuEntry("Curved", enabled: some) { [weak self] in self?.curved(2) }, .separator, MenuEntry("Join", shortcut: "⌘J") { [weak self] in self?.join() }, MenuEntry("Open Here", enabled: chosen.count == 1) { [weak self] in self?.open() }, .separator,
      MenuEntry("Delete", shortcut: "⌫", enabled: some) { [weak self] in self?.remove(mend: false) }, MenuEntry("Delete and Close Gap", shortcut: "⇧⌫", enabled: some) { [weak self] in self?.remove(mend: true) }, .separator, MenuEntry("Done", shortcut: "Esc") { [weak self] in self?.editor.leavePoints() }] }
  func tell() { still.path = nil; show(); if editor.points === self { editor.showPointPanel(); if SideWindow.current?.aside.key == "stroke", editor.asides["stroke"]?.from != nil { editor.settle() } } }     // the stroke window has a list for the ends that are chosen
  /// Keys while points show. Everything it does not know goes on to the app.
  func key(_ e: NSEvent) -> Bool {
    let cmd = e.modifierFlags.contains(.command), shift = e.modifierFlags.contains(.shift), alt = e.modifierFlags.contains(.option), c = e.charactersIgnoringModifiers?.lowercased() ?? ""
    // In the middle of a drag only Escape counts, which puts everything back. Any other key would work on what is just being changed.
    if grab != nil { if e.keyCode == 53 { cancel(); tell() } else if e.keyCode == 49 { carry(true) }; return true }
    switch e.keyCode {
    case 53, 36:
      if tool == .pen, from != nil { from = nil; pulled = .zero; if shape.net.pieces.isEmpty { shape = base; load() }; let n = node; if n == nil { load() }; show(); return true }
      if tool.draws, e.keyCode == 53, editor.closeFloat() { return true }
      if tool.draws { let n = node; editor.tool(); if n == nil { editor.leavePoints() }; return true }
      if e.keyCode == 53 { if editor.closeFloat() { return true }; if tool != .move { editor.tool(); return true }; if !chosen.isEmpty { choose([]); return true } }; editor.leavePoints(); return true
    case 51, 117: remove(mend: shift); return true
    case 123...126 where !chosen.isEmpty && !cmd: let s: CGFloat = shift ? Prefs.step : Prefs.small, d = CGPoint(x: e.keyCode == 123 ? -s : e.keyCode == 124 ? s : 0, y: e.keyCode == 126 ? -s : e.keyCode == 125 ? s : 0), v = own(d) - own(.zero); run { n in for i in self.chosen { n.points[i].at += v } }; return true
    default: break }
    if cmd, c == "a" { choose(Set(shape.net.points.indices)); return true }; if cmd, c == "j" { join(); return true }
    if !cmd, !alt, !shift, c == "v" { editor.tool(); return true }
    if !cmd, !alt, !shift, !e.modifierFlags.contains(.control), c == "q", node != nil { editor.pointTool(.lasso); return true }
    if !cmd, !alt, !shift, !e.modifierFlags.contains(.control), c == "x", node != nil { editor.pointTool(.cut); return true }
    return false }
}

extension Editor {
  /// Layers whose points can be shown. Boxes, ellipses and stars become vectors with the first change.
  func hasPoints(_ n: Node) -> Bool { !n.hasChildren && ["VECTOR", "STAR", "REGULAR_POLYGON", "ROUNDED_RECTANGLE", "RECTANGLE", "ELLIPSE"].contains(n.p.type ?? "") }
  func editPoints(_ n: Node) {
    endTrial(); guard let g = engine, let p = n.parent else { return }; if n.insideInstance { say(Refusal("Shapes in an instance can't be changed yet")); return }
    if let o = g.scene.obstacle(n) ?? (g.scene.isRough(n) ? .rough : nil) { say(o); return }; leavePoints(); canvas.select([n]); canvas.texting = true; points = PointEditor(self, n, in: p, .move); tool(); fill(n) }
  func leavePoints() { tuning?.close(); leaveCrop(); guard let p = points else { return }; PenStroke.keep(); points = nil; p.close(); canvas.texting = false; if canvas.shape == "PEN" || canvas.shape == "PENCIL" { tool() }; fill(canvas.selected) }
  /// The pen and the pencil work in the shape that is open, or start a new one.
  func toolChanged(_ s: String?, hand: Bool) {
    if s != nil { tuning?.close(); leaveCrop() }
    let t: PointEditor.Tool? = s == "PEN" ? .pen : s == "PENCIL" ? .pencil : nil
    if let t { guard let page = canvas.page else { return }
      if let p = points { p.take(t); if p.node == nil { penChanged() } } else { let c = canvas.selected.flatMap { n in n.hasChildren && ["FRAME", "SECTION"].contains(n.p.type ?? "") && engine?.scene.obstacle(into: n) == nil ? n : n.parent } ?? page, home = !c.insideInstance && ["FRAME", "SECTION", "CANVAS", "SYMBOL"].contains(c.p.type ?? "") && !c.arranges ? c : page; canvas.select([]); canvas.texting = true; points = PointEditor(self, nil, in: home, t); fill(nil) }
    } else if let p = points, !hand { if s != nil || p.node == nil { leavePoints() } else { p.take(.move) } } }
}
