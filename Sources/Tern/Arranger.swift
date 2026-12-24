import AppKit
import FigCodec

/// Lines and gaps that a moving box can line up with. Built once when a drag starts, then only searched.
struct Snapper {
  struct Edge { let at: CGFloat, box: Int }
  /// Something to show: a line through edges that match, or a distance.
  enum Guide { case line(CGPoint, CGPoint), gap(CGPoint, CGPoint, String) }
  private var boxes: [CGRect] = [], x: [Edge] = [], y: [Edge] = [], mx: [Edge] = [], my: [Edge] = []
  private var outer: Int?                      // the parent's own box, which contains the others
  init(_ siblings: [CGRect], inside parent: CGRect?) {
    boxes = siblings.filter { $0.width.isFinite && $0.height.isFinite && !$0.isNull }; if let parent { outer = boxes.count; boxes.append(parent) }
    for (i, b) in boxes.enumerated() { x += [Edge(at: b.minX, box: i), Edge(at: b.maxX, box: i)]; y += [Edge(at: b.minY, box: i), Edge(at: b.maxY, box: i)]; mx.append(Edge(at: b.midX, box: i)); my.append(Edge(at: b.midY, box: i)) }
    x.sort { $0.at < $1.at }; y.sort { $0.at < $1.at }; mx.sort { $0.at < $1.at }; my.sort { $0.at < $1.at }
  }
  /// Guides count as edges that belong to no box.
  mutating func add(guides g: (x: [CGFloat], y: [CGFloat])) { x += g.x.map { Edge(at: $0, box: -1) }; y += g.y.map { Edge(at: $0, box: -1) }; x.sort { $0.at < $1.at }; y.sort { $0.at < $1.at } }
  private func near(_ l: [Edge], _ v: CGFloat) -> CGFloat? {
    var lo = 0, hi = l.count; while lo < hi { let m = (lo + hi) / 2; if l[m].at < v { lo = m + 1 } else { hi = m } }
    return [lo - 1, lo].filter(l.indices.contains).map { l[$0].at - v }.min { abs($0) < abs($1) }
  }
  private func best(_ l: [CGFloat?], _ reach: CGFloat) -> CGFloat? { l.compactMap { $0 }.filter { abs($0) <= reach }.min { abs($0) < abs($1) } }
  private func match(_ l: [Edge], _ v: CGFloat) -> [Int] {
    var lo = 0, hi = l.count; while lo < hi { let m = (lo + hi) / 2; if l[m].at < v - 0.01 { lo = m + 1 } else { hi = m } }
    var out: [Int] = []; while lo < l.count, l[lo].at <= v + 0.01 { out.append(l[lo].box); lo += 1 }; return out
  }
  /// Gaps along one direction, seen as if it were left to right.
  private struct Lane { let boxes: [CGRect] }
  private static func turn(_ r: CGRect) -> CGRect { CGRect(x: r.minY, y: r.minX, width: r.height, height: r.width) }
  /// Neighbours in the same row, nearest first on each side: (left of it, right of it).
  private func row(_ r: CGRect, turned: Bool) -> ([CGRect], [CGRect]) {
    var l: [CGRect] = [], g: [CGRect] = []
    for (i, q) in boxes.enumerated() where i != outer { let b = turned ? Self.turn(q) : q; guard b.minY < r.maxY, b.maxY > r.minY else { continue }
      if b.maxX <= r.midX { l.append(b) } else if b.minX >= r.midX { g.append(b) } }
    return (l.sorted { $0.maxX > $1.maxX }, g.sorted { $0.minX < $1.minX })
  }
  /// How far to move so the gaps on both sides match, or match the next gap along.
  private func even(_ r: CGRect, turned: Bool, _ reach: CGFloat) -> CGFloat? {
    let (l, g) = row(r, turned: turned); var out: [CGFloat?] = []
    if let a = l.first, let b = g.first, b.minX - a.maxX > r.width { out.append((a.maxX + b.minX - r.width) / 2 - r.minX) }
    if let a = l.first, let b = l.first(where: { $0.maxX <= a.minX }) { out.append(a.maxX + (a.minX - b.maxX) - r.minX) }
    if let a = g.first, let b = g.first(where: { $0.minX >= a.maxX }) { out.append(a.minX - (b.minX - a.maxX) - r.maxX) }
    return best(out, reach)
  }
  private static func text(_ v: CGFloat) -> String { Field.text(Double((v * 10).rounded() / 10)) }

  /// The box after lining it up, and what to show. A direction set to false stays as it is.
  func move(_ r: CGRect, reach: CGFloat, across: Bool = true, down: Bool = true) -> (CGRect, [Guide]) {
    var o = r, gapX = false, gapY = false
    if across { let a = best([near(x, r.minX), near(x, r.maxX), near(mx, r.midX)], reach), e = even(r, turned: false, reach)
      if let e, a == nil || abs(e) <= abs(a!) + 0.01 { o.origin.x += e; gapX = true } else if let a { o.origin.x += a } }
    if down { let a = best([near(y, r.minY), near(y, r.maxY), near(my, r.midY)], reach), e = even(Self.turn(r), turned: true, reach)
      if let e, a == nil || abs(e) <= abs(a!) + 0.01 { o.origin.y += e; gapY = true } else if let a { o.origin.y += a } }
    return (o, guides(o, [o.minX, o.maxX], o.midX, [o.minY, o.maxY], o.midY, gapX, gapY, across, down))
  }
  /// Lines up only the sides being dragged.
  func resize(_ r: CGRect, _ grip: CGPoint, reach: CGFloat) -> (CGRect, [Guide]) {
    var o = r, vx: [CGFloat] = [], vy: [CGFloat] = []
    if grip.x == 0 { if let d = best([near(x, r.minX), near(mx, r.minX)], reach), r.width - d >= 1 { o.origin.x += d; o.size.width -= d }; vx = [o.minX] }
    if grip.x == 1 { if let d = best([near(x, r.maxX), near(mx, r.maxX)], reach), r.width + d >= 1 { o.size.width += d }; vx = [o.maxX] }
    if grip.y == 0 { if let d = best([near(y, r.minY), near(my, r.minY)], reach), r.height - d >= 1 { o.origin.y += d; o.size.height -= d }; vy = [o.minY] }
    if grip.y == 1 { if let d = best([near(y, r.maxY), near(my, r.maxY)], reach), r.height + d >= 1 { o.size.height += d }; vy = [o.maxY] }
    return (o, guides(o, vx, nil, vy, nil, false, false, true, true))
  }
  func point(_ p: CGPoint, reach: CGFloat) -> (CGPoint, [Guide], Bool, Bool) {
    let dx = best([near(x, p.x), near(mx, p.x)], reach), dy = best([near(y, p.y), near(my, p.y)], reach), q = CGPoint(x: p.x + (dx ?? 0), y: p.y + (dy ?? 0))
    return (q, guides(CGRect(origin: q, size: .zero), dx == nil ? [] : [q.x], nil, dy == nil ? [] : [q.y], nil, false, false, true, true), dx != nil, dy != nil)
  }
  private func guides(_ r: CGRect, _ vx: [CGFloat], _ cx: CGFloat?, _ vy: [CGFloat], _ cy: CGFloat?, _ gapX: Bool, _ gapY: Bool, _ across: Bool, _ down: Bool) -> [Guide] {
    var out: [Guide] = []
    func along(_ v: CGFloat, _ hits: [Int], turned: Bool) {
      let me = turned ? Self.turn(r) : r; guard !hits.isEmpty else { return }
      func pt(_ a: CGFloat, _ b: CGFloat) -> CGPoint { turned ? CGPoint(x: b, y: a) : CGPoint(x: a, y: b) }
      var lo = me.minY, hi = me.maxY, close: (CGFloat, CGFloat)?
      // The line reaches the nearest match on each side; in a tight grid it would otherwise cross everything.
      let all = hits.filter { $0 >= 0 }.map { (i: $0, b: turned ? Self.turn(boxes[$0]) : boxes[$0]) }, up = all.filter { $0.i != outer && $0.b.maxY <= me.minY }.max { $0.b.maxY < $1.b.maxY }, down = all.filter { $0.i != outer && $0.b.minY >= me.maxY }.min { $0.b.minY < $1.b.minY }
      let near = [up, down].compactMap { $0 } + all.filter { $0.i == outer || ($0.b.maxY > me.minY && $0.b.minY < me.maxY) }
      for (i, b) in near {
        lo = min(lo, b.minY); hi = max(hi, b.maxY); if i == outer { continue }
        let g: (CGFloat, CGFloat)? = b.maxY <= me.minY ? (b.maxY, me.minY) : b.minY >= me.maxY ? (me.maxY, b.minY) : nil
        if let g, close == nil || g.1 - g.0 < close!.1 - close!.0 { close = g } }
      out.append(.line(pt(v, lo), pt(v, hi)))
      if let c = close, c.1 - c.0 >= 0.5, !(turned ? gapX : gapY) { out.append(.gap(pt(v, c.0), pt(v, c.1), Self.text(c.1 - c.0))) }
    }
    if across { for v in vx { along(v, match(x, v) + (cx == nil ? match(mx, v) : []), turned: false) }; if let cx, !vx.allSatisfy({ !match(x, $0).isEmpty }) { along(cx, match(mx, cx), turned: false) } }
    if down { for v in vy { along(v, match(y, v) + (cy == nil ? match(my, v) : []), turned: true) }; if let cy, !vy.allSatisfy({ !match(y, $0).isEmpty }) { along(cy, match(my, cy), turned: true) } }
    func spaces(turned: Bool) {
      let me = turned ? Self.turn(r) : r, (l, g) = row(me, turned: turned); var runs: [(CGFloat, CGFloat, CGFloat)] = []
      func add(_ a: CGRect, _ b: CGRect) { let lo = max(a.minY, b.minY), hi = min(a.maxY, b.maxY); runs.append((a.maxX, b.minX, lo < hi ? (lo + hi) / 2 : me.midY)) }
      if let a = l.first { add(a, me); if let b = l.first(where: { $0.maxX <= a.minX }) { add(b, a) } }
      if let a = g.first { add(me, a); if let b = g.first(where: { $0.minX >= a.maxX }) { add(a, b) } }
      let mine = [l.first.map { me.minX - $0.maxX }, g.first.map { $0.minX - me.maxX }].compactMap { $0 }
      for r in runs where mine.contains(where: { m in abs(r.1 - r.0 - m) < 0.05 && runs.filter { abs($0.1 - $0.0 - m) < 0.05 }.count > 1 }) && r.1 - r.0 >= 0.5 {
        out.append(.gap(turned ? CGPoint(x: r.2, y: r.0) : CGPoint(x: r.0, y: r.2), turned ? CGPoint(x: r.2, y: r.1) : CGPoint(x: r.1, y: r.2), Self.text(r.1 - r.0))) }
    }
    if gapX { spaces(turned: false) }; if gapY { spaces(turned: true) }
    return out
  }
}

/// Selecting, moving and resizing on the canvas.
final class Arranger {
  /// Z is held: a drag shows that part, a press goes closer.
  var zooming = false
  private enum Job { case move, turn, zoom, resize(CGPoint), marquee(Node, deep: Bool) }
  unowned let canvas: Canvas
  private var job: Job?, start = CGPoint.zero, base = CGRect.zero, begun = false, before: [Node] = []
  /// Selected on release if the pointer has not moved.
  private var onClick: [Node]?
  var turnedBy: CGFloat = 0, pointing = 0
  /// ⌘ was held when a resize ended: what is in the frame stays where it is.
  private(set) var staying = false
  var from: CGPoint { start }
  var around: CGRect { base }
  /// Turns what is selected by an angle, about the middle of a box. nil takes it back; true at the end.
  var onTurn: (CGFloat?, CGRect, Bool) -> Void = { _, _, _ in }
  private var snapper: Snapper?, drop: Drop?, moved: [Node] = []
  var onDrop: (Drop, Bool) -> Void = { _, _ in }
  private let lines = CAShapeLayer(), slot = CAShapeLayer(), band = CAShapeLayer(); private var labels: [CATextLayer] = []
  private(set) var shown: [Snapper.Guide] = []
  /// The scale tool is on, so dragging a side or corner calls `onScale`.
  var scaling = false, onScale: (CGRect, CGRect) -> Void = { _, _ in }
  var onMove: (CGFloat, CGFloat, Bool) -> Void = { _, _, _ in }, onResize: (CGRect, CGRect) -> Void = { _, _ in }, onRefuse: (Refusal) -> Void = { _ in }
  static let tint = NSColor(srgbRed: 0.78, green: 0.2, blue: 0.36, alpha: 1).cgColor
  init(_ c: Canvas) {
    canvas = c
    slot.fillColor = nil; slot.strokeColor = Self.tint; slot.lineWidth = 3; slot.lineCap = .round
    for l in [band, lines, slot] { l.actions = ["path": NSNull(), "hidden": NSNull()]; c.layer?.addSublayer(l) }
    lines.fillColor = nil; lines.strokeColor = Self.tint; lines.lineWidth = 1
    band.fillColor = Look.mark.withAlphaComponent(0.1).cgColor; band.strokeColor = Look.mark.cgColor; band.lineWidth = 1
  }
  /// Where a box ends up when the box around it changes from one to the other.
  static func fit(_ r: CGRect, from a: CGRect, to b: CGRect) -> CGRect {
    if a == b { return r }; let kx = a.width > 0 ? b.width / a.width : 1, ky = a.height > 0 ? b.height / a.height : 1
    return CGRect(x: b.minX + (r.minX - a.minX) * kx, y: b.minY + (r.minY - a.minY) * ky, width: r.width * kx, height: r.height * ky) }

  func down(_ e: NSEvent, _ p: CGPoint, on title: Node? = nil) {
    job = nil; onClick = nil; begun = false; start = p; before = canvas.selection
    // The release of Z goes elsewhere when the list has the keyboard, so the key itself is asked.
    if zooming, !CGEventSource.keyState(.combinedSessionState, key: 6) { zooming = false }
    if zooming { job = .zoom; return }
    let shift = e.modifierFlags.contains(.shift), deep = e.modifierFlags.contains(.command), chosen = canvas.selection
    if let f = canvas.selectionFrame, !shift || chosen.count == 1, chosen.allSatisfy(canvas.canPull), let g = canvas.grip(at: p) {
      job = .resize(g); base = f; return }
    if let title {     // a screen's name takes hold of the whole screen
      if !chosen.contains(where: { $0 === title }) { pick(shift ? joined(chosen, title) : [title]) } else { onClick = shift ? chosen.filter { $0 !== title } : [title] }
      job = .move; return }
    if !shift, let f = canvas.selectionFrame, corner(outside: f, p) != nil, canTurn() { job = .turn; base = f; return }
    var n = canvas.press(p, deep: deep, deeper: e.clickCount == 2 && !shift)
    // Inside a frame, Shift adds a neighbour of what is already selected.
    if shift, !deep, let home = chosen.last?.parent, home !== canvas.page, var k = canvas.hit(p, deep: true) { while let up = k.parent, up !== home { k = up }; if k.parent === home { n = k } }
    let has = n.map { n in chosen.contains { $0 === n } } ?? false
    if shift {
      guard let n else { job = canvas.page.map { .marquee($0, deep: deep) }; return }
      if has { onClick = chosen.filter { $0 !== n } }
      else if plain(n), !deep { onClick = joined(chosen, n); job = .marquee(n, deep: false); return }
      else { pick(joined(chosen, n)) }
      job = .move; return
    }
    // Pressing on something already selected keeps the whole selection, so it can be dragged.
    if let n, has || (!deep && chosen.contains { $0.isInside(n) && $0.pageFrame.contains(p) }) {
      if has { onClick = [n] }; job = .move; return }
    if let n, plain(n), !deep || (e.clickCount == 1 && n.parent === canvas.page) { onClick = [n]; job = .marquee(n, deep: deep); if !chosen.isEmpty { pick([]) }; return }
    pick(n.map { [$0] } ?? [])
    job = n != nil ? .move : canvas.page.map { .marquee($0, deep: deep) }
  }
  /// A screen or section with layers on it: dragging from its background draws a selection box, as on the page itself.
  private func plain(_ n: Node) -> Bool { n.hasChildren && (n.p.type == "SECTION" || (n.p.type == "FRAME" && !n.isGroup && ["CANVAS", "SECTION"].contains(n.parent?.p.type ?? ""))) }
  /// Adds a layer, leaving out ones it contains or is part of.
  private func joined(_ l: [Node], _ n: Node) -> [Node] { l.filter { !$0.isInside(n) && !n.isInside($0) } + [n] }
  private func pick(_ l: [Node], tell: Bool = true) { canvas.select(l); if tell { canvas.onSelect(canvas.selected) } }

  func dragged(_ e: NSEvent, _ p: CGPoint) {
    guard let job else { return }
    let far = hypot(p.x - start.x, p.y - start.y) * canvas.zoom >= 3
    if !begun {
      guard far else { return }; begun = true; canvas.hover(nil); if case .zoom = job {} else if case .marquee = job {} else { onClick = nil; guard begin(job) else { self.job = nil; return } }
    }
    let free = e.modifierFlags.contains(.control), shift = e.modifierFlags.contains(.shift), dx = whole(p.x - start.x), dy = whole(p.y - start.y), reach = 6 / canvas.zoom
    switch job {
    case .turn: turn(p, shift); return
    case .zoom: band.path = CGPath(rect: canvas.screen(CGRect(x: min(start.x, p.x), y: min(start.y, p.y), width: abs(p.x - start.x), height: abs(p.y - start.y))), transform: nil); return
    case .marquee(let home, let deep):
      let r = CGRect(x: min(start.x, p.x), y: min(start.y, p.y), width: abs(p.x - start.x), height: abs(p.y - start.y)), add = e.modifierFlags.contains(.shift)
      band.path = CGPath(rect: canvas.screen(r), transform: nil)
      let got = canvas.engine?.peek { inside(home, r, deep, $0) } ?? [], l = add ? before.filter { b in !got.contains { $0 === b || $0.isInside(b) || b.isInside($0) } } + got : got
      if l.count != canvas.selection.count || !zip(l, canvas.selection).allSatisfy({ $0 === $1 }) { canvas.select(l) }
      return
    case .move:
      var r = base.offsetBy(dx: dx, dy: dy); let lock = shift ? abs(dx) >= abs(dy) : nil as Bool?
      if lock == true { r.origin.y = base.minY } else if lock == false { r.origin.x = base.minX }
      drop = lock == nil ? aim(p, moved, by: CGPoint(x: dx, y: dy), free: free) : nil
      if let d = drop { show([]); show(d) } else if !free, let s = snapper { show(nil as Drop?); let (q, g) = s.move(r, reach: reach, across: lock != false, down: lock != true); r = q; show(g) } else { show([]); show(nil as Drop?) }
      canvas.ghost = r
    case .resize(let grip):
      let f = base; var r = f
      if grip.x == 0 { let m = min(dx, f.width - 1); r.origin.x += m; r.size.width -= m } else if grip.x == 1 { r.size.width = max(1, f.width + dx) }
      if grip.y == 0 { let m = min(dy, f.height - 1); r.origin.y += m; r.size.height -= m } else if grip.y == 1 { r.size.height = max(1, f.height + dy) }
      if let q = even(r, f, grip, shift) { r = q; show([]) }
      else if !free, let s = snapper { let (q, g) = s.resize(r, grip, reach: reach); r = q; show(g) } else { show([]) }
      if e.modifierFlags.contains(.option) { r = held(fromMiddle(r, f), f, CGPoint(x: 0.5, y: 0.5)); show([]) } else { r = held(r, f, grip) }
      canvas.ghost = r
    }
    canvas.drawSelection()
  }
  private func begin(_ j: Job) -> Bool {
    guard !canvas.inspecting, let g = canvas.engine, let f = canvas.selectionFrame else { return false }; base = f
    if canvas.selection.contains(where: \.isLocked) { onRefuse(Refusal("This layer is locked. Unlock it with ⇧⌘L")); return false }
    let l = g.scene.tops(canvas.selection)     // everything above a selected layer is built
    if let o = l.lazy.compactMap({ g.scene.hindrance($0) }).first { onRefuse(o); return false }
    moved = l; if case .resize = j {} else if l.contains(where: { g.scene.seated($0) }) { snapper = nil; return true }
    snapper = l.first?.parent.map { snaps($0, without: l) }; return true
  }
  private func snaps(_ parent: Node, without l: [Node]) -> Snapper {
    // Only what can be seen: lining up with something off screen would look like a fault.
    let skip = Set(l.map(ObjectIdentifier.init)), view = canvas.visiblePage, top = parent.p.type == "CANVAS", t = parent.toPage
    let near = canvas.engine?.peek { $0(parent).filter { $0.p.visible != false && $0.p.size != nil && !skip.contains(ObjectIdentifier($0)) }.map { CGRect(origin: .zero, size: $0.p.size!).applying(($0.p.transform ?? .identity).concatenating(t)) } } ?? []
    var s = Snapper(near.filter(view.intersects), inside: top || parent.isGroup ? nil : parent.pageFrame); if let g = canvas.guideEdges() { s.add(guides: g) }; return s
  }
  /// Layers a selection box picks. A screen or section counts when all of it is inside; otherwise its layers do.
  private func inside(_ home: Node, _ r: CGRect, _ deep: Bool, _ kids: (Node) -> [Node]) -> [Node] {
    var out: [Node] = []
    func go(_ n: Node) { for k in kids(n) where k.p.visible != false && k.p.size != nil && k.p.pinned != true { let f = k.pageFrame; guard f.intersects(r) else { continue }
      if deep, k.hasChildren, !r.contains(f) { go(k) } else if plain(k), !r.contains(f) { go(k) } else { out.append(k) } } }
    go(home); return out
  }
  func up(_ e: NSEvent) {
    defer { finish() }
    guard let job else { return }
    if case .zoom = job { let p = canvas.pagePoint(e), r = CGRect(x: min(start.x, p.x), y: min(start.y, p.y), width: abs(p.x - start.x), height: abs(p.y - start.y)); if begun, r.width > 0, r.height > 0 { canvas.fit(r) } else { canvas.setZoom(canvas.zoom * (e.modifierFlags.contains(.option) ? 0.5 : 2), at: canvas.convert(e.locationInWindow, from: nil)) }; return }
    guard begun else { if let l = onClick { pick(l) } else if case .marquee = job, !e.modifierFlags.contains(.shift), !canvas.selection.isEmpty { pick([]) }; return }
    if case .marquee = job { canvas.onSelect(canvas.selected); return }
    if case .turn = job { turnDone(); return }
    guard let g = canvas.ghost else { return }; canvas.ghost = nil
    if case .move = job, let d = drop { drop = nil; onDrop(d, e.modifierFlags.contains(.option)); return }
    // Let go outside any place it could go: it stays where it was.
    if case .move = job, moved.contains(where: { canvas.engine?.scene.seated($0) == true }) { return }
    if case .move = job { let dx = g.minX - base.minX, dy = g.minY - base.minY; if dx != 0 || dy != 0 { onMove(dx, dy, e.modifierFlags.contains(.option)) } }
    if case .resize = job, g != base { staying = e.modifierFlags.contains(.command); scaling ? onScale(base, g) : onResize(base, g); staying = false }
  }
  private func finish() { turnedBy = 0; drop = nil; moved = []; show(nil as Drop?); job = nil; begun = false; onClick = nil; snapper = nil; canvas.ghost = nil; band.path = nil; show([]); canvas.drawSelection() }
  func clear() { snapper = nil; show([]) }
  /// Escape during a drag puts everything back.
  func cancel() -> Bool {
    guard begun, let j = job else { return false }; if case .marquee = j { pick(before) }; if case .turn = j { onTurn(nil, base, true) }; finish(); return true }

  /// Whole points, unless that is switched off.
  private func whole(_ v: CGFloat) -> CGFloat { Prefs.whole ? v.rounded() : (v * 100).rounded() / 100 }
  // Drawing a new shape
  func startDrawing(_ p: CGPoint, in home: Node, free: Bool) -> CGPoint { snapper = snaps(home, without: []); let q = corner(p, free: free); show([]); return q }
  func corner(_ p: CGPoint, free: Bool) -> CGPoint {
    let r = CGPoint(x: whole(p.x), y: whole(p.y))
    guard !free, let s = snapper else { show([]); return r }
    let (q, g, x, y) = s.point(p, reach: 6 / canvas.zoom); show(g); return CGPoint(x: x ? q.x : r.x, y: y ? q.y : r.y)
  }

  private func show(_ d: Drop?) {
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    guard let d, let l = d.line else { slot.path = nil; return }
    func at(_ q: CGPoint) -> CGPoint { canvas.screen(CGRect(origin: q, size: .zero)).origin }
    let p = CGMutablePath(); p.move(to: at(l.0)); p.addLine(to: at(l.1)); slot.path = p
  }
  /// For the test driver.
  var dropText: String { drop.map { "into '\($0.into.p.name ?? "")' at \($0.at)\($0.seated ? "" : " by hand")" } ?? "none" }
  private func show(_ l: [Snapper.Guide]) {
    if l.isEmpty, shown.isEmpty { return }
    shown = l; let p = CGMutablePath(); var k = 0; CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    func at(_ q: CGPoint) -> CGPoint { let s = canvas.screen(CGRect(origin: q, size: .zero)).origin; return CGPoint(x: s.x.rounded() + 0.5, y: s.y.rounded() + 0.5) }
    for g in l { switch g {
      case .line(let a, let b): p.move(to: at(a)); p.addLine(to: at(b))
      case .gap(let a, let b, let s):
        let u = at(a), v = at(b), flat = abs(v.x - u.x) > abs(v.y - u.y), c: CGFloat = 3; p.move(to: u); p.addLine(to: v)
        for q in [u, v] { p.move(to: CGPoint(x: q.x - (flat ? 0 : c), y: q.y - (flat ? c : 0))); p.addLine(to: CGPoint(x: q.x + (flat ? 0 : c), y: q.y + (flat ? c : 0))) }
        if k == labels.count { let t = CATextLayer(); t.font = NSFont.systemFont(ofSize: 11, weight: .semibold); t.fontSize = 11; t.alignmentMode = .center; t.contentsScale = 2; t.cornerRadius = 4; t.backgroundColor = Self.tint; t.foregroundColor = NSColor.white.cgColor; canvas.layer?.addSublayer(t); labels.append(t) }
        let t = labels[k], w = CGFloat(s.count) * 7 + 10; k += 1; t.string = s; t.isHidden = false
        // Beside the gap when it is too small to hold the number.
        let tight = hypot(v.x - u.x, v.y - u.y) < (flat ? w : 16) + 6, m = CGPoint(x: (u.x + v.x) / 2, y: (u.y + v.y) / 2)
        t.frame = CGRect(x: (m.x - w / 2 + (tight && !flat ? w / 2 + 6 : 0)).rounded(), y: (m.y - 8 + (tight && flat ? 15 : 0)).rounded(), width: w, height: 16) } }
    for t in labels.dropFirst(k) { t.isHidden = true }
    lines.path = p
  }
  /// The size label would only get in the way of the distances.
  var moving: Bool { if begun, case .move? = job { return true }; return false }
  /// For the test driver.
  var guideText: String { shown.map { switch $0 { case .line(let a, let b): return String(format: "line %.1f,%.1f to %.1f,%.1f", a.x, a.y, b.x, b.y); case .gap(_, _, let s): return "gap \(s)" } }.joined(separator: "; ") }
}
