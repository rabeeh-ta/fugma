import Foundation
import CoreGraphics
import FigCodec

/// figtool folder wraptest : layers that go on in a new column when a frame that runs down is full.
func wrapTest(_ dir: URL) throws -> Bool {
  let b = try LayoutBench(dir, "wrap"), s = b.s; func check(_ w: String, _ q: Bool, _ more: @autoclosure () -> String = "") { b.check(w, q, more()) }
  func at(_ n: Node, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat? = nil, _ h: CGFloat? = nil) -> Bool { let t = n.p.transform!, z = n.p.size!; return abs(t.tx - x) < 0.01 && abs(t.ty - y) < 0.01 && abs(z.width - (w ?? z.width)) < 0.01 && abs(z.height - (h ?? z.height)) < 0.01 }
  func say(_ l: [Node]) -> String { l.map { "\($0.p.name!) \($0.p.transform!.tx),\($0.p.transform!.ty) \($0.p.size!.width)x\($0.p.size!.height)" }.joined(separator: " | ") }
  // 200 high with 20 around: room for 160. Heights 50, 60, 70, 40, 40: two and two and one.
  var k: [Node] = []; for (i, z) in [(40, 50), (60, 60), (30, 70), (50, 40), (20, 40)].enumerated() { k.append(try b.box("\("ABCDE".map(String.init)[i])", CGFloat(z.0), CGFloat(z.1), x: CGFloat(i) * 80)) }
  let f = try b.frame("Frame", 400, 200, way: 2, k); try b.set(f, .align(main: 0, cross: 0)); check("one column first", at(k[4], 20, 20 + 220 + 40), say(k))
  try b.whole("wrap") { try s.change([(f, [.flow(.wrap(true))])]) }; check("two in the first column", at(k[0], 20, 20) && at(k[1], 20, 80), say(k)); check("two in the second", at(k[2], 90, 20) && at(k[3], 90, 100), say(k)); check("the last stands alone", at(k[4], 150, 20), say(k)); check("in order", b.tidy(b.p))
  try b.saved("wrapped"); try b.again { _, q in let n = q.children.first { $0.p.name == "Frame" }!; check("the file says so", n.p.flow?.wrap == true && n.p.stack == 2 && n.rowGap == 10) }
  // Both gaps
  try b.whole("a wider gap between columns") { try s.change([(f, [.flow(.crossGap(30))])]) }; check("columns further apart", at(k[2], 110, 20) && at(k[4], 190, 20) && at(k[1], 20, 80), say(k))
  try b.whole("a smaller gap between layers") { try s.change([(f, [.flow(.gap(0))])]) }; check("three fit now", at(k[1], 20, 70) && at(k[2], 110, 20) && at(k[3], 110, 90) && at(k[4], 110, 130), say(k)); try b.set(f, .gap(10), .crossGap(10))
  // Alignment across a column, down it, and the columns in the frame
  try b.whole("in the middle") { try s.change([(f, [.flow(.align(main: 1, cross: 1))])]) }; check("columns are centered as one", at(k[1], 125, 100) && at(k[0], 135, 40), say(k)); try b.set(f, .align(main: 2, cross: 2)); check("at the end", at(k[4], 360, 140) && at(k[1], 380 - 20 - 10 - 50 - 10 - 60, 120), say(k)); try b.set(f, .align(main: 0, cross: 0))
  try b.whole("automatic gap") { try s.change([(f, [.flow(.between(true))])]) }; check("top and bottom", at(k[0], 20, 20) && at(k[1], 20, 120) && at(k[2], 90, 20), say(k)); try b.set(f, .between(false)); try b.set(f, .lines(spread: true)); check("columns shared out", at(k[0], 20, 20) && at(k[4], 360, 20), say(k)); try b.set(f, .lines(spread: false))
  // Sizes
  try b.whole("as wide as its columns") { try s.change([(f, [.flow(.size(0, .hug))])]) }; check("20 around 60, 50 and 20", abs(f.p.size!.width - 190) < 0.01, "\(f.p.size!)"); try b.whole("higher") { try s.change([(f, [.resize(CGSize(width: 190, height: 400))])]) }; check("one column, narrower", abs(f.p.size!.width - 100) < 0.01 && at(k[4], 20, 20 + 220 + 40), "\(f.p.size!) " + say(k)); _ = try s.change([(f, [.resize(CGSize(width: 100, height: 200))])]); check("three again", abs(f.p.size!.width - 190) < 0.01 && at(k[4], 150, 20), "\(f.p.size!) " + say(k))
  try b.whole("as high as its layers") { try s.change([(f, [.flow(.size(1, .hug))])]) }; check("never wraps", abs(f.p.size!.height - 340) < 0.01 && at(k[4], 20, 280), "\(f.p.size!) " + say(k)); try b.whole("with a largest height") { try s.change([(f, [.flow(.limits(1, least: nil, most: 200))])]) }; check("wraps there", at(k[2], 90, 20) && f.p.size!.height <= 200.01, "\(f.p.size!) " + say(k))
  try b.set(f, .limits(1, least: nil, most: 0), .size(1, .fixed)); _ = try s.change([(f, [.resize(CGSize(width: f.p.size!.width, height: 200))])])
  // Layers that fill
  try b.whole("fills its column") { try s.change([(k[0], [.flow(.size(0, .fill))])]) }; check("as wide as the widest beside it", at(k[0], 20, 20, 60, 50), say(k)); try b.set(f, .size(0, .fixed)); _ = try s.change([(f, [.resize(CGSize(width: 400, height: 200))])])
  try b.whole("fills down") { try s.change([(k[4], [.flow(.size(1, .fill))])]) }; check("takes what is left in its column", at(k[4], 90, 150, 20, 30) && b.tidy(b.p), say(k)); try b.set(k[4], .size(1, .fixed)); _ = try s.change([(k[4], [.resize(CGSize(width: 20, height: 40))])])
  try b.set(k[0], .size(0, .fixed)); _ = try s.change([(k[0], [.resize(CGSize(width: 40, height: 50))])])
  // Hidden, by hand, larger than the frame
  try b.whole("one hidden") { try s.change([(k[1], [.visible(false)])]) }; check("the others move up", at(k[2], 20, 80), say(k)); _ = try s.change([(k[1], [.visible(true)])]); try b.whole("one placed by hand") { try s.change([(k[1], [.flow(.absolute(true))])]) }; check("the same", at(k[2], 20, 80), say(k)); try b.set(k[1], .absolute(false))
  try b.whole("higher than the frame") { try s.change([(k[1], [.resize(CGSize(width: 60, height: 300))])]) }; check("a column of its own", at(k[1], 70, 20) && at(k[2], 140, 20), say(k)); _ = try s.change([(k[1], [.resize(CGSize(width: 60, height: 60))])])
  // The place for a drop is in the nearest column
  let o = f.pageFrame.origin, drop = s.spot(in: f, at: CGPoint(x: o.x + 100, y: o.y + 95), moving: []); check("between the two of the second column", drop?.index == 3, "\(String(describing: drop))"); try b.whole("dropped there") { try s.drop([k[4]], into: f, at: drop!.index, by: .zero, copy: false).0 }; check("it stands between them", f.children.map { $0.p.name! } == ["A", "B", "C", "E", "D"] && at(k[4], 90, 100) , say(k))
  // Across and back keeps wrapping
  try b.whole("across") { try s.change([(f, [.flow(.direction(1))])]) }; check("still wraps", f.p.flow?.wrap == true && f.p.stack == 1); _ = try s.change([(f, [.resize(CGSize(width: 160, height: 300))])]); check("in rows", at(k[1], 70, 20) && k[2].p.transform!.ty > 60, say(k)); try b.whole("down") { try s.change([(f, [.flow(.direction(2))])]) }; check("and here", f.p.flow?.wrap == true && b.tidy(b.p)); try b.whole("off") { try s.change([(f, [.flow(.wrap(false))])]) }; check("one column", Set(f.children.map { $0.p.transform!.tx }) == [20], say(k)); try b.set(f, .wrap(true))
  // Turned, in a frame that hugs, and a copy
  _ = try s.change([(f, [.resize(CGSize(width: 200, height: 200))])]); try b.set(f, .size(0, .hug)); let w = f.p.size!.width, side = try b.box("Side", 30, 30), out = try b.frame("Out", 500, 300, x: 900, way: 1, [f, side]); try b.set(out, .size(0, .hug), .size(1, .hug)); check("the frame around it is as large as it", abs(out.p.size!.width - (w + 30 + 50)) < 0.01, "\(out.p.size!) \(w)")
  try b.whole("less high") { try s.change([(f, [.resize(CGSize(width: w, height: 130))])]) }; check("more columns push the frame wider", f.p.size!.width > w && abs(out.p.size!.width - (f.p.size!.width + 80)) < 0.01 && b.tidy(b.p), "\(out.p.size!) \(f.p.size!)")
  try b.set(out, .size(0, .fixed)); try b.whole("fills the frame around it") { try s.change([(f, [.flow(.size(1, .fixed)), .flow(.size(0, .fill))])]) }; try b.saved("all of it"); check("in order at the end", b.tidy(b.p))
  let (_, main) = try s.makeComponent([out]), copy = try s.duplicate([main], by: CGPoint(x: 0, y: 700)).1[0]; try b.whole("a gap in a copy") { try s.change([(copy.children[0], [.flow(.gap(2))])]) }; let c = copy.children[0], y = c.children.map { $0.p.transform!.ty }; check("still in columns", c.p.flow?.wrap == true && Set(c.children.map { $0.p.transform!.tx }).count > 1, "\(y)")
  let code = try s.specs(f).stack; check("the code says so", code?.wraps == true && code?.axis == 2)
  return b.end("wrapping") }
