import AppKit
import FigCodec

/// Rows and columns of the selected grid on the canvas. Near its top or left side a small blue pill stands for each; under the pointer it becomes a label with the size.
/// A click on the label picks the track, a click on the picked one types a new size. The label is dragged to another place, the end of a track to another size.
/// Everything else goes through to the canvas.
final class TrackView: NSView {
  /// A track, the end of one, and the button behind the last. `true` stands for rows.
  enum Spot: Equatable { case label(Bool, Int), end(Bool, Int), plus(Bool); var rows: Bool { switch self { case .label(let r, _), .end(let r, _), .plus(let r): return r } } }
  private unowned let desk: TrackDesk; private var editor: Editor { desk.editor }; private var canvas: Canvas { desk.editor.canvas }
  private var node: Node?, columns: [ClosedRange<CGFloat>] = [], rows: [ClosedRange<CGFloat>] = [], around = CGRect.zero
  /// The side the pointer is at: false the top, true the left.
  private var near: Bool? { didSet { if near != oldValue { needsDisplay = true } } }
  private(set) var hot: Spot? { didSet { if hot != oldValue { needsDisplay = true; cursor() } } }
  private struct Pull { var spot: Spot, at: NSPoint, start: CGFloat, was: Bool, moved = false, now: CGFloat = 0, to: Int? = nil, along: [Int] = [] }
  private var pull: Pull?, typing: Field?, watch: NSKeyValueObservation?
  init(_ d: TrackDesk) { desk = d; super.init(frame: d.editor.canvas.bounds); autoresizingMask = [.width, .height]; isHidden = true; canvas.addSubview(self); canvas.tracks = self }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  private var usable: Bool { canvas.shape == nil && !canvas.hand && !canvas.space && canvas.only == nil && !canvas.texting && canvas.ghost == nil && !canvas.inspecting && editor.points == nil && !canvas.arranger.scaling }

  func refresh() {
    guard pull == nil else { return }; close(); node = nil
    if editor.picked.count == 1, let n = canvas.selected, n.isGrid, !n.insideInstance, n.p.type != "INSTANCE", let g = editor.engine, g.scene.obstacle(n) == nil { let t = n.toPage; if abs(t.b) < 1e-6, abs(t.c) < 1e-6, t.a > 0, t.d > 0 { node = n; measure() } }
    let none = node == nil; if isHidden != none { isHidden = none }; if none { hot = nil; near = nil } else if let p = pointer { look(p) }; needsDisplay = true }
  private func measure() { guard let n = node else { return }; let t = n.toPage, l = Solver.lines(n); around = n.pageFrame; func go(_ l: [ClosedRange<CGFloat>], _ k: CGFloat, _ o: CGFloat) -> [ClosedRange<CGFloat>] { l.map { ($0.lowerBound * k + o)...($0.upperBound * k + o) } }; columns = go(l.columns, t.a, around.minX); rows = go(l.rows, t.d, around.minY) }
  private var scale: (across: CGFloat, down: CGFloat) { let t = node?.toPage ?? .identity; return (t.a, t.d) }

  // MARK: Where things are
  private static let tall: CGFloat = 20, off: CGFloat = 9
  private var frame_: NSRect { canvas.screen(around) }
  /// A track on screen, along its direction.
  private func run(_ r: Bool, _ i: Int) -> (a: CGFloat, b: CGFloat) { let v = (r ? rows : columns)[i], q = canvas.screen(r ? CGRect(x: 0, y: v.lowerBound, width: 0, height: v.upperBound - v.lowerBound) : CGRect(x: v.lowerBound, y: 0, width: v.upperBound - v.lowerBound, height: 0)); return r ? (q.minY, q.maxY) : (q.minX, q.maxX) }
  private func pill(_ r: Bool, _ i: Int) -> NSRect { let s = run(r, i), m = (s.a + s.b) / 2, f = frame_, long = min(16, max(s.b - s.a - 4, 4)); return r ? NSRect(x: f.minX - Self.off - 12, y: m - long / 2, width: 4, height: long) : NSRect(x: m - long / 2, y: f.minY - Self.off - 12, width: long, height: 4) }
  private func words(_ r: Bool, _ i: Int) -> NSAttributedString { let l = node.map { TrackDesk.all($0, r) } ?? [], t: String; if let p = pull, case .end(let q, let k) = p.spot, q == r, p.moved, k == i || p.along.contains(i) { t = Field.text(Double(p.now)) } else { t = l.indices.contains(i) ? TrackDesk.word(l[i]) : "" }
    return NSAttributedString(string: t, attributes: [.font: UI.font(11, .semibold), .foregroundColor: NSColor.white]) }
  private func label(_ r: Bool, _ i: Int) -> NSRect { let s = run(r, i), m = (s.a + s.b) / 2, f = frame_, w = ceil(words(r, i).size().width) + 34; return r ? NSRect(x: (f.minX - Self.off - w).rounded(), y: (m - Self.tall / 2).rounded(), width: w, height: Self.tall) : NSRect(x: (m - w / 2).rounded(), y: (f.minY - Self.off - Self.tall).rounded(), width: w, height: Self.tall) }
  private func plus(_ r: Bool) -> NSRect { let f = frame_; return r ? NSRect(x: f.minX - Self.off - 18, y: f.maxY + 6, width: 16, height: 16) : NSRect(x: f.maxX + 6, y: f.minY - Self.off - 18, width: 16, height: 16) }
  private var full: (columns: Bool, rows: Bool) { (columns.count >= 50, rows.count >= 200) }
  private func picks(_ r: Bool) -> [Int] { node.map { desk.picked($0, r) } ?? [] }
  private var pointer: NSPoint? { window.flatMap { $0.isKeyWindow || Driver.hidden ? convert($0.mouseLocationOutsideOfEventStream, from: nil) : nil } }
  private func side(_ p: NSPoint) -> Bool? {
    let f = frame_, wide = max((hot.flatMap { if case .label(true, let i) = $0, rows.indices.contains(i) { return label(true, i).width }; return nil }) ?? 0, 22) + Self.off
    if p.y > f.minY - Self.off - Self.tall - 2, p.y < f.minY + 4, p.x > f.minX - 2, p.x < f.maxX + 26 { return false }
    if p.x > f.minX - wide - 2, p.x < f.minX + 4, p.y > f.minY - 2, p.y < f.maxY + 26 { return true }; return nil }
  private func spot(_ p: NSPoint) -> Spot? {
    guard node != nil, usable, bounds.contains(p), canvas.grip(at: onPage(p), squares: true) == nil else { return nil }; let at = side(p)
    // Labels that are there already come first, then the pills of the side the pointer is at.
    if case .label(let r, let i)? = hot, (r ? rows : columns).indices.contains(i), label(r, i).contains(p) { return hot }
    for r in [false, true] { if let i = picks(r).first(where: { $0 < (r ? rows : columns).count && label(r, $0).contains(p) }) { return .label(r, i) } }
    if let r = at { let l = r ? rows : columns; if !(r ? full.rows : full.columns), plus(r).insetBy(dx: -3, dy: -3).contains(p) { return .plus(r) }
      let v = r ? p.y : p.x, clear = r ? p.x < frame_.minX - 5 : p.y < frame_.minY - 5; guard clear else { return nil }
      if let i = l.indices.first(where: { pill(r, $0).insetBy(dx: r ? -6 : -3, dy: r ? -3 : -6).contains(p) }) { return .label(r, i) }; if let i = l.indices.min(by: { abs(run(r, $0).b - v) < abs(run(r, $1).b - v) }), abs(run(r, i).b - v) <= 5 { return .end(r, i) } }
    // A picked track can be pulled at its end all along the frame.
    for r in [false, true] { let f = frame_, v = r ? p.y : p.x, inside = r ? p.x > f.minX && p.x < f.maxX : p.y > f.minY && p.y < f.maxY; if inside, let i = picks(r).first(where: { $0 < (r ? rows : columns).count && abs(run(r, $0).b - v) <= 3 }) { return .end(r, i) } }
    return nil }
  private func onPage(_ p: NSPoint) -> CGPoint { CGPoint(x: canvas.origin.x + p.x / canvas.zoom, y: canvas.origin.y + p.y / canvas.zoom) }
  private func look(_ p: NSPoint) { near = usable && bounds.contains(p) ? side(p) : nil; hot = spot(p) }
  override func hitTest(_ p: NSPoint) -> NSView? {
    let q = convert(p, from: superview); if let t = typing, t.frame.contains(q) { return super.hitTest(p) }
    guard !isHidden else { return nil }; if pull != nil { return self }; return spot(q) == nil ? nil : self }
  override func updateTrackingAreas() { trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)); super.updateTrackingAreas() }
  override func mouseMoved(with e: NSEvent) { guard node != nil, pull == nil else { return }; look(convert(e.locationInWindow, from: nil)) }
  override func mouseExited(with e: NSEvent) { if pull == nil { near = nil; hot = nil } }
  private func cursor() { switch hot { case nil, .plus: NSCursor.arrow.set(); case .label: (pull?.moved == true ? NSCursor.closedHand : .openHand).set(); case .end(let r, _): (r ? NSCursor.resizeUpDown : .resizeLeftRight).set() } }

  // MARK: Pressing and dragging
  override func mouseDown(with e: NSEvent) {
    window?.makeFirstResponder(canvas); let p = convert(e.locationInWindow, from: nil); look(p); guard let n = node, let s = hot else { return }; canvas.hover(nil); let f = e.modifierFlags.intersection([.command, .shift])
    switch s {
    case .label(let r, let i): let was = desk.picked(n, r).contains(i) && f.isEmpty; if !was { desk.pick(n, r, i, f) }; pull = Pull(spot: s, at: p, start: 0, was: was)
    case .end(let r, let i): let v = (r ? rows : columns)[i], k = r ? scale.down : scale.across; pull = Pull(spot: s, at: p, start: (v.upperBound - v.lowerBound) / k, was: false, along: desk.along(n, r, i)); pull!.now = pull!.start
    case .plus: pull = Pull(spot: s, at: p, start: 0, was: false) }
    needsDisplay = true }
  override func mouseDragged(with e: NSEvent) {
    guard var d = pull, let n = node else { return }; let p = convert(e.locationInWindow, from: nil); if !d.moved, hypot(p.x - d.at.x, p.y - d.at.y) < 3 { return }; if case .plus = d.spot { return }; d.moved = true; let r = d.spot.rows
    if case .end(_, let i) = d.spot {
      let k = (r ? scale.down : scale.across) * canvas.zoom, step = CGFloat(e.modifierFlags.contains(.shift) ? Prefs.step : Prefs.small), v = max(((d.start + (r ? p.y - d.at.y : p.x - d.at.x) / k) / step).rounded() * step, 0); let new = v != d.now; d.now = v; pull = d; guard new else { return }
      let l = d.along.isEmpty ? [i] : d.along; editor.hands.attempt([n]) { g in try g.scene.change([(n, [.flow(.tracks(row: r, l, .fixed, v))])]) }; measure(); needsDisplay = true; return }
    guard case .label(_, let i) = d.spot else { return }; let l = r ? rows : columns, v = r ? onPage(p).y : onPage(p).x
    // Between which tracks: the nearest of their middles.
    let to = l.firstIndex { v < ($0.lowerBound + $0.upperBound) / 2 } ?? l.count, m = editor.engine?.sync { editor.engine!.scene.movable(desk.along(n, r, i), rows: r, to: to, of: n) }; d.along = m?.tracks ?? [i]; d.to = m?.to ?? to; d.now = r ? p.y - d.at.y : p.x - d.at.x; pull = d; cursor(); needsDisplay = true }
  override func mouseUp(with e: NSEvent) {
    guard let d = pull, let n = node else { pull = nil; return }; pull = nil; let p = convert(e.locationInWindow, from: nil), r = d.spot.rows; defer { needsDisplay = true }
    switch d.spot {
    case .plus: if plus(r).insetBy(dx: -3, dy: -3).contains(p) { desk.add(n, r, (r ? rows : columns).count) }
    case .end(_, let i): guard d.moved else { return }; let l = d.along.isEmpty ? [i] : d.along; guard d.now != d.start else { editor.hands.stop(); refresh(); return }; editor.act { g in (try g.scene.change([(n, [.flow(.tracks(row: r, l, .fixed, d.now))])]), nil) }; refresh()
    case .label(_, let i):
      if d.moved { if let to = d.to { desk.move(n, r, d.along, to: to) }; refresh(); return }; guard d.was else { return }; let b = label(r, i)
      if p.x > b.maxX - 16 { MenuList.show(desk.ways(n, r, i), from: b, in: self) } else if desk.picked(n, r).count > 1 { desk.pick(n, r, i) } else { ask(r, i) } } }
  override func rightMouseDown(with e: NSEvent) { let p = convert(e.locationInWindow, from: nil); look(p); guard let n = node, case .label(let r, let i)? = hot else { super.rightMouseDown(with: e); return }; if !desk.picked(n, r).contains(i) { desk.pick(n, r, i) }; ContextMenu.show(desk.menu(n, r, i), at: e, in: self) }
  /// Escape: typing or a drag ends without a change, and after that nothing is picked.
  func stop() -> Bool { if typing != nil { close(); return true }; if pull != nil { pull = nil; editor.hands.stop(); refresh(); return true }; return desk.clear() }

  /// A field in the place of the label.
  private func ask(_ r: Bool, _ i: Int) {
    guard let n = node else { return }; let l = TrackDesk.all(n, r), b = label(r, i); guard l.indices.contains(i) else { return }; let f = Field(numeric: false, help: "\(TrackDesk.title(r, i)) size"); f.value = TrackDesk.word(l[i]); f.translatesAutoresizingMaskIntoConstraints = true
    f.frame = NSRect(x: min(max(b.midX - 40, 4), max(bounds.width - 84, 4)), y: min(max(b.midY - 14, 4), max(bounds.height - 32, 4)), width: 80, height: 28); addSubview(f); typing = f
    f.commit = { [weak self] t in self?.desk.type(n, r, i, t) }; guard let input = f.subviews.compactMap({ $0 as? NSTextField }).first(where: \.isEditable) else { return }; window?.makeFirstResponder(input); input.currentEditor()?.selectAll(nil)
    watch = window?.observe(\.firstResponder) { [weak self, weak f] _, _ in DispatchQueue.main.async { guard let self, let f, self.typing === f, !((self.window?.firstResponder as? NSView)?.isDescendant(of: f) ?? false) else { return }; self.close() } } }
  private func close() { watch = nil; guard let f = typing else { return }; typing = nil; f.removeFromSuperview(); needsDisplay = true }

  // MARK: Drawing
  private func area(_ r: Bool, _ i: Int) -> NSRect { let s = run(r, i), f = frame_; return r ? NSRect(x: f.minX, y: s.a, width: f.width, height: s.b - s.a) : NSRect(x: s.a, y: f.minY, width: s.b - s.a, height: f.height) }
  override func draw(_ d: NSRect) {
    guard node != nil, usable || pull != nil else { return }
    for r in [false, true] {
      let l = r ? rows : columns, p = pull.flatMap { $0.spot.rows == r ? $0 : nil }, lit = (p?.moved == true ? p!.along : picks(r)).filter { $0 < l.count }, live: Int? = { if case .label(let q, let i)? = pull?.spot ?? hot, q == r { return i }; if case .end(let q, let i)? = pull?.spot, q == r { return i }; return nil }()
      for i in lit { let a = area(r, i); UI.brand.withAlphaComponent(0.1).setFill(); a.fill(using: .sourceOver); UI.brand.setStroke(); let o = NSBezierPath(rect: a.insetBy(dx: 0.5, dy: 0.5)); o.lineWidth = 1; o.stroke() }
      if near == r || !lit.isEmpty || p != nil {
        for i in l.indices where i != live && !lit.contains(i) { let q = pill(r, i); NSColor.white.setFill(); NSBezierPath(roundedRect: q.insetBy(dx: -1, dy: -1), xRadius: 3, yRadius: 3).fill(); UI.brand.setFill(); NSBezierPath(roundedRect: q, xRadius: 2, yRadius: 2).fill() }
        if case .end(let q, let i)? = pull?.spot ?? hot, q == r, i < l.count { let s = run(r, i), f = frame_; UI.brand.setFill(); (r ? NSRect(x: f.minX - 14, y: s.b - 1, width: f.width + 14, height: 2) : NSRect(x: s.b - 1, y: f.minY - 14, width: 2, height: f.height + 14)).fill() }
        if near == r, !(r ? full.rows : full.columns) { let q = plus(r); (hot == .plus(r) ? UI.brandHover : UI.brand).setFill(); NSBezierPath(ovalIn: q).fill(); UI.symbol("plus", 9, .white)?.paint(in: q) } }
      if let to = p?.to, p?.moved == true { let f = frame_, v = to < l.count ? run(r, to).a : run(r, l.count - 1).b, gap = to > 0 && to < l.count ? run(r, to).a - run(r, to - 1).b : 0, m = v - gap / 2
        UI.brand.setFill(); (r ? NSRect(x: f.minX, y: m - 1, width: f.width, height: 2) : NSRect(x: m - 1, y: f.minY, width: 2, height: f.height)).fill() }
      let labels = Set(lit).union(live.map { $0 < l.count ? [$0] : [] } ?? [])
      for i in labels.sorted() where typing == nil || i != live { var b = label(r, i); if p?.moved == true, case .label? = p?.spot { b = r ? b.offsetBy(dx: 0, dy: p!.now) : b.offsetBy(dx: p!.now, dy: 0) }; let t = words(r, i), z = t.size()
        (hot == .label(r, i) && pull == nil ? UI.brandHover : UI.brand).setFill(); NSBezierPath(roundedRect: b, xRadius: 5, yRadius: 5).fill()
        // Six dots to hold it by, the size, and an arrow for the ways to get one.
        NSColor.white.withAlphaComponent(0.8).setFill(); for x in 0..<2 { for y in -1...1 { NSBezierPath(ovalIn: NSRect(x: b.minX + 6 + CGFloat(x) * 4, y: b.midY + CGFloat(y) * 4 - 1, width: 2, height: 2)).fill() } }
        t.draw(at: NSPoint(x: b.minX + 16, y: b.midY - z.height / 2)); UI.symbol("chevron.down", 7, .white)?.paint(in: NSRect(x: b.maxX - 16, y: b.minY, width: 12, height: b.height)) } } }

  /// What stands where, in points of the window, for the test commands.
  var told: String { guard let n = node, let w = window?.contentView else { return "none" }; func at(_ p: NSPoint) -> String { let q = convert(p, to: nil); return "\(Int(q.x)),\(Int(w.bounds.height - q.y))" }; func mid(_ b: NSRect) -> String { at(NSPoint(x: b.midX, y: b.midY)) }
    func say(_ r: Bool) -> String { (r ? rows : columns).indices.map { i in let q = run(r, i), f = frame_; return "\(words(r, i).string)\(desk.picked(n, r).contains(i) ? "*" : "") at \(mid(label(r, i))) end \(at(r ? NSPoint(x: f.minX - 12, y: q.b) : NSPoint(x: q.b, y: f.minY - 12)))" }.joined(separator: "; ") }
    return "columns \(say(false)) | rows \(say(true)) | more \(mid(plus(false))) \(mid(plus(true))) near \(near.map { $0 ? "rows" : "columns" } ?? "none") hot \(hot.map { "\($0)" } ?? "none")" }
}
