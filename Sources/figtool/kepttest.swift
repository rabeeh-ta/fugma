import Foundation
import FigCodec

/// figtool file kepttest folder : a design opened from its kept copy must be the same as one unpacked anew, and a damaged copy must never be used.
func keptTest(_ u: URL, _ dir: URL) throws {
  var bad = 0; func say(_ ok: Bool, _ s: String) { print(ok ? "pass" : "FAIL", s); if !ok { bad += 1 } }
  func open() throws -> (FigDocument, Double) { let t = Date(), z = try Archive(u), d = try FigDocument(canvas: z.view("canvas.fig")!); _ = try Scene(d); return (d, Date().timeIntervalSince(t) * 1000) }
  func files() -> [URL] { (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] }
  files().forEach { try? FileManager.default.removeItem(at: $0) }
  Kept.folder = nil; let (plain, t0) = try open()
  func same(_ a: FigDocument, _ b: FigDocument) -> Bool { a.message == b.message && a.nodes.count == b.nodes.count && a.nodes.indices.allSatisfy { a.nodes[$0] == b.nodes[$0] } && a.blobs.count == b.blobs.count && a.blobs.indices.allSatisfy { a.blobs[$0] == b.blobs[$0] } }
  Kept.folder = dir; let before = footprint(), (first, t1) = try open()
  // Reads all the time while the file takes the place of the memory.
  let n = first.message.count, group = DispatchGroup(), lock = NSLock(); var stop = false, wrong = 0, reads = 0
  for k in 0..<4 { DispatchQueue.global().async(group: group) { var i = k * 4096, w = 0, r = 0
    first.message.withUnsafeBytes { a in plain.message.withUnsafeBytes { b in
      while true { for _ in 0..<2000 { i = (i + 7919 * 16) % (n - 4096); if memcmp(a.baseAddress! + i, b.baseAddress! + i, 4096) != 0 { w += 1 }; r += 1 }; lock.lock(); let q = stop; lock.unlock(); if q { break } } } }
    lock.lock(); wrong += w; reads += r; lock.unlock() } }
  let full = footprint(); Kept.settle(); usleep(50_000); lock.lock(); stop = true; lock.unlock(); group.wait()
  say(wrong == 0, "\(reads) reads during the change-over, \(wrong) wrong"); say(files().count == 1 && files()[0].pathExtension == "design", "one file kept")
  say(same(plain, first), "same after the change-over")
  let after = footprint(); print("memory: \((full - before) >> 20) MB while unpacked, \((after - before) >> 20) MB once kept in the file, message \(n >> 20) MB")
  let (again, t2) = try open(); say(same(plain, again), "same when opened from the kept copy")
  print(String(format: "opening: %.0f ms without, %.0f ms the first time, %.0f ms from the kept copy", t0, t1, t2))
  for (what, at) in [("message", 40_000), ("lists", -20_000), ("head", 40), ("size", -1)] {
    let f = files()[0], h = try FileHandle(forUpdating: f), size = Int(try h.seekToEnd())
    if what == "size" { try h.truncate(atOffset: UInt64(size - 16384)) } else { let o = UInt64(at < 0 ? size + at : at); try h.seek(toOffset: o); let b = try h.read(upToCount: 1)![0]; try h.seek(toOffset: o); try h.write(contentsOf: [b ^ 4]) }
    try h.close(); let (d, _) = try open(); say(same(plain, d), "damaged \(what): refused, and unpacked anew"); Kept.settle(); say(files().count == 1, "and kept again") }
  files().forEach { try? FileManager.default.removeItem(at: $0) }; print(bad == 0 ? "all passed" : "\(bad) failed")
}
