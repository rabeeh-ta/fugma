import AppKit
import Accessibility
import FigCodec

/// Plays the GIFs of a prototype: on the screen that shows, from the first picture, each picture as long as its file says. Only what is in view moves, and a slow drawing leaves pictures out instead of falling behind.
final class GifShow {
  private final class Turning { weak var node: Node?; let gifs: [(gif: Gif, time: GifTime)]; init(_ n: Node, _ l: [(Gif, GifTime)]) { node = n; gifs = l } }
  private unowned let player: Player; private weak var on: Player.Screen?; private var list: [Turning] = [], began = Date(), timer: Timer?, read = false, turn = 0
  /// For tests: how often another picture came, and the longest that took on the main thread, by the clock and by what the thread itself worked. On a busy Mac the first can be much longer.
  private(set) var shown = 0, slowest = 0.0, worked = 0.0, held = 0.0, long = 0; var count: Int { list.count }
  init(_ p: Player) { player = p }
  /// The Mac's own switch for moving pictures.
  static var allowed: Bool { if #available(macOS 15, *) { AccessibilitySettings.animatedImagesEnabled } else { true } }

  /// Another screen, from the start.
  func arrive(_ s: Player.Screen) {
    // The screen that was left begins anew when it comes back.
    if let o = on, o !== s, !list.isEmpty { let l = list; let r = player.engine.sync { l.compactMap { x in x.node.flatMap { n in player.engine.show(n) { _ in 0 } ? o.stage.area(n) : nil } } }; o.canvas.invalidate(r) }
    stop(); on = s; began = Date(); s.canvas.onSharp = { [weak self, weak s] in if let self, let s, on === s { look() } }; look() }
  /// Layers of the screen are other ones now.
  func changed() { read = false; look() }
  func stop() { timer?.invalidate(); timer = nil; on?.canvas.onSharp = {}; on = nil; list = []; read = false; turn += 1 }

  /// Looks for GIFs beside the window. In a design without any there is nothing to do.
  private func look() {
    guard !read, Self.allowed, let s = on else { return }; let g = player.engine, now = turn
    g.run(urgent: false, keep: true) { [weak self] in
      guard g.scene.hasGifs else { return }; var out: [Turning] = [], left = 40_000
      s.stage.each { n in left -= 1; guard left > 0 else { return false }; let l = ((n.p.fills ?? []) + (n.p.strokes ?? [])).filter { $0.isGif && $0.visible }.compactMap { p in p.gif.flatMap { x in g.time(of: x).map { (x, $0) } } }.filter { $0.1.ends.count > 1 }; if !l.isEmpty { out.append(Turning(n, l)) }; return true }
      DispatchQueue.main.async { guard let self, self.turn == now, self.on === s else { return }; self.read = true; self.list = out; self.step() } } }
  private func again(_ t: Double) { timer?.invalidate(); let x = Timer(timeInterval: max(t, 1.0 / 60), repeats: false) { [weak self] _ in self?.step() }; RunLoop.main.add(x, forMode: .common); timer = x }
  private func step() {
    guard let s = on, player.now === s, player.window != nil, !list.isEmpty else { return }
    // Hidden, or still drawing the picture before: later.
    guard !s.canvas.isHidden, s.canvas.idle, Driver.hidden || player.window?.occlusionState.contains(.visible) == true else { again(s.canvas.isHidden ? 0.1 : 0.01); return }
    let c0 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID), t0 = CACurrentMediaTime(), t = Date().timeIntervalSince(began), view = s.canvas.visiblePage, e = player.engine; var due = Double.infinity, areas: [CGRect] = [], any = false
    e.sync { held = max(held, CACurrentMediaTime() - t0); for x in list { guard let n = x.node, s.stage.holds(n) else { continue }; let a = s.stage.area(n); guard a.intersects(view) else { due = min(due, t + 0.1); any = true; continue }
      if e.show(n, { g in x.gifs.first { $0.gif.hash == g.hash }?.time.at(t).frame }) { areas.append(a) }; for q in x.gifs { if let k = q.time.at(t).next { due = min(due, k); any = true } } } }
    if !areas.isEmpty { s.canvas.invalidate(areas); shown += 1 }; let took = CACurrentMediaTime() - t0; slowest = max(slowest, took); worked = max(worked, Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - c0) / 1e9); if took > 0.016 { long += 1 }; if any, due.isFinite { again(due - Date().timeIntervalSince(began)) } }
}
