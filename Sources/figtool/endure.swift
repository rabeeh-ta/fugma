import Foundation
import CoreGraphics
import FigCodec

// figtool file endure <rounds>   opens the file again and again the way the app does: a page is being built and drawn while this thread keeps asking
// for the document, the page changes in the middle, the file is closed at any moment. Says if anything stops, and where memory goes.
// figtool file listwait          how long a layer list waits for the drawing: a question per row, and all rows in one go

private func megabytes() -> Int { footprint() >> 20 }
private final class Mark: @unchecked Sendable { private let l = NSLock(); private var n = 0; var value: Int { l.lock(); defer { l.unlock() }; return n }; func up() { l.lock(); n += 1; l.unlock() } }

func endure(_ u: URL, _ rounds: Int) throws -> Never {
  setvbuf(stdout, nil, _IOLBF, 0); let step = NSLock(); var name = "", since = Date()
  func at(_ s: String) { step.lock(); name = s; since = Date(); step.unlock() }
  Thread.detachNewThread { while true { usleep(100_000); step.lock(); let t = Date().timeIntervalSince(since), n = name; step.unlock(); if t > 15 { print("STOPPED at", n); exit(2) } } }
  var memory: [Int] = [], slow = 0.0, kept = 0, times: [Double] = [], undone = 0
  for r in 0..<rounds {
    weak var gone: Engine?
    try autoreleasepool {
      at("round \(r), reading"); let t0 = Date(), e = try Engine(u); times.append(Date().timeIntervalSince(t0) * 1000); gone = e; let pages = e.scene.pages.count, keep = Mark(), dropped = Mark(), drawn = Mark()
      for turn in 0..<4 {
        at("round \(r), page change \(turn)"); let (page, ids) = try e.sync { e.scene.trim(); e.painter.trim(); return try e.scene.emptyPage((r * 4 + turn) % pages) }
        e.dropBackground(); for i in ids.prefix(400) { e.run(urgent: false) { if let n = try? e.scene.layer(i) { page.children.append(n) } } }
        e.run(urgent: false, keep: true) { keep.up() }; e.run(urgent: false) { dropped.up() }
        for k in 0..<6 { let b = CGRect(x: k * 2000, y: 0, width: 2000, height: 2000); e.tile(page, b, scale: 0.256, live: { true }) { if case .draft = $0 { return }; drawn.up() } }
        at("round \(r), asking during page \(turn)")
        for k in 0..<(r * 7 + turn * 5) % 40 { let t = Date(); _ = e.sync { page.children.count }; slow = max(slow, Date().timeIntervalSince(t)); if k % 8 == 0 { usleep(500) } } }
      if r % 3 == 0 { at("round \(r), waiting for work that must be kept"); while keep.value < 4 { usleep(500) }; kept += 1 }
      if r % 6 == 0 { at("round \(r), waiting for every tile"); while drawn.value < 24 { usleep(500) } }
      at("round \(r), closing"); e.stop()
    }
    at("round \(r), letting go"); let t = Date(); while gone != nil, Date().timeIntervalSince(t) < 2 { usleep(1000) }; if gone != nil { undone += 1 }
    memory.append(megabytes())
  }
  times.sort(); print("rounds: \(rounds), never stopped; kept work done in every one of \(kept) rounds that waited for it; engines not let go: \(undone)")
  print(String(format: "reading: median %.0f ms, longest %.0f; longest wait for the document %.1f ms", times[times.count / 2], times.last!, slow * 1000))
  print("memory after each round, MB:", memory.map(String.init).joined(separator: " ")); exit(undone == 0 ? 0 : 1)
}

func listwait(_ u: URL) throws -> Never {
  let e = try Engine(u); var one: [Double] = [], all: [Double] = [], single: [Double] = [], turn = 0
  for n in e.scene.pages.indices { for go in [false, true] where turn < 80 {
    turn += 1; let page = try e.sync { () -> Node in e.scene.trim(); e.painter.trim(); return try e.scene.page(n) }, b = e.sync { Painter.bounds(page) }; guard page.children.count > 3, b.width.isFinite, b.width > 0 else { break }
    // A window over the first layers at 33%, on a sharp screen, as when a tab comes back: every tile still to be drawn.
    let left = Mark(), w: CGFloat = 512 / 0.66, first = page.children[0].pageFrame; for k in 0..<8 { e.tile(page, CGRect(x: first.minX + CGFloat(k % 4) * w, y: first.minY + CGFloat(k / 4) * w, width: w, height: w), scale: 0.66, live: { true }) { if case .draft = $0 { return }; left.up() } }
    usleep(8000); let t = Date(); _ = e.sync { 0 }; single.append(Date().timeIntervalSince(t) * 1000); let ask = { for _ in 0..<45 { _ = e.sync { page.children.count } } }
    if go { e.sync(ask) } else { ask() }; let ms = Date().timeIntervalSince(t) * 1000, busy = left.value < 8; if busy { if go { all.append(ms) } else { one.append(ms) } }
    let t2 = Date(); while left.value < 8, Date().timeIntervalSince(t2) < 5 { usleep(1000) } } }
  for (s, l) in [("a single question", single.sorted()), ("a question per row", one.sorted()), ("all rows in one go", all.sorted())] where !l.isEmpty { print(String(format: "%@: median %.1f ms, longest %.1f ms, over 16 ms %d of %d, 45 rows while tiles are drawn", s, l[l.count / 2], l.last!, l.filter { $0 > 16 }.count, l.count)) }; exit(0)
}
