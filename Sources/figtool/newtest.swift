import Foundation
import FigCodec

/// figtool folder newtest : a design made from nothing, drawn on, saved over itself, and brought back after a crash
func newTest(_ dir: URL) throws {
  var ok = 0, bad = 0; func check(_ w: String, _ b: Bool) { if b { ok += 1 } else { bad += 1; print("FAIL", w) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true)
  SavedWork.folder = dir.appendingPathComponent("work-\(UUID().uuidString)"); defer { try? fm.removeItem(at: SavedWork.folder) }
  let u = dir.appendingPathComponent("A \"new\" design.fig"), v = dir.appendingPathComponent("Other.fig"); var t = Date()
  try Blank.write(to: u); let made = Date().timeIntervalSince(t) * 1000; t = Date(); let g = try Engine(u); print(String(format: "made in %.1f ms, opened in %.1f ms, %d bytes", made, Date().timeIntervalSince(t) * 1000, try Data(contentsOf: u).count))
  try Blank.write(to: v); let other = try Archive(v)
  check("one page", g.scene.pages.map(g.scene.title) == ["Page 1"]); check("ours", g.archive.own && other.own); check("two new designs differ", g.archive.version != other.version)
  let p = try g.scene.page(0); check("empty", p.children.isEmpty && !g.scene.doc.hasChanges)
  func names(_ e: Engine) throws -> [String] { try e.scene.pages.enumerated().flatMap { n, i in try [e.scene.title(i)] + e.scene.page(n).children.flatMap { k in [k.p.name ?? "?"] + e.sync { k.children }.map { $0.p.name ?? "?" } } } }
  var frame: Node!, box: Node!
  let s1 = try g.scene.recorded { frame = try g.scene.create("FRAME", name: "Phone", in: p, frame: CGRect(x: 0, y: 0, width: 402, height: 874)) }
  _ = try g.scene.recorded { box = try g.scene.create("ROUNDED_RECTANGLE", name: "Card", in: frame, frame: CGRect(x: 20, y: 20, width: 200, height: 100)) }
  _ = try g.scene.recorded { _ = try g.scene.createLine(in: frame, from: CGPoint(x: 10, y: 200), to: CGPoint(x: 300, y: 200), end: .arrow) }
  _ = try g.scene.addPage("Second", at: 1)
  let first = try names(g); check("drawn", first == ["Page 1", "Phone", "Card", "Arrow", "Second"]); check("page order", g.scene.pages.count == 2)
  check("painted", g.sync { g.painter.render(p, CGRect(x: 0, y: 0, width: 402, height: 874), scale: 1) } != nil)
  // Unsaved work on a design that was never saved.
  func leave(_ e: Engine, _ saved: String?) throws { let w = SavedWork(u, e.archive, saved: saved); _ = try w.save(e.scene.doc.changes, images: e.archive.added); try w.keep() }
  func clear() { for f in SavedWork.find(u, (try? Archive(u)) ?? g.archive) { SavedWork.delete(f.file) } }
  try leave(g, nil); check("other new design is left alone", SavedWork.find(v, other).isEmpty)
  do { let e = try Engine(u), l = SavedWork.find(u, e.archive); check("first work fits", l.count == 1 && l[0].fits && !l[0].follows); if let f = l.first { try e.scene.restore(f, e.archive); check("first work is back", try names(e) == first) }; e.stop() }; clear()
  // Saved over itself while it stays open, then changed again.
  let before = g.archive.version; try g.scene.export(from: g.archive, to: u, changes: g.scene.doc.changes); let version = try Archive(u).version; check("a newer version", version != before)
  do { let e = try Engine(u); check("saved", try names(e) == first && e.archive.own); check("carries what Figma asks for", try e.archive.read("thumbnail.png")?.starts(with: [0x89, 0x50, 0x4e, 0x47]) == true && ["thumbnail_size", "render_coordinates", "exported_at"].allSatisfy { k in ((try? e.archive.read("meta.json")) ?? nil).map { String(decoding: $0, as: UTF8.self).contains(k) } == true }); check("named after the file", String(decoding: try e.archive.read("meta.json") ?? Data(), as: UTF8.self).contains("A \\\"new\\\" design")); e.stop() }
  check("still editable", { _ = try? g.scene.recorded { box = try g.scene.create("ELLIPSE", name: "Late", in: frame, frame: CGRect(x: 40, y: 300, width: 60, height: 60)) }; return (try? names(g))?.contains("Late") == true }())
  try leave(g, version); let after = try names(g)
  do { let z = try Archive(u), l = SavedWork.find(u, z); check("later work follows the saved version", l.count == 1 && !l[0].fits && l[0].follows && l[0].original != nil)
    if let f = l.first, let o = f.original { let e = try Engine(o); try e.scene.restore(f, e.archive); check("later work is back", try names(e) == after)
      try e.scene.export(from: e.archive, to: u, changes: e.scene.doc.changes); let q = try Engine(u); check("saved after that", try names(q) == after); q.stop(); e.stop() } }
  // Everything undone after a save: the file still has what was undone, so that is work too.
  do { let q = u.deletingLastPathComponent().appendingPathComponent("Third.fig"); try Blank.write(to: q); let e = try Engine(q), pg = try e.scene.page(0); let s = try e.scene.recorded { _ = try e.scene.create("FRAME", name: "Gone", in: pg, frame: CGRect(x: 0, y: 0, width: 9, height: 9)) }
    try e.scene.export(from: e.archive, to: q); let version = try Archive(q).version; _ = e.scene.revert(s, e.archive); check("undone", !e.scene.doc.hasChanges)
    let w = SavedWork(q, e.archive, saved: version); check("kept though nothing differs from the start", try w.save(e.scene.doc.changes, images: [:]) > 0); try w.keep(); check("listed as waiting", SavedWork.waiting(for: q))
    let f = SavedWork.find(q, try Archive(q)).first; check("found", f?.follows == true)
    if let f, let o = f.original { let b = try Engine(o); try b.scene.restore(f, b.archive); check("the undo is back", try b.scene.page(0).children.isEmpty); b.stop() }
    // The folder was renamed: the design is known by its contents.
    let r = q.deletingLastPathComponent().appendingPathComponent("Renamed.fig"); try fm.moveItem(at: q, to: r); check("found under a new name", SavedWork.find(r, try Archive(r)).first?.follows == true); if let f { SavedWork.delete(f.file) }; check("no longer waiting", !SavedWork.waiting(for: q)); try? fm.removeItem(at: r); e.stop() }
  // Someone else replaced the file: that is not ours to build on.
  try Blank.write(to: u); check("a foreign version is noticed", SavedWork.find(u, try Archive(u)).allSatisfy { !$0.follows && !$0.fits }); clear()
  let s2 = try g.scene.recorded { _ = try g.scene.remove(frame) }; check("removed", try !names(g).contains("Phone")); _ = g.scene.revert(s2, g.archive); check("removal undone", try names(g) == after); _ = s1
  // A folder is never replaced by a file, however it was asked for.
  do { let f = dir.appendingPathComponent("Folder.fig"), inside = f.appendingPathComponent("kept.txt"); try? fm.removeItem(at: f); try fm.createDirectory(at: f, withIntermediateDirectories: true); try Data("kept".utf8).write(to: inside); defer { try? fm.removeItem(at: f) }
    var refused = false; do { try g.scene.export(from: g.archive, to: f) } catch is Refusal { refused = true }; check("a folder stays", refused && (try? Data(contentsOf: inside)) == Data("kept".utf8)) }
  g.stop(); try? fm.removeItem(at: u); try? fm.removeItem(at: v); print(ok, "passed,", bad, "failed"); if bad > 0 { exit(1) }
}
/// figtool out.fig newsample : a small design made from nothing, to try in other programs
func newSample(_ u: URL) throws {
  try Blank.write(to: u, page: "Screens"); let g = try Engine(u), s = g.scene, p = try s.page(0); func r(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
  func words(_ t: String, _ size: CGFloat, _ n: Node, _ x: CGFloat, _ y: CGFloat) throws { var m = TextModel(); m.base.size = size; m.autoSize = 1; m.replace(0..<0, with: t, style: 0); _ = try s.createText(m, in: n, at: CGPoint(x: x, y: y)) }
  let phone = try s.create("FRAME", name: "Phone", in: p, frame: r(0, 0, 402, 874)); try words("Made in Fugma", 28, phone, 24, 72); try words("A frame, text, shapes and an arrow", 15, phone, 24, 116)
  let card = try s.create("ROUNDED_RECTANGLE", name: "Card", in: phone, frame: r(24, 170, 354, 180)), dot = try s.create("ELLIPSE", name: "Dot", in: phone, frame: r(24, 380, 80, 80))
  _ = try s.change([(card, [.radius(16)])]); _ = try s.createLine(in: phone, from: CGPoint(x: 130, y: 420), to: CGPoint(x: 370, y: 420), end: .arrow); _ = dot
  let wide = try s.create("FRAME", name: "Laptop", in: p, frame: r(482, 0, 1440, 900)); try words("A second screen", 40, wide, 80, 80)
  _ = try s.addPage("Second page", at: 1); let q = try s.page(1); try words("Text on the second page", 24, q, 0, 0)
  try s.export(from: g.archive, to: u); g.stop(); let e = try Engine(u); print("pages", e.scene.pages.map(e.scene.title), "layers", try e.scene.page(0).children.map { $0.p.name ?? "" }); e.stop()
}
