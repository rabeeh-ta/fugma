import AppKit
import FigCodec
import simd

/// The points of one shape or several, over the design. While it is open it takes every press on the canvas: to choose and move points and handles,
/// and with the pen, the pencil and the brush to draw new ones. The layer below shows each change as it will look; the file only gets it on release.
final class PointEditor: NSView {
  enum Tool { case move, pen, pencil, brush, lasso, bend, cut, paint, erase, build, width
    /// Draws something new. The others work on what is there.
    /// Those that follow the hand.
    var free: Bool { self == .pencil || self == .brush }
    var draws: Bool { self == .pen || free }
    /// Whose stroke a new line gets.
    var kind: PenStroke.Kind { self == .pencil ? .pencil : self == .brush ? .brush : .pen }
    static let drawing: [String: Tool] = ["PEN": .pen, "PENCIL": .pencil, "BRUSH": .brush] }
  typealias V = SIMD2<Float>
  struct Handle: Equatable { var piece: Int, starts: Bool }
  enum Grab { case points, handle(Handle), handles, box, pull(Int, Handle?), draw, lasso, curl(Int), bow(Int, Float), boxed, slice, paint, erase, build, width(WidthWork.Side?) }
  unowned let editor: Editor; var canvas: Canvas { editor.canvas }
  /// The shapes that are open, the one that is worked on, and the one that was pressed last.
  var parts: [OpenShape], active = 0, latest = 0; private(set) var home: Node, pressed: CGPoint?; weak var host: NSStackView?; var rows: PointRows?
  /// Only points change, so what the panel says about the layer stays as it is.
  var spares = false
  private(set) var tool: Tool { didSet { if tool != oldValue { from = nil; pulled = .zero; pointer = nil; target = nil; show(); retarget(); if editor.points === self { editor.vectorBar.follow(self) }; window?.invalidateCursorRects(for: self) } } }
  /// Another tool. What is half done with the old one is finished or put back first, since it would end with the wrong one.
  func take(_ t: Tool) { guard t != tool else { return }; finish(); cancel(); tool = t }
  /// Where the pen goes on from, and the handle the next line starts with.
  private(set) var from: Int?; private var pulled = V.zero, pointer: CGPoint?, target: Int?
  var grab: Grab?, start = CGPoint.zero, moved = false, onClick: (() -> Void)?, busy = false; private var forward = false
  /// What Escape goes back to in the middle of a drag: everything as it was before the press.
  private var pressedOn: (from: Int?, pulled: V)?
  /// What the pencil or the brush paints while it moves.
  let wet = WetInk()
  /// The line of the pencil, in parts that are free or straight; what the lasso has gone around; the sides of a point that handles are pulled out to.
  /// How hard the pen of a tablet is pressed, from 0 to 1. None for a mouse or a trackpad. Then how hard it was at every place of the line.
  var force: CGFloat?; private(set) var forces: [[CGFloat?]] = []
  private func feel(_ e: NSEvent) { force = e.subtype == .tabletPoint ? CGFloat(e.pressure) : nil }
  private(set) var runs: [(points: [CGPoint], straight: Bool)] = []; var lasso: Lasso?, sides: [(piece: Int, starts: Bool, side: Float)] = []
  var keys: NSEvent.ModifierFlags = [] { didSet { if keys.contains(.command) != oldValue.contains(.command) { if editor.points === self { editor.vectorBar.follow(self) }; window?.invalidateCursorRects(for: self) } } }
  /// Where the pointer is, in the view, and the keys that are held with it.
  var spotted: CGPoint?, aimed: Aim?, used = false; private var last: CGPoint?, watch: Any?
  private var xs: [(Float, CGPoint)] = [], ys: [(Float, CGPoint)] = []; var guides: [(CGPoint, CGPoint)] = []
  /// Nothing was collected yet to line up with.
  var unlined: Bool { xs.isEmpty }
  let still = CAShapeLayer(), stillDots = CAShapeLayer(), line = CAShapeLayer(), dots = CAShapeLayer(), full = CAShapeLayer(), arms = CAShapeLayer(), ends = CAShapeLayer(), next = CAShapeLayer(), mark = CAShapeLayer(), band = CAShapeLayer()
  /// The line or point the Bend tool would take hold of, and the distances that show with Option.
  let hot = CAShapeLayer(), gauge = PointGauge()
  /// The region the Paint tool is over.
  let brush = RegionPaint(); var painted = true
  /// The brush of the Eraser tool.
  let rubber = RubberWork()
  /// The parts the Shape builder works with.
  let builder = BuildWork()
  /// The width points of the Variable width tool.
  let wides = WidthWork()
  /// The box around several chosen points with its squares, a drag at it, and the shape of the pointer over it.
  let boxLine = CAShapeLayer(), squares = CAShapeLayer(); var haul: Haul?, over = 0
  /// For tests: how long the slowest step of a drag took on the main thread, and what the work beside it took.
  static var slowest = 0.0, aside = 0.0, steps = 0

  /// What was selected when the tool was taken: a new shape lands right above it.
  var beneath: [Node] = []
  init(_ e: Editor, _ l: [Node], in home: Node, _ t: Tool) {
    editor = e; parts = l.isEmpty ? [OpenShape(nil)] : l.map(OpenShape.init); active = parts.count - 1; latest = active; self.home = home; tool = t; super.init(frame: e.canvas.bounds); autoresizingMask = [.width, .height]; wantsLayer = true; layerContentsRedrawPolicy = .onSetNeedsDisplay
    for l in [wet.layer, brush.stripes, brush.edge, builder.tone] { layer!.addSublayer(l) }
    for l in [still, line, hot, arms, next, band, boxLine, squares, stillDots, dots, full, ends, mark] { l.fillColor = nil; l.actions = ["path": NSNull(), "hidden": NSNull(), "contents": NSNull()]; layer!.addSublayer(l) }
    for l in wides.all { layer!.addSublayer(l) }; layer!.addSublayer(rubber.rim); layer!.addSublayer(rubber.ring); layer!.addSublayer(gauge); e.canvas.pointing = true; e.canvas.onSpaceUp = { [weak self] in self?.carry(false) }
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
  override func resetCursorRects() { if canvas.hand { addCursorRect(bounds, cursor: .openHand) } else if bends { addCursorRect(bounds, cursor: Self.bending) } else if samples { addCursorRect(bounds, cursor: Self.dropper) } else if tool == .cut { addCursorRect(bounds, cursor: Self.scissors) } else if tool == .paint { addCursorRect(bounds, cursor: painting) } else if tool == .build { addCursorRect(bounds, cursor: buildCursor) } else if tool == .width { addCursorRect(bounds, cursor: widthCursor) } else if tool != .move { addCursorRect(bounds, cursor: .crosshair) } }

  // MARK: Reading

  /// Reads the points again, after anything changed them.
  func load() {
    builder.forget()
    each { let q = part; var t = home.toPage
      if let n = q.node, let g = editor.engine, let s = g.sync({ try? g.scene.points(of: n) }) { q.shape = s; t = n.toPage } else { q.shape = Shape(); q.shape.look.weight = 1 }
      q.toPage = t; q.toOwn = abs(t.a * t.d - t.b * t.c) > 1e-12 ? t.inverted() : .identity
      chosen = chosen.filter { $0 < shape.net.points.count }; picks = picks.filter { shape.net.pieces.indices.contains($0.piece) && shape.net.handle($0.piece, $0.starts) != .zero }
      q.pressed = nil; q.base = q.shape; q.saved = q.shape.net; q.stops = q.stops.filter { $0 < q.shape.widths.count } }
    if let f = from, f >= shape.net.points.count || node == nil { from = nil }; if from == nil { pulled = .zero }
    pressedOn = nil; xs = []; ys = []; still.path = nil; show(); retarget() }
  /// The selection changed, or an action was undone. False when these points are no longer what is being looked at.
  func follow(_ n: Node?) -> Bool {
    if busy { return true }; cancel(); let now = editor.picked, mine = nodes, shared = now.filter { n in mine.contains { $0 === n } }.count
    if n != nil, shared == now.count, shared == mine.count { load(); return true }
    // Another choice of layers goes on with those, as long as one of them was open. A layer that became a vector and is itself again counts too.
    let there = !mine.isEmpty && mine.allSatisfy { k in k.parent?.children.contains { $0 === k } ?? false }
    if n != nil, shared > 0 || !there, editor.pickedHavePoints, now.allSatisfy({ editor.closed($0) == nil }) { from = nil; open(now); return true }
    if tool.draws, n == nil || node == nil { parts = [OpenShape(nil)]; active = 0; latest = 0; from = nil; load(); return n == nil }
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
  func hold(_ points: Set<Int>) { live = (shape.net.pieces.indices.filter { points.contains(shape.net.pieces[$0].a) || points.contains(shape.net.pieces[$0].b) }, Array(points)); still.path = nil }
  func show() {
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    let seen = bounds.insetBy(dx: -8, dy: -8); layer?.isHidden = canvas.only != nil; let fresh = still.path == nil, sl = CGMutablePath(), sd = CGMutablePath(), l = CGMutablePath(), d = CGMutablePath(), f = CGMutablePath(), a = CGMutablePath(), e = CGMutablePath(), many = parts.reduce(0) { $0 + $1.shape.net.points.count } > 1500
    each { shown(seen, many, fresh: fresh, sl, sd, l, d, f, a, e) }; if fresh { still.path = sl; stillDots.path = sd }; line.path = l; dots.path = d; full.path = f
    // What the next press of the pen will draw.
    let net = shape.net, n = CGMutablePath(); if tool == .pen, let k = from, grab == nil || pulled != .zero {
      let p = net.points[k].at, x = spot(p); if pulled != .zero { let y = spot(p + pulled); a.move(to: x); a.addLine(to: y); e.addEllipse(in: CGRect(x: y.x - 3, y: y.y - 3, width: 6, height: 6)) }
      if grab == nil, let q = pointer { let y = spot(target.map { net.points[$0].at } ?? own(q)); n.move(to: x); if pulled == .zero { n.addLine(to: y) } else { n.addCurve(to: y, control1: spot(p + pulled), control2: y) } } }
    if case .draw? = grab { wet.follow(self) }; if case .draw? = grab, !wet.shows { for q in runs where q.points.count > 1 { n.addLines(between: q.points.map(inView)) } }
    if tool == .pen, grab == nil, let t = target { let c = spot(net.points[t].at); n.addEllipse(in: CGRect(x: c.x - 7, y: c.y - 7, width: 14, height: 14)) }
    arms.path = a; ends.path = e; next.path = n; showBox(); showBuild(); showWidths()
    let m = CGMutablePath(); for g in guides { m.move(to: canvas.screen(CGRect(origin: g.0, size: .zero)).origin); m.addLine(to: canvas.screen(CGRect(origin: g.1, size: .zero)).origin) }; mark.path = m
  }
  /// Adds one of the shapes to what shows: its lines and points that stay as they are, those that move, the chosen ones, and handles.
  private func shown(_ seen: CGRect, _ many: Bool, fresh: Bool, _ sl: CGMutablePath, _ sd: CGMutablePath, _ l: CGMutablePath, _ d: CGMutablePath, _ f: CGMutablePath, _ a: CGMutablePath, _ e: CGMutablePath) {
    let net = shape.net, r: CGFloat = many ? 2.5 : 3.5, t = sight
    func add(_ i: Int, _ p: CGMutablePath, _ r: CGFloat) { let c = CGPoint(x: CGFloat(net.points[i].at.x), y: CGFloat(net.points[i].at.y)).applying(t); if seen.contains(c) { many ? p.addRect(CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)) : p.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)) } }
    if fresh { let out = Set(live?.pieces ?? []), away = Set(live?.points ?? [])
      for i in net.pieces.indices where !out.contains(i) { curve(net, i, sl, seen, t) }; for i in net.points.indices where !chosen.contains(i) && !away.contains(i) { add(i, sd, r) } }
    if let v = live { for i in v.pieces { curve(net, i, l, seen, t) }; for i in v.points where !chosen.contains(i) { add(i, d, r) } }
    for i in chosen { add(i, f, r + 0.5) }
    if !tool.draws || grab != nil || bends { for h in handles() { let x = spot(h.root), y = spot(h.at), on = picks.contains(h.h); a.move(to: x); a.addLine(to: y); (on ? f : e).addEllipse(in: CGRect(x: y.x - 3, y: y.y - 3, width: 6, height: 6).insetBy(dx: on ? -0.5 : 0, dy: on ? -0.5 : 0)) } }
  }

  // MARK: Lining up

  /// The points of all open shapes to line up with, but not the chosen ones when those are `moving`.
  func collect(moving: Bool) {
    xs = []; ys = []; guard parts.reduce(0, { $0 + $1.shape.net.points.count }) < 20_000 else { return }
    each { for (i, p) in shape.net.points.enumerated() where !moving || !chosen.contains(i) { let q = page(p.at); xs.append((Float(q.x), q)); ys.append((Float(q.y), q)) } }; xs.sort { $0.0 < $1.0 }; ys.sort { $0.0 < $1.0 } }
  private func near(_ l: [(Float, CGPoint)], _ v: CGFloat, _ reach: CGFloat) -> CGPoint? {
    var lo = 0, hi = l.count; let t = Float(v); while lo < hi { let m = (lo + hi) / 2; if l[m].0 < t { lo = m + 1 } else { hi = m } }
    let c = [lo - 1, lo].filter { l.indices.contains($0) }.min { abs(l[$0].0 - t) < abs(l[$1].0 - t) }; return c.flatMap { abs(CGFloat(l[$0].0) - v) <= reach ? l[$0].1 : nil } }
  /// A place that lines up with other points, or else on whole numbers. Close up the steps get finer.
  func snap(_ p: CGPoint, _ f: NSEvent.ModifierFlags) -> CGPoint {
    guides = []; if f.contains(.control) { return p }; let r = 6 / canvas.zoom, grid: CGFloat = canvas.zoom >= 16 ? 0.1 : canvas.zoom >= 6 ? 0.5 : 1; var q = CGPoint(x: (p.x / grid).rounded() * grid, y: (p.y / grid).rounded() * grid)
    guard Prefs.snapsPoints else { return q }; if let x = near(xs, p.x, r) { q.x = x.x }; if let y = near(ys, p.y, r) { q.y = y.y }
    if let x = near(xs, p.x, r) { guides.append((x, q)) }; if let y = near(ys, p.y, r) { guides.append((y, q)) }; return q }

  // MARK: Pointer

  override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(canvas); if canvas.hand || canvas.space { forward = true; canvas.mouseDown(with: e); return }; feel(e); down(canvas.pagePoint(e), e.modifierFlags, e.clickCount) }
  override func mouseDragged(with e: NSEvent) { if forward { canvas.mouseDragged(with: e); return }; feel(e); dragged(canvas.pagePoint(e), e.modifierFlags) }
  override func mouseUp(with e: NSEvent) { if forward { forward = false; canvas.mouseUp(with: e); return }; up(canvas.pagePoint(e), e.modifierFlags) }
  override func mouseMoved(with e: NSEvent) { hover(canvas.pagePoint(e), e.modifierFlags) }
  override func rightMouseDown(with e: NSEvent) { let p = canvas.pagePoint(e); aimPart(at: p); latest = active; if let i = point(at: p), !chosen.contains(i) { only([i]); tell() }; ContextMenu.show(entries(), at: e, in: self) }

  override func mouseExited(with e: NSEvent) { spotted = nil; retarget() }

  func hover(_ p: CGPoint, _ f: NSEvent.ModifierFlags) {
    spotted = inView(p); keys = f; retarget(); guard tool == .pen else { return }; if xs.isEmpty { collect(moving: false) }
    if aimed != nil { target = nil; pointer = nil; show(); return }     // what would bend shows instead of the next line
    target = point(at: p, but: nil).flatMap { $0 == from ? nil : from != nil || shape.net.isEnd($0) ? $0 : nil }; pointer = target != nil ? p : aim(p, f); show() }
  /// A key that is held was pressed or let go, with the pointer where it was.
  func held(_ f: NSEvent.ModifierFlags) {
    guard f != keys else { return }; if grab != nil { keys = f; if moved, let p = last { dragged(p, f) }; return }
    if tool == .pen, let v = spotted { hover(onPage(v), f) } else { keys = f; retarget() } }
  /// Where the pen puts a point: in line with others, or with Shift in one of eight directions from the last.
  func aim(_ p: CGPoint, _ f: NSEvent.ModifierFlags) -> CGPoint { if f.contains(.shift), let k = from { guides = []; return Editor.straight(page(shape.net.points[k].at), p) }; return snap(p, f) }

  func down(_ p: CGPoint, _ f: NSEvent.ModifierFlags, _ clicks: Int = 1) {
    if grab != nil { up(last ?? p, keys) }; if tool.free, f.contains(.command) { finish(); keys = f; sample(at: p); return }
    finish(); settle(at: p); aimPart(at: p); latest = active; start = p; last = p; spotted = inView(p); keys = f; each { base = shape; before = chosen; part.pressed = (shape, chosen, picks); free = [] }; pressedOn = (from, pulled); moved = false; onClick = nil; sides = []; guides = []; Self.slowest = 0; Self.steps = 0; defer { retarget() }
    // The second press of a double-click that has just opened this shape still belongs to the first.
    let first = !used; used = true; if first, clicks > 1, f.contains(.command) { return }
    if let b = boxSpot(at: p) { take(b); return }
    switch tool {
    case .pencil, .brush: grab = .draw; runs = [([p], f.contains(.shift))]; forces = [[force]]; wet.begin(self); return
    case .pen: if bends, let h = handle(at: p) { press(h, f); return }; if bends, bend(at: p) || from == nil && openOther(at: p) { return }; press(p, f); return
    case .lasso where !f.contains(.command): beginLasso(p, f); return
    case .cut where !f.contains(.command): grab = .slice; return
    case .paint where !f.contains(.command): beginPaint(p); return
    case .erase where !f.contains(.command): beginErase(p, f); return
    case .build where !f.contains(.command): beginBuild(p, f); return
    case .width where !f.contains(.command): beginWidth(p, f, clicks); return
    case .move, .lasso, .bend, .cut, .paint, .erase, .build, .width: break }
    if let h = handle(at: p) { press(h, f); return }
    if bends { if bend(at: p) || f.contains(.command) && openOther(at: p) { return }; if tool == .move { grab = .box } else if !f.contains(.command) { choose([]) }; return }
    if let i = point(at: p) {
      if clicks == 2 { toggle(i); return }
      if f.contains(.shift) { if chosen.contains(i) { onClick = { [unowned self] in chosen.remove(i) } } else { chosen.insert(i) } } else if chosen.contains(i) { onClick = { [unowned self] in only([i]) } } else { only([i]) }
      grab = .points; tell(); return }
    if let s = shape.net.nearest(own(p), within: 6 * unit) {
      // The middle of a line gives a new point, anywhere else on it takes hold of the line.
      if abs(s.t - 0.5) < 0.08 || f.contains(.option) { var i = 0; change { i = $0.split(s.piece, f.contains(.option) ? s.t : 0.5) }; shape.net.points[i].style = 0; base = shape; only([i]); added = true } else { let q = shape.net.pieces[s.piece]; if f.contains(.shift) { chosen.formUnion([q.a, q.b]) } else { only([q.a, q.b]) } }
      grab = .points; tell(); return }
    if f.contains(.option), !f.contains(.shift), chosenCount == 1, let i = parts.firstIndex(where: { !$0.chosen.isEmpty }), let k = parts[i].chosen.first { active = i; latest = i; grab = .box; onClick = { [unowned self] in add(at: p, from: k, f) }; return }
    if clicks == 2 { editor.leavePoints(); return }
    grab = .box; if !f.contains(.shift) { chooseNone() } else if tool == .move { onClick = { [unowned self] in shiftClick(at: p) } }; tell() }
  private var added = false
  func ways(_ p: Int) -> [Int] { shape.net.pieces.flatMap { $0.a == p ? [$0.b] : $0.b == p ? [$0.a] : [] } }

  func dragged(_ p: CGPoint, _ f: NSEvent.ModifierFlags) {
    carry(from: last, to: p); guard let grab else { return }; last = p; spotted = inView(p); keys = f; if !moved { guard hypot(p.x - start.x, p.y - start.y) * canvas.zoom >= 2 else { return }; if case .points = grab { collect(moving: true); each { hold(chosen) } } else if case .handle = grab { collect(moving: false) }; moved = true }
    let t0 = CACurrentMediaTime(); defer { let t = (CACurrentMediaTime() - t0) * 1000; Self.slowest = max(Self.slowest, t); Self.steps += 1 }
    switch grab {
    case .points:
      // The point nearest to the press leads: it lines up, and the others keep their distance from it.
      var lead: (part: Int, point: Int)?, least = CGFloat.infinity; each { for i in chosen { let q = page(base.net.points[i].at), d = hypot(q.x - start.x, q.y - start.y); if d < least { least = d; lead = (active, i) } } }; guard let lead else { return }
      let first = parts[lead.part].base.net.points[lead.point].at, at = { let was = active; defer { active = was }; active = lead.part; return page(first) }(); var to = CGPoint(x: at.x + p.x - start.x, y: at.y + p.y - start.y); if f.contains(.shift) { guides = []; to = Editor.straight(at, to) } else { to = snap(to, f) }
      each { let d = own(to) - (active == lead.part ? first : own(at)); for i in chosen { shape.net.points[i].at = base.net.points[i].at + d } }
    case .handle(let h):
      let s = base.net.pieces[h.piece], k = h.starts ? s.a : s.b, root = base.net.points[k].at; guides = []; let q = f.contains(.shift) ? Editor.straight(page(root), p) : p
      shape.net.turn(h.piece, h.starts, to: own(q) - root, mirror: f.contains(.option) ? 0 : tied(k)); free = f.contains(.option) ? [k] : []
    case .pull(let i, let h):
      let q = f.contains(.shift) ? Editor.straight(page(shape.net.points[i].at), p) : p, v = own(q) - shape.net.points[i].at; pulled = v
      if let h { shape.net.turn(h.piece, h.starts, to: f.contains(.option) ? shape.net.handle(h.piece, h.starts) : -v, mirror: 0) }
    case .handles: each { moveHandles(p, f) }
    case .boxed: pullBox(p, f)
    case .curl(let i): curl(i, p, f)
    case .bow(let i, let t): bow(i, t, p, f)
    case .box:
      let r = CGRect(x: min(start.x, p.x), y: min(start.y, p.y), width: abs(p.x - start.x), height: abs(p.y - start.y)); band.path = CGPath(rect: canvas.screen(r), transform: nil)
      var new = false; each { let got = Set(shape.net.points.indices.filter { r.contains(page(shape.net.points[$0].at)) }), l = f.contains(.shift) ? before.symmetricDifference(got) : got; if l != chosen { chosen = l; new = true } }; if new { still.path = nil; show() }; return
    case .lasso: goAround(p, f); return
    case .slice: slice(p, f); return
    case .paint: goPaint(p); return
    case .erase: goErase(p, f); return
    case .width(let s): goWidth(s, p, f); return
    case .build: goBuild(p); return
    case .draw: draw(p, f.contains(.shift)); return }
    show(); preview() }
  func tied(_ p: Int) -> Int { shape.mirror(of: p) }

  func up(_ p: CGPoint, _ f: NSEvent.ModifierFlags) {
    guard let g = grab else { return }; if case .draw = g, moved, runs.last?.straight == true { draw(p, true) }; grab = nil; each { live = nil }; lasso = nil; haul = nil; keys = f; defer { retarget() }; guides = []; band.path = nil; still.path = nil
    switch g {
    case .points:
      if !moved { onClick?(); onClick = nil; if added { added = false; commit() } else { show(); tell() }; return }; added = false
      // An end that lands on another end joins it.
      if chosenCount == 1, let i = chosen.first, shape.net.isEnd(i), let j = shape.net.points.indices.first(where: { $0 != i && simd_length(shape.net.points[$0].at - shape.net.points[i].at) < 0.5 * unit }), shape.net.isEnd(j) { shape.net.join(i, to: j); chosen = [j > i ? j - 1 : j] }
      commit()
    case .handle, .handles: if !moved { onClick?(); onClick = nil; show(); return }; each { loosen() }; commit()
    case .pull(let i, _): if moved, pulled != .zero { mirror([i], f.contains(.option) ? 0 : 2) }; ended()
    case .boxed: if moved { commit() } else { show() }
    case .curl(let i): if moved { mirror([i], sides.count == 2 && !f.contains(.option) ? 2 : 0); commit() } else { toggle(i) }
    case .bow(let i, _): if moved { loosen(); commit() } else { soften(i) }
    case .box, .lasso: if !moved, let f = onClick { onClick = nil; f(); return }; show(); tell()
    case .draw: drawn()
    case .paint: endPaint()
    case .erase: endErase()
    case .width: endWidth()
    case .build: endBuild()
    case .slice: if moved { sliced(p, f) } else { breakLine(at: start) } }
  }

  // MARK: Pen and pencil

  /// A new shape goes where it begins: into the frame under the pointer, or on the page beside it.
  private func settle(at p: CGPoint) {
    guard tool.free || (tool == .pen && node == nil && shape.net.points.isEmpty) else { return }
    guard let n = canvas.container(p) else { return }; pressed = p; guard n !== home else { return }
    home = n; if node == nil { load() } }
  private func press(_ p: CGPoint, _ f: NSEvent.ModifierFlags) {
    let hit = point(at: p); if xs.isEmpty { collect(moving: false) }; closes = false
    if let q = hit, let k = from {
      if q == k { pulled = .zero; from = nil; from = k; show(); return }     // pressing the last point again takes its handle away
      let i = shape.net.connect(k, q, out: pulled); closes = true; pulled = .zero; from = q; only([q]); grab = .pull(q, Handle(piece: i, starts: false)); hold([k, q]); show(); return }
    if let q = hit { from = q; only([q]); let w = shape.net.ways(q); pulled = w.count == 1 && shape.mirror(of: q) > 0 ? -shape.net.handle(w[0].piece, w[0].starts) : .zero; quiet = true; grab = .pull(q, nil); show(); return }
    if from == nil, let s = shape.net.nearest(own(p), within: 6 * unit) { let i = shape.net.split(s.piece, s.t); only([i]); grab = nil; still.path = nil; commit(); return }
    let at = own(aim(p, f)), n = shape.net.points.count; shape.net.points.append(.init(at: at)); var h: Handle?
    if let k = from { h = Handle(piece: shape.net.connect(k, n, out: pulled), starts: false) }
    pulled = .zero; from = n; only([n]); grab = .pull(n, h); hold(Set([n, from].compactMap { $0 }).union(ways(n))); show() }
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
    if l.straight != straight { if l.points.count == 1 { runs[runs.count - 1].straight = straight } else { runs.append(([q], straight)); forces.append([force]) } }; let k = runs.count - 1
    if straight { runs[k].points = [runs[k].points[0], p]; forces[k] = [forces[k][0], force] } else { guard hypot(q.x - p.x, q.y - p.y) * canvas.zoom >= 1.5 else { show(); return }; runs[k].points.append(p); forces[k].append(force) }; show() }
  private func drawn() {
    let all = runs.flatMap(\.points), ruled = runs.contains { $0.straight && $0.points.count > 1 }; defer { runs = []; forces = []; show() }
    guard moved, all.count > (ruled ? 1 : 2), let g = editor.engine else { wet.wipe(); return }
    let kind = tool.kind, look = PenStroke.look(kind, in: g), seed = wet.seed, sketch = wet.sketch ?? g.sync { g.scene.sketch(look, seed: seed) }, (runs, forces, zoom, t) = (runs, forces, canvas.zoom, home.toPage.inverted())
    let l = FreeLine { var net = Network(hand: runs, zoom: zoom), look = look, sketch = sketch, own: [[CGFloat]]?; guard !net.pieces.isEmpty else { return nil }; net.transform(t)
      // Pressure becomes width points, which a brush or a line drawn by hand can't have.
      if kind == .pencil, look.isPlain { let w = Self.felt(runs, forces); if !w.isEmpty { own = look.stops; look.stops = w.map { [$0.at, $0.up, $0.down] }; look.dash = []; sketch = sketch.wide(w) } }
      return (DrawnLine(net, look: look, sketch: sketch), own) }
    ripe = l; guard wet.heavy else { l.run(); finishLine(); return }
    // One with many marks is made ready beside the main thread. Until then what was painted stays.
    side.async { l.run(); DispatchQueue.main.async { [weak self] in if let self, self.ripe === l { self.finishLine() } } } }
  /// A line that was let go of and isn't in the file yet.
  private var ripe: FreeLine?
  private func finishLine() {
    guard let l = ripe else { return }; let t0 = CACurrentMediaTime(), c0 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID); defer { WetInk.landing = (CACurrentMediaTime() - t0) * 1000; WetInk.work = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - c0) / 1e6 }; if l.made == nil { side.sync {} }; ripe = nil; guard let (line, _) = l.made ?? nil else { wet.wipe(); return }
    let q = OpenShape(nil); q.shape = line.settled.shape; q.toPage = home.toPage; q.toOwn = home.toPage.inverted(); parts = [q]; active = 0; latest = 0; landing = l; write([(q, line.settled)]); landing = nil; wet.dry(self) }
  private var landing: FreeLine?
  /// The widths the pressure of the pen gives a line that is drawn with it.
  static func felt(_ runs: [(points: [CGPoint], straight: Bool)], _ forces: [[CGFloat?]]) -> [Rough.Stop] {
    var l: [(along: CGFloat, force: CGFloat)] = [], at: CGFloat = 0, last: CGPoint?; for (r, f) in zip(runs, forces) { for (p, v) in zip(r.points, f) { if let q = last { at += hypot(p.x - q.x, p.y - q.y) }; last = p; if let v { l.append((at, v)) } } }; return Rough.pressed(l) }

  // MARK: Changing

  func change(_ f: (inout Network) -> Void) { f(&shape.net); still.path = nil }
  func mirror(_ l: [Int], _ v: Int) { guard let g = editor.engine else { return }; let need = l.filter { shape.mirror(of: $0) != v }; if !need.isEmpty { try? g.scene.restyle(&shape, need, mirror: v) } }

  let side = DispatchQueue(label: "points", qos: .userInteractive); private var working = false, wanted: [(OpenShape, Shape, (() -> Shape)?)]?
  /// Shows the layer as it would look. Its outline is worked out beside the main thread, and only for the newest state.
  /// `made` gives the work that makes the new shape, when that takes too long to do here.
  func preview(_ made: ((OpenShape) -> (() -> Shape)?)? = nil) {
    guard node != nil, editor.engine != nil else { return }
    wanted = made.map { f in parts.compactMap { q in f(q).map { (q, q.shape, $0) } } } ?? parts.filter { $0.live != nil || $0.put != nil || $0.changed }.map { ($0, $0.shape, nil) }; if !working { work() } }
  private func work() {
    guard let l = wanted else { working = false; return }; wanted = nil; working = true
    side.async { let t = CACurrentMediaTime(), made = l.map { (q, s, f) in let s = f?() ?? s; return (q, s, Settled(s)) }, ms = (CACurrentMediaTime() - t) * 1000
      DispatchQueue.main.async { [weak self] in guard let self else { return }; Self.aside = ms; for (p, s, m) in made { p.ready = (s, m) }; if case .erase? = self.grab { let t0 = CACurrentMediaTime(); defer { Self.slowest = max(Self.slowest, (CACurrentMediaTime() - t0) * 1000) }; for (p, s, _) in made where !p.shape.same(as: s) { p.shape = s; self.still.path = nil }; if self.still.path == nil { self.show() } }; self.paint(made.map { ($0.0, $0.2) }) } } }
  private func paint(_ m: [(OpenShape, Settled)]) {
    guard grab != nil, let g = editor.engine, m.allSatisfy({ q in q.0.node != nil && parts.contains { $0 === q.0 } }) else { working = false; wanted = nil; return }
    // One drawing at a time, so the pointer never waits.
    guard canvas.idle else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.008) { [weak self] in guard let self else { return }; if self.wanted != nil { self.work() } else { self.paint(m) } }; return }
    for (p, _) in m where p.put == nil { p.put = g.sync { g.scene.state(p.node!) } }
    let was = m.map { editor.area($0.0.node!) }; g.preview(m.map { ($0.0.node!, $0.1, $0.0.put!.place ?? .identity) }); canvas.invalidate(was + m.map { editor.area($0.0.node!) }); work() }
  /// Puts the layers back as they were before the drag.
  func unpaint() { for q in parts { guard let p = q.put, let n = q.node, let g = editor.engine else { continue }; q.put = nil; let was = editor.area(n); g.sync { g.scene.restore(n, p) }; canvas.invalidate([was, editor.area(n)]) } }

  /// Writes the points to the file, as one step. Big shapes are worked out beside the main thread first.
  func commit() {
    // Only shapes that did change are written. A shape without a line left is no shape any more.
    let l = parts.count == 1 ? parts : parts.filter(\.changed), gone = l.filter { $0.shape.net.pieces.isEmpty }; guard gone.count < parts.count else { deleteAll(); return }; guard !l.isEmpty else { unpaint(); show(); tell(); return }
    let s = l.filter { !$0.shape.net.pieces.isEmpty }.map { ($0, $0.shape) }; if s.allSatisfy({ $0.0.ready?.shape.same(as: $0.1) == true }) { write(s.map { ($0.0, $0.0.ready!.made) }, gone); return }
    if s.reduce(0, { $0 + $1.1.net.points.count }) < 400 { write(s.map { ($0.0, Settled($0.1)) }, gone); return }
    late = (s, gone); side.async { let m = s.map { ($0.0, Settled($0.1)) }; DispatchQueue.main.async { [weak self] in guard let self, self.late != nil else { return }; self.late = nil; self.write(m, gone) } } }
  private var late: (made: [(OpenShape, Shape)], gone: [OpenShape])?
  /// For a change that does not come from the points here: the selection it leaves does not close them, and then they are read from the layer again.
  func quietly(_ f: () -> Void) { finish(); busy = true; f(); busy = false }
  func settled(on l: [Node]) { for (p, n) in zip(parts, l) { p.node = n }; load(); tell() }
  /// Anything still being worked out is needed now.
  func finish() { finishLine(); finishErase(); finishBuild(); if let s = late { late = nil; write(s.made.map { ($0.0, Settled($0.1)) }, s.gone) } }
  private func write(_ l: [(OpenShape, Settled)], _ gone: [OpenShape] = []) {
    guard let g = editor.engine else { return }; busy = true; defer { busy = false; parts.forEach { $0.ready = nil }; load(); tell() }
    // What was only shown goes first. A layer that ends up as it was is drawn again too.
    var again: [CGRect] = []; for q in parts { guard let p = q.put, let n = q.node else { continue }; q.put = nil; let left = !l.contains { $0.0 === q }; if left { again.append(editor.area(n)) }; g.sync { g.scene.restore(n, p) }; if left { again.append(editor.area(n)) } }; if !again.isEmpty { canvas.invalidate(again) }
    if node != nil { var out: [Node] = []; defer { spares = false }
      spares = gone.isEmpty && l.allSatisfy { q in q.0.node?.p.type == "VECTOR" && q.0.base.net.ends.count == q.0.shape.net.ends.count && q.0.base.net.forks == q.0.shape.net.forks }
      let photo = tool == .paint ? editor.vectorBar.well.fill?.photo : nil
      editor.act { g in let r = try g.scene.with(photo, g.archive) { try g.scene.setPoints(l.map { ($0.0.node!, $0.1) }, without: gone.compactMap(\.node).flatMap(editor.multi.mates), inVariantsOf: editor.multi.set) }; out = r.1; let new = Dictionary(uniqueKeysWithValues: zip(l, out).map { (ObjectIdentifier($0.0.0), $0.1) })
        return (r.0, parts.filter { q in !gone.contains { $0 === q } }.compactMap { new[ObjectIdentifier($0)] ?? $0.node }) }
      guard out.count == l.count else { return }; for (q, n) in zip(l, out) { q.0.node = n }; if !gone.isEmpty { let now = part; parts.removeAll { q in gone.contains { $0 === q } }; active = parts.firstIndex { $0 === now } ?? parts.count - 1; latest = active }; return }
    let m = l[0].1, home = home; var made: Node?
    let kind = tool.kind, look = PenStroke.look(kind, in: g), ink = ink(g), seed = wet.seed, line = landing?.made ?? nil
    editor.act { _ in try g.scene.landed(in: home, at: pressed) { var n: Node!; let s = try g.scene.recorded { n = try line.map { try g.scene.draw($0.0, in: home, ink: ink, seed: seed) } ?? g.scene.draw(m, in: home, look: look, ink: ink)
      // "Pencil strokes no longer … disturbing auto layout in frames": what is drawn by hand stays where it was drawn.
      if tool.free { try g.scene.leaveAlone(n) }; try editor.rise(n, g, over: beneath) }; made = n; return (s, [n]) } }
    if let made { PenStroke.drew(made, g, ink: ink, kind, stops: line?.1); node = made } }
  private func deleteAll() { let l = nodes; guard !l.isEmpty, let g = editor.engine else { return }; unpaint(); busy = true; parts = [OpenShape(nil)]; active = 0; latest = 0; editor.act { _ in (try g.scene.delete(l.flatMap(editor.multi.mates)), []) }; busy = false; if !tool.draws { editor.leavePoints() } else { load() } }
  /// Puts back what a drag that goes nowhere had changed.
  func cancel() {
    if case .width? = grab { for (q, b) in zip(parts, wides.from) { q.stops = wides.added ? [] : b.picks } }
    late = nil; ripe = nil; rubber.due = nil; builder.due = nil; builder.passed = []; guard grab != nil || parts.contains(where: { $0.put != nil }) else { return }; grab = nil; lasso = nil; haul = nil; runs = []; wet.wipe(); sides = []; onClick = nil; added = false; closes = false; quiet = false
    each { live = nil; free = []; if let b = part.pressed { shape = b.shape; chosen = b.chosen; picks = b.picks } else { shape = base; chosen = chosen.filter { $0 < shape.net.points.count } } }; if let b = pressedOn { from = b.from; pulled = b.pulled }
    still.path = nil; band.path = nil; guides = []; unpaint(); show(); retarget() }
  func close() { endWidthTyping(); finish(); cancel(); if let w = watch { NSEvent.removeMonitor(w) }; watch = nil; canvas.hover(nil); canvas.pointing = false; canvas.onSpaceUp = {}; removeFromSuperview() }
  deinit { if let w = watch { NSEvent.removeMonitor(w) } }

  // MARK: Commands

  func straight() { run { $0.bend(self.list, false) } }
  func curved(_ m: Int) { finish(); guard chosenCount > 0 else { return }; each { if !chosen.isEmpty { round(m) } }; commit() }
  private func round(_ m: Int) { let l = shape.net.sharp(list); if !l.isEmpty { change { $0.bend(l.sorted(), true) } }
    if m > 0 { let all = shape.net.ways(all: list); change { net in for i in list { if let l = all[i], let w = l.first { net.turn(w.piece, w.starts, to: net.handle(w.piece, w.starts), mirror: m, meets: l) } } } }; mirror(list, m) }
  private var list: [Int] { chosen.sorted() }
  /// Changes every shape that has chosen points, as one step.
  private func run(_ f: (inout Network) -> Void) { finish(); guard chosenCount > 0 else { return }; each { if !chosen.isEmpty { change(f) } }; commit() }
  func remove(mend: Bool) { guard chosenCount > 0 else { return }; from = nil; each { let l = chosen; guard !l.isEmpty else { return }; chosen = []; change { $0.remove(l, mend: mend) } }; commit() }
  /// Two ends become one point when they lie together, or else get a line between them. With nothing chosen the only two ends there are.
  /// `smooth`: the line runs round through what was joined, instead of making a corner there.
  func join(smooth: Bool = false) {
    finish(); let held = parts.indices.filter { !parts[$0].chosen.isEmpty }; if held.count > 1 { editor.say(Refusal("Choose two ends of the same shape to join")); return }; if let i = held.first { active = i }
    let e = shape.net.ends, l = chosen.isEmpty ? e : chosen.filter(e.contains); guard l.count == 2, let a = l.min(), let b = l.max() else { editor.say(Refusal("Choose two ends to join")); return }
    if simd_length(shape.net.points[a].at - shape.net.points[b].at) < 1 { change { $0.join(b, to: a) }; chosen = [a] } else { change { $0.connect(a, b) }; if smooth { chosen = [a, b] } }; if smooth { round(2) }; commit() }
  /// Parts the line at a point.
  func open() { if chosenCount == 1, let k = parts.firstIndex(where: { !$0.chosen.isEmpty }) { active = k }; guard chosenCount == 1, let i = chosen.first else { editor.say(Refusal("Choose one point to open the line at")); return }; var n: Int?; change { n = $0.cut(i) }; if let n { chosen = [n]; commit() } else { editor.say(Refusal("The line already ends here")) } }
  func radius(_ r: CGFloat) { guard let g = editor.engine, chosenCount > 0 else { return }; each { if !chosen.isEmpty { try? g.scene.restyle(&shape, list, radius: max(r, 0)) } }; commit() }
  /// The same sum for the corner of each chosen point.
  func radius(each f: (Double) -> Double) { guard let g = editor.engine, chosenCount > 0 else { return }; each { for i in chosen.sorted() { try? g.scene.restyle(&shape, [i], radius: CGFloat(max(f(Double(shape.radius(of: i))), 0))) } }; commit() }
  func place(x: CGFloat? = nil, y: CGFloat? = nil) { if let x { place(each: { _ in Double(x) }, across: true) }; if let y { place(each: { _ in Double(y) }, across: false) } }
  func chooseAll() { if tool == .width { chooseWidths(); return }; each { chosen = Set(shape.net.points.indices) }; still.path = nil; show(); tell() }
  func choose(_ l: Set<Int>) { only(l); still.path = nil; show(); tell() }
  /// The place of the chosen points, when they share one: in the layer they belong to, and for points of several layers in what holds the first of these.
  var spotText: (x: Double?, y: Double?) {
    if parts.lazy.filter({ !$0.chosen.isEmpty }).count > 1 { let t = home.toPage.inverted(), l = chosenSpots.map { $0.applying(t) }; func one(_ v: [CGFloat]) -> Double? { Set(v.map { Field.text(Double($0)) }).count == 1 ? Double(v[0]) : nil }; return (one(l.map(\.x)), one(l.map(\.y))) }
    var l: [V] = []; each { l += list.map { shape.net.points[$0].at } }; func one(_ v: [Float]) -> Double? { Set(v).count == 1 ? Double(v[0]) : nil }; return (one(l.map(\.x)), one(l.map(\.y))) }
  var kindOfChosen: Int? { var k = Set<Int>(); each { let flat = shape.net.sharp(list); for i in list { k.insert(flat.contains(i) ? 0 : [1, 2, 3][min(shape.mirror(of: i), 2)]) } }; return k.count == 1 ? k.first : nil }
  /// The roundings the chosen points have.
  var radii: Set<CGFloat> { var r = Set<CGFloat>(); each { for i in chosen { r.insert(shape.radius(of: i)) } }; return r }
  private func entries() -> [MenuEntry] {
    let some = chosenCount > 0; return [MenuEntry("Straight", enabled: some) { [weak self] in self?.straight() }, MenuEntry("Curved", enabled: some) { [weak self] in self?.curved(2) }, .separator, MenuEntry("Join", shortcut: "⌘J") { [weak self] in self?.join() }, MenuEntry("Smooth join", shortcut: "⇧⌘J") { [weak self] in self?.join(smooth: true) }, MenuEntry("Open Here", enabled: chosenCount == 1) { [weak self] in self?.open() }, .separator,
      MenuEntry("Delete", shortcut: "⌫", enabled: some) { [weak self] in self?.remove(mend: false) }, MenuEntry("Delete and Close Gap", shortcut: "⇧⌫", enabled: some) { [weak self] in self?.remove(mend: true) }, .separator, MenuEntry("Done", shortcut: "Esc") { [weak self] in self?.editor.leavePoints() }] }
  func tell() { still.path = nil; show(); if editor.points === self { editor.showPointPanel(); if SideWindow.current?.aside.key == "stroke", editor.asides["stroke"]?.from != nil { editor.settle() } } }     // the stroke window has a list for the ends that are chosen
  /// Keys while points show. Everything it does not know goes on to the app.
  func key(_ e: NSEvent) -> Bool {
    let cmd = e.modifierFlags.contains(.command), shift = e.modifierFlags.contains(.shift), alt = e.modifierFlags.contains(.option), c = e.charactersIgnoringModifiers?.lowercased() ?? ""
    // In the middle of a drag only Escape counts, which puts everything back. Any other key would work on what is just being changed.
    if grab != nil { if e.keyCode == 53 { cancel(); tell() } else if e.keyCode == 49 { carry(true) }; return true }
    if tool == .width, widthKey(e) { return true }
    switch e.keyCode {
    case 53, 36:
      if tool == .pen, from != nil { from = nil; pulled = .zero; if shape.net.pieces.isEmpty { shape = base; load() }; let n = node; if n == nil { load() }; show(); return true }
      if tool.draws, e.keyCode == 53, editor.closeFloat() { return true }
      if tool.draws { let n = node; editor.tool(); if n == nil { editor.leavePoints() }; return true }
      if e.keyCode == 53 { if editor.closeFloat() { return true }; if tool != .move { editor.tool(); return true }; if chosenCount > 0 { choose([]); return true } }; editor.leavePoints(); return true
    case 51, 117: remove(mend: shift); return true
    case 123...126 where chosenCount > 0 && !cmd: let s: CGFloat = shift ? Prefs.step : Prefs.small, d = CGPoint(x: e.keyCode == 123 ? -s : e.keyCode == 124 ? s : 0, y: e.keyCode == 126 ? -s : e.keyCode == 125 ? s : 0); run { n in let v = self.own(d) - self.own(.zero); for i in self.chosen { n.points[i].at += v } }; return true
    default: break }
    if cmd, c == "a" { chooseAll(); return true }; if cmd, !alt, c == "j" { join(smooth: shift); return true }
    if !cmd, !alt, !shift, c == "v" { editor.tool(); return true }
    if !cmd, !alt, !shift, !e.modifierFlags.contains(.control), c == "q", node != nil { editor.pointTool(.lasso); return true }
    if !cmd, !alt, !shift, !e.modifierFlags.contains(.control), c == "x", node != nil { editor.pointTool(.cut); return true }
    if !cmd, !alt, shift, !e.modifierFlags.contains(.control), c == "b", node != nil { editor.pointTool(.paint); return true }
    if !cmd, !alt, shift, !e.modifierFlags.contains(.control), c == "e", node != nil { editor.pointTool(.erase); return true }
    return false }
}

extension Editor {
  /// Layers whose points can be shown. Boxes, ellipses and stars become vectors with the first change.
  func hasPoints(_ n: Node) -> Bool { !n.hasChildren && ["VECTOR", "STAR", "REGULAR_POLYGON", "ROUNDED_RECTANGLE", "RECTANGLE", "ELLIPSE"].contains(n.p.type ?? "") }
  func editPoints(_ n: Node) { editPoints([n]) }
  func editPoints(_ l: [Node]) {
    if looksOnly() { return }
    endTrial(); guard engine != nil, let n = l.last, let p = l[0].parent else { return }; if let o = l.lazy.compactMap({ self.closed($0) }).first { say(o); return }
    leavePoints(); canvas.select(l); canvas.texting = true; points = PointEditor(self, l, in: p, .move); tool(); fill(n) }
  func leavePoints() { tuning?.close(); leaveCrop(); guard let p = points else { return }; PenStroke.keep(); points = nil; p.close(); canvas.texting = false; if canvas.shape.map({ PointEditor.Tool.drawing[$0] != nil }) == true { tool() }; fill(canvas.selected) }
  /// The same file was changed in another tab, and what is open here isn't there any more: the points close, and nothing is written.
  func dropPoints() { guard let p = points, !p.isHere else { return }; p.cancel(); points = nil; p.close(); canvas.texting = false; if canvas.shape.map({ PointEditor.Tool.drawing[$0] != nil }) == true { canvas.shape = nil } }
  /// The pen, the pencil and the brush work in the shape that is open, or start a new one.
  func toolChanged(_ s: String?, hand: Bool) {
    if s != nil { tuning?.close(); leaveCrop() }
    let t = s.flatMap { PointEditor.Tool.drawing[$0] }
    if let t { guard let page = canvas.page else { return }
      if let p = points { p.take(t); if p.node == nil { penChanged() } } else { let c = canvas.selected.flatMap { n in n.hasChildren && ["FRAME", "SECTION"].contains(n.p.type ?? "") && engine?.scene.obstacle(into: n) == nil ? n : n.parent } ?? page, home = !c.insideInstance && ["FRAME", "SECTION", "CANVAS", "SYMBOL"].contains(c.p.type ?? "") && !c.arranges ? c : page; let over = canvas.selection; canvas.select([]); canvas.texting = true; let p = PointEditor(self, [], in: home, t); p.beneath = over; points = p; fill(nil) }
    } else if let p = points, !hand { if s != nil || p.node == nil { leavePoints() } else { p.take(.move) } } }
}
