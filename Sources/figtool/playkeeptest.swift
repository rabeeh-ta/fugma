import Foundation
import CoreGraphics
import FigCodec

/// figtool folder playkeeptest [kept.fig] : what a prototype keeps while it is played: how far things are scrolled and the states of components.
/// Everything is made here, exported and opened again. `kept.fig` says where the designs go, to try by hand.
func playKeepTest(_ dir: URL, _ kept: URL?) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); var files: [URL] = []; defer { for f in files { try? fm.removeItem(at: f) } }
  func file(_ n: String) -> URL { let u = dir.appendingPathComponent(n + ".fig"); files.append(u); return u }
  func fresh(_ n: String) throws -> (Engine, Node) { let u = file(n); try Blank.write(to: u); let g = try Engine(u), p = try g.scene.page(0); g.scene.shown = p; return (g, p) }
  func again(_ g: Engine, _ n: String) throws -> (Engine, Node) { let u = file(n + "-out"); try g.scene.export(from: g.archive, to: u, changes: g.scene.doc.changes); let h = try Engine(u), p = try h.scene.page(0); h.scene.shown = p; return (h, p) }
  func refused(_ w: String, _ f: () throws -> Void) { do { try f(); check(w + ": refused", false) } catch { check(w, error is Refusal, "\(error)") } }
  func keep(_ g: Engine, _ n: String) throws { guard let kept else { return }; let u = kept.deletingLastPathComponent().appendingPathComponent(n + ".fig"); try? fm.removeItem(at: u); try g.scene.export(from: g.archive, to: u, changes: g.scene.doc.changes) }
  func go(_ t: Node, _ k: Link.Kind = .go) -> Link.Action { Link.Action(kind: k, target: t.index) }
  func maker(_ s: Scene) -> (String, String, Node, CGFloat, CGFloat, CGFloat, CGFloat) throws -> Node { { t, n, q, x, y, w, h in try s.create(t, name: n, in: q, frame: CGRect(x: x, y: y, width: w, height: h)) } }

  // MARK: What a link puts back, and older links
  do {
    let (g, p) = try fresh("older"), s = g.scene; defer { g.stop() }; let make = maker(s)
    let one = try make("FRAME", "One", p, 0, 0, 300, 400), two = try make("FRAME", "Two", p, 500, 0, 300, 400), a = try make("ROUNDED_RECTANGLE", "A", one, 20, 20, 100, 40), b = try make("ROUNDED_RECTANGLE", "B", one, 20, 80, 100, 40)
    func act(_ n: Node, _ k: Int = 0) -> Link.Action? { if let l = s.linkItems(n).first, l.steps.indices.contains(k), case .does(let a) = l.steps[k] { return a }; return nil }
    // What there is to put back.
    check("nothing on a plain screen", { let r = s.resets(two.index); return !r.places && !r.states && !r.videos }())
    let room = try make("FRAME", "Room", two, 20, 20, 200, 100); _ = try s.changePlay(room, .scrolls(1)); check("one that scrolls", s.resets(two.index).places && !s.resets(one.index).places)
    let plain = try s.makeComponent([make("FRAME", "Plain", p, 0, 600, 60, 40)]).1; _ = try s.create("ROUNDED_RECTANGLE", name: "X", in: plain, frame: CGRect(x: 0, y: 0, width: 10, height: 10)); check("a component without states", !s.resets(two.index).states)
    // Links from now on say nothing about what they don't do.
    let ia = try s.changeLink(a, nil, .add(go(two))).id; check("a new link puts nothing back", act(a).map { !$0.resetsPlaces && !$0.resetsStates && !$0.resetsVideos && !$0.older } ?? false); check("and is no older one", s.olderLinks() == 0)
    // An older one, with two actions: another setting changes nothing about its age, and a new action is as old as the rest.
    _ = try s.changeLink(a, ia, .age(keeps: false)); check("older", act(a)?.older == true && s.olderLinks() == 1); var x = act(a)!; x.move = "DISSOLVE"; x.time = 0.4; _ = try s.changeLink(a, ia, .step(0, x)); check("still older", act(a)?.older == true && act(a)?.keepsPlace == false && s.olderLinks() == 1)
    x.older = false; x.keepsPlace = true; _ = try s.changeLink(a, ia, .step(0, x)); check("its age is that of the file", act(a)?.older == true && act(a)?.keepsPlace == true)
    _ = try s.changeLink(a, ia, .when(.hover, wait: 0, keys: [])); check("another trigger", act(a)?.older == true); _ = try s.changeLink(a, ia, .step(1, .init(kind: .close))); check("a second action", act(a, 1)?.older == true && s.olderLinks() == 1)
    let was = s.doc.edits, up = try s.changeLink(a, ia, .update); check("updated: what was kept still is", act(a).map { !$0.older && !$0.resetsPlaces && !$0.keepsPlace } ?? false && s.olderLinks() == 0); check("both actions are still there", s.linkItems(a)[0].steps.count == 2 && s.linkItems(a)[0].link.event == .hover)
    _ = s.revert(up.step, g.archive); check("undone", s.doc.edits == was && act(a)?.older == true); x = act(a)!; x.keepsPlace = false; _ = try s.changeLink(a, ia, .step(0, x)); _ = try s.changeLink(a, ia, .update); check("what started at the top still does", act(a)?.resetsPlaces == true)
    let once = s.doc.edits; _ = try s.changeLink(a, ia, .update); check("nothing to update twice", s.doc.edits == once); _ = try s.changeLink(a, ia, .age(keeps: true))

    // All of a file: a component, its copies, one copy with its own word, and an entry that is there twice.
    let main = try s.makeComponent([make("FRAME", "Main", one, 20, 200, 100, 60)]).1, inner = try make("ROUNDED_RECTANGLE", "Inner", main, 10, 10, 20, 20); let im = try s.changeLink(main, nil, .add(go(two))).id, ii = try s.changeLink(inner, nil, .add(go(two))).id
    let copy = try s.duplicate([main], by: CGPoint(x: 0, y: 80)).1[0]; _ = try s.changeLink(main, im, .age(keeps: true)); _ = try s.changeLink(inner, ii, .age(keeps: false)); _ = try s.changeLink(b, nil, .add(.init(kind: .back)))
    var own = act(copy.children[0])!; own.move = "DISSOLVE"; own.time = 0.2; _ = try s.changeLink(copy.children[0], ii, .step(0, own)); check("the copy's own word is older too", act(copy.children[0])?.older == true && act(copy.children[0])?.move == "DISSOLVE")
    let single = s.olderLinks(); _ = try s.plant(twice: copy); check("an entry twice", s.olderLinks() > single, "\(single) \(s.olderLinks())"); let old = s.doc.edits
    let all = try s.updateLinks(); check("none is older", s.olderLinks() == 0, "\(s.olderLinks())"); check("counted", all.count >= 4, "\(all.count)"); check("kept and reset as before", act(main)?.resetsPlaces == false && act(inner)?.resetsPlaces == true && act(copy)?.resetsPlaces == false && act(copy.children[0])?.resetsPlaces == true && act(copy.children[0])?.move == "DISSOLVE")
    check("only layers with older ones", s.doc.edits.allSatisfy { $0.value == old[$0.key] || [a, main, inner, copy].map(\.index).contains($0.key) }); let new = s.doc.edits, back = s.revert(all.step, g.archive); check("one undo", s.doc.edits == old); _ = s.revert(back, g.archive); check("and again", s.doc.edits == new)
    refused("nothing left to update") { _ = try s.updateLinks() }; let (h, q) = try again(g, "older"); defer { h.stop() }; check("after opening", h.scene.olderLinks() == 0 && h.scene.linkItems(q.children.first { $0.p.name == "One" }!.children.first { $0.p.name == "A" }!).first?.link.older == false)
  }
  // MARK: What is remembered between screens
  do {
    let (g, p) = try fresh("kept"), s = g.scene; defer { g.stop() }; let make = maker(s)
    func set(_ name: String, _ l: [(String, (Node) throws -> Void)], _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) throws -> Node {
      let all = try l.enumerated().map { k, v -> Node in let f = try make("FRAME", "\(name)=\(v.0)", p, CGFloat(k) * (w + 40), y, w, h); try v.1(f); return try s.makeComponent([f]).1 }; return try s.combine(all).1 }
    func dot(_ f: Node, _ w: CGFloat) throws { _ = try make("ROUNDED_RECTANGLE", "Dot", f, 4, 4, w, 16) }
    let tick = try set("On", [("No", { try dot($0, 4) }), ("Yes", { try dot($0, 16) })], -400, 24, 24), no = tick.children[0], yes = tick.children[1]
    func put(_ c: Node, _ name: String, _ q: Node, _ x: CGFloat, _ y: CGFloat) throws { let k = try s.place(c.index, tried: [], in: q, at: .zero).1; _ = try s.change([(k, [.move(CGPoint(x: x, y: y))])]); _ = try s.rename([(node: k, name: name)]) }
    func scroller(_ q: Node, _ name: String, _ y: CGFloat) throws { let l = try make("FRAME", name, q, 20, y, 200, 100); _ = try s.changePlay(l, .scrolls(3)); _ = try make("ROUNDED_RECTANGLE", "Rows", l, 0, 0, 500, 600) }
    let card = try set("Open", [("No", { _ in }), ("Yes", { try put(no, "Inner tick", $0, 210, 4); try scroller($0, "Inner list", 40) }), ("More", { try put(no, "Inner tick", $0, 180, 4); try scroller($0, "Inner list", 50) })], -300, 240, 160), shut = card.children[0], open = card.children[1], more = card.children[2]
    func screen(_ name: String, _ x: CGFloat, list: String = "List") throws -> Node { let f = try make("FRAME", name, p, x, 0, 300, 1200); try put(no, "Tick", f, 20, 20); try scroller(f, list, 60); try put(shut, "Card", f, 20, 200); return f }
    let one = try screen("Shop / 1", 0), two = try screen("Shop/2", 400), other = try screen("Other", 800), renamed = try screen("Shop", 1200, list: "Other list"), sheet = try make("FRAME", "Sheet", p, 1600, 0, 200, 200); try put(no, "Tick", sheet, 10, 10)
    let clean = s.doc.edits, mem = PlayMemory(), all = PlayMemory.Takes(); func stage(_ n: Node) throws -> Stage { try Stage(s, screen: n.index, ground: s.pages[0]) }
    func at(_ st: Stage, _ way: String, _ top: Node? = nil) -> Node { var n = top ?? st.screen; for w in way.split(separator: "/") { n = n.children.first { $0.p.name == String(w) } ?? n }; return n }
    func click(_ st: Stage, _ way: String, _ to: Node, hand: Bool = true, _ a: Link.Action? = nil) throws { let r = try st.change(at(st, way), to.index, a)!; if let a { mem.forget(st, in: r.node, places: a.resetsPlaces, states: a.resetsStates) }; mem.note(st, r.node, to.index, byHand: hand) }
    func on(_ st: Stage, _ way: String) -> Bool { st.state(at(st, way)) == yes.index }; func far(_ st: Stage, _ way: String) -> CGPoint { st.offset(at(st, way)) }
    func takes(places: Bool = false, states: Bool = false) -> PlayMemory.Takes { var a = go(two); a.resetsPlaces = places; a.resetsStates = states; return .init(a) }

    let a = try stage(one), b = try stage(two), c = try stage(other)
    check("nothing yet", { let r = mem.arrive(b, all); return r.at == .zero && !r.remade && r.area.isNull && !on(b, "Tick") }())
    try click(a, "Tick", yes); _ = a.scroll(at(a, "List"), to: CGPoint(x: 30, y: 150)); mem.leave(a, at: CGPoint(x: 0, y: 300))
    let rb = mem.arrive(b, all); check("a matching component is in the same state", on(b, "Tick") && rb.remade); check("a matching frame is scrolled as far, both ways", far(b, "List") == CGPoint(x: 30, y: 150), "\(far(b, "List"))"); check("screens with the same words before the slash are too", rb.at == CGPoint(x: 0, y: 300), "\(rb.at)"); check("that has to be drawn", !rb.area.isNull)
    let rc = mem.arrive(c, all); check("the same on a screen with another name", on(c, "Tick") && far(c, "List").y == 150); check("which isn't scrolled itself", rc.at == .zero)
    let r0 = mem.arrive(try stage(renamed), all); check("without a slash the whole name counts", r0.at == .zero); let d = try stage(renamed); _ = mem.arrive(d, all); check("another name, another list", far(d, "Other list") == .zero && on(d, "Tick"))
    check("again: nothing to draw", { let r = mem.arrive(b, all); return r.area.isNull && !r.remade && r.at.y == 300 }())
    // Of those that match, what was done last counts, also on a screen that is still there as it was left.
    try click(b, "Tick", no); _ = b.scroll(at(b, "List"), to: CGPoint(x: 0, y: 0)); mem.leave(b, at: .zero); let ra = mem.arrive(a, all); check("the newest counts", !on(a, "Tick") && far(a, "List") == .zero && ra.at == .zero)
    // A state that was only there while the pointer was isn't remembered.
    _ = try a.show(at(a, "Tick"), yes.index); _ = mem.arrive(a, all); check("a state from hovering goes", !on(a, "Tick"))

    // One component in the state of another, and what scrolls in there.
    try click(a, "Card", open); try click(a, "Card/Inner tick", yes); _ = a.scroll(at(a, "Card/Inner list"), to: CGPoint(x: 0, y: 80)); mem.leave(a, at: .zero); let e = try stage(two); _ = mem.arrive(e, all)
    check("the card and what is in it", e.state(at(e, "Card")) == open.index && on(e, "Card/Inner tick") && far(e, "Card/Inner list").y == 80)
    // Another state of the card: it stays scrolled, unless the link says otherwise.
    _ = try e.change(at(e, "Card"), more.index, go(more, .state)); check("still as far", e.state(at(e, "Card")) == more.index && far(e, "Card/Inner list").y == 80, "\(far(e, "Card/Inner list"))"); check("in its new place", at(e, "Card/Inner list").pageFrame.minY - at(e, "Card").pageFrame.minY == 50)
    var back = go(open, .state); back.resetsPlaces = true; _ = try e.change(at(e, "Card"), open.index, back); check("put back to the start", far(e, "Card/Inner list") == .zero && on(e, "Card/Inner tick")); back = go(open, .state); back.older = true; _ = e.scroll(at(e, "Card/Inner list"), to: CGPoint(x: 0, y: 50)); _ = try e.change(at(e, "Card"), more.index, back); check("older links start at the top", far(e, "Card/Inner list") == .zero)
    back.older = false; back.resetsStates = true; try click(a, "Card", open, back); check("the copy inside is as in the design", a.state(at(a, "Card")) == open.index && !on(a, "Card/Inner tick")); let e2 = try stage(two); _ = mem.arrive(e2, all); check("for its matches too", e2.state(at(e2, "Card")) == open.index && !on(e2, "Card/Inner tick"))

    // Links that put something back. Looking at it, as when the pointer is on the link, changes nothing yet.
    mem.clear(); try click(a, "Tick", no); try click(a, "Tick", yes); _ = a.scroll(at(a, "List"), to: CGPoint(x: 0, y: 200)); mem.leave(a, at: CGPoint(x: 0, y: 500)); _ = mem.arrive(b, all)
    let r1 = mem.arrive(b, takes(places: true)); check("the scroll position is put back", r1.at == .zero && far(b, "List") == .zero && on(b, "Tick")); check("without going there nothing is lost", mem.arrive(b, all).at.y == 500 && far(b, "List").y == 200)
    let r2 = mem.arrive(b, takes(states: true)); check("the states are put back", r2.at.y == 500 && far(b, "List").y == 200 && !on(b, "Tick"))
    mem.forget(b, in: b.screen, places: true, states: false); check("a match is put back as well", mem.arrive(a, all).at == .zero && far(a, "List") == .zero && on(a, "Tick")); mem.forget(b, in: b.screen, places: false, states: true); _ = mem.arrive(a, all); check("and its states", !on(a, "Tick") && a.turned.isEmpty)

    // Links from before 24 May 2023.
    func old(_ keeps: Bool) -> PlayMemory.Takes { var x = go(two); x.older = true; x.keepsPlace = keeps; return .init(x) }
    mem.clear(); try click(a, "Tick", yes); _ = a.scroll(at(a, "List"), to: CGPoint(x: 0, y: 200)); mem.leave(a, at: CGPoint(x: 0, y: 500)); let f = try stage(two)
    check("an older one shares nothing", { let r = mem.arrive(f, old(false), from: one.index); return r.at == .zero && !on(f, "Tick") && far(f, "List") == .zero }()); check("or the place, whatever the names", { let q = (try? stage(other))!, r = mem.arrive(q, old(true), from: one.index); return r.at.y == 500 && !on(q, "Tick") && far(q, "List").y == 200 }())
    check("its own state is remembered", { let q = (try? stage(one))!, r = mem.arrive(q, old(false), from: two.index); return on(q, "Tick") && r.at == .zero && far(q, "List") == .zero }())

    // What a clock does is remembered where it was, and shared once somebody did something there.
    mem.clear(); let t1 = try stage(one); try click(t1, "Tick", yes, hand: false); let t2 = try stage(one), t3 = try stage(two); _ = mem.arrive(t2, all); _ = mem.arrive(t3, all); check("a clock is no hand", on(t2, "Tick") && !on(t3, "Tick")); try click(t1, "Tick", no); try click(t1, "Tick", yes, hand: false); _ = mem.arrive(t3, all); check("after a click it is shared", on(t3, "Tick"))
    // Frames over the screen.
    mem.clear(); let v = CGRect(x: 0, y: 0, width: 300, height: 400), o1 = try stage(one); _ = try o1.open(sheet.index, view: v, from: nil, offset: nil); let r = try o1.change(at(o1, "Tick", o1.over[0].node), yes.index, nil)!; mem.note(o1, r.node, yes.index); o1.close(); _ = try o1.open(sheet.index, view: v, from: nil, offset: nil); _ = PlayMemory().arrive(o1, over: sheet.index, all); check("opened anew", o1.state(at(o1, "Tick", o1.over[0].node)) == no.index)
    _ = mem.arrive(o1, over: sheet.index, all); check("an overlay remembers too", o1.state(at(o1, "Tick", o1.over[0].node)) == yes.index); check("and shares by the same names", { let q = (try? stage(two))!; _ = mem.arrive(q, all); return on(q, "Tick") }())
    mem.clear(); let z = try stage(two); check("from the start again", { let r = mem.arrive(z, all); return r.area.isNull && r.at == .zero && !on(z, "Tick") }()); _ = mem.arrive(o1, all); check("a screen that was left is as in the design", o1.turned.count <= 1 && !on(o1, "Tick"))
    // A copy in a state of the card that isn't shown: put back all the same, and on a screen that is made anew it is as it was left.
    mem.clear(); let c1 = try stage(one); try click(c1, "Card", open); try click(c1, "Card/Inner tick", yes); try click(c1, "Card", shut); let c2 = try stage(two); _ = mem.arrive(c2, all); check("closed on both", c2.state(at(c2, "Card")) == shut.index)
    try click(c2, "Card", open); _ = mem.inside(c2, at(c2, "Card")); check("what was in it comes back", on(c2, "Card/Inner tick")); try click(c2, "Card", shut); var wipe = go(one); wipe.resetsStates = true; _ = mem.arrive(c1, .init(wipe)); mem.forget(c1, in: c1.screen, places: false, states: true)
    try click(c1, "Card", open); _ = mem.inside(c1, at(c1, "Card")); check("put back while nobody saw it", !on(c1, "Card/Inner tick")); try click(c1, "Card/Inner tick", yes); try click(c1, "Card", shut); mem.clear(); _ = mem.arrive(c1, all); try click(c1, "Card", open); check("and after the start", !on(c1, "Card/Inner tick"))
    check("the design is untouched", s.doc.edits == clean)
    // What it offers to put back.
    let q = s.resets(one.index); check("what there is to put back", q.places && q.states && !q.videos); check("in a state", { let r = s.resets(open.index); return r.places && r.states }() && !s.resets(shut.index).places)
    
    // The same to try by hand: ticks and cards that react, and buttons between the screens.
    func does(_ t: Node, _ k: Link.Kind = .go, _ move: String = "INSTANT_TRANSITION") -> Link.Action { var a = go(t, k); a.move = move; a.time = move == "INSTANT_TRANSITION" ? 0 : 0.3; return a }
    for (n, to) in [(no, yes), (yes, no), (shut, open), (open, more), (more, shut)] { _ = try s.changeLink(n, nil, .add(does(to, .state, "SMART_ANIMATE"))) }
    func button(_ q: Node, _ name: String, _ k: Int, _ a: Link.Action, age: Bool = false) throws { let b = try make("ROUNDED_RECTANGLE", name, q, CGFloat(60 + k * 45), 15, 40, 30); _ = try s.changePlay(b, .stays(1)); let i = try s.changeLink(b, nil, .add(a)).id; if age { _ = try s.changeLink(b, i, .age(keeps: false)) } }
    var reset = does(two); reset.resetsPlaces = true; reset.resetsStates = true; var stops: [Node] = []; for k in 1...4 { stops.append(try make("FRAME", "Stop \(k)", p, CGFloat(k - 1) * 400, 1400, 300, 400)) }
    try button(one, "To two", 0, does(two)); try button(one, "Reset", 1, reset); try button(one, "To other", 2, does(other, .go, "SMART_ANIMATE")); try button(one, "Older", 3, does(two), age: true); try button(one, "Open sheet", 4, does(sheet, .over, "DISSOLVE"))
    try button(two, "To one", 0, does(one)); try button(two, "Oldest", 1, does(other), age: true); try button(other, "To one", 0, does(one)); try button(other, "To stop 1", 1, does(stops[0])); for k in 0..<3 { try button(stops[k], "To stop \(k + 2)", 0, does(stops[k + 1])) }; try button(stops[3], "To one", 0, does(one)); _ = try s.changePlay(one, .start("Main"))
    try keep(g, "playkept")
  }

  // MARK: Sticky layers
  do {
    let (g, p) = try fresh("sticky"), s = g.scene; defer { g.stop() }; let make = maker(s)
    let long = try make("FRAME", "Long", p, 0, 0, 300, 2000), feed = try make("FRAME", "Feed", p, 400, 0, 300, 400), box = try make("FRAME", "Box", feed, 0, 50, 300, 300); _ = try s.changePlay(box, .scrolls(2))
    func section(_ q: Node, _ name: String, _ y: CGFloat) throws -> Node { let f = try make("FRAME", name, q, 0, y, 300, 300), h = try make("ROUNDED_RECTANGLE", "Head", f, 0, 0, 300, 40); _ = try s.changePlay(h, .stays(2)); check("sticky", s.playTraits(h).stays == 2); return f }
    for q in [long, box] { _ = try section(q, "A", 100); _ = try section(q, "B", 400); let t = try make("ROUNDED_RECTANGLE", "Top", q, 0, 20, 300, 30); _ = try s.changePlay(t, .stays(2)); _ = try make("ROUNDED_RECTANGLE", "End", q, 0, 1100, 300, 100) }
    // Auto layout: allowed there, unlike Fixed.
    let row = try make("FRAME", "Row", p, 800, 0, 300, 200); _ = try s.changePlay(row, .scrolls(2)); for k in 0..<5 { _ = try make("ROUNDED_RECTANGLE", "R\(k)", row, 0, CGFloat(k) * 80, 300, 80) }; _ = try s.change([(row, [.flow(.start)])]); _ = try s.change([(row, [.resize(CGSize(width: 300, height: 200))])]); check("a row that is too low", s.overflows(row, 2) && row.p.size?.height == 200)
    let was = s.doc.edits, st0 = try s.changePlay(row.children[1], .stays(2)); check("in auto layout", s.playTraits(row.children[1]).stays == 2); _ = s.revert(st0, g.archive); check("undone", s.doc.edits == was && s.playTraits(row.children[1]).stays == 0); _ = try s.changePlay(row.children[1], .stays(2))
    refused("Fixed can't") { _ = try s.changePlay(row.children[2], .stays(1)) }
    func stage(_ n: Node) throws -> Stage { let t = try Stage(s, screen: n.index, ground: s.pages[0]); t.learn(in: t.screen); return t }
    func at(_ st: Stage, _ way: String) -> Node { var n = st.screen; for w in way.split(separator: "/") { n = n.children.first { $0.p.name == String(w) } ?? n }; return n }; func y(_ st: Stage, _ way: String) -> CGFloat { at(st, way).pageFrame.minY }
    let clean = s.doc.edits, f = try stage(feed); func roll(_ v: CGFloat) -> CGRect? { f.scroll(at(f, "Box"), to: CGPoint(x: 0, y: v)) }
    check("as designed", y(f, "Box/A/Head") == 150 && y(f, "Box/Top") == 70); _ = roll(60); check("it goes along at first", y(f, "Box/A/Head") == 90 && f.stuck(at(f, "Box/A/Head")) == 0); check("another one has reached the top", y(f, "Box/Top") == 50 && f.stuck(at(f, "Box/Top")) == 40)
    _ = roll(150); check("and this one now", y(f, "Box/A/Head") == 50); check("the rest went on", y(f, "Box/A") == 0); _ = roll(380); check("it stays within its layer", y(f, "Box/A/Head") == 30, "\(y(f, "Box/A/Head"))"); check("the one right in the frame doesn't end", y(f, "Box/Top") == 50); _ = roll(420); check("the next one takes over", y(f, "Box/B/Head") == 50)
    let area = roll(425); check("what moved is drawn", area?.contains(at(f, "Box/B/Head").pageFrame) == true); _ = roll(0); check("back where they were", y(f, "Box/A/Head") == 150 && y(f, "Box/Top") == 70 && y(f, "Box/B/Head") == 450)
    // The screen as a whole.
    let l = try stage(long); check("nothing to draw", l.stick(top: 0).isNull); _ = l.stick(top: 250); check("on a long screen", y(l, "A/Head") == 250 && y(l, "Top") == 250 && y(l, "B/Head") == 400); _ = l.stick(top: 390); check("to the end of its layer", y(l, "A/Head") == 360); _ = l.stick(top: 0); check("and back", y(l, "A/Head") == 100 && y(l, "Top") == 20)
    let r = try stage(row); _ = r.scroll(r.screen, to: CGPoint(x: 0, y: 120)); check("in a row", y(r, "R1") == 0 && y(r, "R2") == 40, "\(y(r, "R1")) \(y(r, "R2"))"); check("the design is untouched", s.doc.edits == clean)
    // Whether there is anything to scroll.
    check("enough in it", s.overflows(box, 2) && !s.overflows(box, 1) && !s.overflows(feed, 3)); try keep(g, "sticky")
    let (h, q) = try again(g, "sticky"); defer { h.stop() }; check("after opening", h.scene.playTraits(q.children.first { $0.p.name == "Row" }!.children[1]).stays == 2)
  }

  // MARK: The color around the screens
  do {
    let (g, p) = try fresh("ground"), s = g.scene; defer { g.stop() }; _ = try maker(s)("FRAME", "One", p, 0, 0, 300, 400); check("none by itself", s.playSetting(0).ground == nil); let st = try s.plant(ground: [0.2, 0.4, 0.6, 1])
    check("the page's own", s.playSetting(0).ground.map { Swift.zip($0, [0.2, 0.4, 0.6, 1]).allSatisfy { abs($0 - $1) < 0.001 } } ?? false, "\(s.playSetting(0).ground ?? [])"); let (h, _) = try again(g, "ground"); defer { h.stop() }; check("after opening", h.scene.playSetting(0).ground.map { Swift.zip($0, [0.2, 0.4, 0.6, 1]).allSatisfy { abs($0 - $1) < 0.001 } } ?? false); try keep(g, "ground"); _ = s.revert(st, g.archive); check("undone", s.playSetting(0).ground == nil)
    // Chosen in the panel: always full, on that page only, and in steps that can be undone.
    let before = s.doc.edits, clean = s.playSetting(0); let a = try s.changePlay(page: 0, ground: [1, 0, 0.5]); check("chosen", s.playSetting(0).ground.map { $0 == [1, 0, 0.5, 1] } ?? false); let b = try s.changePlay(page: 0, ground: [2, -1, 0.25, 0.3]); check("within bounds, and full", s.playSetting(0).ground.map { $0 == [1, 0, 0.25, 1] } ?? false, "\(s.playSetting(0).ground ?? [])")
    let (k, _) = try again(g, "ground"); defer { k.stop() }; check("chosen, after opening", k.scene.playSetting(0).ground.map { $0 == [1, 0, 0.25, 1] } ?? false); check("the rest of the page is the same", k.scene.playSetting(0).device == clean.device && k.scene.kind(k.scene.pages[0]) == "CANVAS"); _ = s.revert(b, g.archive); check("one step back", s.playSetting(0).ground.map { $0 == [1, 0, 0.5, 1] } ?? false); _ = s.revert(a, g.archive); check("and as it was", s.doc.edits == before)
    refused("no such page") { _ = try s.changePlay(page: 7, ground: [0, 0, 0]) }; refused("no color") { _ = try s.changePlay(page: 0, ground: [.nan, 0, 0]) }
  }

  // MARK: Matching layers move by themselves, the rest slides
  do {
    let (g, p) = try fresh("slides"), s = g.scene; defer { g.stop() }; let make = maker(s)
    func screen(_ x: CGFloat, _ k: Int) throws -> Node { let f = try make("FRAME", "S\(k)", p, x, 0, 300, 1000); _ = try make("ROUNDED_RECTANGLE", "Title", f, CGFloat(k) * 40, 20, 100, 30); _ = try make("ROUNDED_RECTANGLE", "Body \(k)", f, 20, 100, 200, 60)
      let holder = try make("FRAME", "Holder", f, 20, 200, 200, CGFloat(80 + k * 10)); _ = try make("ROUNDED_RECTANGLE", "Leaf \(k)", holder, 10, 10, 50, 20)
      for n in ["Bar", "Note \(k)"] { let b = try make("ROUNDED_RECTANGLE", n, f, 0, n == "Bar" ? 340 : 300, 300, CGFloat(20 + (n == "Bar" ? k * 10 : 0))); _ = try s.changePlay(b, .stays(1)) }; return f }
    let one = try screen(0, 1), two = try screen(400, 2)
    // The setting in a link: read, kept by other changes, and in the design to try by hand.
    func at(_ q: Node, _ n: String, in box: String? = nil) -> Node { if let box { return at(at(q, box), n) }; return q.children.first { $0.p.name == n }! }
    func leads(_ n: Node, _ t: Node, _ move: String, _ matching: Bool) throws { var a = go(t); a.move = move; a.time = 0.6; let i = try s.changeLink(n, nil, .add(a)).id; if matching { _ = try s.changeLink(n, i, .matching) } }
    func act(_ n: Node) -> Link.Action? { if let l = s.linkItems(n).first, case .does(let a) = l.steps.first { return a }; return nil }
    try leads(at(one, "Title"), two, "PUSH_FROM_RIGHT", true); try leads(at(one, "Body 1"), two, "SLIDE_FROM_BOTTOM", true); try leads(at(one, "Holder"), two, "SLIDE_FROM_BOTTOM", false); try leads(at(two, "Title"), one, "SLIDE_OUT_TO_LEFT", true); try leads(at(two, "Body 2"), one, "SLIDE_OUT_TO_LEFT", false)
    check("the setting is read", act(at(one, "Title"))?.matches == true && act(at(one, "Holder"))?.matches == false); let id = s.linkItems(at(one, "Title")).first!.id; var slower = act(at(one, "Title"))!; slower.time = 0.7; _ = try s.changeLink(at(one, "Title"), id, .step(0, slower)); check("another change leaves it alone", act(at(one, "Title")).map { $0.matches && abs($0.time - 0.7) < 1e-5 } ?? false)
    let spare = at(one, "Leaf 1", in: "Holder"); var full = go(two); full.move = "PUSH_FROM_LEFT"; full.time = 0.3; full.resetsPlaces = true; full.resetsStates = true; let si = try s.changeLink(spare, nil, .add(full)).id; _ = try s.changeLink(spare, si, .matching)
    var other = act(spare)!; check("all of it is on", other.matches && other.resetsPlaces && other.resetsStates); other.kind = .over; _ = try s.changeLink(spare, si, .step(0, other)); check("nothing of it stays, unseen, in one that opens an overlay", act(spare).map { !$0.matches && !$0.resetsPlaces && !$0.resetsStates } ?? false); _ = try s.changeLink(spare, si, .remove)
    let (h, q) = try again(g, "slides"); defer { h.stop() }; check("and it is there after opening", h.scene.linkItems(at(at(q, "S1"), "Title")).first.map { l in if case .does(let a)? = l.steps.first { return a.matches }; return false } ?? false); _ = try s.changePlay(one, .start("Main"))
    for (f, c) in [(one, [0.2, 0.4, 0.9, 1] as [CGFloat]), (two, [0.9, 0.35, 0.3, 1])] { _ = try s.change([(at(f, "Title"), [.fill(c)]), (at(f, f === one ? "Body 1" : "Body 2"), [.fill(c)]), (at(f, f === one ? "Note 1" : "Note 2"), [.fill(c)])]) }; try keep(g, "together")
    func parts(_ move: String, _ far: CGFloat = 0) throws -> [Piece] {
      let a = try Stage(s, screen: one.index, ground: s.pages[0]), b = try Stage(s, screen: two.index, ground: s.pages[0]); for n in a.pinned() { a.move(n, by: CGPoint(x: 0, y: far)) }
      let m = Mover(g.painter, a.asIs, scale: 1, view: CGRect(x: 0, y: -far, width: 300, height: 400 + far), shift: CGPoint(x: 0, y: -far), pictures: 200, within: 5); m.slide = Mover.Slide(move, CGSize(width: 300, height: 400)); m.fixed = { n, old in (old ? a : b).fixed(n) }
      func all(_ l: [Piece]) -> [Piece] { l.flatMap { [$0] + all($0.kids) } }; return all(m.turn(to: b)?.pieces ?? []) }
    func part(_ l: [Piece], _ n: String) -> Piece? { l.last { $0.key.contains(n) } }; func near(_ a: CGFloat?, _ b: CGFloat) -> Bool { a.map { abs($0 - b) < 0.01 } ?? false }
    /// How far a part that is on one screen only has to go, and how much of it is seen at the other end.
    func way(_ l: [Piece], _ n: String) -> (dx: CGFloat, dy: CGFloat, alpha: CGFloat)? { part(l, n).flatMap { q in q.from.flatMap { a in q.to.map { b in (b.middle.x - a.middle.x, b.middle.y - a.middle.y, min(a.alpha, b.alpha)) } } } }
    let push = try parts("PUSH_FROM_RIGHT"); check("what matches moves by itself", near(way(push, "Title")?.dx, 40) && near(way(push, "Title")?.alpha, 1)); check("the new one is pushed in", near(way(push, "Body 2")?.dx, -300) && near(way(push, "Body 2")?.alpha, 1), "\(String(describing: way(push, "Body 2")))"); check("the old one out", near(way(push, "Body 1")?.dx, -300))
    check("inside one that matches too", near(way(push, "Leaf 2")?.dx, -300) && near(way(push, "Leaf 1")?.dx, -300)); check("what is fixed and matches stays", near(way(push, "Bar")?.dx, 0) && near(way(push, "Bar")?.dy, 0) && part(push, "Bar")?.from?.size == part(push, "Bar")?.to?.size); check("fixed ones that don't match fade", near(way(push, "Note 1")?.dx, 0) && way(push, "Note 1")?.alpha == 0 && way(push, "Note 2")?.alpha == 0)
    let up = try parts("SLIDE_FROM_BOTTOM"); check("slides in from below", near(way(up, "Body 2")?.dy, -400)); check("the old one gives way and fades", near(way(up, "Body 1")?.dy, -120) && way(up, "Body 1")?.alpha == 0); let out = try parts("SLIDE_OUT_TO_LEFT"); check("slides out", near(way(out, "Body 1")?.dx, -300) && near(way(out, "Body 2")?.dx, -90) && way(out, "Body 2")?.alpha == 0, "\(String(describing: way(out, "Body 2")))")
    let over = try parts("MOVE_FROM_TOP"); check("moves over the old one", near(way(over, "Body 2")?.dy, 400) && part(over, "Body 1")?.to == nil); let plain = try parts("DISSOLVE"); check("without a direction all of them fade", part(plain, "Body 2")?.from == nil && part(plain, "Body 1")?.to == nil && Mover.Slide("SMART_ANIMATE", .zero) == nil)
    // The old screen was scrolled: what is fixed stays where it is in the window.
    let far = try parts("PUSH_FROM_LEFT", 200); check("in the window it doesn't move", near(way(far, "Bar")?.dy, -200) && near((far.first?.to?.middle.y ?? 0) - (far.first?.from?.middle.y ?? 0), 200), "\(String(describing: way(far, "Bar"))) \(String(describing: far.first?.from?.middle))")
  }
  print("\(ok) passed, \(bad) failed"); return bad == 0
}
