import AppKit
import FigCodec

/// Selecting, moving and resizing on the canvas.
final class Arranger {
  /// Z is held: a drag shows that part, a press goes closer.
  var zooming = false
  private enum Job { case move, turn, pivot, zoom, resize(CGPoint), lean(CGPoint, Slant), marquee(Node, deep: Bool) }
  unowned let canvas: Canvas
  private var job: Job?, start = CGPoint.zero, base = CGRect.zero, begun = false, before: [Node] = []
  /// Selected on release if the pointer has not moved.
  private var onClick: [Node]?
  var turnedBy: CGFloat = 0, pointing = 0
  /// ⌘ is held in a resize: what is in the frame stays where it is, and a picture is cropped.
  private(set) var staying = false
  /// ⌃ held while resizing: a locked aspect ratio doesn't count for this once. https://help.figma.com/hc/en-us/articles/360039956914
  private(set) var loose = false
  func free(_ keys: NSEvent.ModifierFlags) { loose = keys.contains(.control) && !keys.contains(.shift) && !scaling }
  var from: CGPoint { start }
  private(set) lazy var pivot = Pivot(canvas)
  /// A side in auto layout catches at the size of all the room there is.
  private(set) lazy var full = FillSnap(canvas)
  /// The point of the page the layers are being turned about.
  private(set) var about = CGPoint.zero
  /// Turns what is selected by an angle, about a point. nil takes it back; true at the end.
  var onTurn: (CGFloat?, CGPoint, Bool) -> Void = { _, _, _ in }
  /// What the one layer being resized lines up with in itself.
  private var own: OwnSnaps?
  private var snapper: Snapper?, drop: Drop?, moved: [Node] = []
  /// The frame whose layers the moving ones line up with, and which frames were asked whether they take them.
  private weak var beside: Node?; var vetted: [ObjectIdentifier: Bool] = [:], vettedCopies = false
  /// The pointer during a drag, for keys that change what happens without moving it.
  private var last: CGPoint?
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

  /// With Shift, what matches the selection: a box takes only these.
  private var twins: [Node] = []
  func down(_ e: NSEvent, _ p: CGPoint, on title: Node? = nil) {
    twins = e.modifierFlags.contains(.shift) ? canvas.twins : []; job = nil; onClick = nil; begun = false; start = p; before = canvas.selection
    // The release of Z goes elsewhere when the list has the keyboard, so the key itself is asked.
    if zooming, !CGEventSource.keyState(.combinedSessionState, key: 6) { zooming = false }
    if zooming { job = .zoom; return }
    if pivot.contains(p) { job = .pivot; return }
    let shift = e.modifierFlags.contains(.shift), deep = e.modifierFlags.contains(.command), chosen = canvas.selection
    if let f = canvas.gripFrame, !shift || canvas.gripped.count == 1 || !canvas.marks.isEmpty, canvas.gripped.allSatisfy(canvas.canPull), let g = canvas.grip(at: p, squares: title != nil || e.clickCount == 2) {
      if let s = canvas.slant { job = .lean(g, s) } else { job = .resize(g) }; base = f; return }
    if let title {     // a screen's name takes hold of the whole screen
      if !chosen.contains(where: { $0 === title }) { pick(shift ? joined(chosen, title) : [title]) } else { onClick = shift ? without(chosen, title) : [title] }
      job = .move; return }
    if !shift, let f = canvas.selectionFrame, corner(outside: f, p) != nil, canTurn() { job = .turn; base = f; about = pivot.spot ?? CGPoint(x: f.midX, y: f.midY); return }
    var n = canvas.press(p, deep: deep, deeper: e.clickCount == 2 && !shift)
    // A chosen slice is moved from anywhere inside it. A click without moving takes what lies under it.
    if !shift, let s = chosen.first(where: \.isSlice), s.pageFrame.contains(p), n !== s { onClick = n.map { [$0] } ?? []; job = .move; return }
    // Inside a frame, Shift adds a neighbour of what is already selected.
    if shift, !deep, let home = chosen.last?.parent, home !== canvas.page, var k = canvas.hit(p, deep: true) { while let up = k.parent, up !== home { k = up }; if k.parent === home { n = k } }
    let has = n.map { n in chosen.contains { $0 === n } } ?? false
    if shift {
      // A matching layer is taken at once, however deep it is.
      // Several layers keep their proportions too: a drag from a square resizes them, a click there still takes the layer under it out. https://help.figma.com/hc/en-us/articles/4402723791511
      let square = title == nil && (has || n == nil) && canvas.gripped.allSatisfy(canvas.canPull) ? canvas.grip(at: p, squares: true) : nil; func hold(_ g: CGPoint) { base = canvas.gripFrame ?? base; if let s = canvas.slant { job = .lean(g, s) } else { job = .resize(g) } }
      if title == nil, !deep, !has, let t = twins.last(where: { $0.pageFrame.contains(p) }) { pick(chosen + [t]); job = .move; return }
      guard let n else { if let square { hold(square); return }; job = canvas.page.map { .marquee($0, deep: deep) }; return }
      if has { onClick = without(chosen, n); if let square { hold(square); return } }
      else if plain(n), !deep { onClick = joined(chosen, n); job = .marquee(n, deep: false); return }
      else { pick(joined(chosen, n)) }
      job = .move; return
    }
    // Pressing on something already selected keeps the whole selection, so it can be dragged.
    if let n, has || (!deep && chosen.contains { $0.isInside(n) && $0.pageFrame.contains(p) }) {
      if has { onClick = [n] }; job = .move; return }
    // "Use deep select to select a nested child layer or the top-level frame": without ⌘ a click there only takes one while another one is selected.
    if let n, plain(n), !deep || (e.clickCount == 1 && n.parent === canvas.page) { onClick = deep || n.p.type == "SECTION" || chosen.contains(where: { plain($0) && $0.p.type == "FRAME" }) ? [n] : []; job = .marquee(n, deep: deep); if !chosen.isEmpty { pick([]) }; return }
    pick(n.map { [$0] } ?? [])
    job = n != nil ? .move : canvas.page.map { .marquee($0, deep: deep) }
  }
  /// A screen or section with layers on it: dragging from its background draws a selection box, as on the page itself.
  private func plain(_ n: Node) -> Bool { n.hasChildren && (n.p.type == "SECTION" || (n.p.type == "FRAME" && !n.isGroup && ["CANVAS", "SECTION"].contains(n.parent?.p.type ?? ""))) }
  /// Adds a layer, leaving out ones it contains or is part of.
  private func joined(_ l: [Node], _ n: Node) -> [Node] { l.filter { !$0.isInside(n) && !n.isInside($0) } + [n] }
  /// Leaves a layer out, and with Multi-edit variants the ones that match it.
  private func without(_ l: [Node], _ n: Node) -> [Node] { let m = mates(n); return l.filter { k in !m.contains { $0 === k } } }
  var mates: (Node) -> [Node] = { [$0] }, onLead: (CGPoint) -> Void = { _ in }, keeps: () -> Bool = { false }
  private func pick(_ l: [Node], tell: Bool = true) { canvas.select(l); if tell { canvas.onSelect(canvas.selected) } }

  // Without the mouse, see KeyCursor.
  /// Takes what a click at this place would. `add` puts it with the others, or takes it out again.
  func take(_ p: CGPoint, add: Bool) {
    let n = canvas.press(p, deep: false, deeper: false), l = canvas.selection; guard add else { pick(n.map { [$0] } ?? []); return }
    if let n { pick(l.contains { $0 === n } ? without(l, n) : joined(l, n)) } }
  /// A selection box from one point to another, as if it were dragged.
  func box(_ a: CGPoint, _ b: CGPoint) {
    if !begun { guard let p = canvas.page else { return }; twins = []; onClick = nil; before = canvas.selection; job = .marquee(p, deep: false); begun = true }; start = a; dragged(b, []) }
  /// What it took stays chosen.
  func endBox() { guard begun, case .marquee = job else { return }; canvas.onSelect(canvas.selected); finish(); canvas.arrows?.boxDone() }
  func showBox(_ a: CGPoint, _ b: CGPoint) { if begun { band.path = CGPath(rect: canvas.screen(CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))), transform: nil) } }

  func dragged(_ e: NSEvent, _ p: CGPoint) { dragged(p, e.modifierFlags) }
  /// Letting go of ⌥ a moment before the button still makes the copy: Figma's release notes, July 2021. They don't say how long before.
  private var optionAt = 0.0, option = false
  private func copies(_ e: NSEvent) -> Bool { e.modifierFlags.contains(.option) || CACurrentMediaTime() - optionAt < 0.15 }
  /// A key was pressed or let go in the middle of a drag.
  func again(_ f: NSEvent.ModifierFlags) { if begun, let last { dragged(last, f) } }
  var isDragging: Bool { begun }
  private func dragged(_ p: CGPoint, _ keys: NSEvent.ModifierFlags) {
    guard let job else { return }; last = p; if option || keys.contains(.option) { optionAt = CACurrentMediaTime() }; option = keys.contains(.option)     // also when the pointer rested before ⌥ went up
    let far = hypot(p.x - start.x, p.y - start.y) * canvas.zoom >= 3
    if !begun {
      guard far else { return }; begun = true; canvas.hover(nil); if case .zoom = job {} else if case .marquee = job {} else if case .pivot = job { pivot.take() } else { onClick = nil; guard begin(job) else { self.job = nil; return } }
    }
    let free = keys.contains(.control), shift = keys.contains(.shift), dx = whole(p.x - start.x), dy = whole(p.y - start.y), reach = 6 / canvas.zoom
    switch job {
    case .turn: turn(p, shift); return
    case .lean(let g, let s): let to = lean(g, CGPoint(x: p.x - start.x, y: p.y - start.y), keys, from: s), still = keys.contains(.command); if to != leaning || still != staying { leaning = to; staying = still; if !scaling { onLean(s, to, false) } else { let w = Self.scale(s.box, to.box); lift.grow(w?.k ?? 1, w?.about.applying(s.to) ?? .zero, into: cutting(moved.first?.parent)) } }
    case .pivot: pivot.drag(p, free: free); return
    case .zoom: band.path = CGPath(rect: canvas.screen(CGRect(x: min(start.x, p.x), y: min(start.y, p.y), width: abs(p.x - start.x), height: abs(p.y - start.y))), transform: nil); return
    case .marquee(let home, let deep):
      let r = CGRect(x: min(start.x, p.x), y: min(start.y, p.y), width: abs(p.x - start.x), height: abs(p.y - start.y)), add = keys.contains(.shift)
      band.path = CGPath(rect: canvas.screen(r), transform: nil)
      let got = add && !twins.isEmpty ? twins.filter { $0.pageFrame.intersects(r) } : canvas.engine?.peek { inside(home, r, deep, $0) } ?? [], l = add ? before.filter { b in !got.contains { $0 === b || $0.isInside(b) || b.isInside($0) } } + got : got
      if l.count != canvas.selection.count || !zip(l, canvas.selection).allSatisfy({ $0 === $1 }) { canvas.select(l) }
      canvas.arrows?.box(got.isEmpty ? r : nil)     // connections, where it touches no layer
      return
    case .move:
      var r = base.offsetBy(dx: dx, dy: dy); let lock = shift ? abs(dx) >= abs(dy) : nil as Bool?
      if lock == true { r.origin.y = base.minY } else if lock == false { r.origin.x = base.minX }
      drop = aim(p, moved, by: CGPoint(x: dx, y: dy), free: free, keep: canvas.space || keeps(), any: keys.contains(.command), copy: keys.contains(.option)); show(drop); line(up: drop)
      if drop?.seated != true, !free, let s = snapper { let (q, g) = s.move(r, from: base, reach: reach, across: lock != false, down: lock != true, whole: landsWhole); r = q; show(g) } else { show([]) }
      let by = CGPoint(x: r.minX - base.minX, y: r.minY - base.minY); drop?.by = by; canvas.ghost = r; onCarry(by, drop?.into)
      // Cut off by the frame they would go into, but not while a line shows their place in auto layout.
      let home = drop?.into ?? moved.first?.parent; lift.move(by, copies: keys.contains(.option), into: drop?.line != nil ? nil : cutting(home))
    case .resize(let grip):
      let f = base; var r = f; self.free(keys)
      if grip.x == 0 { let m = min(dx, f.width - 1); r.origin.x += m; r.size.width -= m } else if grip.x == 1 { r.size.width = max(1, f.width + dx) }
      if grip.y == 0 { let m = min(dy, f.height - 1); r.origin.y += m; r.size.height -= m } else if grip.y == 1 { r.size.height = max(1, f.height + dy) }
      let bare = r
      if let q = free && !shift ? nil : even(r, f, grip, shift) { r = q; show([]) }
      else if !free, snapper != nil || own != nil { let (q, g) = (snapper ?? Snapper()).resize(r, from: f, grip, reach: reach, whole: landsWhole, own: keys.contains(.option) ? nil : own, still: keys.contains(.command)); r = q; show(g) } else { show([]) }
      if keys.contains(.option) { r = held(fromMiddle(r, f), f, CGPoint(x: 0.5, y: 0.5)); show([]) } else { r = held(r, f, grip) }
      let (fuller, other) = roomy(r, bare, from: f, grip, keys); r = fuller; if other { tried = nil }
      canvas.ghost = r; if scaling { let w = Self.scale(f, r); lift.grow(w?.k ?? 1, w?.about ?? .zero, into: cutting(moved.first?.parent)); onScaling(w?.k ?? 1, w?.about ?? .zero) } else if r != tried || staying != keys.contains(.command) { tried = r; staying = keys.contains(.command); onTry(base, r) }
    }
    canvas.drawSelection()
  }
  /// The box while an edge is pulled. Along that way it is where the pointer is; the other way it is as large as the layer has become: a text gets more lines, and a frame grows with what is in it.
  func pulled(_ now: CGRect) -> CGRect? {
    guard var r = canvas.ghost else { return nil }; guard case .resize(let grip)? = job, begun, !scaling else { return r }
    if grip.y == 0.5, r.minY == base.minY, r.height == base.height { r.origin.y = now.minY; r.size.height = now.height }; if grip.x == 0.5, r.minX == base.minX, r.width == base.width { r.origin.x = now.minX; r.size.width = now.width }
    return r }
  /// The frame that cuts off what is in it, on the page.
  private func cutting(_ h: Node?) -> CGRect? { !canvas.lead.isEmpty ? nil : h.flatMap { $0.clips && !$0.isGroup ? $0.pageFrame : nil } }
  /// How much larger one box is than another, and the point that stays. nil where nothing changes.
  static func scale(_ a: CGRect, _ b: CGRect) -> (k: CGFloat, about: CGPoint)? {
    guard a.width > 0 || a.height > 0 else { return nil }; let k = a.width >= a.height ? b.width / a.width : b.height / a.height; guard abs(k - 1) > 1e-6 else { return nil }
    return (k, CGPoint(x: (b.minX - k * a.minX) / (1 - k), y: (b.minY - k * a.minY) / (1 - k))) }
  private func begin(_ j: Job) -> Bool {
    if case .move = j { onLead(start) }
    defer { if case .resize = j, !scaling, let g = canvas.engine { full.remember(moved); full.begin(moved, base, g) } }
    guard !canvas.inspecting, let g = canvas.engine, let whole = canvas.selectionFrame else { return false }; base = whole; if case .resize = j { base = canvas.gripFrame ?? whole }; first = one?.p.size
    if canvas.selection.contains(where: \.isLocked) { onRefuse(.locked); return false }
    let l = g.scene.tops(canvas.selection)     // everything above a selected layer is built
    if let o = l.lazy.compactMap({ g.scene.hindrance($0) }).first { onRefuse(o); return false }
    let lead = canvas.lead; if case .lean = j { moved = l; if scaling { lift.begin(l) }; return true }
    moved = lead.isEmpty ? l : g.scene.tops(lead); if case .move = j { lift.begin(l) } else if case .resize = j, scaling { lift.begin(moved) }; vetted = [:]; beside = l.first?.parent; if case .resize = j {} else if l.contains(where: { g.scene.seated($0) }) { snapper = nil; return true }
    snapper = beside.map { snaps($0, without: l) }; if case .resize = j, l.count == 1 { own = g.scene.ownSnaps(l[0]) }; return true
  }
  /// Lines up with the layers of the frame the moving ones would go into.
  private func line(up d: Drop?) {
    let home = moved.first?.parent, to = d?.into ?? home; guard to !== beside || snapper == nil, let g = canvas.engine else { return }; beside = to
    snapper = d?.seated == true || d == nil && moved.contains { g.scene.seated($0) } ? nil : to.map { snaps($0, without: moved) } }
  private func snaps(_ parent: Node, without l: [Node]) -> Snapper {
    // Only what can be seen: lining up with something off screen would look like a fault.
    let skip = Set(l.map(ObjectIdentifier.init)), view = canvas.visiblePage, top = parent.p.type == "CANVAS", t = parent.toPage
    let near = !Prefs.snapsLayers ? [] : canvas.engine?.peek { $0(parent).filter { $0.p.visible != false && $0.p.size != nil && !skip.contains(ObjectIdentifier($0)) }.map { CGRect(origin: .zero, size: $0.p.size!).applying(($0.p.transform ?? .identity).concatenating(t)) } } ?? []
    var s = Snapper(near.filter(view.intersects), inside: top || parent.isGroup || !Prefs.snapsLayers ? nil : parent.pageFrame); if let g = canvas.guideEdges() { s.add(guides: g) }; return s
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
    if case .marquee = job { canvas.onSelect(canvas.selected); canvas.arrows?.boxDone(); return }
    if case .turn = job { turnDone(); return }
    if case .pivot = job { pivot.drop(); return }
    if case .lean(_, let s) = job { lift.land(); staying = e.modifierFlags.contains(.command); onLean(s, leaning, true); return }
    // Where a copy may land is not where the layer itself may: when ⌥ changed since the pointer last moved, the place is looked for once more.
    let asCopy = copies(e); if case .move = job, asCopy != vettedCopies, let last { dragged(last, asCopy ? e.modifierFlags.union(.option) : e.modifierFlags.subtracting(.option)) }
    guard let g = canvas.ghost else { return }; canvas.ghost = nil; lift.land()
    if case .move = job, let d = drop { drop = nil; onDrop(d, asCopy); return }
    // Let go outside any place it could go: it stays where it was.
    if case .move = job, moved.contains(where: { canvas.engine?.scene.seated($0) == true }) { return }
    if case .move = job { let dx = g.minX - base.minX, dy = g.minY - base.minY; if dx != 0 || dy != 0 { onMove(dx, dy, asCopy) } }
    if case .resize = job, g != base { staying = e.modifierFlags.contains(.command); scaling ? onScale(base, g) : onResize(base, g); staying = false } else if case .resize = job { onStopTry() }
  }
  /// The layers go along with the box while it is dragged. What was tried last, and the size of the only layer before.
  private(set) lazy var lift = Lift(canvas)
  /// How large a picture of the layers has become with the scale tool, and around which point. 1: it is over.
  var onScaling: (CGFloat, CGPoint) -> Void = { _, _ in }
  var onCarry: (CGPoint, Node?) -> Void = { _, _ in }, onTry: (CGRect, CGRect) -> Void = { _, _ in }, onStopTry: () -> Void = {}; private var tried: CGRect?; private(set) var first: CGSize?
  private func finish() { loose = false; option = false; full.clear(); if begun { lift.land(); if case .move = job { onCarry(.zero, nil) } else if scaling, case .resize = job { onScaling(1, .zero) } }; leaning = nil; own = nil; tried = nil; staying = false; turnedBy = 0; drop = nil; moved = []; vetted = [:]; beside = nil; last = nil; show(nil as Drop?); job = nil; begun = false; onClick = nil; snapper = nil; canvas.ghost = nil; band.path = nil; show([]); canvas.drawSelection() }
  func clear() { snapper = nil; show([]) }
  /// The slanted box as it is being dragged.
  private(set) var leaning: Slant?; var onLean: (Slant, Slant?, Bool) -> Void = { _, _, _ in }
  /// Escape during a drag puts everything back.
  func cancel() -> Bool {
    guard begun, let j = job else { return false }; if case .marquee = j { canvas.arrows?.box(nil); pick(before) }; if case .turn = j { onTurn(nil, about, true) }; if case .pivot = j { pivot.putBack() }; if case .resize = j { onStopTry() }; if case .lean = j { onStopTry() }; finish(); return true }

  /// Whole points, unless that is switched off. Frames, sections and components always land on them.
  var landsWhole: Bool { Prefs.whole || ["FRAME", "SECTION"].contains(canvas.shape ?? "") || moved.contains { ["FRAME", "SECTION", "SYMBOL"].contains($0.p.type ?? "") && !$0.isGroup } }
  /// A half always goes the same way, also left of 0 and above it: 100 points drawn are 100 wide wherever they are drawn.
  private func whole(_ v: CGFloat) -> CGFloat { landsWhole ? (v + 0.5).rounded(.down) : (v * 100).rounded() / 100 }
  // Drawing a new shape
  func startDrawing(_ p: CGPoint, in home: Node, free: Bool) -> CGPoint { snapper = snaps(home, without: []); let q = corner(p, free: free); show([]); return q }
  func corner(_ p: CGPoint, free: Bool) -> CGPoint {
    let r = CGPoint(x: whole(p.x), y: whole(p.y))
    guard !free, let s = snapper else { show([]); return r }
    let (q, g, x, y) = s.point(p, reach: 6 / canvas.zoom, whole: landsWhole); show(g); return CGPoint(x: x ? q.x : r.x, y: y ? q.y : r.y)
  }

  private func show(_ d: Drop?) {
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    canvas.receive(d.flatMap { d in d.into.p.type == "CANVAS" || moved.allSatisfy { canvas.engine?.scene.room($0) === d.into } ? nil : d.into })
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
        if k == labels.count { let t = CATextLayer(); t.font = UI.font(11, .semibold); t.fontSize = 11; t.alignmentMode = .center; t.contentsScale = UI.sharp; t.cornerRadius = 4; t.backgroundColor = Self.tint; t.foregroundColor = NSColor.white.cgColor; canvas.layer?.addSublayer(t); labels.append(t) }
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
