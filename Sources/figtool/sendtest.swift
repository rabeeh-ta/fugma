import Foundation
import CoreGraphics
import FigCodec

/// figtool folder sendtest : layers go to another page.
func sendTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  func refused(_ w: String, _ f: () throws -> Step) { do { let s = try f(); check(w, false, "changed \(!s.isEmpty)") } catch is Refusal { check(w, true) } catch { check(w, false, "\(error)") } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("send.fig"), v = dir.appendingPathComponent("send-out.fig"); defer { for x in [u, v] { try? fm.removeItem(at: x) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene; defer { g.stop() }; let second = try s.addPage("Two", at: 1).1, first = s.pages[0]; let p = try s.page(0); s.shown = p
  func box(_ name: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, in q: Node) throws -> Node { var n: Node!; _ = try s.recorded { n = try s.create("FRAME", name: name, in: q, frame: CGRect(x: x, y: y, width: w, height: 40)) }; return n }
  func names(_ page: Int) throws -> [String] { try s.page(page).children.map { $0.p.name ?? "" } }
  do { let q = try s.page(1); _ = try box("There", 0, 0, 30, in: q) }
  let outer = try box("Outer", 100, 200, 300, in: p), inner = try box("Inner", 20, 5, 50, in: outer), low = try box("Low", 500, 0, 60, in: p), high = try box("High", 600, 0, 60, in: p), before = s.doc.edits
  let ids = [high, low].map { s.guid(of: $0.index) }

  // Two at once keep their order and place, in front of what is there
  let step = try s.send([high, low], to: second); check("gone from this page", p.children.map { $0.p.name } == ["Outer"]); var l = try names(1); check("in front of the others, in their order", l == ["There", "Low", "High"], "\(l)")
  do { let q = try s.page(1), l = q.children.dropFirst(); check("at the same place", l.map(\.pageFrame.minX) == [500, 600]); check("still the same layers", l.map { s.guid(of: $0.index) } == Array(ids.reversed())) }
  s.loosen(step); let back = s.revert(step, g.archive), a0 = try names(0), a1 = try names(1); check("one undo", a0 == ["Outer", "Low", "High"] && a1 == ["There"], "\(a0) \(a1)"); check("as it was", before.allSatisfy { s.doc.edits[$0.key] == $0.value }); _ = s.revert(back, g.archive); l = try names(1); check("and again", l == ["There", "Low", "High"])

  // From inside a frame a layer keeps its place on the page, and what is in it comes along
  let page = try s.page(0); s.shown = page; let out = page.children[0], deep = out.children[0]; check("the frame has it", s.guid(of: deep.index) == s.guid(of: inner.index)); _ = try box("Dot", 1, 2, 5, in: deep); _ = try s.send([deep], to: second)
  do { let n = try s.page(1).children.last!; check("place on the page, not in the frame", n.p.name == "Inner" && n.pageFrame.origin == CGPoint(x: 120, y: 205), "\(n.pageFrame)"); check("with its contents", n.children.map { $0.p.name } == ["Dot"]); check("the frame is empty and stays", out.children.isEmpty && page.children.count == 1) }

  // Auto layout closes up, and a group with nothing left goes away
  let a = try box("A", 0, 0, 40, in: page), b = try box("B", 60, 0, 40, in: page), c = try box("C", 120, 0, 40, in: page); let flow = try s.group([a, b, c], frame: true).1; _ = try s.change([(flow, [.flow(.direction(1))])]); let wide = flow.p.size!.width; _ = try s.send([b], to: second)
  check("the row closes up", flow.p.size!.width == wide - 60 && c.pageFrame.minX - a.pageFrame.minX == 60, "\(wide) \(flow.p.size!.width) \(c.pageFrame.minX - a.pageFrame.minX)")
  let d = try box("D", 0, 900, 40, in: page), group = try s.group([d], frame: false).1, count = page.children.count; check("in a group", d.parent === group); _ = try s.send([d], to: second); check("the empty group is gone", page.children.count == count - 1, "\(page.children.count) \(count)")

  // A component goes, its copy stays and still shows it
  let part = try box("Part", 0, 1200, 80, in: page), main = try s.makeComponent([part]).1; let copy = try s.placeCopy(of: main.index, in: page, at: CGPoint(x: 0, y: 1300)).1, id = s.guid(of: main.index); _ = try box("Inside", 3, 3, 10, in: main); _ = try s.send([main], to: second); _ = copy
  do { let q = try s.page(0), k = q.children.first { $0.p.type == "INSTANCE" }; check("the copy still shows it", k?.children.map { $0.p.name } == ["Inside"]); check("the component is over there", try s.page(1).children.contains { s.guid(of: $0.index) == id && $0.p.type == "SYMBOL" }) }
  do { let q = try s.page(0); s.shown = q; let k = q.children.first { $0.p.type == "INSTANCE" }!; refused("not out of a copy") { try s.send([k.children[0]], to: second) }; check("nothing to do on its own page", try s.send([k], to: first).isEmpty); refused("no such page") { try s.send([k], to: k.index) }
    do { let one = try s.makeComponent([try box("V=1", 700, 700, 20, in: q)]).1, two = try s.makeComponent([try box("V=2", 700, 800, 20, in: q)]).1; let set = try s.combine([one, two]).1; _ = try s.send([one], to: second); check("a variant leaves its set", set.children.count == 1 && set.children[0] === two && !q.children.contains { $0 === one }) } }

  try s.export(from: g.archive, to: v); let e = try Engine(v); defer { e.stop() }; let q = try e.scene.page(1); check("opened again", try q.children.map { $0.p.name ?? "" } == names(1) && q.children.first { $0.p.name == "Inner" }?.pageFrame.origin == CGPoint(x: 120, y: 205), "\(q.children.map { $0.p.name ?? "" })")
  print("sendtest: \(ok) checks passed, \(bad) failed"); return withExtendedLifetime((g, q)) { bad == 0 } }
