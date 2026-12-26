import AppKit
import FigCodec

extension Driver {
  /// playthree 4 : on the largest screens of the page, one press that sets a variable, changes the state of a copy and opens another large screen over it. How long until all of it is there, and the longest time the window stood still meanwhile. Numbers only. nil for a line it does not know.
  func heavily(_ w: [String]) -> Double? {
    guard w[0] == "playthree", w.count > 1, let most = Int(w[1]) else { return nil }; guard let p = editor.browser.player, let g = editor.engine else { log += "   not playing\n"; return 0.1 }
    func pass(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    func size(_ i: Int) -> Int { g.scene.everything(in: i).reduce(0) { $0 + (g.scene.kind($1) == "INSTANCE" ? 20 : 1) } }
    let l = g.sync { g.scene.screens(g.scene.pages[editor.pageIndex]).map { ($0, size($0)) }.sorted { $0.1 > $1.1 }.prefix(most + 1).map(\.0) }, all = g.sync { g.scene.modes.groups(items: true) }
    /// Steps of a millisecond until `done`, and the longest of them. `own`: what `f` itself took.
    func time(_ f: () -> Void, _ done: () -> Bool) -> (all: Double, own: Double, worst: Double) {
      let t = CACurrentMediaTime(); f(); let own = CACurrentMediaTime() - t; var last = CACurrentMediaTime(), worst = own; while !done(), last - t < 6 { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.001)); let n = CACurrentMediaTime(); worst = max(worst, n - last); last = n }
      return ((last - t) * 1000, own * 1000, worst * 1000) }
    // What a busy Mac makes of two milliseconds of plain work, to compare with.
    func plain() -> Double { var worst = 0.0; for _ in 0..<12 { let t = CACurrentMediaTime(), c = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID); while clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - c < 2_000_000 {}; worst = max(worst, CACurrentMediaTime() - t); pass(0.02) }; return worst * 1000 }
    func one(_ i: Int, over k: Int) {
      p.restart(at: i); pass(1.5); guard p.now.stage.index == i else { log += "   another screen came\n"; return }
      // A variable that is worth something else afterwards, and a copy that has another state.
      var set: Link.Action?, turn: (Node, Int)?, n = 0
      g.sync { let st = p.now.stage; for q in all { for x in q.items where set == nil { let v: Modes.Value; switch x.kind { case .color: v = .color([0.9, 0.1, 0.3, 1]); case .number: v = .number(3); default: continue }; if st.set(x.id, to: v, at: nil, p.values) != nil { set = .init(kind: .set(x.id, v)) } } }
        st.each { c in n += 1; if turn == nil, c.p.type == "INSTANCE", st.state(c) != nil, let t = g.scene.statesNear(c).first(where: { $0 != st.state(c) && st.holder(c, $0) === c }) { turn = (c, t) }; return true } }
      guard let turn else { log += "   \(n) layers, no copy with states\n"; return }; var link = Link(event: .click); link.actions = (set.map { [$0] } ?? []) + [.init(kind: .state, target: turn.1), .init(kind: .over, target: k)]
      let busy = plain(), r = time({ p.run(link, turn.0) }) { !p.now.stage.over.isEmpty && !p.isOld(p.now) }; var over = 0; g.sync { p.now.stage.each { _ in over += 1; return true } }
      log += String(format: "   %d layers, with the overlay %d; %@ all there after %.1f ms, the press itself %.1f, still for %.1f at most; made beside in %d ms, put in place in %.1f; 2 ms of work took up to %.1f\n", n, over, set == nil ? "no variable," : "", r.all, r.own, r.worst, Int(p.now.cost ?? 0), p.putTimes.last ?? 0, busy)
      pass(0.6) }
    RunLoop.main.add(Timer(timeInterval: 0.01, repeats: false) { _ in for (k, i) in l.prefix(most).enumerated() where l.count > 1 { guard self.editor.browser.player === p else { break }; for _ in 0..<2 { one(i, over: l[(k + 1) % l.count]) } } }, forMode: .common); return Double(l.count) * 7 + 1 }
}
