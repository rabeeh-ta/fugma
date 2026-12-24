import Foundation
import CoreGraphics
import FigCodec

// figtool file handsteps [page]   a short session by hand without a window, step by step: opening, zooming in, the picker's lists, a variable, the counts of the variables window, exchanging
// one set for another, searching, a new value for a variable, undo, the colours of the page, contrast and a second file. After each step it says what is held, and by what.
// Squares are kept as the canvas keeps them. HAND_HOLD=<step> waits there so that `heap` and `footprint` can look, HAND_KEPT is the folder for unpacked files, as in the app, HAND_OTHER the file for the second tab, HAND_ROOM how many layers stay.

private final class Shelf: @unchecked Sendable { private let lock = NSLock(); private(set) var all: [String: (CGImage, Int)] = [:]; private var turn = 0; let most = 120
  /// Draws what is in view and keeps it with what was drawn before, up to as many as the canvas keeps.
  func show(_ e: Engine, _ p: Node, _ v: CGRect, _ z: CGFloat) { let (l, s) = Window.squares(v, z), g = DispatchGroup(); turn += 1
    for r in l { g.enter(); let k = "\(s) \(r.minX) \(r.minY)"; e.tile(p, r, scale: s, live: { true }) { t in switch t { case .draft: return; case .final(let i): self.lock.lock(); self.all[k] = (i, self.turn); self.lock.unlock(); case .cancelled: break }; g.leave() } }
    g.wait(); for k in all.sorted(by: { $0.value.1 < $1.value.1 }).prefix(max(all.count - most, 0)).map(\.key) { all[k] = nil } }
  func ease() { all = all.filter { $0.value.1 == turn } }
  func clear() { all = [:] }
  var size: Int { all.values.reduce(0) { $0 + $1.0.bytesPerRow * $1.0.height } >> 20 } }

func handSteps(_ u: URL, page: Int) throws {
  setvbuf(stdout, nil, _IOLBF, 0); let env = ProcessInfo.processInfo.environment; if let k = env["HAND_KEPT"] { Kept.folder = URL(fileURLWithPath: k) }
  let hold = env["HAND_HOLD"], shelf = Shelf(); var n = 0, undo: [Step] = [], redo: [Step] = [], e: Engine! = try Engine(u), s: Scene! = e.scene, p: Node! = nil
  func built(_ n: Node) -> Int { var c = 0, todo = [n]; while let k = todo.popLast() { c += 1; if k.hasChildren, k.loaded { todo += k.children } }; return c }
  print("step  footprint  highest  held  layers  squares MB")
  func say(_ what: String, _ t: Date) { let ms = Date().timeIntervalSince(t) * 1000; usleep(700_000); n += 1
    print(String(format: "%4d  %9d  %7d  %4.0f  %6d  %4d       ", n, footprint() >> 20, topFootprint(), inUse(), p == nil ? 0 : e.sync { built(p) }, shelf.size) + what + String(format: "  (%.0f ms)", ms)); if hold == "\(n)" { print("holding", getpid()); sleep(40) } }
  func pump(_ f: @escaping () -> Bool) { while !f() { RunLoop.main.run(until: Date().addingTimeInterval(0.005)) } }
  func work(_ f: @escaping () -> Void) { nonisolated(unsafe) var over = false; let t = Thread { autoreleasepool { f() }; DispatchQueue.main.async { over = true } }; t.stackSize = 16 << 20; t.start(); pump { over } }
  // What the window does after a step that touched variables, or many layers at once.
  func again(_ st: Step, _ v: CGRect, _ z: CGFloat) { switch e.sync({ s.modes.reach(st, on: p) }) { case .nothing: break
      case .some(let l): relook(l, v); case .all: relook(nil, v) }; shelf.clear(); shelf.show(e, p, v, z) }
  func relook(_ l: [Node]?, _ v: CGRect) { nonisolated(unsafe) var over = false; let r = Relook(e, p, nodes: l, view: v); r.done = { over = true }; r.start(); pump { over } }
  func back(_ v: CGRect, _ z: CGFloat) { let q = undo.removeLast(), r = e.sync { s.revert(q, e.archive) }; redo.append(r); again(r, v, z); e.sync { while s.catchUp(for: 0.05) {}; s.renewed = [] } }

  var t = Date(); let w = try Window(e, page); p = w.page; s.held = { _ in false }; let (v0, z0) = w.fit(e); s.near = { v0 }; shelf.show(e, p, v0, z0); Kept.settle(); say("open, whole page in view", t)
  t = Date(); let tops = p.children.filter { ($0.p.size?.width ?? 0) > 60 }, home = tops.max { ($0.p.size?.width ?? 0) * ($0.p.size?.height ?? 0) < ($1.p.size?.width ?? 0) * ($1.p.size?.height ?? 0) } ?? p!
  var v = v0, z = z0; let one = tops.first { ($0.p.size?.width ?? 0) > 300 && ($0.p.size?.height ?? 0) > 300 } ?? home, mid = CGPoint(x: one.pageFrame.midX, y: one.pageFrame.midY)
  while z < 1 { z = min(z * 1.6, 1); v = Window.view(mid, z); shelf.show(e, p, v, z) }; say("zoom to one screen", t)
  t = Date(); var kinds: [(GUID, Bool)] = []; work { e.shared { pause in s.readyStyles(); for g in s.modes.groups(items: true, { _ = pause() }) { for i in g.items where i.kind == .color { _ = s.modes.plain(i.id); kinds.append((i.id, g.library)) } }; _ = [StyleKind.fill, .text, .effect].map { s.sharedStyles($0) } } }; say("picker, all variables and styles", t)
  t = Date(); func deep(_ n: Node, _ d: Int) -> Node? { if n !== p, !n.insideInstance, n.p.type != "INSTANCE", s.obstacle(n) == nil, n.p.fills?.count == 1, n.p.fills?[0].type == 0, n.p.fillStyle == nil { return n }; guard d < 6 else { return nil }; for k in n.children { if let r = deep(k, d + 1) { return r } }; return nil }
  if let l = e.sync({ deep(one, 0) ?? deep(p, 0) }), let g = kinds.first?.0, let st = try? e.sync({ try s.change([(l, [.paint(.fills, .follow(0, g))])]) }) { undo.append(st); again(st, v, z); back(v, z) }; say("pick a variable, undo", t)
  t = Date(); var tally: UseTally?, groups: [Modes.Group] = []; work { let q = e.shared { pause in VariableSearch(s) { _ = pause() } }; tally = q.count(); groups = e.shared { pause in s.modes.groups(items: true) { _ = pause() } } }; say("variables window with counts", t)
  t = Date(); var swap: VariableSwap?; work { let sets = groups.sorted { tally!.ofSet($0.id).layers + tally!.ofSet($0.id).changes > tally!.ofSet($1.id).layers + tally!.ofSet($1.id).changes }
    for g in sets { guard let m = e.shared({ _ in s.modes.partners(of: g.id) }).first?.match, let w = try? e.shared({ pause in try VariableSwap(s, m) { _ = pause() } }) else { continue }; let c = e.shared { pause in VariableSearch(s) { _ = pause() } }.count(); do { try w.run(); try e.shared { pause in try w.finish { _ = pause() } }; w.tell(before: c); swap = w; break } catch { continue } } }
  if let w = swap { swap = nil; let st = try e.sync { try s.apply(w) }; undo.append(st); again(st, v, z); say("exchange a set, \(w.records) records", t) } else { say("no set to exchange", t) }
  t = Date(); work { tally = e.shared { pause in VariableSearch(s) { _ = pause() } }.count() }; say("counted again", t)
  t = Date(); var search: FileSearch? = e.sync { FileSearch(s) }; search!.prepare(); for q in ["b", "bu", "button", "text", "frame"] { _ = search!.find(q, first: page, live: { true }) }; say("search", t)
  t = Date(); let used = groups.filter { !$0.library }.flatMap { g in g.items.filter { $0.kind == .color }.map { (g, $0.id) } }.max { tally![$0.1].layers < tally![$1.1].layers }
  if let (g, i) = used, let m = g.modes.first?.id, let st = try? e.sync({ try s.modes.assign(.color([1, 0, 0, 1]), to: i, mode: m) }) { undo.append(st); again(st, v, z); say("new value for a variable, page drawn again", t) } else { say("no variable of its own to change", t) }
  t = Date(); while !undo.isEmpty { back(v, z) }; say("everything undone", t)
  t = Date(); work { _ = e.shared { pause in s.colours(in: self0(p), apart: true, pause) }; _ = e.shared { pause in Painter(s, e.archive).backdrop(one, pause) } }; say("colours on this page, contrast", t)
  t = Date(); try autoreleasepool { let other = try Engine(env["HAND_OTHER"].map { URL(fileURLWithPath: $0) } ?? u), q = try Window(other, 0), side = Shelf(), (v2, z2) = q.fit(other); side.show(other, q.page, v2, z2); side.clear(); other.stop() }; say("a second tab, closed again", t)
  func scroll() -> Double { let t = Date(); for k in 0..<6 { shelf.show(e, p, v.offsetBy(dx: 0, dy: CGFloat(k) * 300), z) }; return Date().timeIntervalSince(t) * 1000 }
  let before = scroll(); t = Date(); sleep(1); say("idle", t)
  // The page left alone: what is folded must look the same afterwards, everywhere.
  func look() -> [Data] {
    let b = e.sync { Painter.bounds(p) }; return [v, v.offsetBy(dx: v.width * 4, dy: 0), CGRect(x: b.midX, y: b.midY, width: 1200, height: 900), CGRect(x: b.minX, y: b.maxY - 900, width: 1200, height: 900), b].map { r in e.sync { Painter(s, e.archive).render(p, r, scale: min(1, 1200 / r.width))?.dataProvider?.data as Data? ?? Data() } } }
  let seen = env["HAND_LOOK"] == nil ? [] : look()
  func rest(_ v: CGRect?) -> (Double, Int) { let f = e.sync { Folding(s, e.painter, p, view: v, room: env["HAND_ROOM"].flatMap { Int($0) } ?? Folding.near) }; var most = 0.0, more = true; while more { let t = Date(); more = e.sync { f.step(until: Date().addingTimeInterval(0.004)) }; most = max(most, Date().timeIntervalSince(t) * 1000) }; return (most, f.folded) }
  let (most, folded) = rest(v); usleep(600_000); malloc_zone_pressure_relief(nil, 0); say("left alone: \(folded) layers folded, longest turn \(String(format: "%.1f", most)) ms", t); let after = scroll()
  if !seen.isEmpty { print("the same picture afterwards:", Swift.zip(seen, look()).map { $0 == $1 }, "sizes", seen.map(\.count))
    // Changes from before folding are taken back after it, and new ones reach what was folded.
    func same(_ w: String) { print("  \(w):", Swift.zip(seen, look()).allSatisfy { $0 == $1 } ? "right" : "WRONG") }
    var hits: [Node] = []; e.sync { func go(_ n: Node, _ d: Int) { for k in n.children { if k.p.type == "TEXT" || k.p.type == "RECTANGLE" || k.p.type == "FRAME", s.obstacle(k) == nil { hits.append(k) }; if d < 5, !k.insideInstance { go(k, d + 1) } } }; go(p, 0) }; let some = stride(from: 0, to: hits.count, by: max(hits.count / 12, 1)).map { hits[$0] }
    var steps = try some.map { n in try e.sync { try s.change([(n, [.opacity(0.3)])]) } }
    let mains = s.pages.indices.lazy.compactMap { _ in some.first { $0.ancestor("SYMBOL") != nil } }.first; if let m = mains { steps.append(try e.sync { try s.change([(m, [.fill([1, 0, 0])])]) }) }; e.sync { while s.catchUp(for: 0.05) {}; s.renewed = [] }
    let changed = look(); _ = rest(v); print("  \(steps.count) changes, then folded: \(Swift.zip(changed, look()).allSatisfy { $0 == $1 } ? "right" : "WRONG"), different from before: \(changed != seen)"); _ = rest(v)
    for q in steps.reversed() { _ = e.sync { s.revert(q, e.archive) } }; e.sync { while s.catchUp(for: 0.05) {}; s.renewed = [] }; same("undone after folding"); _ = rest(v)
    let hit = try e.sync { () -> Step? in guard let t = (try? s.page(page))?.children.first(where: { s.obstacle($0) == nil })?.index, let n = p.children.first(where: { $0.index == t }), let k = n.children.first(where: { s.obstacle($0) == nil }) else { return nil }; return try s.change([(k, [.opacity(0.5)])]) }
    if let hit { let a = look(); let q = try Engine(u); q.scene.held = { _ in false }; print("  a change after folding shows:", a != seen); _ = e.sync { s.revert(hit, e.archive) }; q.stop() }; same("and is undone"); _ = rest(v) }
  t = Date(); let w0 = e.sync { Painter.bounds(p) }, there0 = Window.view(CGPoint(x: w0.midX, y: w0.midY), z); shelf.clear(); shelf.show(e, p, there0, z); print(String(format: "a far place on the page: %.0f ms", Date().timeIntervalSince(t) * 1000)); _ = rest(v)
  if env["HAND_ROOM"] != nil { exit(0) }
  t = Date(); _ = rest(nil); usleep(600_000); malloc_zone_pressure_relief(nil, 0); say("in another tab for a while", t); shelf.clear(); t = Date(); shelf.show(e, p, v, z); print(String(format: "back to the tab: %.0f ms", Date().timeIntervalSince(t) * 1000))
  t = Date(); shelf.ease(); e.ease(); malloc_zone_pressure_relief(nil, 0); say("short of memory", t); print(String(format: "scrolling: %.0f ms before, %.0f ms after tidying, %.0f ms after being short", before, after, scroll()))
  t = Date(); let to = try Window(e, (page + 1) % s.pages.count); let (v3, z3) = to.fit(e); _ = to.show(e, v3, z3); let there = Date().timeIntervalSince(t) * 1000; print(String(format: "another page: %.0f ms", there))
  undo = []; redo = []; search = nil; tally = nil; shelf.clear(); e.stop(); s = nil; e = nil; p = nil }
private func self0(_ p: Node) -> [Node] { p.children }
