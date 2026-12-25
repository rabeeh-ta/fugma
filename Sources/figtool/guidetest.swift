import Foundation
import CoreGraphics
import FigCodec

/// figtool folder guidetest : layers in a frame with stretching layout guides follow the column or row they stand in.
func guideTest(_ dir: URL) throws -> Bool {
  let b = try LayoutBench(dir, "guides"), s = b.s; func check(_ w: String, _ q: Bool, _ more: @autoclosure () -> String = "") { b.check(w, q, more()) }
  func at(_ n: Node, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Bool { let t = n.p.transform!, z = n.p.size!; return abs(t.tx - x) < 0.01 && abs(t.ty - y) < 0.01 && abs(z.width - w) < 0.01 && abs(z.height - h) < 0.01 }
  func say(_ n: Node) -> String { [n.p.transform!.tx, n.p.transform!.ty, n.p.size!.width, n.p.size!.height].map { String(format: "%.2f", $0) }.joined(separator: " ") }
  // Four columns of 85, 20 apart, 0 at the sides: 0-85, 105-190, 210-295, 315-400. At 800 wide each is 185, from 0, 205, 410 and 615.
  let f = try b.box("Frame", 400, 200, "FRAME"); var kids: [Node] = []; let hold = [0, 2, 1, 3, 4]
  for (i, h) in hold.enumerated() { let k = try s.create("RECTANGLE", name: "\(i)", in: f, frame: CGRect(x: 115, y: CGFloat(i) * 40, width: 40, height: 30)); _ = k; kids.append(f.children.last!); _ = try s.change([(kids[i], [.flow(.hold(across: h, down: nil))])]) }
  func wide(_ w: CGFloat, _ h: CGFloat = 200) throws -> Step { try s.change([(f, [.resize(CGSize(width: w, height: h))])]) }
  let plain = try wide(800); check("without a guide they follow the frame", at(kids[0], 115, 0, 40, 30) && at(kids[1], 515, 40, 40, 30) && at(kids[2], 315, 80, 40, 30) && at(kids[3], 115, 120, 440, 30) && at(kids[4], 230, 160, 80, 30), kids.map(say).joined(separator: " | ")); _ = s.revert(plain, b.g.archive)
  var g = LayoutGrid(.columns); g.count = 4; g.gutter = 20; g.offset = 0; _ = try s.change(grids: f, .add(g))
  try b.whole("wider with four columns") { try wide(800) }; check("left stays 10 from its column", at(kids[0], 215, 0, 40, 30), say(kids[0])); check("right stays 35 from its end", at(kids[1], 205 + 185 - 75, 40, 40, 30), say(kids[1])); check("center keeps its place about the middle", at(kids[2], 205 + 92.5 - 32.5, 80, 40, 30), say(kids[2]))
  check("left and right gets wider", at(kids[3], 215, 120, 140, 30), say(kids[3])); check("scale grows with the column", at(kids[4], 205 + 10 * 185 / 85, 160, 40 * 185 / 85, 30), say(kids[4])); try b.whole("back again") { try wide(400) }; check("as before", at(kids[0], 115, 0, 40, 30) && at(kids[3], 115, 120, 40, 30) && at(kids[4], 115, 160, 40, 30), kids.map(say).joined(separator: " | "))
  // Over two columns, and between two
  _ = try s.change([(kids[3], [.move(CGPoint(x: 105, y: 120)), .resize(CGSize(width: 190, height: 30))]), (kids[0], [.move(CGPoint(x: 196, y: 0)), .resize(CGSize(width: 4, height: 30))])]); try b.whole("wider again") { try wide(800) }; check("from the start of the first to the end of the last", at(kids[3], 205, 120, 390, 30), say(kids[3])); check("in the gutter the nearest one", at(kids[0], 205 + 91, 0, 4, 30), say(kids[0])); _ = try wide(400)
  // Fixed guides change nothing
  g.fit = .start; g.size = 85; _ = try s.change(grids: f, .set(0, g)); let fixed = try wide(800); check("a guide of a set size leaves it to the frame", at(kids[1], 515, 40, 40, 30), say(kids[1])); _ = s.revert(fixed, b.g.archive)
  // Rows, and a margin
  g.fit = .stretch; g.offset = 10; g.count = 2; g.gutter = 0; var r = LayoutGrid(.rows); r.count = 2; r.gutter = 20; r.offset = 0; _ = try s.change(grids: f, .set(0, g)); _ = try s.change(grids: f, .add(r)); _ = try s.change([(kids[1], [.move(CGPoint(x: 200, y: 120)), .flow(.hold(across: 0, down: 2))])])
  try b.whole("both ways") { try wide(600, 400) }; check("columns of 290, rows of 190", at(kids[1], 300, 400 - 50 - 30, 40, 30), say(kids[1])); try b.saved("guides")
  // Limits, layers placed by hand in auto layout, a frame in a frame
  _ = try wide(400); try b.set(kids[3], .limits(0, least: nil, most: 200)); _ = try wide(800); check("a largest size holds", kids[3].p.size!.width <= 200, say(kids[3])); _ = try wide(400)
  let a = try b.box("A", 40, 40), c = try b.box("C", 40, 40, x: 60), stack = try b.frame("Stack", 400, 100, y: 500, way: 1, [a, c]); try b.set(c, .absolute(true)); _ = try s.change([(c, [.move(CGPoint(x: 330, y: 10)), .flow(.hold(across: 0, down: nil))])]); var h = LayoutGrid(.columns); h.count = 2; h.gutter = 0; h.offset = 0; _ = try s.change(grids: stack, .add(h))
  try b.whole("in auto layout") { try s.change([(stack, [.resize(CGSize(width: 600, height: 100))])]) }; check("a layer placed by hand follows its column", at(c, 430, 10, 40, 40), say(c)); check("the others the flow", at(a, 20, 20, 40, 40)); check("in order", b.tidy(b.p))
  // A copy of a component that is resized
  let (_, main) = try s.makeComponent([f]), copy = try s.duplicate([main], by: CGPoint(x: 0, y: 700)).1[0]; try b.whole("a copy") { try s.change([(copy, [.resize(CGSize(width: 800, height: 200))])]) }; let same = try wide2(s, main); check("as the component would", copy.children.map(say) == same, copy.children.map(say).joined(separator: " | ") + "\n" + same.joined(separator: " | "))
  func wide2(_ s: Scene, _ n: Node) throws -> [String] { let st = try s.change([(n, [.resize(CGSize(width: 800, height: 200))])]); defer { _ = s.revert(st, b.g.archive) }; return n.children.map(say) }
  return b.end("guides") }
