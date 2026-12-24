import Foundation
import CoreGraphics
import FigCodec

// figtool file keepertest [page]   folds a page while something in the window still needs layers of it: the colour window, the colours of a selection, the names on the canvas,
// a thread that looks for what is alike, a slot in a copy. Afterwards each goes on as if nothing had happened. What only keeps numbers (counts, compared sets) must come out the same.
// What to keep is told to `Folding` the way Tern/Resting.swift tells it.

func keeperTest(_ u: URL, page: Int?) throws {
  setvbuf(stdout, nil, _IOLBF, 0); let t = Arranging.Tally(), e = try Engine(u), s = e.scene, w = try Window(e, page ?? heaviest(s)[0]), p = w.page; s.held = { _ in false }; s.near = { .null }
  let b = e.sync { Painter.bounds(p) }, away = CGRect(x: b.minX - 1e6, y: b.minY - 1e6, width: 10, height: 10)
  func top(_ n: Node) -> Node { var k = n; while let q = k.parent { k = q }; return k }
  /// Still in the page, and what the page shows at that place is this very layer.
  func lives(_ n: Node) -> Bool { e.sync { guard top(n) === p else { return false }; var k = n; while let q = k.parent { if !q.children.contains(where: { $0 === k }) { return false }; k = q }; return true } }
  func all(_ l: [Node]) -> [Node] { l.flatMap { n in [n] + (n.loaded ? all(n.children) : []) } }
  /// Contents are read only when somebody looks, so there is something to fold only after this.
  func build(_ l: [Node]? = nil, _ d: Int = 0) { for k in l ?? e.sync({ p.children }) { let c = e.sync { k.children }; if d < 3 { build(c, d + 1) } } }
  @discardableResult func fold(whole: [Node] = [], keep: [Node] = []) -> Int { build(); let f = e.sync { Folding(s, e.painter, p, view: away, room: 0, whole: whole, keep: keep) }; while true { if e.isRead { usleep(5000); continue }; if !e.sync({ f.step(until: Date().addingTimeInterval(0.004)) }) { return f.folded } } }
  func look(_ r: CGRect) -> Data { e.sync { Painter(s, e.archive).render(p, r, scale: min(2, 700 / max(r.width, 1)))?.dataProvider?.data as Data? ?? Data() } }
  func settle() { e.sync { while s.catchUp(for: 0.05) {}; s.renewed = [] } }
  /// Makes a change after folding, looks whether it shows, takes it back and looks again.
  func change(_ what: String, _ n: Node, _ f: () throws -> Step) {
    let r = e.sync { n.pageFrame.insetBy(dx: -4, dy: -4) }, was = look(r)
    do { let st = try e.sync(f); settle(); t.check("\(what): the change shows", look(r) != was); _ = e.sync { s.revert(st, e.archive) }; settle(); t.check("\(what): undone", look(r) == was) } catch { t.check("\(what): \(error)", false) } }

  // Layers to work with: a plain one deep in a frame, one in a copy, one in a slot, each with one colour that can be seen.
  func seen(_ n: Node) -> Bool { guard let z = n.p.size, n.p.visible != false, (n.p.opacity ?? 1) > 0.5, n.p.fills?.count == 1, let f = n.p.fills?.first, f.type == 0, f.visible, f.opacity > 0.5, n.p.type != "TEXT", n.p.mask != true else { return false }; return z.width > 6 && z.height > 6 && z.width < 3000 }
  func find(_ ok: (Node, Int, Bool) -> Bool) -> Node? { e.sync { var left = 60_000
    func go(_ n: Node, _ d: Int, _ slot: Bool) -> Node? { left -= 1; guard left > 0, n.p.visible != false, (n.p.opacity ?? 1) > 0.5 else { return nil }; let slot = slot || n.isSlot
      if ok(n, d, slot), seen(n), shows(n) { return n }; for k in n.children { if let r = go(k, d + 1, slot) { return r } }; return nil }
    for k in p.children { if let r = go(k, 1, false) { return r } }; return nil } }
  /// Another colour there is one somebody could see.
  func shows(_ n: Node) -> Bool { guard let st = try? s.change([(n, [.fill([0.9, 0.1, 0.6])])]) else { return false }; let r = n.pageFrame.insetBy(dx: -4, dy: -4), d = Painter(s, e.archive).render(p, r, scale: min(2, 700 / max(r.width, 1)))?.dataProvider?.data as Data?
    _ = s.revert(st, e.archive); while s.catchUp(for: 1) {}; s.renewed = []; return d != (Painter(s, e.archive).render(p, r, scale: min(2, 700 / max(r.width, 1)))?.dataProvider?.data as Data?) }
  // Looked for right before each is used: folding for one rightly takes the others away.
  func plain() -> Node? { defer { e.sync { s.loosenSteps() } }; return find { n, d, _ in d > 2 && !n.insideInstance && s.obstacle(n) == nil } }
  func inner() -> Node? { defer { e.sync { s.loosenSteps() } }; return find { n, d, slot in d > 2 && n.insideInstance && !slot } }
  func slotted() -> Node? { defer { e.sync { s.loosenSteps() } }; return find { n, _, slot in slot && n.insideInstance } }

  // The colour window stays open while the page is left alone. It keeps one layer, wherever that lies.
  for (what, n) in [("colour window", plain), ("colour window, in a copy", inner), ("colour window, in a slot", slotted)] { guard let n = n() else { print("\(what): no such layer on this page"); continue }
    let up = e.sync { n.parent!.parent ?? n.parent! }; let k = fold(whole: [n]); t.check("\(what): others were folded (\(k))", k > 0); t.check("\(what): its layer is there", lives(n)); t.check("\(what): the layers around it too", lives(up)); change(what, n) { try s.change([(n, [.fill([0.1, 0.9, 0.2])])]) } }

  // The colours of a selection know every layer that has one.
  if let n = plain() { let frame = e.sync { () -> Node in var k = n; while let q = k.parent, q !== p, q.p.type != "SECTION" { k = q }; return k }
    if let v = e.shared({ pause in s.colours(in: [frame], apart: true, pause) }) { let had = v.colours.flatMap(\.holders); fold(whole: [frame]); t.check("colours in the selection: all \(had.count) layers are there", !had.isEmpty && had.allSatisfy(lives))
      if let c = v.colours.first(where: { $0.holders.contains { $0 === n } }) { var made = 0; change("colours in the selection", n) { let r = try s.recolour(c, to: [0.2, 0.3, 0.95]); made = r.count; return r.step }; t.check("colours in the selection: \(made) changed", made > 0) } }

    // Names on the canvas: frames, and what is right inside sections.
    let named = e.sync { p.children.flatMap { k in [k] + (k.p.type == "SECTION" ? k.children : []) } }; let k = fold(keep: named); t.check("names: all \(named.count) stay (\(k) folded)", k > 0 && named.allSatisfy(lives))

    // Something that reads the page beside the window gives its layers to the window later. Folding has to wait for it.
    for what in ["what is alike", "where a variable is used"] {
      nonisolated(unsafe) var got: [Node]?, over = false; let gone = DispatchSemaphore(value: 0); build(); usleep(1_100_000); t.check("\(what): nobody is reading", !e.isRead); var naps = 0
      let from = e.sync { lives(n) ? n : (all(p.children).first { $0.p.type == "FRAME" && !$0.insideInstance } ?? p.children[0]) }
      let th = Thread { let l = e.shared { pause -> [Node]? in let slow = { () -> Bool in if naps < 60 { naps += 1; e.access.unlock(); usleep(5000); e.access.lock() }; return pause() }
          if what == "what is alike" { return s.alike([from], .fill, on: p, most: 3000, slow) }; let q = VariableSearch(s) { _ = slow() }, tally = q.count(), ids = s.modes.groups(items: true).flatMap { $0.items.map(\.id) }; guard let id = ids.max(by: { tally[$0].layers < tally[$1].layers }) else { return [] }
          return s.layers(q.find([id]), on: p) { _ = slow() } }; got = l; over = true; gone.signal() }
      th.stackSize = 16 << 20; th.start(); usleep(20_000); t.check("\(what): it is known to be reading", e.isRead)
      let f = e.sync { Folding(s, e.painter, p, view: away, room: 0) }; var early = 0, more = true; while more { if e.isRead { if !over { early = max(early, f.folded) }; if got != nil, gone.wait(timeout: .now()) == .success { let l = got!; t.check("\(what): the window gets \(l.count) layers that are there", l.allSatisfy(lives)) }; usleep(2000); continue }; more = e.sync { f.step(until: Date().addingTimeInterval(0.004)) } }
      t.check("\(what): nothing was folded meanwhile", early == 0); t.check("\(what): folded afterwards", f.folded > 0) }

    // The other way round, to know that this test would notice: a layer nobody told about is replaced.
    build(); let told = e.sync { all(p.children) }.filter { $0 !== p }; fold(); let some = stride(from: 0, to: told.count, by: max(told.count / 400, 1)).map { told[$0] }, gone = some.filter { !lives($0) }.count; print("layers nobody told about: \(gone) of \(some.count) are others now"); t.check("layers nobody told about are others now", gone > 0) }

  // These keep numbers and names only, so folding between two readings changes nothing.
  func told() -> [String] { e.shared { _ in let m = s.modes, l = m.groups(items: true, empty: true); var out: [String] = l.map { g in "\(g.name) \(g.items.count) \(g.modes.map(\.name))" }
    if let g = l.first(where: { !m.rivals(of: $0.id).isEmpty }), let r = m.rivals(of: g.id).first { let c = m.compare(g.id, r.set); out += c.rows.map { x in x.name + x.cells.map { "\($0.left)|\($0.right)" }.joined() } }
    let y = VariableSearch(s).count(); out += l.map { let x = y.ofSet($0.id); return "\(x.layers) \(x.changes) \(x.onPages)" }; out += m.choices([.color], at: p.children.first).map { "\($0.about.id) \($0.about.name) \($0.about.note)" }; return out } }
  let use = ModeUse.read(e), one = told(); usleep(1_100_000); fold(); let again = ModeUse.read(e), two = told()
  t.check("compared sets, counts and the library are the same (\(one.count) lines)", one == two); t.check("the use of modes is the same", use.sets == again.sets && s.pages.allSatisfy { i in use.pages[i]?.turns == again.pages[i]?.turns && use.pages[i]?.homes == again.pages[i]?.homes })
  e.stop(); print("\(t.ok) right, \(t.bad) wrong"); if t.bad > 0 { exit(1) }
}
