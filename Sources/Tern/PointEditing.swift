import AppKit
import FigCodec
import simd

/// The points of one shape, over the design. While it is open it takes every press on the canvas: to choose and move points and handles,
/// and with the pen and the pencil to draw new ones. The layer below shows each change as it will look; the file only gets it on release.
final class PointEditor: NSView {
  enum Tool { case move, pen, pencil }
  typealias V = SIMD2<Float>
  struct Handle: Equatable { var piece: Int, starts: Bool }
  private enum Grab { case points, handle(Handle), box, pull(Int, Handle?), draw }
  unowned let editor: Editor; private var canvas: Canvas { editor.canvas }
  /// The layer being changed. None before the first line of a new one is drawn.
  private(set) var node: Node?; private var home: Node, pressed: CGPoint?; weak var host: NSStackView?
  var tool: Tool { didSet { if tool != oldValue { from = nil; pulled = .zero; pointer = nil; show(); if editor.points === self { editor.vectorBar.follow(self) }; window?.invalidateCursorRects(for: self) } } }
  private(set) var shape = Shape(); private var toPage = CGAffineTransform.identity, toOwn = CGAffineTransform.identity
  private(set) var chosen = Set<Int>()
  /// Where the pen goes on from, and the handle the next line starts with.
  private(set) var from: Int?; private var pulled = V.zero, pointer: CGPoint?, target: Int?
  private var grab: Grab?, start = CGPoint.zero, base = Shape(), before = Set<Int>(), moved = false, onClick: (() -> Void)?, path: [CGPoint] = [], busy = false, forward = false
  private var xs: [(Float, CGPoint)] = [], ys: [(Float, CGPoint)] = [], guides: [(CGPoint, CGPoint)] = []
  private let still = CAShapeLayer(), stillDots = CAShapeLayer(), line = CAShapeLayer(), dots = CAShapeLayer(), full = CAShapeLayer(), arms = CAShapeLayer(), ends = CAShapeLayer(), next = CAShapeLayer(), mark = CAShapeLayer(), band = CAShapeLayer()
  /// For tests: how long the slowest step of a drag took on the main thread, and what the work beside it took.
  static var slowest = 0.0, aside = 0.0, steps = 0

  init(_ e: Editor, _ n: Node?, in home: Node, _ t: Tool) {
    editor = e; node = n; self.home = home; tool = t; super.init(frame: e.canvas.bounds); autoresizingMask = [.width, .height]; wantsLayer = true; layerContentsRedrawPolicy = .onSetNeedsDisplay
    for l in [still, line, arms, next, band, stillDots, dots, full, ends, mark] { l.fillColor = nil; l.actions = ["path": NSNull(), "hidden": NSNull(), "contents": NSNull()]; layer!.addSublayer(l) }
    colour(); e.canvas.addSubview(self); setAccessibilityElement(true); setAccessibilityRole(.layoutArea); setAccessibilityLabel("Points")
    addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self)); load() }
  required init?(coder: NSCoder) { nil }
  private func colour() {
    let a = Look.mark.cgColor, w = NSColor.white.cgColor
    for l in [still, line] { l.strokeColor = a; l.lineWidth = 1.2 }; for l in [stillDots, dots] { l.fillColor = w; l.strokeColor = a; l.lineWidth = 1.2 }
    full.fillColor = a; full.strokeColor = w; full.lineWidth = 1.2; arms.strokeColor = Look.mark.withAlphaComponent(0.7).cgColor; arms.lineWidth = 1; ends.fillColor = w; ends.strokeColor = a; ends.lineWidth = 1.2
    next.strokeColor = a; next.lineWidth = 1.2; mark.strokeColor = Arranger.tint; mark.lineWidth = 1; band.fillColor = Look.mark.withAlphaComponent(0.1).cgColor; band.strokeColor = a; band.lineWidth = 1 }
  override var isFlipped: Bool { true }
  override var wantsUpdateLayer: Bool { true }
  override func updateLayer() { still.path = nil; show() }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  override func resetCursorRects() { if tool != .move { addCursorRect(bounds, cursor: .crosshair) } }

  // MARK: Reading

  /// Reads the points again, after anything changed them.
  func load() {
    if let n = node, let g = editor.engine, let s = g.sync({ try? g.scene.points(of: n) }) { shape = s; toPage = n.toPage } else { shape = Shape(); shape.look.weight = 1; toPage = home.toPage }
    toOwn = abs(toPage.a * toPage.d - toPage.b * toPage.c) > 1e-12 ? toPage.inverted() : .identity
    chosen = chosen.filter { $0 < shape.net.points.count }; if let f = from, f >= shape.net.points.count || node == nil { from = nil }; if from == nil { pulled = .zero }
    base = shape; still.path = nil; show() }
  /// The selection changed, or an action was undone. False when these points are no longer what is being looked at.
  func follow(_ n: Node?) -> Bool {
    if busy { return true }; cancel()
    if let n, n === node { load(); return true }
    let there = node.map { k in k.parent?.children.contains { $0 === k } ?? false } ?? false
    if !there, let n, editor.hasPoints(n), editor.picked.count == 1 { node = n; load(); return true }
    if tool != .move, n == nil || node == nil { node = nil; chosen = []; from = nil; load(); return n == nil }
    return false }

  private func own(_ p: CGPoint) -> V { let q = p.applying(toOwn); return V(Float(q.x), Float(q.y)) }
  func page(_ v: V) -> CGPoint { CGPoint(x: CGFloat(v.x), y: CGFloat(v.y)).applying(toPage) }
  private func spot(_ v: V) -> CGPoint { let p = page(v); return CGPoint(x: (p.x - canvas.origin.x) * canvas.zoom, y: (p.y - canvas.origin.y) * canvas.zoom) }
  /// One point of the view, measured in the layer's units.
  private var unit: Float { Float(1 / canvas.zoom / max(sqrt(abs(toPage.a * toPage.d - toPage.b * toPage.c)), 1e-9)) }
  private func point(at p: CGPoint, _ reach: CGFloat = 8, but: Int? = nil) -> Int? {
    let q = own(p), r = Float(reach) * unit; var best: Int?, least = r * r
    // An end is easier to hit than a point in the middle of something.
    for (i, v) in shape.net.points.enumerated() where i != but { let d = simd_length_squared(v.at - q); if d < least { least = d; best = i } }; return best }
  /// Handles that show: those of the chosen points, and the ones facing them.
  private func handles() -> [(h: Handle, at: V, root: V)] {
    guard !chosen.isEmpty, chosen.count <= 60 else { return [] }; var out: [(Handle, V, V)] = []; let net = shape.net
    for (i, s) in net.pieces.enumerated() where !s.isStraight && (chosen.contains(s.a) || chosen.contains(s.b)) { let a = net.points[s.a].at, b = net.points[s.b].at
      if s.out != .zero { out.append((Handle(piece: i, starts: true), a + s.out, a)) }; if s.into != .zero { out.append((Handle(piece: i, starts: false), b + s.into, b)) } }
    return out }

  // MARK: Showing

  private func curve(_ i: Int, _ p: CGMutablePath, _ seen: CGRect? = nil) {
    let s = shape.net.pieces[i], a = shape.net.points[s.a].at, b = shape.net.points[s.b].at, x = spot(a), y = spot(b)
    if s.isStraight { if let seen, max(x.x, y.x) < seen.minX || min(x.x, y.x) > seen.maxX || max(x.y, y.y) < seen.minY || min(x.y, y.y) > seen.maxY { return }; p.move(to: x); p.addLine(to: y); return }
    let c = spot(a + s.out), d = spot(b + s.into); if let seen, max(x.x, y.x, c.x, d.x) < seen.minX || min(x.x, y.x, c.x, d.x) > seen.maxX || max(x.y, y.y, c.y, d.y) < seen.minY || min(x.y, y.y, c.y, d.y) > seen.maxY { return }
    p.move(to: x); p.addCurve(to: y, control1: c, control2: d) }
  /// Pieces and points a drag changes. Everything else is drawn once and stays.
  private var live: (pieces: [Int], points: [Int])?
  private func hold(_ points: Set<Int>) { live = (shape.net.pieces.indices.filter { points.contains(shape.net.pieces[$0].a) || points.contains(shape.net.pieces[$0].b) }, Array(points)); still.path = nil }
  private func show() {
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    let seen = bounds.insetBy(dx: -8, dy: -8), net = shape.net; layer?.isHidden = canvas.only != nil
    let many = net.points.count > 1500, r: CGFloat = many ? 2.5 : 3.5
    func add(_ i: Int, _ p: CGMutablePath, _ r: CGFloat) { let c = spot(net.points[i].at); if seen.contains(c) { many ? p.addRect(CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)) : p.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)) } }
    if still.path == nil {
      let l = CGMutablePath(), d = CGMutablePath(), out = Set(live?.pieces ?? []), away = Set(live?.points ?? [])
      for i in net.pieces.indices where !out.contains(i) { curve(i, l, seen) }; for i in net.points.indices where !chosen.contains(i) && !away.contains(i) { add(i, d, r) }; still.path = l; stillDots.path = d }
    let l = CGMutablePath(), d = CGMutablePath(), f = CGMutablePath(); if let v = live { for i in v.pieces { curve(i, l, seen) }; for i in v.points where !chosen.contains(i) { add(i, d, r) } }
    for i in chosen { add(i, f, r + 0.5) }; line.path = l; dots.path = d; full.path = f
    let a = CGMutablePath(), e = CGMutablePath(); if tool == .move || grab != nil { for h in handles() { let x = spot(h.root), y = spot(h.at); a.move(to: x); a.addLine(to: y); e.addEllipse(in: CGRect(x: y.x - 3, y: y.y - 3, width: 6, height: 6)) } }
    // What the next press of the pen will draw.
    let n = CGMutablePath(); if tool == .pen, let k = from, grab == nil || pulled != .zero {
      let p = net.points[k].at, x = spot(p); if pulled != .zero { let y = spot(p + pulled); a.move(to: x); a.addLine(to: y); e.addEllipse(in: CGRect(x: y.x - 3, y: y.y - 3, width: 6, height: 6)) }
      if grab == nil, let q = pointer { let y = spot(target.map { net.points[$0].at } ?? own(q)); n.move(to: x); if pulled == .zero { n.addLine(to: y) } else { n.addCurve(to: y, control1: spot(p + pulled), control2: y) } } }
    if case .draw? = grab, path.count > 1 { n.addLines(between: path.map { CGPoint(x: ($0.x - canvas.origin.x) * canvas.zoom, y: ($0.y - canvas.origin.y) * canvas.zoom) }) }
    if tool == .pen, grab == nil, let t = target { let c = spot(net.points[t].at); n.addEllipse(in: CGRect(x: c.x - 7, y: c.y - 7, width: 14, height: 14)) }
    arms.path = a; ends.path = e; next.path = n
    let m = CGMutablePath(); for g in guides { m.move(to: canvas.screen(CGRect(origin: g.0, size: .zero)).origin); m.addLine(to: canvas.screen(CGRect(origin: g.1, size: .zero)).origin) }; mark.path = m
  }

  // MARK: Lining up

  private func collect(without: Set<Int>) {
    xs = []; ys = []; guard shape.net.points.count < 20_000 else { return }
    for (i, p) in shape.net.points.enumerated() where !without.contains(i) { let q = page(p.at); xs.append((Float(q.x), q)); ys.append((Float(q.y), q)) }; xs.sort { $0.0 < $1.0 }; ys.sort { $0.0 < $1.0 } }
  private func near(_ l: [(Float, CGPoint)], _ v: CGFloat, _ reach: CGFloat) -> CGPoint? {
    var lo = 0, hi = l.count; let t = Float(v); while lo < hi { let m = (lo + hi) / 2; if l[m].0 < t { lo = m + 1 } else { hi = m } }
    let c = [lo - 1, lo].filter { l.indices.contains($0) }.min { abs(l[$0].0 - t) < abs(l[$1].0 - t) }; return c.flatMap { abs(CGFloat(l[$0].0) - v) <= reach ? l[$0].1 : nil } }
  /// A place that lines up with other points, or else on whole numbers. Close up the steps get finer.
  private func snap(_ p: CGPoint, _ f: NSEvent.ModifierFlags) -> CGPoint {
    guides = []; if f.contains(.control) { return p }; let r = 6 / canvas.zoom, grid: CGFloat = canvas.zoom >= 16 ? 0.1 : canvas.zoom >= 6 ? 0.5 : 1; var q = CGPoint(x: (p.x / grid).rounded() * grid, y: (p.y / grid).rounded() * grid)
    guard Prefs.snapsPoints else { return q }; if let x = near(xs, p.x, r) { q.x = x.x }; if let y = near(ys, p.y, r) { q.y = y.y }
    if let x = near(xs, p.x, r) { guides.append((x, q)) }; if let y = near(ys, p.y, r) { guides.append((y, q)) }; return q }

  // MARK: Pointer

  override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(canvas); if canvas.hand || canvas.space { forward = true; canvas.mouseDown(with: e); return }; down(canvas.pagePoint(e), e.modifierFlags, e.clickCount) }
  override func mouseDragged(with e: NSEvent) { if forward { canvas.mouseDragged(with: e); return }; dragged(canvas.pagePoint(e), e.modifierFlags) }
  override func mouseUp(with e: NSEvent) { if forward { forward = false; canvas.mouseUp(with: e); return }; up(canvas.pagePoint(e), e.modifierFlags) }
  override func mouseMoved(with e: NSEvent) { hover(canvas.pagePoint(e), e.modifierFlags) }
  override func rightMouseDown(with e: NSEvent) { let p = canvas.pagePoint(e); if let i = point(at: p), !chosen.contains(i) { chosen = [i]; tell() }; ContextMenu.show(entries(), at: e, in: self) }

  func hover(_ p: CGPoint, _ f: NSEvent.ModifierFlags) {
    guard tool == .pen else { return }; if xs.isEmpty { collect(without: []) }
    target = point(at: p, but: nil).flatMap { $0 == from ? nil : from != nil || shape.net.isEnd($0) ? $0 : nil }; pointer = target != nil ? p : aim(p, f); show() }
  /// Where the pen puts a point: in line with others, or with Shift in one of eight directions from the last.
  private func aim(_ p: CGPoint, _ f: NSEvent.ModifierFlags) -> CGPoint { if f.contains(.shift), let k = from { guides = []; return Editor.straight(page(shape.net.points[k].at), p) }; return snap(p, f) }

  func down(_ p: CGPoint, _ f: NSEvent.ModifierFlags, _ clicks: Int = 1) {
    finish(); settle(at: p); start = p; base = shape; before = chosen; moved = false; onClick = nil; guides = []; Self.slowest = 0; Self.steps = 0
    switch tool {
    case .pencil: grab = .draw; path = [p]; return
    case .pen: press(p, f); return
    case .move: break }
    if let h = handles().filter({ hypot(spot($0.at).x - spot(own(p)).x, spot($0.at).y - spot(own(p)).y) < 7 }).last { grab = .handle(h.h); let s = shape.net.pieces[h.h.piece]; hold([s.a, s.b].reduce(into: Set(ways(h.h.starts ? s.a : s.b))) { $0.insert($1) }); return }
    if let i = point(at: p) {
      if clicks == 2 { change { n in n.bend([i], !n.ways(i).contains { w in n.handle(w.piece, w.starts) != .zero }) }; if !shape.net.ways(i).allSatisfy({ shape.net.handle($0.piece, $0.starts) == .zero }) { mirror([i], 2) }; commit(); return }
      if f.contains(.command) { chosen = [i]; grab = .pull(i, nil); hold(Set(ways(i)).union([i])); tell(); return }     // pulls handles out of a corner
      if f.contains(.shift) { if chosen.contains(i) { onClick = { [unowned self] in chosen.remove(i) } } else { chosen.insert(i) } } else if chosen.contains(i) { onClick = { [unowned self] in chosen = [i] } } else { chosen = [i] }
      grab = .points; tell(); return }
    if let s = shape.net.nearest(own(p), within: 6 * unit) {
      // The middle of a line gives a new point, anywhere else on it takes hold of the line.
      if abs(s.t - 0.5) < 0.08 || f.contains(.option) { var i = 0; change { i = $0.split(s.piece, f.contains(.option) ? s.t : 0.5) }; shape.net.points[i].style = 0; chosen = [i]; added = true } else { let q = shape.net.pieces[s.piece]; chosen = (f.contains(.shift) ? chosen : []).union([q.a, q.b]) }
      grab = .points; tell(); return }
    if clicks == 2 { editor.leavePoints(); return }
    grab = .box; if !f.contains(.shift) { chosen = [] }; tell() }
  private var added = false
  private func ways(_ p: Int) -> [Int] { shape.net.pieces.flatMap { $0.a == p ? [$0.b] : $0.b == p ? [$0.a] : [] } }

  func dragged(_ p: CGPoint, _ f: NSEvent.ModifierFlags) {
    guard let grab else { return }; if !moved { guard hypot(p.x - start.x, p.y - start.y) * canvas.zoom >= 2 else { return }; if case .points = grab { collect(without: chosen); hold(chosen) } else if case .handle = grab { collect(without: []) }; moved = true }
    let t0 = CACurrentMediaTime(); defer { let t = (CACurrentMediaTime() - t0) * 1000; Self.slowest = max(Self.slowest, t); Self.steps += 1 }
    switch grab {
    case .points:
      // The point nearest to the press leads: it lines up, and the others keep their distance from it.
      let lead = chosen.min { simd_length(base.net.points[$0].at - own(start)) < simd_length(base.net.points[$1].at - own(start)) }; guard let lead else { return }
      let at = page(base.net.points[lead].at); var to = CGPoint(x: at.x + p.x - start.x, y: at.y + p.y - start.y); if f.contains(.shift) { guides = []; to = Editor.straight(at, to) } else { to = snap(to, f) }
      let d = own(to) - base.net.points[lead].at; for i in chosen { shape.net.points[i].at = base.net.points[i].at + d }
    case .handle(let h):
      let s = base.net.pieces[h.piece], k = h.starts ? s.a : s.b, root = base.net.points[k].at; guides = []; let q = f.contains(.shift) ? Editor.straight(page(root), p) : p
      shape.net.turn(h.piece, h.starts, to: own(q) - root, mirror: f.contains(.option) ? 0 : tied(k)); free = f.contains(.option) ? k : nil
    case .pull(let i, let h):
      let q = f.contains(.shift) ? Editor.straight(page(shape.net.points[i].at), p) : p, v = own(q) - shape.net.points[i].at, w = shape.net.ways(i); pulled = tool == .pen ? v : .zero
      if let h { shape.net.turn(h.piece, h.starts, to: f.contains(.option) ? shape.net.handle(h.piece, h.starts) : -v, mirror: 0) } else if tool == .move, let a = w.first { shape.net.turn(a.piece, a.starts, to: -v, mirror: 0); if w.count == 2 { shape.net.turn(w[1].piece, w[1].starts, to: v, mirror: 0) } }
    case .box:
      let r = CGRect(x: min(start.x, p.x), y: min(start.y, p.y), width: abs(p.x - start.x), height: abs(p.y - start.y)); band.path = CGPath(rect: canvas.screen(r), transform: nil)
      let got = Set(shape.net.points.indices.filter { r.contains(page(shape.net.points[$0].at)) }), new = f.contains(.shift) ? before.symmetricDifference(got) : got; if new != chosen { chosen = new; still.path = nil; show() }; return
    case .draw: if let l = path.last, hypot(l.x - p.x, l.y - p.y) * canvas.zoom >= 1.5 { path.append(p); show() }; return }
    show(); preview() }
  /// A handle that was moved on its own stays free.
  private var free: Int?
  private func tied(_ p: Int) -> Int { shape.mirror(of: p) }

  func up(_ p: CGPoint, _ f: NSEvent.ModifierFlags) {
    guard let g = grab else { return }; grab = nil; live = nil; guides = []; band.path = nil; still.path = nil
    switch g {
    case .points:
      if !moved { onClick?(); onClick = nil; if added { added = false; commit() } else { show(); tell() }; return }; added = false
      // An end that lands on another end joins it.
      if chosen.count == 1, let i = chosen.first, shape.net.isEnd(i), let j = shape.net.points.indices.first(where: { $0 != i && simd_length(shape.net.points[$0].at - shape.net.points[i].at) < 0.5 * unit }), shape.net.isEnd(j) { shape.net.join(i, to: j); chosen = [j > i ? j - 1 : j] }
      commit()
    case .handle: if let k = free { mirror([k], 0); free = nil }; if moved { commit() } else { show() }
    case .pull(let i, _): if tool == .pen { if moved, pulled != .zero { mirror([i], f.contains(.option) ? 0 : 2) }; ended() } else if moved { mirror([i], 2); commit() } else { change { n in n.bend([i], !n.ways(i).contains { w in n.handle(w.piece, w.starts) != .zero }) }; mirror([i], 2); commit() }
    case .box: show(); tell()
    case .draw: drawn() }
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
  private func drawn() {
    defer { path = []; show() }; guard path.count > 2 else { return }
    let slack = 1.5 / canvas.zoom, t = home.toPage.inverted(), shut = hypot(path[0].x - path.last!.x, path[0].y - path.last!.y) * canvas.zoom < 10 && path.count > 12
    var net = Network(drawn: path, slack: slack); if shut, net.pieces.count > 1 { let a = 0, b = net.points.count - 1; net.join(b, to: a) }
    net.transform(t); var s = Shape(); s.net = net; s.look.cap = 1; s.look.join = 2; node = nil; shape = s; toPage = home.toPage; commit() }

  // MARK: Changing

  private func change(_ f: (inout Network) -> Void) { f(&shape.net); still.path = nil }
  private func mirror(_ l: [Int], _ v: Int) { guard let g = editor.engine else { return }; let need = l.filter { shape.mirror(of: $0) != v }; if !need.isEmpty { try? g.scene.restyle(&shape, need, mirror: v) } }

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
  private func commit() {
    let s = shape; guard !s.net.pieces.isEmpty else { deleteAll(); return }
    if let r = ready, r.net == s.net { write(r.made); return }
    if s.net.points.count < 400 { write(Settled(s)); return }
    late = s; side.async { let m = Settled(s); DispatchQueue.main.async { [weak self] in guard let self, self.late != nil else { return }; self.late = nil; self.write(m) } } }
  private var late: Shape?
  /// Anything still being worked out is needed now.
  func finish() { if let s = late { late = nil; write(Settled(s)) } }
  private func write(_ m: Settled) {
    guard let g = editor.engine else { return }; let keep = put; put = nil; busy = true; defer { busy = false; ready = nil; load(); tell() }
    if let p = keep, let n = node { g.sync { g.scene.restore(n, p) } }
    let old = node, home = home; var made: Node?
    var look = Self.last[tool == .pencil]?.look ?? PenLook(tool == .pencil ? 3 : 1), ink: [CGFloat] = [0, 0, 0, 1]; if tool == .pencil { ink = g.sync { g.scene.ink(on: home) } }; if look.color == nil { look.color = ink }
    editor.act { _ in if let n = old { let r = try g.scene.setPoints(n, m); made = r.1; return (r.0, [r.1]) }
      return try g.scene.landed(in: home, at: pressed) { var n: Node!; let s = try g.scene.recorded { n = try g.scene.create(m, in: home, pen: look) }; made = n; return (s, [n]) } }
    if let made { if old == nil { Self.last[tool == .pencil] = Last(node: made, start: ink) }; node = made } }
  /// The last line of the pencil, and that of the pen. Its stroke, with whatever was changed since, is how the next one starts.
  private struct Last { weak var node: Node?; let start: [CGFloat]; private var kept = PenLook(1); init(node n: Node, start: [CGFloat]) { node = n; self.start = start; kept = PenLook(of: n, start: start) }
    var look: PenLook { node.map { PenLook(of: $0, start: start) } ?? kept } }
  private static var last: [Bool: Last] = [:]
  private func deleteAll() { guard let n = node, let g = editor.engine else { return }; unpaint(); busy = true; node = nil; editor.act { _ in (try g.scene.delete([n]), []) }; busy = false; if tool == .move { editor.leavePoints() } else { load() } }
  /// Puts back what a drag that goes nowhere had changed.
  func cancel() { late = nil; if grab != nil || put != nil { grab = nil; shape = base; live = nil; still.path = nil; band.path = nil; guides = []; unpaint(); show() } }
  func close() { finish(); cancel(); removeFromSuperview() }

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
  private func tell() { still.path = nil; show(); if editor.points === self { editor.showPointPanel() } }
  /// Keys while points show. Everything it does not know goes on to the app.
  func key(_ e: NSEvent) -> Bool {
    let cmd = e.modifierFlags.contains(.command), shift = e.modifierFlags.contains(.shift), alt = e.modifierFlags.contains(.option), c = e.charactersIgnoringModifiers?.lowercased() ?? ""
    switch e.keyCode {
    case 53, 36:
      if grab != nil, e.keyCode == 53 { cancel(); from = nil; return true }
      if tool == .pen, from != nil { from = nil; pulled = .zero; if shape.net.pieces.isEmpty { shape = base; load() }; let n = node; if n == nil { load() }; show(); return true }
      if tool != .move { let n = node; editor.tool(); if n == nil { editor.leavePoints() }; return true }
      if e.keyCode == 53, editor.closeFloat() { return true }; if e.keyCode == 53, !chosen.isEmpty { choose([]); return true }; editor.leavePoints(); return true
    case 51, 117: remove(mend: shift); return true
    case 123...126 where !chosen.isEmpty && !cmd: let s: CGFloat = shift ? Prefs.step : Prefs.small, d = CGPoint(x: e.keyCode == 123 ? -s : e.keyCode == 124 ? s : 0, y: e.keyCode == 126 ? -s : e.keyCode == 125 ? s : 0), v = own(d) - own(.zero); run { n in for i in self.chosen { n.points[i].at += v } }; return true
    default: break }
    if cmd, c == "a" { choose(Set(shape.net.points.indices)); return true }; if cmd, c == "j" { join(); return true }
    if !cmd, !alt, !shift, c == "v" { editor.tool(); return true }
    return false }
}

extension Editor {
  /// Layers whose points can be shown. Boxes, ellipses and stars become vectors with the first change.
  func hasPoints(_ n: Node) -> Bool { !n.hasChildren && ["VECTOR", "STAR", "REGULAR_POLYGON", "ROUNDED_RECTANGLE", "RECTANGLE", "ELLIPSE"].contains(n.p.type ?? "") }
  func editPoints(_ n: Node) {
    endTrial(); guard let g = engine, let p = n.parent else { return }; if n.insideInstance { say(Refusal("Shapes in an instance can't be changed yet")); return }
    if let o = g.scene.obstacle(n) ?? (g.scene.isRough(n) ? .rough : nil) { say(o); return }; leavePoints(); canvas.select([n]); canvas.texting = true; points = PointEditor(self, n, in: p, .move); tool(); fill(n) }
  func leavePoints() { guard let p = points else { return }; points = nil; p.close(); canvas.texting = false; if canvas.shape == "PEN" || canvas.shape == "PENCIL" { tool() }; fill(canvas.selected) }
  /// The pen and the pencil work in the shape that is open, or start a new one.
  func toolChanged(_ s: String?, hand: Bool) {
    let t: PointEditor.Tool? = s == "PEN" ? .pen : s == "PENCIL" ? .pencil : nil
    if let t { guard let page = canvas.page else { return }
      if let p = points { p.tool = t } else { let c = canvas.selected.flatMap { n in n.hasChildren && ["FRAME", "SECTION"].contains(n.p.type ?? "") && engine?.scene.obstacle(into: n) == nil ? n : n.parent } ?? page, home = !c.insideInstance && ["FRAME", "SECTION", "CANVAS", "SYMBOL"].contains(c.p.type ?? "") && !c.arranges ? c : page; canvas.select([]); canvas.texting = true; points = PointEditor(self, nil, in: home, t); fill(nil) }
    } else if let p = points, !hand { if s != nil || p.node == nil { leavePoints() } else { p.tool = .move } } }
}
