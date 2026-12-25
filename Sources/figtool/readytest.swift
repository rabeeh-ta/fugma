import Foundation
import CoreGraphics
import FigCodec

/// The list of all designs with a status.
func readyTest(_ t: DevCheck) throws {
  let (g, s, p) = try t.open("ready"); defer { g.stop() }; t.check("nothing is marked", s.marked() == [])
  let a = try t.make(s, "FRAME", "Home", 0, 0, 200, 100, in: p), b = try t.make(s, "FRAME", "Cart", 300, 0, in: p), c = try t.make(s, "FRAME", "Plain", 600, 0, in: p), inner = try t.make(s, "FRAME", "Inner", 10, 10, 50, 50, in: c), (_, sec) = try s.wrapInSection([b])
  _ = try s.addPage("Second", at: 1); let q = try s.page(1); s.shown = q; let far = try t.make(s, "FRAME", "Far away", 1000, 2000, 300, 150, in: q); s.shown = p
  func names() -> [String] { (s.marked() ?? []).map(\.name) }
  _ = try s.mark([a, b], .ready); _ = try s.mark(b, note: "Line one\nline two"); _ = try s.mark([far], .done)
  t.check("page by page, the top layer first", names() == ["Cart", "Home", "Far away"], "\(names())"); let l = s.marked()!
  t.check("where they are, and what they are", l.map(\.page) == [0, 0, 1] && l.map(\.kind) == ["FRAME", "FRAME", "FRAME"] && l.map(\.index) == [b.index, a.index, far.index])
  t.check("status, note and time", l.map(\.mark.status) == [.ready, .ready, .done] && l[0].mark.note == "Line one\nline two" && l.allSatisfy { abs($0.mark.time?.timeIntervalSinceNow ?? 99) < 60 }); t.check("the status of each can be changed", l.allSatisfy(\.canMark))
  t.check("it stops when asked to", s.marked { false } == nil)

  // A section around a marked frame
  let st = try s.mark([sec], .ready); t.check("a section, then what is in it", names() == [sec.p.name!, "Cart", "Home", "Far away"], "\(names())"); t.check("in a marked section the status can only be taken away", s.marked()!.map(\.canMark) == [true, false, true, true]); _ = s.revert(st, g.archive); t.check("undone", s.marked() == l)

  // Changed from the list, with nothing but its record: also on another page
  let alone = try s.layer(far.index), was = s.doc.edits[s.pages[1]]; t.check("a design of another page can be marked", s.canMark(alone)); let one = try s.mark([alone], .ready); t.check("ready again", s.marked()!.last?.mark.status == .ready); _ = s.revert(one, g.archive); t.check("undo brings back the very bytes", s.marked() == l && s.doc.edits[s.pages[1]] == was)
  let inSection = try s.layer(b.index); let off = try s.mark([inSection], .none); t.check("taken away", names() == ["Home", "Far away"]); _ = s.revert(off, g.archive); let deep = try s.layer(inner.index); t.refused("a frame in a frame, alone") { _ = try s.mark([deep], .ready) }

  // Renamed, moved, deleted
  let r = try s.rename([(a, "Start")]); t.check("the new name", names() == ["Cart", "Start", "Far away"]); _ = s.revert(r, g.archive)
  let into = try s.move([a], into: c, at: 0); t.check("one that lies in another frame now is no design of its own", names() == ["Cart", "Far away"], "\(names())"); _ = s.revert(into, g.archive); t.check("back", s.marked() == l)
  let gone = try s.delete([sec]); t.check("deleted with its section", names() == ["Home", "Far away"], "\(names())"); _ = s.revert(gone, g.archive); t.check("and back", s.marked() == l)

  // One design as it stands on its page
  if let (page, n) = try s.alone(b.index) { t.check("it has its place on the page", n.pageFrame == b.pageFrame && n.p.name == "Cart" && page.children.count == 1, "\(n.pageFrame) \(b.pageFrame)"); t.check("a picture of it", Painter(s, g.archive).preview(n, ExportSpec(.png), in: CGSize(width: 60, height: 60)).map { $0.width == 60 && $0.height == 60 } == true) } else { t.check("a design in a section", false) }
  t.check("a page stands nowhere", (try? s.alone(s.pages[0])).flatMap { $0 } == nil)
  let e = try t.again(g, "ready"); defer { e.stop() }; let n = e.scene.marked()!; t.check("the same when opened again", n.map(\.name) == l.map(\.name) && n.map(\.mark) == l.map(\.mark) && n.map(\.page) == l.map(\.page))
}
