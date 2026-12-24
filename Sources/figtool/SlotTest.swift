import Foundation
import FigCodec

/// figtool folder slottest : filling the slots of copies, on a design made here. The main component must stay byte for byte as it is.
func slotTest(_ dir: URL) throws -> Bool {
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  let u = dir.appendingPathComponent("slots.fig"), v = dir.appendingPathComponent("slots-out.fig"); defer { try? FileManager.default.removeItem(at: u); try? FileManager.default.removeItem(at: v) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p; var steps: [Step] = [], ok = 0, bad = 0
  func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  func look(_ e: Engine, _ n: Node, _ d: Int = 0) -> String { let z = n.p.size ?? .zero, t = n.p.transform ?? .identity
    return String(repeating: " ", count: d) + "\(n.p.type ?? "") \(n.p.name ?? "") \(n.p.text ?? "") \(n.p.visible != false) \(Int(t.tx.rounded())),\(Int(t.ty.rounded())) \(Int(z.width.rounded()))x\(Int(z.height.rounded())) \(n.p.fills?.first?.color ?? []) \(n.isFilled) \(n.insideInstance)" + n.children.map { "\n" + look(e, $0, d + 1) }.joined() }
  func fresh() throws -> String { try look(g, s.page(0)) }
  @discardableResult func did(_ w: String, _ x: Step) throws -> Step { steps.append(x); let a = look(g, p), b = try fresh(); check(w + ": shown as written", a == b, a + "\n---\n" + b); return x }
  func kept<T>(_ r: (Step, T)) -> T { steps.append(r.0); return r.1 }
  func made(_ f: () throws -> Node) throws -> Node { var n: Node!; steps.append(try s.recorded { n = try f() }); return n }
  func box(_ n: String, _ q: Node, _ x: CGFloat, _ y: CGFloat) throws -> Node { try made { try s.create("ROUNDED_RECTANGLE", name: n, in: q, frame: CGRect(x: x, y: y, width: 40, height: 40)) } }
  func text(_ t: String, _ q: Node) throws -> Node { var m = TextModel(); m.base.size = 14; m.autoSize = 1; m.replace(0..<0, with: t, style: 0); return try made { try s.createText(m, in: q, at: .zero) } }
  func slot(_ n: Node) -> Node { s.slots(of: n)[0] }
  func names(_ n: Node) -> [String] { n.children.map { $0.p.name ?? "" } }
  func high(_ n: Node) -> CGFloat { n.p.size?.height ?? -1 }

  // A card with a title and a slot that is as high as what is in it.
  defer { if bad > 0 { print("so far", ok, "right") } }; func why() { func go(_ n: Node) { if n.isSlot, n.insideInstance, n.arranges, let w = Solver.off(n) { print("not in order:", w, look(g, n)) }; n.children.forEach(go) }; go(p) }
  do {
  let title = try text("Title", p), one = try box("Default", p, 0, 100), hold = try kept(s.autoLayout([one])); steps.append(try s.change([(hold, [.rename("Slot")])]))
  let frame = try kept(s.autoLayout([title, hold])), card = try kept(s.makeComponent([frame])), def = try kept(s.makeProperty(hold, .slot, name: "Content"))
  func main() -> String { look(g, card) }; let before = main(), bytes = s.digest(card)
  func same(_ w: String) { check(w + ": the main component is as before", main() == before && s.digest(card) == bytes) }
  let a = try kept(s.placeCopy(of: card.index, in: p, at: CGPoint(x: 600, y: 100))), b = try kept(s.placeCopy(of: card.index, in: p, at: CGPoint(x: 900, y: 100))); let plain = look(g, b).split(separator: "\n").dropFirst().joined()
  check("one slot, not filled", s.slots(of: a).count == 1 && !slot(a).isFilled && names(slot(a)) == ["Default"])

  // Adding: the copy gets its own layers first.
  let h0 = high(a), extra = try box("Extra", p, 1300, 0); try did("moving a layer in", s.move([extra], into: slot(a), at: 1)); check("it is there", slot(a).isFilled && names(slot(a)) == ["Default", "Extra"], "\(names(slot(a)))"); same("moving in")
  check("they are ordinary layers now", slot(a).children.allSatisfy { !$0.insideInstance }); check("the slot and the copy grew", high(a) > h0 + 30 || (a.p.size?.width ?? 0) > 60, "\(high(a)) from \(h0)"); check("the other copy did not change", !slot(b).isFilled && names(slot(b)) == ["Default"])
  // The layer objects in the window survive being taken over.
  let t = slot(b).children[0], r = try s.filling([t]) { (try s.duplicate([t], by: .zero)) }; try did("duplicating a default layer", r.0); check("two of it, and the first is the same object", names(slot(b)) == ["Default", "Default"] && slot(b).children[0] === t && !t.insideInstance, "\(names(slot(b)))"); same("duplicating")
  try did("undone and done", { let x = s.revert(steps.removeLast(), g.archive); check("undo empties the slot again", look(g, b).split(separator: "\n").dropFirst().joined() == plain && !slot(b).isFilled, look(g, b)); return s.revert(x, g.archive) }())
  // Everything else
  try did("a colour", s.change([(slot(a).children[0], [.fill([1, 0, 0])])])); same("a colour"); check("only there", slot(b).children[0].p.fills?.first?.color.first != 1)
  try did("reordering", s.reorder([slot(a).children[0]], up: true, all: true)); check("the order", names(slot(a)) == ["Extra", "Default"], "\(names(slot(a)))"); same("reordering")
  let w = try text("Hello", slot(a)); let x = try s.textModel(w); _ = x; let wide = a.p.size?.width ?? 0; try did("typing", s.changeText(w) { s in var m = try s.textModel(w); m.replace(0..<m.chars.count, with: "Hello, this is a much longer line of words", style: 0); try s.write(w, m) }); check("the copy grew with it", (a.p.size?.width ?? 0) > wide + 50, "\(a.p.size?.width ?? 0) from \(wide)"); same("typing")
  try did("a new name", s.change([(w, [.rename("Line")])])); check("named", names(slot(a)).last == "Line"); let (st, gr) = try s.group([slot(a).children[0], slot(a).children[1]], frame: true); try did("a frame around two", st); check("in the slot", gr.parent === slot(a), names(slot(a)).joined(separator: ",")); try did("taken apart", s.ungroup([gr]).0)
  try did("deleting", s.delete([w])); check("gone", !names(slot(a)).contains("Line") && names(slot(a)).count == 2, "\(names(slot(a)))"); same("deleting"); let own = names(slot(a))
  // Copies of a copy never share
  let c = try kept(s.duplicate([a], by: CGPoint(x: 0, y: 400)))[0]; check("a copy of it has the same", names(slot(c)) == own && slot(c).isFilled); try did("deleting in the second", s.delete([slot(c).children[0]])); check("the first keeps its own", names(slot(a)) == own && names(slot(c)).count == 1, "\(names(slot(a)))"); let pasted = try kept(s.paste(s.copied([a]), into: p, above: nil) { $0.concatenating(.init(translationX: 0, y: 800)) })[0]; try did("a colour in the pasted one", s.change([(slot(pasted).children[0], [.fill([0, 1, 0])])])); check("only there", slot(a).children[0].p.fills?.first?.color != slot(pasted).children[0].p.fills?.first?.color)
  // Moving out, and a component into a slot
  let out = slot(pasted).children[0]; try did("moving out", s.move([out], into: p, at: 0)); check("out", out.parent === p && names(slot(pasted)).count == 1); let badge = try kept(s.makeComponent([try box("Badge", p, 0, 1500)])), bc = try kept(s.placeCopy(of: badge.index, in: slot(c), at: slot(c).pageFrame.origin)); check("a copy in the slot", bc.parent === slot(c), names(slot(c)).joined(separator: ",")); try did("a colour in that", s.change([(bc, [.fill([0, 0, 1])])])); same("a component inside")
  do { let r = try s.placeCopy(of: card.index, in: slot(c), at: .zero); check("a card in a slot of a card", look(g, p) == (try fresh())); _ = s.revert(r.0, g.archive) } catch { check("a card in a slot of a card", false, "\(error)") }
  // A slot in a copy inside a main component, seen from a copy of that.
  let q = try kept(s.placeCopy(of: card.index, in: p, at: CGPoint(x: 600, y: 2000))), outerFrame = try kept(s.autoLayout([q])), panel = try kept(s.makeComponent([outerFrame])), pb = s.digest(panel), pc = try kept(s.placeCopy(of: panel.index, in: p, at: CGPoint(x: 1200, y: 2000))); let deep = pc.children[0]; check("an inner slot", s.slots(of: deep).count == 1)
  let nd = try box("New", p, 1500, 0); try did("into an inner slot", s.move([nd], into: slot(pc.children[0]), at: 1)); check("only in that copy", names(slot(pc.children[0])) == ["Default", "New"] && names(slot(panel.children[0])) == ["Default"] && s.digest(panel) == pb, names(slot(pc.children[0])).joined(separator: ",")); same("an inner slot")
  // What the main component holds in its inner slot shows in copies, and a change there makes it that copy's own.
  let filler = try box("Filler", p, 1600, 0); try did("filling in the panel itself", s.move([filler], into: slot(panel.children[0]), at: 0)); let pd = try kept(s.placeCopy(of: panel.index, in: p, at: CGPoint(x: 1200, y: 2500))), inherited = slot(pd.children[0]); check("copies show it", names(inherited) == ["Filler", "Default"] && !inherited.isFilled, names(inherited).joined(separator: ",")); let pb2 = s.digest(panel), ch = s.slotDigest(panel.children[0])
  let z = inherited.children[0], rr = try s.filling([z]) { (try s.change([(z, [.fill([1, 1, 0])])]), ()) }; try did("a colour on what the panel put there", rr.0); check("its own now", slot(pd.children[0]).isFilled && slot(pd.children[0]).children[0].p.fills?.first?.color.prefix(2) == [1, 1]); check("the panel keeps its", s.digest(panel) == pb2 && s.slotDigest(panel.children[0]) == ch)
  try did("a change in the panel", s.change([(slot(panel.children[0]).children[0], [.fill([0, 1, 1])])])); check("shows in no copy that has its own", slot(pd.children[0]).children[0].p.fills?.first?.color.prefix(2) == [1, 1])
  let pe = try kept(s.placeCopy(of: panel.index, in: p, at: CGPoint(x: 1200, y: 3000))); try did("another change in the panel", s.change([(slot(panel.children[0]).children[0], [.fill([0.5, 0, 1])])])); check("copies follow", slot(pe.children[0]).children[0].p.fills?.first?.color.first == 0.5, "\(slot(pe.children[0]).children[0].p.fills?.first?.color ?? [])")
  // Leaving
  let sw = try s.resetSlot(slot(a)); try did("as in the component again", sw); check("the default", names(slot(a)) == ["Default"] && !slot(a).isFilled); let (ds, dl) = try s.detach([c]); try did("detaching", ds); check("the layers stay", dl[0].children.last?.children.count == 2, look(g, dl[0])); _ = def
  // Everything back, again, and through a file
  let end = look(g, p); var back: [Step] = []; for k in steps.reversed() { back.append(s.revert(k, g.archive)) }; do { let a = look(g, p), b = try fresh(); check("undone, shown as written", a == b, a + "\n---\n" + b) }; for k in back.reversed() { _ = s.revert(k, g.archive) }; check("done again", look(g, p) == end, look(g, p) + "\n---\n" + end)
  try s.export(from: g.archive, to: v); let e = try Engine(v); defer { e.stop() }; let q2 = look(e, try e.scene.page(0)); check("the same after saving and opening", q2 == end, q2 + "\n---\n" + end)
  } catch { why(); bad += 1; print("stopped after \(ok) checks and \(steps.count) steps:", error) }
  do { try slotGrow(dir) { w, b, more in check(w, b, more()) } } catch { bad += 1; print("growing slots stopped:", error) }
  print(bad == 0 ? "PASS" : "FAIL", "checks passed:", ok, "failed:", bad); return bad == 0
}

/// figtool file slotbig out.fig : the slots of a real design. How many copies fill theirs, and whether layers in them can be changed, taken back, saved and opened. Only numbers are told.
func slotBig(_ from: URL, _ out: URL) throws {
  let g = try Engine(from), s = g.scene; defer { g.stop(); try? FileManager.default.removeItem(at: out) }; var bad = 0; func check(_ w: String, _ b: Bool, _ more: String = "") { if !b { bad += 1 }; print(b ? "ok  " : "FAIL", w, more) }
  func look(_ n: Node) -> [String] { let z = n.p.size ?? .zero, t = n.p.transform ?? .identity; return ["\(n.p.type ?? "") \(n.p.text?.count ?? -1) \(n.p.visible != false) \((t.tx * 10).rounded()),\((t.ty * 10).rounded()) \((z.width * 10).rounded())x\((z.height * 10).rounded()) \(n.p.fills?.map { "\($0.type) \($0.color)" } ?? []) \(n.isFilled) \(n.insideInstance)"] + n.children.flatMap(look) }
  var found: [Int: Int] = [:], hosts: [Int: [Node]] = [:]
  for k in s.pages.indices { try autoreleasepool { let p = try s.page(k); var l: [Node] = []
    func go(_ n: Node) { for c in n.children { if c.p.type == "INSTANCE" { if !s.slots(of: c).filter(\.isFilled).isEmpty { l.append(c) } } else { go(c) } } }; go(p); found[k] = l.count; if l.count >= 1 { hosts[k] = [] } } }
  print("copies with their own layers in a slot, by page:", found.sorted { $0.key < $1.key }.map(\.value))
  guard let k = found.filter({ $0.value > 0 }).max(by: { $0.value < $1.value })?.key else { print("none"); return }
  let p = try s.page(k); s.shown = p; var l: [Node] = []; func go(_ n: Node) { for c in n.children { if c.p.type == "INSTANCE" { if s.slots(of: c).contains(where: \.isFilled) { l.append(c) } } else { go(c) } } }; go(p)
  var ends: [(String, [String])] = [], refused: [String: Int] = [:], tried = 0, slow = 0.0
  for h in stride(from: 0, to: l.count, by: max(1, l.count / 25)).map({ l[$0] }) { guard let q = s.slots(of: h).first(where: { $0.isFilled && !$0.children.isEmpty }) else { continue }; tried += 1
    let was = look(h), main = s.component(of: h).map { try! s.layer($0) }, bytes = main.map(s.digest); func fresh() throws -> [String] { try look(s.layer(h.index)) }; if try fresh() != was { check("built the same", false); continue }
    var steps: [Step] = []; func run(_ w: String, _ f: () throws -> Step) throws { let t = Date(); do { steps.append(try f()); slow = max(slow, Date().timeIntervalSince(t) * 1000); let a = look(h), b = try fresh(); if a != b { check("\(w): shown as written", false, "\(Swift.zip(a, b).filter { $0 != $1 }.prefix(3).map { "\($0) | \($1)" })") } } catch let r as Refusal { refused[r.message, default: 0] += 1 } }
    try run("duplicating") { try s.duplicate([q.children[0]], by: .zero).0 }; try run("colour") { try s.change([(q.children[0], [.fill([1, 0, 0])])]) }; try run("order") { try s.reorder([q.children[0]], up: true, all: true) }
    try run("adding") { try s.recorded { _ = try s.create("ROUNDED_RECTANGLE", name: "New", in: q, frame: CGRect(x: 0, y: 0, width: 24, height: 24)) } }; try run("deleting") { try s.delete([q.children[0]]) }
    let end = look(h); if main.map(s.digest) != bytes { check("the component stays", false) }; var back: [Step] = []; for x in steps.reversed() { back.append(s.revert(x, g.archive)) }; if look(h) != was { check("undone", false) }; for x in back.reversed() { _ = s.revert(x, g.archive) }; if look(h) != end { check("done again", false) }
    ends.append((s.id(h), end)) }
  // A slot nobody filled.
  var plain = 0, most = 0; func bare(_ n: Node) throws { for c in n.children where plain < most { if c.p.type == "INSTANCE" { if let q = s.slots(of: c).first(where: { !$0.isFilled && !$0.children.isEmpty }), s.canTake([q.children[0]]) { plain += 1; let was = look(c), one = q.children[0]
      do { let r = try s.filling([one]) { (try s.duplicate([one], by: .zero).0, 0) }.0, a = look(c), b = try look(s.layer(c.index)); if a != b { check("a new filling: shown as written", false, "\(Swift.zip(a, b).filter { $0 != $1 }.prefix(3).map { "\($0) | \($1)" })") }; _ = s.revert(r, g.archive); if look(c) != was { check("a new filling: undone", false) } } catch let r as Refusal { refused[r.message, default: 0] += 1 }
      // Filling alone must not change the look.
      let r = try s.recorded { try s.fillForTest(one) }; let now = look(c).map { $0.replacingOccurrences(of: " true true", with: "").replacingOccurrences(of: " false true", with: "").replacingOccurrences(of: " false false", with: "") }, then = was.map { $0.replacingOccurrences(of: " true true", with: "").replacingOccurrences(of: " false true", with: "").replacingOccurrences(of: " false false", with: "") }; if now != then { check("a new filling looks the same", false, "\(Swift.zip(then, now).filter { $0 != $1 }.prefix(3).map { "\($0) | \($1)" })") }; _ = s.revert(r, g.archive) } } else { try bare(c) } } }
  let begun = Date(); for k in s.pages.indices where plain < 60 && Date().timeIntervalSince(begun) < 40 { try autoreleasepool { let q = try s.page(k); s.shown = q; most = plain + 6; try bare(q) } }; s.shown = p
  print("tried \(tried) filled and \(plain) unfilled slots, slowest change", String(format: "%.0f ms", slow), "refused:", refused)
  try s.export(from: g.archive, to: out); let e = try Engine(out); defer { e.stop() }; var same = 0; for (id, x) in ends { if let n = try e.scene.lookUp(id)?.node, look(n) == x { same += 1 } }; check("the same after saving and opening", same == ends.count, "\(same) of \(ends.count)"); print(bad == 0 ? "PASS" : "FAIL")
}

/// figtool file slotwhy : why frames in slots can't be arranged, counted. Only numbers are told.
func slotWhy(_ s: Scene) throws {
  var why: [String: Int] = [:], shown = 0
  for k in s.pages.indices { try autoreleasepool { let p = try s.page(k)
    func go(_ n: Node) { if n.isSlot, n.insideInstance { let w = "\(n.isFilled ? "filled" : "plain") \(n.arranges ? Solver.off(n) ?? "in order" : "by hand")"; why[w, default: 0] += 1
        if n.arranges, Solver.off(n) != nil, shown < 12 { shown += 1; let z = n.p.size ?? .zero; print(w, "stack", n.p.stack ?? 0, "size \(z.width)x\(z.height) sizing \(n.sizing(0)),\(n.sizing(1)) gap \(n.p.gap ?? 0) pads \(n.pads)", n.children.map { "\($0.p.type ?? "") \($0.p.size ?? .zero) at \($0.p.transform?.tx ?? 0),\($0.p.transform?.ty ?? 0) \($0.sizing(0)),\($0.sizing(1)) shown \($0.p.visible != false)" }.prefix(4)) } }
      n.children.forEach(go) }; go(p) } }
  print(why.sorted { $0.value > $1.value }) }
