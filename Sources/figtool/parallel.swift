import Foundation
import CoreGraphics
import FigCodec

/// figtool file parallel from to [per level] : squares drawn on several threads from copies, against the same squares drawn by one thread from the layers themselves.
func parallelCheck(_ u: URL, _ a: Int, _ b: Int, _ each: Int) throws {
  let e = try Engine(u), other = try Engine(u); var n = 0, bad = 0, fast = 0.0, slow = 0.0
  for p in a...min(b, e.scene.pages.count - 1) {
    func open(_ e: Engine) throws -> Node { let (page, ids) = try e.sync { e.scene.trim(); e.painter.trim(); return try e.scene.emptyPage(p) }; page.children = ids.compactMap { try? e.scene.layer($0) }; return page }
    let one = try open(e), two = try open(other), lock = NSLock()
    for level in [-4, -2, 0, 1] { let list = spreadOut(squares(one, CGFloat(level)), each), g = DispatchGroup(); var got = [Int: CGImage]()
      var t = Date(); for (i, r) in list.enumerated() { g.enter(); e.tile(one, r, scale: 512 / r.width, live: { true }) { if case .draft = $0 { return }; if case .final(let im) = $0 { lock.lock(); got[i] = im; lock.unlock() }; g.leave() } }
      g.wait(); fast += Date().timeIntervalSince(t); t = Date()
      let want = list.map { r in autoreleasepool { other.sync { other.painter.render(two, r, scale: 512 / r.width)! } } }; slow += Date().timeIntervalSince(t)
      for (i, r) in list.enumerated() { n += 1; guard let x = got[i] else { bad += 1; print("missing", r); continue }; let d = differing(x, want[i], by: 0)
        if d.count > 0 { bad += 1; if bad < 20 { print("  page \(p) level \(level) at \(Int(r.minX)),\(Int(r.minY)): \(d.count) pixels, worst \(d.worst)") } } } }
  }
  print(String(format: "%@ %d squares, %d differ. %d threads %.1f s, one thread %.1f s", bad == 0 ? "PASS" : "FAIL", n, bad, Engine.painters, fast, slow))
}

/// figtool file stress seconds : squares are drawn without a break while layers are edited, undone, hidden and loaded, pages change and engines close.
/// At the end of each round everything still on screen must look exactly as if it were drawn anew.
func stress(_ u: URL, _ seconds: Double) throws {
  let end = Date().addingTimeInterval(seconds); var rounds = 0, edits = 0, drawn = 0, wrong = 0, compared = 0, longest = 0.0, rng = SystemRandomNumberGenerator()
  while Date() < end { try autoreleasepool {
    let e = try Engine(u); defer { e.stop() }
    for _ in 0..<6 where Date() < end {
      let p = Int.random(in: 0..<e.scene.pages.count, using: &rng); e.dropBackground()
      let (page, ids) = try e.sync { e.scene.trim(); e.painter.trim(); return try e.scene.emptyPage(p) }
      for i in ids.prefix(300) { e.run(urgent: false) { if let n = try? e.scene.layer(i) { page.children.append(n) } } }
      let lock = NSLock(); var tiles: [Int: CGImage] = [:], ticket: [Int: Int] = [:], next = 0
      while e.sync({ page.children.count }) < min(ids.count, 1 + Int.random(in: 0...300, using: &rng)) { usleep(200) }
      let list = e.sync { () -> [CGRect] in let l = squares(page, [-3, -2, -1, 0].randomElement()!); return Array(l.dropFirst(l.isEmpty ? 0 : Int.random(in: 0..<l.count, using: &rng)).prefix(24)) }
      func ask(_ i: Int) { next += 1; let t = next, r = list[i]; lock.lock(); ticket[i] = t; lock.unlock()
        e.tile(page, r, scale: 512 / r.width, rank: Int.random(in: 0...9, using: &rng), live: { lock.lock(); defer { lock.unlock() }; return ticket[i] == t }) { o in
          lock.lock(); if case .final(let im) = o, ticket[i] == t { tiles[i] = im; ticket[i] = nil; drawn += 1 }; lock.unlock() } }
      list.indices.forEach(ask); var steps: [(Node, Snapshot)] = []
      func redraw(_ a: CGRect) { for i in list.indices where list[i].intersects(a) { ask(i) } }
      for _ in 0..<Int.random(in: 5...60, using: &rng) {
        let t = Date(), area: CGRect = e.sync {
          longest = max(longest, Date().timeIntervalSince(t))
          if !steps.isEmpty, Bool.random(using: &rng) { let (n, s) = steps.removeLast(); let was = e.painter.affected(n.extent.applying(n.toPage)); e.scene.restore(n, s); return was.union(e.painter.affected(n.extent.applying(n.toPage))) }
          var n = page; for _ in 0..<Int.random(in: 1...5, using: &rng) { if let k = n.children.filter({ $0.p.visible != false && !$0.insideInstance }).randomElement(using: &rng) { n = k } }
          guard n !== page else { return .null }; let s = e.scene.state(n), was = e.painter.affected(n.extent.applying(n.toPage)), m = n.p.transform ?? .identity
          let c: Edit = [.opacity(0.5), .visible(false), .move(CGPoint(x: m.tx + 30, y: m.ty - 20)), .fill([1, 0, 0])].randomElement(using: &rng)!
          guard (try? e.scene.edit(n, c)) != nil else { e.scene.restore(n, s); return was }; steps.append((n, s)); edits += 1; return was.union(e.painter.affected(n.extent.applying(n.toPage))) }
        redraw(area); usleep(UInt32.random(in: 0...4000, using: &rng))
      }
      rounds += 1; if Int.random(in: 0..<4, using: &rng) == 0 { continue }     // leave in the middle of everything
      while e.sync({ page.children.count }) < min(ids.count, 300) { usleep(500) }; redraw(.infinite)
      while true { lock.lock(); let left = ticket.count; lock.unlock(); if left == 0 { break }; usleep(500) }
      // An edit only redraws what it says it touches: do a few more, then compare with a fresh drawing.
      for (n, s) in steps.suffix(3).reversed() { let a: CGRect = e.sync { let was = e.painter.affected(n.extent.applying(n.toPage)); e.scene.restore(n, s); return was.union(e.painter.affected(n.extent.applying(n.toPage))) }; redraw(a) }
      while true { lock.lock(); let left = ticket.count; lock.unlock(); if left == 0 { break }; usleep(500) }
      for i in list.indices.shuffled(using: &rng).prefix(8) { let r = list[i]; compared += 1; let d: (count: Int, worst: Int, at: CGPoint) = e.sync { e.painter.trim(); return differing(tiles[i]!, e.painter.render(page, r, scale: 512 / r.width)!, by: 0) }
        if d.count > 0 { wrong += 1; print("  differs: page \(p) at \(r), \(d.count) pixels, worst \(d.worst)") } }
    } } }
  print("\(wrong == 0 ? "PASS" : "FAIL") rounds \(rounds), edits and undos \(edits), squares drawn \(drawn), compared \(compared), wrong \(wrong), longest wait for the document \(Int(longest * 1000)) ms, memory \(footprint() >> 20) MB")
}
