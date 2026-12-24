import FigCodec
import Foundation

/// figtool design.fig closetest : a design closed again and again while its layers are still held, still read and still drawn. A layer kept too long has nothing in it, and nothing ends the app.
func closeTest(_ u: URL) throws {
  var gone = 0, empty = 0, drawn = 0, early = 0; let rounds = 40, count = NSLock(), from = Date()
  for k in 0..<rounds where -from.timeIntervalSinceNow < 45 {
    weak var scene: Scene?; var kept: [Node] = [], page: Node!
    try autoreleasepool {
      let g = try Engine(u); scene = g.scene; page = try g.sync { try g.scene.page(k % g.scene.pages.count) }
      g.sync { for n in page.children.prefix(6) { kept.append(n); if k % 2 == 0 { kept += n.children } } }
      for i in 0..<8 { g.tile(page, CGRect(x: i * 400, y: 0, width: 400, height: 400), scale: 1, live: { true }) { t in switch t { case .draft: break; case .final: count.withLock { drawn += 1 }; case .cancelled: count.withLock { early += 1 } } } }
      if k % 3 == 0 { usleep(20_000) }; g.stop() }
    // Squares still waiting when a design closes are dropped without a word, so there is nothing to wait for but the design.
    let until = Date() + 5; while scene != nil, Date() < until { usleep(1000) }
    guard scene == nil else { print("FAIL round \(k): the design is still held after five seconds"); exit(1) }; gone += 1
    for n in kept + [page!] where !n.loaded { if n.children.isEmpty { empty += 1 } else { print("FAIL layers came from a closed design"); exit(1) } }
    for n in kept { _ = n.pageFrame; _ = n.extent } }
  print(gone, "of", rounds, "closed,", empty, "unread layers asked afterwards,", drawn, "squares drawn,", early, "called off"); if gone == 0 || empty == 0 { print("FAIL nothing was tried"); exit(1) }
}
