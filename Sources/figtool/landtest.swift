import Foundation
import CoreGraphics
import FigCodec

/// figtool folder landtest : where something new goes, from a point of the page, as the tools find it.
func landTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("land.fig"), v = dir.appendingPathComponent("land-out.fig"); defer { try? fm.removeItem(at: u); try? fm.removeItem(at: v) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p
  func look(_ n: Node) -> String { let z = n.p.size ?? .zero, t = n.p.transform ?? .identity; return String(format: "%@ %@ %.1f,%.1f %.1fx%.1f\n", n.p.type ?? "", n.p.name ?? "", t.tx, t.ty, z.width, z.height) + n.children.map(look).joined() }
  func box(_ name: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat = 40, _ h: CGFloat = 40, in home: Node? = nil, _ type: String = "ROUNDED_RECTANGLE") throws -> Node { var n: Node!; _ = try s.recorded { n = try s.create(type, name: name, in: home ?? p, frame: CGRect(x: x, y: y, width: w, height: h)) }; return n }
  func row(_ y: CGFloat) throws -> Node { try s.autoLayout([box("A", 0, y), box("B", 60, y), box("C", 120, y)]).1 }
  func between(_ f: Node) -> CGPoint { let r = f.children[0].pageFrame, q = f.children[1].pageFrame; return CGPoint(x: (r.maxX + q.minX) / 2, y: r.midY) }
  var text = TextModel(); text.base.size = 14; text.autoSize = 1; text.replace(0..<0, with: "Words", style: 0)
  let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"20\" height=\"20\"><path d=\"M0 0L20 0L20 20Z\" fill=\"#000\"/></svg>"
  // Every tool makes its layer in its own way.
  let tools: [(String, (Node, CGPoint) throws -> (Step, [Node]?))] = [
    ("rectangle", { h, q in var n: Node!; let r = try s.recorded { n = try s.create("ROUNDED_RECTANGLE", name: "New", in: h, frame: CGRect(origin: q.applying(h.toPage.inverted()), size: CGSize(width: 30, height: 30))) }; return (r, [n]) }),
    ("ellipse", { h, q in var n: Node!; let r = try s.recorded { n = try s.create("ELLIPSE", name: "New", in: h, frame: CGRect(origin: q.applying(h.toPage.inverted()), size: CGSize(width: 30, height: 30))) }; return (r, [n]) }),
    ("frame", { h, q in var n: Node!; let r = try s.recorded { n = try s.create("FRAME", name: "New", in: h, frame: CGRect(origin: q.applying(h.toPage.inverted()), size: CGSize(width: 30, height: 30))); try s.adopt(n) }; return (r, [n]) }),
    ("line", { h, q in var n: Node!; let d = h.toPage.inverted(), r = try s.recorded { n = try s.createLine(in: h, from: q.applying(d), to: CGPoint(x: q.x + 50, y: q.y).applying(d)) }; return (r, [n]) }),
    ("arrow", { h, q in var n: Node!; let d = h.toPage.inverted(), r = try s.recorded { n = try s.createLine(in: h, from: q.applying(d), to: CGPoint(x: q.x + 50, y: q.y + 20).applying(d), end: .arrow) }; return (r, [n]) }),
    ("star", { h, q in var n: Node!; let r = try s.recorded { n = try s.create(true, in: h, frame: CGRect(origin: q.applying(h.toPage.inverted()), size: CGSize(width: 30, height: 30))) }; return (r, [n]) }),
    ("text", { h, q in var n: Node!; let r = try s.recorded { n = try s.createText(text, in: h, at: q.applying(h.toPage.inverted())) }; return (r, [n]) }),
    ("pen", { h, q in var n: Node!; let c = CGMutablePath(); c.move(to: q); c.addLine(to: CGPoint(x: q.x + 30, y: q.y + 10)); c.addLine(to: CGPoint(x: q.x, y: q.y + 30)); c.closeSubpath(); var t = h.toPage.inverted(); let r = try s.recorded { n = try s.createVector(c.copy(using: &t)!, evenOdd: false, fill: nil, stroke: [0, 0, 0], weight: 1, cap: 0, join: 0, name: "New", in: h, at: .zero) }; return (r, [n]) }),
    ("drawing", { h, q in let r = try s.place(SVGDrawing(svg), at: q, in: h); return (r.0, [r.1]) })]
  var y: CGFloat = 0, ends: [(Int, String)] = []
  for (name, make) in tools { for kind in ["frame", "main component", "slot of a copy"] {
    y += 200; let w = "\(name), \(kind)"; var f = try row(y), top = f
    if kind == "main component" { f = try s.makeComponent([f]).1; top = f }
    if kind == "slot of a copy" { let inner = f, outer = try s.makeComponent([try s.autoLayout([inner]).1]).1; _ = try s.makeProperty(outer.children[0], .slot, name: "Content"); top = try s.duplicate([outer], by: CGPoint(x: 400, y: 0)).1[0]; f = top.children[0]; check(w + ": it is a slot", s.canFill(f), look(top)) }
    let at = between(f), was = look(top), wide = f.p.size!.width, home = s.landing(at, in: p); check(w + ": found from the page", home === f, "\(home.p.type ?? "") \(home.p.name ?? "")"); guard home === f else { continue }
    let (st, l) = try s.landed(in: home, at: at) { try make(home, at) }; guard let n = l?.first else { check(w + ": made", false); continue }
    let q = kind == "slot of a copy" ? top.children[0] : f
    check(w + ": second in the order", q.children.count == 4 && q.children.firstIndex { $0.index == n.index } == 1, look(top)); check(w + ": the frame grew and is in order", q.p.size!.width > wide && Solver.agrees(q), look(top)); if kind == "slot of a copy" { check(w + ": the copy around it too", Solver.agrees(top) && top.p.size!.width > q.p.size!.width, look(top)) }
    let now = look(top), wrote = look(try s.layer(top.index)); check(w + ": as written", wrote == now, wrote + "---\n" + now); let b = s.revert(st, g.archive); check(w + ": one undo", look(top) == was, look(top) + "---\n" + was); _ = s.revert(b, g.archive); check(w + ": done again", look(top) == now); ends.append((top.index, now)) } }
  // What new layers pass by.
  func at(_ n: Node, _ x: CGFloat = 0.5, _ y: CGFloat = 0.5) -> CGPoint { let r = n.pageFrame; return CGPoint(x: r.minX + r.width * x, y: r.minY + r.height * y) }
  y += 300; let plain = try box("Plain", 0, y, 300, 200, "FRAME"), copy = try s.duplicate([try s.makeComponent([try row(y + 400)]).1], by: CGPoint(x: 600, y: 0)).1[0]
  check("an ordinary frame", s.landing(at(plain), in: p) === plain); check("a copy without a slot", s.landing(at(copy), in: p) === p); check("the bare page", s.landing(CGPoint(x: -5000, y: -5000), in: p) === p)
  let inner = try row(y + 800); _ = try s.move([inner], into: plain, at: 0); _ = try s.change([(inner, [.move(CGPoint(x: 20, y: 20))])]); check("the innermost one", s.landing(at(inner, 0.01, 0.5), in: p) === inner)
  _ = try s.change([(inner, [.look(.pinned(true))])]); check("a locked one", s.landing(at(inner, 0.01, 0.5), in: p) === plain); _ = try s.change([(inner, [.look(.pinned(false))]), (inner, [.visible(false)])]); check("a hidden one", s.landing(at(inner, 0.01, 0.5), in: p) === plain)
  let set = try s.makeSet([try s.makeComponent([try row(y + 1200)]).1, try s.makeComponent([try row(y + 1400)]).1]).1, one = set.children[0]; check("a set of variants", s.isVariantSet(set)); check("a variant in it", s.landing(at(one, 0.01, 0.5), in: p) === one); check("between the variants", s.landing(at(set, 0.001, 0.001), in: p) === p)
  // A grid: the cell under the pointer.
  do { let f = try row(y + 1800); _ = try s.change([(f, [.flow(.grid)])]); if f.isGrid { let w = "grid", q = at(f.children[1]), was = look(f); check(w + ": found", s.landing(q, in: p) === f)
      if let o = s.refusal(into: f) { check(w + ": says why not", !o.message.isEmpty); do { _ = try s.landed(in: f, at: q) { try tools[0].1(f, q) }; check(w + ": nothing is drawn", false) } catch { check(w + ": nothing is drawn", look(f) == was) } }
      else { let (st, _) = try s.landed(in: f, at: q) { try tools[0].1(f, q) }; check(w + ": in order", s.arranges(f) && f.children.count == 4, look(f)); let n = f.children.first { $0.p.name == "New" }; check(w + ": in that cell", n.map { $0.pageFrame.insetBy(dx: -1, dy: -1).contains(CGPoint(x: q.x, y: q.y)) || abs($0.pageFrame.minX - q.x) < 40 } == true, look(f)); _ = s.revert(st, g.archive); check(w + ": one undo", look(f) == was, look(f)) } } else { print("  no grid made") } }
  try s.export(from: g.archive, to: v); let e = try Engine(v); defer { e.stop() }
  for (i, l) in ends { guard let q = try e.scene.lookUp(s.id(try s.layer(i)))?.node else { check("still there", false); continue }; check("the same after opening", look(q) == l, look(q) + "---\n" + l) }
  print(bad == 0 ? "PASS" : "FAIL", "checks passed:", ok, "failed:", bad); return bad == 0
}
