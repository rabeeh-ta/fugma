import Foundation
import CoreGraphics
import FigCodec

/// figtool folder limittest : what stops at its smallest or largest size, and what makes room for a text while it is typed.
func limitTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("limits.fig"), v = dir.appendingPathComponent("limits-out.fig"); defer { for x in [u, v] { try? fm.removeItem(at: x) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p
  func model(_ t: String) -> TextModel { var m = TextModel(); m.base.size = 14; m.autoSize = 1; m.replace(0..<0, with: t, style: 0); return m }
  func frame(_ name: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat = 300, _ h: CGFloat = 200) throws -> Node { var n: Node!; _ = try s.recorded { n = try s.create("FRAME", name: name, in: p, frame: CGRect(x: x, y: y, width: w, height: h)) }; return n }
  func text(_ t: String) throws -> Node { var n: Node!; _ = try s.recorded { n = try s.createText(model(t), in: p, at: CGPoint(x: 0, y: 900)) }; return n }
  func type(_ n: Node, _ t: String) throws -> Step { try s.changeText(n) { var m = try $0.textModel(n); m.replace(0..<m.chars.count, with: t, style: 0); try $0.write(n, m) } }
  func w(_ n: Node) -> CGFloat { n.p.size?.width ?? 0 }; func h(_ n: Node) -> CGFloat { n.p.size?.height ?? 0 }
  let long = "Words that go on for quite a while, much further than two hundred points"

  // A button that hugs its word, in a column that hugs the button, in a frame of a set size
  let page = try frame("Page", 0, 0, 800, 600), column = try frame("Column", 1000, 0), button = try frame("Button", 1000, 300), word = try text("Send"), other = try text("Other")
  _ = try s.change([(button, [.flow(.start)])]); _ = try s.move([word], into: button, at: 0); _ = try s.change([(button, [.flow(.size(0, .hug)), .flow(.size(1, .hug)), .flow(.pads([10, 10, 10, 10]))])])
  _ = try s.change([(column, [.flow(.start)])]); _ = try s.change([(column, [.flow(.direction(2))])]); _ = try s.move([button, other], into: column, at: 0); _ = try s.change([(column, [.flow(.size(0, .hug)), .flow(.size(1, .hug))])])
  check("hugs", button.sizing(0) == .hug && column.sizing(0) == .hug, "\(button.sizing(0)) \(column.sizing(0))")
  check("no limit, no line", !button.stopped(0) && !button.stopped(1) && button.limits(0).least == nil && button.limits(0).most == nil)
  check("the column makes room", word.stirs === column, word.stirs?.p.name ?? "nothing")
  _ = try s.move([column], into: page, at: 0); check("a plain frame takes no notice", word.stirs === column && column.stirs == nil, word.stirs?.p.name ?? "nothing")

  // Largest width
  _ = try s.change([(button, [.flow(.limits(0, least: nil, most: 200))])]); let was = w(button)
  check("far from the limit", !button.stopped(0) && was < 200, "\(was)"); check("the limit is read", button.limits(0).most == 200 && button.limits(0).least == nil && button.limits(1).most == nil)
  let a = try type(word, long); check("the button stops", abs(w(button) - 200) < 0.01 && button.stopped(0), "\(w(button))"); check("only across", !button.stopped(1)); check("the column has no limit", !column.stopped(0))
  _ = s.revert(a, g.archive); check("typing taken back", abs(w(button) - was) < 0.01 && !button.stopped(0), "\(w(button)) \(was)")
  // Tried again and again, as while typing: always from the same start
  for t in ["S", "Se", long, "Send it", ""] { let k = try type(word, t); _ = s.revert(k, g.archive) }; check("nothing is left of it", abs(w(button) - was) < 0.01 && word.p.name == "Send", "\(w(button)) \(w(column))")

  // Smallest width and height
  _ = try s.change([(button, [.flow(.limits(0, least: 150, most: nil)), .flow(.limits(1, least: 80, most: nil))])]); check("held open", abs(w(button) - 150) < 0.01 && button.stopped(0) && abs(h(button) - 80) < 0.01 && button.stopped(1), "\(w(button)) \(h(button))")
  let pad = try s.change([(button, [.flow(.pads([70, 10, 70, 10]))])]); check("padding pushes it off the smallest", w(button) > 150 && !button.stopped(0), "\(w(button))"); _ = s.revert(pad, g.archive)
  let far = try s.change([(button, [.flow(.pads([90, 10, 90, 10]))])]); check("padding runs into the largest", abs(w(button) - 200) < 0.01 && button.stopped(0), "\(w(button))"); _ = s.revert(far, g.archive)
  let more = try s.change([(button, [.flow(.pads([120, 10, 120, 10]))])]); check("but it always has its room", abs(w(button) - 240) < 0.01, "\(w(button))"); _ = s.revert(more, g.archive)

  // A set size at its limit is not stopped by its contents
  _ = try s.change([(button, [.flow(.size(0, .fixed)), .resize(CGSize(width: 200, height: 80))])]); check("a set width", abs(w(button) - 200) < 0.01 && !button.stopped(0), "\(w(button)) \(button.sizing(0))")
  let c = try type(word, long); check("typing doesn't change that", !button.stopped(0)); _ = s.revert(c, g.archive)
  // Limits count only in a frame that lines up its layers
  _ = try s.change([(button, [.flow(.size(0, .hug))])]); let flat = try frame("Plain", 0, 1200); check("a plain frame", !flat.takesLimits && button.takesLimits && word.takesLimits)
  _ = try s.change([(other, [.flow(.absolute(true))])]); check("a layer left out", !other.takesLimits && other.stirs == nil, other.stirs?.p.name ?? "")

  // A group takes the size of its text
  let one = try text("In a group"); var group: Node!; group = try s.group([one], frame: false).1; check("a group makes room", one.stirs === group, one.stirs?.p.name ?? "nothing"); let gw = w(group), k = try type(one, long); check("and grows", w(group) > gw + 50, "\(w(group)) \(gw)"); _ = s.revert(k, g.archive); check("and back", abs(w(group) - gw) < 0.01)

  // A set size goes as far as a new limit asks for, and one undo brings it back
  func size(_ n: Node) -> String { "\(Int(w(n).rounded()))x\(Int(h(n).rounded()))" }
  func lines(_ n: Node) throws { _ = try s.change([(n, [.flow(.start)])]); _ = try s.change([(n, [.flow(.direction(1)), .flow(.gap(10)), .flow(.pads([10, 10, 10, 10])), .flow(.size(0, .fixed)), .flow(.size(1, .fixed))])]) }
  func boxes(_ n: Node, _ k: Int) throws { _ = try s.recorded { for i in 0..<k { _ = try s.create("ROUNDED_RECTANGLE", name: "Box \(i)", in: n, frame: CGRect(x: 10 + CGFloat(i) * 50, y: 10, width: 40, height: 20)) } } }
  let set = try frame("Set", 2000, 0, 200, 100), next = try frame("Next", 2000, 400, 300, 50); for n in [set, next] { try boxes(n, 2); try lines(n) }
  func tried(_ name: String, _ want: String, _ l: [Node], _ e: Edit...) throws {
    let was = l.map(size).joined(separator: " "), before = s.doc.edits.filter { !$0.value.isEmpty }, st = try s.change(l.map { ($0, e) }), now = l.map(size).joined(separator: " "); check(name, now == want, "\(now), should be \(want)")
    try s.export(from: g.archive, to: v); let e2 = try Engine(v); defer { e2.stop() }; let q = try e2.scene.page(0); check(name + ", opened again", l.map { n in find(q, n.p.name ?? "").map(size) ?? "gone" }.joined(separator: " ") == now)
    let back = s.revert(st, g.archive); check(name + ", undone", l.map(size).joined(separator: " ") == was && s.doc.edits.filter { !$0.value.isEmpty } == before, l.map(size).joined(separator: " ")); _ = s.revert(back, g.archive); check(name + ", done again", l.map(size).joined(separator: " ") == now); _ = s.revert(st, g.archive) }
  func find(_ n: Node, _ name: String) -> Node? { n.p.name == name ? n : n.children.lazy.compactMap { find($0, name) }.first }
  try tried("a smallest height", "200x120", [set], .flow(.limits(1, least: 120, most: nil))); try tried("a largest width", "150x100", [set], .flow(.limits(0, least: nil, most: 150))); try tried("a limit it keeps already", "200x100", [set], .flow(.limits(0, least: 50, most: 400)))
  try tried("both sides", "300x150", [set], .flow(.limits(0, least: 300, most: nil)), .flow(.limits(1, least: 150, most: nil))); try tried("several frames", "250x100 300x50", [set, next], .flow(.limits(0, least: 250, most: nil))); try tried("no limits any more", "200x100", [set], .flow(.limits(0, least: 0, most: 0)))
  // Children: set, filling along the frame and across it, and what stands beside them
  let kid = set.children[0], twin = set.children[1]; _ = try s.change([(kid, [.rename("Kid")]), (twin, [.rename("Twin")])]); func least(_ v: CGFloat) -> Edit { .flow(.limits(0, least: v, most: nil)) }
  try tried("a child of a set size", "90x20", [kid], least(90)); do { let st = try s.change([(kid, [least(90)])]); check("the next one makes room", abs((twin.p.transform?.tx ?? 0) - 110) < 0.01, "\(twin.p.transform?.tx ?? 0)"); _ = s.revert(st, g.archive) }
  _ = try s.change([(kid, [.flow(.size(0, .fill))]), (twin, [.flow(.size(0, .fill))])]); check("two that fill", size(kid) == "85x20" && size(twin) == "85x20", size(kid) + " " + size(twin)); try tried("one that fills", "120x20", [kid], least(120)); do { let st = try s.change([(kid, [least(120)])]); check("the other has the rest", size(twin) == "50x20", size(twin)); _ = s.revert(st, g.archive) }
  try tried("a largest size of one that fills", "30x20", [kid], .flow(.limits(0, least: nil, most: 30))); _ = try s.change([(kid, [.flow(.size(1, .fill))])]); check("across", h(kid) == 80, size(kid)); try tried("a largest height across", "85x60", [kid], .flow(.limits(1, least: nil, most: 60)))
  // Instances: their own limit is their own size, and the component keeps its
  _ = try s.change([(next, [.rename("Main")])]); let main = try s.makeComponent([next]).1; let i1 = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 2600, y: 500)).1, i2 = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 2600, y: 700)).1; _ = try s.change([(i1, [.rename("First")]), (i2, [.rename("Second")]), (main, [.rename("Main")])])
  try tried("an instance", "350x50", [i1], least(350)); do { let st = try s.change([(i1, [least(350)])]); check("only that one", size(main) == "300x50" && size(i2) == "300x50", size(main) + " " + size(i2)); _ = s.revert(st, g.archive) }
  try tried("two instances", "350x50 350x50", [i1, i2], least(350)); do { let st = try s.change([(main, [least(350)])]); check("instances go with their component", [main, i1, i2].map(size) == ["350x50", "350x50", "350x50"], "\([main, i1, i2].map(size))"); _ = s.revert(st, g.archive); check("and back with it", [main, i1, i2].map(size) == ["300x50", "300x50", "300x50"], "\([main, i1, i2].map(size))") }
  // Text of a set width gets its lines again
  let note = try text(long); _ = try s.move([note], into: set, at: 2); _ = try s.change([(note, [.rename("Note"), .flow(.size(0, .fixed))])]); _ = try s.change([(note, [.resize(CGSize(width: 100, height: 100))])]); let tall = h(note); do { let st = try s.change([(note, [least(300)])]); check("a text", w(note) == 300 && h(note) <= tall, size(note)); _ = s.revert(st, g.archive); check("a text, undone", w(note) == 100 && h(note) == tall, size(note)) }
  // Written and opened again
  _ = try type(word, long); try s.export(from: g.archive, to: v); let g2 = try Engine(v), q = try g2.scene.page(0); defer { g2.stop() }
  if let b = find(q, "Button") { check("limits after opening", b.limits(0).most == 200 && b.limits(0).least == 150 && b.limits(1).least == 80 && b.stopped(0), "\(b.limits(0)) \(b.limits(1)) \(w(b))") } else { check("the button is there", false) }
  print(bad == 0 ? "PASS" : "FAIL", "checks passed: \(ok) failed: \(bad)"); return bad == 0
}
