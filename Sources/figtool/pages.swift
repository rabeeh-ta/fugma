import Foundation
import CoreGraphics
import FigCodec

/// figtool file pagestest out.fig : add, rename, copy, move and remove pages, undo that outlives a page change, export and reopen
func pagesTest(_ zip: Archive, _ doc: FigDocument, _ scene: Scene, _ out: String) throws {
  let t = Arranging.Tally(), tool = Arranging(zip, doc, scene)
  func ms<T>(_ what: String, _ f: () throws -> T) rethrows -> T { let s = Date(); let v = try f(); print(String(format: "%7.1f ms  %@", Date().timeIntervalSince(s) * 1000, what)); return v }
  func names() -> [String] { scene.pages.map(scene.title) }
  let first = scene.pages, titles = names()
  var steps: [Step] = []
  func done(_ s: Step) { steps.append(s) }
  done(try scene.renamePage(first[0], "Changed")); t.check("rename is one record", steps[0].count == 1); t.check("rename shows", names()[0] == "Changed"); t.check("same pages after a rename", scene.pages == first)
  do { let (a, p) = try ms("add") { try scene.addPage("", at: 1) }; done(a); t.check("added second", scene.pages.firstIndex(of: p) == 1 && scene.pages.count == first.count + 1)
    let empty = try scene.emptyPage(1); t.check("is empty", empty.1.isEmpty)
    // Draw on it, leave, and undo from elsewhere.
    let page = try scene.page(1); var n: Node!
    let d = try scene.recorded { n = try scene.create("FRAME", name: "Box", in: page, frame: CGRect(x: 10, y: 20, width: 300, height: 200)) }; t.check("draw is one record", d.count == 1)
    let e = try scene.change([(n, [.move(CGPoint(x: 50, y: 60))])]); d.picks = (nil, [n]); scene.loosenSteps(); t.check("steps let go", d.isLoose && e.isLoose && d.paths.after == [[n.index]])
    var back = scene.revert(e); t.check("move undone in the file", try scene.page(1).children[0].p.transform?.tx == 10); t.check("stays loose", back.isLoose)
    let live = try scene.page(1), fresh = try scene.revert(back); let r = try scene.renew(live, after: fresh); t.check("renewed on screen", live.children.count == 1 && live.children[0].p.transform?.tx == 50 && r.new.count == 1)
    back = scene.revert(d); let r2 = try scene.renew(live, after: back); t.check("drawing undone on screen", live.children.isEmpty && r2.old.count == 1)
    done(scene.revert(back)); t.check("and done again", try scene.page(1).children.count == 1) }
  do { let s = try scene.movePage(first[0], to: scene.pages.count - 1); t.check("moved last", scene.pages.last == first[0]); done(s)
    done(try scene.movePage(first[0], to: 2)); t.check("moved to third", scene.pages[2] == first[0]) }
  // Copy the largest page without main components, and remove the largest page nothing else needs.
  let sizes = first.map { (p: $0, n: scene.everything(in: $0).count) }.sorted { $0.n > $1.n }
  if let big = sizes.first(where: { !scene.hasComponents($0.p) }) {
    let c = try ms("copy: prepare \(big.n) layers") { try PageCopy(scene, big.p) }; try ms("copy: make, off the main thread") { try c.make() }; let (s, p) = try ms("copy: add") { try scene.add(c) }; done(s)
    let at = scene.pages.firstIndex(of: p)!, from = scene.pages.firstIndex(of: big.p)!; t.check("copy is next to it", at == from + 1)
    let a = try scene.page(from), b = try scene.page(at)
    func look(_ n: Node) -> [String] { ["\(n.p.name ?? "")|\(n.p.type ?? "")|\(n.p.size.map { "\($0)" } ?? "")|\(n.p.transform.map { "\($0)" } ?? "")|\(n.p.fills?.count ?? 0)|\(n.p.text ?? "")"] + (n.p.type == "INSTANCE" ? [] : n.children.flatMap(look)) }
    let x = look(a).dropFirst(), y = look(b).dropFirst(); t.check("copy looks the same", x.elementsEqual(y)); print("copied", big.n, "layers:", scene.title(p).count, "letters in its name")
    let whole = scene.everything(in: p); t.check("no id used twice", Set(whole.map(scene.guid)).count == whole.count)
    let back = ms("copy: undo") { scene.revert(s) }; t.check("copy undone", !scene.pages.contains(p)); steps[steps.count - 1] = ms("copy: redo") { scene.revert(back) }; t.check("copy done again", scene.pages.contains(p)) }
  var used = 0
  for q in sizes.prefix(12) where scene.hasComponents(q.p) { let u = PageUse(scene, q.p); let l = ms("who uses the components of a page with \(q.n) layers") { u.run() }; used += l.isEmpty ? 0 : 1; print("        used on", l.count, "pages") }
  print("pages others need, of the 12 largest:", used)
  if let gone = sizes.first(where: { PageUse(scene, $0.p).run().isEmpty }) {
    let was = tool.signature(scene, try scene.page(scene.pages.firstIndex(of: gone.p)!), deep: 6)
    let s = try ms("remove a page of \(gone.n) layers") { try scene.deletePage(gone.p) }; t.check("page gone", !scene.pages.contains(gone.p) && scene.isGone(gone.p))
    let back = ms("remove: undo") { scene.revert(s) }; t.check("page back", scene.pages.contains(gone.p)); t.check("with everything on it", tool.signature(scene, try scene.page(scene.pages.firstIndex(of: gone.p)!), deep: 6) == was)
    done(scene.revert(back)); t.check("gone again", !scene.pages.contains(gone.p)); print("removed layers:", gone.n) }
  let url = URL(fileURLWithPath: out); try scene.export(from: zip, to: url)
  let d2 = try FigDocument(canvas: Archive(url).read("canvas.fig")!), s2 = try Scene(d2)
  t.check("reopened pages are the same", s2.pages.map(s2.title) == names() && s2.pages.map(s2.guid) == scene.pages.map(scene.guid)); print("pages before", first.count, "after", s2.pages.count)
  // Never the last one.
  while s2.pages.count > 1 { _ = try s2.deletePage(s2.pages[0]) }; t.check("the last page stays", (try? s2.deletePage(s2.pages[0])) == nil && s2.pages.count == 1)
  for s in steps.reversed() { _ = scene.revert(s) }; t.check("all undone", scene.pages == first && names() == titles); t.check("nothing left to export", !doc.hasChanges)
  print("ok", t.ok, "failed", t.bad)
}
