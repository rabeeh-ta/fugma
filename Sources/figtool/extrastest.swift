import Foundation
import FigCodec

/// figtool file notes : where notes, layout grids and guides are, and how long finding them takes. Numbers and kinds only, no words of the design.
func showExtras(_ g: Engine) {
  let s = g.scene; var t = Date(); func ms() -> String { defer { t = Date() }; return String(format: "%.1f ms", Date().timeIntervalSince(t) * 1000) }
  let x = ExtraIndex(s); print("one pass over the file:", ms(), "| records with notes \(x.notes.count), grids \(x.grids.count), guides \(x.guides.count)")
  let away = (x.notes + x.grids).filter { s.climb($0) == nil }.count; print("not on any page:", away, "| on a page but hidden, or in something hidden:", (x.notes + x.grids).filter { k in s.climb(k).map { $0.chain.contains { (try? s.fields($0, ["visible"]))?["visible"] as? Bool == false } } ?? false }.count)
  let all = s.allNotes(x) {}; print("all notes:", all.count, "on", Set(all.map(\.page)).count, "pages in", ms())
  for (n, i) in s.pages.enumerated() { let e = s.extras(page: i, x, notes: true, grids: true, guides: true) {}; let took = ms(); if e.marks.isEmpty, e.grids.isEmpty, e.lines.isEmpty { continue }
    print("page \(n): \(e.marks.count) noted, \(e.grids.count) with grids, \(e.lines.count) guides in \(took)"); for m in e.marks { print("  note #\(m.layer) at \(Int(m.box.minX)),\(Int(m.box.minY)):", m.notes.map { "\($0.text.count) letters, \($0.text.split(separator: "\n").count) lines, marked up \($0.text.contains("<")), \($0.pins.count) values, \($0.category == nil ? "no category" : "category")" }.joined(separator: "; ")) }
    for m in e.grids.prefix(12) { print("  grid #\(m.layer) at \(Int(m.toPage.tx)),\(Int(m.toPage.ty)):", m.grids.map { "\($0.shape) \($0.count) \($0.fit) offset \($0.offset) size \($0.size) gutter \($0.gutter)" }.joined(separator: "; ")) } }
}

/// figtool file extrastest folder [n] : notes, grids and guides read, added, changed, undone, exported and read again. In a design made for it, and in `file`.
/// Without a file, `figtool folder extrastest` uses only the made one.
func extrasTest(_ source: URL?, _ dir: URL) throws {
  var ok = 0, bad = 0; func check(_ w: String, _ b: Bool) { if b { ok += 1 } else { bad += 1; print("FAIL", w) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true)
  func refused(_ f: () throws -> Void) -> Bool { do { try f(); return false } catch { return error is Refusal } }

  // How grids are laid out, worked out by hand.
  var c = LayoutGrid(.columns); c.count = 12; c.offset = 120; c.gutter = 24
  let twelve = c.strips(1440); check("twelve columns between margins", twelve.count == 12 && twelve[0].at == 120 && abs(twelve[0].size - 78) < 1e-9 && abs(twelve[11].at + twelve[11].size - 1320) < 1e-9)
  c.fit = .center; c.size = 65; c.gutter = 30; let mid = c.strips(1440); check("centred columns", mid.count == 12 && mid[0].at == 165 && mid[1].at == 260 && mid[11].at + mid[11].size == 1275)
  c.fit = .start; c.offset = 10; check("columns from the left", c.strips(1440)[2].at == 200); c.fit = .end; check("columns from the right", c.strips(1440)[0].at == 1365 && c.strips(1440)[1].at == 1270)
  c.fit = .start; c.count = 0; check("as many as fit", c.isAuto && c.strips(1440).count == 15); c.fit = .stretch; c.count = 2; c.offset = 900; check("no room for any", c.strips(1440).isEmpty)

  let u = dir.appendingPathComponent("extras.fig"); try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); var a: Node!, b: Node!, box: Node!, text: Node!
  _ = try s.recorded { a = try s.create("FRAME", name: "Phone", in: p, frame: CGRect(x: 100, y: 50, width: 400, height: 800)); b = try s.create("FRAME", name: "Laptop", in: p, frame: CGRect(x: 700, y: 50, width: 1440, height: 900)); box = try s.create("ROUNDED_RECTANGLE", name: "Card", in: a, frame: CGRect(x: 20, y: 30, width: 200, height: 100)) }
  var m = TextModel(); m.base.size = 20; m.autoSize = 1; m.replace(0..<0, with: "Hello", style: 0); _ = try s.recorded { text = try s.createText(m, in: a, at: CGPoint(x: 20, y: 200)) }
  let start = dir.appendingPathComponent("start.fig"); try s.export(from: g.archive, to: start); let before = s.doc.edits
  func same(_ x: [Int: Data], _ y: [Int: Data], but: Set<Int> = []) -> Bool { Set(x.keys).union(y.keys).subtracting(but).allSatisfy { x[$0] == y[$0] } }
  let none = ExtraIndex(s); check("nothing in a new design", none.notes.isEmpty && none.grids.isEmpty && none.guides.isEmpty); func page() -> PageExtras { s.extras(page: s.pages[0], none, notes: true, grids: true, guides: true) {} }

  // Notes
  let words = "First line & more\n\n<b>Not bold</b>  \"quoted\"", n1 = try s.change(notes: box, .add(LayerNote(text: words, pins: ["WIDTH", "CORNER_RADIUS", "FONT_SIZE"])))
  check("a note is added", s.notes(box.index) == [LayerNote(text: words, pins: ["WIDTH", "CORNER_RADIUS", "FONT_SIZE"])]); check("only that layer changed", same(before, s.doc.edits, but: [box.index]))
  check("its values", s.pinned(box, ["WIDTH", "CORNER_RADIUS", "FONT_SIZE"]) == ["200", "0", nil]); _ = try s.change([(box, [.resize(CGSize(width: 333, height: 100))])]); check("values follow the layer", s.pinned(box, ["WIDTH"]) == ["333"])
  check("where it is", page().marks.map(\.box) == [CGRect(x: 120, y: 80, width: 333, height: 100)]); check("in the list", s.allNotes(none) {}.map(\.title) == ["Card"])
  check("no empty notes", refused { _ = try s.change(notes: box, .add(LayerNote(text: " \n"))) }); check("no notes on pages", refused { _ = try s.change(notes: p, .add(LayerNote(text: "x"))) })
  var kinds: GUID!; let cat = try s.recorded { kinds = try s.adopt(category: "INTERACTION"); _ = try s.change(notes: text, .add(LayerNote(text: "Press", category: kinds, pins: Scene.pins.map(\.kind)))) }
  check("four categories", s.noteCategories().map(\.name) == ["Development", "Interaction", "Accessibility", "Content"] && s.noteCategories()[1].id == kinds); check("every kind of value", s.notes(text.index).first?.pins.count == 33)
  let v = s.pinned(text, ["FONT_SIZE", "TEXT_STYLE", "STACK_SPACING", "OPACITY"]); check("values of a text", v[0] == "20" && v[1] != nil && v[2] == nil && v[3] == "100%")
  let undone = s.revert(cat, g.archive); check("category and note are one step", s.notes(text.index).isEmpty && s.noteCategories()[0].id == nil && s.doc.edits[0] == before[0]); _ = s.revert(undone, g.archive); check("and back", s.notes(text.index).first?.category == kinds)
  let two = try s.change(notes: box, .add(LayerNote(text: "Second"))), kept = s.doc.edits[box.index]; var e1 = s.notes(box.index)[0]; e1.text = "First line & more\nNew"; let edit = try s.change(notes: box, .set(0, e1))
  check("changed", s.notes(box.index).map(\.text) == ["First line & more\nNew", "Second"]); let r1 = s.revert(edit, g.archive); check("undone to the byte", s.doc.edits[box.index] == kept); _ = s.revert(r1, g.archive)
  check("the same words change nothing", try s.change(notes: box, .set(0, e1)).isEmpty); _ = try s.change(notes: box, .remove(1)); check("removed", s.notes(box.index).count == 1); _ = (two, n1)

  // Grids
  var cols = LayoutGrid(.columns); cols.count = 4; cols.offset = 16; cols.gutter = 16; cols.color = [0, 0.25, 1, 0.5]; var sq = LayoutGrid(.squares); sq.size = 8; var rows = LayoutGrid(.rows); rows.count = 3; rows.fit = .end; rows.offset = 5; rows.size = 40
  let bare = s.doc.edits[a.index]; for x in [cols, sq, rows] { _ = try s.change(grids: a, .add(x)) }; check("three grids", s.grids(a).list == [cols, sq, rows]); let three = s.doc.edits[a.index]
  var hid = sq; hid.shown = false; let g2 = try s.change(grids: a, .set(1, hid)); check("hidden", s.grids(a).list == [cols, hid, rows] && page().grids.first?.grids == [cols, rows]); _ = s.revert(g2, g.archive); check("grid undone to the byte", s.doc.edits[a.index] == three)
  check("where the grid is", page().grids.map { [$0.toPage.tx, $0.toPage.ty, $0.size.width] } == [[100, 50, 400]])
  _ = try s.change(grids: b, .follow(s.guid(of: a.index))); check("a shared grid", s.grids(b).list == [cols, sq, rows] && s.grids(b).style == a.index); var wide = cols; wide.count = 12; _ = try s.change(grids: a, .set(0, wide)); check("follows the shared one", s.grids(b).list[0].count == 12)
  _ = try s.change(grids: b, .remove(2)); check("changing it makes it its own", s.grids(b).style == nil && s.grids(b).list == [wide, sq] && s.grids(a).list.count == 3)
  check("not on shapes", refused { _ = try s.change(grids: box, .add(cols)) }); let gone = try s.change(grids: a, .remove(0)); _ = try s.change(grids: a, .remove(0)); _ = try s.change(grids: a, .remove(0)); check("all removed", s.grids(a).list.isEmpty && s.doc.edits[a.index] == bare); _ = gone
  _ = try s.change(grids: a, .add(cols))

  // Guides
  let pg = s.pages[0], y1 = try s.change(guides: pg, .add(Guide(upright: true, at: 120))); _ = try s.change(guides: pg, .add(Guide(upright: false, at: -40.5))); _ = try s.change(guides: a.index, .add(Guide(upright: true, at: 24)))
  check("guides", s.guides(pg) == [Guide(upright: true, at: 120), Guide(upright: false, at: -40.5)] && s.guides(a.index) == [Guide(upright: true, at: 24)]); check("a guide of a frame", page().lines.contains { $0.frame == CGRect(x: 100, y: 50, width: 400, height: 800) && $0.owner == a.index })
  let was = s.doc.edits[pg], mv = try s.change(guides: pg, .move(0, 200)); check("moved", s.guides(pg)[0].at == 200); let fw = s.revert(mv, g.archive); check("guide undone to the byte", s.doc.edits[pg] == was); _ = s.revert(fw, g.archive); check("moved again", s.guides(pg)[0].at == 200)
  _ = try s.change(guides: pg, .remove(1)); check("guide removed", s.guides(pg).count == 1); check("one that isn't there", refused { _ = try s.change(guides: pg, .move(7, 1)) }); _ = y1

  // Written and read again
  let out = dir.appendingPathComponent("out.fig"); try s.export(from: g.archive, to: out); let h = try Engine(out), z = h.scene, x = ExtraIndex(z), q = z.extras(page: z.pages[0], x, notes: true, grids: true, guides: true) {}, mine = page()
  check("found by the pass", x.notes.count == 2 && x.grids.count == 2 && x.guides.count == 2); check("same after reopening", q.marks.map(\.notes) == mine.marks.map(\.notes) && q.grids.map(\.grids) == mine.grids.map(\.grids) && q.lines.map(\.guide) == mine.lines.map(\.guide) && !q.lines.isEmpty && q.marks.map(\.box) == mine.marks.map(\.box)); check("categories after reopening", z.noteCategories() == s.noteCategories())
  h.stop(); g.stop()

  // A real design: every note and grid it has is changed and put back, and nothing else differs in the export.
  if let source {
    let e = try Engine(source), s = e.scene, x = ExtraIndex(s), all = s.allNotes(x) {}; var slow: [Int] = []
    // The pass has to agree with reading every record.
    for i in 0..<s.total() where ["FRAME", "SYMBOL", "INSTANCE", "CANVAS"].contains(s.kind(i)) { try autoreleasepool { let f = try s.fields(i, ["annotations", "layoutGrids", "guides", "styleIdForGrid"]); if f.contains(where: { $0.key == "styleIdForGrid" || ($0.value as? [Any])?.isEmpty == false }) { slow.append(i) } } }
    check("the pass finds all \(slow.count) records", Set(slow) == Set(x.notes).union(x.grids).union(x.guides).filter { ["FRAME", "SYMBOL", "INSTANCE", "CANVAS"].contains(s.kind($0)) })
    let layers = try Set(all.map(\.layer) + x.grids).sorted().map { try s.layer($0) }; var steps: [Step] = []
    for n in layers {
      if let v = s.notes(n.index).first { check("same words, no change", try s.change(notes: n, .set(0, v)).isEmpty); var w = v; w.text += "\nmore"; steps.append(try s.change(notes: n, .set(0, w))); check("longer", s.notes(n.index)[0] == w) }
      if s.gridRefusal(n) == nil, let v = s.grids(n).list.first { check("same grid, no change", try s.change(grids: n, .set(0, v)).isEmpty); var w = v; w.gutter += 1; steps.append(try s.change(grids: n, .set(0, w))); check("wider", s.grids(n).list[0] == w); w.gutter -= 1 } }
    let out = dir.appendingPathComponent("real.fig"), touched = Set(s.doc.edits.keys); defer { try? fm.removeItem(at: out) }; check("only those layers", touched.isSubset(of: layers.map(\.index)) && !touched.isEmpty)
    try s.export(from: e.archive, to: out); let f = try Engine(out); var differ = 0; let count = min(f.scene.total(), s.total())
    for i in 0..<count { let a = e.scene.doc.message[e.scene.doc.nodes[i]], b = f.scene.doc.message[f.scene.doc.nodes[i]]; if a != b { differ += 1; if !touched.contains(i) { check("layer \(i) left alone", false) } } }
    check("\(differ) layers differ, all others are the same to the byte", differ == touched.count && f.scene.total() == s.total()); check("notes reopened", f.scene.allNotes(ExtraIndex(f.scene)) {}.map(\.notes) == s.allNotes(x) {}.map(\.notes)); f.stop()
    for t in steps.reversed() { _ = s.revert(t, e.archive) }; check("all undone", !s.doc.hasChanges); e.stop()
  }
  for f in [u, start, out] { try? fm.removeItem(at: f) }; print(ok, "passed,", bad, "failed"); if bad > 0 { exit(1) }
}
