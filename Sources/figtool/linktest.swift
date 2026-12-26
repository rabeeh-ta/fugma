import Foundation
import CoreGraphics
import FigCodec

/// figtool folder linktest [design.fig seconds] : links made, changed, undone, exported, opened again and played.
/// With a design it also changes links in that one, only in memory, and gets its state changes ready to move.
func linkTest(_ dir: URL, _ design: URL?, _ seconds: Double) throws {
  var ok = 0, bad = 0; func check(_ w: String, _ b: Bool) { if b { ok += 1 } else { bad += 1; if bad < 40 { print("FAIL", w) } } }
  func ms(_ f: () throws -> Void) rethrows -> Double { let t = Date(); try f(); return Date().timeIntervalSince(t) * 1000 }
  func same(_ a: Link.Action, _ b: Link.Action) -> Bool { "\(a.kind)" == "\(b.kind)" && a.target == b.target && a.move == b.move && abs(a.time - b.time) < 0.0005 && a.keepsPlace == b.keepsPlace && a.resetsPlaces == b.resetsPlaces && a.resetsStates == b.resetsStates && a.resetsVideos == b.resetsVideos && (a.move == "INSTANT_TRANSITION" || a.curve == b.curve) && (!["CUSTOM_CUBIC", "CUSTOM_SPRING"].contains(a.curve) || Swift.zip(a.bezier, b.bezier).allSatisfy { abs($0 - $1) < 0.001 }) }
  func throwsIt(_ f: () throws -> Void) -> Bool { do { try f(); return false } catch { return true } }

  // MARK: Pace
  for (n, c) in Pace.curves { let p = Pace(.bezier(c[0], c[1], c[2], c[3]), 0.5); check("curve \(n) starts and ends", abs(p.at(0)) < 0.001 && abs(p.at(0.5) - 1) < 0.001) }
  for (n, s) in Pace.springs { let p = Pace(.spring(mass: s[0], stiffness: s[1], damping: s[2]), Pace.rest(s[0], s[1], s[2])); check("spring \(n) comes to rest", abs(p.at(0)) < 0.001 && abs(p.at(p.time) - 1) < 0.005 && p.time > 0.1 && p.time < 5) }

  // MARK: A design from nothing
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("links.fig"), v = dir.appendingPathComponent("links-out.fig"); defer { try? fm.removeItem(at: u); try? fm.removeItem(at: v) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); var one: Node!, two: Node!, box: Node!, low: Node!
  _ = try s.recorded { one = try s.create("FRAME", name: "One", in: p, frame: CGRect(x: 0, y: 0, width: 400, height: 800)); two = try s.create("FRAME", name: "Two", in: p, frame: CGRect(x: 500, y: 0, width: 400, height: 800))
    box = try s.create("ROUNDED_RECTANGLE", name: "Card", in: one, frame: CGRect(x: 20, y: 20, width: 100, height: 60)); low = try s.create("ROUNDED_RECTANGLE", name: "Card", in: two, frame: CGRect(x: 200, y: 400, width: 160, height: 90)) }
  let clean = s.doc.edits; func bytes(_ i: Int) -> Data? { s.doc.edits[i] }
  var a = Link.Action(kind: .go, target: two.index); a.move = "SMART_ANIMATE"; a.time = 0.4; a.curve = "GENTLE_SPRING"
  let made = try s.changeLink(box, nil, .add(a)); var l = s.linkItems(box)
  check("one link", l.count == 1 && l.first?.id == made.id && l[0].link.event == .click); if case .does(let b)? = l.first?.steps.first { check("as made", same(a, b)) } else { check("as made", false) }
  check("nothing else changed", Set(s.doc.edits.keys) == Set(clean.keys) && clean.allSatisfy { $0.key == box.index || s.doc.edits[$0.key] == $0.value })
  let after = s.doc.edits; _ = s.revert(made.step, g.archive); check("undone to the same bytes", s.doc.edits == clean); let redo = try s.changeLink(box, nil, .add(a)); var id = redo.id; check("made again", s.linkItems(box).count == 1); _ = after
  func roundtrip(_ w: String, _ c: LinkChange, _ f: (LinkItem?) -> Bool) throws { let was = s.doc.edits, r = try s.changeLink(box, id, c); check(w, f(s.linkItems(box).first { $0.id == r.id })); let now = s.doc.edits; _ = s.revert(r.step, g.archive); check("\(w), undone", s.doc.edits == was); _ = try s.changeLink(box, id, c); if case .remove = c {} else { check("\(w), again", s.doc.edits == now) } }
  func act(_ i: LinkItem?, _ k: Int = 0) -> Link.Action? { guard let i, i.steps.indices.contains(k), case .does(let a) = i.steps[k] else { return nil }; return a }
  for (e, wait, keys) in [(Link.Event.hover, 0, []), (.press, 0, []), (.key, 0, [13]), (.wait, 1.2, []), (.enter, 0, []), (.leave, 0, []), (.down, 0, []), (.up, 0, []), (.drag, 0, []), (.click, 0, [])] as [(Link.Event, Double, [Int])] {
    try roundtrip("starts with \(e)", .when(e, wait: wait, keys: keys)) { $0.map { ($0.link.event == e || e == .enter && $0.link.event == .mouseIn || e == .leave && $0.link.event == .mouseOut) && (e != .wait || abs($0.link.wait - wait) < 0.001) && (e != .key || $0.link.keys == keys) } ?? false } }
  for m in ["INSTANT_TRANSITION", "DISSOLVE", "SMART_ANIMATE"] + ["MOVE_FROM_", "PUSH_FROM_", "SLIDE_FROM_", "MOVE_OUT_TO_", "SLIDE_OUT_TO_"].flatMap({ k in ["LEFT", "RIGHT", "TOP", "BOTTOM"].map { k + $0 } }) {
    var b = a; b.move = m; b.time = 0.35; b.curve = "OUT_CUBIC"; try roundtrip("moves by \(m)", .step(0, b)) { act($0).map { same(b, $0) } ?? false } }
  for c in Pace.curves.keys.sorted() + Pace.springs.keys.sorted() + ["CUSTOM_CUBIC", "CUSTOM_SPRING"] { var b = a; b.curve = c; b.bezier = c == "CUSTOM_CUBIC" ? [0.1, 0.2, 0.3, 1.4] : c == "CUSTOM_SPRING" ? [1, 250, 18, 0] : Pace.curves[c] ?? Pace.springs[c]!; b.time = 0.5; guard c != "EASE_IN" else { continue }; try roundtrip("curve \(c)", .step(0, b)) { act($0).map { same(b, $0) } ?? false } }
  for k in [Link.Kind.over, .swap, .back, .close, .url("https://example.com"), .go] { var b = Link.Action(kind: k); switch k { case .go, .over, .swap: b = a; b.kind = k; default: break }; try roundtrip("does \(k)", .step(0, b)) { act($0).map { "\($0.kind)" == "\(k)" && $0.target == b.target } ?? false } }
  var back = a; back.resetsPlaces = true; back.resetsStates = true; back.resetsVideos = true; try roundtrip("puts everything back", .step(0, back)) { act($0).map { same(back, $0) } ?? false }; try roundtrip("puts nothing back", .step(0, a)) { act($0).map { same(a, $0) } ?? false }
  // As links were before 24 May 2023: what they say about the place is read and changed, and changing them doesn't make them newer.
  var keep = a; keep.keepsPlace = true; try roundtrip("an older one", .age(keeps: false)) { $0?.link.older == true && act($0)?.older == true && act($0)?.keepsPlace == false }; try roundtrip("keeps its place", .step(0, keep)) { act($0)?.keepsPlace == true && $0?.link.older == true }
  var slow = keep; slow.time = 0.7; try roundtrip("an older one takes longer", .step(0, slow)) { abs((act($0)?.time ?? 0) - 0.7) < 1e-5 && act($0)?.keepsPlace == true && $0?.link.older == true }; try roundtrip("updated", .update) { $0?.link.older == false && act($0)?.keepsPlace == false && act($0)?.resetsPlaces == false }; try roundtrip("does two things", .step(1, .init(kind: .close))) { $0?.steps.count == 2 }; try roundtrip("does one again", .removeStep(1)) { $0?.steps.count == 1 }
  check("no link to nowhere", throwsIt { _ = try s.changeLink(box, nil, .add(.init(kind: .go))) }); do { let made = try s.recorded { let id = try s.changeLink(box, nil, .add(.init(kind: .url(" ")))).id; let i = s.linkItems(box).first { $0.id == id }; if case .does(let a)? = i?.lead, case .url(let u) = a.kind { check("an address may still be missing", u.isEmpty) } else { check("an address may still be missing", false) } }; _ = s.revert(made, g.archive) }; check("no state without a component", throwsIt { _ = try s.changeLink(box, nil, .add(.init(kind: .state, target: two.index))) })
  let second = try s.changeLink(box, nil, .add(.init(kind: .back))); check("two links in order", s.linkItems(box).map(\.id) == [id, second.id])
  func play(_ w: String, _ n: Node, _ c: PlayChange, _ f: (PlayTraits) -> Bool) throws { let was = s.doc.edits, st = try s.changePlay(n, c); check(w, f(s.playTraits(n))); _ = s.revert(st, g.archive); check("\(w), undone", s.doc.edits == was); _ = try s.changePlay(n, c) }
  for i in [1, 2, 3, 0, 2] { try play("scrolls \(i)", one, .scrolls(i)) { $0.scrolls == i } }; try play("stays", box, .stays(1)) { $0.stays == 1 }
  // What stays in place is always in front of what scrolls.
  func kept(_ e: [Int: Data]) -> [Int: Data] { e.filter { !$0.value.isEmpty } }     // a new layer that was undone leaves an empty record
  do { let was = s.doc.edits, order = one.children.map(\.index); var under: Node!
    let first = try s.recorded { under = try s.create("ROUNDED_RECTANGLE", name: "Under", in: one, frame: CGRect(x: 0, y: 0, width: 20, height: 20)) }
    check("a new layer comes behind it", one.children.last === box && one.children.contains { $0 === under })
    let up = try s.reorder([under], up: true, all: true); check("and can't pass it", one.children.last === box); _ = s.revert(up, g.archive)
    let loose = try s.changePlay(box, .stays(0)); check("loose, still in its place", one.children.last === box); let back = try s.reorder([box], up: false, all: true); check("sent to the back", one.children.first === box)
    let held = try s.changePlay(box, .stays(1)); check("held again, in front", one.children.last === box && s.playTraits(box).stays == 1); check("records agree", { let l = one.children.map(\.index), mine = Set(l); return s.everything(in: s.pages[0]).filter(mine.contains) == l }())
    for t in [held, back, loose, first] { _ = s.revert(t, g.archive) }; check("order undone", one.children.map(\.index) == order); check("contents undone", kept(s.doc.edits) == kept(was))
    let row = try s.recorded { under = try s.create("FRAME", name: "Row", in: one, frame: CGRect(x: 0, y: 0, width: 90, height: 40)); _ = try s.create("ROUNDED_RECTANGLE", name: "In it", in: under, frame: CGRect(x: 0, y: 0, width: 20, height: 20)); _ = try s.change([(under, [.flow(.start)])]) }
    check("not in a row that is arranged", throwsIt { _ = try s.changePlay(under.children[0], .stays(1)) }); _ = s.revert(row, g.archive); check("row undone", kept(s.doc.edits) == kept(was) && one.children.map(\.index) == order) }
  for i in Array(0...7) + [5] { try play("place \(i)", two, .place(i)) { $0.place == i } }; try play("closes outside", two, .closesOutside(true)) { $0.closesOutside }; try play("veil", two, .veil([0, 0, 0, 0.25])) { ($0.veil?.last).map { abs($0 - 0.25) < 0.001 } ?? false }
  try play("starts", one, .start("First")) { $0.start == "First" }; try play("a second start", two, .start("Second")) { $0.start == "Second" }; try play("renamed", one, .start("Main")) { $0.start == "Main" }
  check("both starts", Set(s.flows(0).map(\.name)) == ["Main", "Second"]); try play("one start less", two, .start(nil)) { $0.start == nil }; check("one start", s.flows(0).map(\.screen) == [one.index])

  // Out and in again: the same links on the same layers.
  try s.export(from: g.archive, to: v, changes: s.doc.changes); let h = try Engine(v), q = try h.scene.page(0), one2 = q.children.first { $0.p.name == "One" }!, two2 = q.children.first { $0.p.name == "Two" }!, box2 = h.sync { one2.children[0] }
  func plain(_ e: Engine, _ n: Node) -> [String] { e.scene.linkItems(n).map { i in "\(i.id.base64EncodedString()) \(i.link.event) " + i.steps.map { if case .does(let a) = $0 { return "\(a.kind) \(a.target.map(e.scene.title) ?? "-") \(a.move) \(Int((a.time * 1000).rounded())) \(a.curve) \(a.keepsPlace) \(a.resetsPlaces)" }; return "?" }.joined(separator: "|") } }
  check("links after opening", plain(h, box2) == plain(g, box) && plain(h, box2).count == 2); check("traits after opening", "\(h.scene.playTraits(two2))" == "\(s.playTraits(two))" && "\(h.scene.playTraits(one2))" == "\(s.playTraits(one))"); check("start after opening", h.scene.flows(0).map(\.name) == ["Main"])
  // Played, and the parts of the smart change between the two screens.
  let from = try h.sync { try Stage(h.scene, screen: one2.index, ground: h.scene.pages[0]) }, to = try h.sync { try Stage(h.scene, screen: two2.index, ground: h.scene.pages[0]) }
  let card = h.sync { () -> Node? in var f: Node?; from.each { if $0.p.name == "Card" { f = $0 }; return true }; return f }; check("plays the link", card.map { from.links($0).first?.actions.first?.target } == two2.index)
  do { let st = try h.sync { try Stage(h.scene, screen: one2.index, ground: h.scene.pages[0]) }; _ = try h.sync { try st.open(two2.index, view: CGRect(x: 0, y: 0, width: 1000, height: 800), from: nil, offset: nil) }
    let im = h.sync { h.painter.render(st.page, CGRect(x: 0, y: 700, width: 20, height: 20), scale: 1) }, b = im?.dataProvider?.data.map { [UInt8]($0 as Data) } ?? []; check("the colour behind is as strong as asked, \(b.first ?? 0)", b.first.map { abs(Int($0) - 191) <= 2 } ?? false) }
  let m = h.sync { Mover(h.painter, from.asIs, scale: 1, view: CGRect(x: 0, y: 0, width: 400, height: 800), pictures: 200, within: 2).turn(to: to) }
  func all(_ l: [Piece]) -> [Piece] { l.flatMap { [$0] + all($0.kids) } }; let moving = all(m?.pieces ?? []).first { $0.from != nil && $0.to != nil && $0.from!.size == CGSize(width: 100, height: 60) }
  check("the card moves and grows", moving?.to?.size == CGSize(width: 160, height: 90)); id = second.id
  let r = try s.changeLink(box, id, .remove); check("removed", s.linkItems(box).count == 1); _ = s.revert(r.step, g.archive); check("back in place", s.linkItems(box).map(\.id).last == id)
  // A copy got its own link first and its component one afterwards: a click does what the copy says.
  let three = try s.create("FRAME", name: "Three", in: p, frame: CGRect(x: 1000, y: 0, width: 400, height: 800)), plate = try s.create("FRAME", name: "Plate", in: one, frame: CGRect(x: 20, y: 300, width: 90, height: 40)), main = try s.makeComponent([plate]).1, twin = try s.duplicate([main], by: CGPoint(x: 0, y: 100)).1[0]
  func goal(_ n: Node) -> [Int?] { s.linkItems(n).map { if case .does(let a)? = $0.steps.first { return a.target }; return nil } }
  let mine = try s.changeLink(twin, nil, .add(.init(kind: .go, target: three.index))); let above = try s.changeLink(main, nil, .add(.init(kind: .go, target: two.index)))
  check("a copy's own click comes first", goal(twin) == [three.index, two.index] && goal(main) == [two.index]); _ = try s.changeLink(twin, mine.id, .remove); check("without it the component's is back", goal(twin) == [two.index])
  _ = try s.changeLink(twin, above.id, .remove); check("a copy can go without", goal(twin).isEmpty && goal(main) == [two.index]); g.stop(); h.stop()
  print("own design: \(ok) passed, \(bad) failed")

  // MARK: A real design, in memory only
  guard let design else { if bad > 0 { exit(1) }; return }
  let e = try Engine(design), z = e.scene, end = Date().addingTimeInterval(seconds); var rng = SystemRandomNumberGenerator(), inner = 0, whole = 0, plainOnes = 0, refused = 0, costs: [Double] = [], reads: [Double] = [], springs = 0, gone = 0
  let half = Date().addingTimeInterval(seconds * 0.5)
  pages: for pi in z.pages.indices.shuffled(using: &rng) { guard let pg = try? z.page(pi) else { continue }
    for top in e.sync({ pg.children }).shuffled(using: &rng).prefix(12) { guard Date() < half else { break pages }
      autoreleasepool { e.sync {
        var found: [(Node, [LinkItem])] = [], todo = [top], left = 2500; let mem = Scene.LinkMemory(), t = Date(); while left > 0, let k = todo.popLast() { left -= 1; let i = z.linkItems(k, mem); if !i.isEmpty { found.append((k, i)) }; if k.p.type != "BOOLEAN_OPERATION" { todo += k.children } }
        reads.append(Date().timeIntervalSince(t) * 1000 / Double(2500 - left))
        for (n, items) in found { for i in items { for case .does(let a) in i.steps where Pace.isSpring(a.curve) && a.curve != "GENTLE_SPRING" && a.bezier.count >= 3 { springs += 1; let r = Pace.rest(a.bezier[0], a.bezier[1], a.bezier[2]); check("a spring rests at \(a.time), not \(r)", abs(r - a.time) < 0.05 * max(a.time, 0.2)) } }; _ = n }
        for (n, items) in found.shuffled(using: &rng).prefix(4) { guard let i = items.randomElement(using: &rng), z.closed(n, text: false) == nil else { refused += 1; continue }; let was = z.doc.edits, count = items.count
          do {
            var x: (step: Step, id: Data)!; costs.append(try ms { x = try z.changeLink(n, i.id, .when(.press, wait: 0, keys: [])) }); let now = z.linkItems(n); check("a link of #\(n.index) changes", now.count == count && now.first { $0.id == x.id }?.link.event == .press)
            check("only a little is written", Set(z.doc.edits.keys).subtracting(was.keys).count <= 1); _ = z.revert(x.step, e.archive); check("#\(n.index) as before", z.doc.edits == was && z.linkItems(n).map(\.id) == items.map(\.id))
            x = try z.changeLink(n, i.id, .remove); check("a link of #\(n.index) is gone", !z.linkItems(n).contains { $0.id == i.id } && z.linkItems(n).count == count - 1); gone += 1; _ = z.revert(x.step, e.archive); check("#\(n.index) has it back", z.doc.edits == was && z.linkItems(n).map(\.id) == items.map(\.id))
            if n.insideInstance { inner += 1 } else if n.p.type == "INSTANCE" { whole += 1 } else { plainOnes += 1 }
          } catch { refused += 1 } } } } } }
  func mid(_ l: [Double]) -> String { let s = l.sorted(); return s.isEmpty ? "-" : String(format: "%.2f middle, %.2f most", s[s.count / 2], s.last!) }
  print("changed links: \(plainOnes) on layers, \(whole) on copies, \(inner) inside copies, \(gone) removed, \(refused) refused; \(springs) springs; change ms \(mid(costs)); read ms per layer \(mid(reads))")
  // State changes, made ready to move.
  var prepared: [Double] = [], moves = 0, none = 0, late = 0, parts: [Int] = [], pixels: [Int] = []; var screens: [(Int, Int)] = []; for p in z.pages.indices { for f in z.flows(p) { screens.append((p, f.screen)) } }; screens.shuffle(using: &rng)
  for (p, i) in screens { guard Date() < end else { break }
    try autoreleasepool { let st = try e.sync { try Stage(z, screen: i, ground: z.pages[p]) }; let size = st.size; var l: [(Node, Int)] = []; e.sync { var n = 0; st.each { k in n += 1; guard n < 3000 else { return false }; for q in st.links(k) { for a in q.actions { if case .state = a.kind, let t = a.target { l.append((k, t)) } } }; return true } }
      for (k, t) in l.shuffled(using: &rng).prefix(8) { guard Date() < end else { return }; e.sync {
        guard let c = st.holder(k, t), c.parent != nil, st.state(c) != t, let b = st.before(c), (try? st.show(c, t)) != nil else { return }
        let view = CGRect(x: 0, y: max(st.area(c).midY - 450, 0), width: size.width, height: 900), w = Mover(e.painter, b, scale: 2, view: view, within: 0.15); var out: Motion?; prepared.append(ms { out = w.change(smart: true) })
        if w.late { late += 1 }; if let out { moves += 1; parts.append(all(out.pieces).count); pixels.append(out.pieces.reduce(0) { $0 + $1.pixels }); check("parts have a place", all(out.pieces).allSatisfy { $0.from != nil || $0.to != nil }); let keys = all(out.pieces).map(\.key); check("parts have their own names", Set(keys).count == keys.count) } else { none += 1 } } } } }
  print("state changes: \(moves) move, \(none) with nothing to move, \(late) late; ready in ms \(mid(prepared)); parts \(parts.sorted().dropFirst(parts.count / 2).first ?? 0) middle, \(parts.max() ?? 0) most; pixels \(pixels.max() ?? 0) most"); check("the design is as it was", !z.doc.hasChanges); e.stop()
  print("\(ok) passed, \(bad) failed"); if bad > 0 { exit(1) }
}
