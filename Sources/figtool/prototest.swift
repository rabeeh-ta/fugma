import Foundation
import CoreGraphics
import FigCodec

/// figtool folder prototest [kept.fig] : the order of actions, states of components around a layer, keys pressed together, modes of overlays, all interactions of a page removed.
/// Everything is made here, exported, opened again and played. `kept.fig` gets the design of the first part, to try by hand.
func protoTest(_ dir: URL, _ kept: URL?) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); var files: [URL] = []; defer { for f in files { try? fm.removeItem(at: f) } }
  func file(_ n: String) -> URL { let u = dir.appendingPathComponent(n + ".fig"); files.append(u); return u }
  func fresh(_ n: String) throws -> (Engine, Node) { let u = file(n); try Blank.write(to: u); let g = try Engine(u), p = try g.scene.page(0); g.scene.shown = p; return (g, p) }
  func again(_ g: Engine, _ n: String) throws -> (Engine, Node) { let u = file(n + "-out"); try g.scene.export(from: g.archive, to: u, changes: g.scene.doc.changes); let h = try Engine(u), p = try h.scene.page(0); h.scene.shown = p; return (h, p) }
  func refused(_ w: String, _ f: () throws -> Void) { do { try f(); check(w + ": refused", false) } catch { check(w, error is Refusal, "\(error)") } }
  func layer(_ p: Node, _ way: String) -> Node? { var n: Node? = p; for w in way.split(separator: "/") { n = n?.children.first { $0.p.name == String(w) } }; return n }

  // MARK: The order of actions
  do {
    let (g, p) = try fresh("order"), s = g.scene; defer { g.stop() }
    func make(_ t: String, _ n: String, _ q: Node, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) throws -> Node { try s.create(t, name: n, in: q, frame: CGRect(x: x, y: y, width: w, height: h)) }
    let one = try make("FRAME", "One", p, 0, 0, 300, 400), two = try make("FRAME", "Two", p, 400, 0, 300, 400), three = try make("FRAME", "Three", p, 800, 0, 300, 400), card = try make("ROUNDED_RECTANGLE", "Card", one, 20, 20, 100, 60)
    let id = try s.changeLink(card, nil, .add(.init(kind: .go, target: two.index))).id; _ = try s.plant(card, id, [.conditional(then: two.index, otherwise: three.index), .variable, .video(card.index)]); _ = try s.changeLink(card, id, .step(4, .init(kind: .url("https://example.com"))))
    func item(_ n: Node) -> LinkItem { s.linkItems(n).first { $0.id == id }! }; let raw = item(card).raw; check("five actions", raw.count == 5)
    func words(_ i: LinkItem) -> [String] { i.steps.map { switch $0 { case .does(let a): return "\("\(a.kind)".prefix(3))"; case .nowhere: return "nowhere"; case .other(let n): return n } } }
    check("by their names", words(item(card)) == ["go", "Conditional", "Set variable", "Set to specific time", "url"], "\(words(item(card)))")
    // Every way to move one, always the same bytes in another order, and back with one undo.
    for a in 0..<5 { for b in 0...5 where b != a && b != a + 1 { let was = s.doc.edits, st = try s.changeLink(card, id, .moveStep(a, to: b)).step; var want = raw; let d = want.remove(at: a); want.insert(d, at: b > a ? b - 1 : b)
      check("from \(a) to \(b)", item(card).raw == want && item(card).id == id); check("from \(a) to \(b), nothing else is written", Set(s.doc.edits.keys) == Set(was.keys) && was.allSatisfy { $0.key == card.index || s.doc.edits[$0.key] == $0.value })
      let back = s.revert(st, g.archive); check("from \(a) to \(b), undone", s.doc.edits == was); _ = s.revert(back, g.archive); check("from \(a) to \(b), done again", item(card).raw == want); _ = s.revert(st, g.archive) } }
    for (a, b) in [(0, 0), (0, 1), (4, 5), (5, 0), (-1, 2), (0, 6)] { let was = s.doc.edits, st = try s.changeLink(card, id, .moveStep(a, to: b)).step; check("\(a) to \(b) does nothing", s.doc.edits == was && item(card).raw == raw); _ = s.revert(st, g.archive); check("\(a) to \(b), undone", s.doc.edits == was) }
    check("one arrow for each place", item(card).goals.map(\.target) == [two.index]); _ = try s.changeLink(card, id, .moveStep(0, to: 5)); check("the link still leads to the same screen", { if case .does(let a)? = item(card).lead { return a.target == two.index }; return false }())
    check("an unknown first one can go on its own", { let st = try! s.changeLink(card, id, .removeStep(0)).step; let l = item(card).raw; _ = s.revert(st, g.archive); return l == [raw[2], raw[3], raw[4], raw[0]] }())
    // Two with the same trigger on one layer: only the one that was meant changes.
    let twin = try s.changeLink(card, nil, .add(.init(kind: .back))).id; _ = try s.changeLink(card, twin, .step(1, .init(kind: .close))); _ = try s.changeLink(card, twin, .moveStep(1, to: 0))
    check("the other link is as it was", item(card).raw == [raw[1], raw[2], raw[3], raw[4], raw[0]]); check("the second one turned round", s.linkItems(card).last.map { words($0) } == ["clo", "bac"], "\(s.linkItems(card).last.map { words($0) } ?? [])")

    // In a copy: only the copy changes, and what says nothing about itself stays what it is.
    let plate = try make("FRAME", "Plate", one, 20, 120, 120, 80), knob = try make("ROUNDED_RECTANGLE", "Knob", plate, 10, 10, 40, 40), main = try s.makeComponent([plate]).1, inner = main.children[0]; _ = knob
    let deep = try s.changeLink(inner, nil, .add(.init(kind: .go, target: three.index))).id; _ = try s.plant(inner, deep, [.conditional(then: three.index, otherwise: two.index), .silent]); let above = s.linkItems(inner)[0].raw
    let copy = try s.duplicate([main], by: CGPoint(x: 0, y: 100)).1[0], leaf = copy.children[0]; check("a copy has the same three", s.linkItems(leaf).first?.raw == above)
    let was = s.doc.edits, st = try s.changeLink(leaf, deep, .moveStep(2, to: 0)).step, l = s.linkItems(leaf)
    check("moved in the copy", l.count == 1 && l[0].raw.count == 3 && l[0].raw[1] == above[0] && l[0].raw[2] == above[1], "\(words(l[0]))"); check("the silent one didn't become a link", words(l[0]) == ["nowhere", "go", "Conditional"], "\(words(l[0]))")
    check("the component is as it was", s.linkItems(inner)[0].raw == above && Set(s.doc.edits.keys) == Set(was.keys) && was.allSatisfy { $0.key == copy.index || s.doc.edits[$0.key] == $0.value }); _ = s.revert(st, g.archive); check("undone in the copy", s.doc.edits == was && s.linkItems(leaf).first?.raw == above); _ = try s.changeLink(leaf, deep, .moveStep(2, to: 0))
    let ownID = try s.changeLink(main, nil, .add(.init(kind: .back))).id; _ = try s.plant(main, ownID, [.variable, .animation]); _ = try s.changeLink(copy, ownID, .moveStep(1, to: 3)); check("on a copy itself", s.linkItems(copy).first.map { words($0) } == ["bac", "Animation", "Set variable"] && s.linkItems(main).first.map { words($0) } == ["bac", "Set variable", "Animation"], "\(s.linkItems(copy).first.map { words($0) } ?? [])")

    let (h, q) = try again(g, "order"); defer { h.stop() }; let z = h.scene
    for (w, n) in [("One/Card", card), ("One/Plate", main)] { let m = layer(q, w); check("\(w) after opening", m.map { z.linkItems($0).map(\.raw) } == s.linkItems(n).map(\.raw)) }
    let copies = layer(q, "One")!.children.filter { $0.p.type == "INSTANCE" }; check("the copy after opening", copies.count == 1 && z.linkItems(copies[0]).map(\.raw) == s.linkItems(copy).map(\.raw) && z.linkItems(copies[0].children[0]).map(\.raw) == s.linkItems(leaf).map(\.raw))
    // The player gets them in the same order, without those it can't do. Conditions it can.
    let stage = try h.sync { try Stage(z, screen: layer(q, "One")!.index, ground: z.pages[0]) }; var c: Node?; h.sync { stage.each { if $0.p.name == "Card" { c = $0 }; return true } }
    check("played in that order", c.map { n in h.sync { stage.links(n) }.first?.actions.map { "\("\($0.kind)".prefix(3))" } } == ["whe", "set", "url", "go"], "\(c.map { n in h.sync { stage.links(n) }.first?.actions.map { "\($0.kind)" } ?? [] } ?? [])")
    if let kept { try? fm.removeItem(at: kept); try fm.copyItem(at: files.last!, to: kept) }
  }
  // MARK: States of the components around a layer
  do {
    let (g, p) = try fresh("states"), s = g.scene; defer { g.stop() }
    func make(_ t: String, _ n: String, _ q: Node, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) throws -> Node { try s.create(t, name: n, in: q, frame: CGRect(x: x, y: y, width: w, height: h)) }
    // A switch with two states that turns itself on, inside a panel with two states of its own.
    let off = try s.makeComponent([make("FRAME", "Switch", p, 0, 600, 40, 40)]).1, on = try s.addVariant(off).1, small = off.parent!; let turns = try s.changeLink(off, nil, .add(.init(kind: .state, target: on.index))).id
    let shut = try s.makeComponent([make("FRAME", "Panel", p, 300, 600, 200, 100)]).1, dot = try make("ROUNDED_RECTANGLE", "Dot", shut, 150, 10, 20, 20), open = try s.addVariant(shut).1, big = shut.parent!
    let knob = try s.placeCopy(of: off.index, in: p, at: CGPoint(x: off.pageFrame.midX, y: off.pageFrame.midY)).1; _ = try s.move([knob], into: shut, at: 0); check("the switch is a copy inside the closed panel", knob.p.type == "INSTANCE" && knob.parent === shut && s.component(of: knob) == off.index)
    let sets = s.stateSets(knob); check("the states of both, its own first", sets.map(\.set) == [small.index, big.index] && sets.map(\.now) == [off.index, shut.index] && sets.map(\.states) == [[off.index, on.index], [shut.index, open.index]], "\(sets)"); check("all of them can be chosen", s.statesNear(knob) == [off.index, on.index, shut.index, open.index])
    check("the nearest other one is offered", s.otherState(knob) == on.index && s.otherState(dot) == open.index && s.otherState(shut) == open.index); check("a plain layer has those of the panel", s.stateSets(dot).map(\.set) == [big.index]); check("a frame has none", s.stateSets(p.children[0]).isEmpty || p.children[0].p.type != "FRAME" || s.isVariantSet(p.children[0]))
    check("an arrow between states of the panel", s.drawn(knob, to: open.index) && s.drawn(dot, to: open.index)); check("none to a state of the switch itself", !s.drawn(knob, to: on.index))
    let was = s.doc.edits; var a = Link.Action(kind: .state, target: open.index); a.move = "SMART_ANIMATE"; a.time = 0.2; let made = try s.changeLink(knob, nil, .add(a)); let id = made.id
    check("nothing else is written", s.doc.edits.allSatisfy { $0.key == knob.index || was[$0.key] == $0.value }); let now = s.doc.edits; _ = s.revert(made.step, g.archive); check("undone", s.doc.edits == was); _ = try s.changeLink(knob, nil, .add(a)); _ = now
    let newest = s.linkItems(knob).first { $0.id != turns }; check("made again", { if case .does(let b)? = newest?.steps.first, case .state = b.kind { return b.target == open.index }; return false }()); _ = id
    refused("a state of something it isn't in") { _ = try s.changeLink(off, nil, .add(.init(kind: .state, target: open.index))) }; refused("a screen as a state") { _ = try s.changeLink(knob, nil, .add(.init(kind: .state, target: p.index))) }
    // On a page, played: a click on the switch opens the panel, and doesn't turn the switch on as well.
    let one = try make("FRAME", "One", p, 0, 0, 300, 400), copy = try s.placeCopy(of: shut.index, in: p, at: CGPoint(x: shut.pageFrame.midX, y: shut.pageFrame.midY)).1; _ = try s.move([copy], into: one, at: 0); check("a panel on a screen", copy.parent === one && copy.p.type == "INSTANCE")
    let deep = copy.children.first { $0.p.type == "INSTANCE" }; check("inside a copy, both again", deep.map { s.stateSets($0).map(\.set) } == [small.index, big.index]); check("no arrow from inside a copy", deep.map { s.drawn($0, to: open.index) } == false)
    func played(_ w: String, _ z: Engine, _ screen: Int, _ page: Int, _ want: [String], _ open: Int) throws {
      try z.sync { let st = try Stage(z.scene, screen: screen, ground: page); var knob: Node?; st.each { if $0.p.type == "INSTANCE", $0.parent?.p.type == "INSTANCE" { knob = $0 }; return true }
        guard let knob else { return check("\(w): the switch is there", false) }; let l = st.links(knob).filter { $0.event == .click }; check("\(w): one click, not two", l.count == want.count && l.flatMap(\.actions).map { z.scene.title($0.target ?? 0) } == want, "\(l.flatMap(\.actions).map { z.scene.title($0.target ?? 0) })")
        guard let t = l.first?.actions.first?.target, let h = st.holder(knob, t) else { return check("\(w): something to change", false) }; check("\(w): the panel changes, not the switch", h === knob.parent && t == open); check("\(w): it shows the other state", try st.show(h, t).map { st.state($0.node) } == open) } }
    try played("played", g, one.index, p.index, [s.title(open.index)], open.index)
    // Another trigger is not in the way of what the switch does itself.
    let other = try s.changeLink(knob, newest!.id, .when(.hover, wait: 0, keys: [])).step; g.sync { let st = try? Stage(s, screen: one.index, ground: p.index); var l: [Link] = []; st?.each { if $0.p.type == "INSTANCE", $0.parent?.p.type == "INSTANCE" { l = st!.links($0) }; return true }; check("both with different triggers", Set(l.map(\.event)) == [.click, .hover], "\(l.map(\.event))") }; _ = s.revert(other, g.archive)
    let (h, q) = try again(g, "states"); defer { h.stop() }; let z = h.scene; guard let one2 = layer(q, "One"), let shut2 = q.children.first(where: { $0.p.name == "Panel" })?.children.first, let open2 = q.children.first(where: { $0.p.name == "Panel" })?.children.last else { check("everything is there after opening", false); return false }
    check("the same after opening", z.stateSets(shut2.children.first { $0.p.type == "INSTANCE" }!).map(\.states.count) == [2, 2]); try played("after opening", h, one2.index, q.index, [z.title(open2.index)], open2.index)
    if let kept { let u = kept.deletingLastPathComponent().appendingPathComponent("states.fig"); try? fm.removeItem(at: u); try fm.copyItem(at: files.last!, to: u) }
    // What a component changes, its copies change too, unless they say something else. What it loses, they lose.
    func leads(_ n: Node, _ id: Data) -> Int? { if case .does(let a)? = s.linkItems(n).first(where: { $0.id == id })?.steps.first { return a.target }; return nil }
    let third = try s.addVariant(on).1; let aimed = try s.changeLink(off, turns, .step(0, .init(kind: .state, target: third.index))).step; check("a copy follows its component", leads(knob, turns) == third.index, "\(leads(knob, turns) ?? -1)")
    let mine = try s.changeLink(knob, turns, .step(0, .init(kind: .state, target: on.index))).step; check("a copy that says something else", leads(knob, turns) == on.index && leads(off, turns) == third.index); let late = try s.changeLink(off, turns, .step(0, .init(kind: .state, target: on.index))).step; let far = try s.changeLink(knob, turns, .step(0, .init(kind: .state, target: third.index))).step; check("and keeps to it", leads(knob, turns) == third.index && leads(off, turns) == on.index)
    for t in [far, late, mine, aimed] { _ = s.revert(t, g.archive) }; check("all undone", leads(knob, turns) == on.index)
    let quiet = try s.changeLink(knob, turns, .raw("event", Data([0]))).step; check("an empty trigger means the one of the component", s.linkItems(knob).first { $0.id == turns }?.link.event == .click && s.linkItems(knob).count == 2); _ = s.revert(quiet, g.archive)
    let lamp = try s.makeComponent([make("FRAME", "Lamp", p, 600, 600, 40, 40)]).1; let swap = try s.swap(knob, to: lamp.index); check("its own link stays when the component is swapped", s.linkItems(knob).map(\.id) == [newest!.id], "\(s.linkItems(knob).count)"); _ = s.revert(swap, g.archive); check("swapped back", s.linkItems(knob).count == 2)
    let click = try s.changeLink(off, turns, .remove); check("gone from the copy as well", !s.linkItems(knob).contains { $0.id == turns }, "\(s.linkItems(knob).count)"); _ = s.revert(click.step, g.archive); check("and back", s.linkItems(knob).contains { $0.id == turns })
  }
  // MARK: Keys pressed together
  do {
    for (place, plain, want) in [(40, "k", 75), (40, nil, 75), (18, "&", 49), (24, "=", 187), (43, ",", 188), (47, ".", 190), (27, "-", 189), (36, "\r", 13), (76, "\u{3}", 13), (53, "\u{1b}", 27), (49, " ", 32), (48, "\t", 9), (51, "\u{7f}", 8), (117, nil, 46), (123, nil, 37), (126, nil, 38), (124, nil, 39), (125, nil, 40), (122, nil, 112), (111, nil, 123), (115, nil, 36), (119, nil, 35), (116, nil, 33), (121, nil, 34), (82, "0", 96), (12, "a", 65), (0, "q", 81), (3, "ф", 70)] as [(UInt16, String?, Int)] { check("key \(place)", Keys.code(place, plain) == want, "\(Keys.code(place, plain) ?? -1)") }
    check("a key nobody has a number for", Keys.code(200, nil) == nil && Keys.code(200, "é") == nil); check("⌘ on both sides", Keys.modifier(55) == 91 && Keys.modifier(54) == 91 && Keys.modifier(40) == nil)
    for (l, want) in [([16, 75], "⇧ K"), ([75, 16], "⇧ K"), ([91, 16, 18, 17, 13], "⌃ ⌥ ⇧ ⌘ Return"), ([188], ","), ([44], ","), ([112], "F1"), ([97], "Num 1"), ([93, 65], "⌘ A"), ([255], "Key 255"), ([49], "1")] as [([Int], String)] { check("called \(want)", Keys.name(l) == want, Keys.name(l)) }
    func link(_ l: [Int]) -> Link { var k = Link(event: .key); k.keys = l; return k }
    let k = link([75]), sk = link([16, 75]), s1 = link([16]), jk = link([74, 75]), ck = link([91, 75]), old = link([93, 75]); var d = KeysDown()
    func now(_ w: String, _ want: [Link]) { let all = [k, sk, s1, jk, ck, old]; check("keys: " + w, all.filter { $0.answers(d) }.map(\.keys) == want.map(\.keys), "\(all.filter { $0.answers(d) }.map(\.keys))") }
    now("nothing is down", []); d.press(40, 75, []); now("K alone", [k]); d.release(40); now("let go", []); check("⇧ goes down", d.turn(16, [16])); now("⇧ alone", [s1]); d.press(40, 75, [16]); now("⇧K, and not K alone", [sk])
    d.release(40); check("⇧ goes up, that starts nothing", !d.turn(16, [])); now("all are up", []); _ = d.turn(16, [16]); check("the other ⇧ as well", !d.turn(16, [16])); d.letGo()
    d.press(38, 74, []); now("J alone does nothing", []); d.press(40, 75, []); now("J held and K", [k, jk]); d.press(40, 75, []); now("K repeated", [k, jk]); d.release(38); d.press(40, 75, []); now("J let go", [k]); d.release(40)
    _ = d.turn(18, [18]); d.press(40, 75, [18]); now("another modifier stops it", []); d.letGo(); _ = d.turn(91, [91]); d.press(38, 74, [91]); d.press(40, 75, [91]); now("⌘K, on either side", [ck, old]); _ = d.turn(91, []); d.press(40, 75, []); now("J wasn't left behind by ⌘", [k]); d.letGo(); now("the window lost the keyboard", [])
    d.press(38, 74, []); d.letGo(); d.press(40, 75, []); now("a key let go elsewhere", [k]); var pad = link([75]); pad.pad = true; check("a gamepad's button is no key", !pad.answers(d)); check("no keys, no start", !link([]).answers(d))
    var c = KeyCatch(); check("waits", c.turn([16]) == nil && c.held == [16]); check("shows both", c.turn([16, 17]) == nil && c.held == [17, 16]); check("whole at the first other key", c.press(75, [16, 17]) == [17, 16, 75]); check("one alone, once it is let go", c.turn([17]) == [17, 16]); c = KeyCatch(); check("nothing from nothing", c.turn([]) == nil && c.press(75, []) == [75])

    let (g, p) = try fresh("keys"), s = g.scene; defer { g.stop() }; func make(_ t: String, _ n: String, _ q: Node, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) throws -> Node { try s.create(t, name: n, in: q, frame: CGRect(x: x, y: y, width: w, height: h)) }
    let one = try make("FRAME", "One", p, 0, 0, 300, 400), two = try make("FRAME", "Two", p, 400, 0, 300, 400), three = try make("FRAME", "Three", p, 800, 0, 300, 400), box = try make("ROUNDED_RECTANGLE", "Box", one, 20, 20, 60, 60)
    let a = try s.changeLink(one, nil, .add(.init(kind: .go, target: two.index))).id; _ = try s.changeLink(one, a, .when(.key, wait: 0, keys: [13])); let was = s.doc.edits, st = try s.changeLink(one, a, .keys([16, 75])).step
    check("two keys", s.linkItems(one)[0].link.keys == [16, 75] && s.linkItems(one)[0].link.event == .key); check("only that layer", s.doc.edits.allSatisfy { $0.key == one.index || was[$0.key] == $0.value }); _ = s.revert(st, g.archive); check("undone", s.doc.edits == was); _ = try s.changeLink(one, a, .keys([16, 75]))
    let b = try s.changeLink(one, nil, .add(.init(kind: .go, target: three.index))).id; _ = try s.changeLink(one, b, .when(.key, wait: 0, keys: [75])); let e = try s.changeLink(box, nil, .add(.init(kind: .go, target: two.index))).id; _ = try s.changeLink(box, e, .raw("event", s.pad([3])))
    check("a gamepad's button", s.linkItems(box)[0].link.pad && s.linkItems(box)[0].link.keys == [3]); let held = s.doc.edits; _ = try s.changeLink(box, e, .when(.key, wait: 0, keys: [3])); check("stays one as long as nobody chooses a key", s.doc.edits == held); let typed = try s.changeLink(box, e, .keys([3])).step; check("and is a key from then on", !s.linkItems(box)[0].link.pad); _ = s.revert(typed, g.archive)
    let (h, q) = try again(g, "keys"); defer { h.stop() }; let z = h.scene, first = layer(q, "One")!; check("after opening", z.linkItems(first).map(\.link.keys) == [[16, 75], [75]] && z.linkItems(first.children[0])[0].link.pad)
    try h.sync { let stage = try Stage(z, screen: first.index, ground: q.index), l = stage.links(stage.screen); var d = KeysDown(); d.press(40, 75, []); check("K plays its own link", l.filter { $0.answers(d) }.map(\.keys) == [[75]]); d.press(40, 75, [16]); check("⇧K plays the other", l.filter { $0.answers(d) }.map(\.keys) == [[16, 75]]) }
    if let kept { let u = kept.deletingLastPathComponent().appendingPathComponent("keys.fig"); try? fm.removeItem(at: u); try fm.copyItem(at: files.last!, to: u) }
  }
  // MARK: An overlay takes over the mode of the frame that opens it
  do {
    let (g, p) = try fresh("modes"), s = g.scene, m = s.modes; defer { g.stop() }; func make(_ t: String, _ n: String, _ q: Node, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) throws -> Node { try s.create(t, name: n, in: q, frame: CGRect(x: x, y: y, width: w, height: h)) }
    let theme = try m.addSet("Theme", modes: ["Light", "Dark"]).1, size = try m.addSet("Size", modes: ["Small", "Large"]).1, light = m.modes(of: theme)[0].id, dark = m.modes(of: theme)[1].id, large = m.modes(of: size)[1].id
    let ground = try m.add([.init("ground", .color, [.color([1, 1, 1, 1]), .color([0, 0, 0, 1])])], to: theme).1[0], round = try m.add([.init("round", .number, [.number(2), .number(12)])], to: size).1[0]
    func paint(_ n: Node) throws { _ = try s.edit(n, .paint(.fills, .follow(0, ground))) }
    let day = try make("FRAME", "Day", p, 0, 0, 300, 400), night = try make("FRAME", "Night", p, 400, 0, 300, 400), both = try make("FRAME", "Both", p, 800, 0, 300, 400), inner = try make("ROUNDED_RECTANGLE", "Button", night, 20, 20, 60, 30), third = try make("ROUNDED_RECTANGLE", "Button", day, 20, 20, 60, 30)
    let sheet = try make("FRAME", "Sheet", p, 0, 600, 200, 100), chip = try make("ROUNDED_RECTANGLE", "Chip", sheet, 10, 10, 40, 40), own = try make("FRAME", "Own", p, 300, 600, 200, 100); for n in [day, night, both, sheet, chip, own] { try paint(n) }; let more = try make("ROUNDED_RECTANGLE", "More", own, 5, 5, 20, 20); try paint(more)
    _ = try m.choose(dark, for: theme, on: [night, both]); _ = try m.choose(large, for: size, on: [both]); _ = try m.choose(light, for: theme, on: [own])
    // A copy that opens by itself, with two states.
    let base = try s.makeComponent([make("FRAME", "Card", p, 900, 600, 100, 60)]).1; try paint(base); let other = try s.addVariant(base).1; let card = try s.placeCopy(of: base.index, in: p, at: CGPoint(x: base.pageFrame.midX, y: base.pageFrame.midY)).1; _ = try s.move([card], into: p, at: 0)
    func color(_ n: Node?) -> [CGFloat]? { n?.p.fills?.first.map { Array($0.color.prefix(3)) } }; let white: [CGFloat] = [1, 1, 1], black: [CGFloat] = [0, 0, 0]; _ = round
    let was = s.doc.edits
    func opened(_ z: Scene, _ page: Int, _ screen: Int, _ button: String?, _ over: Int, _ f: (Stage, Node) throws -> Void) throws { let st = try Stage(z, screen: screen, ground: page); var b: Node?; st.each { if $0.p.name == button { b = $0 }; return true }; let o = try st.open(over, view: CGRect(x: 0, y: 0, width: 300, height: 400), from: b, offset: nil); try f(st, o.node) }
    func all(_ w: String, _ g: Engine, _ page: Int, _ i: (day: Int, night: Int, both: Int, sheet: Int, own: Int, card: Int, other: Int)) throws { try g.sync { let z = g.scene
      try opened(z, page, i.day, "Button", i.sheet) { _, o in check("\(w): light over light", color(o) == white && color(o.children.first) == white, "\(color(o) ?? [])") }
      try opened(z, page, i.night, "Button", i.sheet) { st, o in check("\(w): dark over dark, and what is in it", color(o) == black && color(o.children.first) == black, "\(color(o) ?? []) \(color(o.children.first) ?? [])"); check("\(w): the screen stays dark", color(st.screen) == black)
        // One over the other: the second takes it from the first. Swapped, it is the same.
        let two = try st.open(i.sheet, view: CGRect(x: 0, y: 0, width: 300, height: 400), from: o.children.first, offset: nil); check("\(w): from an overlay", color(two.node) == black); let held = st.modes(at: two.node.children.first); st.close(); let swapped = try st.open(i.card, view: .init(x: 0, y: 0, width: 300, height: 400), from: nil, offset: nil, modes: held); check("\(w): swapped", color(swapped.node) == black)
        // It opens another state by itself and stays dark.
        let shown = try st.show(swapped.node, i.other); check("\(w): in another state", shown.map { color($0.node) == black && st.state($0.node) == i.other } == true && color(st.over.last?.node) == black) }
      try opened(z, page, i.night, nil, i.sheet) { _, o in check("\(w): after a delay on the screen", color(o) == black) }
      try opened(z, page, i.night, "Button", i.own) { _, o in check("\(w): what it says itself stays", color(o) == white && color(o.children.first) == white, "\(color(o) ?? [])") }
      try opened(z, page, i.day, "Button", i.sheet) { st, _ in st.close(); _ = try st.open(i.sheet, view: .init(x: 0, y: 0, width: 300, height: 400), from: nil, offset: nil); check("\(w): light again", color(st.over.last?.node) == white) }
      check("\(w): two sets at once", try { let st = try Stage(z, screen: i.both, ground: page); return Set(st.modes(at: st.screen).values) == [dark, large] }()) } }
    try all("now", g, p.index, (day.index, night.index, both.index, sheet.index, own.index, card.index, other.index)); check("playing writes nothing", s.doc.edits == was); check("the design stays light", color(sheet) == white); _ = (inner, third)
    let (h, q) = try again(g, "modes"); defer { h.stop() }; func at(_ w: String) -> Int { layer(q, w)?.index ?? -1 }; let set = q.children.first { h.scene.isVariantSet($0) }
    if let set, let copy = q.children.first(where: { $0.p.type == "INSTANCE" }) { let to = set.children.first { h.scene.component(of: copy) != $0.index }!.index; try all("after opening", h, q.index, (at("Day"), at("Night"), at("Both"), at("Sheet"), at("Own"), copy.index, to)) } else { check("a copy after opening", false) }
    // A frame in a section takes the section's mode along, a page's mode is the same for both.
    let room = try make("SECTION", "Room", p, 0, 1000, 600, 600); _ = try m.choose(dark, for: theme, on: [room]); let hall = try make("FRAME", "Hall", room, 20, 20, 300, 400), door = try make("ROUNDED_RECTANGLE", "Door", hall, 10, 10, 50, 50); try paint(hall); _ = door
    try g.sync { try opened(s, p.index, hall.index, "Door", sheet.index) { _, o in check("from a frame in a dark section", color(o) == black, "\(color(o) ?? [])") } }
    _ = try m.choose(dark, for: theme, on: [p]); try g.sync { try opened(s, p.index, day.index, "Button", sheet.index) { _, o in check("a dark page", color(o) == black) }; _ = try m.choose(light, for: theme, on: [day]); try opened(s, p.index, day.index, "Button", sheet.index) { _, o in check("a light frame on a dark page opens a light one", color(o) == white) } }
    if let kept { _ = try m.choose(nil, for: theme, on: [p, day]); let id = try s.changeLink(inner, nil, .add({ var a = Link.Action(kind: .over, target: sheet.index); a.move = "INSTANT_TRANSITION"; return a }())).id; _ = id; _ = try s.changeLink(third, nil, .add(.init(kind: .over, target: sheet.index))); _ = try s.changeLink(chip, nil, .add(.init(kind: .swap, target: own.index)))
      let u = kept.deletingLastPathComponent().appendingPathComponent("modes.fig"); try? fm.removeItem(at: u); try s.export(from: g.archive, to: u, changes: s.doc.changes) }
  }
  // MARK: Flows and what is said about them
  do {
    let (g, p) = try fresh("flows"), s = g.scene; defer { g.stop() }; var l: [Node] = []
    for (i, n) in ["Sign in", "Browse", "A flow with a name that is far too long for the list beside the prototype", "Plain"].enumerated() { let f = try s.create("FRAME", name: n, in: p, frame: CGRect(x: 500 * CGFloat(i), y: 0, width: 400, height: 600)); l.append(f); _ = try s.changePlay(f, .start(n)) }
    for (i, n) in l.enumerated() { let b = try s.create("ROUNDED_RECTANGLE", name: "Next", in: n, frame: CGRect(x: 40, y: 40, width: 120, height: 60)); _ = try s.changeLink(b, nil, .add(.init(kind: .go, target: l[(i + 1) % l.count].index))); _ = try s.create("ROUNDED_RECTANGLE", name: "Mark \(i)", in: n, frame: CGRect(x: 40, y: 200, width: 40 + 60 * CGFloat(i), height: 40)) }
    check("nothing said yet", s.flows(0).map(\.about) == ["", "", "", ""]); let was = s.doc.edits
    let st = try s.plant(about: "Start here. Sign in with any name,\nthen look around.", l[0]); _ = try s.plant(about: "What a shop looks like once you are in, with a long text that needs more than two lines beside the prototype, so that it can be read in full.", l[1])
    check("what is said about a flow", s.flows(0)[0].about.hasPrefix("Start here.") && s.flows(0)[0].about.contains("\n") && s.flows(0)[2].about.isEmpty, "\(s.flows(0).map(\.about))"); check("in the designer's order", s.flows(0).map(\.screen) == l.map(\.index))
    _ = try s.changePlay(l[1], .start("Shop")); check("renaming keeps what is said", s.flows(0)[1].name == "Shop" && s.flows(0)[1].about.hasPrefix("What a shop"))
    let (h, _) = try again(g, "flows"); defer { h.stop() }; check("after opening", h.scene.flows(0).map(\.about) == s.flows(0).map(\.about) && h.scene.flows(0).map(\.name) == s.flows(0).map(\.name)); _ = s.revert(st, g.archive); check("undone", s.flows(0)[0].about.isEmpty && s.doc.edits[l[0].index] == was[l[0].index])
    // For playing by hand: the last screen fades to the first one, and only then opens a small one over it.
    let small = try s.create("FRAME", name: "Small", in: p, frame: CGRect(x: 0, y: 800, width: 200, height: 160)), end = l[3].children[0], way = s.linkItems(end)[0].id; _ = try s.create("ROUNDED_RECTANGLE", name: "Lid", in: small, frame: CGRect(x: 20, y: 20, width: 160, height: 40))
    var fade = Link.Action(kind: .go, target: l[0].index); fade.move = "DISSOLVE"; fade.time = 0.5; _ = try s.changeLink(end, way, .step(0, fade)); _ = try s.changeLink(end, way, .step(1, .init(kind: .over, target: small.index)))
    check("one after the other", s.linkItems(end).count == 1 && s.linkItems(end)[0].link.actions.map(\.target) == [l[0].index, small.index], "\(s.linkItems(end)[0].link.actions.map(\.target))")
    if let kept { _ = try s.plant(about: "Start here. Sign in with any name,\nthen look around.", l[0]); let u = kept.deletingLastPathComponent().appendingPathComponent("flows.fig"); try? fm.removeItem(at: u); try s.export(from: g.archive, to: u, changes: s.doc.changes) }
  }
  // For looking at by hand: more flows than fit beside a prototype.
  if let kept {
    let (g, p) = try fresh("many"), s = g.scene; defer { g.stop() }
    for i in 1...40 { let f = try s.create("FRAME", name: "Flow \(i)", in: p, frame: CGRect(x: 300 * CGFloat(i), y: 0, width: 200, height: 300)); _ = try s.changePlay(f, .start("Flow \(i)")); if i % 3 == 0 { _ = try s.plant(about: "Two lines of text about flow \(i), so that the rows aren't all of the same height.", f) } }
    let u = kept.deletingLastPathComponent().appendingPathComponent("many.fig"); try? fm.removeItem(at: u); try s.export(from: g.archive, to: u, changes: s.doc.changes)
  }
  // MARK: All interactions of a page
  do {
    let (g, p) = try fresh("sweep"), s = g.scene; defer { g.stop() }; func make(_ t: String, _ n: String, _ q: Node, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) throws -> Node { try s.create(t, name: n, in: q, frame: CGRect(x: x, y: y, width: w, height: h)) }
    refused("nothing to remove") { _ = try s.removeLinks(page: p.index) }
    // Components on a second page that keep their interactions, one of them inside the other.
    _ = try s.addPage("Parts", at: 1); let far = try s.page(1); s.shown = far
    let lamp = try s.makeComponent([make("FRAME", "Lamp", far, 0, 0, 40, 40)]).1, bulb = try make("ROUNDED_RECTANGLE", "Bulb", lamp, 5, 5, 10, 10), base = try s.makeComponent([make("FRAME", "Base", far, 200, 0, 200, 100)]).1, inner = try s.duplicate([lamp], by: .zero).1[0]; _ = try s.move([inner], into: base, at: 0)
    let glow = try s.changeLink(lamp, nil, .add(.init(kind: .back))).id, spark = try s.changeLink(bulb, nil, .add(.init(kind: .close))).id; let farLinks = { [lamp, bulb, base, inner].map { s.linkItems($0).map(\.raw) } }, farWas = farLinks()
    s.shown = p; let one = try make("FRAME", "One", p, 0, 0, 400, 400), two = try make("FRAME", "Two", p, 600, 0, 400, 400), room = try make("SECTION", "Room", p, 0, 600, 600, 600), three = try make("FRAME", "Three", room, 20, 20, 300, 300), card = try make("ROUNDED_RECTANGLE", "Card", one, 10, 300, 50, 50)
    _ = try s.changePlay(one, .start("Flow")); func go(_ n: Node, _ t: Node) throws -> Data { try s.changeLink(n, nil, .add(.init(kind: .go, target: t.index))).id }
    _ = try go(card, two); let id = try go(card, three); _ = try s.plant(card, id, [.conditional(then: two.index, otherwise: three.index), .variable]); _ = try go(three, one)
    // On the page itself: a component with a copy, and copies of those on the other page: one untouched, one with an own link, one that changed and took away what its component has.
    let main = try s.makeComponent([make("FRAME", "Main", one, 10, 10, 60, 60)]).1, near = try s.duplicate([main], by: CGPoint(x: 0, y: 80)).1[0]; let its = try go(main, two); _ = try s.changeLink(near, its, .when(.hover, wait: 0, keys: [])); _ = try go(near, three)
    // And two copies of the page's component on the other page, one with an interaction of its own.
    s.shown = far; let away = try s.placeCopy(of: main.index, in: far, at: CGPoint(x: 500, y: 0)).1, busy = try s.placeCopy(of: main.index, in: far, at: CGPoint(x: 600, y: 0)).1; _ = try s.changeLink(busy, nil, .add(.init(kind: .back))); s.shown = p
    func put(_ c: Node, _ x: CGFloat) throws -> Node { let n = try s.placeCopy(of: c.index, in: one, at: CGPoint(x: x, y: 60)).1; return n }
    let plain = try put(lamp, 120), adds = try put(lamp, 180), turns = try put(lamp, 240), deep = try put(base, 280)
    _ = try go(adds, two); _ = try s.changeLink(turns, glow, .when(.press, wait: 0, keys: [])); _ = try s.changeLink(turns.children[0], spark, .remove); let nest = deep.children[0], leaf = nest.children[0]; _ = try s.changeLink(nest, glow, .step(0, .init(kind: .go, target: two.index))); _ = try go(leaf, two); _ = try s.changeLink(leaf, spark, .when(.hover, wait: 0, keys: []))
    func count(_ z: Scene, _ q: Node) -> Int { var n = 0, todo = q.children; while let k = todo.popLast() { n += z.linkItems(k).count; todo += k.children }; return n }
    check("before", count(s, p) == 15 && s.linkItems(away).map(\.id) == [its] && s.linkItems(busy).count == 2, "\(count(s, p)) \(s.linkItems(away).count) \(s.linkItems(busy).count)"); let was = s.doc.edits, r = try s.removeLinks(page: p.index)
    let left = [card, three, main, near, adds.children[0], turns, turns.children[0], nest, leaf].map { s.linkItems($0).count }; check("gone from layers, components and copies", left == [0, 0, 0, 0, 1, 0, 0, 0, 0], "\(left)")
    check("what a component on another page does stays", s.linkItems(plain).map(\.id) == [glow] && s.linkItems(plain.children[0]).map(\.id) == [spark] && s.linkItems(adds).map(\.id) == [glow]); check("that page is as it was", farLinks() == farWas && s.doc.edits.allSatisfy { e in !s.everything(in: far.index).contains(e.key) || was[e.key] == e.value })
    check("copies on other pages lose what they had from a component here, and keep their own", s.linkItems(away).isEmpty && s.linkItems(busy).count == 1, "\(s.linkItems(away).count) \(s.linkItems(busy).count)")
    check("the untouched copy keeps its bytes", s.doc.edits[plain.index] == was[plain.index]); check("the flow still starts", s.flows(0).map(\.name) == ["Flow"]); check("how many", r.count == 11, "\(r.count)"); check("the sample changed", s.doc.edits[r.sample] != was[r.sample])
    func why(_ q: Node) -> String { do { _ = try s.removeLinks(page: q.index); return "" } catch { return (error as? Refusal)?.message ?? "" } }; check("a second time it says whose the rest is", why(p).contains("other pages"), why(p)); let now = s.doc.edits, back = s.revert(r.step, g.archive); check("undone to the same bytes", s.doc.edits == was && count(s, p) == 15); _ = s.revert(back, g.archive); check("done again", s.doc.edits == now)
    let (h, q) = try again(g, "sweep"); defer { h.stop() }; check("after opening", count(h.scene, q) == count(s, p) && count(s, p) == 4, "\(count(h.scene, q)) \(count(s, p))"); refused("nothing left after opening") { _ = try h.scene.removeLinks(page: q.index) }
    if let kept { _ = s.revert(r.step, g.archive); let u = kept.deletingLastPathComponent().appendingPathComponent("sweep.fig"); try? fm.removeItem(at: u); try s.export(from: g.archive, to: u, changes: s.doc.changes) }
  }
  print("\(ok) passed, \(bad) failed"); return bad == 0
}
