import AppKit
import FigCodec

/// Handles over what is selected: the gaps between layers that stand evenly, a ring in each of them, and the padding and gap of a frame that lines up its layers.
/// The rings are always there, the rest while the pointer is over the selection. A click on a ring marks its layer: marked ones are moved, copied, deleted and resized alone, and the others make room.
/// Everything else goes through to the canvas.
final class HandleView: NSView {
  enum Spot: Equatable { case gap(Int), dot(Int), pad(Int), flow(Int) }
  /// `hold` is where its handle stands when that is not the middle of the whole area.
  private struct Bar { let spot: Spot, area: CGRect, across: Bool, value: CGFloat; var hold: CGRect? = nil }
  private unowned let hands: Hands; private var editor: Editor { hands.editor }; private var canvas: Canvas { hands.editor.canvas }
  private var bars: [Bar] = [], dots: [CGRect] = [], layers: [Node] = [], frame_: Node?, spacing: Spacing?, over = false
  /// The frame of the selection, kept so that a move of the pointer costs nothing.
  private var around: CGRect?
  private var hot: Spot? { didSet { if hot != oldValue { needsDisplay = true; cursor() } } }
  /// A press on the room beside a bar. When it turns into a drag it belongs to the canvas, which copies the frame.
  private var beside: NSEvent?, handed = false
  private var pull: (spot: Spot, from: CGPoint, at: NSPoint, value: CGFloat, moved: Bool)?, now: CGFloat = 0
  private var typing: Field?, watch: NSKeyValueObservation?
  /// The marked layers. They last as long as the selection does.
  private(set) var marks: [Node] = [] { didSet { canvas.marks = marks; needsDisplay = true } }
  private var chosen: [ObjectIdentifier] = [], next: [Node]?, prior: Set<Int> = [], fresh = false
  private var place: Spacing.Slot?, went = CGPoint.zero
  private var on: Set<Int> { marks.isEmpty ? [] : Set(layers.indices.filter { i in marks.contains { $0 === layers[i] } }) }
  private func mark(_ s: Set<Int>) { marks = s.sorted().map { layers[$0] }; canvas.drawSelection() }
  static let ink = NSColor(cgColor: Arranger.tint) ?? .systemPink
  /// The frame whose padding is being dragged.
  var padding: Node? { if let d = pull, d.moved, case .pad = d.spot { return frame_ }; return nil }
  init(_ h: Hands) { hands = h; super.init(frame: h.editor.canvas.bounds); autoresizingMask = [.width, .height]; isHidden = true; canvas.addSubview(self) }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  private var usable: Bool { canvas.shape == nil && !canvas.hand && !canvas.space && canvas.only == nil && !canvas.texting && canvas.ghost == nil && !canvas.inspecting && editor.points == nil && !canvas.arranger.scaling && canvas.lead.isEmpty }

  /// Looks again at what is selected. Cheap for one layer, and nothing at all for thousands.
  func refresh() {
    guard pull == nil else { return }; let l = editor.picked; bars = []; dots = []; layers = []; frame_ = nil; spacing = nil; close()
    let ids = l.count > 200 ? [] : l.map(ObjectIdentifier.init).sorted { $0.hashValue < $1.hashValue }, had = !marks.isEmpty; if ids != chosen || next != nil { chosen = ids; if had || next != nil { marks = next ?? [] }; next = nil }
    defer { if !marks.isEmpty, spacing == nil { marks = [] }; if had || !marks.isEmpty { canvas.drawSelection() }; let none = bars.isEmpty; if isHidden != none { isHidden = none; if none { hot = nil; over = false } }; if !none, let p = pointer { look(p) }; needsDisplay = true }
    around = nil; guard let g = editor.engine, !l.isEmpty, l.count <= 200, canvas.lead.isEmpty else { return }; around = canvas.selectionFrame
    if l.count > 1 { guard let q = g.scene.spacing(l), q.spacing.isEven else { return }; layers = q.layers; lay(q.spacing); return }
    // A copy can have its own gap and padding.
    let n = l[0], copy = n.insideInstance || n.p.type == "INSTANCE"; guard ["FRAME", "SYMBOL", "INSTANCE"].contains(n.p.type ?? ""), n.p.stack == 1 || n.p.stack == 2 || n.isGrid && !copy, copy ? g.scene.canSpace(n) : g.scene.obstacle(n) == nil, n.children.count <= 200 else { return }; let t = n.toPage; guard abs(t.b) < 1e-6, abs(t.c) < 1e-6, t.a > 0, t.d > 0 else { return }
    frame_ = n; flow(n) }
  private func lay(_ s: Spacing) { spacing = s; dots = s.boxes; bars = s.gaps.enumerated().map { Bar(spot: .gap($0), area: $1.area, across: $1.across, value: $1.size) } }
  private func flow(_ n: Node) {
    let f = n.pageFrame, p = n.pads, across = n.p.stack == 1; var out: [Bar] = []
    let areas = [CGRect(x: f.minX, y: f.minY, width: p[0], height: f.height), CGRect(x: f.minX, y: f.minY, width: f.width, height: p[1]), CGRect(x: f.maxX - p[2], y: f.minY, width: p[2], height: f.height), CGRect(x: f.minX, y: f.maxY - p[3], width: f.width, height: p[3])]
    for i in 0..<4 { out.append(Bar(spot: .pad(i), area: areas[i], across: i % 2 == 0, value: p[i])) }
    // In a grid the gaps are between its columns and its rows, which are counted on from a thousand.
    if n.isGrid {
      let l = Solver.lines(n), t = n.toPage, in_ = CGRect(x: f.minX + p[0], y: f.minY + p[1], width: max(f.width - p[0] - p[2], 0), height: max(f.height - p[1] - p[3], 0)); func x(_ v: CGFloat) -> CGFloat { f.minX + v * t.a }; func y(_ v: CGFloat) -> CGFloat { f.minY + v * t.d }
      // Their handles stand in the first row and the first column, so that they are never on top of each other.
      let row = l.rows.first.map { (y($0.lowerBound), y($0.upperBound)) } ?? (in_.minY, in_.maxY), column = l.columns.first.map { (x($0.lowerBound), x($0.upperBound)) } ?? (in_.minX, in_.maxX)
      if l.columns.count <= 50 { for (i, (a, b)) in zip(l.columns, l.columns.dropFirst()).enumerated() { out.append(Bar(spot: .flow(i), area: CGRect(x: x(a.upperBound), y: in_.minY, width: max(x(b.lowerBound) - x(a.upperBound), 0), height: in_.height), across: true, value: n.gridGaps.column, hold: CGRect(x: x(a.upperBound), y: row.0, width: max(x(b.lowerBound) - x(a.upperBound), 0), height: row.1 - row.0))) } }
      if l.rows.count <= 50 { for (i, (a, b)) in zip(l.rows, l.rows.dropFirst()).enumerated() { out.append(Bar(spot: .flow(1000 + i), area: CGRect(x: in_.minX, y: y(a.upperBound), width: in_.width, height: max(y(b.lowerBound) - y(a.upperBound), 0)), across: false, value: n.gridGaps.row, hold: CGRect(x: column.0, y: y(a.upperBound), width: column.1 - column.0, height: max(y(b.lowerBound) - y(a.upperBound), 0)))) } }
    } else if !n.spreads {
      let k = n.children.filter { $0.p.visible != false && $0.p.absolute != true && $0.p.size != nil }.map(\.pageFrame).sorted { across ? ($0.minX, $0.minY) < ($1.minX, $1.minY) : $0.minY < $1.minY }, inner = CGRect(x: f.minX + p[0], y: f.minY + p[1], width: max(f.width - p[0] - p[2], 0), height: max(f.height - p[1] - p[3], 0))
      if n.p.flow?.wrap != true { for (i, (a, b)) in zip(k, k.dropFirst()).enumerated() { let lo = across ? min(a.maxX, b.minX) : min(a.maxY, b.minY), d = across ? abs(b.minX - a.maxX) : abs(b.minY - a.maxY)
        out.append(Bar(spot: .flow(i), area: across ? CGRect(x: lo, y: inner.minY, width: d, height: inner.height) : CGRect(x: inner.minX, y: lo, width: inner.width, height: d), across: across, value: n.p.gap ?? 0)) } } }
    bars = out }

  // MARK: Under the pointer

  /// Where the bar of a gap is on screen, or nil when there is no room for it.
  private func grip(_ b: Bar) -> NSRect? {
    let r = canvas.screen(b.hold ?? b.area), side = b.across ? r.height : r.width; guard side > 18 else { return nil }
    // Little or no padding: the bar stands inside the edge, clear of the square that resizes the frame. A small frame has no room for both.
    if case .pad(let i) = b.spot, (b.across ? r.width : r.height) < 2 * Self.clear {
      guard let f = frame_.map({ canvas.screen($0.pageFrame) }), min(f.width, f.height) >= 72 else { return nil }; let long = min(18, side * 0.5)
      switch i { case 0: return NSRect(x: f.minX + Self.clear - 1.5, y: f.midY - long / 2, width: 3, height: long); case 1: return NSRect(x: f.midX - long / 2, y: f.minY + Self.clear - 1.5, width: long, height: 3)
        case 2: return NSRect(x: f.maxX - Self.clear - 1.5, y: f.midY - long / 2, width: 3, height: long); default: return NSRect(x: f.midX - long / 2, y: f.maxY - Self.clear - 1.5, width: long, height: 3) } }
    let long = min(18, side * 0.5), c = NSPoint(x: r.midX, y: r.midY); return b.across ? NSRect(x: c.x - 1.5, y: c.y - long / 2, width: 3, height: long) : NSRect(x: c.x - long / 2, y: c.y - 1.5, width: long, height: 3) }
  /// The layer whose ring is under a point, or with some marked already the layer itself.
  private func ring(_ p: NSPoint, whole: Bool) -> Int? {
    guard !dots.isEmpty, usable, canvas.grip(at: onPage(p), squares: true) == nil else { return nil }
    return dots.indices.first { i in dot(i).map { hypot($0.x - p.x, $0.y - p.y) < 8 } ?? false } ?? (whole && !marks.isEmpty ? dots.indices.last { canvas.screen(dots[$0]).contains(p) } : nil) }
  private func onPage(_ p: NSPoint) -> CGPoint { CGPoint(x: canvas.origin.x + p.x / canvas.zoom, y: canvas.origin.y + p.y / canvas.zoom) }
  private func dot(_ i: Int) -> NSPoint? { let r = canvas.screen(dots[i]); return min(r.width, r.height) < 34 ? nil : NSPoint(x: r.midX, y: r.midY) }
  private static let clear: CGFloat = 15
  private var pointer: NSPoint? { window.flatMap { $0.isKeyWindow ? convert($0.mouseLocationOutsideOfEventStream, from: nil) : nil } }
  private func inside(_ p: NSPoint) -> Bool { !bars.isEmpty && usable && bounds.contains(p) && around.map { canvas.screen($0).insetBy(dx: -4, dy: -4).contains(p) } == true }
  private var keys: NSEvent.ModifierFlags { Driver.held ?? NSEvent.modifierFlags }
  private func look(_ p: NSPoint) { let on = inside(p); if on != over { over = on; needsDisplay = true }; hot = on ? spot(p) : nil }
  /// What is under a point, worked out from the point alone: the selection can change while the pointer stands still.
  /// With Option all of the room inside a frame takes a press, not only the bar in it. https://help.figma.com/hc/en-us/articles/360040451373
  private func spot(_ p: NSPoint) -> Spot? { bar(p) ?? (keys.contains(.option) && inside(p) && canvas.grip(at: onPage(p), squares: true) == nil ? bars.first { if case .pad = $0.spot { return canvas.screen($0.area).contains(p) }; return false }?.spot : nil) }
  private func bar(_ p: NSPoint) -> Spot? {
    guard inside(p) else { return nil }; if canvas.grip(at: onPage(p), squares: true) != nil { return nil }
    if let i = dots.indices.first(where: { i in dot(i).map { hypot($0.x - p.x, $0.y - p.y) < 8 } ?? false }) { return .dot(i) }
    return bars.compactMap { b in grip(b).flatMap { $0.insetBy(dx: b.across ? -5 : -3, dy: b.across ? -3 : -5).contains(p) ? (b.spot, hypot($0.midX - p.x, $0.midY - p.y)) : nil } }.min { $0.1 < $1.1 }?.0 }
  override func hitTest(_ p: NSPoint) -> NSView? {
    let q = convert(p, from: superview); if let t = typing, t.frame.contains(q) { return super.hitTest(p) }
    guard !isHidden else { return nil }; if pull != nil { return self }
    if keys.contains(.command) { return ring(q, whole: false).map(on.contains) == true ? self : nil }; if keys.contains(.shift), !keys.contains(.option) { return ring(q, whole: true) != nil ? self : nil }
    guard spot(q) != nil else { return nil }; if !over { over = true; needsDisplay = true }; return self }
  override func updateTrackingAreas() { trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)); super.updateTrackingAreas() }
  override func mouseMoved(with e: NSEvent) {
    guard !bars.isEmpty, pull == nil else { return }; look(convert(e.locationInWindow, from: nil)) }
  override func mouseExited(with e: NSEvent) { if pull == nil { over = false; hot = nil; needsDisplay = true } }
  private func cursor() {
    guard let h = hot else { NSCursor.arrow.set(); return }; if case .dot = h { NSCursor.openHand.set() } else if let b = bars.first(where: { $0.spot == h }) { (b.across ? NSCursor.resizeLeftRight : .resizeUpDown).set() } }

  // MARK: Dragging

  override func mouseDown(with e: NSEvent) {
    window?.makeFirstResponder(canvas); let p = convert(e.locationInWindow, from: nil), shift = e.modifierFlags.contains(.shift); guard let s = ring(p, whole: shift).map(Spot.dot) ?? spot(p) else { return }; handed = false; beside = nil; if case .pad = s, bar(p) == nil { beside = e }
    if case .dot(let i) = s {
      if e.clickCount == 2, let q = spacing { fresh = true; if shift || !q.isGrid { mark(q.more(i, prior)) } else if prior.isSuperset(of: q.more(i, [])) { mark(q.more(i, prior)) } }
      else { prior = on; fresh = !prior.contains(i); if fresh { mark(shift ? prior.union([i]) : [i]) } }
      place = nil; went = .zero }
    pull = (s, canvas.pagePoint(e), e.locationInWindow, bars.first { $0.spot == s }?.value ?? 0, false); now = pull!.value; hot = s; canvas.hover(nil) }
  override func mouseDragged(with e: NSEvent) {
    if handed { canvas.mouseDragged(with: e); return }
    guard var d = pull else { return }; if !d.moved, hypot(e.locationInWindow.x - d.at.x, e.locationInWindow.y - d.at.y) < 3 { return }
    if let first = beside { beside = nil; pull = nil; handed = true; canvas.mouseDown(with: first); canvas.mouseDragged(with: e); return }; d.moved = true; pull = d
    let p = canvas.pagePoint(e)
    if case .dot(let i) = d.spot, let s = spacing {
      NSCursor.closedHand.set(); if s.isGrid, on != [i] { mark([i]) }; let some = on, by = CGPoint(x: p.x - d.from.x, y: p.y - d.from.y)
      place = s.slot(at: p, for: some, swaps: e.modifierFlags.contains(.command)).flatMap { s.moved(some, to: $0) == nil ? nil : $0 }
      if by != went { went = by; dots = s.boxes.indices.map { some.contains($0) ? s.boxes[$0].offsetBy(dx: by.x, dy: by.y) : s.boxes[$0] }; hands.attempt(layers, put(dots)) }; needsDisplay = true; return }
    guard let b = bars.first(where: { $0.spot == d.spot }) else { return }; var by = b.across ? p.x - d.from.x : p.y - d.from.y; if d.spot == .pad(2) || d.spot == .pad(3) { by = -by }
    let step = CGFloat(e.modifierFlags.contains(.shift) ? Prefs.step : Prefs.small); var v = ((d.value + by) / step).rounded() * step; if case .pad = d.spot { v = max(v, 0) } else if frame_?.isGrid == true { v = max(v, 0) }
    guard v != now else { return }; now = v; hands.attempt(frame_.map { [$0] } ?? layers, change(d.spot, v, e.modifierFlags)); needsDisplay = true }
  override func mouseUp(with e: NSEvent) {
    if handed { handed = false; canvas.mouseUp(with: e); return }
    guard let d = pull else { return }; pull = nil; beside = nil; let t = place; place = nil
    if case .dot(let i) = d.spot {
      if d.moved, let t, let s = spacing, let q = s.moved(on, to: t) { let f = put(q); editor.act { g in (try f(g), nil) } } else { hands.stop(); if !d.moved, !fresh { mark(e.modifierFlags.contains(.shift) ? on.subtracting([i]) : [i]) } }; refresh(); return }
    if !d.moved { refresh(); ask(d.spot, d.value, e.modifierFlags); return }
    let f = change(d.spot, now, e.modifierFlags); editor.act { g in (try f(g), nil) }; refresh(); hands.limits.update() }
  /// Escape during a drag puts everything back.
  func stop() -> Bool { if typing != nil { close(); return true }; guard pull != nil else { if marks.isEmpty { return false }; mark([]); return true }; pull = nil; place = nil; hands.stop(); refresh(); hands.limits.update(); return true }
  /// A step of a drag shows. It can be later than the pointer, so the bars and the numbers in the panel wait for it.
  func tried() { guard let d = pull, d.moved else { return }; if case .dot = d.spot { return }; follow(); if case .gap = d.spot, !hands.gapRow.isHidden { hands.showGaps(true) }; if frame_ != nil { editor.inspector.flow?.follow() } }
  /// While a change is tried the bars go along with it.
  private func follow() { if let n = frame_ { flow(n) } else if let g = editor.engine, let q = g.scene.spacing(layers) { bars = q.spacing.gaps.enumerated().map { Bar(spot: .gap($0), area: $1.area, across: $1.across, value: $1.size) }; dots = q.spacing.boxes }; needsDisplay = true }

  private func put(_ q: [CGRect]) -> (Engine) throws -> Step { let l = layers, s = spacing!; return { g in try g.scene.settle(l, from: s.boxes, to: q) } }

  // MARK: What the marked ones do alone

  /// ⌘D: each once more beside itself. The copies are marked then.
  func copyMarked() -> Bool {
    guard !marks.isEmpty, let s = spacing else { return false }; let l = layers, some = on
    editor.act { g in let r = try g.scene.duplicate(some, of: l, s); next = r.made; return (r.step, l + r.made) }; next = nil; return true }
  func deleteMarked() -> Bool {
    guard !marks.isEmpty, marks.count < layers.count, let s = spacing else { return false }; let l = layers, some = on
    editor.act { g in (try g.scene.delete(some, of: l, s), l.indices.filter { !some.contains($0) }.map { l[$0] }) }; return true }
  /// The frame around the marked ones went from `a` to `b`.
  func fitted(_ g: Engine, _ a: CGRect, _ b: CGRect, still: Bool) throws -> Step {
    let l = layers, some = on; guard let s = spacing else { throw Refusal("These layers don't stand evenly any more") }
    guard let q = s.resized(some, from: a, to: b) else { throw Refusal("In rows and columns only one layer can be resized at a time") }; let rest = l.indices.filter { !some.contains($0) }
    return try g.scene.recorded { for i in some.sorted() { _ = try editor.fit(g, [l[i]], still) { _ in q[i] } }; _ = try g.scene.settle(rest.map { l[$0] }, from: rest.map { s.boxes[$0] }, to: rest.map { q[$0] }) } }

  /// Option does the same on the other side, Option and Shift on all four.
  private func change(_ s: Spot, _ v: CGFloat, _ keys: NSEvent.ModifierFlags) -> (Engine) throws -> Step {
    let l = layers, sp = spacing, n = frame_, both = keys.contains(.option), all = both && keys.contains(.shift)
    switch s {
    case .gap(let i): let x = sp?.gaps[i].across ?? true; return { g in guard let sp else { throw Refusal("Nothing to space") }; return try g.scene.settle(l, from: sp.boxes, to: sp.spaced(across: x ? v : nil, down: x ? nil : v)) }
    case .pad(let i): return { g in guard let n else { throw Refusal("Nothing to space") }; return try g.scene.change([(n, [.flow(.pads((0..<4).map { all || $0 == i || both && $0 % 2 == i % 2 ? v : nil }))])]) }
    case .flow(let i) where n?.isGrid == true: return { g in guard let n else { throw Refusal("Nothing to space") }; return try g.scene.change([(n, [.flow(.gridGap(row: i >= 1000 ? max(v, 0) : nil, column: i < 1000 ? max(v, 0) : nil))])]) }
    default: return { g in guard let n else { throw Refusal("Nothing to space") }; return try g.scene.change([(n, [.flow(.gap(v))])]) } } }

  // MARK: Typing

  /// A press without a drag opens a small field right there.
  private func ask(_ s: Spot, _ v: CGFloat, _ keys: NSEvent.ModifierFlags) {
    guard let b = bars.first(where: { $0.spot == s }) else { return }; let r = grip(b) ?? canvas.screen(b.area), isPad: Bool; if case .pad = s { isPad = true } else { isPad = false }
    let f = Field(range: isPad ? 0...100_000 : -100_000...100_000, help: isPad ? "Padding" : "Gap"); f.value = Field.text(Double(v)); f.translatesAutoresizingMaskIntoConstraints = true
    f.frame = NSRect(x: min(max(r.midX - 32, 4), max(bounds.width - 68, 4)), y: min(max(r.midY - 14, 4), max(bounds.height - 32, 4)), width: 64, height: 28); addSubview(f); typing = f
    f.commit = { [weak self] t in guard let self, let x = Double(t) else { return }; let go = change(s, CGFloat(x), keys); editor.act { g in (try go(g), nil) } }
    guard let input = f.subviews.compactMap({ $0 as? NSTextField }).first(where: \.isEditable) else { return }; window?.makeFirstResponder(input); input.currentEditor()?.selectAll(nil)
    // Whatever ends it, Return, Escape or a press elsewhere, the field goes.
    watch = window?.observe(\.firstResponder) { [weak self, weak f] _, _ in DispatchQueue.main.async { guard let self, let f, self.typing === f, !((self.window?.firstResponder as? NSView)?.isDescendant(of: f) ?? false) else { return }; self.close() } } }
  private func close() { watch = nil; guard let f = typing else { return }; typing = nil; f.removeFromSuperview() }

  // MARK: Drawing

  override func draw(_ r: NSRect) {
    guard usable || pull != nil else { return }; let live = pull?.spot ?? hot, near = over || pull != nil
    if let s = live, let b = bars.first(where: { $0.spot == s }) {
      // The whole of what the number means, and for a gap all the others that go with it.
      Self.ink.withAlphaComponent(0.14).setFill(); let keys = NSEvent.modifierFlags
      for x in bars where x.spot == s || mates(x.spot, s, keys, x.across == b.across) { canvas.screen(x.area).fill(using: .sourceOver) } }
    if near, pull?.moved != true || spacing == nil || !isRing(pull?.spot) { for b in bars { guard let q = grip(b) else { continue }; let o = NSBezierPath(roundedRect: q.insetBy(dx: -1, dy: -1), xRadius: 2.5, yRadius: 2.5); NSColor.white.setFill(); o.fill(); Self.ink.setFill(); NSBezierPath(roundedRect: q, xRadius: 1.5, yRadius: 1.5).fill() } }
    let full = on
    for i in dots.indices { guard let c = dot(i) else { continue }; let o = NSBezierPath(ovalIn: NSRect(x: c.x - 4.5, y: c.y - 4.5, width: 9, height: 9)); (full.contains(i) ? Self.ink : .white).setFill(); o.fill()
      if !full.contains(i), live == .dot(i) { Self.ink.withAlphaComponent(0.3).setFill(); o.fill() }; Self.ink.setStroke(); o.lineWidth = 1.5; o.stroke() }
    if let k = place, let s = spacing {
      UI.brand.setStroke(); let o: NSBezierPath
      if case .swap(let j) = k { o = NSBezierPath(rect: canvas.screen(s.boxes[j]).insetBy(dx: -1, dy: -1)) } else if let l = s.mark(k, for: full) { func at(_ q: CGPoint) -> NSPoint { canvas.screen(CGRect(origin: q, size: .zero)).origin }; o = NSBezierPath(); o.move(to: at(l.from)); o.line(to: at(l.to)); o.lineCapStyle = .round } else { return }
      o.lineWidth = 2; o.stroke() }
    if let s = live, let b = bars.first(where: { $0.spot == s }), let q = grip(b), typing == nil {
      let t = NSAttributedString(string: Field.text(Double(pull == nil ? b.value : now)), attributes: [.font: UI.font(11, .semibold), .foregroundColor: NSColor.white]), z = t.size(), box = NSRect(x: (b.across ? q.midX - z.width / 2 - 5 : q.maxX + 8).rounded(), y: (b.across ? q.maxY + 6 : q.midY - 8).rounded(), width: z.width + 10, height: 16)
      Self.ink.setFill(); NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4).fill(); t.draw(at: NSPoint(x: box.minX + 5, y: box.minY + 1)) } }
  private func isRing(_ s: Spot?) -> Bool { if case .dot? = s { return true }; return false }
  private func mates(_ a: Spot, _ b: Spot, _ k: NSEvent.ModifierFlags, _ same: Bool) -> Bool {
    switch (a, b) { case (.gap, .gap): return same; case (.flow, .flow): return same; case (.pad(let i), .pad(let j)): return k.contains(.option) && (k.contains(.shift) || i % 2 == j % 2); default: return false } }
}
