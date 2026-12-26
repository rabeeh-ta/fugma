import Foundation
import CoreGraphics
import FigCodec

/// figtool folder smarttest : layers with equal gaps, of which some are moved, copied, deleted or resized while the others make room.
func smartTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
  func same(_ a: [CGRect]?, _ b: [CGRect]) -> Bool { a.map { a in a.count == b.count && Swift.zip(a, b).allSatisfy { abs($0.minX - $1.minX) < 0.01 && abs($0.minY - $1.minY) < 0.01 && abs($0.width - $1.width) < 0.01 && abs($0.height - $1.height) < 0.01 } } ?? false }

  // Even or not
  let row = Spacing([r(0, 0, 40, 40), r(50, 0, 60, 40), r(120, 0, 20, 40), r(150, 0, 40, 40)])!
  check("a row with equal gaps", row.isEven); check("one gap wider", Spacing([r(0, 0, 40, 40), r(50, 0, 40, 40), r(120, 0, 40, 40)])?.isEven == false); check("two are always even", Spacing([r(0, 0, 40, 40), r(77, 0, 40, 40)])?.isEven == true)
  let nine = (0..<9).map { r(CGFloat($0 % 3) * 60, CGFloat($0 / 3) * 70, 40, 50) }, grid = Spacing(nine)!, col = Spacing([r(0, 0, 40, 10), r(0, 20, 40, 30), r(0, 60, 40, 20)])!
  check("a grid", grid.isEven); check("a grid with one row apart", Spacing(nine.map { $0.minY > 100 ? $0.offsetBy(dx: 0, dy: 9) : $0 })?.isEven == false)
  check("nothing changes by itself", same(row.placed(row.cells), row.boxes) && same(grid.placed(grid.cells), nine) && same(col.placed(col.cells), col.boxes))
  let bent = Spacing([r(0, 0, 40, 40), r(50, 6, 60, 30), r(120, 0, 20, 40)])!; check("nor in a crooked row", same(bent.placed(bent.cells), bent.boxes))

  // Moving in a row
  check("one to the end", same(row.moved([0], to: .line(3)), [r(150, 0, 40, 40), r(0, 0, 60, 40), r(70, 0, 20, 40), r(100, 0, 40, 40)]))
  check("back to where it was", row.moved([1], to: .line(1)) == nil); check("two together", same(row.moved([0, 2], to: .line(2)), [r(120, 0, 40, 40), r(0, 0, 60, 40), r(170, 0, 20, 40), r(70, 0, 40, 40)]))
  check("two gathered", same(row.moved([0, 2], to: .line(0)), [r(0, 0, 40, 40), r(80, 0, 60, 40), r(50, 0, 20, 40), r(150, 0, 40, 40)]))
  check("crooked ones keep their height", same(bent.moved([0], to: .line(2)), [r(100, 0, 40, 40), r(0, 6, 60, 30), r(70, 0, 20, 40)]))
  check("which slot", row.slot(at: CGPoint(x: 300, y: 0), for: [0]) == .line(3) && row.slot(at: CGPoint(x: 90, y: 0), for: [0]) == .line(1) && row.slot(at: CGPoint(x: -9, y: 0), for: [0]) == .line(0))
  check("a column too", same(col.moved([2], to: .line(0)), [r(0, 30, 40, 10), r(0, 50, 40, 30), r(0, 0, 40, 20)]) && col.slot(at: CGPoint(x: 0, y: 30), for: [2]) == .line(1))
  if let m = row.mark(.line(1), for: [0]) { check("the line stands in the gap", m.from.x == 115 && m.to.x == 115 && m.from.y == 0 && m.to.y == 40, "\(m)") } else { check("a line", false) }
  if let m = row.mark(.line(0), for: [3]) { check("before the first", m.from.x == -5, "\(m)") } else { check("a line before", false) }

  // Moving in a grid
  let into = grid.moved([0], to: .row(1, before: 1))
  check("into another row", same(into, [r(60, 70, 40, 50), r(0, 0, 40, 50), r(60, 0, 40, 50), r(0, 70, 40, 50), r(120, 70, 40, 50), r(180, 70, 40, 50), nine[6], nine[7], nine[8]]), "\(into ?? [])")
  let down = grid.moved([0], to: .column(1, before: 3)); check("under another column", same(down, [r(60, 210, 40, 50), nine[1], nine[2], r(0, 0, 40, 50), nine[4], nine[5], r(0, 70, 40, 50), nine[7], nine[8]]), "\(down ?? [])")
  check("along its own row", same(grid.moved([3], to: .row(1, before: 3)), [nine[0], nine[1], nine[2], nine[5], nine[3], nine[4], nine[6], nine[7], nine[8]])); check("nowhere", grid.moved([4], to: .row(1, before: 2)) == nil && grid.moved([4], to: .column(1, before: 1)) == nil)
  check("changes places", same(grid.moved([0], to: .swap(4)), [nine[4], nine[1], nine[2], nine[3], nine[0], nine[5], nine[6], nine[7], nine[8]])); check("only one in a grid", grid.moved([0, 1], to: .swap(4)) == nil)
  check("beside, above, instead", grid.slot(at: CGPoint(x: 62, y: 95), for: [0]) == .row(1, before: 1) && grid.slot(at: CGPoint(x: 98, y: 95), for: [0]) == .row(1, before: 2) && grid.slot(at: CGPoint(x: 80, y: 72), for: [0]) == .column(1, before: 1) && grid.slot(at: CGPoint(x: 80, y: 95), for: [0], swaps: true) == .swap(4))
  check("over itself nothing", grid.slot(at: CGPoint(x: 10, y: 10), for: [0]) == nil); if let m = grid.mark(.row(1, before: 1), for: [0]) { check("its line", m.from.x == 50 && m.from.y == 70 && m.to.y == 120, "\(m)") } else { check("a line in a grid", false) }
  let mixed = Spacing([r(0, 0, 40, 40), r(60, 0, 100, 40), r(10, 50, 20, 40), r(85, 50, 50, 40)])!
  check("middles stay middles", same(mixed.moved([0], to: .swap(1)), [r(125, 0, 40, 40), r(0, 0, 100, 40), r(40, 50, 20, 40), r(120, 50, 50, 40)]), "\(mixed.moved([0], to: .swap(1)) ?? [])")

  // Lists in lists: it goes on after a change that leaves rows or columns of different lengths
  let six = Array(nine.prefix(6)), two = Spacing(six)!; for i in 0..<6 { let q = two.without([i]), rest = q.indices.filter { $0 != i }.map { q[$0] }; check("still in lines without number \(i)", Spacing(rest)?.isEven == true) }
  for i in 0..<6 { for c in 0...3 { if let q = two.moved([i], to: .row(1 - i / 3, before: c)) { check("still in lines after \(i) went to place \(c) of the other row", Spacing(q)?.isEven == true) } } }
  let square = Spacing([nine[0], nine[1], nine[3], nine[4]])!; check("one and three", square.moved([0], to: .row(1, before: 1)).flatMap { Spacing($0) }?.isEven == true)
  check("stairs are still none", Spacing([r(0, 0, 40, 40), r(50, 0, 40, 40), r(50, 50, 40, 40), r(100, 50, 40, 40)]) == nil)

  // Fewer and more
  check("the row closes", same(row.without([1]), [r(0, 0, 40, 40), row.boxes[1], r(50, 0, 20, 40), r(80, 0, 40, 40)])); check("also at the start", same(row.without([0]), [row.boxes[0], r(0, 0, 60, 40), r(70, 0, 20, 40), r(100, 0, 40, 40)]))
  check("a grid closes upwards", same(grid.without([1]), [nine[0], nine[1], nine[2], nine[3], nine[1], nine[5], nine[6], nine[4], nine[8]]))
  let more = row.copied([1]); check("the copy to the right", same(more.copies, [r(120, 0, 60, 40)]) && same(more.boxes, [row.boxes[0], row.boxes[1], r(190, 0, 20, 40), r(220, 0, 40, 40)]), "\(more)")
  let both = row.copied([0, 1]); check("two copies, each beside its own", same(both.copies, [r(50, 0, 40, 40), r(170, 0, 60, 40)]) && same(both.boxes, [r(0, 0, 40, 40), r(100, 0, 60, 40), r(240, 0, 20, 40), r(270, 0, 40, 40)]), "\(both)")
  let under = grid.copied([1]); check("in a grid below", same(under.copies, [nine[4]]) && same(under.boxes, [nine[0], nine[1], nine[2], nine[3], nine[7], nine[5], nine[6], r(60, 210, 40, 50), nine[8]]), "\(under)"); check("in a column below", same(col.copied([0]).copies, [r(0, 20, 40, 10)]))

  // Larger and smaller
  let a = row.boxes[1]; check("wider to the right", same(row.resized([1], from: a, to: r(50, 0, 80, 40)), [row.boxes[0], r(50, 0, 80, 40), r(140, 0, 20, 40), r(170, 0, 40, 40)])); check("wider to the left", same(row.resized([1], from: a, to: r(30, 0, 80, 40)), [r(-20, 0, 40, 40), r(30, 0, 80, 40), row.boxes[2], row.boxes[3]]))
  check("from the middle", same(row.resized([1], from: a, to: r(40, 0, 80, 40)), [r(-10, 0, 40, 40), r(40, 0, 80, 40), r(130, 0, 20, 40), r(160, 0, 40, 40)])); check("higher moves nobody", same(row.resized([1], from: a, to: r(50, -10, 60, 60)), [row.boxes[0], r(50, -10, 60, 60), row.boxes[2], row.boxes[3]]))
  let pair = row.resized([0, 2], from: r(0, 0, 140, 40), to: r(0, 0, 200, 40)); check("two in a row, the one between stays", same(pair, [r(0, 0, 80, 40), r(90, 0, 60, 40), r(160, 0, 40, 40), r(210, 0, 40, 40)]), "\(pair ?? [])")
  let tall = grid.resized([4], from: nine[4], to: r(60, 70, 70, 80)); check("in a grid its row and column go along", same(tall, [nine[0], nine[1], r(150, 0, 40, 50), nine[3], r(60, 70, 70, 80), r(150, 70, 40, 50), r(0, 170, 40, 50), r(60, 170, 40, 50), r(150, 170, 40, 50)]), "\(tall ?? [])")
  check("smaller than its neighbours moves nobody", same(grid.resized([4], from: nine[4], to: r(60, 70, 20, 20)), nine.enumerated().map { $0 == 4 ? r(60, 70, 20, 20) : $1 })); check("not two in a grid", grid.resized([0, 1], from: r(0, 0, 100, 50), to: r(0, 0, 120, 50)) == nil)
  if let q = tall { check("the grid stays even", Spacing(q)?.isEven == true) }

  // Marking
  check("all of a row", row.more(0, [0]) == [0, 1, 2, 3]); check("a line of a grid, then all", grid.more(4, [4]) == [3, 4, 5] && grid.more(4, [3, 4, 5]).count == 9 && grid.more(0, [4]) == [0, 1, 2, 4])

  // In a file
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("smart.fig"), out = dir.appendingPathComponent("smart2.fig"); defer { try? fm.removeItem(at: u); try? fm.removeItem(at: out) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p
  func three(_ y: CGFloat, in f: Node) throws -> [Node] { try (0..<3).map { i in var n: Node!; _ = try s.recorded { n = try s.create("ROUNDED_RECTANGLE", name: "R\(i)", in: f, frame: r(CGFloat(i) * 50, y, 40, 40)) }; return n } }
  let l = try three(0, in: p), q = s.spacing(l)!; check("found in a file", q.spacing.isEven && q.layers.count == 3); let before = l.map(\.pageFrame)
  let (step, made) = try s.duplicate([0], of: q.layers, q.spacing); check("copied beside", made.count == 1 && made[0].pageFrame == r(50, 0, 40, 40) && l.map(\.pageFrame) == [r(0, 0, 40, 40), r(100, 0, 40, 40), r(150, 0, 40, 40)], "\(made.map(\.pageFrame)) \(l.map(\.pageFrame))")
  let names = p.children.map { $0.p.name ?? "" }; check("over the one it is a copy of, the order otherwise the same", names == ["R0", "R0", "R1", "R2"] || names == ["R0", "R1", "R2", "R0"], "\(names)")
  let four = s.spacing(l + made)!; check("still even", four.spacing.isEven); let back = s.revert(step, g.archive); check("one undo takes it all back", p.children.count == 3 && p.children.map(\.pageFrame) == before, "\(p.children.map(\.pageFrame))")
  _ = s.revert(back, g.archive); check("and again", p.children.count == 4); let now = p.children, w = s.spacing(now)!, i = w.layers.firstIndex { $0.pageFrame.minX == 50 }!
  let gone = try s.delete([i], of: w.layers, w.spacing); check("deleted, the rest closes up", p.children.count == 3 && p.children.map { $0.pageFrame.minX }.sorted() == [0, 50, 100], "\(p.children.map(\.pageFrame))"); _ = s.revert(gone, g.archive); check("back", p.children.map { $0.pageFrame.minX }.sorted() == [0, 50, 100, 150])
  // In a frame that is turned
  var f: Node!; _ = try s.recorded { f = try s.create("FRAME", name: "F", in: p, frame: r(0, 300, 200, 200)) }; let inner = try three(20, in: f), z = s.spacing(inner)!; let (_, m2) = try s.duplicate([1], of: z.layers, z.spacing)
  check("inside a frame", m2.first.map { $0.parent === f && $0.p.transform?.tx == 100 } == true && inner[2].p.transform?.tx == 150, "\(inner.map { $0.p.transform?.tx ?? -1 })")
  try s.export(from: g.archive, to: out); let g2 = try Engine(out); defer { g2.stop() }; let p2 = try g2.scene.page(0); check("saved", p2.children.map { $0.pageFrame.minX }.sorted() == p.children.map { $0.pageFrame.minX }.sorted() && p2.children.first { $0.p.name == "F" }?.children.count == 4)
  print("smarttest \(ok) right, \(bad) wrong"); return withExtendedLifetime((g, g2)) { bad == 0 }
}
