import Foundation
import CoreGraphics
import CryptoKit
import FigCodec

// figtool file holdtest [wait]   The file of an open design is emptied, and everything goes on as if nothing had happened. Then memory is asked back while a page is in view.
// `wait` works on the file itself instead of a copy, and waits for a line of input after opening: time enough to pull out the disk it is on.

private func sum(_ i: CGImage) -> String {
  guard let c = CGContext(data: nil, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return "?" }
  c.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)); return SHA256.hash(data: Data(bytes: c.data!, count: i.width * i.height * 4)).prefix(8).map { String(format: "%02x", $0) }.joined() }

/// The finished squares of a view, as numbers that can be compared.
private func marks(_ e: Engine, _ w: Window, _ v: CGRect, _ z: CGFloat) -> [String] {
  let (l, s) = Window.squares(v, z), lock = NSLock(), g = DispatchGroup(); var out = [String](repeating: "", count: l.count)
  for (k, r) in l.enumerated() { g.enter(); e.tile(w.page, r, scale: s, live: { true }) { t in switch t { case .draft: return; case .final(let i): let m = sum(i); lock.lock(); out[k] = m; lock.unlock(); case .cancelled: break }; g.leave() } }
  g.wait(); return out }

func holdTest(_ u: URL, wait: Bool) throws {
  setvbuf(stdout, nil, _IOLBF, 0); let t = Arranging.Tally(), fm = FileManager.default, dir = fm.temporaryDirectory.appendingPathComponent("holdtest-\(getpid())"); try fm.createDirectory(at: dir, withIntermediateDirectories: true); defer { try? fm.removeItem(at: dir) }
  Kept.folder = dir.appendingPathComponent("kept")     // as in the app
  func look(_ e: Engine) throws -> [String] { var all: [String] = []; for n in heaviest(e.scene).prefix(2) { let w = try Window(e, n), (v, z) = w.fit(e); all += marks(e, w, v, z); all += marks(e, w, Window.view(CGPoint(x: v.midX, y: v.midY), 0.3), 0.3) }; return all }
  func digest(_ f: URL) throws -> String { SHA256.hash(data: try Data(contentsOf: f, options: .mappedIfSafe)).prefix(8).map { String(format: "%02x", $0) }.joined() }
  // Designs made here carry a note inside with the name of the file, the time and a new number, which is another one every time.
  func place(_ n: String) throws -> URL { let d = dir.appendingPathComponent(n); try fm.createDirectory(at: d, withIntermediateDirectories: true); return d.appendingPathComponent("saved.fig") }
  /// The parts of two saved files that differ, by name.
  func apart(_ x: URL, _ y: URL) throws -> [String] { let p = try Archive(x), q = try Archive(y); return try Set(p.entries.keys).union(q.entries.keys).filter { try p.view($0) != q.view($0) }.sorted() }
  /// Whether another program finds every part of a file whole.
  func whole(_ f: URL) -> Bool { let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip"); p.arguments = ["-tqq", f.path]; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; do { try p.run() } catch { return false }; p.waitUntilExit(); return p.terminationStatus == 0 }
  let a = try place("before"), twice = try place("twice"), b = try place("after"); var file = u
  if !wait { file = dir.appendingPathComponent("design.fig"); try fm.copyItem(at: u, to: file); try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path) }
  var right: [String] = [], saved = ""
  if !wait { let e = try Engine(file); right = try look(e); try e.scene.export(from: e.archive, to: a); saved = try digest(a); try e.scene.export(from: e.archive, to: twice); t.check("saving twice gives the same design", try apart(a, twice).filter { $0 != "meta.json" }.isEmpty); t.check("another program finds it whole", whole(a)); let more = try Engine(a); try more.scene.export(from: more.archive, to: twice); more.stop(); t.check("also after opening and saving it again", whole(twice)); t.check("which changes nothing", try apart(a, twice).filter { $0 != "meta.json" }.isEmpty); e.stop(); print("drawn \(right.count) squares and saved, with the file there") }
  let e = try Engine(file)
  if wait { print("open; press return when the disk is gone"); _ = readLine(); t.check("the file is gone", !fm.fileExists(atPath: file.path)) }
  else {
    let h = try FileHandle(forWritingTo: file); try h.truncate(atOffset: 0); try h.write(contentsOf: Data(repeating: 7, count: 100_000)); try h.close(); print("the file was emptied while it was open") }
  let now = try look(e); print("drawn \(now.count) squares"); t.check("squares were drawn", !now.isEmpty && !now.contains("")); if !wait { t.check("they look the same", now == right) }
  try e.scene.export(from: e.archive, to: b); let again = try Engine(b); t.check("what is saved opens", !again.scene.pages.isEmpty); again.stop(); if !wait { let l = try apart(a, b); t.check("and is the same: \(l)", l.allSatisfy { $0 == "meta.json" }); t.check("and is whole", whole(b)) }

  // Memory is asked back while the page stays in view.
  let w = try Window(e, heaviest(e.scene)[0]), (v, z) = w.fit(e), first = marks(e, w, v, z); usleep(300_000); let full = footprint() >> 20, held = inUse()
  e.ease(); malloc_zone_pressure_relief(nil, 0); usleep(500_000); let light = footprint() >> 20, less = inUse()
  let t0 = Date(), second = marks(e, w, v, z); print(String(format: "asked for memory: %d MB, then %d MB (held by the program %.0f and %.0f MB); the view drawn again in %.0f ms", full, light, held, less, Date().timeIntervalSince(t0) * 1000)); t.check("the same after memory was given back", first == second); t.check("less is held than before", less < held)
  // Every layer on every page can be copied and pasted beside itself, and undo takes it back.
  var tried = 0, not: [String] = []; for k in e.scene.pages.indices.prefix(12) { let p = try e.scene.page(k), n = p.children.count; e.scene.shown = p
    for c in p.children.prefix(40) { tried += 1; do { let (st, new) = try e.scene.paste(e.scene.copied([c]), into: p, above: nil) { $0.concatenating(CGAffineTransform(translationX: 50, y: 50)) }; if new.count != 1 || p.children.count != n + 1 { not.append(c.p.type ?? "?") }; _ = e.scene.revert(st, e.archive); if p.children.count != n { not.append("undo " + (c.p.type ?? "?")) } } catch { not.append("\(c.p.type ?? "?") \(error)") } } }
  t.check("\(tried) layers copied and pasted, not: \(Set(not).sorted())", not.isEmpty); e.scene.shown = nil
  // Copied layers don't keep the page they came from.
  weak var left: Node?; var clip: Scene.Copied?
  try autoreleasepool { let p = try e.scene.page(heaviest(e.scene)[0]); left = p; if let n = p.children.first { clip = try e.scene.copied([n]) } }
  t.check("something was copied", clip != nil); t.check("the page it was on is let go of", left == nil); withExtendedLifetime(clip) {}
  e.stop(); print("\(t.ok) right, \(t.bad) wrong"); if t.bad > 0 { exit(1) }
}
