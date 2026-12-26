import Foundation
import CoreGraphics
import FigCodec

/// figtool folder typingtest : what typing does to paragraphs and letters, written to a file and read back.
func typingTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () throws -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL \(w) \((try? more()) ?? "")") } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("typing.fig"), v = dir.appendingPathComponent("typing-out.fig"); defer { try? fm.removeItem(at: u); try? fm.removeItem(at: v) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p
  func word(_ t: String, _ y: CGFloat) throws -> Node { var m = TextModel(), n: Node!; m.base.size = 14; m.autoSize = 1; m.replace(0..<0, with: t, style: 0); _ = try s.recorded { n = try s.createText(m, in: p, at: CGPoint(x: 0, y: y)) }; return n }
  /// A change at the caret, as typing makes it.
  func at(_ n: Node, _ i: Int, _ c: TextChange) throws { _ = try s.changeText(n) { s in var m = try s.textModel(n); try s.restyle(&m, i..<i, c); try s.write(n, m) } }
  func kinds(_ n: Node, _ e: Engine? = nil) throws -> [String] { try (e ?? g).scene.textModel(n).paras.map { "\($0.kind)/\($0.level)" } }
  func left(_ n: Node, _ i: Int) throws -> CGFloat { TextLayout(try s.textModel(n))?.caret(i).minX ?? -1 }
  func reread(_ n: Node) throws -> ([String], [String]) { try s.export(from: g.archive, to: v); let h = try Engine(v); defer { h.stop() }; let k = try h.scene.page(0).children.first { $0.p.name == n.p.name }!; return try withExtendedLifetime(h) { (try kinds(k, h), try h.scene.textModel(k).marks) } }

  // A list and how far in it stands: https://help.figma.com/hc/en-us/articles/360040449773
  let a = try word("one\ntwo\nthree", 0); for i in [0, 4, 8] { try at(a, i, .list(2)) }; try at(a, 4, .indent(1)); try at(a, 8, .indent(1)); try at(a, 8, .indent(1)); check("three levels", try kinds(a) == ["2/1", "2/2", "2/3"], "\(try kinds(a))")
  let was = try left(a, 4); try at(a, 4, .bare); check("Backspace takes the dot and keeps the level", try kinds(a) == ["2/1", "0/2", "2/3"], "\(try kinds(a))"); check("and the place of the words", try abs(left(a, 4) - was) < 0.01 && was > 20, "\(try left(a, 4)) \(was)")
  check("the same in the file", try reread(a) == (["2/1", "0/2", "2/3"], ["\u{2022}", "", "\u{2022}"]), "\(try reread(a))")
  try at(a, 4, .indent(-1)); check("once more: one level back", try kinds(a) == ["2/1", "0/1", "2/3"]); try at(a, 4, .indent(-1)); try at(a, 4, .indent(-1)); check("no further than the edge", try kinds(a) == ["2/1", "0/0", "2/3"] && left(a, 4) == 0)
  try at(a, 4, .indent(1)); check("without a list Tab is a tab", try kinds(a)[1] == "0/0"); try at(a, 8, .bare); try at(a, 8, .list(1)); check("a list again where it stood", try kinds(a)[2] == "1/3"); try at(a, 8, .list(0)); check("No list takes the level too", try kinds(a)[2] == "0/0")

  // A number that was typed belongs to its own paragraph.
  let b = try word("intro\nfirst\nsecond", 100); try at(b, 6, .list(1)); try at(b, 6, .listFrom(3)); try at(b, 12, .list(1)); check("a list from 3 below other words", try reread(b).1 == ["", "3.", "4."], "\(try reread(b))")

  print("typingtest: \(ok) checks passed, \(bad) failed"); return bad == 0
}
