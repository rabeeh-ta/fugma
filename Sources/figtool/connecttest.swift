import Foundation
import CoreGraphics
import FigCodec

/// figtool folder connecttest [kept.fig] : several connections changed, moved, copied and removed at once.
/// Everything is made here, exported and opened again. `kept.fig` gets the design, to try by hand.
func connectTest(_ dir: URL, _ kept: URL?) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); var files: [URL] = []; defer { for f in files { try? fm.removeItem(at: f) } }
  func file(_ n: String) -> URL { let u = dir.appendingPathComponent(n + ".fig"); files.append(u); return u }
  func fresh(_ n: String) throws -> (Engine, Node) { let u = file(n); try Blank.write(to: u); let g = try Engine(u), p = try g.scene.page(0); g.scene.shown = p; return (g, p) }
  func again(_ g: Engine, _ n: String) throws -> (Engine, Node) { let u = file(n + "-out"); try g.scene.export(from: g.archive, to: u, changes: g.scene.doc.changes); let h = try Engine(u), p = try h.scene.page(0); h.scene.shown = p; return (h, p) }
  func refused(_ w: String, _ f: () throws -> Void) { do { try f(); check(w + ": refused", false) } catch { check(w, error is Refusal, "\(error)") } }
  func layer(_ p: Node, _ way: String) -> Node? { var n: Node? = p; for w in way.split(separator: "/") { n = n?.children.first { $0.p.name == String(w) } }; return n }
  func keep(_ g: Engine, _ n: String) throws { guard let kept else { return }; let u = kept.deletingLastPathComponent().appendingPathComponent(n + ".fig"); try? fm.removeItem(at: u); try g.scene.export(from: g.archive, to: u, changes: g.scene.doc.changes) }

  // MARK: Several at once
  do {
    let (g, p) = try fresh("several"), s = g.scene; defer { g.stop() }
    func make(_ t: String, _ n: String, _ q: Node, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) throws -> Node { try s.create(t, name: n, in: q, frame: CGRect(x: x, y: y, width: w, height: h)) }
    func go(_ t: Node, _ m: String = "INSTANT_TRANSITION", _ time: Double = 0) -> Link.Action { var a = Link.Action(kind: .go, target: t.index); a.move = m; a.time = time; return a }
    let one = try make("FRAME", "One", p, 0, 0, 300, 400), two = try make("FRAME", "Two", p, 500, 0, 300, 400), three = try make("FRAME", "Three", p, 1000, 0, 300, 400), four = try make("FRAME", "Four", p, 500, 600, 300, 400)
    let a = try make("ROUNDED_RECTANGLE", "A", one, 20, 20, 100, 40), b = try make("ROUNDED_RECTANGLE", "B", one, 20, 100, 100, 40), c = try make("ROUNDED_RECTANGLE", "C", two, 20, 20, 100, 40)
    let ia = try s.changeLink(a, nil, .add(go(two, "DISSOLVE", 0.5))).id, ib = try s.changeLink(b, nil, .add(go(two, "PUSH_FROM_LEFT", 0.2))).id, ic = try s.changeLink(c, nil, .add(go(three))).id; _ = try s.changeLink(b, ib, .when(.hover, wait: 0, keys: []))
    func act(_ n: Node, _ id: Data, _ k: Int = 0) -> Link.Action? { if case .does(let a)? = s.linkItems(n).first(where: { $0.id == id })?.steps[k] { return a }; return nil }
    let all = [LinkSeat(a, ia), LinkSeat(b, ib), LinkSeat(c, ic)], was = s.doc.edits
    func aim(_ t: Node) -> (Node, LinkItem?) -> [LinkChange] { { _, i in guard let i, case .does(var x)? = i.steps.first else { return [] }; x.target = t.index; return [.step(0, x)] } }
    // Three lead somewhere else, and nothing else about them changes.
    let r = try s.changeLinks(all, aim(four)); check("all three lead there", [act(a, ia), act(b, ib), act(c, ic)].map { $0?.target } == [four.index, four.index, four.index]); check("none was left out", r.refused.isEmpty && r.ids == [ia, ib, ic])
    check("each keeps how it moves", act(a, ia)?.move == "DISSOLVE" && abs((act(a, ia)?.time ?? 0) - 0.5) < 1e-6 && act(b, ib)?.move == "PUSH_FROM_LEFT" && act(c, ic)?.move == "INSTANT_TRANSITION"); check("and what starts it", s.linkItems(b)[0].link.event == .hover)
    check("only those layers", s.doc.edits.allSatisfy { [a.index, b.index, c.index].contains($0.key) || was[$0.key] == $0.value }); let now = s.doc.edits, back = s.revert(r.step, g.archive); check("one undo for all", s.doc.edits == was); _ = s.revert(back, g.archive); check("and again", s.doc.edits == now); _ = s.revert(r.step, g.archive)
    // One of them is on the frame that the others get.
    let part = try s.changeLinks(all, aim(two)); check("the one that can't stays", act(c, ic)?.target == three.index && part.refused.count == 1 && part.refused[0].message.contains("itself")); check("the others were like this already", part.step.isEmpty, "\(part.step.count)")
    let half = try s.changeLinks(all, aim(one)); check("two stay, one goes", half.refused.count == 2 && act(c, ic)?.target == one.index && act(a, ia)?.target == two.index); _ = s.revert(half.step, g.archive); check("undone", s.doc.edits == was)
    refused("none of them can") { _ = try s.changeLinks([all[0], all[1]], aim(one)) }; check("nothing is left of that", s.doc.edits == was)
    // All or nothing for each: the first part of a change goes back when the second one can't be.
    let torn = try s.changeLinks([all[0], all[2]]) { n, _ in n === a ? [.when(.drag, wait: 0, keys: []), .step(0, .init(kind: .go, target: one.index))] : [.when(.drag, wait: 0, keys: [])] }
    check("no half of a change", s.linkItems(a)[0].link.event == .click && s.linkItems(c)[0].link.event == .drag && torn.refused.count == 1); _ = s.revert(torn.step, g.archive); check("undone as well", s.doc.edits == was)
    // One that is gone in the meantime, the same one twice, and none.
    let gone = try s.changeLinks([LinkSeat(a, Data([1, 2, 3])), all[1]]) { _, _ in [.remove] }; check("one that isn't there is passed over", s.linkItems(b).isEmpty && s.linkItems(a).count == 1); _ = s.revert(gone.step, g.archive)
    let twice = try s.changeLinks([all[0], all[0]]) { _, _ in [.remove] }; check("the same one twice", s.linkItems(a).isEmpty); _ = s.revert(twice.step, g.archive); check("none", try s.changeLinks([]) { _, _ in [.remove] }.step.isEmpty)
    let off = try s.changeLinks(all) { _, _ in [.remove] }; check("all removed", [a, b, c].allSatisfy { s.linkItems($0).isEmpty }); _ = s.revert(off.step, g.archive); check("and all back", s.doc.edits == was)
    // New ones, with a click where there is none yet.
    check("a click where there is none", s.freeTrigger(one) == .click); check("no second click", s.freeTrigger(a) == .drag); check("a click doesn't go with hovering", s.freeTrigger(b) == .drag)
    check("which triggers go together", Link.Event.click.clashes(.click) && Link.Event.click.clashes(.hover) && Link.Event.hover.clashes(.click) && !Link.Event.click.clashes(.press) && !Link.Event.key.clashes(.key) && !Link.Event.drag.clashes(.drag) && Link.Event.enter.clashes(.mouseIn) && !Link.Event.enter.clashes(.leave) && Link.Event.wait.clashes(.wait))
    let new = try s.changeLinks([a, b, two].map { LinkSeat($0, nil) }) { n, i in check("a new one has nothing yet", i == nil); return [.add(go(three))] + (s.freeTrigger(n) == .click ? [] : [.when(.drag, wait: 0, keys: [])]) }
    check("each has a new one", s.linkItems(a).count == 2 && s.linkItems(b).count == 2 && s.linkItems(two).count == 1 && Set(new.ids.compactMap { $0 }).count == 3); check("with those triggers", s.linkItems(a).last?.link.event == .drag && s.linkItems(two)[0].link.event == .click); _ = s.revert(new.step, g.archive)
    // An interaction with several actions, two of which lead to the same frame.
    _ = try s.changeLink(a, ia, .step(1, .init(kind: .close))); _ = try s.changeLink(a, ia, .step(2, go(two))); check("two lead to the same frame", s.linkItems(a)[0].steps(to: two.index) == [0, 2])
    let one0 = s.doc.edits, less = try s.changeLinks([LinkSeat(a, ia)]) { _, i in i!.steps(to: two.index).reversed().map { .removeStep($0) } }; check("only those are gone", s.linkItems(a)[0].steps.count == 1 && s.linkItems(a)[0].way == "close -1", s.linkItems(a)[0].way); _ = s.revert(less.step, g.archive); check("back", s.doc.edits == one0)
    check("alike", s.linkItems(b)[0].look != s.linkItems(c)[0].look && s.linkItems(b)[0].look == s.linkItems(b)[0].look)

    // A component and its copy, chosen together. What the copy has from the component it needs to say nothing about.
    let main = try s.makeComponent([make("FRAME", "Main", one, 20, 200, 100, 60)]).1, inner = try make("ROUNDED_RECTANGLE", "Inner", main, 10, 10, 20, 20), im = try s.changeLink(main, nil, .add(go(two))).id, ii = try s.changeLink(inner, nil, .add(go(two))).id
    let copy = try s.duplicate([main], by: CGPoint(x: 0, y: 80)).1[0], leaf = copy.children[0], own = try s.duplicate([main], by: CGPoint(x: 0, y: 140)).1[0]; _ = try s.changeLink(own, im, .step(0, go(three))); let before = s.doc.edits
    let both = try s.changeLinks([LinkSeat(copy, im), LinkSeat(leaf, ii), LinkSeat(main, im), LinkSeat(inner, ii), LinkSeat(own, im)], aim(four))
    check("all lead there", [act(main, im), act(inner, ii), act(copy, im), act(leaf, ii), act(own, im)].allSatisfy { $0?.target == four.index }); check("the plain copy wrote nothing", s.doc.edits[copy.index] == before[copy.index]); check("the one with its own did", s.doc.edits[own.index] != before[own.index])
    _ = s.revert(both.step, g.archive); check("undone in all", s.doc.edits == before && act(leaf, ii)?.target == two.index)
    let away = try s.changeLinks([LinkSeat(copy, im), LinkSeat(main, im)]) { _, _ in [.remove] }; check("gone from both, without a mark in the copy", s.linkItems(copy).isEmpty && s.linkItems(main).isEmpty && s.doc.edits[copy.index] == before[copy.index]); _ = s.revert(away.step, g.archive)
    let mine = try s.changeLinks([LinkSeat(copy, im), LinkSeat(own, im)]) { _, _ in [.remove] }; check("gone only from the copies", s.linkItems(copy).isEmpty && s.linkItems(own).isEmpty && s.linkItems(main).count == 1); _ = s.revert(mine.step, g.archive)
    check("what a copy has from its component doesn't take its click", s.freeTrigger(copy) == .click && s.freeTrigger(leaf) == .click && s.freeTrigger(main) == .drag && s.ownLinks(copy).isEmpty)
    _ = try s.changeLinks([LinkSeat(copy, im), LinkSeat(leaf, ii), LinkSeat(c, ic)], aim(four)); _ = try s.changePlay(one, .start("Flow 1"))
    let (h, q) = try again(g, "several"); defer { h.stop() }; let z = h.scene
    for w in ["One/A", "One/B", "Two/C", "One/Main", "One/Main/Inner"] { func look(_ z: Scene, _ n: Node?) -> [String] { n.map { z.linkItems($0).map { i in "\(i.link.event) " + i.goals.map { "\(z.title($0.target!)) \($0.move) \($0.time)" }.joined() } } ?? [] }; check("\(w) after opening", !look(z, layer(q, w)).isEmpty && look(z, layer(q, w)) == look(s, layer(p, w)), "\(look(z, layer(q, w)))") }
    func names(_ z: Scene, _ n: Node) -> [String] { z.linkItems(n).flatMap { $0.goals.map { z.title($0.target!) } } }; let copies = layer(q, "One")!.children.filter { $0.p.type == "INSTANCE" }, here = one.children.filter { $0.p.type == "INSTANCE" }
    check("the copies after opening", copies.count == 2 && copies.map { names(z, $0) } == here.map { names(s, $0) } && copies.map { names(z, $0.children[0]) } == here.map { names(s, $0.children[0]) } && names(s, copy) == ["Four"] && names(s, own) == ["Three"] && names(s, leaf) == ["Four"], "\(copies.map { names(z, $0) }) \(here.map { names(s, $0) })")
    try keep(g, "several")
  }
  print("\(ok) passed, \(bad) failed"); return bad == 0
}
