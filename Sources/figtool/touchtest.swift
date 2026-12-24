import Foundation
import CoreGraphics
import CryptoKit
import FigCodec

// figtool file touchtest   pictures of an open design come from its own file while nobody has touched that. Here copies of the file are touched while they are open: written over in place, cut short,
// deleted, replaced by another, and written over in the middle of drawing. Every time the same squares must come out, and what is saved must be the design as it was. Afterwards nothing may hold the file.

private func squares(_ e: Engine, _ w: Window, _ v: CGRect, _ z: CGFloat) -> [String] {
  let (l, s) = Window.squares(v, z), lock = NSLock(), g = DispatchGroup(); var out = [String](repeating: "", count: l.count)
  for (k, r) in l.enumerated() { g.enter(); e.tile(w.page, r, scale: s, live: { true }) { t in switch t { case .draft: return
    case .final(let i): let c = CGContext(data: nil, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; c.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
      let m = SHA256.hash(data: Data(bytes: c.data!, count: i.width * i.height * 4)).description; lock.lock(); out[k] = m; lock.unlock()
    case .cancelled: break }; g.leave() } }
  g.wait(); return out }

func touchTest(_ u: URL) throws {
  setvbuf(stdout, nil, _IOLBF, 0); let t = Arranging.Tally(), fm = FileManager.default, dir = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("touchtest-\(getpid())"); try fm.createDirectory(at: dir, withIntermediateDirectories: true); defer { try? fm.removeItem(at: dir) }
  func copy(_ n: String) throws -> URL { let f = dir.appendingPathComponent(n + ".fig"); try? fm.removeItem(at: f); try fm.copyItem(at: u, to: f); try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: f.path); return f }
  /// What this program still has open or mapped of a file, asked from outside.
  func holds(_ n: String) -> [String] { let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof"); p.arguments = ["-p", "\(getpid())"]; p.standardOutput = o; p.standardError = FileHandle.nullDevice; guard (try? p.run()) != nil else { return ["lsof didn't run"] }
    let d = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); return String(decoding: d, as: UTF8.self).split(separator: "\n").filter { $0.contains("/" + n + ".fig") }.map(String.init) }
  func look(_ e: Engine) throws -> [String] { try heaviest(e.scene).prefix(2).flatMap { n -> [String] in let w = try Window(e, n), (v, z) = w.fit(e); return squares(e, w, v, z) + squares(e, w, Window.view(CGPoint(x: v.midX, y: v.midY), 0.25), 0.25) } }
  func same(_ x: URL, _ y: URL) throws -> Bool { let p = try Archive(x), q = try Archive(y); return try p.entries.keys.sorted() == q.entries.keys.sorted() && p.entries.keys.allSatisfy { try $0 == "meta.json" || $0 == "thumbnail.png" || p.view($0) == q.view($0) } }

  let ref = dir.appendingPathComponent("right.fig"); var right: [String] = []
  try autoreleasepool { let e = try Engine(copy("untouched")); right = try look(e); try e.scene.export(from: e.archive, to: ref); t.check("while open, the file is held", !holds("untouched").isEmpty); e.stop() }
  let pictures = try Archive(u).entries.filter { $0.key.hasPrefix("images/") }.map(\.value); print("\(right.count) squares, \(pictures.count) pictures in the file"); t.check("squares were drawn", !right.isEmpty && !right.contains(""))
  func junk(_ f: URL) throws { let h = try FileHandle(forWritingTo: f); for p in pictures { try h.seek(toOffset: UInt64(p.offset + 30)); try h.write(contentsOf: Data(repeating: 7, count: p.size)) }; try h.close() }
  let ways: [(String, (URL) throws -> Void)] = [("untouched", { _ in }), ("written over", junk), ("cut short", { let h = try FileHandle(forWritingTo: $0); try h.truncate(atOffset: 1000); try h.close() }), ("deleted", { try fm.removeItem(at: $0) }),
    ("replaced", { let o = dir.appendingPathComponent("other.tmp"); try Data(repeating: 9, count: 5000).write(to: o); _ = try fm.replaceItemAt($0, withItemAt: o) }), ("while drawing", junk)]
  for (what, touch) in ways {
    let name = what.replacingOccurrences(of: " ", with: "-"), f = try copy(name)
    try autoreleasepool { let e = try Engine(f); defer { e.stop() }; usleep(100_000)
      if what == "while drawing" { nonisolated(unsafe) var over = false; let g = DispatchGroup(); g.enter(); Thread.detachNewThread { usleep(30_000); try? junk(f); over = true; g.leave() }; var wrong = 0, rounds = 0; repeat { rounds += 1; if try look(e) != right { wrong += 1 }; e.ease() } while !over; g.wait(); t.check("\(what): \(wrong) of \(rounds) rounds wrong", wrong == 0) }
      else { _ = try look(e); e.ease(); try touch(f) }
      // Decoded pictures were given back, so all of them are read again.
      t.check("\(what): the same squares", try look(e) == right); let out = dir.appendingPathComponent("out.fig"); try? fm.removeItem(at: out); try e.scene.export(from: e.archive, to: out); t.check("\(what): saved as it was", try same(out, ref)) }
    // Threads that were at work let go a moment later.
    var left = holds(name); for _ in 0..<20 where !left.isEmpty { usleep(100_000); left = holds(name) }; t.check("\(what): closed, and nothing holds the file: \(left)", left.isEmpty) }
  print("\(t.ok) right, \(t.bad) wrong"); if t.bad > 0 { exit(1) }
}
