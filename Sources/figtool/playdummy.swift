import CoreGraphics
import Foundation
import FigCodec

/// A prototype that is played without a window: a stage, a pointer on it, and what links do, at once and without any movement. The pointer follows the same rules as in the app, see `Pointing`.
final class Dummy: PointerHost {
  struct Mark { let key: Stage.Key?, node: Node }
  let g: Engine, ground: Int; private(set) var stage: Stage, turn = 0, past: [Int] = [], played: [String] = []
  private var visits: [Visit<Mark>] = [], held: [(event: Link.Event, mark: Mark, back: Int, to: Int)] = []
  private(set) lazy var pointing = Pointing(self)
  init(_ e: Engine, _ screen: Int, ground i: Int) throws { g = e; ground = i; stage = try Stage(e.scene, screen: screen, ground: i) }

  func same(_ a: Mark, _ b: Mark) -> Bool { a.key != nil ? a.key == b.key : a.node === b.node }
  func mark(_ n: Node) -> Mark { Mark(key: stage.key(n), node: n) }
  func layer(_ m: Mark) -> Node? { if let k = m.key { return stage.copy(k) }; return stage.holds(m.node) ? m.node : nil }
  func links(of m: Mark) -> [Link] { layer(m).map(stage.links) ?? [] }
  func state(of m: Mark) -> Int? { layer(m).flatMap(stage.state) }

  private var view: CGRect { CGRect(origin: .zero, size: stage.size) }
  private func go(_ i: Int, brief: Bool = false) { guard let s = try? Stage(g.scene, screen: i, ground: ground) else { return }; if !brief { visits = [] }; stage = s; turn += 1; held = []; pointing.forget() }
  private func undo(_ on: (Mark, Link.Event) -> Bool) { let l = held.filter { on($0.mark, $0.event) }; held.removeAll { on($0.mark, $0.event) }; for h in l.reversed() { if let n = layer(h.mark), let was = stage.state(n), let to = stage.returning(was, from: h.to, to: h.back) { _ = try? stage.show(n, to) } } }
  func does(_ l: Link, _ m: Mark) -> Bool {
    guard let n = layer(m) else { return false }; played.append("\(l.event)"); var did = false; let brief = l.event == .hover || l.event == .press, spot = n.pageFrame
    func visit(_ b: Visit<Mark>.Back) { if brief { visits.append(Visit(event: l.event, mark: m, spot: spot, back: b)) } }
    for a in l.actions { switch a.kind {
      case .go: guard let t = a.target, let i = g.scene.opens(t, seen: []) else { continue }; let was = stage.index; if !brief { past.append(was) }; go(i, brief: brief); visit(.screen(was, a))
      case .over: guard let t = a.target, (try? stage.open(t, view: view, from: n, offset: a.offset)) != nil else { continue }; visit(.over(t))
      case .swap: guard let t = a.target, let o = stage.over.last, (try? stage.open(t, view: view, from: n, offset: nil, instead: o)) != nil else { continue }; visit(.swap(o.index, t, a))
      case .state: guard let t = a.target, let c = stage.holder(n, t), let was = stage.state(c), was != t else { continue }; let q = mark(c); guard (try? stage.show(c, t)) ?? nil != nil else { continue }; if brief { held.append((l.event, q, was, t)) }
      case .close: guard !stage.over.isEmpty else { continue }; stage.close()
      case .back: guard let i = past.popLast() else { continue }; go(i)
      default: break }
      did = true }
    return did }
  private func end(_ over: (Visit<Mark>) -> Bool) -> Bool {
    for v in Visit.due(&visits, over) { switch v.back {
      case .screen(let i, _): go(i, brief: true); return true
      case .over(let t): if stage.over.last?.index == t { stage.close() }
      case .swap(let was, let t, _): if let o = stage.over.last, o.index == t { _ = try? stage.open(was, view: view, from: nil, offset: nil, instead: o) }
      case .place: break } }; return false }
  private func way(_ p: CGPoint, _ on: (Link.Event) -> Bool) -> Pointing<Dummy>.Way {
    let all = stage.ways(p).map { $0.map { (mark: mark($0), links: stage.links($0)) } }; return all.first { $0.contains { $0.links.contains { on($0.event) } } } ?? all.first ?? [] }

  // MARK: The pointer
  /// The middle of the layer these names lead to, on the screen or over it.
  func place(_ way: String) -> CGPoint? { let l = way.split(separator: "/").map(String.init); var hit: Node?; stage.each { if $0.p.name == l[0] { hit = $0 }; return true }; for k in l.dropFirst() { hit = hit?.children.first { $0.p.name == k } }; return hit.map { CGPoint(x: $0.pageFrame.midX, y: $0.pageFrame.midY) } }
  private(set) var at = CGPoint(x: -50, y: -50)
  func move(_ p: CGPoint) {
    at = p; if end({ $0.event == .hover && !$0.spot.contains(p) }) { return }
    for _ in 0..<4 { let w = way(p) { $0 != .wait && $0 != .key }, there = w.map(\.mark) + visits.filter { $0.event == .hover }.map(\.mark)
      guard pointing.leave(allBut: there, first: { undo { m, e in e == .hover && !there.contains { same($0, m) } } }), let changed = pointing.enter(w), changed else { return } } }
  func move(_ w: String) { if let p = place(w) { move(p) } else { played.append("no \(w)") } }
  func off() { move(CGPoint(x: -50, y: -50)) }
  func down() { let t = turn; move(at); guard t == turn else { pointing.pressed = []; return }; pointing.down(way(at) { [.press, .down, .click, .up].contains($0) }) }
  func up() {
    undo { _, e in e == .press }; if end({ $0.event == .press }) { pointing.pressed = []; return }
    if let o = stage.over.last, o.closes, !stage.ways(at).contains(where: { $0.last === o.node }) { pointing.pressed = []; stage.close(); move(at); return }
    if pointing.up(way(at) { $0 == .click || $0 == .up }).stays { move(at) } }
  func click(_ w: String) { move(w); down(); up() }
  /// The screen, the copies that show another state, and what is open over it.
  var now: String {
    var l = [g.scene.title(stage.index)]; stage.each { n in if n.p.type == "INSTANCE", let s = stage.state(n), stage.design(n) != s { l.append("\(n.p.name ?? "") \(g.scene.title(s).split(separator: "=").last ?? "")") }; return true }
    for o in stage.over { let f = o.node.pageFrame; l.append("\(g.scene.title(o.index)) \(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height))\(o.veil == nil ? "" : " veil")\(o.closes ? " closes" : "")") }; return l.joined(separator: ", ") }
}

/// What the pointer does in the design of `actiontest`, step by step, as Figma's help says it.
func pointerChecks(_ k: PartsKit, _ a: Node, _ at: (Node, String...) -> Node) throws {
  let s = k.s, ground = s.pages[0]
  func play(_ what: String, _ l: [(String, (Dummy) -> Void, String)]) throws { let d = try Dummy(k.g, a.index, ground: ground); for (w, f, said) in l { f(d); k.check("\(what), \(w)", d.now == said, "\(d.now), not \(said)") } }
  // 360040035834: while hovering and while pressing the prototype goes back as soon as that ends, whatever it did, and that is no step in its history.
  try play("While hovering leads to a screen", [("on it", { $0.move("Hover go") }, "B"), ("off it", { $0.off() }, "A"), ("again", { $0.move("Hover go") }, "B"), ("and off", { $0.off() }, "A")])
  do { let d = try Dummy(k.g, a.index, ground: ground); d.move("Hover go"); d.off(); d.move("Press go"); d.down(); d.up(); k.check("neither is a step to go back to", d.past.isEmpty && d.now == "A", "\(d.past)") }
  try play("While pressing leads to a screen", [("on it", { $0.move("Press go") }, "A"), ("pressed", { $0.down() }, "B"), ("let go", { $0.up() }, "A")])
  try play("While hovering opens an overlay", [("on it", { $0.move("Hover over") }, "A, Tip 166,54 80x30"), ("off it", { $0.off() }, "A"), ("pressed", { $0.move("Press over"); $0.down() }, "A, Tip 244,54 80x30"), ("let go", { $0.up() }, "A")])
  try play("An overlay over the layer that opened it", [("on it", { $0.move("Hover big") }, "A, Big 20,20 360x560 veil"), ("still on it", { $0.move(CGPoint(x: $0.at.x + 5, y: $0.at.y + 3)) }, "A, Big 20,20 360x560 veil"), ("off it", { $0.off() }, "A")])
  // Mouse up counts wherever the button was pressed, a click only on the layer it began on.
  try play("A menu", [("opens when the button goes down", { $0.move("Head"); $0.down() }, "A, Menu 10,102 100x80"), ("stays while the pointer moves on it", { $0.move("Menu/Item") }, "A, Menu 10,102 100x80"), ("letting go there chooses", { $0.up() }, "C")])
  try play("A click", [("that began elsewhere", { $0.move("Low"); $0.down(); $0.move("Long"); $0.up() }, "A"), ("that ended elsewhere", { $0.move("Long"); $0.down(); $0.move("Low"); $0.up() }, "A"), ("on one layer", { $0.click("Long") }, "B"), ("and back", { $0.click("Back") }, "A")])
  // 20953528101783: the button of the course, also as an instance in an instance.
  for (what, n) in [("Save", "Save"), ("In a card/Inner", "Inner")] {
    try play("The button of the course as \(what)", [("hovered", { $0.move(what) }, "A, \(n) Hover Unsaved"), ("pressed", { $0.down() }, "A, \(n) Pressed Unsaved"), ("left while pressed", { $0.off() }, "A"), ("let go outside", { $0.up() }, "A"),
      ("hovered again", { $0.move(what) }, "A, \(n) Hover Unsaved"), ("pressed again", { $0.down() }, "A, \(n) Pressed Unsaved"), ("let go", { $0.up() }, "A, \(n) Hover Saved"), ("left", { $0.off() }, "A, \(n) Default Saved"),
      ("a third time", { $0.move(what) }, "A, \(n) Hover Saved"), ("pressed", { $0.down() }, "A, \(n) Pressed Saved"), ("let go", { $0.up() }, "A, \(n) Hover Unsaved"), ("left as it began", { $0.off() }, "A")]) }
  try play("One that is lit while pressed", [("on it", { $0.move("Lamp") }, "A"), ("pressed", { $0.down() }, "A, Lamp Held"), ("let go", { $0.up() }, "A"), ("pressed again and left", { $0.down(); $0.off() }, "A, Lamp Held"), ("let go outside", { $0.up() }, "A")])
  // 360061175334: different triggers all count, each on the nearest layer that has it.
  do { let d = try Dummy(k.g, a.index, ground: ground); d.move("Outer/Core"); d.down(); d.up(); k.check("Mouse down inside, While pressing around it", d.played == ["down", "press"], "\(d.played)"); let e = try Dummy(k.g, a.index, ground: ground); e.move("Outer"); e.move(CGPoint(x: e.at.x + 60, y: e.at.y + 20)); e.down(); e.up(); k.check("only what is under the pointer", e.played == ["press"], "\(e.played)") }
  // 360039818254: what is swapped in keeps the place, the background and the closing of the one before.
  try play("Swap overlay", [("open", { $0.click("Swap") }, "A, First 100,500 200x100 veil closes"), ("swapped", { $0.click("First/Next") }, "A, Second 120,540 160x60 veil closes"), ("a click beside it closes it", { $0.click("Count") }, "A"), ("nothing is left open", { $0.off() }, "A")])
  try play("Swapped while hovering", [("open", { $0.click("Swap") }, "A, First 100,500 200x100 veil closes"), ("on it", { $0.move("First/Peek") }, "A, Tip 160,570 80x30 veil closes"), ("off it", { $0.move(CGPoint(x: 110, y: 595)) }, "A, First 100,500 200x100 veil closes")])

  // The way back, and what is over at once.
  func back(_ m: String) -> String { var x = Link.Action(kind: .back); x.move = m; return x.reversed.move }
  k.check("movements the other way round", ["PUSH_FROM_LEFT", "PUSH_FROM_TOP", "MOVE_FROM_RIGHT", "MOVE_OUT_TO_BOTTOM", "SLIDE_FROM_TOP", "SLIDE_OUT_TO_LEFT", "DISSOLVE", "SMART_ANIMATE", "INSTANT_TRANSITION"].map(back) == ["PUSH_FROM_RIGHT", "PUSH_FROM_BOTTOM", "MOVE_OUT_TO_RIGHT", "MOVE_FROM_BOTTOM", "SLIDE_OUT_TO_TOP", "SLIDE_FROM_LEFT", "DISSOLVE", "SMART_ANIMATE", "INSTANT_TRANSITION"])
  func visit(_ i: Int, _ e: Link.Event, _ b: Visit<Int>.Back) -> Visit<Int> { Visit(event: e, mark: i, spot: .zero, back: b) }; let act = Link.Action(kind: .back)
  do { var l = [visit(0, .hover, .over(1)), visit(1, .hover, .over(2)), visit(2, .press, .over(3))]; let x = Visit.due(&l) { $0.mark == 1 }; k.check("what came later is over as well, the last one first", x.map(\.mark) == [2, 1] && l.map(\.mark) == [0]); k.check("nothing is over", Visit.due(&l) { $0.mark == 5 }.isEmpty && l.count == 1)
    l = [visit(0, .hover, .over(1)), visit(1, .hover, .screen(9, act)), visit(2, .press, .screen(8, act))]; let y = Visit.due(&l) { $0.event == .hover }; k.check("the first screen that was left takes the rest along", y.map(\.mark) == [1] && l.isEmpty) }

  // On drag.
  func action(_ m: String, _ t: Node? = nil, _ q: Link.Kind = .go) -> Link.Action { var x = Link.Action(kind: q, target: t?.index); x.move = m; x.time = 0.3; return x }; let size = CGSize(width: 400, height: 600), from = CGPoint(x: 200, y: 300)
  func far(_ m: String, _ dx: CGFloat, _ dy: CGFloat, _ goes: CGVector? = nil) -> Double { var p = Pull(from: from, action(m), size: size, goes: goes); return (p.move(to: CGPoint(x: from.x + dx, y: from.y + dy)) * 1000).rounded() / 1000 }
  k.check("a push follows the pointer", [far("PUSH_FROM_RIGHT", -100, 0), far("PUSH_FROM_RIGHT", -100, 80), far("PUSH_FROM_RIGHT", 50, 0), far("PUSH_FROM_RIGHT", -900, 0), far("PUSH_FROM_LEFT", 100, 0), far("MOVE_FROM_BOTTOM", 0, -150), far("MOVE_FROM_TOP", 0, 150), far("SLIDE_OUT_TO_LEFT", -100, 0), far("MOVE_OUT_TO_BOTTOM", 0, 300)] == [0.25, 0.25, 0, 1, 0.25, 0.25, 0.25, 0.25, 0.5])
  k.check("a layer that moves by itself is pulled along", far("SMART_ANIMATE", 45, 0, CGVector(dx: 90, dy: 0)) == 0.5 && far("SMART_ANIMATE", 0, 45, CGVector(dx: 90, dy: 0)) == 0); k.check("nothing moves: every way counts", far("DISSOLVE", 0, 100) == 0.5 && far("DISSOLVE", -60, 80) == 0.5)
  do { var p = Pull(from: from, action("PUSH_FROM_RIGHT"), size: size, goes: nil); p.move(to: CGPoint(x: 0, y: 300)); let half = p.completes; p.move(to: CGPoint(x: -1, y: 300)); k.check("past the middle it goes on", !half && p.completes); k.check("only along its way", p.suits(CGVector(dx: -10, dy: 5)) && !p.suits(CGVector(dx: 10, dy: 0)) && !p.suits(CGVector(dx: 0, dy: 10))); p.reach(CGSize(width: 800, height: 100)); p.move(to: CGPoint(x: 0, y: 300)); k.check("over another distance", abs(p.share - 0.25) < 0.001) }
  do { let st = try Stage(s, screen: a.index, ground: ground); var knob: Node?; st.each { if $0.p.name == "Slider" { knob = $0.children.first }; return true }
    let low = s.component(of: knob!.parent!)!, set = s.shown?.children.first { $0.children.contains { $0.index == low } }, high = set!.children[1]; k.check("how far a knob goes", st.goes(knob!, action("SMART_ANIMATE", high, .state), ground: ground).map { Int($0.dx.rounded()) } == 90)
    let e1 = s.shown!.children.first { $0.p.name == "E 1" }!, e2 = s.shown!.children.first { $0.p.name == "E 2" }!, one = try Stage(s, screen: e1.index, ground: ground); k.check("and what goes most on a screen", one.goes(one.screen, action("SMART_ANIMATE", e2), ground: ground).map { Int($0.dx.rounded()) } == 280)
    // A link on a layer in an instance changes the instance: that is what has to be remembered, or nothing moves.
    let was = st.before(knob!, showing: high.index)!; _ = try st.show(st.holder(knob!, high.index)!, high.index); let m = Mover(k.g.painter, was, scale: 1, view: CGRect(origin: .zero, size: size), within: 5).change(smart: true)
    func all(_ l: [Piece]) -> [Piece] { l.flatMap { [$0] + all($0.kids) } }; k.check("the knob moves by itself", all(m?.pieces ?? []).contains { q in q.from.map { a in q.to.map { b in abs(b.middle.x - a.middle.x - 90) < 0.5 } ?? false } ?? false }, "\(all(m?.pieces ?? []).map { "\($0.key) \($0.from?.middle.x ?? -1) \($0.to?.middle.x ?? -1)" })") }

  // What the prototype tab shows about overlays, what can be scrolled to, and where Restart goes.
  func called(_ i: Int) -> String { s.title(i) }; let uses = s.overlayUses(ground); k.check("frames that open as overlays", Set(uses.keys.map(called)) == ["Tip", "Big", "Menu", "First", "Second", "Sheet"], "\(uses.keys.map(called).sorted())"); k.check("and by whom", Set((uses.first { called($0.key) == "Tip" }?.value ?? []).map(called)) == ["Hover over", "Press over", "Peek"])
  let down = at(a, "Hover down"), goals = s.scrollGoals(down).compactMap(\.p.name); k.check("only the direct children of what scrolls", goals.contains("Low") && goals.contains("Outer") && !goals.contains("Core") && !goals.contains("Hover down"), "\(goals)")
  let deep = s.scrollGoals(at(a, "Outer", "Core")).compactMap(\.p.name); k.check("not from a frame that doesn't scroll", deep.contains("Low") && !deep.contains("Outer"), "\(deep)"); let turned = try s.changePlay(at(a, "Outer"), .scrolls(2)); k.check("nor itself", !s.scrollGoals(at(a, "Outer", "Core")).contains { $0.p.name == "Core" }); _ = s.revert(turned, k.g.archive)
  let there = s.shown!.children, c = there.first { $0.p.name == "C" }!, d = there.first { $0.p.name == "D" }!; k.check("the start of its flow", s.flowStart(ground, around: c.index, [a.index]) == a.index && s.flowStart(ground, around: d.index, [c.index, a.index]) == a.index); k.check("the first flow, when none leads there", s.flowStart(ground, around: a.index, [d.index, c.index]) == d.index); k.check("without flows the first frame", s.flowStart(ground, around: d.index, []) == s.playOrder(ground).first)
  k.check("an instance tells its own interactions from those of its variant", s.variantItems(at(a, "Save")).count == s.linkItems(at(a, "Save")).count && s.variantItems(at(a, "Hover go")).isEmpty && !s.variantItems(at(a, "Lamp")).isEmpty && s.linkItems(at(a, "Lamp")).count > s.variantItems(at(a, "Lamp")).count)
  // The same interaction copied from two layers is one.
  let two = [at(a, "Hover go"), at(a, "Press go")].map { LinkSeat($0, s.linkItems($0)[0].id) }, extra = try s.changeLink(at(a, "Low"), nil, .add(.init(kind: .back))), more = try s.changeLink(at(a, "Outer"), nil, .add(.init(kind: .back))), clip = try s.copied([LinkSeat(at(a, "Low"), extra.id), LinkSeat(at(a, "Outer"), more.id)])
  let pasted = try s.paste(clip, on: [at(a, "Count")]); k.check("pasted once, without a word", pasted.refused.isEmpty && s.linkItems(at(a, "Count")).count == 1, "\(pasted.refused.map(\.message))"); let both = try s.paste(s.copied(two), on: [at(a, "Outside count")]); k.check("two different ones both come", s.linkItems(at(a, "Outside count")).count == 2); for x in [both.step, pasted.step, more.step, extra.step] { _ = s.revert(x, k.g.archive) }

  // A drag that is let go of too early never happened: what it would have changed, or put back, isn't remembered on this screen or the next one.
  do { func screen(_ n: String) throws -> Stage { try Stage(s, screen: there.first { $0.p.name == n }!.index, ground: ground) }; func copy(_ st: Stage, _ n: String) -> Node { var hit: Node?; st.each { if $0.p.name == n, $0.p.type == "INSTANCE" { hit = $0 }; return true }; return hit! }
    func other(_ st: Stage, _ n: String) -> Bool { let c = copy(st, n); return st.state(c) != st.design(c) }; let mind = PlayMemory(), a = try screen("Near"), before = mind.moment
    for n in ["Slider", "Save"] { let c = copy(a, n), to = s.statesNear(c).first { $0 != a.state(c) }!; let r = try a.show(c, to)!; mind.note(a, r.node, to) }; let after = mind.moment
    let b = try screen("Next"); _ = mind.arrive(b, .init()); k.check("what somebody did is shared", other(b, "Slider") && other(b, "Save")); mind.moment = before; let c = try screen("Next"); _ = mind.arrive(c, .init()); k.check("what was taken back isn't", !other(c, "Slider") && !other(c, "Save"))
    let d = try screen("Near"); _ = mind.arrive(d, .init()); k.check("nor on the screen itself", !other(d, "Slider")); mind.moment = after; mind.forget(b, in: b.screen, places: true, states: true); let e = try screen("Next"); _ = mind.arrive(e, .init()); k.check("a link puts everything back", !other(e, "Save"))
    mind.moment = after; let f = try screen("Next"); _ = mind.arrive(f, .init()); k.check("unless it was let go of", other(f, "Save") && other(f, "Slider")) }
}
