import Foundation
import CoreGraphics
import FigCodec

/// figtool folder pagetest : a page is deleted while other pages show its components.
func pageTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("pages.fig"), v = dir.appendingPathComponent("pages-out.fig"); defer { for x in [u, v] { try? fm.removeItem(at: x) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene; defer { g.stop() }
  let (_, second) = try s.addPage("Parts", at: 1); check("two pages", s.pages.count == 2 && s.pages[1] == second); let parts = try s.page(1); s.shown = parts
  func box(_ name: String, _ x: CGFloat, _ w: CGFloat, _ c: [CGFloat], in q: Node) throws -> Node { var n: Node!; _ = try s.recorded { n = try s.create("FRAME", name: name, in: q, frame: CGRect(x: x, y: 0, width: w, height: 40)) }; _ = try s.change([(n, [.paint(.fills, .color(0, c))])]); return n }
  // A chip with a dot in it that is a component of its own, and a card nobody uses
  let dot = try s.makeComponent([box("Dot", 0, 20, [1, 0, 0], in: parts)]).1, chip = try s.makeComponent([box("Chip", 200, 120, [0, 0, 1], in: parts)]).1, card = try s.makeComponent([box("Card", 500, 60, [0, 1, 0], in: parts)]).1; _ = try s.placeCopy(of: dot.index, in: chip, at: CGPoint(x: 30, y: 20))
  let loose = try box("Loose", 800, 50, [0, 0, 0], in: parts), ids = (dot.index, chip.index, card.index, loose.index)
  let front = try s.page(0); s.shown = front; let copy = try s.placeCopy(of: ids.1, in: front, at: CGPoint(x: 100, y: 100)).1
  func seen(_ e: Engine, _ q: Node) -> Data { Painter(e.scene, e.archive).render(q, CGRect(x: 0, y: 0, width: 200, height: 200), scale: 2).flatMap(Painter.png) ?? Data() }
  let was = seen(g, front); check("the copy has its dot", copy.children.count == 1 && !was.isEmpty, "\(copy.children.count)")
  let step = try s.deletePage(second); check("the page is gone", s.pages.count == 1 && s.isGone(second) && s.isGone(ids.3)); check("its components are kept", !s.isGone(ids.0) && !s.isGone(ids.1) && !s.isGone(ids.2))
  s.shown = nil; let after = try s.page(0); s.shown = after; check("the copy looks as before", seen(g, after) == was && after.children[0].children.count == 1)
  let kept = s.guid(of: ids.1); try s.export(from: g.archive, to: v)
  do { let e = try Engine(v); defer { e.stop() }; let q = try e.scene.page(0); e.scene.shown = q; check("also when opened again", seen(e, q) == was && e.scene.pages.count == 1); let n = q.children[0]
    let back = try e.scene.restore(mainOf: n); check("the component can be brought back", e.scene.guid(of: back.index) == kept && !e.scene.isGone(back.index)); let again = try e.scene.page(0); check("on a page one can see", again.children.count == 2, "\(again.children.count)") }
  let redo = s.revert(step, g.archive); check("undo brings the page back", s.pages.count == 2 && s.pages[1] == second && !s.isGone(ids.3)); let whole = try s.page(1); check("with everything in its order", whole.children.map { $0.p.name ?? "" } == ["Dot", "Chip", "Card", "Loose"], "\(whole.children.map { $0.p.name ?? "" })")
  _ = s.revert(redo, g.archive); check("redo", s.pages.count == 1 && !s.isGone(ids.1)); s.shown = nil; let last = try s.page(0); check("and the copy is still whole", seen(g, last) == was); check("the last page stays", (try? s.deletePage(s.pages[0])) == nil)
  try severalPages(dir, check)
  print("pagetest: \(ok) checks passed, \(bad) failed"); return withExtendedLifetime(g) { bad == 0 } }

/// Several pages moved, renamed and deleted together.
private func severalPages(_ dir: URL, _ check: (String, Bool, @autoclosure () -> String) -> Void) throws {
  let u = dir.appendingPathComponent("several.fig"); defer { try? FileManager.default.removeItem(at: u) }; try Blank.write(to: u); let g = try Engine(u), s = g.scene; defer { g.stop() }
  for (i, n) in ["B", "C", "D", "E"].enumerated() { _ = try s.addPage(n, at: i + 1) }; _ = try s.renamePage(s.pages[0], "A"); func list() -> String { s.pages.map(s.title).joined() }; let p = s.pages; check("five pages", list() == "ABCDE", list())
  func turn(_ w: String, _ l: [Int], _ at: Int, _ want: String) throws { let t = try s.movePages(l.map { p[$0] }, to: at); check(w, list() == want, list()); if !t.isEmpty { _ = s.revert(t, g.archive) }; check(w + ", undone", list() == "ABCDE", list()) }
  try turn("two to the front", [2, 4], 0, "CEABD"); try turn("in the order of the list, not of the clicks", [3, 1], 3, "ACEBD"); try turn("to the end", [0, 1], 3, "CDEAB"); try turn("together", [0, 2, 4], 1, "BACED"); try turn("already there", [1, 2], 1, "ABCDE"); try turn("past the end", [0], 99, "BCDEA")
  let r = try s.renamePages([(p[0], "One"), (p[1], "Two")]); check("two names at once", s.title(p[0]) == "One" && s.title(p[1]) == "Two" && s.title(p[2]) == "C", list()); _ = s.revert(r, g.archive); check("one undo for both", list() == "ABCDE", list())
  let d = try s.deletePages([p[1], p[3]]); check("two deleted", list() == "ACE", list()); _ = s.revert(d, g.archive); check("both back", list() == "ABCDE", list())
  do { _ = try s.deletePages(p); check("one page stays", false, list()) } catch is Refusal { check("one page stays", list() == "ABCDE", list()) } }
