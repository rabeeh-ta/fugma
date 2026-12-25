import Foundation
import CoreGraphics
import FigCodec

/// What notes are filed under: deleting, naming and coloring categories, and taking them along to another file.
func categoryTest(_ t: DevCheck) throws {
  let (g, s, p) = try t.open("categories"); defer { g.stop() }; let a = try t.make(s, "FRAME", "One", 0, 0, in: p), b = try t.make(s, "FRAME", "Two", 200, 0, in: p); func names() -> [String] { s.noteCategories().map(\.name) }
  let usual = ["Development", "Interaction", "Accessibility", "Content"], doc = s.doc.edits[0]; t.check("a new file offers the usual four", names() == usual && s.noteCategories().allSatisfy { $0.id == nil }); t.check("none of your own yet", !s.canAddCategories)
  t.refused("adding one") { _ = try s.change(categories: .add("Mine", tint: 2)) }; t.refused("another name for a usual one") { _ = try s.change(categories: .name(s.noteCategories()[0], "Mine")) }; t.refused("another color for it") { _ = try s.change(categories: .tint(s.noteCategories()[0], 2)) }; t.check("nothing was written", s.doc.edits[0] == doc)

  // Deleting in a file that has no list yet writes down the others
  let cut = try s.change(categories: .remove(s.noteCategories()[1])); t.check("one is gone", names() == ["Development", "Accessibility", "Content"] && s.noteCategories().allSatisfy { $0.id != nil }, "\(names())"); let back = s.revert(cut, g.archive); t.check("undo", names() == usual && s.doc.edits[0] == doc); _ = s.revert(back, g.archive); t.check("redo", names().count == 3)
  let k = s.noteCategories()[0]; _ = try s.change(notes: a, .add(LayerNote(text: "Look here", category: k.id))); let was = s.doc.edits[a.index], all = try s.recorded { for c in s.noteCategories() { _ = try s.change(categories: .remove(c)) } }
  t.check("all deleted stays that way", names() == []); t.check("the note is left alone", s.doc.edits[a.index] == was && s.notes(a.index).first?.category == k.id); t.refused("using a deleted one") { _ = try s.recorded { _ = try s.adopt(category: "CONTENT") } }; t.refused("deleting it twice") { _ = try s.change(categories: .remove(k)) }
  let e = try t.again(g, "categories"); t.check("also when opened again", e.scene.noteCategories() == []); e.stop(); _ = s.revert(all, g.archive); t.check("undone together", names().count == 3 && s.notes(a.index).first?.category == s.noteCategories()[0].id)

  // A file that holds one somebody made shows how they are written
  let (_, own) = try s.plantCategory("Copy review", tint: 3); func mine() -> NoteCategory { s.noteCategories().first { $0.id == own }! }; t.check("read", mine().name == "Copy review" && mine().tint == 3 && mine().preset == nil && s.canAddCategories); let before = s.categoryBytes
  let made = try s.change(categories: .add("  Two\nlines ", tint: 7)); t.check("added", names().last == "Two lines" && s.noteCategories().last?.tint == 7 && Set(s.noteCategories().map(\.id)).count == 5); t.check("the others keep their bytes", Array(s.categoryBytes.dropLast()) == before)
  let named = try s.change(categories: .name(mine(), "Words")); t.check("another name", mine().name == "Words" && mine().tint == 3); let tinted = try s.change(categories: .tint(mine(), 6)); t.check("another color", mine().tint == 6 && mine().name == "Words"); t.check("the same again is no change", try s.change(categories: .tint(mine(), 6)).isEmpty)
  t.refused("no name") { _ = try s.change(categories: .name(mine(), " \n ")) }; t.refused("a color that isn't there") { _ = try s.change(categories: .tint(mine(), 8)) }
  for x in [tinted, named, made] { _ = s.revert(x, g.archive) }; t.check("each is one undo", s.categoryBytes == before)

  // To another file: the same name and color is the same category, anything else comes along
  _ = try s.change(notes: b, .add(LayerNote(text: "Check the words", category: own))); _ = try s.change(notes: b, .add(LayerNote(text: "Build it", category: k.id))); _ = try s.change(notes: b, .add(LayerNote(text: "No category")))
  let (h, o, q) = try t.open("categories 2"); defer { h.stop() }; let first = o.doc.edits[0]; func paste() throws -> (Step, Node) { let c = try s.parcel(s.copied([b]), g.archive), (st, l) = try o.paste(c, into: q, above: nil, h.archive) { $0 }; return (st, l[0]) }
  func filed(_ n: Node) -> [String] { o.notes(n.index).map { x in o.noteCategories().first { $0.id == x.category && x.category != nil }?.name ?? (x.category == nil ? "none" : "lost") } }
  let (st, n) = try paste(); t.check("every note keeps its category", filed(n) == ["Copy review", "Development", "none"], "\(filed(n))"); t.check("the usual ones and the new one", o.noteCategories().map(\.name) == usual + ["Copy review"] && o.noteCategories().last?.tint == 3)
  let (_, n2) = try paste(); t.check("a second time nothing is added", o.noteCategories().count == 5 && filed(n2) == filed(n)); let f = try t.again(h, "categories 2"); t.check("opened again", f.scene.noteCategories().map(\.name) == usual + ["Copy review"]); f.stop()
  let color = try o.change(categories: .tint(o.noteCategories().last!, 0)); let (st3, n3) = try paste(); t.check("another color is another category", o.noteCategories().count == 6 && filed(n3)[0] == "Copy review" && o.noteCategories().last?.tint == 3); _ = o.revert(st3, h.archive); t.check("undo takes the category along", o.noteCategories().count == 5 && o.noteCategories().last?.tint == 0); _ = o.revert(color, h.archive); t.check("and the color back", o.noteCategories().last?.tint == 3)
  let (h2, o2, q2) = try t.open("categories 3"); defer { h2.stop() }; let pure = o2.doc.edits[0], (one, _) = try o2.paste(s.parcel(s.copied([b]), g.archive), into: q2, above: nil, h2.archive) { $0 }; _ = o2.revert(one, h2.archive); t.check("undo leaves the file as it was", o2.doc.edits[0] == pure && o2.noteCategories().allSatisfy { $0.id == nil })
  // Without categories nothing is written
  let (h4, o4, q4) = try t.open("categories 4"); defer { h4.stop() }; _ = try s.change(notes: a, .remove(0)); _ = try o4.paste(s.parcel(s.copied([a]), g.archive), into: q4, above: nil, h4.archive) { $0 }; t.check("no notes, no list", o4.noteCategories().allSatisfy { $0.id == nil }); _ = (st, first)
}
