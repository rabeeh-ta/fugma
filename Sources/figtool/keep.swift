import Foundation
import CoreGraphics
import FigCodec

/// figtool file keeptest out-folder : pages, effects, gradients and lines are saved as they are made, and come back after a crash
func keepTest(_ path: String, _ zip: Archive, _ doc: FigDocument, _ scene: Scene, _ out: String) throws {
  let t = Arranging.Tally(), dir = URL(fileURLWithPath: out), design = URL(fileURLWithPath: path).resolvingSymlinksInPath(), was = scene.pages.map(scene.title)
  SavedWork.folder = dir.appendingPathComponent("work"); try? FileManager.default.removeItem(at: SavedWork.folder); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  var work: SavedWork? = SavedWork(design, zip); func save(_ what: String) throws { print("  \(what): \(try work!.save(scene.doc.changes, images: zip.added)) bytes") }
  /// Everything the file says must be the same after the changes are put back, byte for byte.
  func check(_ what: String) throws {
    let a = dir.appendingPathComponent("direct.fig"), b = dir.appendingPathComponent("restored.fig"); try scene.export(from: zip, to: a); work = nil
    let z = try Archive(design), s = try Scene(FigDocument(canvas: z.view("canvas.fig")!)), l = SavedWork.find(design, z); guard let f = l.first else { t.check("\(what): found", false); return }
    try s.restore(f, z); try s.export(from: z, to: b)
    t.check("\(what): pages the same", s.pages.map(s.title) == scene.pages.map(scene.title) && s.pages.map(s.guid) == scene.pages.map(scene.guid)); t.check("\(what): knows pages moved", s.pagesMoved == scene.pagesMoved)
    t.check("\(what): exports identical", FileManager.default.contentsEqual(atPath: a.path, andPath: b.path)); try s.pages.indices.prefix(3).forEach { _ = try s.page($0) }
    let more = try s.addPage("After", at: s.pages.count); let ids = s.heads.map(\.guid).filter { $0 != 0 }; t.check("\(what): ids stay unique", Set(ids).count == ids.count && s.pages.last == more.1); _ = s.revert(more.0)
    try? FileManager.default.removeItem(at: a); try? FileManager.default.removeItem(at: b); work = try SavedWork(f) }
  let (added, p) = try scene.addPage("Kept page", at: 1); try save("add a page"); _ = try scene.renamePage(scene.pages[0], "Kept name"); try save("rename a page"); _ = try scene.movePage(p, to: 0); try save("move a page")
  let page = try scene.page(scene.pages.firstIndex(of: p)!); var box: Node!, line: Node!
  _ = try scene.recorded { box = try scene.create("FRAME", name: "Box", in: page, frame: CGRect(x: 0, y: 0, width: 200, height: 100)); line = try scene.createLine(in: page, from: .zero, to: CGPoint(x: 90, y: 120), end: .arrow) }; try save("a box and an arrow")
  _ = try scene.change([(box, [.effect(.add(1)), .effect(.add(2)), .paint(.fills, .add), .paint(.fills, .kind(0, 2)), .paint(.fills, .stops(0, [([1, 0, 0, 1], 0), ([0, 0, 1, 1], 1)]))])]); try save("effects and a gradient")
  let ends = try scene.change([(line, [.line(.caps(start: 1, end: 4)), .strokeWeight(4)])]); try save("line ends and weight"); let undone = scene.revert(ends); try save("undone"); _ = scene.revert(undone); try save("and again")
  try check("small changes")
  let sizes = scene.pages.map { (p: $0, n: scene.everything(in: $0).count) }.sorted { $0.n > $1.n }.filter { $0.n < 30_000 && $0.n > 100 }
  if let c = sizes.first(where: { !scene.hasComponents($0.p) }) { let q = try PageCopy(scene, c.p); try q.make(); _ = try scene.add(q); try save("copy a page of \(c.n) layers") }
  if let g = sizes.first(where: { PageUse(scene, $0.p).run().isEmpty }) { let s = try scene.deletePage(g.p); try save("delete a page of \(g.n) layers"); let b = scene.revert(s); try save("undone"); _ = scene.revert(b); try save("and again") }
  try check("large changes")
  let n = scene.doc.edits.count; try work!.keep(); let put = SavedWork.find(design, zip); t.check("put away on purpose: found, whole and marked", put.count == 1 && put[0].kept && put[0].fits && put[0].layers == n)
  t.check("put away: nothing can be added", (try? work!.keep()) == nil); work!.discard(); t.check("put away: closing does not delete it", SavedWork.find(design, zip).count == 1)
  if let f = put.first { work = try SavedWork(f); _ = try scene.renamePage(scene.pages[0], "Changed again"); try save("carry on"); work = nil; let l = SavedWork.find(design, zip); t.check("carried on: no longer marked", l.count == 1 && !l[0].kept); if let f = l.first { work = try SavedWork(f) } }
  _ = added; _ = was; work!.discard(); t.check("nothing left behind", SavedWork.find(design, zip).isEmpty); try? FileManager.default.removeItem(at: SavedWork.folder); print("ok", t.ok, "failed", t.bad)
}
