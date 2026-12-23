import Foundation
import CoreGraphics
import FigCodec

/// figtool file copykeeptest page out-folder : changes inside component copies outlive a change of page, and are saved as they are made
func copyKeepTest(_ path: String, _ zip: Archive, _ scene: Scene, _ n: Int, _ out: String) throws {
  let t = Arranging.Tally(), dir = URL(fileURLWithPath: out), design = URL(fileURLWithPath: path).resolvingSymlinksInPath()
  SavedWork.folder = dir.appendingPathComponent("work"); try? FileManager.default.removeItem(at: SavedWork.folder); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  var page = try scene.page(n); scene.shown = page
  func look(_ k: Node) -> [String] { let p = k.p; return ["\(p.name ?? "") \(p.fills.map { "\($0.map { ($0.type, $0.color, $0.opacity) })" } ?? "") \(p.effects?.count ?? 0) \(p.opacity ?? 1) \(p.visible ?? true) \(p.radii ?? []) \(p.text ?? "") \(p.glyphs?.count ?? 0) \(p.size.map { "\($0)" } ?? "") \(p.transform.map { "\($0)" } ?? "")"] + k.children.flatMap(look) }
  var words: Node?, box: Node?, whole: Node?, seen = 0
  func walk(_ k: Node) { seen += 1; guard seen < 60_000, words == nil || box == nil || whole == nil, k.p.visible != false else { return }
    if k.p.type == "INSTANCE", !k.insideInstance, (k.p.factor ?? 1) == 1 { if words != nil, box != nil, whole == nil, words!.outer !== k, box!.outer !== k, k.parent?.p.stack ?? 0 == 0 { whole = k } }
    if k.insideInstance, (k.outer?.p.factor ?? 1) == 1, scene.closed(k, text: false) == nil {
      if words == nil, k.p.type == "TEXT", k.p.text?.isEmpty == false, scene.closed(k) == nil, let m = try? scene.textModel(k), m.missingFonts.isEmpty { words = k }
      if box == nil, Painter.boxes.contains(k.p.type ?? ""), !(k.p.fills ?? []).isEmpty { box = k } }
    k.children.forEach(walk) }
  page.children.forEach(walk)
  guard let words, let box, let whole else { print("no copies to try on this page"); return }
  // The component of one of them, as it lies in the file, changes too when it is on this page.
  let clean = scene.doc.edits, first = page.children.map(look), tops = page.children.map(\.index); var steps: [Step] = []
  var work: SavedWork? = SavedWork(design, zip); func save(_ what: String) throws { print("  \(what): \(try work!.save(scene.doc.changes, images: zip.added)) bytes") }
  // Several changes as one step, the way an agent makes them.
  let one = try scene.recorded(zip) { try scene.edit(words, .opacity(0.5)); _ = try scene.changeText(words) { s in var m = try s.textModel(words); m.replace(0..<m.chars.count, with: "Kept", style: m.ids.first ?? 0); try s.write(words, m) }; try scene.edit(box, .fill([0, 0.4, 0.8])) }
  steps.append(one); t.check("several changes are one step", one.count == Set([words.outer!.index, box.outer!.index]).count); try save("text, opacity and fill inside copies")
  t.check("they show", words.p.text == "Kept" && box.p.fills?.contains { $0.color.prefix(3).elementsEqual([0, 0.4, 0.8]) } == true)
  let b1 = scene.revert(one, zip); t.check("undo in place", page.children.map(look) == first && scene.doc.edits == clean); steps[0] = scene.revert(b1, zip); t.check("redo in place", words.p.text == "Kept")
  steps.append(try scene.change([(box, [.effect(.add(1)), .radius(7)])])); t.check("effect inside a copy shows", box.p.effects?.contains { $0.type == 1 } == true); try save("shadow and corners")
  if let m = scene.component(of: whole) { let o = try scene.layer(m); steps.append(try scene.change([(o, [.opacity(0.6)])])); try save("a main component") }
  steps.append(try scene.detach([whole]).0); try save("detach")
  let last = page.children.map(look); t.check("same when built again", try scene.page(n).children.map(look) == last)
  // Leave the page and come back.
  scene.loosenSteps(); page = try scene.page(n); scene.shown = page; t.check("steps let go", steps.allSatisfy(\.isLoose))
  func turn(_ s: Step, _ what: String) throws -> Step { let b = scene.revert(s, zip); scene.loosenSteps(); _ = try scene.renew(page, after: b); let now = page.children.map(look); t.check("\(what): window agrees with the file", try now == scene.page(n).children.map(look)); return b }
  var back: [Step] = []; for (i, s) in steps.enumerated().reversed() { back.append(try turn(s, "undo \(i + 1) after a page change")) }
  t.check("all undone: looks as before", page.children.map(look) == first && page.children.map(\.index) == tops)
  t.check("all undone: same bytes", clean.allSatisfy { scene.doc.edits[$0.key] == $0.value } && scene.doc.edits.allSatisfy { clean[$0.key] != nil || $0.value.isEmpty }); try save("undone")
  for (i, s) in back.reversed().enumerated() { _ = try turn(s, "redo \(i + 1)") }; t.check("all done again", page.children.map(look) == last); try save("done again")
  // After a crash the changes come back.
  let a = dir.appendingPathComponent("direct.fig"), b = dir.appendingPathComponent("restored.fig"); try scene.export(from: zip, to: a); work = nil
  let z = try Archive(design), s = try Scene(FigDocument(canvas: z.view("canvas.fig")!)); if let f = SavedWork.find(design, z).first { try s.restore(f, z); try s.export(from: z, to: b)
    t.check("saved work: looks the same", try s.page(n).children.map(look) == last); t.check("saved work: exports identical", FileManager.default.contentsEqual(atPath: a.path, andPath: b.path)); work = try SavedWork(f); work!.discard() } else { t.check("saved work found", false) }
  let z2 = try Archive(a), s2 = try Scene(FigDocument(canvas: z2.view("canvas.fig")!)); t.check("exported and opened again: looks the same", try s2.page(n).children.map(look) == last)
  for u in [a, b, SavedWork.folder] { try? FileManager.default.removeItem(at: u) }; print("ok", t.ok, "failed", t.bad)
}
