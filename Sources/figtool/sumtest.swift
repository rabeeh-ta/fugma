import Foundation
import zlib
import FigCodec

// figtool folder sumtest [file]   every part of a saved design carries a checksum, and other programs refuse a file where one is wrong. A design is made here, saved three times, closed, opened
// and saved again, with changes in between; every part is summed anew each time. The same for `file`, made elsewhere. Then a file whose note has a wrong sum: it opens, and the next saving puts it right.
// Everything is written in the folder and removed again.

private struct Parts { var wrong: [String] = [], names: [String] = [], noteAt: [Int] = [] }
/// Reads the file by itself, without the code that wrote it: both places a sum is kept, against the bytes that are there.
private func parts(_ u: URL) throws -> Parts {
  let d = try Data(contentsOf: u, options: .mappedIfSafe); var out = Parts()
  func n(_ o: Int, _ c: Int) -> Int { (0..<c).reduce(0) { $0 | Int(d[o + $1]) << (8 * $1) } }
  var end = d.count - 22; while end >= 0, n(end, 4) != 0x06054b50 { end -= 1 }; guard end >= 0 else { throw FigError.badHeader }; var p = n(end + 16, 4)
  for _ in 0..<n(end + 10, 2) {
    guard n(p, 4) == 0x02014b50 else { throw FigError.badHeader }; let size = n(p + 20, 4), whole = n(p + 24, 4), l = n(p + 28, 2), at = n(p + 42, 4), name = String(decoding: d[(p + 46)..<(p + 46 + l)], as: UTF8.self), body = at + 30 + n(at + 26, 2) + n(at + 28, 2); out.names.append(name)
    var raw = d[body..<(body + size)]; if n(p + 10, 2) != 0 { raw = Data(try (raw as NSData).decompressed(using: .zlib)) }
    let sum = raw.withUnsafeBytes { Int(crc32_z(0, $0.bindMemory(to: UInt8.self).baseAddress, $0.count)) }
    // Written elsewhere, the first place may leave the sum to the second.
    let later = n(at + 6, 2) & 8 != 0; if n(p + 16, 4) != sum || !later && n(at + 14, 4) != sum || raw.count != whole { out.wrong.append(name) }
    if name == "meta.json" { out.noteAt = [at + 14, p + 16] }
    p += 46 + l + n(p + 30, 2) + n(p + 32, 2) }
  return out }
private func unzips(_ u: URL) -> Bool { let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip"); p.arguments = ["-tqq", u.path]; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; do { try p.run() } catch { return false }; p.waitUntilExit(); return p.terminationStatus == 0 }

func sumTest(_ folder: URL, _ other: URL?) throws {
  setvbuf(stdout, nil, _IOLBF, 0); let t = Arranging.Tally(), fm = FileManager.default, dir = folder.appendingPathComponent("sumtest-\(getpid())"); try fm.createDirectory(at: dir, withIntermediateDirectories: true); defer { try? fm.removeItem(at: dir) }
  func look(_ what: String, _ u: URL) throws { let p = try parts(u); t.check("\(what): \(p.wrong) of \(p.names.count) parts are wrong", p.wrong.isEmpty && p.names.contains("canvas.fig") && p.names.contains("meta.json")); t.check("\(what): another program takes it", unzips(u)) }
  /// As the window saves: with the small picture, for designs that were started here.
  func save(_ e: Engine, _ to: URL) throws { let own = e.archive.own, cover = own ? e.shared { pause in (try? e.scene.page(0)).flatMap { e.painter.cover($0, pause: pause) } } : nil; try e.scene.export(from: e.archive, to: to, changes: settled(e), cover: cover) }
  func settled(_ e: Engine) -> FigDocument.Changes { while true { let w: StyleWork = e.shared { _ in e.scene.styleWork(0.02) }; switch w { case .idle: return e.sync { e.scene.doc.changes }; case .search(let f): f(); case .more: break } } }
  func edit(_ e: Engine, _ k: Int) throws { try e.sync { let p = try e.scene.page(0), made = try e.scene.recorded { _ = try e.scene.create(k % 2 == 0 ? "FRAME" : "ELLIPSE", name: "Part \(k)", in: p, frame: CGRect(x: 200 * k, y: 0, width: 150, height: 100)) }; e.scene.loosen(made) } }
  func shapes(_ e: Engine) throws -> [String] { try e.sync { try e.scene.page(0).children.compactMap(\.p.name).filter { $0.hasPrefix("Part ") }.sorted() } }
  /// Three times, closed, opened, and once more. `into`: a file made here is saved in its own place, others get a new one, which is then saved from.
  func round(_ what: String, _ from: URL, into: URL) throws {
    var e = try Engine(from); for k in 1...3 { try edit(e, k); try save(e, into); try look("\(what), saved \(k)", into) }; e.stop()
    e = try Engine(into); t.check("\(what): opened again, everything is there", try shapes(e) == ["Part 1", "Part 2", "Part 3"]); try edit(e, 4); try save(e, into); e.stop(); try look("\(what), opened and saved again", into)
    e = try Engine(into); t.check("\(what): and the last change too", try shapes(e).count == 4); e.stop() }

  let mine = dir.appendingPathComponent("New design.fig"); try Blank.write(to: mine); try look("made here, never saved", mine); try round("made here", mine, into: mine)
  // The note has the name of the file, so another name makes it longer or shorter.
  let long = dir.appendingPathComponent("A much longer name, with ünusual letters.fig"); do { let e = try Engine(mine); try save(e, long); e.stop() }; try look("under another name", long)
  if let other { let was = try parts(other); print("the other file: \(was.names.count) parts, wrong as it came: \(was.wrong.filter { $0 != "meta.json" }.count)"); try round("made elsewhere", other, into: dir.appendingPathComponent("elsewhere.fig")) }

  // A wrong sum for the note, as earlier versions wrote it.
  let bad = dir.appendingPathComponent("wrong sum.fig"); try fm.copyItem(at: long, to: bad); let at = try parts(bad).noteAt, h = try FileHandle(forUpdating: bad); for o in at { try h.seek(toOffset: UInt64(o)); try h.write(contentsOf: Data([1, 2, 3, 4])) }; try h.close()
  t.check("the sum of the note is wrong now", try parts(bad).wrong == ["meta.json"] && !unzips(bad))
  do { let e = try Engine(bad); t.check("it opens, with everything there", try shapes(e).count == 4); t.check("it is still known as made here", e.archive.own); try save(e, bad); e.stop(); try look("saved, it is right", bad); let q = try Engine(bad); t.check("and opens again", try shapes(q).count == 4); q.stop() }
  print("\(t.ok) right, \(t.bad) wrong"); if t.bad > 0 { exit(1) }
}
