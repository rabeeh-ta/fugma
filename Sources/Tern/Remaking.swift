import AppKit
import FigCodec

/// Makes the layers of a screen again beside the window: for another size of it, or for what variables are worth now. What the screen showed stays until that is done.
final class Remaking: @unchecked Sendable {
  /// `keep`: after a change of the design, the layers somebody remembers.
  let values: PlayValues?, room: CGSize?, design: Int, keep: [Node]?, from: Stage, done = DispatchSemaphore(value: 0)
  /// Written before `done` is signaled, and only read after that.
  fileprivate(set) var got: Stage.Remade?, took = 0.0, broke = false
  private let lock = NSLock(); private var on = true
  init(_ s: Stage, _ v: PlayValues?, _ r: CGSize?, _ d: Int, keep l: [Node]?) { from = s; values = v; room = r; design = d; keep = l }
  var isOn: Bool { lock.lock(); defer { lock.unlock() }; return on }
  func stop() { lock.lock(); on = false; lock.unlock() }
}

extension Player {
  /// Up to this many milliseconds the window waits for a screen, so that what is small is there with the same picture. Tests set it to 0, and everything comes later.
  nonisolated(unsafe) static var moment = 6.0
  /// The screen on show, as soon as a movement that begins has its pictures of how it was.
  func remakeNow(wait: Bool = true) { guard now != nil, isOld(now) else { return }; if motion.isBusy { motion.later { [weak self] in self?.remakeNow(wait: wait) } } else { remake(now, wait: wait) } }
  /// True when the screen is as it should be. If not, it will be: one that is large comes a little later, and what is in `then` waits for it.
  /// While somebody pulls at the window, one after the other is made, each for the size the window has when it begins.
  @discardableResult func remake(_ s: Screen, wait: Bool = true) -> Bool {
    guard isOld(s) else { return true }
    if let j = s.job { if j.from === s.stage, fits(j) { return false }; j.stop() }
    let j = Remaking(s.stage, values, room, design, keep: s.design != design ? remembered : nil), e = engine; s.job = j
    e.aside { [weak self, weak s] in
      if j.isOn { let t = CACurrentMediaTime(); do { j.got = try e.painter.widened(j.from.remade(j.values, room: j.room, fresh: j.keep != nil, keep: j.keep ?? []) { e.breathe(); return j.isOn }, from: j.from) } catch { j.broke = !(error is Stage.Outdated) }; j.took = (CACurrentMediaTime() - t) * 1000 }
      j.done.signal(); DispatchQueue.main.async { if let self, let s { self.finish(j, s) } } }
    if wait, (s.cost ?? 0) < Self.moment, j.done.wait(timeout: .now() + Self.moment / 1000) == .success { finish(j, s) }
    return !isOld(s) }
  /// Whether what is being made can be shown: with these values, and for a window if it is laid out for one. A window of another size, and a design that was changed meanwhile, are followed by the next one.
  private func fits(_ j: Remaking) -> Bool { j.values === values && (j.room == nil) == (room == nil) }
  private func finish(_ j: Remaking, _ s: Screen) {
    guard s.job === j else { return }; if s === now, motion.isBusy { motion.later { [weak self, weak s] in if let self, let s { self.finish(j, s) } }; return }
    s.job = nil; guard kept(s) else { s.then = []; s.rest = []; return }; let t = CACurrentMediaTime()
    // Made from two states of the design, a screen could be wrong for a moment. A quick one is made again instead, unless the changes don't end.
    let mixed = j.design != design && j.took < 100 && s.misses < 3
    if let r = j.got, j.from === s.stage, r.seen == s.stage.changes, fits(j), !mixed { s.misses = 0; s.stuck = false; s.cost = j.took; put(r, on: s, j.design); putTimes.append((CACurrentMediaTime() - t) * 1000) }
    // If it can't be made at all, it stays as it was until something changes.
    else if j.broke, j.from === s.stage, j.design == design, fits(j) { s.misses = 0; s.stuck = true; failed += 1 }
    // Something on it moved in the last moment. It tries again, a little later from the second time on. Only a small one is made here and now in the end: for a large one the window would stand still.
    else if s.misses > 0, s.misses < 4 || (s.cost ?? 100) > 30 { s.misses += 1; DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self, weak s] in guard let self, let s, kept(s), s.job == nil else { return }; if remake(s, wait: false) { let l = s.then; s.then = []; l.forEach { $0() }; goOn(s) } }; return }
    else { s.misses += 1; if s.misses > 3 { s.misses = 0; renew(s) } else if !remake(s, wait: false) { return } }
    let l = s.then; s.then = []; l.forEach { $0() }; goOn(s); if j.got != nil, isOld(s), s === now { remake(s, wait: false) } }

  // MARK: Steps that wait for it
  /// True when the layers of the screen on show are as the variables say, so that the next step of a list can use them. If not, that step and the rest of the list are done once they are, see `hold`.
  func isUpToDate() -> Bool { guard isOld(now), !now.stuck else { return true }; if motion.isBusy { motion.later { [weak self] in self?.remakeNow() }; return true }; return remake(now) }
  /// The rest of a list of actions. It goes on before anything that was asked for later.
  func hold(_ rest: @escaping () -> Void) { now.rest.insert(rest, at: 0); now.resting = true }
  /// Does what waited, in its order, until something has to wait again.
  func goOn(_ s: Screen) { guard !going, s === now else { if s !== now { s.rest = [] }; return }; going = true; defer { going = false }; s.resting = false; while !s.resting, s === now, !s.rest.isEmpty { s.rest.removeFirst()() } }
}
