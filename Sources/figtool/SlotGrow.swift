import Foundation
import CoreGraphics
import FigCodec

/// Part of slottest: a slot that fills, in a component as high as its contents up to a largest height. Copies have to follow what is in the slot.
func slotGrow(_ dir: URL, _ check: (String, Bool, @autoclosure () -> String) -> Void) throws {
  let u = dir.appendingPathComponent("grow.fig"), v = dir.appendingPathComponent("grow-out.fig"); defer { try? FileManager.default.removeItem(at: u); try? FileManager.default.removeItem(at: v) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p
  func look(_ n: Node) -> String { let z = n.p.size ?? .zero, t = n.p.transform ?? .identity; return String(format: "%@ %@ %.1f,%.1f %.1fx%.1f\n", n.p.type ?? "", n.p.name ?? "", t.tx, t.ty, z.width, z.height) + n.children.map(look).joined() }
  func high(_ n: Node) -> CGFloat { n.p.size?.height ?? -1 }
  func box(_ name: String, _ y: CGFloat, _ h: CGFloat) throws -> Node { var n: Node!; _ = try s.recorded { n = try s.create("ROUNDED_RECTANGLE", name: name, in: p, frame: CGRect(x: 0, y: y, width: 200, height: h)) }; return n }
  var ends: [(Int, String)] = [], y: CGFloat = 0
  for way in 0..<3 { let deep = way > 0, w = ["the slot in the component", "a body around the slot, side by side", "a body around the slot, one below the other"][way]; y += 2000
    var m = TextModel(); m.base.size = 14; m.autoSize = 1; m.replace(0..<0, with: "Row", style: 0); var words: Node!; _ = try s.recorded { words = try s.createText(m, in: p, at: CGPoint(x: 0, y: y + 160)) }
    let slot = try s.autoLayout([box("Row", y + 60, 40), box("Row 2", y + 110, 40), words]).1, head = try box("Head", y, 50), foot = try box("Foot", y + 300, 50)
    let body = deep ? try s.autoLayout([slot]).1 : slot, card: Node; if way == 2 { _ = try s.change([(body, [.flow(.direction(2))])]) }; card = try s.makeComponent([try s.autoLayout([head, body, foot]).1]).1; let around = deep ? body : card
    _ = try s.change([(slot, [.flow(.size(1, .fill))])]); if deep { _ = try s.change([(card, [.flow(.size(1, .hug))])]) }; _ = try s.change([(around, [.flow(.size(1, .hug))])]); let start = high(card), top = high(around) + 100
    _ = try s.change([(around, [.flow(.limits(1, least: nil, most: top))])]); _ = try s.makeProperty(slot, .slot, name: "Content")
    check(w + ": it fills a frame that fits its contents", slot.sizing(1) == .fill && around.sizing(1) == .hug && abs(high(card) - start) < 0.02, look(card)); let mine = look(card), pad = high(around) - high(slot)
    func copy(_ x: CGFloat) throws -> Node { try s.duplicate([card], by: CGPoint(x: x, y: 0)).1[0] }
    func inner(_ c: Node) -> Node { s.slots(of: c)[0] }
    func right(_ what: String, _ c: Node) throws { let a = look(c), b = try look(s.layer(c.index)); check("\(w), \(what): as written", a == b, a + "---\n" + b); check("\(w), \(what): the component stays", look(card) == mine, ""); check("\(w), \(what): in order", Solver.agrees(c) && c.children.allSatisfy { !$0.arranges || Solver.agrees($0) } && Solver.agrees(inner(c)), a) }
    let c = try copy(600), was = look(c), h0 = high(c), s0 = high(inner(c)); check(w + ": the copy is as high", h0 == start, look(c))
    let one = inner(c).children[0], (st, _) = try s.filling([one]) { try s.duplicate([one], by: .zero) }, by = high(c) - h0
    check(w + ": one more row, and the copy is that much higher", by > 40 && abs(high(inner(c)) - s0 - by) < 0.02, look(c)); try right("one more", c); let undo = s.revert(st, g.archive); check(w + ": undone", look(c) == was, look(c)); _ = s.revert(undo, g.archive); check(w + ": done again", abs(high(c) - h0 - by) < 0.02, look(c))
    for _ in 0..<3 { _ = try s.duplicate([inner(c).children[0]], by: .zero) }; let full = h0 + 100; check(w + ": many rows, and it stops at the largest height", abs(high(c) - full) < 0.02 && abs(high(inner(c)) - (top - pad)) < 0.02, look(c)); try right("full", c)
    while inner(c).children.count > 1 { _ = try s.delete([inner(c).children[0]]) }; check(w + ": rows gone, and no room is left empty", high(c) < h0 - 40, look(c)); try right("one left", c); ends.append((c.index, look(c)))
    // Typing in what the component puts there, before the copy has layers of its own.
    let d = try copy(1200), t = inner(d).children[2]; _ = try s.changeText(t) { s in var q = try s.textModel(t); q.replace(0..<q.chars.count, with: "Two\nlines", style: q.ids.first ?? 0); try s.write(t, q) }; check(w + ": a second line of text", high(d) > h0 + 10, look(d)); try right("two lines", d); ends.append((d.index, look(d))) }
  try s.export(from: g.archive, to: v); let e = try Engine(v); defer { e.stop() }
  for (i, l) in ends { guard let q = try e.scene.lookUp(s.id(try s.layer(i)))?.node else { check("still there", false, ""); continue }; check("a growing slot is the same after opening", look(q) == l, look(q) + "---\n" + l) }
}

/// figtool file growbig : one more layer in every filled slot that fills a frame as large as its contents, in real copies. Only numbers are told.
func growBig(_ from: URL) throws {
  let g = try Engine(from), s = g.scene, begun = Date(); defer { g.stop() }; var n: [String: Int] = [:], slow = 0.0, ex: [String: [String]] = [:]
  func look(_ n: Node) -> [String] { let z = n.p.size ?? .zero, t = n.p.transform ?? .identity; return [String(format: "%.2f,%.2f %.2fx%.2f", t.tx, t.ty, z.width, z.height)] + n.children.flatMap(look) }
  for k in s.pages.indices where Date().timeIntervalSince(begun) < 90 { try autoreleasepool { let p = try s.page(k); s.shown = p; var l: [(Node, Node)] = []
    func go(_ n: Node) { for c in n.children { if c.p.type == "INSTANCE" { for q in s.slots(of: c) where q.isFilled && q.sizing(1) == .fill && q.parent?.sizing(1) == .hug && !q.children.isEmpty { l.append((c, q)) } } else { go(c) } } }; go(p)
    for (c, q) in l where Date().timeIntervalSince(begun) < 90 { let was = look(c), h = q.p.size!.height, f = q.parent!, fh = f.p.size!.height, need = s.needs(q, 1) ?? -1, top = s.most(f, 1), one = q.children[0]
      let kind = abs(need - h) < 0.06 ? "as its contents" : need > h && fh >= top - 0.06 ? "at the largest height" : "another size in the file"
      let t = Date(), x: Step; do { x = try s.duplicate([one], by: .zero).0 } catch { n["\(kind): refused", default: 0] += 1; continue }; slow = max(slow, Date().timeIntervalSince(t) * 1000)
      let now = q.p.size!.height, wants = s.needs(q, 1) ?? -1, room = top - (fh - h), right = min(wants, max(room, 0)), what = abs(now - right) < 0.06 ? "follows its contents" : abs(now - h) < 0.06 ? "stays as it was" : "SOMETHING ELSE"
      let key = "\(kind): \(what)\(look(c) == (try look(s.layer(c.index))) ? "" : ", NOT AS WRITTEN")\(Solver.agrees(f) ? "" : ", NOT IN ORDER")"; n[key, default: 0] += 1; if ex[key, default: []].count < 3 { ex[key, default: []].append("#\(c.index) \(h) to \(now), wants \(wants), frame \(fh) to \(f.p.size!.height), most \(top)") }
      _ = s.revert(x, g.archive); if look(c) != was { n["NOT UNDONE", default: 0] += 1 } } } }
  for (k, v) in n.sorted(by: { $0.key < $1.key }) { print(v, k); ex[k]?.forEach { print("      ", $0) } }; print("slowest", String(format: "%.0f ms", slow), "changes left:", s.doc.hasChanges) }
