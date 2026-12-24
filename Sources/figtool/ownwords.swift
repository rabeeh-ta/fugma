import Foundation
import CoreGraphics
import FigCodec

/// figtool folder ownwords : a component's text changes, and copies of it with words of their own have to stay as they are, or only take over the new look of the letters.
func ownWords(_ dir: URL) throws -> Bool {
  var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("own.fig"), v = dir.appendingPathComponent("own-out.fig"); defer { try? fm.removeItem(at: u); try? fm.removeItem(at: v) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p
  func look(_ n: Node) -> String { let z = n.p.size ?? .zero, t = n.p.transform ?? .identity; return String(format: "%@ %@ %.1f,%.1f %.1fx%.1f\n", n.p.type ?? "", n.p.text ?? "", t.tx, t.ty, z.width, z.height) + n.children.map(look).joined() }
  func text(_ n: Node) -> Node { n.p.type == "TEXT" ? n : n.children.lazy.map(text).first { $0.p.type == "TEXT" } ?? n }
  func wide(_ n: Node) -> CGFloat { n.p.size?.width ?? -1 }
  func type(_ t: Node, _ w: String) throws -> Step { try s.changeText(t) { s in var m = try s.textModel(t); m.replace(0..<m.chars.count, with: w, style: m.ids.first ?? 0); try s.write(t, m) } }
  func larger(_ t: Node, _ z: CGFloat) throws -> Step { try s.changeText(t) { s in var m = try s.textModel(t); try s.restyle(&m, nil, .size(z)); try s.write(t, m) } }
  var y: CGFloat = 0, ends: [(Int, String)] = []
  // The component fits its words, has a set width with them in the middle, or is a copy inside another component.
  for kind in ["fits", "set width", "inside another"] {
    y += 400; var m = TextModel(), t: Node!, dot: Node!; m.base.size = 14; m.autoSize = 1; m.replace(0..<0, with: "2112", style: 0)
    _ = try s.recorded { t = try s.createText(m, in: p, at: CGPoint(x: 0, y: y)); dot = try s.create("ELLIPSE", name: "Dot", in: p, frame: CGRect(x: 100, y: y, width: 10, height: 10)) }
    let main = try s.makeComponent([try s.autoLayout([t, dot]).1]).1; if kind == "set width" { _ = try s.change([(main, [.flow(.size(0, .fixed)), .flow(.align(main: 1, cross: 1))])]); _ = try s.change([(main, [.resize(CGSize(width: 300, height: 40))])]) }
    let outer = kind == "inside another" ? try s.makeComponent([try s.autoLayout([try s.duplicate([main], by: CGPoint(x: 0, y: 80)).1[0]]).1]).1 : main
    func copy(_ x: CGFloat, _ w: String?) throws -> Node { let c = try s.duplicate([outer], by: CGPoint(x: x, y: 160)).1[0]; if let w { _ = try type(text(c), w) }; return c }
    let same = try copy(400, "1221"), other = try copy(800, "A few more words"), plain = try copy(1200, nil); check(kind + ": as wide as the component's words", abs(wide(text(same)) - wide(text(main))) < 0.001, "\(wide(text(same))) \(wide(text(main)))")
    let was = [same, other, plain].map(look), small = [same, other].map { wide(text($0)) }
    func written(_ w: String) throws { for (c, n) in [(same, "same width"), (other, "another width"), (plain, "no words of its own")] { let a = look(c), b = look(try s.layer(c.index)); check("\(kind), \(w), \(n): as written", a == b, a + "---\n" + b); check("\(kind), \(w), \(n): in order", s.arranges(c), a) } }
    let st = try type(t, "Something much longer"); check(kind + ": same width, new words in the component: stays", look(same) == was[0], look(same) + "---\n" + was[0]); check(kind + ": another width, new words: stays", look(other) == was[1], look(other) + "---\n" + was[1]); check(kind + ": without its own: follows", text(plain).p.text == "Something much longer" && abs(wide(text(plain)) - wide(t)) < 0.02, look(plain)); try written("new words")
    let back = s.revert(st, g.archive); check(kind + ": undone", [same, other, plain].map(look) == was); _ = s.revert(back, g.archive); check(kind + ": done again", look(same) == was[0])
    let big = try larger(t, 28); for (c, w, n) in [(same, small[0], "same width"), (other, small[1], "another width")] { check("\(kind), \(n): larger letters reach it", abs(wide(text(c)) - w * 2) < 1.5, "\(wide(text(c))) from \(w)") }; try written("larger letters"); let two = [same, other, plain].map(look), un = s.revert(big, g.archive); check(kind + ": letters undone", look(same) == was[0] && look(other) == was[1]); _ = s.revert(un, g.archive); check(kind + ": letters done again", [same, other, plain].map(look) == two)
    ends += [same, other, plain].map { ($0.index, look($0)) } }
  try s.export(from: g.archive, to: v); let e = try Engine(v); defer { e.stop() }
  for (i, l) in ends { guard let q = try e.scene.lookUp(s.id(try s.layer(i)))?.node else { check("still there", false); continue }; check("the same after opening", look(q) == l, look(q) + "---\n" + l) }
  print(bad == 0 ? "PASS" : "FAIL", "checks passed:", ok, "failed:", bad); return bad == 0
}
