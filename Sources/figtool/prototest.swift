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
    // The player gets them in the same order, without those it can't do.
    let stage = try h.sync { try Stage(z, screen: layer(q, "One")!.index, ground: z.pages[0]) }; var c: Node?; h.sync { stage.each { if $0.p.name == "Card" { c = $0 }; return true } }
    check("played in that order", c.map { n in h.sync { stage.links(n) }.first?.actions.map { "\("\($0.kind)".prefix(3))" } } == ["url", "go"], "\(c.map { n in h.sync { stage.links(n) }.first?.actions.map { "\($0.kind)" } ?? [] } ?? [])")
    if let kept { try? fm.removeItem(at: kept); try fm.copyItem(at: files.last!, to: kept) }
  }
  // MARK: States of the components around a layer
  do {
    let (g, p) = try fresh("states"), s = g.scene; defer { g.stop() }
    func make(_ t: String, _ n: String, _ q: Node, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) throws -> Node { try s.create(t, name: n, in: q, frame: CGRect(x: x, y: y, width: w, height: h)) }
    // A switch with two states that turns itself on, inside a panel with two states of its own.
    let off = try s.makeComponent([make("FRAME", "Switch", p, 0, 600, 40, 40)]).1, on = try s.addVariant(off).1, small = off.parent!; let turns = try s.changeLink(off, nil, .add(.init(kind: .state, target: on.index))).id
    let shut = try s.makeComponent([make("FRAME", "Panel", p, 300, 600, 200, 100)]).1, dot = try make("ROUNDED_RECTANGLE", "Dot", shut, 150, 10, 20, 20), open = try s.addVariant(shut).1, big = shut.parent!
    let knob = try s.duplicate([off], by: .zero).1[0]; _ = try s.move([knob], into: shut, at: 0); check("the switch is a copy inside the closed panel", knob.p.type == "INSTANCE" && knob.parent === shut && s.component(of: knob) == off.index)
    let sets = s.stateSets(knob); check("the states of both, its own first", sets.map(\.set) == [small.index, big.index] && sets.map(\.now) == [off.index, shut.index] && sets.map(\.states) == [[off.index, on.index], [shut.index, open.index]], "\(sets)"); check("all of them can be chosen", s.statesNear(knob) == [off.index, on.index, shut.index, open.index])
    check("the nearest other one is offered", s.otherState(knob) == on.index && s.otherState(dot) == open.index && s.otherState(shut) == open.index); check("a plain layer has those of the panel", s.stateSets(dot).map(\.set) == [big.index]); check("a frame has none", s.stateSets(p.children[0]).isEmpty || p.children[0].p.type != "FRAME" || s.isVariantSet(p.children[0]))
    check("an arrow between states of the panel", s.drawn(knob, to: open.index) && s.drawn(dot, to: open.index)); check("none to a state of the switch itself", !s.drawn(knob, to: on.index))
    let was = s.doc.edits; var a = Link.Action(kind: .state, target: open.index); a.move = "SMART_ANIMATE"; a.time = 0.2; let made = try s.changeLink(knob, nil, .add(a)); let id = made.id
    check("nothing else is written", s.doc.edits.allSatisfy { $0.key == knob.index || was[$0.key] == $0.value }); let now = s.doc.edits; _ = s.revert(made.step, g.archive); check("undone", s.doc.edits == was); _ = try s.changeLink(knob, nil, .add(a)); _ = now
    let newest = s.linkItems(knob).first { $0.id != turns }; check("made again", { if case .does(let b)? = newest?.steps.first, case .state = b.kind { return b.target == open.index }; return false }()); _ = id
    refused("a state of something it isn't in") { _ = try s.changeLink(off, nil, .add(.init(kind: .state, target: open.index))) }; refused("a screen as a state") { _ = try s.changeLink(knob, nil, .add(.init(kind: .state, target: p.index))) }
    // On a page, played: a click on the switch opens the panel, and doesn't turn the switch on as well.
    let one = try make("FRAME", "One", p, 0, 0, 300, 400), copy = try s.duplicate([shut], by: .zero).1[0]; _ = try s.move([copy], into: one, at: 0); check("a panel on a screen", copy.parent === one && copy.p.type == "INSTANCE")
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
  print("\(ok) passed, \(bad) failed"); return bad == 0
}
