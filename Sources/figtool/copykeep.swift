import Foundation
import CoreGraphics
import FigCodec

/// figtool file copykeeptest page out-folder : changes inside component copies outlive a change of page, and are saved as they are made
func copyKeepTest(_ path: String, _ zip: Archive, _ scene: Scene, _ n: Int, _ out: String) throws {
  let t = Arranging.Tally(), dir = URL(fileURLWithPath: out), design = URL(fileURLWithPath: path).resolvingSymlinksInPath()
  SavedWork.folder = dir.appendingPathComponent("work"); try? FileManager.default.removeItem(at: SavedWork.folder); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  var page = try scene.page(n); scene.shown = page
  // Opening every copy at once would pass the limit on layers in memory, so only the ones that change are looked into.
  var mine = Set<Int>()
  func look(_ k: Node) -> [String] { let p = k.p; return ["\(p.name ?? "") \(p.fills.map { "\($0.map { ($0.type, $0.color, $0.opacity) })" } ?? "") \(p.effects?.count ?? 0) \(p.opacity ?? 1) \(p.visible ?? true) \(p.radii ?? []) \(p.text ?? "") \(p.glyphs?.count ?? 0) \(p.size.map { "\($0)" } ?? "") \(p.transform.map { "\($0)" } ?? "")"] + (k.p.type == "INSTANCE" && !k.insideInstance && !mine.contains(k.index) ? [] : k.children.flatMap(look)) }
  var words: Node?, box: Node?, whole: Node?, seen = 0
  func scaled(_ k: Node) -> Bool { var q: Node? = k; while let x = q { if (x.p.factor ?? 1) != 1 { return true }; q = x.insideInstance ? x.parent : nil }; return false }
  func walk(_ k: Node) { seen += 1; guard seen < 60_000, words == nil || box == nil || whole == nil, k.p.visible != false else { return }
    if k.p.type == "INSTANCE", !k.insideInstance, (k.p.factor ?? 1) == 1 { if words != nil, box != nil, whole == nil, words!.outer !== k, box!.outer !== k, k.parent?.p.stack ?? 0 == 0 { whole = k } }
    if k.insideInstance, (k.outer?.p.factor ?? 1) == 1, scene.closed(k, text: false) == nil {
      if words == nil, k.p.type == "TEXT", k.p.text?.isEmpty == false, scene.closed(k) == nil, let m = try? scene.textModel(k), m.missingFonts.isEmpty { words = k }
      if box == nil, !scaled(k), Painter.boxes.contains(k.p.type ?? ""), !(k.p.fills ?? []).isEmpty { box = k } }
    k.children.forEach(walk) }
  page.children.forEach(walk)
  if whole == nil, let words, let box { var q = page.children, i = 0; while i < q.count, i < 60_000 { let k = q[i]; i += 1; if k.p.type == "INSTANCE" { if words.outer !== k, box.outer !== k, (k.p.factor ?? 1) == 1, (k.parent?.p.stack ?? 0) == 0, scene.component(of: k) != nil { whole = k; break } } else { q += k.children } } }
  guard let words, let box, words.outer != nil, box.outer != nil else { print("no copies to try on this page"); return }
  // The component of one of them, as it lies in the file, changes too when it is on this page.
  mine = Set([words.outer!.index, box.outer!.index] + (whole.map { [$0.index] } ?? [])); if whole == nil { print("no copy to detach on this page") }
  let names = [words.outer!, box.outer!].map(scene.id) + (whole.map { [scene.id($0)] } ?? [])
  let clean = scene.doc.edits, first = page.children.map(look), tops = page.children.map(\.index); var steps: [Step] = []
  var work: SavedWork? = SavedWork(design, zip); func save(_ what: String) throws { print("  \(what): \(try work!.save(scene.doc.changes, images: zip.added)) bytes") }
  var told = 0
  func same(_ what: String, _ a: [[String]], _ b: [[String]]) { t.check(what, a == b); if a != b, told < 6 { told += 1; if a.count != b.count { print("   ", a.count, b.count, "top layers") }
    for (i, (x, y)) in Swift.zip(a, b).enumerated() where x != y { print("    top", i, x.count, y.count, "lines"); for (j, (u, v)) in Swift.zip(x, y).enumerated() where u != v { print("    line", j, "\n     ", u, "\n     ", v); break }; break } } }
  same("built twice, the same", try scene.page(n).children.map(look), first)
  // Several changes as one step, the way an agent makes them.
  let one = try scene.recorded(zip) { try scene.edit(words, .opacity(0.5)); _ = try scene.changeText(words) { s in var m = try s.textModel(words); m.replace(0..<m.chars.count, with: "Kept", style: m.ids.first ?? 0); try s.write(words, m) }; try scene.edit(box, .fill([0, 0.4, 0.8])) }
  steps.append(one); t.check("several changes are one step", one.count == Set([words.outer!.index, box.outer!.index]).count); try save("text, opacity and fill inside copies")
  t.check("they show", words.p.text == "Kept" && box.p.fills?.contains { $0.color.prefix(3).elementsEqual([0, 0.4, 0.8]) { abs($0 - $1) < 0.001 } } == true)
  let b1 = scene.revert(one, zip); same("undo in place", page.children.map(look), first); t.check("undo in place: same bytes", scene.doc.edits == clean); steps[0] = scene.revert(b1, zip); t.check("redo in place", words.p.text == "Kept")
  steps.append(try scene.change([(box, [.effect(.add(1)), .radius(7)])])); t.check("effect inside a copy shows", box.p.effects?.contains { $0.type == 1 } == true); try save("shadow and corners")
  if let m = scene.component(of: whole ?? box.outer!) { var o = try scene.layer(m)    // the layer on the page itself, when the component lies there
    if let (way, at) = scene.climb(m), at == n { var k = page; for i in way.reversed().dropFirst() { if let q = k.children.first(where: { $0.index == i }) { k = q } }; if k.index == m { o = k } }; steps.append(try scene.change([(o, [.opacity(0.625)])])); try save("a main component") }
  if let whole { steps.append(try scene.detach([whole]).0) }; try save("detach")
  let last = page.children.map(look); same("same when built again", last, try scene.page(n).children.map(look))
  // Leave the page and come back.
  scene.loosenSteps(); page = try scene.page(n); scene.shown = page; t.check("steps let go", steps.allSatisfy(\.isLoose))
  func turn(_ s: Step, _ what: String) throws -> Step { let b = scene.revert(s, zip); scene.loosenSteps(); _ = try scene.renew(page, after: b); let now = page.children.map(look); same("\(what): window agrees with the file", now, try scene.page(n).children.map(look)); return b }
  var back: [Step] = []; for (i, s) in steps.enumerated().reversed() { back.append(try turn(s, "undo \(i + 1) after a page change")) }
  same("all undone: looks as before", page.children.map(look), first); t.check("all undone: same layers", page.children.map(\.index) == tops)
  t.check("all undone: same bytes", clean.allSatisfy { scene.doc.edits[$0.key] == $0.value } && scene.doc.edits.allSatisfy { clean[$0.key] != nil || $0.value.isEmpty }); try save("undone")
  for (i, s) in back.reversed().enumerated() { _ = try turn(s, "redo \(i + 1)") }; same("all done again", page.children.map(look), last); try save("done again")
  // After a crash the changes come back.
  let a = dir.appendingPathComponent("direct.fig"), b = dir.appendingPathComponent("restored.fig"); try scene.export(from: zip, to: a); work = nil
  let z = try Archive(design), s = try Scene(FigDocument(canvas: z.view("canvas.fig")!)); if let f = SavedWork.find(design, z).first { try s.restore(f, z); try s.export(from: z, to: b)
    t.check("saved work: looks the same", try s.page(n).children.map(look) == last); t.check("saved work: exports identical", FileManager.default.contentsEqual(atPath: a.path, andPath: b.path)); work = try SavedWork(f); work!.discard() } else { t.check("saved work found", false) }
  let z2 = try Archive(a), s2 = try Scene(FigDocument(canvas: z2.view("canvas.fig")!)); told = 0;
  // Places in the file move when it is written, so the copies to look into are found again by their names.
  mine = Set(try names.compactMap { try s2.lookUp($0)?.node.index }); same("exported and opened again: looks the same", try s2.page(n).children.map(look), last)
  for u in [a, b, SavedWork.folder] { try? FileManager.default.removeItem(at: u) }; print("ok", t.ok, "failed", t.bad)
}
