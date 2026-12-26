import AppKit
import FigCodec
import simd

/// What the Variable width tool shows and has hold of. The width points are drawn over the points of the line, in their own color.
final class WidthWork {
  enum Side { case up, down }
  /// What is under a place: a width point of a shape, one of its two handles, or a place on the line where a new one would go.
  enum Hit { case stop(Int, Int), side(Int, Int, Side), line(Int, Int, CGFloat, Bool) }
  /// Lines across, the new one a press would make, hints for the middle of a line, points and handles, and the chosen ones.
  let bars = CAShapeLayer(), ghost = CAShapeLayer(), hints = CAShapeLayer(), free = CAShapeLayer(), held = CAShapeLayer(); var all: [CAShapeLayer] { [hints, ghost, bars, free, held] }
  var hit: Hit?, lead = (part: 0, stop: 0, way: 0), from = [(stops: [Rough.Stop], picks: Set<Int>)](), added = false
  /// The number in the panel.
  weak var row: Field?
  /// The number that is being typed beside a width point.
  var field: Field?, watch: NSObjectProtocol?, typedAt = (part: 0, stop: 0)
  init() {
    let a = Arranger.tint, w = NSColor.white.cgColor; for l in all { l.fillColor = nil; l.actions = ["path": NSNull(), "hidden": NSNull(), "position": NSNull()] }
    bars.strokeColor = a; bars.lineWidth = 1.2; ghost.strokeColor = a; ghost.fillColor = w; ghost.lineWidth = 1.2; hints.fillColor = a; free.fillColor = w; free.strokeColor = a; free.lineWidth = 1.2; held.fillColor = a; held.strokeColor = w; held.lineWidth = 1.2 }
}

/// The Variable width tool: a press on a line adds a width point there, its two handles make the line wider or narrower, and a drag moves it along: https://help.figma.com/hc/en-us/articles/360039957634
extension Editor {
  /// From the list of width profiles: the tool, on the line of this layer.
  func editWidths(_ n: Node) { if points?.nodes.contains(where: { $0 === n }) != true { editPoints(n) }; if points?.nodes.contains(where: { $0 === n }) == true { pointTool(.width) } }
}
extension PointEditor {
  private var alongs: Bool { tool == .width && !bends && !canvas.hand && !canvas.space }
  /// The way of a shape, worked out once as long as its points stay.
  func way(_ q: OpenShape) -> WidthWay { if let w = q.way { return w }; let w = WidthWay(q.shape); q.way = w; return w }
  /// Lines on the inside or the outside of a shape show one side only, twice as far.
  private func grown(_ q: OpenShape) -> CGFloat { q.shape.look.weight * (q.shape.look.align == 0 ? 1 : 2) }
  /// Where a width point and its two handles lie in the view, and which way its first handle goes. A narrow line has its handles a little further out, so they can be taken hold of.
  private func marks(_ q: OpenShape, _ way: Int, _ s: Rough.Stop) -> (at: CGPoint, up: CGPoint, down: CGPoint, out: CGPoint) {
    let t = q.sight(on: canvas), p = self.way(q).spot(way, s.at), at = p.point.applying(t); func move(_ d: CGFloat) -> CGPoint { let v = CGPoint(x: p.point.x + p.normal.x * d, y: p.point.y + p.normal.y * d).applying(t); return CGPoint(x: v.x - at.x, y: v.y - at.y) }
    let one = move(-1), l = max(hypot(one.x, one.y), 1e-9), n = CGPoint(x: one.x / l, y: one.y / l), g = grown(q) * l, a = max(s.up * g, 11), b = max(s.down * g, 11); return (at, CGPoint(x: at.x + n.x * a, y: at.y + n.y * a), CGPoint(x: at.x - n.x * b, y: at.y - n.y * b), n) }

  /// What a press at a place would take hold of.
  func widthHit(at p: CGPoint, _ f: NSEvent.ModifierFlags) -> WidthWork.Hit? {
    let v = inView(p); var best: WidthWork.Hit?, least: CGFloat = 8
    for (i, q) in parts.enumerated() where q.node != nil && !q.shape.widths.isEmpty { let w = way(q); for k in 0..<w.count { for (j, s) in q.shape.widths.enumerated() { let m = marks(q, k, s)
      for (c, h) in [(m.at, WidthWork.Hit.stop(i, j)), (m.up, .side(i, j, .up)), (m.down, .side(i, j, .down))] { let d = hypot(c.x - v.x, c.y - v.y); if d < least { least = d; best = h; wides.lead.way = k } } } } }
    if best != nil { return best }
    for (i, q) in parts.enumerated().reversed() where q.node != nil { let t = q.toPage, k = sqrt(abs(t.a * t.d - t.b * t.c)) * canvas.zoom; guard let s = way(q).nearest(p.applying(q.toOwn)), s.away * k < 8 + min(grown(q) * k / 2, 40) else { continue }; let (at, on) = settled(q, s.way, s.at, f, but: []); return .line(i, s.way, at, on) }
    return nil }
  /// A place along the line, on a point of it or halfway between two when one of those is near.
  private func settled(_ q: OpenShape, _ way: Int, _ at: CGFloat, _ f: NSEvent.ModifierFlags, but: Set<Int>) -> (CGFloat, Bool) {
    guard !f.contains(.control), Prefs.snapsPoints else { return (at, false) }; let w = self.way(q), t = q.toPage, reach = 7 / max(w.length(way) * sqrt(abs(t.a * t.d - t.b * t.c)) * canvas.zoom, 1e-6), others = q.shape.widths.enumerated().filter { !but.contains($0.offset) }.map(\.element.at)
    return w.snaps(others).filter { abs($0 - at) < reach }.min { abs($0 - at) < abs($1 - at) }.map { ($0, true) } ?? (at, false) }

  /// Shows what a press would do.
  func aimWidth(_ p: CGPoint?) {
    if tool != .width { if wides.bars.path != nil || wides.free.path != nil || wides.ghost.path != nil || wides.field != nil { endWidthTyping(); wides.hit = nil; for l in wides.all { l.path = nil } }; return }
    guard grab == nil else { return }; let was = wides.hit.map { "\($0)" }; wides.hit = p.flatMap { widthHit(at: $0, keys) }; showWidths(); if alongs, was != wides.hit.map({ "\($0)" }) { widthCursor.set() } }
  var widthCursor: NSCursor {
    guard case .side(let i, let j, let s)? = wides.hit, parts.indices.contains(i), parts[i].shape.widths.indices.contains(j) else { return .arrow }; let n = marks(parts[i], wides.lead.way, parts[i].shape.widths[j]).out, d = s == .up ? n : CGPoint(x: -n.x, y: -n.y)
    let x = abs(d.x) < 0.38 ? 1 : d.x < 0 ? 0 : 2, y = abs(d.y) < 0.38 ? 1 : d.y < 0 ? 0 : 2; return Arranger.cursor(1 + x + y * 3) }

  func showWidths() {
    guard tool == .width else { return }; CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }; let b = CGMutablePath(), f = CGMutablePath(), h = CGMutablePath(), g = CGMutablePath(), m = CGMutablePath(), seen = bounds.insetBy(dx: -200, dy: -200)
    func dot(_ p: CGMutablePath, _ c: CGPoint, _ r: CGFloat) { p.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)) }
    for q in parts where q.node != nil && !q.shape.widths.isEmpty { let w = way(q); for k in 0..<w.count { for (j, s) in q.shape.widths.enumerated() { let c = marks(q, k, s), on = q.stops.contains(j); guard seen.contains(c.at) else { continue }; b.move(to: c.up); b.addLine(to: c.down); dot(on ? h : f, c.at, on ? 5 : 4.5); if on || grab == nil { dot(f, c.up, 3); dot(f, c.down, 3) } } } }
    if case .line(let i, let k, let at, let on)? = wides.hit, parts.indices.contains(i), parts[i].shape.widthObstacle == nil { let q = parts[i], r = q.shape.reach(at), c = marks(q, k, .init(at: at, up: r.up, down: r.down)); g.move(to: c.up); g.addLine(to: c.down); dot(g, c.at, on ? 5.5 : 4); dot(g, c.up, 3); dot(g, c.down, 3)
      // Where it would catch hold near by.
      let w = way(q), t = q.sight(on: canvas); for x in w.snaps(q.shape.widths.map(\.at)) where !w.knots.contains(x) { let p = w.spot(k, x).point.applying(t); if hypot(p.x - c.at.x, p.y - c.at.y) < 160 { dot(m, p, 2) } } }
    wides.bars.path = b; wides.free.path = f; wides.held.path = h; wides.ghost.path = g; wides.hints.path = m; placeWidthField() }

  // MARK: Pressing and dragging

  func beginWidth(_ p: CGPoint, _ f: NSEvent.ModifierFlags, _ clicks: Int) {
    chooseNone(); wides.added = false; wides.from = parts.map { ($0.shape.widths, $0.stops) }; let shift = f.contains(.shift); guard let hit = widthHit(at: p, f) else { if !shift { dropWidths() }; return }
    func only(_ i: Int, _ j: Int) { dropWidths(); parts[i].stops = [j] }
    switch hit {
    case .line(let i, let k, let at, _): let q = parts[i]; if let o = q.shape.widthObstacle ?? (q.node?.p.strokes?.isEmpty == false ? nil : Refusal("Add a stroke first")) { editor.say(o); return }
      let r = q.shape.reach(at); var l = q.shape.widths; let j = l.firstIndex { $0.at > at } ?? l.count; l.insert(.init(at: at, up: r.up, down: r.down), at: j); hold(q, l); only(i, j); wides.added = true; wides.lead = (i, j, k); wides.from = parts.map { ($0.shape.widths, $0.stops) }; grab = .width(nil)
    case .stop(let i, let j): if clicks == 2 { only(i, j); showWidths(); tell(); typeWidth(i, j); return }
      if shift { if parts[i].stops.contains(j) { onClick = { [unowned self] in _ = parts[i].stops.remove(j) } } else { parts[i].stops.insert(j) } } else if parts[i].stops.contains(j) { onClick = { only(i, j) } } else { only(i, j) }; wides.lead = (i, j, wides.lead.way); wides.from = parts.map { ($0.shape.widths, $0.stops) }; grab = .width(nil)
    case .side(let i, let j, let s): if !parts[i].stops.contains(j) { if shift { parts[i].stops.insert(j) } else { only(i, j) } }; wides.lead = (i, j, wides.lead.way); wides.from = parts.map { ($0.shape.widths, $0.stops) }; grab = .width(s) }
    active = wides.lead.part; latest = active; wides.hit = nil; showWidths(); tell() }
  /// Other widths for a shape. Its points stay, so the way along it does too.
  private func hold(_ q: OpenShape, _ l: [Rough.Stop]) { let w = q.way; q.shape.widths = l; q.way = w }
  private func dropWidths() { for q in parts { q.stops = [] } }

  func goWidth(_ s: WidthWork.Side?, _ p: CGPoint, _ f: NSEvent.ModifierFlags) {
    let q = parts[wides.lead.part], was = wides.from[wides.lead.part].stops; guard was.indices.contains(wides.lead.stop) else { return }; let one = was[wides.lead.stop], w = way(q)
    if let s { // A handle: both sides alike, or with Option only this one.
      let n = w.spot(wides.lead.way, one.at).normal, a = start.applying(q.toOwn), b = p.applying(q.toOwn), out = ((b.x - a.x) * n.x + (b.y - a.y) * n.y) * (s == .up ? -1 : 1), g = max(grown(q), 1e-6), weight = max(q.shape.look.weight, 1e-6), alone = f.contains(.option); var d = out / g
      if Prefs.whole, !f.contains(.control) { let k: CGFloat = alone ? 1 : 2, now = (one.up + one.down) * weight; d = ((now + d * k * weight).rounded() - now) / k / weight }
      widen { v in var v = v; if !alone || s == .up { v.up = max(v.up + d, 0) }; if !alone || s == .down { v.down = max(v.down + d, 0) }; return v }
    } else { guard let to = w.nearest(p.applying(q.toOwn), only: wides.lead.way) else { return }; let at = settled(q, wides.lead.way, to.at, f, but: q.stops).0; shift(by: at - one.at) }
    showWidths(); showChanged() }
  /// Moves the chosen width points along, none past an end.
  private func shift(by d: CGFloat) {
    var d = d; for (_, b) in zip(parts, wides.from) { for j in b.picks where b.stops.indices.contains(j) { d = min(max(d, -b.stops[j].at), 1 - b.stops[j].at) } }
    for (q, b) in zip(parts, wides.from) where !b.picks.isEmpty { let l = b.stops.enumerated().map { (i, v) -> (Rough.Stop, Bool) in var v = v; let on = b.picks.contains(i); if on { v.at += d }; return (v, on) }.sorted { $0.0.at < $1.0.at }; hold(q, l.map(\.0)); q.stops = Set(l.indices.filter { l[$0].1 }) } }
  private func widen(_ f: (Rough.Stop) -> Rough.Stop) { for (q, b) in zip(parts, wides.from) where !b.picks.isEmpty { hold(q, b.stops.enumerated().map { b.picks.contains($0.offset) ? f($0.element) : $0.element }) } }
  private var widthsChanged: [OpenShape] { zip(parts, wides.from).filter { $0.0.shape.look.rough != $0.0.base.look.rough }.map(\.0) }
  private func showChanged() { let l = widthsChanged.map { ($0, $0.shape) }; preview { q in l.first { $0.0 === q }.map { v in { v.1 } } } }

  func endWidth() { if !moved, !wides.added { onClick?(); onClick = nil; showWidths(); tell(); return }; keepWidths() }
  /// Puts them in the file, as one step.
  private func keepWidths() {
    let l = widthsChanged.flatMap { q -> [(Node, [Rough.Stop])] in let w = q.shape.widths; return q.node.map { editor.multi.mates($0).map { ($0, w) } } ?? [] }, picks = parts.map(\.stops); guard !l.isEmpty else { unpaint(); showWidths(); tell(); return }
    var seen: [CGRect] = []; for q in parts { guard let p = q.put, let n = q.node, let g = editor.engine else { continue }; seen.append(editor.area(n)); q.put = nil; g.sync { g.scene.restore(n, p) } }
    // Only the outline changed as long as there were width points before and still are: then the panel stays as it is.
    spares = SideWindow.current == nil && widthsChanged.allSatisfy { $0.node?.p.type == "VECTOR" && !$0.base.widths.isEmpty && !$0.shape.widths.isEmpty }; var made: [ObjectIdentifier: Node] = [:]
    quietly { editor.act { g in let r = try g.scene.setWidths(l); for (a, n) in zip(l, r.nodes) where a.0 !== n { made[ObjectIdentifier(a.0)] = n }; return (r.step, made.isEmpty ? nil : parts.compactMap { $0.node.map { made[ObjectIdentifier($0)] ?? $0 } }) } }; spares = false
    for q in parts { if let n = q.node, let m = made[ObjectIdentifier(n)] { q.node = m } }; canvas.invalidate(seen); load(); for (q, s) in zip(parts, picks) { q.stops = s.filter { $0 < q.shape.widths.count } }; showWidths(); tell() }

  // MARK: Numbers and keys

  /// How wide the line is at the chosen width points. nil when they differ or there are none.
  var chosenWidth: (count: Int, value: Double?) { var l: [Double] = []; for q in parts { for j in q.stops where q.shape.widths.indices.contains(j) { let s = q.shape.widths[j]; l.append(Double((s.up + s.down) * q.shape.look.weight)) } }; return (l.count, Set(l.map { Field.text($0) }).count == 1 ? l[0] : nil) }
  /// Another width for the chosen points. What they reach to both sides keeps its share.
  func setWidth(_ v: Double, trying: Bool = false) {
    if !trying || grab == nil { wides.from = parts.map { ($0.base.widths, $0.stops) } }; if trying { for q in parts where q.pressed == nil { q.pressed = (q.base, [], []) }; grab = .width(nil) } else { grab = nil }
    for (q, b) in zip(parts, wides.from) where !b.picks.isEmpty { hold(q, b.stops.enumerated().map { b.picks.contains($0.offset) ? $0.element.wide(v, q.shape.look.weight) : $0.element }) }
    showWidths(); if trying { showChanged() } else { keepWidths() } }
  /// Another width for each of them, reckoned from the one it has, as with Mixed + 10.
  func setWidth(each f: (Double) -> Double) {
    wides.from = parts.map { ($0.base.widths, $0.stops) }; grab = nil; for (q, b) in zip(parts, wides.from) where !b.picks.isEmpty { let w = q.shape.look.weight; hold(q, b.stops.enumerated().map { b.picks.contains($0.offset) ? $0.element.wide(f(Double(($0.element.up + $0.element.down) * w)), w) : $0.element }) }; showWidths(); keepWidths() }
  func removeWidths() { guard parts.contains(where: { !$0.stops.isEmpty }) else { return }; endWidthTyping(); wides.from = parts.map { ($0.shape.widths, $0.stops) }; for q in parts where !q.stops.isEmpty { let l = q.stops; hold(q, q.shape.widths.enumerated().filter { !l.contains($0.offset) }.map(\.element)); q.stops = [] }; keepWidths() }
  /// Tab goes to the next width point, with Shift to the one before.
  func stepWidth(_ back: Bool) {
    let all = parts.indices.flatMap { i in parts[i].shape.widths.indices.map { (i, $0) } }; guard !all.isEmpty else { return }; let on = all.indices.filter { parts[all[$0].0].stops.contains(all[$0].1) }, n = all.count, k = back ? ((on.first ?? n) + n - 1) % n : ((on.last ?? -1) + 1) % n
    dropWidths(); parts[all[k].0].stops = [all[k].1]; active = all[k].0; latest = active; showWidths(); tell() }
  func chooseWidths() { for q in parts { q.stops = Set(q.shape.widths.indices) }; showWidths(); tell() }
  /// Keys that belong to the width points. False for all others.
  func widthKey(_ e: NSEvent) -> Bool {
    let f = e.modifierFlags.intersection([.command, .option, .shift, .control]), some = parts.contains { !$0.stops.isEmpty }
    switch e.keyCode {
    case 48 where f.isSubset(of: .shift): stepWidth(f == .shift); return true
    case 51, 117: removeWidths(); return true
    case 53 where some: dropWidths(); showWidths(); tell(); return true
    case 123...126 where some && !f.contains(.command): let s = f.contains(.shift) ? Prefs.step : Prefs.small, sign: CGFloat = [123, 125].contains(e.keyCode) ? -1 : 1; wides.from = parts.map { ($0.shape.widths, $0.stops) }
      if e.keyCode < 125 { let q = parts.first { !$0.stops.isEmpty }!, t = q.toPage; shift(by: sign * s / max(way(q).length(0) * sqrt(abs(t.a * t.d - t.b * t.c)), 1e-6)) } else { let w = max(parts.first { !$0.stops.isEmpty }!.shape.look.weight, 1e-6); widen { v in var v = v; v.up = max(v.up + sign * s / w / 2, 0); v.down = max(v.down + sign * s / w / 2, 0); return v } }; keepWidths(); return true
    default: return false } }

  /// A number typed beside the width point: Return and a click elsewhere keep it, Escape brings the old one back.
  private func typeWidth(_ i: Int, _ j: Int) {
    endWidthTyping(); guard parts[i].shape.widths.indices.contains(j) else { return }; let f = Field("", icon: "lineweight", range: 0...10_000, help: "Width"); f.value = chosenWidth.value.map { Field.text($0) } ?? ""; f.translatesAutoresizingMaskIntoConstraints = true; addSubview(f); wides.field = f; wides.typedAt = (i, j); placeWidthField(); f.commit = { [weak self] in if let v = Double($0) { self?.setWidth(v) } }
    guard let input = f.subviews.first(where: { ($0 as? NSTextField)?.isEditable == true }) as? NSTextField else { return }; window?.makeFirstResponder(input); input.currentEditor()?.selectAll(nil)
    wides.watch = NotificationCenter.default.addObserver(forName: NSControl.textDidEndEditingNotification, object: input, queue: nil) { [weak self, weak f] _ in DispatchQueue.main.async { if let self, self.wides.field === f { self.endWidthTyping() } } } }
  private func placeWidthField() { guard let f = wides.field, parts.indices.contains(wides.typedAt.part) else { return }; let q = parts[wides.typedAt.part]; guard q.shape.widths.indices.contains(wides.typedAt.stop) else { return }; let m = marks(q, min(wides.lead.way, max(way(q).count - 1, 0)), q.shape.widths[wides.typedAt.stop]), low = max(m.up.y, m.down.y, m.at.y); f.frame = CGRect(x: (m.at.x - 40).rounded(), y: min((low + 12).rounded(), bounds.height - 32), width: 80, height: 24) }
  func endWidthTyping() { guard let f = wides.field else { return }; wides.field = nil; if let w = wides.watch { NotificationCenter.default.removeObserver(w) }; wides.watch = nil; if let w = window, let t = w.firstResponder as? NSView, t.isDescendant(of: f) { w.makeFirstResponder(canvas) }; f.removeFromSuperview() }

  /// The width of the chosen width points, in the panel while the tool is in hand.
  func widthRows() -> NSView {
    let f = Field("", icon: "lineweight", range: 0...10_000, help: "Width"); wides.row = f; showWidthRow()
    f.each = { [weak self] in self?.setWidth(each: $0) }; f.commit = { [weak self] in if let v = Double($0) { self?.setWidth(v) } }; f.scrubbing = { [weak self] in self?.setWidth($0, trying: true) }; f.scrubbed = { [weak self] in self?.setWidth($0) }; return Captioned("Variable width", row: Group.pair(f, NSView())) }
  func showWidthRow() { guard tool == .width, let f = wides.row else { return }; let now = chosenWidth; f.isEnabled = now.count > 0; f.value = now.value.map { Field.text($0) } ?? ""; f.isMixed = now.count > 0 && now.value == nil }
}
private extension Rough.Stop {
  /// The same place, `v` wide on a line of this weight. What it reaches to both sides keeps its share.
  func wide(_ v: Double, _ weight: CGFloat) -> Rough.Stop { let w = CGFloat(max(v, 0)) / max(weight, 1e-6), sum = up + down, k = sum > 1e-6 ? up / sum : 0.5; return .init(at: at, up: w * k, down: w * (1 - k)) }
}
