import CoreGraphics
import Foundation
import FigCodec

/// Every trigger and every action, changed one at a time on a layer by itself, on an instance, on a layer in one, and in an instance in an instance; also hidden, locked, mirrored and 0 wide.
/// One undo brings back every byte, done again it is the same as before, and so it is after saving and opening.
func linkEdits(_ dir: URL) throws -> Bool {
  let k = try PartsKit("linkedits", dir), s = k.s, p = k.p
  func shell(_ n: String, _ r: (Int, Int, Int, Int), in q: Node? = nil) throws -> Node { let f = try k.make("FRAME", n, r, in: q); _ = try s.change([(f, [.fill([1, 1, 1])])]); return f }
  func find(_ q: Node, _ way: [String]) -> Node? { way.reduce(Optional(q)) { n, w in n?.children.first { $0.p.name == w } } }
  func named(_ n: Node, _ t: String) throws -> Node { _ = try s.change([(n, [.rename(t)])]); return n }
  let states = try [shell("Off", (900, 0, 60, 30)), shell("On", (900, 50, 60, 30))].map { f -> Node in _ = try k.make("ROUNDED_RECTANGLE", "Part", (5, 5, 20, 20), in: f); return try s.makeComponent([f]).1 }, set = try s.makeSet(states).1, off = set.children[0].index, on = set.children[1].index
  let card = try s.makeComponent([shell("Card", (900, 150, 100, 60))]).1; _ = try named(s.placeCopy(of: off, in: card, at: CGPoint(x: 940, y: 180)).1, "Inner")
  let one = try shell("One", (0, 0, 400, 600)), two = try shell("Two", (450, 0, 400, 600)), tip = try shell("Tip", (900, 300, 80, 30))
  let low = try k.make("ROUNDED_RECTANGLE", "Low", (10, 500, 50, 50), in: one), plain = try k.make("ROUNDED_RECTANGLE", "Plain", (10, 10, 50, 50), in: one)
  _ = try named(s.placeCopy(of: off, in: one, at: CGPoint(x: 100, y: 40)).1, "Copy"); _ = try named(s.placeCopy(of: card.index, in: one, at: CGPoint(x: 260, y: 60)).1, "Outer"); _ = try named(s.placeCopy(of: off, in: one, at: CGPoint(x: 100, y: 140)).1, "Turned"); _ = low
  for (n, e) in [("Hidden", Edit.visible(false)), ("Locked", .look(.pinned(true))), ("Thin", .resize(CGSize(width: 0.01, height: 40)))] { let b = try k.make("ROUNDED_RECTANGLE", n, (10, 200, 50, 50), in: one); _ = try s.change([(b, [e])]) }
  if let n = find(one, ["Turned"]) { let t = n.p.transform!; _ = try s.change([(n, [.transform(CGAffineTransform(a: -t.a, b: t.b, c: t.c, d: t.d, tx: t.tx + 60, ty: t.ty))])]) }
  let seats: [(String, [String], states: Bool)] = [("a layer", ["Plain"], false), ("an instance", ["Copy"], true), ("a layer in an instance", ["Copy", "Part"], true), ("an instance in one", ["Outer", "Inner"], true), ("a layer in that", ["Outer", "Inner", "Part"], true), ("one mirrored", ["Turned"], true), ("hidden", ["Hidden"], false), ("locked", ["Locked"], false), ("no width", ["Thin"], false)]
  // Its component leads somewhere as well, so that instances have something from below.
  _ = try s.changeLink(set.children[0], nil, .add(.init(kind: .go, target: two.index)))

  func bytes(_ n: String = "a") throws -> Data { let u = dir.appendingPathComponent("\(n).fig"); try? FileManager.default.removeItem(at: u); try s.export(from: k.g.archive, to: u, changes: s.doc.changes); return try Archive(u).view("canvas.fig") ?? Data() }
  func short(_ v: Double) -> String { String(Int((v * 1000).rounded())) }
  func tell(_ e: Scene, _ n: Node?) -> String {
    guard let n else { return "gone" }
    return e.linkItems(n).map { i in "\(i.link.event) \(short(i.link.wait)) \(i.link.keys) " + i.steps.map { if case .does(let a) = $0 { return "\(a.kind) \(a.target.map(e.title) ?? "-") \(a.move) \(short(a.time)) \(a.curve) \(a.bezier.map { short(Double($0)) }) \(a.offset.map { "\($0)" } ?? "-") \(a.resetsPlaces) \(a.resetsStates) \(a.resetsVideos) \(a.keepsPlace) \(a.older)" }; return "\($0)" }.joined(separator: " then ") }.joined(separator: " and ") }
  func does(_ q: Link.Kind, _ t: Int? = nil, _ move: String = "INSTANT_TRANSITION", _ time: Double = 0, _ curve: String = "OUT_CUBIC", _ more: (inout Link.Action) -> Void = { _ in }) -> Link.Action { var a = Link.Action(kind: q, target: t); a.move = move; a.time = time; a.curve = curve; more(&a); return a }
  let far = CGPoint(x: 12, y: -8)
  var steps: [(String, Link.Action, states: Bool)] = [("Navigate to", does(.go, two.index), false), ("Open overlay", does(.over, tip.index) { $0.offset = far }, false), ("Swap overlay", does(.swap, tip.index, "DISSOLVE", 0.3), false), ("Scroll to", does(.scroll, find(one, ["Low"])!.index, "SMART_ANIMATE", 0.4) { $0.offset = far }, false), ("Back", does(.back), false), ("Close overlay", does(.close), false), ("Open link", does(.url("https://example.com/a?b=c")), false), ("Change to", does(.state, on, "SMART_ANIMATE", 0.2), true),
    ("Navigate to, with what is put back", does(.go, two.index) { $0.resetsPlaces = true; $0.resetsStates = true; $0.resetsVideos = true }, false), ("Change to, with what is put back", does(.state, on) { $0.resetsStates = true }, true)]
  for m in ["DISSOLVE", "SMART_ANIMATE"] + ["MOVE", "PUSH", "SLIDE"].flatMap({ a in ["LEFT", "RIGHT", "TOP", "BOTTOM"].map { "\(a)_FROM_\($0)" } }) + ["MOVE", "SLIDE"].flatMap({ a in ["LEFT", "RIGHT", "TOP", "BOTTOM"].map { "\(a)_OUT_TO_\($0)" } }) { steps.append((m, does(.go, two.index, m, 10), false)) }
  for c in ["LINEAR", "IN_CUBIC", "OUT_CUBIC", "INOUT_CUBIC", "IN_BACK_CUBIC", "OUT_BACK_CUBIC", "INOUT_BACK_CUBIC", "GENTLE_SPRING", "SPRING_PRESET_ONE", "SPRING_PRESET_TWO", "SPRING_PRESET_THREE"] { steps.append((c, does(.go, two.index, "DISSOLVE", 0.35, c), false)) }
  steps.append(("CUSTOM_CUBIC", does(.go, two.index, "DISSOLVE", 0.35, "CUSTOM_CUBIC") { $0.bezier = [0.1, 0.2, 0.7, 0.9] }, false)); steps.append(("CUSTOM_SPRING", does(.go, two.index, "DISSOLVE", 0.35, "CUSTOM_SPRING") { $0.bezier = [1, 200, 10, 0] }, false))
  let events: [(Link.Event, Double, [Int])] = [(.click, 0, []), (.drag, 0, []), (.hover, 0, []), (.press, 0, []), (.key, 0, [16, 65]), (.enter, 0, []), (.leave, 0, []), (.down, 0, []), (.up, 0, []), (.wait, 0.8, []), (.mouseIn, 0, []), (.mouseOut, 0, [])]

  /// One change after another on this layer, back to the byte, forward again, and the last of it in a file.
  func go(_ what: String, _ way: [String], _ l: [(Node, Data?) throws -> (step: Step, id: Data)], _ fits: (LinkItem) -> Bool) throws {
    func here() -> Node? { find(p, ["One"] + way) }; let was = try bytes(), said = tell(s, here()); var id: Data?, made: [Step] = []
    do { for f in l { guard let n = here() else { break }; let r = try f(n, id); id = r.id; made.append(r.step) } } catch { k.check("\(what): \(error)", false); return }
    let new = tell(s, here()), after = try bytes(); k.check("\(what): as asked", here().map { s.linkItems($0).contains { $0.id == id && fits($0) } } == true, new); k.check("\(what): the others stay", here().map { s.linkItems($0).count } == (said.isEmpty ? 0 : said.components(separatedBy: " and ").count) + 1, "\(said) | \(new)")
    let e = try Engine(dir.appendingPathComponent("a.fig")), q = try e.scene.page(0); let read = e.sync { tell(e.scene, find(q, ["One"] + way)) }; k.check("\(what): opened again", read == new, "\(new) | \(read)"); e.stop()
    var back: [Step] = []; for x in made.reversed() { back.append(s.revert(x, k.g.archive)) }; let old = try bytes("b"); if old != was, k.bad == 0 { try s.export(from: k.g.archive, to: dir.appendingPathComponent("undone.fig"), changes: s.doc.changes); try was.write(to: dir.appendingPathComponent("was.canvas")) }; k.check("\(what): undone to the byte", old == was && tell(s, here()) == said, "\(was.count) \(old.count) \(said) | \(tell(s, here()))")
    var forth: [Step] = []; for x in back.reversed() { forth.append(s.revert(x, k.g.archive)) }; k.check("\(what): done again", try bytes() == after && tell(s, here()) == new, tell(s, here())); for x in forth.reversed() { _ = s.revert(x, k.g.archive) } }
  for q in seats {
    for (e, wait, keys) in events { try go("\(e) on \(q.0)", q.1, [{ n, _ in try s.changeLink(n, nil, .add(does(.go, two.index))) }, { n, id in try s.changeLink(n, id, .when(e, wait: wait, keys: keys)) }]) { $0.link.event == e && abs($0.link.wait - wait) < 0.001 && $0.link.keys == keys } }
    for (w, a, needs) in steps where !needs || q.states { try go("\(w) on \(q.0)", q.1, [{ n, _ in try s.changeLink(n, nil, .add(does(.back))) }, { n, id in try s.changeLink(n, id, .step(0, a)) }]) { i in
      guard case .does(let b)? = i.steps.first, i.steps.count == 1 else { return false }; return "\(b.kind)" == "\(a.kind)" && b.target == a.target && b.move == a.move && (a.move == "INSTANT_TRANSITION" || abs(b.time - a.time) < 0.001 && b.curve == a.curve) && b.offset == a.offset && b.resetsPlaces == a.resetsPlaces && b.resetsStates == a.resetsStates && b.resetsVideos == a.resetsVideos } } }
  // Settings of frames and layers.
  func trait(_ what: String, _ n: @escaping () -> Node?, _ c: PlayChange, _ fits: (PlayTraits) -> Bool) throws {
    let was = try bytes(); guard let x = n() else { return k.check(what + ": there", false) }; let st: Step; do { st = try s.changePlay(x, c) } catch { return k.check("\(what): \(error)", false) }; let after = try bytes(); k.check(what + ": as asked", n().map { fits(s.playTraits($0)) } ?? false, "\(n().map { s.playTraits($0) } as Any)")
    let back = s.revert(st, k.g.archive); k.check(what + ": undone to the byte", try bytes() == was); let forth = s.revert(back, k.g.archive); k.check(what + ": done again", try bytes() == after); _ = s.revert(forth, k.g.archive) }
  for v in 1...3 { try trait("scrolls \(v)", { find(p, ["One"]) }, .scrolls(v)) { $0.scrolls == v }; try trait("scrolls \(v) in an instance", { find(p, ["One", "Outer", "Inner"]) }, .scrolls(v)) { $0.scrolls == v } }
  for v in 1...2 { try trait("stays \(v)", { find(p, ["One", "Plain"]) }, .stays(v)) { $0.stays == v }; try trait("stays \(v) in an instance", { find(p, ["One", "Outer", "Inner"]) }, .stays(v)) { $0.stays == v } }
  for v in 1...7 { try trait("overlay at \(v)", { find(p, ["Tip"]) }, .place(v)) { $0.place == v } }; try trait("closes outside", { find(p, ["Tip"]) }, .closesOutside(true)) { $0.closesOutside }; try trait("background", { find(p, ["Tip"]) }, .veil([0, 0, 0, 0.5])) { ($0.veil?.last).map { abs($0 - 0.5) < 0.01 } ?? false }; try trait("starting point", { find(p, ["Two"]) }, .start("Second")) { $0.start == "Second" }

  // Texts that are called what they say are the same text by their style and their place.
  do { let a = try shell("T 1", (0, 800, 300, 300)), b = try shell("T 2", (350, 800, 300, 300))
    func words(_ t: String, _ at: (Int, Int), _ size: CGFloat, in q: Node, called: String? = nil) throws { let n = try k.words(t, called ?? t, in: q, at: CGPoint(x: at.0, y: at.1), size: size); if called == nil { _ = try s.namedAfterItself(n, true) } }
    try words("One", (10, 10), 14, in: a); try words("Two", (10, 60), 14, in: a); try words("Large", (10, 120), 30, in: a); try words("x", (10, 200), 14, in: a, called: "Title")
    try words("Three", (20, 20), 14, in: b); try words("One", (20, 70), 14, in: b); try words("Small", (10, 120), 11, in: b); try words("y", (10, 240), 14, in: b, called: "Title")
    let x = try Stage(s, screen: a.index, ground: s.pages[0]), y = try Stage(s, screen: b.index, ground: s.pages[0]), m = Mover(k.g.painter, x.asIs, scale: 1, view: CGRect(x: 0, y: 0, width: 300, height: 300), pictures: 200, within: 5).turn(to: y)
    let l = m?.pieces.first?.kids ?? [], both = l.filter { $0.from != nil && $0.to != nil }.map { q in Int((q.to!.middle.y - q.from!.middle.y).rounded()) }.sorted()
    k.check("texts by style and place", both == [10, 10, 40], "\(both) \(l.map { "\($0.key) \($0.from != nil) \($0.to != nil)" })") }
  k.g.stop(); print("linkedittest: \(k.ok) ok, \(k.bad) bad"); return k.bad == 0 }
