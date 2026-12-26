import Foundation
import CoreGraphics
import FigCodec

/// figtool folder lessontest : what Figma's beginner course says happens, step by step (help pages 30974070391191 to 31010011820311).
func lessonTest(_ dir: URL) throws -> Bool {
  let b = try LayoutBench(dir, "lesson"), s = b.s, p = b.p; func names(_ l: [Node]) -> [String] { l.map { $0.p.name ?? "" } }
  // "Figma will automatically name the new frames Shape 2, Shape 3, and so on"
  let shape = try b.box("Shape 1", 100, 80, "FRAME"); var last = shape, got: [String] = []
  for k in 1...3 { let (st, l) = try s.duplicate([last], by: CGPoint(x: 120, y: 0)); last = l[0]; got += names(l); if k == 3 { _ = s.revert(st, b.g.archive); b.check("undone", names(p.children).filter { $0.hasPrefix("Shape") } == ["Shape 1", "Shape 2", "Shape 3"], "\(names(p.children))"); _ = try s.duplicate([p.children.last!], by: CGPoint(x: 120, y: 0)) } }
  b.check("each copy counts on", got == ["Shape 2", "Shape 3", "Shape 4"], "\(got)"); let two = try s.duplicate([shape, last], by: CGPoint(x: 0, y: 200)).1; b.check("several at once", Set(names(two)).count == 2 && names(two).allSatisfy { $0 == "Shape 5" || $0 == "Shape 6" }, "\(names(two))")
  let plain = try b.box("Hero", 50, 50, x: 0, y: 500), copy = try s.duplicate([plain], by: CGPoint(x: 60, y: 0)).1[0]; b.check("a name without a number stays", copy.p.name == "Hero")
  let main = try s.makeComponent([b.box("Dot 1", 20, 20, x: 0, y: 700, "FRAME")]).1, one = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 100, y: 710)).1; b.check("an instance keeps the name of its component", try s.duplicate([one], by: CGPoint(x: 40, y: 0)).1[0].p.name == one.p.name)
  // "Since our layers were already arranged into multiple rows, Figma automatically set the Direction to Wrap"
  var skills: [Node] = []; for (i, r) in [(0, 0, 90), (100, 0, 40), (160, 0, 90), (260, 0, 40), (0, 60, 90), (100, 60, 40), (160, 60, 90), (260, 60, 40)].enumerated() { skills.append(try b.box("Skill \(i)", CGFloat(r.2), 40, x: 1000 + CGFloat(r.0), y: CGFloat(r.1))) }
  let was = skills.map(\.pageFrame), (st, list) = try s.autoLayout([skills[3], skills[0], skills[6], skills[1], skills[2], skills[5], skills[4], skills[7]])
  b.check("rows become a wrapping frame", list.p.stack == 1 && list.p.flow?.wrap == true, "\(list.p.stack ?? 0) \(String(describing: list.p.flow?.wrap))"); b.check("in the order they are read", names(list.children) == (0..<8).map { "Skill \($0)" }, "\(names(list.children))")
  b.check("everything stays where it was", zip(list.children, was).allSatisfy { abs($0.pageFrame.minX - $1.minX) < 11 && abs($0.pageFrame.minY - $1.minY) < 1 }, "\(list.children.map(\.pageFrame))"); b.check("the gaps", list.p.gap == 20 || list.p.gap == 10, "\(list.p.gap ?? -1)"); b.check("between the rows", list.p.flow?.crossGap == 20, "\(list.p.flow?.crossGap ?? -1)")
  b.check("a frame of auto layout doesn't clip", list.p.noClip == true); _ = try s.change([(list, [.flow(.direction(2))])]); b.check("down there is nothing to wrap", list.p.flow?.wrap != true && list.p.stack == 2); _ = st
  let column = try s.autoLayout([b.box("A", 80, 20, x: 2000, y: 0), b.box("B", 80, 20, x: 2000, y: 30), b.box("C", 80, 20, x: 2000, y: 60)]).1; b.check("a column stays one", column.p.stack == 2 && column.p.flow?.wrap != true); let row = try s.autoLayout([b.box("D", 30, 20, x: 2200, y: 0), b.box("E", 30, 20, x: 2240, y: 4), b.box("F", 30, 20, x: 2280, y: 0)]).1; b.check("and so does a row", row.p.stack == 1 && row.p.flow?.wrap != true)
  // "You can't apply boolean operations to container elements like sections or frames"
  let ring = try b.box("Ring", 40, 40, x: 2400), holder = try b.box("Holder", 60, 60, x: 2420, "FRAME"); b.refused("no union with a frame") { _ = try s.combine([ring, holder], .union) }
  // The names Figma writes
  if Fonts.has("Inter", "Semi Bold") { let l = Fonts.styles("Inter").map(\.name); b.check("Inter says Semi Bold", l.contains("Semi Bold") && !l.contains("SemiBold"), "\(l)"); b.check("found by either name", Fonts.has("Inter", "SemiBold") && Fonts.nearest("Inter", to: "SemiBold", of: "Poppins") == "Semi Bold") }
  if Fonts.has("Poppins", "SemiBold") { b.check("Poppins says SemiBold", Fonts.styles("Poppins").map(\.name).contains("SemiBold")) }
  return b.end("lessontest") }
