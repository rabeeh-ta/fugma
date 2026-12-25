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
  // MARK: Copied, pasted, and those that match
  do {
    let (g, p) = try fresh("matching"), s = g.scene; defer { g.stop() }
    func make(_ t: String, _ n: String, _ q: Node, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) throws -> Node { try s.create(t, name: n, in: q, frame: CGRect(x: x, y: y, width: w, height: h)) }
    func go(_ t: Node, _ m: String = "INSTANT_TRANSITION", _ time: Double = 0) -> Link.Action { var a = Link.Action(kind: .go, target: t.index); a.move = m; a.time = time; return a }
    // Four frames with the same bar, one of them in a section, and one whose bar has another name.
    let room = try make("SECTION", "Room", p, 0, 700, 900, 600), pay = try make("FRAME", "Pay", p, 2000, 0, 300, 400); var bars: [Node] = [], carts: [Node] = [], frames: [Node] = []
    for (i, n) in ["Home", "List", "Item", "Inside", "Other"].enumerated() { let f = try make("FRAME", n, n == "Inside" ? room : p, n == "Inside" ? 20 : CGFloat(i) * 400, n == "Inside" ? 60 : 0, 300, 400), bar = try make("FRAME", n == "Other" ? "Header" : "Bar", f, 0, 0, 300, 60); frames.append(f); bars.append(bar)
      carts.append(try make("ROUNDED_RECTANGLE", "Cart", bar, 240, 10, 40, 40)); _ = try make("ROUNDED_RECTANGLE", "Logo", bar, 10, 10, 40, 40); _ = try make("ROUNDED_RECTANGLE", "Logo", bar, 60, 10, 40, 40) }
    let ids = try carts.map { try s.changeLink($0, nil, .add(go(pay, "DISSOLVE", 0.3))).id }, home = LinkSeat(carts[0], ids[0]); _ = try s.changeLink(carts[1], ids[1], .when(.press, wait: 0, keys: []))
    func same(_ a: [LinkSeat], _ b: [(Node, Data)]) -> Bool { a.count == b.count && a.allSatisfy { x in b.contains { $0.0 === x.node && $0.1 == x.id } } }
    check("matching ones, with any trigger", same(s.matchingLinks(home), [(carts[1], ids[1]), (carts[2], ids[2])]), "\(s.matchingLinks(home).map { $0.node.parent?.parent?.p.name ?? "" })")
    check("in a section only those of the section", s.matchingLinks(LinkSeat(carts[3], ids[3])).isEmpty); check("under another name none", s.matchingLinks(LinkSeat(carts[4], ids[4])).isEmpty); check("one that isn't there", s.matchingLinks(LinkSeat(carts[0], Data([9]))).isEmpty)
    let other = try s.changeLink(carts[2], ids[2], .step(0, go(frames[0]))).step; check("not one that leads elsewhere", same(s.matchingLinks(home), [(carts[1], ids[1])])); _ = s.revert(other, g.archive)
    let more = try s.changeLink(carts[2], ids[2], .step(1, .init(kind: .close))).step; check("nor one that does more", same(s.matchingLinks(home), [(carts[1], ids[1])])); _ = s.revert(more, g.archive)
    let top = try s.changeLink(frames[0], nil, .add(go(pay))).id, top2 = try s.changeLink(frames[1], nil, .add(go(pay))).id; check("frames on the page have no match", s.matchingLinks(LinkSeat(frames[0], top)).isEmpty && s.likeness(frames[0]) == nil); for (n, i) in [(frames[0], top), (frames[1], top2)] { _ = try s.changeLink(n, i, .remove) }
    let logos = { (k: Int) in bars[k].children.filter { $0.p.name == "Logo" } }; check("the same words for those that match", s.likeness(carts[0]) != nil && s.likeness(carts[0]) == s.likeness(carts[2]) && s.likeness(carts[0]) != s.likeness(carts[3]) && s.likeness(carts[0]) != s.likeness(carts[4]))
    check("two with one name are told apart", s.likeness(logos(0)[0]) == s.likeness(logos(1)[0]) && s.likeness(logos(0)[0]) != s.likeness(logos(0)[1]) && s.likeness(logos(0)[1]) == s.likeness(logos(1)[1])); let seen = s.matching([carts[0]]); check("as the search has it", seen.dropFirst().allSatisfy { s.likeness($0) == s.likeness(carts[0]) } && seen.count == 3)
    // All of them change at once.
    let one = try s.changeLinks([home] + s.matchingLinks(home)) { _, i in guard case .does(var a)? = i?.steps.first else { return [] }; a.target = frames[4].index; return [.step(0, a)] }
    check("changed together", [0, 1, 2].allSatisfy { s.linkItems(carts[$0])[0].goals.first?.target == frames[4].index } && s.linkItems(carts[3])[0].goals.first?.target == pay.index && s.linkItems(carts[1])[0].link.event == .press); _ = s.revert(one.step, g.archive)
    // Components: the variants of a set, and copies on several frames.
    let a = try s.makeComponent([make("FRAME", "Switch", p, 2500, 0, 60, 40)]).1, dot = try make("ROUNDED_RECTANGLE", "Dot", a, 4, 4, 20, 20), dotID = try s.changeLink(dot, nil, .add(go(pay))).id, b = try s.addVariant(a).1
    check("in the other variants of a set", s.matchingLinks(LinkSeat(dot, dotID)).map(\.node) .allSatisfy { $0 === b.children[0] } && s.matchingLinks(LinkSeat(dot, dotID)).count == 1 && s.likeness(dot) == s.likeness(b.children[0]), "\(s.matchingLinks(LinkSeat(dot, dotID)).count)")
    let copies = try [0, 1].map { i -> Node in try s.placeCopy(of: a.index, in: frames[i], at: CGPoint(x: 20, y: 200)).1 }; check("in copies on other frames", same(s.matchingLinks(LinkSeat(copies[0].children[0], dotID)), [(copies[1].children[0], dotID)]) && s.likeness(copies[0].children[0]) == s.likeness(copies[1].children[0]))

    // Copied to a layer without one: a new id, everything else the same.
    let logo = logos(0)[0], was = s.doc.edits; _ = try s.changeLink(carts[0], ids[0], .plant([s.plant(.conditional(then: pay.index, otherwise: frames[1].index)), s.plant(.variable)])); let rich = s.doc.edits
    let c = try s.copied([home]); check("one copied", c.count == 1); let r = try s.paste(c, on: [logo]); let now = s.linkItems(logo)
    check("everything it does", now.count == 1 && now[0].raw == s.linkItems(carts[0])[0].raw && now[0].link.event == .click && now[0].id != ids[0] && r.ids == [now[0].id], "\(now.map(\.look))"); check("nothing else is written", s.doc.edits.allSatisfy { $0.key == logo.index || rich[$0.key] == $0.value }); let after = s.doc.edits; let back = s.revert(r.step, g.archive); check("undone", s.doc.edits == rich); _ = s.revert(back, g.archive); check("done again", s.doc.edits == after)
    // The same trigger gives way to the pasted one, others stay. Pasted on itself nothing happens.
    let old = try s.changeLink(logos(0)[1], nil, .add(.init(kind: .back))).id; _ = try s.changeLink(logos(0)[1], nil, .add(.init(kind: .close))); let second = s.linkItems(logos(0)[1])[1].id; _ = try s.changeLink(logos(0)[1], second, .when(.drag, wait: 0, keys: []))
    let r2 = try s.paste(c, on: [logos(0)[1]]), l2 = s.linkItems(logos(0)[1]); check("a click takes the place of a click", l2.count == 2 && l2[0].id == old && l2[0].raw == now[0].raw && l2[1].way == "close -1", "\(l2.map(\.look))"); _ = s.revert(r2.step, g.archive); check("on itself nothing changes", try s.paste(c, on: [carts[0]]).step.isEmpty)
    let drag = try s.copied([LinkSeat(logos(0)[1], second)]); _ = try s.paste(drag, on: [logos(0)[1]]); check("a drag comes on top", s.linkItems(logos(0)[1]).map(\.link.event) == [.click, .drag, .drag])
    // Several at once, on several layers, of which one is where it leads.
    let many = try s.copied([LinkSeat(carts[1], ids[1]), LinkSeat(logos(0)[1], second)]), inPay = try make("ROUNDED_RECTANGLE", "Pay now", pay, 20, 20, 60, 40), r3 = try s.paste(many, on: [bars[2], inPay]); check("two on each, but none that leads to its own frame", s.linkItems(bars[2]).map(\.link.event) == [.press, .drag] && s.linkItems(inPay).map(\.link.event) == [.drag] && r3.refused.count == 1, "\(s.linkItems(bars[2]).map(\.look)) \(s.linkItems(inPay).map(\.look))"); _ = s.revert(r3.step, g.archive)
    let twice = try s.paste(s.copied([LinkSeat(carts[2], ids[2]), LinkSeat(logos(0)[1], old)]), on: [bars[2]]); check("two clicks can't both be there", s.linkItems(bars[2]).count == 1 && twice.refused.count == 1); _ = s.revert(twice.step, g.archive)
    // A state only where that component is, and scrolling only in the same frame.
    let turn = try s.changeLink(a, nil, .add(.init(kind: .state, target: b.index))).id, flip = try s.copied([LinkSeat(a, turn)]); refused("a state on a plain layer") { _ = try s.paste(flip, on: [logo]) }; let on = try s.paste(flip, on: [dot]); check("a state inside the component", s.linkItems(dot).count == 1 && s.linkItems(dot)[0].goals.first?.target == b.index); _ = s.revert(on.step, g.archive)
    let down = try s.changeLink(bars[0], nil, .add(.init(kind: .scroll, target: carts[0].index))).id, slide = try s.copied([LinkSeat(bars[0], down)]); refused("scrolling to another frame") { _ = try s.paste(slide, on: [bars[1]]) }; let near = try s.paste(slide, on: [logo]); check("scrolling in the same frame", s.linkItems(logo)[0].goals.first?.target == carts[0].index); _ = s.revert(near.step, g.archive)
    // In a copy only the copy gets it, before what it has from the component.
    let leaf = copies[0].children[0], r4 = try s.paste(c, on: [leaf]); check("in a copy", s.linkItems(leaf).count == 2 && s.linkItems(leaf)[0].raw == now[0].raw && s.linkItems(leaf)[1].id == dotID && s.linkItems(copies[1].children[0]).count == 1 && s.linkItems(dot).count == 1, "\(s.linkItems(leaf).map(\.link.event))"); _ = r4
    refused("nothing selected") { _ = try s.paste(c, on: []) }; refused("nothing copied") { _ = try s.copied([LinkSeat]()) }; refused("one that is gone") { _ = try s.copied([LinkSeat(logo, Data([7]))]) }

    // In another file the frames aren't there.
    let (g2, p2) = try fresh("elsewhere"), s2 = g2.scene; defer { g2.stop() }; let box = try s2.create("ROUNDED_RECTANGLE", name: "Box", in: p2, frame: CGRect(x: 0, y: 0, width: 40, height: 40)), plain = try s.copied([LinkSeat(carts[1], ids[1])])
    _ = try s2.paste(plain, on: [box]); let far = s2.linkItems(box); check("in another file it leads nowhere yet", far.count == 1 && far[0].link.event == .press && far[0].link.lost == .unset && far[0].goals.isEmpty && far[0].steps.count == 1, "\(far.map(\.look)) \(far.map { "\(String(describing: $0.link.lost))" })")
    refused("what can't go there") { _ = try s2.paste(c, on: [box]) }; check("nothing of that is left", s2.linkItems(box).count == 1); let web = try s.changeLink(logos(1)[0], nil, .add(.init(kind: .url("https://example.com")))).id; _ = try s2.paste(s.copied([LinkSeat(logos(1)[0], web)]), on: [box]); check("an address does", s2.linkItems(box).last?.way.contains("https://example.com") == true)
    let (h2, q2) = try again(g2, "elsewhere"); defer { h2.stop() }; check("after opening there", h2.scene.linkItems(q2.children[0]).map(\.look) == s2.linkItems(box).map(\.look))
    let (h, q) = try again(g, "matching"); defer { h.stop() }; let z = h.scene; check("after opening", z.linkItems(layer(q, "Home/Bar")!.children.first { $0.p.name == "Logo" }!).count == 1 && z.linkItems(layer(q, "Home/Bar/Cart")!)[0].raw.count == 3)
    let cart = layer(q, "Home/Bar/Cart")!; check("matching after opening", z.matchingLinks(LinkSeat(cart, z.linkItems(cart)[0].id)).isEmpty && z.matchingLinks(LinkSeat(layer(q, "List/Bar/Cart")!, z.linkItems(layer(q, "List/Bar/Cart")!)[0].id)).count == 1)
    _ = was; _ = try s.changeLink(carts[0], ids[0], .removeStep(2)); _ = try s.changeLink(carts[0], ids[0], .removeStep(1)); try keep(g, "matching")
    check("the carts match again", same(s.matchingLinks(home), [(carts[1], ids[1]), (carts[2], ids[2])]), "\(carts.map { n in "\(s.likeness(n) ?? "-") \(s.linkItems(n).map(\.way))" })")
  }
  // MARK: Where flows start
  do {
    let (g, p) = try fresh("flows"), s = g.scene; defer { g.stop() }
    func make(_ t: String, _ n: String, _ q: Node, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) throws -> Node { try s.create(t, name: n, in: q, frame: CGRect(x: x, y: y, width: w, height: h)) }
    func go(_ t: Node, _ k: Link.Kind = .go) -> Link.Action { Link.Action(kind: k, target: t.index) }; func names() -> [String] { s.flows(0).map { "\($0.name) \(s.title($0.screen))" } }
    let l = try ["A", "B", "C", "D", "E", "F"].enumerated().map { i, n in try make("FRAME", n, p, CGFloat(i) * 400, 0, 300, 400) }, b = try l.map { try make("ROUNDED_RECTANGLE", "Go", $0, 20, 20, 60, 40) }; try keep(g, "flows"); let clean = s.doc.edits
    // The first connection between two frames starts a flow, in the same step.
    let r = try s.changeLinks([LinkSeat(b[0], nil)]) { _, _ in [.add(go(l[1]))] }; check("the first connection starts a flow", names() == ["Flow 1 A"], "\(names())"); let after = s.doc.edits; let back = s.revert(r.step, g.archive); check("one step for both", s.doc.edits == clean && names().isEmpty); _ = s.revert(back, g.archive); check("flow done again", s.doc.edits == after)
    _ = try s.changeLinks([LinkSeat(b[1], nil)]) { _, _ in [.add(go(l[2]))] }; check("none where one frame is connected", names() == ["Flow 1 A"]); _ = try s.changeLinks([LinkSeat(b[3], nil)]) { _, _ in [.add(go(l[0]))] }; check("none towards a connected frame", names().count == 1, "\(names())")
    // An action without a frame counts as no connection, until it gets one.
    let empty = try s.changeLinks([LinkSeat(b[4], nil)]) { _, _ in [.add(.init(kind: .back))] }; check("none for going back", names().count == 1); _ = try s.changeLinks([LinkSeat(b[4], empty.ids[0])]) { _, _ in [.step(0, go(l[5], .over))] }; check("a second flow once it leads somewhere", names() == ["Flow 1 A", "Flow 2 E"], "\(names())")
    let turn = s.linkItems(b[4])[0].id; _ = try s.changeLinks([LinkSeat(b[4], turn)]) { _, _ in [.step(0, go(l[2]))] }; check("none when it is led elsewhere", names().count == 2)
    // Several at once start one flow, and a frame that has one keeps it.
    let x = try ["X", "Y", "Z"].enumerated().map { i, n in try make("FRAME", n, p, CGFloat(i) * 400, 900, 300, 400) }, y = try x.map { try make("ROUNDED_RECTANGLE", "Go", $0, 20, 20, 60, 40) }; let many = try s.changeLinks([LinkSeat(y[0], nil), LinkSeat(y[1], nil)]) { _, _ in [.add(go(x[2]))] }; check("several at once start one", names() == ["Flow 1 A", "Flow 2 E", "Flow 3 X"], "\(names())"); _ = s.revert(many.step, g.archive)
    _ = try s.changePlay(x[1], .start("Flow 3")); check("a taken name is passed over", s.nextFlow(0) == "Flow 4"); _ = try s.changePlay(l[0], .start("Sign in")); _ = try s.changePlay(l[4], .start(nil)); check("the number goes by how many there are", s.nextFlow(0) == "Flow 4" && names() == ["Sign in A", "Flow 3 Y"], "\(s.nextFlow(0)) \(names())"); _ = try s.changePlay(x[1], .start(nil)); check("two of one", s.nextFlow(0) == "Flow 2")
    // Nested frames, sections and components.
    let room = try make("SECTION", "Room", p, 0, 1500, 1200, 600), inside = try make("FRAME", "In", room, 20, 60, 300, 400), deep = try make("FRAME", "Deep", inside, 20, 20, 100, 100), dot = try make("ROUNDED_RECTANGLE", "Dot", deep, 4, 4, 20, 20), out = try make("FRAME", "Out", room, 420, 60, 300, 400)
    let nested = try s.changeLinks([LinkSeat(dot, nil)]) { _, _ in [.add(go(out))] }; check("the frame on the page starts, also in a section", names().last == "Flow 2 In", "\(names())"); check("which frames can", s.canStart(inside) && s.canStart(l[0]) && !s.canStart(deep) && !s.canStart(dot) && !s.canStart(room)); _ = nested
    let a = try s.makeComponent([make("FRAME", "Switch", p, 2800, 0, 60, 40)]).1, two = try s.addVariant(a).1, set = a.parent!; check("no variant and no set", !s.canStart(a) && !s.canStart(two) && !s.canStart(set)); let far = try make("FRAME", "Far", p, 3200, 0, 300, 400), n = names().count; _ = try s.changeLinks([LinkSeat(a, nil)]) { _, _ in [.add(go(far))] }; check("a variant starts nothing", names().count == n)
    let copy = try s.placeCopy(of: a.index, in: l[5], at: CGPoint(x: 100, y: 100)).1; check("a copy leads on for its component", s.leadsOn(l[5].index)); _ = copy
    // Carried to another frame, with everything it has.
    let about = try s.plant(about: "From the shop", l[0]); _ = about; let was = s.flows(0).first { $0.screen == l[0].index }!, before = s.doc.edits, m = try s.moveStart(l[0], to: l[1]), now = s.flows(0).first { $0.screen == l[1].index }
    check("moved with its name, words and place", now?.name == was.name && now?.about == "From the shop" && was.about == "From the shop" && s.flows(0).first?.screen == l[1].index && !s.flows(0).contains { $0.screen == l[0].index }, "\(s.flows(0))"); let moved = s.doc.edits; let u = s.revert(m, g.archive); check("move undone", s.doc.edits == before); _ = s.revert(u, g.archive); check("move done again", s.doc.edits == moved); check("only the two change", moved.allSatisfy { [l[0].index, l[1].index].contains($0.key) || before[$0.key] == $0.value })
    refused("to a frame with a flow") { _ = try s.moveStart(l[1], to: inside) }; refused("to a nested frame") { _ = try s.moveStart(l[1], to: deep) }; refused("to a section") { _ = try s.moveStart(l[1], to: room) }; refused("to a variant") { _ = try s.moveStart(l[1], to: a) }; refused("from a frame without one") { _ = try s.moveStart(l[2], to: l[3]) }; check("on itself nothing", try s.moveStart(l[1], to: l[1]).isEmpty && s.doc.edits == moved)
    let (h, _) = try again(g, "flows"); defer { h.stop() }; check("flows after opening", h.scene.flows(0).map { "\($0.name) \(h.scene.title($0.screen)) \($0.about)" } == s.flows(0).map { "\($0.name) \(s.title($0.screen)) \($0.about)" })
  }
  // MARK: Triggers of a video
  do {
    let (g, p) = try fresh("video"), s = g.scene; defer { g.stop() }; let a = try s.create("FRAME", name: "A", in: p, frame: CGRect(x: 0, y: 0, width: 300, height: 400)), b = try s.create("FRAME", name: "B", in: p, frame: CGRect(x: 400, y: 0, width: 300, height: 400)), box = try s.create("ROUNDED_RECTANGLE", name: "Film", in: a, frame: CGRect(x: 20, y: 20, width: 200, height: 100)), other = try s.create("ROUNDED_RECTANGLE", name: "Box", in: a, frame: CGRect(x: 20, y: 140, width: 200, height: 100))
    func add(_ at: Double?) throws -> Data { let i = try s.changeLink(box, nil, .add(.init(kind: .go, target: b.index))).id; _ = try s.changeLink(box, i, .raw("event", s.video(at))); return i }
    let hit = try add(3), hit2 = try add(4.5), end = try add(nil); check("listed with their time", s.linkItems(box).map { "\($0.link.event) \($0.link.wait)" } == ["hit 3.0", "hit 4.5", "ended 0.0"], "\(s.linkItems(box).map(\.look))")
    refused("another trigger") { _ = try s.changeLink(box, hit, .when(.click, wait: 0, keys: [])) }; refused("a key instead") { _ = try s.changeLink(box, end, .keys([13])) }; let click = try s.changeLink(other, nil, .add(.init(kind: .go, target: b.index))).id; refused("a video trigger can't be chosen") { _ = try s.changeLink(other, click, .when(.ended, wait: 0, keys: [])) }
    _ = try s.changeLink(box, hit2, .step(0, .init(kind: .back))); check("what it does can change, the moment stays", s.linkItems(box)[1].link.event == .hit && s.linkItems(box)[1].link.wait == 4.5 && s.linkItems(box)[1].way == "back -1")
    let both = try s.changeLinks([LinkSeat(box, hit), LinkSeat(other, click)]) { _, _ in [.when(.press, wait: 0, keys: [])] }; check("of several only the other one", both.refused.count == 1 && s.linkItems(other)[0].link.event == .press && s.linkItems(box)[0].link.event == .hit)
    refused("on a layer without a video") { _ = try s.paste(s.copied([LinkSeat(box, end)]), on: [other]) }; check("a click fits beside them", s.freeTrigger(box) == .click); let own = try s.changeLink(box, nil, .add(.init(kind: .close))).id; check("four of them", s.linkItems(box).count == 4); _ = own
    let (h, q) = try again(g, "video"); defer { h.stop() }; check("the same after opening", h.scene.linkItems(layer(q, "A/Film")!).map { "\($0.link.event) \($0.link.wait) \($0.way)" }.prefix(3).map { $0.split(separator: " ").prefix(2).joined(separator: " ") } == ["hit 3.0", "hit 4.5", "ended 0.0"]); try keep(g, "video"); _ = try s.changeLink(box, end, .remove); check("they can be taken away", s.linkItems(box).count == 3)
  }
  // MARK: Sections
  do {
    let (g, p) = try fresh("sections"), s = g.scene; defer { g.stop() }
    func make(_ t: String, _ n: String, _ q: Node, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) throws -> Node { try s.create(t, name: n, in: q, frame: CGRect(x: x, y: y, width: w, height: h)) }
    let start = try make("FRAME", "Start", p, 0, 0, 300, 400), box = try make("ROUNDED_RECTANGLE", "To the shop", start, 20, 20, 200, 60), shop = try make("SECTION", "Shop", p, 500, 0, 1100, 1200), empty = try make("SECTION", "Empty", p, 0, 600, 300, 200)
    let late = try make("FRAME", "Pay", shop, 400, 40, 300, 400), first = try make("FRAME", "Shelf", shop, 40, 60, 300, 400), under = try make("FRAME", "Second row", shop, 40, 500, 300, 400), room = try make("SECTION", "Cellar", shop, 400, 500, 600, 600), deep = try make("FRAME", "Barrel", room, 20, 60, 300, 400), next = try make("ROUNDED_RECTANGLE", "On", first, 20, 20, 200, 60), home = try make("ROUNDED_RECTANGLE", "Home", late, 20, 20, 200, 60)
    let l = try s.changeLink(box, nil, .add(.init(kind: .go, target: shop.index))); check("a section as the goal", s.linkItems(box)[0].goals.first?.target == shop.index && s.linkItems(box)[0].link.lost == nil && s.leadsOn(start.index)); let after = s.doc.edits; let back = s.revert(l.step, g.archive); check("taken back", s.linkItems(box).isEmpty); _ = s.revert(back, g.archive); check("done again with the same bytes", s.doc.edits == after)
    refused("as an overlay") { _ = try s.changeLink(box, l.id, .step(0, .init(kind: .over, target: shop.index))) }; refused("swapped") { _ = try s.changeLink(box, l.id, .step(0, .init(kind: .swap, target: shop.index))) }; refused("the section it is in") { _ = try s.changeLink(next, nil, .add(.init(kind: .go, target: shop.index))) }; refused("the outer one from a section inside") { _ = try s.changeLink(deep, nil, .add(.init(kind: .go, target: shop.index))) }
    let into = try s.changeLink(next, nil, .add(.init(kind: .go, target: room.index))).id; check("a section in the same one", s.linkItems(next)[0].goals.first?.target == room.index); _ = into
    // What opens: the one from the left, then from the top, or the one that was there last.
    check("first the one on the left", s.opens(shop.index, seen: []) == first.index); check("then what was seen last", s.opens(shop.index, seen: [late.index, start.index]) == late.index && s.opens(shop.index, seen: [late.index, under.index, start.index]) == under.index); check("also in a section inside", s.opens(shop.index, seen: [deep.index]) == deep.index && s.opens(room.index, seen: [late.index]) == deep.index)
    check("nothing in an empty one", s.opens(empty.index, seen: [first.index]) == nil); check("a frame opens itself", s.opens(late.index, seen: [first.index]) == late.index && s.opens(home.index, seen: []) == late.index); let hide = try s.change([(first, [.visible(false)])]); check("not one that is hidden", s.opens(shop.index, seen: []) == under.index); _ = s.revert(hide, g.archive)
    let flow = try s.changeLinks([LinkSeat(home, nil)]) { _, _ in [.add(.init(kind: .go, target: start.index))] }; check("a frame that a section leads on from", s.linkItems(home).count == 1); _ = flow
    _ = try s.changePlay(start, .start("Flow 1")); let (h, q) = try again(g, "sections"); defer { h.stop() }; check("after opening", h.scene.linkItems(layer(q, "Start/To the shop")!)[0].goals.first?.target.map(h.scene.title) == "Shop" && h.scene.opens(layer(q, "Shop")!.index, seen: []).map(h.scene.title) == "Shelf"); try keep(g, "sections")
  }
  // MARK: How a page is played
  do {
    let (g, p) = try fresh("setting"), s = g.scene; defer { g.stop() }; check("no frames, no shape", !s.playSetting(0).wide && s.playSetting(0).device == .none); let a = try s.create("FRAME", name: "A", in: p, frame: CGRect(x: 0, y: 0, width: 1920, height: 1080)); _ = try s.create("FRAME", name: "B", in: p, frame: CGRect(x: 0, y: 2000, width: 1280, height: 720)); check("all slides", s.playSetting(0).wide)
    _ = try s.change([(a, [.resize(CGSize(width: 1920, height: 1200))])]); check("one that isn't", !s.playSetting(0).wide)
    for (t, d) in [("PRESENTATION", PlaySetting.Device.presentation), ("CUSTOM", .custom), ("PRESET", .preset)] { let r = try s.plant(device: t, CGSize(width: 390, height: 844)); check("device \(t)", s.playSetting(0).device == d && s.playSetting(0).size == CGSize(width: 390, height: 844)); _ = s.revert(r, g.archive) }; check("device gone again", s.playSetting(0).device == .none); try keep(g, "large"); _ = try s.plant(device: "CUSTOM", CGSize(width: 390, height: 844)); try keep(g, "custom")
  }
  print("\(ok) passed, \(bad) failed"); return bad == 0
}
