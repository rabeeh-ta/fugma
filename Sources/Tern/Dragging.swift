import AppKit
import FigCodec

/// "On drag": the pointer pulls the transition along, forth and back, instead of starting it.
/// https://help.figma.com/hc/en-us/articles/360040035834 (On drag)
final class Dragging {
  var pull: Pull
  /// Puts canvases that slide themselves at that share. Layers that move by themselves are held by `PlayMotion`.
  var slide: ((Double) -> Void)?
  /// What is done once it is through, and what takes it back.
  var done: () -> Void = {}, undo: () -> Void = {}
  /// Whether it is only just beginning: what else changes the screen in the meantime ends it.
  var starting = true
  init(_ p: Pull) { pull = p }
}

extension Player {
  /// Which way the pointer goes for this action. nil when it doesn't move anything.
  private func way(_ a: Link.Action, _ n: Node) -> Pull? {
    guard a.move != "INSTANT_TRANSITION", a.time > 0.02, !UI.calm else { return nil }; let b = area.bounds.size, z = now.canvas.zoom
    return Pull(from: downAt, a, size: CGSize(width: min(b.width, now.stage.size.width * z), height: min(b.height, now.stage.size.height * z)), goes: engine.sync { now.stage.goes(n, a, ground: ground) }.map { CGVector(dx: $0.dx * z, dy: $0.dy * z) }) }

  /// The pointer goes on with the button held. True while a transition follows it.
  func pull(_ p: CGPoint) -> Bool {
    if let d = dragging { let k = d.pull.move(to: p); motion.scrub(k); d.slide?(k); return true }
    guard !dragged, hypot(p.x - downAt.x, p.y - downAt.y) > 3 else { return false }; let d = CGVector(dx: p.x - downAt.x, dy: p.y - downAt.y)
    for m in pointing.pressed { guard let n = layer(m) else { continue }; let l = engine.sync { now.stage.links(n) }.filter { $0.event == .drag }; if l.isEmpty { continue }
      // Several on one layer: the one that goes the way of the pointer.
      let ways = l.compactMap { x in x.actions.first.flatMap { a in way(a, n).map { (link: x, action: a, way: $0) } } }.filter { $0.way.suits(d) }
      if let x = ways.first(where: { !$0.way.free }) ?? ways.first { dragged = true; begin(x.link, x.action, n, Dragging(x.way)); return pull(p) }
      // One without a movement is simply done.
      if let x = l.first(where: { x in x.actions.first.map { way($0, n) == nil } ?? false }), hypot(d.dx, d.dy) > 6 { dragged = true; run(x, n); return false }
      return false }
    return false }
  private func begin(_ l: Link, _ a: Link.Action, _ n: Node, _ d: Dragging) {
    // By the pointer alone, whatever its easing.
    var b = a; b.curve = "LINEAR"; b.bezier = []; let was = now!, m = mark(n), rest = l.actions.dropFirst(), history = trail, mind = recalled(); dragging = d; motion.held = 0
    d.done = { [weak self] in if let self, !rest.isEmpty, let k = self.layer(m) ?? self.now.stage.screen as Node? { self.carryOn(l, k, rest) } }
    switch a.kind {
    case .state: let c = a.target.flatMap { t in engine.sync { now.stage.holder(n, t) } }, state = c.flatMap { c in engine.sync { now.stage.state(c) } }, k = c.map(mark); one(l, b, n)
      d.undo = { [weak self] in if let self, let k, let state, let c = self.layer(k) { self.back(c, to: state) } }
    case .go: one(l, b, n); d.undo = { [weak self] in guard let self, self.now !== was else { return }; self.returned(to: was, history) }
    default: one(l, b, n); d.undo = { [weak self] in self?.shutQuietly() }
      // A frame over the screen goes as far as from the edge to its place.
      if let far = now.stage.over.last.map({ far($0, a) }) ?? nil { d.pull.reach(far) } }
    // Let go too early it never happened: neither the state, nor what the link would have put back, is remembered on this screen or another.
    let undo = d.undo; d.undo = { [weak self] in self?.recall(mind); undo(); self?.recall(mind) }; d.starting = false }
  /// The button is let go of: past the middle it goes on to the end, else back.
  func release() -> Bool {
    guard let d = dragging else { return false }; let on = d.pull.completes; dragging = nil
    ending = { [weak self] in guard let self else { return }; self.ending = nil; let l = self.late; self.late = nil; self.motion.loose(); if on { d.slide?(-1); l?(); d.done() } else { d.undo(); d.slide?(-1) }; self.motion.settle() }
    motion.finish(from: d.pull.share, to: on ? 1 : 0, step: { d.slide?($0) }) { [weak self] in self?.ending?() }; return true }
  /// Something else goes on: what still moves by itself after a drag is there at once, and what is being pulled goes back.
  func hurry() { if let d = dragging, !d.starting { dragging = nil; late = nil; motion.loose(); d.undo(); d.slide?(-1); motion.settle() }; ending?() }
}
