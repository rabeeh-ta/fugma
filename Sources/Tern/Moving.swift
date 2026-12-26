import AppKit
import FigCodec

extension Pace {
  /// The system runs the movement itself, so it stays even while the app is busy.
  func animation(_ key: String, _ from: Any, _ to: Any) -> CAAnimation {
    let a: CABasicAnimation
    switch curve {
    case .spring(let m, let k, let c): let s = CASpringAnimation(keyPath: key); s.mass = m; s.stiffness = k; s.damping = c; a = s
    case .bezier(let x1, let y1, let x2, let y2): a = CABasicAnimation(keyPath: key); a.timingFunction = CAMediaTimingFunction(controlPoints: Float(x1), Float(y1), Float(x2), Float(y2))
    case .hold: a = CABasicAnimation(keyPath: key); a.timingFunction = CAMediaTimingFunction(controlPoints: 1, 0, 1, 0) }
    a.fromValue = from; a.toValue = to; a.duration = time; a.fillMode = .both; return a }
}

/// A movement on the screen: the parts of a `Motion` as layers, over the canvas until that shows the end of it.
final class Moving {
  private final class Part { let holder = CALayer(); var fill, edge, ink, old, new: CALayer?, gone = false }
  let layer = CALayer(), area: CGRect, pace: Pace, root: String; private(set) var ended = false
  private let clip = CALayer(); private var parts: [String: Part] = [:]; private let before: Moving?, ready: [ObjectIdentifier: AnyObject]
  private var space = ColorProfile.srgb.space
  private func color(_ c: [CGFloat]) -> CGColor { CGColor(colorSpace: space, components: c)! }

  /// `before` is a movement that is cut short: parts start from where they are just now.
  init(_ m: Motion, _ p: Pace, ground: CGColor?, before b: Moving?) {
    space = m.profile.space; area = m.area; pace = p; root = m.pieces.first?.key ?? ""; before = b; ready = m.ready
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    clip.anchorPoint = .zero; clip.bounds = area; clip.position = area.origin; clip.masksToBounds = true; clip.backgroundColor = ground; layer.addSublayer(clip)
    if let g = m.ground { clip.addSublayer(image(g, area)) }
    if m.dissolves, case .fade(let old, let x, let new, let y, _, _)? = m.pieces.first?.leaf?.face, let at = m.pieces.first?.places {
      // Two whole looks, one fading over the other, which is exact whatever shows through them.
      if let old { clip.addSublayer(image(old, x.applying(at.0))) }; let top = CALayer(); top.frame = area; top.bounds = area; if let g = m.ground { top.addSublayer(image(g, area)) }; if let new { top.addSublayer(image(new, y.applying(at.1))) }; clip.addSublayer(top); move(top, "opacity", 0, 1)
    } else { for q in m.pieces { clip.addSublayer(make(q)) } }
    if let f = m.front { clip.addSublayer(image(f, area)) } }
  /// Something simple on layers made elsewhere.
  init(area a: CGRect, _ p: Pace, _ l: [CALayer]) { area = a; pace = p; root = ""; before = nil; ready = [:]; clip.anchorPoint = .zero; clip.bounds = a; clip.position = a.origin; clip.masksToBounds = true; layer.addSublayer(clip); l.forEach(clip.addSublayer) }

  private func image(_ i: CGImage, _ r: CGRect) -> CALayer { let l = CALayer(); show(i, l); l.frame = r; return l }
  private func show(_ i: CGImage, _ l: CALayer) { if let s = ready[ObjectIdentifier(i)] { l.contents = s } else { l.contents = i } }
  /// Pictures would be copied on the main thread when they are first shown. This does it beforehand, for all but small ones.
  static func sheet(_ i: CGImage) -> AnyObject { if i.width * i.height > 10_000, let s = TileSurface.make(i) { return s }; return i }
  static func ready(_ m: Motion?) -> Motion? { guard var m else { return nil }; for i in m.pictures where m.ready[ObjectIdentifier(i)] == nil { m.ready[ObjectIdentifier(i)] = sheet(i) }; return m }
  func move(_ l: CALayer, _ key: String, _ a: Any, _ b: Any) { l.setValue(b, forKeyPath: key); guard pace.time > 0.01 else { return }; let k = pace.animation(key, a, b); k.isRemovedOnCompletion = false; l.add(k, forKey: key) }     // the cover goes as a whole, once the canvas shows the same
  private func size(_ l: CALayer, _ a: CGSize, _ b: CGSize) {
    l.bounds = CGRect(origin: .zero, size: b); l.position = CGPoint(x: b.width / 2, y: b.height / 2); guard abs(a.width - b.width) + abs(a.height - b.height) > 0.01 else { return }
    move(l, "bounds.size", a, b); move(l, "position", CGPoint(x: a.width / 2, y: a.height / 2), l.position) }
  private func round(_ l: CALayer, _ a: CGFloat, _ b: CGFloat) { l.cornerRadius = b; if abs(a - b) > 0.01 { move(l, "cornerRadius", a, b) } }
  /// `span` from 0 to 1 is the part of the time in which it happens.
  private func dim(_ l: CALayer, _ a: Float, _ b: Float, _ span: (Double, Double) = (0, 1)) {
    l.opacity = b; guard abs(a - b) > 0.001, pace.time > 0.01 else { return }; let k = CABasicAnimation(keyPath: "opacity"); k.fromValue = a; k.toValue = b; k.duration = pace.time * (span.1 - span.0); k.beginTime = 0; k.fillMode = .both; k.isRemovedOnCompletion = false
    k.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut); if span.0 > 0 { let g = CAAnimationGroup(); k.beginTime = pace.time * span.0; g.animations = [k]; g.duration = pace.time; g.isRemovedOnCompletion = false; g.fillMode = .both; l.add(g, forKey: "dim") } else { l.add(k, forKey: "dim") } }

  private func make(_ q: Piece) -> CALayer {
    let part = Part(), h = part.holder; parts[q.key] = part; let was = before?.parts[q.key], live = was?.holder.presentation()
    let b = q.to ?? q.from!, a0 = q.from ?? q.to!; var a = a0; if let l = live { a.size = l.bounds.size; a.middle = l.position }
    h.bounds = CGRect(origin: .zero, size: b.size); h.position = b.middle
    if a.size != b.size { move(h, "bounds.size", a.size, b.size) }; if a.middle != b.middle { move(h, "position", a.middle, b.middle) }
    var turn = b.turn - a0.turn; while turn > .pi + 1e-4 { turn -= 2 * .pi }; while turn < -.pi + 1e-4 { turn += 2 * .pi }
    if a0.flipped == b.flipped {
      let base = CATransform3DMakeRotation(b.turn, 0, 0, 1), flip = b.flipped ? CATransform3DScale(base, 1, -1, 1) : base; h.transform = flip
      if !b.flipped { let from = (live?.value(forKeyPath: "transform.rotation.z") as? CGFloat).map { v in var d = b.turn - v; while d > .pi + 1e-4 { d -= 2 * .pi }; while d < -.pi + 1e-4 { d += 2 * .pi }; return b.turn - d } ?? b.turn - turn
        if abs(from - b.turn) > 1e-4 { h.add(pace.animation("transform.rotation.z", from, b.turn), forKey: "turn") } }
    } else { h.transform = CATransform3DScale(CATransform3DMakeRotation(b.turn, 0, 0, 1), 1, b.flipped ? -1 : 1, 1) }
    let end = Float(q.to?.alpha ?? 0), start = live?.opacity ?? Float(q.from?.alpha ?? 0); part.gone = q.to == nil; dim(h, start, end)

    switch q.face {
    case .none: break
    case .flat(let x, let y):
      let l = CALayer(); size(l, a.size, b.size); part.fill = l; let past = was?.fill?.presentation(), r = past?.cornerRadius ?? q.round.0
      paint(l, "backgroundColor", past?.backgroundColor ?? color(x.fill), y.fill); round(l, r, q.round.1); h.addSublayer(l)
      if x.thick > 0 || y.thick > 0 { let e = q.kids.isEmpty ? l : CALayer(); if e !== l { size(e, a.size, b.size); round(e, r, q.round.1); e.zPosition = 1; h.addSublayer(e) }; part.edge = e; let old = was?.edge?.presentation()
        paint(e, "borderColor", old?.borderColor ?? color(x.edge), y.edge); e.borderWidth = y.thick; if (old?.borderWidth ?? x.thick) != y.thick { move(e, "borderWidth", old?.borderWidth ?? x.thick, y.thick) } }
    case .picture(let i, let r): h.addSublayer(image(i, r))
    case .tinted(let i, let r, let x, let y): let l = CALayer(); l.frame = r; let m = CALayer(); show(i, m); m.frame = l.bounds; l.mask = m; part.ink = l; paint(l, "backgroundColor", was?.ink?.presentation()?.backgroundColor ?? color(x), y); h.addSublayer(l)
    case .fade(let old, let x, let new, let y, let covers, let stretch):
      func scaled(_ r: CGRect, _ from: CGSize, _ to: CGSize) -> CGRect { guard stretch, from.width > 0, from.height > 0 else { return r }; let w = to.width / from.width, k = to.height / from.height; return CGRect(x: r.minX * w, y: r.minY * k, width: r.width * w, height: r.height * k) }
      func put(_ i: CGImage, _ r: CGRect, _ s: CGRect) -> CALayer { let l = image(i, s); if r != s { move(l, "bounds.size", r.size, s.size); move(l, "position", CGPoint(x: r.midX, y: r.midY), CGPoint(x: s.midX, y: s.midY)) }; h.addSublayer(l); return l }
      // Turning back half way: what was coming is now going.
      let half = was?.new?.presentation()?.opacity
      if let old { let l = put(old, scaled(x, a0.size, a.size), scaled(x, a0.size, b.size)); part.old = l; dim(l, covers ? 1 : half ?? 1, 0, covers ? (0.6, 1) : (0, 1)) }
      if let new { let l = put(new, scaled(y, b.size, a.size), y); part.new = l; dim(l, half.map { 1 - $0 } ?? 0, 1, covers ? (0, 0.6) : (0, 1)) } }
    guard !q.kids.isEmpty else { return h }
    var into = h; if q.clips { into = CALayer(); size(into, a.size, b.size); into.masksToBounds = true; round(into, was?.fill?.presentation()?.cornerRadius ?? q.round.0, q.round.1); h.addSublayer(into) }
    for k in q.kids { into.addSublayer(make(k)) }; return h }
  private func paint(_ l: CALayer, _ key: String, _ a: CGColor, _ b: [CGFloat]) { let c = color(b); l.setValue(c, forKeyPath: key); if a != c { move(l, key, a, c) } }
  func finish() { ended = true }
  /// How many layers move by themselves, and where they are at this moment. For tests.
  var count: Int { parts.count }
  var places: String { parts.sorted { $0.key < $1.key }.map { let h = $0.value.holder, p = (h.presentation() ?? h).position; let a = h.animation(forKey: "position") as? CABasicAnimation; return "\(Int(p.x.rounded())),\(Int(p.y.rounded()))" + (a.map { String(format: " from %.2f", $0.beginTime) } ?? " still") }.joined(separator: " ") + " at \(Int(layer.timeOffset * 1000)) ms, \(layer.superlayer?.sublayers?.firstIndex { $0 === layer } ?? -1) of \(layer.superlayer?.sublayers?.count ?? 0)" }
  /// Holds everything at one moment, so it can be looked at. For tests.
  func freeze(_ t: Double) { layer.speed = 0; layer.timeOffset = 0; CATransaction.flush(); layer.timeOffset = t }
}
extension Piece {
  /// The one part that has a face, and from its own units to the page, for looks that fade as a whole.
  var leaf: Piece? { if case .fade = face { return self }; return kids.first?.leaf }
  fileprivate var places: (CGAffineTransform, CGAffineTransform) {
    func way(_ s: Seat) -> CGAffineTransform { CGAffineTransform(translationX: -s.size.width / 2, y: -s.size.height / 2).concatenating(CGAffineTransform(a: cos(s.turn), b: sin(s.turn), c: s.flipped ? sin(s.turn) : -sin(s.turn), d: s.flipped ? -cos(s.turn) : cos(s.turn), tx: s.middle.x, ty: s.middle.y)) }
    let a = way(from ?? to!), b = way(to ?? from!); if case .fade = face { return (a, b) }; guard let k = kids.first else { return (a, b) }; let i = k.places; return (i.0.concatenating(a), i.1.concatenating(b)) }
}

/// Movement while a prototype plays. What moves is worked out on another thread while the old picture stays; then the system moves it.
final class PlayMotion {
  final class Plan { let before: Before, how: Link.Action; var area = CGRect.null, turn = 0; init(_ b: Before, _ a: Link.Action) { before = b; how = a } }
  final class Turn { var waiting = true, motion: Motion?, going = true }
  /// A change of screens that was made ready while the pointer was on its link. Good for as long as nothing moves.
  private var next: (a: Player.Screen, b: Player.Screen, from: CGPoint, to: CGPoint, at: Int, how: String, turn: Turn)?; private var changes = 0
  /// Something changed: what was made ready no longer fits, and stops at once to leave the document to the drawing.
  private func stir() { changes += 1; next?.turn.going = false; next = nil }
  private let engine: Engine; private(set) var running: [(show: Moving, screen: Player.Screen)] = []; private var asked: [Plan] = [], opened: [ObjectIdentifier: Link.Action] = [:], gliding: Glide?
  /// Milliseconds spent on preparing, and how often there was nothing to move, for tests. `held` keeps every movement at one moment.
  private(set) var spent: [Double] = [], skipped = 0, noted: [Double] = [], laid = 0.0; var held: Double?
  init(_ g: Engine) { engine = g }
  /// For tests: from where to where each part of the last change goes.
  private(set) var told = ""
  private static func tell(_ m: Motion?) -> String { func all(_ l: [Piece]) -> [Piece] { l.flatMap { [$0] + all($0.kids) } }; func at(_ s: Piece.Seat?) -> String { s.map { "\(Int($0.middle.x)),\(Int($0.middle.y))" } ?? "none" }; return all(m?.pieces ?? []).map { "\(at($0.from)) to \(at($0.to))" }.joined(separator: "; ") }
  static let smart: Set<String> = ["SMART_ANIMATE", "MAGIC_MOVE"]
  /// How a change of screens moves whose layers move by themselves: all of them, or with a movement for the rest. nil for the others.
  private func style(_ a: Link.Action) -> String? { Self.smart.contains(a.move) ? "" : a.matches && Mover.Slide(a.move, .zero) != nil ? a.move : nil }
  private func moves(_ a: Link.Action?) -> Bool { a.map { $0.move != "INSTANT_TRANSITION" && $0.time > 0.02 } == true && !UI.calm }
  private func scale(_ c: Canvas) -> CGFloat { CanvasLevel.tile / CanvasLevel.size(CanvasLevel.level(c.zoom * c.density)) }
  private func view(_ s: Player.Screen) -> CGRect { s.canvas.visiblePage.intersection(CGRect(origin: .zero, size: s.stage.size)) }

  // MARK: States
  /// A movement was asked for and doesn't have its pictures yet. `later` is called once it has them.
  var isBusy: Bool { !asked.isEmpty }; private var after: [() -> Void] = []
  func later(_ f: @escaping () -> Void) { after.append(f) }
  private func calm() { guard asked.isEmpty, !after.isEmpty else { return }; let l = after; after = []; l.forEach { $0() } }
  /// Called with the document in hand, just before a copy changes.
  /// `showing`: the state that is about to be shown, for the copy around `n` that has it.
  func before(_ s: Player.Screen, _ n: Node, _ a: Link.Action?, showing: Int? = nil) -> Plan? {
    stir(); guard moves(a), let a else { return nil }; let t = CACurrentMediaTime(); defer { noted.append((CACurrentMediaTime() - t) * 1000) }; guard let b = showing.map({ s.stage.before(n, showing: $0) }) ?? s.stage.before(n) else { return nil }
    // The last change here isn't on the screen yet: then this one starts from what is.
    if let i = asked.firstIndex(where: { $0.before.root === b.root }) { let p = asked.remove(at: i), q = Plan(p.before, a); q.area = p.area; return q }
    return Plan(b, a) }
  func change(_ s: Player.Screen, _ area: CGRect, _ p: Plan?) {
    let c = s.canvas; guard let p else { c.invalidate(area); return }
    p.area = p.area.union(area); asked.append(p); let k = scale(c), v = view(s), start = Date(), pace = Pace(p.how), smart = Self.smart.contains(p.how.move)
    engine.aside { [weak self, engine] in
      let m = Mover(engine.second, p.before, scale: k, view: v, within: max(0.15 - Date().timeIntervalSince(start), 0.02)), plain = m.look(engine).change(smart: smart, over: pace.over); var out: Motion?; engine.apart { out = Moving.ready(plain) }; let took = Date().timeIntervalSince(start) * 1000
      DispatchQueue.main.async { guard let self, self.asked.contains(where: { $0 === p }) else { return }; self.asked.removeAll { $0 === p }; self.spent.append(took); if Driver.hidden { self.told = Self.tell(plain) }
        if let out, c.superview != nil { self.lay(out, pace, s, ground: nil) } else { self.skipped += 1 }; c.invalidate(p.area); self.calm() } } }
  private func lay(_ m: Motion, _ pace: Pace, _ s: Player.Screen, ground: CGColor?) {
    let t = CACurrentMediaTime(); defer { laid = max(laid, (CACurrentMediaTime() - t) * 1000) }; let root = m.pieces.first?.key, cut = running.filter { $0.screen === s && ($0.show.root == root || m.area.insetBy(dx: -1, dy: -1).contains($0.show.area)) }
    let l = Moving(m, pace, ground: ground, before: cut.last { $0.show.root == root }?.show)
    CATransaction.begin(); CATransaction.setDisableActions(true); if held != nil { l.layer.speed = 0 }; s.canvas.lay(l.layer); for k in cut { s.canvas.lift(k.show.layer) }; CATransaction.commit()
    running.removeAll { r in cut.contains { $0.show === r.show } }; follow(l, s) }
  private func follow(_ l: Moving, _ s: Player.Screen, _ then: (() -> Void)? = nil) {
    running.append((l, s)); if let h = held { l.freeze(l.pace.time * h); return }
    DispatchQueue.main.asyncAfter(deadline: .now() + l.pace.time) { [weak self] in then?(); self?.end(l, s, Date()) } }
  /// The cover goes once the canvas shows the same.
  private func end(_ l: Moving, _ s: Player.Screen, _ since: Date) {
    guard running.contains(where: { $0.show === l }) else { return }; l.finish()
    if !s.canvas.idle, Date().timeIntervalSince(since) < 2 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { [weak self] in self?.end(l, s, since) }; return }
    running.removeAll { $0.show === l }; CATransaction.begin(); CATransaction.setDisableActions(true); s.canvas.lift(l.layer); CATransaction.commit() }
  /// Cuts everything short, because the layers are about to move in another way.
  func settle() { if gliding != nil || !running.isEmpty { stir() }; gliding?.stop(); gliding = nil; let l = running; for r in l where !r.show.ended { if let t = pendingOver.removeValue(forKey: ObjectIdentifier(r.show)) { t() }; end(r.show, r.screen, Date()) }; calm() }

  /// Every movement of the moment stands at this share of its time, also those that begin now.
  func scrub(_ k: Double) { held = k; for r in running { r.show.freeze(r.show.pace.time * k) } }
  /// They go on from there to the end, or back to where they began. `step` is told the share as well.
  func finish(from a: Double, to b: Double, step: @escaping (Double) -> Void, _ done: @escaping () -> Void) {
    let start = CACurrentMediaTime(), time = max(min((running.map(\.show.pace.time).max() ?? 0.3) * abs(b - a), 0.6), 0.02); clock?.invalidate()
    let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] t in guard let self else { t.invalidate(); return }; let x = min((CACurrentMediaTime() - start) / time, 1), k = a + (b - a) * (1 - (1 - x) * (1 - x)); self.scrub(k); step(k); if x >= 1 { done() } }
    RunLoop.main.add(t, forMode: .common); clock = t }
  private var clock: Timer?
  /// Nothing holds the movements any longer.
  func loose() { clock?.invalidate(); clock = nil; held = nil }
  /// Closing this frame doesn't move.
  func forget(_ o: Stage.Over) { opened[ObjectIdentifier(o.node)] = nil }
  /// Something on the screen was scrolled.
  func moved() { stir() }

  // MARK: Screens
  /// Gets a smart change of screens ready. nil when it isn't one.
  func turn(_ a: Player.Screen, _ b: Player.Screen, _ how: Link.Action?) -> Turn? {
    let n = next; next = nil
    guard moves(how), let how, let s = style(how), abs(a.canvas.zoom - b.canvas.zoom) < 0.001, a.stage.over.isEmpty, b.stage.over.isEmpty else { n?.turn.going = false; return nil }
    if let n, n.a === a, n.b === b, n.from == a.canvas.origin, n.to == b.canvas.origin, n.at == changes, n.how == s { return n.turn }
    n?.turn.going = false; return ready(a, b, 0.16, s) }
  /// The pointer is on a link that will do this.
  func foresee(_ a: Player.Screen, _ b: Player.Screen, _ how: Link.Action) {
    guard moves(how), let s = style(how), held == nil else { return }; let c = changes
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self, weak a, weak b] in guard let self, let a, let b, c == self.changes, a.canvas.superview != nil, b.canvas.page != nil, abs(a.canvas.zoom - b.canvas.zoom) < 0.001, a.stage.over.isEmpty else { return }
      if let n = self.next, n.a === a, n.b === b, n.at == c, n.how == s, n.from == a.canvas.origin { return }; self.next?.turn.going = false
      self.next = (a, b, a.canvas.origin, b.canvas.origin, c, s, self.ready(a, b, 0.8, s, ahead: true)) } }
  private func ready(_ a: Player.Screen, _ b: Player.Screen, _ most: Double, _ how: String, ahead: Bool = false) -> Turn {
    let t = Turn(), k = scale(b.canvas), o = a.canvas.origin, w = b.canvas.origin, size = view(b).size, v = view(b).union(view(a).offsetBy(dx: w.x - o.x, dy: w.y - o.y)), start = Date()
    engine.aside { [weak self, engine] in let q = Mover(engine.second, a.stage.asIs, scale: k, view: v, shift: CGPoint(x: w.x - o.x, y: w.y - o.y), pictures: 220, within: ahead ? most : max(most - Date().timeIntervalSince(start), 0.01)); q.pause = { [weak t] in engine.breathe(); return t?.going == true }; q.apart = engine.apart; q.slide = Mover.Slide(how, size); q.fixed = { [weak a, weak b] n, old in (old ? a : b)?.stage.fixed(n) ?? false }; let plain = q.turn(to: b.stage); var m: Motion?; engine.apart { m = Moving.ready(plain) }
      DispatchQueue.main.async { t.motion = m; t.waiting = false; self?.spent.append(Date().timeIntervalSince(start) * 1000); if m == nil { self?.skipped += 1 } } }
    return t }
  func play(_ m: Motion, on s: Player.Screen, _ a: Link.Action) { let g = s.stage.page.ground; lay(m, Pace(a), s, ground: NSColor(srgbRed: g[0], green: g[1], blue: g[2], alpha: 1).seen(in: m.profile).cgColor) }

  // MARK: Over the screen
  private var pendingOver: [ObjectIdentifier: () -> Void] = [:]
  private func parts(_ s: Player.Screen, _ o: Stage.Over, _ pic: (AnyObject, CGRect)) -> (veil: CALayer?, over: CALayer) {
    let l = CALayer(), at = o.node.p.transform ?? .identity; l.contents = pic.0; l.frame = pic.1.applying(at)
    let v = o.veil.map { n in let q = CALayer(), f = n.p.fills?.first; q.frame = n.pageFrame; if let c = f?.color { q.backgroundColor = NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: f!.opacity).seen(in: Desk.profile).cgColor }; return q }; return (v, l) }
  private func slide(_ m: Moving, _ l: CALayer, _ a: Link.Action, _ v: CGRect, out: Bool) {
    let end = String(a.move.split(separator: "_").last ?? ""), at = l.position; var far = at
    switch end { case "LEFT": far.x -= l.frame.maxX - v.minX; case "RIGHT": far.x += v.maxX - l.frame.minX; case "TOP": far.y -= l.frame.maxY - v.minY; case "BOTTOM": far.y += v.maxY - l.frame.minY; default: m.move(l, "opacity", out ? 1 : 0, out ? 0 : 1); return }
    m.move(l, "position", out ? at : far, out ? far : at) }
  func open(_ s: Player.Screen, _ o: Stage.Over, _ area: CGRect, _ a: Link.Action, bare: Bool = false) {
    let c = s.canvas; stir(); guard moves(a) else { c.invalidate(area); return }; opened[ObjectIdentifier(o.node)] = a; let k = scale(c), v = view(s), start = Date()
    engine.aside { [weak self, engine] in let pic = Mover(engine.second, s.stage.asIs, scale: k, view: v, within: 0.2).look(engine).still(o.node).map { (Moving.sheet($0.0), $0.1) }
      DispatchQueue.main.async { guard let self, let pic, s.stage.holds(o.node), c.superview != nil else { c.invalidate(area); return }; self.spent.append(Date().timeIntervalSince(start) * 1000)
        CATransaction.begin(); CATransaction.setDisableActions(true); let p = self.parts(s, o, pic), m = Moving(area: v, Pace(a), [bare ? nil : p.veil, p.over].compactMap { $0 }); if let q = p.veil, !bare { m.move(q, "opacity", 0, 1) }; self.slide(m, p.over, a, v, out: false); if self.held != nil { m.layer.speed = 0 }; c.lay(m.layer); CATransaction.commit()
        // The canvas keeps showing the screen without it until it has arrived.
        self.pendingOver[ObjectIdentifier(m)] = { c.invalidate(area) }; self.follow(m, s) { [weak self] in self?.pendingOver.removeValue(forKey: ObjectIdentifier(m))?() } } } }
  /// Another frame took the place of one that was open. What there is of the background stays. `p` is how it was, see `before`.
  func swap(_ s: Player.Screen, _ old: Stage.Over, _ o: Stage.Over, _ area: CGRect, _ p: Plan?, _ a: Link.Action) {
    let how = opened.removeValue(forKey: ObjectIdentifier(old.node)); if Self.smart.contains(a.move) || a.move == "DISSOLVE" { change(s, area, p) } else { open(s, o, area, a, bare: true) }; opened[ObjectIdentifier(o.node)] = how }
  func shut(_ s: Player.Screen, _ o: Stage.Over, _ area: CGRect) {
    let c = s.canvas; guard let a = opened.removeValue(forKey: ObjectIdentifier(o.node)), moves(a) else { settle(); c.invalidate(area); return }; let k = scale(c), v = view(s)
    engine.aside { [weak self, engine] in let pic = Mover(engine.second, s.stage.asIs, scale: k, view: v, within: 0.2).look(engine).still(o.node).map { (Moving.sheet($0.0), $0.1) }
      DispatchQueue.main.async { guard let self, let pic, c.superview != nil else { c.invalidate(area); return }
        self.settle(); CATransaction.begin(); CATransaction.setDisableActions(true); let p = self.parts(s, o, pic), m = Moving(area: v, Pace(a), [p.veil, p.over].compactMap { $0 }); if self.held != nil { m.layer.speed = 0 }; c.lay(m.layer); CATransaction.commit(); self.running.append((m, s)); c.invalidate(area)
        func go(_ t: Date) { guard self.running.contains(where: { $0.show === m }) else { return }; if !c.idle, Date().timeIntervalSince(t) < 0.4 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { go(t) }; return }
          CATransaction.begin(); CATransaction.setDisableActions(true); if let q = p.veil { m.move(q, "opacity", 1, 0) }; self.slide(m, p.over, a, v, out: true); CATransaction.commit(); self.running.removeAll { $0.show === m }; self.follow(m, s) }
        go(Date()) } } }

  // MARK: Scrolling
  /// Calls `step` for every frame with how far it is. It stops when that says no.
  func glide(_ s: Player.Screen, _ a: Link.Action, _ step: @escaping (CGFloat) -> Bool) { stir(); gliding?.stop(); guard moves(a), held == nil else { _ = step(1); return }; gliding = Glide(s.canvas, Pace(a), step) }
  final class Glide: NSObject { private var link: CADisplayLink?, clock: Timer?; let pace: Pace, step: (CGFloat) -> Bool, start = CACurrentMediaTime()
    init(_ v: NSView, _ p: Pace, _ f: @escaping (CGFloat) -> Bool) { pace = p; step = f; super.init()
      // The screen gives no beat to a hidden window.
      if Driver.hidden { clock = Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [weak self] _ in self?.tick() }; return }
      let l = v.displayLink(target: self, selector: #selector(tick)); l.add(to: .main, forMode: .common); link = l }
    @objc func tick() { let t = CACurrentMediaTime() - start; if !step(pace.at(t)) || t >= pace.time { stop() } }
    func stop() { link?.invalidate(); link = nil; clock?.invalidate(); clock = nil } }
}
extension Mover { fileprivate func look(_ g: Engine) -> Mover { pause = { g.breathe(); return true }; apart = g.apart; return self } }
