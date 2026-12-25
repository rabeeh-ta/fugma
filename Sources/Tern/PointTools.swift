import AppKit
import FigCodec
import simd

/// The tools for the points of a shape beside moving and drawing: bending, the lasso, measuring, and going on to another shape.
extension PointEditor {
  /// What the Bend tool would take hold of.
  enum Aim { case point(Int), piece(Int, Float) }
  /// Whether a press bends. Holding Command does it with every tool but the pencil.
  var bends: Bool { tool == .bend || keys.contains(.command) && tool != .pencil && node != nil }

  /// The arrow with a small curve beside it.
  static let bending: NSCursor = {
    let a = NSCursor.arrow, z = a.image.size, mark = Icons.image("tern.point.bend", 12, .black), halo = Icons.image("tern.point.bend", 12, .white)
    let im = NSImage(size: NSSize(width: z.width + 14, height: z.height + 8), flipped: true) { _ in
      a.image.draw(in: NSRect(origin: .zero, size: z), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil); let at = NSPoint(x: a.hotSpot.x + 9, y: a.hotSpot.y + 7)
      for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] { halo?.draw(at: NSPoint(x: at.x + CGFloat(dx), y: at.y + CGFloat(dy)), from: .zero, operation: .sourceOver, fraction: 1) }; mark?.draw(at: at, from: .zero, operation: .sourceOver, fraction: 1); return true }
    return NSCursor(image: im, hotSpot: a.hotSpot) }()

  // MARK: Under the pointer

  /// Shows what a press would do with the keys that are held: what would bend, which other shape would open, and how far away the place is.
  func retarget() {
    guard superview != nil else { return }; var found: Aim?, other: Node?, far: (from: CGRect, to: CGPoint)?
    if grab == nil, let v = spotted, !canvas.hand, !canvas.space { let p = onPage(v); aimPart(at: p); if samples { other = stroked(at: p, wait: false) }
      if bends { if handle(at: p) == nil { found = bendable(at: p); if found == nil, keys.contains(.command), tool != .pen || from == nil { other = neighbor(at: p, wait: false) } } }
      else if tool == .cut { found = breakable(at: p) }
      else if keys.contains(.option), tool != .build, boxSpot(at: p) == nil { far = span(to: p) }
      else if keys.contains(.shift), tool == .move, node != nil, boxSpot(at: p) == nil, handle(at: p) == nil, bendable(at: p) == nil, let n = neighbor(at: p, wait: false, others: false), !nodes.contains(where: { $0 === n }) || parts.count > 1 { other = n } }; boxCursor(); showBox()
    if tool == .paint { aimPaint(!bends && !canvas.hand && !canvas.space ? spotted.map(onPage) : nil) } else if brush.edge.path != nil { brush.clear() }
    aimErase(tool == .erase && !bends && !canvas.hand && !canvas.space ? spotted.map(onPage) : nil)
    aimWidth(!bends && !canvas.hand && !canvas.space ? spotted.map(onPage) : nil)
    aimBuild(!bends && !canvas.hand && !canvas.space ? spotted.map(onPage) : nil)
    aimed = found; if canvas.hovered !== other { canvas.hover(other) }
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    let l = CGMutablePath(); switch found { case .point(let i)?: let c = spot(shape.net.points[i].at); l.addEllipse(in: CGRect(x: c.x - 7, y: c.y - 7, width: 14, height: 14)); case .piece(let i, let t)?: if tool == .cut, !bends { let c = spot(shape.net.place(i, t)); l.addEllipse(in: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)) } else { curve(i, l) }; case nil: break }
    hot.path = l.isEmpty ? nil : l
    if let far { gauge.show(from: far.from, to: far.to, on: canvas) } else { gauge.clear() } }

  // MARK: Measuring

  /// From the chosen points to the point under the pointer, to the place on a line, or to where a press would put a new point.
  private func span(to p: CGPoint) -> (from: CGRect, to: CGPoint)? {
    let drawing = tool == .pen && from != nil, roots = tool == .pencil ? [] : drawing ? [from!] : chosen, spots = tool == .pencil ? [] : drawing ? [page(shape.net.points[from!].at)] : chosenSpots; guard !spots.isEmpty, node != nil || drawing else { return nil }
    let box = spots.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
    if let i = point(at: p) { return roots.contains(i) ? nil : (box, page(shape.net.points[i].at)) }
    if !drawing, let s = shape.net.nearest(own(p), within: 6 * unit) { return (box, page(shape.net.place(s.piece, s.t))) }
    guard tool == .pen || tool == .move && spots.count == 1 else { return nil }; return (box, landing(p, keys)) }
  /// Where a new point comes to lie.
  private func landing(_ p: CGPoint, _ f: NSEvent.ModifierFlags) -> CGPoint { if unlined { collect(moving: false) }; defer { guides = [] }; return tool == .pen ? aim(p, f) : snap(p, f) }
  /// A new point, with a line to it from the chosen one.
  func add(at p: CGPoint, from k: Int, _ f: NSEvent.ModifierFlags) {
    let q = own(landing(p, f)), n = shape.net.points.count; guard q != shape.net.points[k].at else { return }; change { $0.points.append(.init(at: q)); $0.connect(k, n) }; only([n]); commit() }

  // MARK: Bending

  func bendable(at p: CGPoint) -> Aim? { if let i = point(at: p) { return .point(i) }; return shape.net.nearest(own(p), within: 6 * unit).map { .piece($0.piece, $0.t) } }
  /// Takes hold of a point or a line to bend it. False when there is none.
  func bend(at p: CGPoint) -> Bool {
    switch bendable(at: p) {
    case .point(let i)?: only([i]); grab = .curl(i); hold([i])
    case .piece(let i, let t)?: let s = shape.net.pieces[i]; only([s.a, s.b]); grab = .bow(i, t); hold([s.a, s.b])
    case nil: return false }
    tell(); return true }
  /// The lines a drag changes, as they were.
  func back() { for i in live?.pieces ?? [] { shape.net.pieces[i] = base.net.pieces[i] } }
  /// Pulls handles out of a point. Which line goes with the pointer is settled when the drag begins. With Option only that one bends.
  func curl(_ i: Int, _ p: CGPoint, _ f: NSEvent.ModifierFlags) {
    let at = shape.net.points[i].at, v = own(f.contains(.shift) ? Editor.straight(page(at), p) : p) - at; if sides.isEmpty { sides = base.net.pulled(i, towards: v) }; back()
    for s in sides where s.side > 0 || !f.contains(.option) { shape.net.turn(s.piece, s.starts, to: v * s.side, mirror: 0) } }
  func bow(_ i: Int, _ t: Float, _ p: CGPoint, _ f: NSEvent.ModifierFlags) { let q = f.contains(.shift) ? Editor.straight(start, p) : p; back(); free = shape.net.bow(i, at: t, by: own(q) - own(start)) { self.base.mirror(of: $0) } }
  /// A click on a point makes a curve of a corner and a corner of a curve.
  func toggle(_ i: Int) {
    let l = shape.net.ways(i), curved = l.contains { shape.net.handle($0.piece, $0.starts) != .zero }; change { $0.bend([i], !curved) }; mirror([i], !curved && l.count == 2 ? 2 : 0); commit() }
  /// A click on a straight line gives it handles to drag. One that is curved shows those it has.
  func soften(_ i: Int) {
    var made = false; change { made = $0.soften(i) }; guard made else { show(); return }; let s = shape.net.pieces[i]; mirror([s.a, s.b].filter { tied($0) > 0 }, 0); commit() }
  func loosen() { if !free.isEmpty { mirror(free.sorted(), 0) }; free = [] }

  // MARK: Handles

  /// A press on a handle. With Shift several are chosen, and then they all go the way of the one that is dragged.
  func press(_ h: Handle, _ f: NSEvent.ModifierFlags) {
    if f.contains(.shift) { if picks.contains(h) { onClick = { [unowned self] in picks.removeAll { $0 == h } } } else { picks.append(h) } } else if pickCount > 1, picks.contains(h) { onClick = { [unowned self] in parts.forEach { $0.picks = [] }; picks = [h] } } else { parts.forEach { $0.picks = [] }; picks = [h] }
    func root(_ h: Handle) -> Int { let s = shape.net.pieces[h.piece]; return h.starts ? s.a : s.b }
    if pickCount > 1 { grab = .handles; each { hold(Set(picks.map(root))) } } else { grab = .handle(h); let s = shape.net.pieces[h.piece]; hold(Set(ways(root(h))).union([s.a, s.b])) }
    show() }
  func moveHandles(_ p: CGPoint, _ f: NSEvent.ModifierFlags) {
    guard !picks.isEmpty else { return }
    let d = own(f.contains(.shift) ? Editor.straight(start, p) : p) - own(start); back(); free = []
    for h in picks { shape.net.turn(h.piece, h.starts, to: base.net.handle(h.piece, h.starts) + d, mirror: 0) }
    // One that isn't chosen follows as its point says. Two of the same point no longer mirror each other.
    for h in picks { let s = shape.net.pieces[h.piece], k = h.starts ? s.a : s.b, l = shape.net.ways(k), o = l.filter { $0.piece != h.piece || $0.starts != h.starts }; guard o.count == 1, tied(k) > 0 else { continue }
      if f.contains(.option) || picks.contains(Handle(piece: o[0].piece, starts: o[0].starts)) { free.insert(k) } else { shape.net.turn(h.piece, h.starts, to: shape.net.handle(h.piece, h.starts), mirror: tied(k), meets: l) } } }

  // MARK: Lasso

  func beginLasso(_ p: CGPoint, _ f: NSEvent.ModifierFlags) { grab = .lasso; var l: [CGPoint] = []; each { l += shape.net.points.map { page($0.at) } }; lasso = Lasso(around: l, from: p); if !f.contains(.shift) { chooseNone() }; tell() }
  /// Chooses what the line goes around so far. A line between points counts with both its ends. With Shift it turns points on and off, as a box does.
  func goAround(_ p: CGPoint, _ f: NSEvent.ModifierFlags) {
    if let q = lasso?.line.last, hypot(q.x - p.x, q.y - p.y) * canvas.zoom >= 1.5 { lasso?.add(p) }; guard let l = lasso else { return }
    let b = CGMutablePath(); b.addLines(between: l.line.map(inView)); b.closeSubpath(); CATransaction.begin(); CATransaction.setDisableActions(true); band.path = b; CATransaction.commit()
    // The places of all shapes come after each other.
    let inside = l.inside; var first = 0, new = false; each { let n = shape.net.points.count, got = Set(inside.lazy.filter { $0 >= first && $0 < first + n }.map { $0 - first }), all = f.contains(.shift) ? before.symmetricDifference(got) : got; first += n; if all != chosen { chosen = all; new = true } }
    if new { still.path = nil; show() } }

  // MARK: Another shape

  /// The shape that shows under a place, however deep it lies. Whatever covers it is in the way; what can be seen through is not.
  /// Those that are open are looked through, unless `others` is false.
  func neighbor(at p: CGPoint, wait: Bool, others: Bool = true) -> Node? {
    guard let g = editor.engine, let top = canvas.page else { return nil }; let own = others ? nodes : [], reach = 6 / canvas.zoom; enum Hit { case shape(Node), wall }
    func go(_ n: Node, _ p: CGPoint) -> Hit? {
      guard !own.contains(where: { $0 === n }), n.p.visible != false, n.p.pinned != true, let t = n.p.transform, abs(t.a * t.d - t.b * t.c) > 1e-9 else { return nil }
      let q = p.applying(t.inverted()), box = CGRect(origin: .zero, size: n.p.size ?? .zero).contains(q); if n.clips, !box { return nil }
      func shows() -> Bool { let u = n.toPage; return g.scene.touches(n, at: q, within: reach / max(sqrt(abs(u.a * u.d - u.b * u.c)), 1e-9)) }
      if n.hasChildren { for k in n.stacked(n.children).reversed() { if let h = go(k, q) { return h } }; return (n.isCombined ? shows() : box) && (n.p.fills ?? []).contains(where: \.visible) ? .wall : nil }
      guard n.p.type == "TEXT" ? box : shows() else { return nil }; return editor.hasPoints(n) ? .shape(n) : .wall }
    func look() -> Node? { for k in top.children.reversed() { if let h = go(k, p) { if case .shape(let n) = h { return n }; return nil } }; return nil }
    return wait ? g.sync(look) : g.brief(0.003, look) ?? nil }
  /// Goes on with the shape under the pointer, with the same tool. False when there is none, and then everything stays.
  func openOther(at p: CGPoint) -> Bool {
    guard node != nil, let n = neighbor(at: p, wait: true) else { return false }; let t = tool, e = editor; e.editPoints(n); guard e.points !== self else { return true }     // it can't be changed, and a message says why
    e.reveal(n); if t == .pen { e.tool(shape: "PEN") } else if t != .move { e.pointTool(t) }; return true }
}

extension Editor {
  /// The tools that only work on a shape that is open.
  func pointTool(_ t: PointEditor.Tool) { guard let p = points, p.node != nil, !t.draws else { return }; tool(); guard points === p else { return }; if t == .width { p.chooseNone() }; p.take(t); p.tell(); if t != .move { dock.show("") } }
}
