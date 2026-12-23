import Foundation
import CoreGraphics
import FigCodec

func footprint() -> Int {
  var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
  _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
  return Int(i.phys_footprint)
}
/// Opens a page the way the app does, without a window: same engine, tile size and invalidation, in a 1240 x 860 point view at 2x.
/// Every 5 ms the main thread asks for the document, as a click or an edit would. Those waits, and the ones for adding layers, are recorded.
final class Harness {
  struct Key: Hashable { let x, y: Int }
  let t0 = Date(), e: Engine, view = CGSize(width: 1240, height: 860)
  var page: Node!, tiles: [Key: CGImage] = [:], pending: [Key: Int] = [:], stale = Set<Key>(), ticket = 0, asked = 0, drafts = 0
  var visible = CGRect.zero, s: CGFloat = 1, left = 0, fitted = false, waits: [Double] = [], shown: Double?
  let liveLock = NSLock(); var live = Set<Int>()
  init(_ u: URL) throws { e = try Engine(u) }
  var now: Double { Date().timeIntervalSince(t0) * 1000 }
  func rect(_ k: Key) -> CGRect { CGRect(x: CGFloat(k.x) * s, y: CGFloat(k.y) * s, width: s, height: s) }
  func refresh() {
    guard fitted else { return }
    for y in Int(floor(visible.minY / s))...Int(floor(visible.maxY / s)) { for x in Int(floor(visible.minX / s))...Int(floor(visible.maxX / s)) {
      let k = Key(x: x, y: y); guard tiles[k] == nil || stale.contains(k), pending[k] == nil else { continue }
      ticket += 1; asked += 1; let t = ticket, r = rect(k); pending[k] = t; stale.remove(k); liveLock.lock(); live.insert(t); liveLock.unlock()
      e.tile(page, r.insetBy(dx: -r.width / 512, dy: -r.width / 512), scale: 512 / r.width, live: { [self] in liveLock.lock(); defer { liveLock.unlock() }; return live.contains(t) }) { [self] out in
        DispatchQueue.main.async { [self] in
          guard pending[k] == t else { return }
          switch out {
          case .draft(let im): drafts += 1; if tiles[k] == nil { tiles[k] = im }
          case .final(let im): tiles[k] = im; pending[k] = nil
          case .cancelled: pending[k] = nil; refresh() }
          if left == 0, shown == nil, tiles.count >= pending.count { shown = now }
          if left == 0, pending.isEmpty { finish() }
        } }
    } }
    liveLock.lock(); live = Set(pending.values); liveLock.unlock()
  }
  func finish() {
    let w = waits.sorted()
    print(String(format: "everything showing: %.0f ms", shown ?? 0)); print(String(format: "fully drawn: %.0f ms, tiles: %d, asked for: %d, drafts: %d, footprint: %d MB", now, tiles.count, asked, drafts, footprint() >> 20))
    if !w.isEmpty { print(String(format: "main thread waits: %d, total %.0f ms, median %.2f ms, 99%% %.1f ms, longest %.1f ms", w.count, w.reduce(0, +), w[w.count / 2], w[w.count * 99 / 100], w.last!)) }
    if ProcessInfo.processInfo.environment["FIG_SUM"] != nil {   // one checksum over the pixels of every tile
      var h: UInt64 = 14695981039346656037
      for k in tiles.keys.sorted(by: { ($0.y, $0.x) < ($1.y, $1.x) }) { for b in tiles[k]!.dataProvider!.data! as Data { h = (h ^ UInt64(b)) &* 1099511628211 } }
      print("pixels:", String(h, radix: 16))
    }
    Kept.settle(); exit(0)
  }
  func open(_ n: Int, probe: Bool) throws -> Never {
    print(String(format: "file read: %.0f ms", now))
    let (page, ids) = try e.sync { try e.scene.emptyPage(n) }; self.page = page; left = ids.count
    e.run(urgent: true) { [self] in
      let boxes = ids.map { (try? e.scene.frame($0)) ?? .null }, all = boxes.reduce(CGRect.null) { $0.union($1) }
      DispatchQueue.main.async { [self] in
        let zoom = min(max(min((view.width - 80) / all.width, (view.height - 80) / all.height), 0.003), 4)
        visible = CGRect(x: all.midX - view.width / 2 / zoom, y: all.midY - view.height / 2 / zoom, width: view.width / zoom, height: view.height / zoom)
        s = CanvasLevel.size(CanvasLevel.level(zoom * 2)); fitted = true; refresh()
        var built: [Int: Node] = [:]
        for k in ids.indices { e.run(urgent: false) { [self] in let n = try? e.scene.layer(ids[k])
          DispatchQueue.main.async { [self] in
            left -= 1; if let n { built[k] = n }
            let w = Date(); e.sync { page.children = built.sorted { $0.key < $1.key }.map(\.value) }
            if let n { let r = e.sync { n.extent.applying(n.p.transform ?? .identity) }; waits.append(Date().timeIntervalSince(w) * 1000)
              let wide = e.sync { e.painter.affected(r) }
              for k in Set(tiles.keys).union(pending.keys) where rect(k).intersects(wide) { stale.insert(k); pending[k] = nil }
              refresh() }
            if left == 0 { print(String(format: "layers ready: %.0f ms", now)); if pending.isEmpty { finish() } }
          } } }
      }
    }
    if probe {
      let timer = DispatchSource.makeTimerSource(queue: .main); timer.schedule(deadline: .now(), repeating: .milliseconds(5))
      timer.setEventHandler { [self] in let t = Date(); e.sync {}; waits.append(Date().timeIntervalSince(t) * 1000) }; timer.resume()
      withExtendedLifetime(timer) { dispatchMain() }
    }
    dispatchMain()
  }
}
