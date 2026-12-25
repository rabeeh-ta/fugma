import Foundation
import CoreGraphics
import FigCodec

/// figtool folder flextest : the newer rules for arranging layers, the older ones, and going from one to the other.
func flexTest(_ dir: URL) throws -> Bool {
  let b = try LayoutBench(dir, "flex"), s = b.s; func check(_ w: String, _ q: Bool, _ more: @autoclosure () -> String = "") { b.check(w, q, more()) }
  func at(_ n: Node, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Bool { let t = n.p.transform!, z = n.p.size!; return abs(t.tx - x) < 0.01 && abs(t.ty - y) < 0.01 && abs(z.width - w) < 0.01 && abs(z.height - h) < 0.01 }
  func size(_ n: Node, _ w: CGFloat, _ h: CGFloat) -> Bool { abs(n.p.size!.width - w) < 0.01 && abs(n.p.size!.height - h) < 0.01 }
  func look(_ n: Node) -> String { b.look(n) }
  func stroke(_ n: Node, _ w: CGFloat, _ side: Int) throws { _ = try s.change([(n, (n.p.strokes?.isEmpty == false ? [] : [.paint(.strokes, .add)]) + [.strokeWeight(w), .look(.side(side))])]) }
  func wide(_ n: Node, _ w: CGFloat) throws { _ = try s.change([(n, [.resize(CGSize(width: w, height: n.p.size!.height))])]) }

  // A frame that starts to arrange its layers has the newer rules and counts its strokes. Nothing moves.
  let a = try b.box("A", 40, 40), c = try b.box("B", 40, 40), f = try b.box("Start", 120, 60, "FRAME"); _ = try s.move([a, c], into: f, at: 0); _ = try s.change([(a, [.move(CGPoint(x: 10, y: 10))]), (c, [.move(CGPoint(x: 70, y: 10))])]); try stroke(f, 4, 1)
  try b.whole("auto layout on a frame with a stroke inside") { try s.autoLayout([f]).0 }; check("nothing moved", at(a, 10, 10, 40, 40) && at(c, 70, 10, 40, 40) && size(f, 120, 60) && f.pads == [6, 6, 6, 6] && f.newLayout && f.p.flow?.borders == true, look(f)); try b.saved("start")
  do { let l = try s.fields(f.index, ["stackLayoutVersion", "bordersTakeSpace"]); check("its record", "\(l)".contains("1") && "\(l)".contains("true") && l.count == 2, "\(l)") }
  // Only strokes inside count, and only when the frame says so
  try b.set(f, .size(0, .hug), .size(1, .hug)); check("hugs with the stroke", size(f, 120, 60)); try stroke(f, 4, 0); check("a stroke on the edge takes no room", size(f, 112, 52) && at(a, 6, 6, 40, 40), look(f)); try stroke(f, 4, 2); check("nor does one outside", size(f, 112, 52)); try stroke(f, 4, 1); try b.set(f, .borders(false)); check("nor one that doesn't count", size(f, 112, 52)); try b.set(f, .borders(true)); check("counted again", size(f, 120, 60))
  try b.set(f, .newer(false)); check("older rules: the same inside", size(f, 120, 60)); try stroke(f, 4, 0); check("older rules: half of one on the edge", size(f, 116, 56), look(f)); try b.set(f, .newer(true)); check("newer again", size(f, 112, 52)); try b.saved("strokes")

  // The padding always has its room
  let k = try b.box("K", 10, 10), g = try b.frame("Pads", 200, 60, x: 300, way: 1, pad: 10, [k]); try b.set(g, .size(0, .fixed), .size(1, .fixed), .align(main: 0, cross: 0)); try wide(g, 50); check("small enough", size(g, 50, 60), look(g))
  let i = try b.frame("Around", 100, 100, x: 300, y: 200, way: 1, pad: 0, [g]); try b.set(i, .size(0, .hug), .size(1, .hug)); try b.whole("more padding") { try s.change([(g, [.flow(.pads([30, nil, 30, nil]))])]) }; check("no smaller than its padding", size(g, 60, 60) && size(i, 60, 60), look(i))
  try b.whole("smaller by hand") { try s.change([(g, [.resize(CGSize(width: 35, height: 20))])]) }; check("stops there", size(g, 60, 20), look(g)); check("asked for", s.allowed(g, CGSize(width: 5, height: 5)) == CGSize(width: 60, height: 20)); try b.set(g, .limits(0, least: nil, most: 40)); check("over a largest size", size(g, 60, 20), look(g)); try b.set(g, .size(0, .hug)); check("also as large as its layers", size(g, 60, 20), look(g)); try stroke(g, 10, 1); check("and the stroke", size(g, 80, 40), look(g)); try b.saved("padding")
  try b.set(g, .newer(false)); check("older rules: the largest size wins", abs(g.p.size!.width - 40) < 0.01, look(g)); try b.set(g, .newer(true)); check("back", size(g, 80, 40)); let gr = try b.box("Grid", 30, 30, x: 700, "FRAME"); try b.set(gr, .grid); try b.set(gr, .pads([20, 20, 20, 20])); check("a grid too", size(gr, 40, 40), look(gr))

  // The setting is only about the frame itself
  var line: Node!; _ = try s.recorded { line = try s.createLine(in: b.p, from: CGPoint(x: 0, y: 500), to: CGPoint(x: 50, y: 500), end: .none) }; _ = try s.change([(line, [.strokeWeight(6)])]); let l2 = try b.box("L", 20, 20, y: 520), rows = try b.frame("Rows", 100, 100, y: 480, way: 2, pad: 10, [line, l2]); try b.set(rows, .align(main: 0, cross: 0), .gap(10), .size(1, .hug), .borders(true))
  check("a line in it has no height", abs(l2.p.transform!.ty - 20) < 0.01 && abs(rows.p.size!.height - 50) < 0.01, look(rows)); try b.set(rows, .newer(false)); check("older rules: it has", abs(l2.p.transform!.ty - 26) < 0.01, look(rows))

  // Filling layers share what is left without their own padding and strokes
  let x = try b.frame("X", 100, 40, way: 1, pad: 10, [try b.box("x", 5, 5)]), y = try b.frame("Y", 100, 40, x: 200, way: 1, pad: 10, [try b.box("y", 5, 5)]); try stroke(y, 20, 1); let pair = try b.frame("Pair", 310, 60, y: 700, way: 1, pad: 0, [x, y]); try b.set(pair, .gap(10), .align(main: 0, cross: 0), .size(0, .fixed)); try wide(pair, 310)
  try b.set(x, .size(0, .fill)); try b.set(y, .size(0, .fill)); check("the same room inside", size(x, 130, x.p.size!.height) && size(y, 170, y.p.size!.height), look(pair)); try b.set(y, .borders(false)); check("also with a stroke that takes no room", abs(x.p.size!.width - 130) < 0.01 && abs(y.p.size!.width - 170) < 0.01, look(pair)); try b.set(y, .borders(true)); try b.set(pair, .newer(false)); check("older rules: the same size", abs(x.p.size!.width - 150) < 0.01, look(pair)); try b.set(pair, .newer(true)); try b.saved("shared")

  // An automatic gap
  let p1 = try b.box("P", 80, 20, y: 900), p2 = try b.box("Q", 80, 20, x: 100, y: 900), auto = try b.frame("Auto", 200, 40, y: 900, way: 1, pad: 10, [p1, p2]); try b.set(auto, .align(main: 0, cross: 0), .between(true), .size(0, .fixed)); try wide(auto, 140); check("never over each other", at(p1, 10, 10, 80, 20) && at(p2, 90, 10, 80, 20), look(auto)); try b.set(auto, .newer(false)); check("older rules: they overlap", at(p2, 50, 10, 80, 20), look(auto))
  _ = try s.delete([p2]); check("older rules: one stands in the middle", at(p1, 30, 10, 80, 20), look(auto)); try b.set(auto, .newer(true)); check("one stands at the start", at(p1, 10, 10, 80, 20), look(auto)); try b.set(auto, .auto(.around)); check("around: in the middle", at(p1, 30, 10, 80, 20), look(auto)); try b.set(auto, .auto(.between)); try b.saved("gap")

  // Many at once, with a component and its copy
  try b.set(auto, .newer(false)); let (_, main) = try s.makeComponent([auto]), copy = try s.duplicate([main], by: CGPoint(x: 300, y: 0)).1[0]; try b.set(pair, .newer(false)); try b.set(x, .newer(false)); let rest = b.p.children.filter { ![rows, pair, main].map(\.index).contains($0.index) }.map(look)
  b.refused("a copy") { _ = try s.change([(copy, [.flow(.newer(true))])]) }; check("the copy has the older rules", !copy.newLayout && !s.canSwitchLayout(copy) && s.canSwitchLayout(main))
  check("found", Set(try s.oldLayouts(in: [b.p]).map(\.index)) == Set([rows, pair, x, main].map(\.index))); check("found in one", try s.oldLayouts(in: [pair]).map(\.index) == [pair.index, x.index])
  var told: Scene.Updated!; try b.whole("a selection") { let (st, u) = try s.updateLayout([pair]); told = u; return st }; check("two frames, and both get another look", told.frames == 2 && Set(told.changed.map(\.node.index)) == Set([pair.index, x.index]), "\(told.changed.map(\.node.p.name))"); _ = s.revert(try s.updateLayout([rows]).0, b.g.archive)
  try b.whole("the page") { let (st, u) = try s.updateLayout([b.p]); told = u; return st }; check("the others", told.frames == 2 && Set(told.changed.map(\.node.index)) == Set([rows.index, main.index]), "\(told.changed.map(\.node.p.name))"); check("the copy follows", copy.newLayout && at(copy.children[0], 10, 10, 80, 20), look(copy)); check("nothing is left", try s.oldLayouts(in: [b.p]).isEmpty); b.refused("again") { _ = try s.updateLayout([b.p]) }
  check("the rest stays", b.p.children.filter { ![rows, pair, main].map(\.index).contains($0.index) && $0 !== copy }.map(look).allSatisfy(rest.contains)); check("in order", b.tidy(b.p)); try b.saved("updated")
  return b.end("layout versions") }

/// figtool file updatebig : gives every page the newer rules and takes it back. Only numbers are told.
func updateBig(_ from: URL) throws {
  let g = try Engine(from), s = g.scene; defer { g.stop() }
  for k in s.pages.indices { let p = try s.page(k); s.shown = p
    func off(_ l: [Node]) -> Int { l.filter { !Solver.agrees($0) }.count }; func places(_ l: [Node]) -> [CGRect] { l.flatMap { n in ([n] + n.children).map { k in CGRect(origin: CGPoint(x: k.p.transform?.tx ?? 0, y: k.p.transform?.ty ?? 0), size: k.p.size ?? .zero) } } }
    var t = Date(); func ms() -> Int { let v = Int(Date().timeIntervalSince(t) * 1000); t = Date(); return v }
    let l = try s.oldLayouts(in: [p]), find = ms(); guard !l.isEmpty else { print("page \(k + 1): none, found in \(find) ms"); continue }; let before = off(l), was = places(l); _ = ms()
    let (st, u) = try s.updateLayout([p]), done = ms(), after = off(l); _ = ms(); _ = s.revert(st, g.archive); let back = ms()
    print("page \(k + 1): \(u.frames) frames, found in \(find) ms, updated in \(done) ms, taken back in \(back) ms; look different \(u.changed.count), not in order before \(before), after \(after), left \(try s.oldLayouts(in: [p]).count - l.count), undone \(places(l) == was)") } }
