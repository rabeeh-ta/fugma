import Foundation
import CoreGraphics
import FigCodec

// figtool file soak <seconds> [stay] [pages, or "heavy"]   a long day at the desk without a window: the file opens, pages come and go, there is scrolling, zooming, picking, editing,
// undo, redo, copying, exporting, searching and other modes, then it closes, over and over. After each round it says what is held once everything is quiet. It has to level off.
// `stay` rounds share one open file, with every step kept for undo as the window does. SOAK_HOLD waits at the end so that `leaks` and `heap` can look.

private final class Watcher: @unchecked Sendable { private let l = NSLock(); private var top = 0, on = true
  init() { Thread.detachNewThread { [self] in while true { usleep(15_000); let f = footprint(); l.lock(); top = max(top, f); let go = on; l.unlock(); if !go { return } } } }
  func take() -> Int { l.lock(); defer { top = 0; l.unlock() }; return top >> 20 }
  func stop() { l.lock(); on = false; l.unlock() } }

/// What the program itself still holds, in MB, without what the Mac keeps ready for it.
func inUse() -> Double { var s = malloc_statistics_t(); malloc_zone_statistics(nil, &s); return Double(s.size_in_use) / 1048576 }

func soak(_ u: URL, _ seconds: Double, stay: Int, pages which: [Int]?) throws {
  setvbuf(stdout, nil, _IOLBF, 0); let end = Date().addingTimeInterval(seconds), w = Watcher(); var rng = Steady(UInt64(getpid())), round = 0, open: [Int] = [], closed: [Int] = [], peaks: [Int] = [], kept = 0
  func quiet() -> Int { usleep(400_000); malloc_zone_pressure_relief(nil, 0); return footprint() >> 20 }
  let hold = ProcessInfo.processInfo.environment["SOAK_HOLD"]; var uses: [Double] = []
  // With the unpacked design in a file, as in the app. Without this it counts as memory in use.
  if let k = ProcessInfo.processInfo.environment["SOAK_KEPT"] { Kept.folder = URL(fileURLWithPath: k) }
  print("start \(footprint() >> 20) MB"); print("round  highest  page left  file closed  in use  steps  what was done")
  var turn = 0
  while Date() < end || round == 0 {
    weak var gone: Engine?; var did: [String: Int] = [:], line = 0, last = 0, held = 0
    try autoreleasepool {
      let e = try Engine(u), s = e.scene; gone = e; s.held = { _ in false }; let order = which ?? heaviest(s, empty: false); var undo: [Step] = []; let search = e.sync { FileSearch(s) }; search.prepare()
      func did1(_ k: String) { did[k, default: 0] += 1 }
      for _ in 0..<stay { if Date() > end, line > 0 { break }; line += 1
        for _ in 0..<4 { try autoreleasepool {
          let n = order[turn % order.count]; turn += 1; guard s.pages.indices.contains(n) else { return }
          let p = try Window(e, n), (v, z) = p.fit(e); did1("pages"); _ = p.show(e, v, z); s.near = { v }
          let tops = e.sync { p.page.children.filter { ($0.p.size?.width ?? 0) > 60 }.map(\.pageFrame) }
          for k in 0..<4 { guard let f = rng.pick(tops) else { break }; let z = [0.1, 0.35, 1, 2.5][k] as CGFloat
            for y in 0..<5 { did["squares", default: 0] += p.show(e, Window.view(CGPoint(x: f.minX + rng.part() * f.width, y: f.minY + CGFloat(y) * 500 / z), z), z) } }
          var hits: [Node] = []; for _ in 0..<60 { guard let f = rng.pick(tops) else { break }; let q = CGPoint(x: f.minX + rng.part() * f.width, y: f.minY + rng.part() * f.height); if let n = e.peek({ Window.deepest(p.page, q, $0) }) { hits.append(n); did1("picked") } }
          let was = undo.count
          for (k, n) in hits.prefix(16).enumerated() { let t = n.p.transform ?? .identity
            let l: [Edit] = [[.opacity(0.2 + rng.part() / 2)], [.fill([rng.part(), rng.part(), 0.5, 1])], [.rename("Layer \(k)")], [.move(CGPoint(x: t.tx + 10, y: t.ty + 5))]][k % 4]
            if let st = try? e.sync({ try s.change([(n, l)]) }), !st.isEmpty { undo.append(st); did1("edits") }
            e.sync { _ = s.catchUp(for: 0.02); s.renewed = [] } }
          _ = p.show(e, v, z)
          func back() { var redo: [Step] = []; while undo.count > was { redo.append(e.sync { s.revert(undo.removeLast(), e.archive) }) }; while let r = redo.popLast() { undo.append(e.sync { s.revert(r, e.archive) }) }; did1("undo and redo") }
          if turn % 2 == 0 { back(); back() }; e.sync { while s.catchUp(for: 0.05) {} ; s.renewed = [] }; _ = p.show(e, v, z)
          if let n = hits.first(where: { s.canCopy($0) && $0.p.type != "INSTANCE" }) ?? p.page.children.first(where: { s.canCopy($0) }) {
            if let c = try? e.sync({ try s.parcel(s.copied([n]), e.archive) }), let (st, _) = try? e.sync({ try s.paste(c, into: p.page, above: nil, e.archive) { $0.concatenating(CGAffineTransform(translationX: 40, y: 40)) } }) { undo.append(st); did1("pasted") }
            if let x = try? e.shared({ pause in try Painter(s, e.archive).export(n, ExportSpec(.png, .width(800)), pause: pause) }) { did["exported", default: 0] += x.data.isEmpty ? 0 : 1 } }
          e.sync { search.refresh() }; for q in ["a", "button", "the"] { did["found", default: 0] += search.find(q, first: 0, live: { true })?.count ?? 0 }
          if turn % 3 == 0 { let g = e.sync { s.modes.groups(items: false) }; if let one = g.first(where: { $0.modes.count > 1 }) { e.sync { s.modes.show([one.id: one.modes[1].id]); s.trim() }; let p = try Window(e, n), (v, z) = p.fit(e); _ = p.show(e, v, z); e.sync { s.modes.show([:]); s.trim() }; did1("modes") } }
          if turn % 8 == 0 { let to = FileManager.default.temporaryDirectory.appendingPathComponent("soak-\(getpid()).fig"); try e.shared { _ in try s.export(from: e.archive, to: to) }; try? FileManager.default.removeItem(at: to); did1("saved") }
        } }
        // The page is left, as when another one is chosen, and memory is asked back as the window does when the Mac runs short.
        held = undo.count; s.shown = nil; e.dropBackground(); e.sync { s.loosenSteps(); s.trim(); e.painter.trim() }; last = quiet(); open.append(last)
        if line < stay, Date() < end { print(String(format: "%5d  %7d  %9d            -  %6.1f  %5d", round, w.take(), last, inUse(), held)) } }
      if hold == "open" { print("holding", getpid()); sleep(60) }
      undo = []; e.stop() }
    let t = Date(); while gone != nil, Date().timeIntervalSince(t) < 3 { usleep(2000) }; if gone != nil { kept += 1 }
    Kept.settle(); let f = quiet(), top = w.take(), own = inUse(); uses.append(own); closed.append(f); peaks.append(top)
    print(String(format: "%5d  %7d  %9d  %11d  %6.1f  %5d  ", round, top, last, f, own, held) + did.sorted { $0.key < $1.key }.map { "\($0.value) \($0.key)" }.joined(separator: ", ")); round += 1 }
  w.stop(); print("rounds \(round), files not let go: \(kept), highest ever \(topFootprint()) MB")
  func half(_ l: [Int]) -> (Int, Int) { let k = max(l.count / 2, 1), a = l.prefix(k).sorted(), b = l.suffix(k).sorted(); return (a[a.count / 2], b[b.count / 2]) }
  let (x, y) = half(Array(closed.dropFirst(min(1, closed.count - 1)))); print("closed: earlier half \(x) MB, later half \(y) MB")
  // What is freed beside the work comes back a little later, so single rounds swing. Something that stays for good raises the lowest of them.
  let all = Array(uses.dropFirst(min(1, uses.count - 1))), k = max(all.count / 2, 1), first = all.prefix(k).min()!, final = all.suffix(k).min()!; print(String(format: "least held in the earlier rounds %.1f MB, in the later ones %.1f MB: ", first, final) + (final <= first + 2 ? "level" : "GROWING"))
  if hold == "closed" { print("holding", getpid()); sleep(60) }
  if kept > 0 { exit(1) }
}
