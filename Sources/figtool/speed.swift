import Foundation
import CryptoKit
import FigCodec

/// figtool file speed open|pages|look|search|export|edit|undo|work [rounds] : how long the work without a picture takes. The first round is told apart from the rest,
/// and every part prints a checksum of what came out, so two versions of the code can be compared.
private func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
private func timed<T>(_ f: () throws -> T) rethrows -> (T, Double) { let t = now(), r = try f(); return (r, Double(now() - t) / 1e6) }
private func say(_ name: String, _ l: [Double]) {
  let rest = (l.count > 1 ? Array(l.dropFirst()) : l).sorted(); print(name.padding(toLength: 34, withPad: " ", startingAt: 0), String(format: "first %7.2f  middle %7.2f  worst %7.2f ms", l[0], rest[rest.count / 2], rest.last!)) }
private func peak() -> Int { var i = rusage_info_v4(); _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) } }; return Int(i.ri_lifetime_max_phys_footprint) >> 20 }
private struct Sum { var h: UInt64 = 14695981039346656037
  mutating func add(_ s: String) { var s = s; s.withUTF8 { for b in $0 { h = (h ^ UInt64(b)) &* 1099511628211 } }; h = (h ^ 0xff) &* 1099511628211 }
  var text: String { String(h, radix: 16) } }

/// Everything a layer says, in an order that does not change.
private func words(_ n: Node) -> String {
  let p = n.p; var o = "\(n.index) \(n.insideInstance) \(n.hasChildren) \(n.clips) "
  func a<T>(_ v: T?) { if let v { o += "\(v)|" } else { o += "-|" } }
  func list<V>(_ d: [GUID: V]?) { a(d?.sorted { $0.key < $1.key }) }
  a(p.guid); a(p.type); a(p.name); a(p.visible); a(p.opacity); a(p.blend); a(p.size); a(p.transform); a(p.fills); a(p.strokes); a(p.fillGeo); a(p.strokeGeo); a(p.effects); a(p.noClip); a(p.resizeToFit); a(p.mask); a(p.symbol); a(p.swapped)
  a(p.path); a(p.overrideKey); a(p.text); a(p.charStyles); a(p.styleTable?.sorted { $0.key < $1.key }); a(p.glyphs); a(p.fillStyle); a(p.strokeStyle); a(p.styleID); a(p.radii); a(p.strokeWeight); a(p.ownCorners); a(p.font); a(p.fontSize); a(p.stack); a(p.gap)
  a(p.absolute); a(p.flow); a(p.strokeAlign); a(p.strokeCap); a(p.strokeJoin); a(p.sided); a(p.maskType); a(p.maskOutline); a(p.smoothing); a(p.sides); a(p.dash); a(p.decorations); a(p.background); a(p.arc); a(p.copies); a(p.factor); a(p.geoScale); a(p.refs)
  // Styles inside have a dictionary of their own.
  for (k, v) in (p.assigns ?? [:]).sorted(by: { $0.key < $1.key }) { o += "\(k):"; for c in Mirror(reflecting: v).children { if let t = c.value as? [Int: [Paint]] { a(t.sorted { $0.key < $1.key }) } else { o += "\(c.value)|" } } }
  list(p.defs); return o
}
private func everything(_ n: Node) -> Int { 1 + n.children.reduce(0) { $0 + everything($1) } }
/// What is needed before a layer can be painted: everything that shows.
private func showing(_ n: Node) -> Int { n.p.visible == false ? 1 : 1 + n.children.reduce(0) { $0 + showing($1) } }
private func check(_ n: Node, _ s: inout Sum, _ left: inout Int) { guard left > 0 else { return }; left -= 1; s.add(words(n)); autoreleasepool { for k in n.children { check(k, &s, &left) } } }

func speed(_ u: URL, _ what: String, _ rounds: Int) throws {
  func open() throws -> (Archive, FigDocument, Scene) { let z = try Archive(u), d = try FigDocument(canvas: z.view("canvas.fig")!); return (z, d, try Scene(d)) }
  if what == "open" {
    var a: [Double] = [], b: [Double] = [], c: [Double] = []
    for _ in 0..<rounds { try autoreleasepool {
      let (z, x) = try timed { try Archive(u) }, (d, y) = try timed { try FigDocument(canvas: z.view("canvas.fig")!) }, (s, w) = try timed { try Scene(d) }; a.append(x + y + w); b.append(y); c.append(w); _ = s.pages.count }; Kept.settle() }
    say("open", a); say("  document", b); say("  scene", c); print("peak \(peak()) MB"); return }
  let (z, d, s) = try open()
  switch what {
  case "pages":
    let only = ProcessInfo.processInfo.environment["SPEED_PAGE"].flatMap(Int.init); var total = [Double](repeating: 0, count: rounds)
    var rows: [(String, [Double], [Double], [Double], [Double], Int, Int)] = []
    for p in s.pages.indices where only == nil || only == p {
      var turn: [Double] = [], frames: [Double] = [], tops: [Double] = [], all: [Double] = [], count = 0, n = 0
      for k in 0..<rounds { try autoreleasepool {
        let ((page, ids), t0) = try timed { s.trim(); s.loosenSteps(); return try s.emptyPage(p) }; let (_, t1) = timed { ids.map { (try? s.frame($0)) ?? .null } }
        let (l, t2) = timed { ids.compactMap { try? s.layer($0) } }; page.children = l
        let (c, t3) = timed { l.reduce(0) { $0 + showing($1) } }; count = c; n = ids.count
        turn.append(t0); frames.append(t1); tops.append(t2); all.append(t3); total[k] += t0 + t1 + t2 + t3 } }
      rows.append(("page \(p)", turn, frames, tops, all, n, count)) }
    for r in rows.sorted(by: { $0.4[0] > $1.4[0] }).prefix(6) { print("\(r.0): \(r.5) at the top, \(r.6) shown"); say("  leave and turn", r.1); say("  sizes", r.2); say("  top layers", r.3); say("  everything that shows", r.4) }
    say("all pages together", total); print("peak \(peak()) MB")
  case "look":     // checksum of the layers of every page
    for p in s.pages.indices { try autoreleasepool { s.trim(); var h = Sum(), left = rounds * 1000; let page = try s.page(p); check(page, &h, &left); print("page", p, h.text, rounds * 1000 - left) } }
  case "search":
    var a: [Double] = [], b: [Double] = [], c: [Double] = [], h = Sum()
    for _ in 0..<rounds { let (f, x) = timed { FileSearch(s) }, (_, y) = timed { f.prepare() }; b.append(x + y)
      for q in ["a", "button", "the in", "zzzz"] { let (g, t) = timed { f.find(q, first: 0, live: { true }) }; a.append(t); if b.count == 1 { for x in g ?? [] { h.add("\(q) \(x.page) \(x.total)"); for t in x.hits { h.add("\(t.node) \(t.kind) \(f.title(t)) \(f.path(t.node)) \(f.page(t.node) ?? -1)") } } } }
      let (_, r) = timed { f.refresh() }; c.append(r) }
    say("prepare", b); say("find", a); say("refresh", c); print("checksum", h.text, "peak \(peak()) MB")
  case "export", "exportedit":
    let out = FileManager.default.temporaryDirectory.appendingPathComponent("speed-\(getpid()).fig"); defer { try? FileManager.default.removeItem(at: out) }
    var a: [Double] = []
    for k in 0..<rounds {
      if what == "exportedit" { let page = try s.page(0); if let n = page.children.first(where: { $0.p.type == "FRAME" }) ?? page.children.first { _ = try s.change([(n, [.opacity(0.5 + CGFloat(k) / 100)])]) } }
      let (_, t) = try timed { try s.export(from: z, to: out) }; a.append(t); let f = try Data(contentsOf: out, options: .mappedIfSafe), c = try Archive(out)
      let body = try FigDocument(canvas: c.view("canvas.fig")!).message
      if k == 0 || what == "exportedit" { print("file \(f.count) bytes, \(SHA256.hash(data: f).prefix(8).map { String(format: "%02x", $0) }.joined()), contents \(SHA256.hash(data: body).prefix(8).map { String(format: "%02x", $0) }.joined())") } }
    say("export", a); print("peak \(peak()) MB")
  case "edit": try editing(z, d, s, rounds)
  case "undo": try undoing(z, s, rounds)
  case "work":     // unexported work written away
    SavedWork.folder = FileManager.default.temporaryDirectory.appendingPathComponent("speed-work-\(getpid())"); defer { try? FileManager.default.removeItem(at: SavedWork.folder) }
    for many in [1, 5000] {
      let page = try s.page(0); var todo = [page], l: [Node] = []; while let n = todo.popLast(), l.count < many { if !n.insideInstance, n.p.type != "CANVAS", n.p.type != "INSTANCE" { l.append(n) }; if n.p.type != "INSTANCE" { todo += n.children } }
      _ = try s.change(l.map { ($0, [.rename("x")]) }); let w = SavedWork(u, z); var a: [Double] = [], b: [Double] = []
      for k in 0..<rounds { _ = try s.change([(l[k % l.count], [.opacity(0.3 + CGFloat(k) / 100)])]); let (c, t) = timed { d.changes }; b.append(t); a.append(try timed { try w.save(c, images: z.added) }.1) }
      say("\(l.count) layers changed: take", b); say("  write", a); w.discard() }
  default: print("open, pages, look, search, export, exportedit, edit, undo or work") }
}

private func editing(_ z: Archive, _ d: FigDocument, _ s: Scene, _ rounds: Int) throws {
  // Pages come and go.
  var a: [Double] = [], b: [Double] = [], c: [Double] = []
  for _ in 0..<rounds { let ((st, _), t) = try timed { try s.addPage("", at: 1) }; a.append(t); let (_, u) = timed { s.loosen(st); _ = s.reach(st); _ = s.pages.map(s.title) }; b.append(u); c.append(timed { _ = s.revert(st, z) }.1) }
  say("new page", a); say("  tell the window", b); say("  undo", c)
  // The component shown most often on one page, among the pages with most copies.
  let symbol = Set(s.heads.indices.filter { s.kind($0) == "SYMBOL" }); var best: (page: Int, main: Int, count: Int) = (0, 0, 0)
  let only = ProcessInfo.processInfo.environment["SPEED_PAGE"].flatMap(Int.init)
  for p in s.pages.indices where only == nil || only == p { try autoreleasepool {
    s.trim(); var uses: [Int: Int] = [:], todo = try s.page(p).children; while let n = todo.popLast() { if let m = s.component(of: n), symbol.contains(m) { uses[m, default: 0] += 1 }; todo += n.children }
    if let m = uses.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }), m.value > best.count { best = (p, m.key, m.value) } } }
  s.trim(); print("the busiest component is shown \(best.count) times on page \(best.page)")
  let page = try s.page(best.page); _ = everything(page); s.shown = page; s.held = { _ in false }
  let main = try s.layer(best.main); func leaf(_ n: Node) -> Node { n.children.first.map(leaf) ?? n }; let n = leaf(main); var h = Sum()
  for (name, node, edit) in [("the component", main, { (k: Int) in Edit.opacity(0.5 + CGFloat(k) / 200) }), ("a layer in it", n, { (k: Int) in Edit.opacity(0.5 + CGFloat(k) / 200) }), ("a colour in it", n, { (k: Int) in Edit.fill([CGFloat(k) / 100, 0.5, 0.25, 1]) })] where !node.insideInstance {
    var e: [Double] = [], v: [Double] = [], r: [Double] = [], w: [Double] = [], q: [Double] = []
    for k in 0..<rounds { s.renewed = []; let (st, t) = try timed { try s.change([(node, [edit(k)])]) }; e.append(t); let (back, x) = timed { s.revert(st, z) }; v.append(x); let (again, y) = timed { s.revert(back, z) }; r.append(y)
      w.append(timed { _ = everything(page) }.1); if k == 0 { var left = 60_000; check(page, &h, &left) }; q.append(timed { _ = s.revert(again, z) }.1); _ = everything(page) }
    say("change \(name)", e); say("  undo", v); say("  redo", r); say("  undo with every copy read", q); say("  build the copies again", w) }
  print("copies told: \(s.renewed.count), checksum", h.text, "peak \(peak()) MB, layers \(s.made)")
}

/// figtool file speed undo page : a component with many copies is changed, every copy that shows is read, and undo and redo have to bring back the page as it was,
/// the same as one built from nothing. Hidden layers are left out, which keeps large pages under the limit.
private func undoing(_ z: Archive, _ s: Scene, _ at: Int) throws {
  func shown(_ n: Node, _ h: inout Sum, _ c: inout Int) { c += 1; h.add(words(n)); if n.p.visible != false { autoreleasepool { for k in n.children { shown(k, &h, &c) } } } }
  func look(_ n: Node) -> String { var h = Sum(), c = 0; shown(n, &h, &c); return "\(h.text) \(c)" }
  func fresh() throws -> String { s.shown = nil; s.trim(); return try autoreleasepool { look(try s.page(at)) } }
  var bad = 0; func same(_ a: String, _ b: String, _ what: String) { print(a == b ? "pass" : "FAIL", what, a == b ? "" : "\(a) \(b)"); if a != b { bad += 1 } }
  let symbol = Set(s.heads.indices.filter { s.kind($0) == "SYMBOL" }), page = try s.page(at); s.shown = page; s.held = { _ in false }
  var uses: [Int: Int] = [:], inner: [Int: Node] = [:], todo = [page]
  while let n = todo.popLast() { if n.p.visible == false { continue }; if let m = s.component(of: n), symbol.contains(m) { uses[m, default: 0] += 1; if inner[m] == nil, !n.insideInstance, let k = n.children.first { inner[m] = k } }; todo += n.children }
  guard let best = uses.filter({ inner[$0.key] != nil }).max(by: { ($0.value, $1.key) < ($1.value, $0.key) }) else { print("no copies"); return }
  let main = try s.layer(best.key), before = look(page)
  let own = try s.change([(inner[best.key]!, [.opacity(0.35)])]), mine = look(page); same(mine == before ? "0" : "1", "1", "a layer inside one copy changes")
  let step = try s.change([(main, [.opacity(0.45), .fill([0.2, 0.5, 0.25, 1])])]), after = look(page); same(after == mine ? "0" : "1", "1", "the component changes, \(s.renewed.count) copies told")
  let back = s.revert(step, z); same(look(page), mine, "undo with every copy read")
  let again = s.revert(back, z); same(look(page), after, "redo with every copy read")
  _ = s.revert(again, z); same(look(page), mine, "undo once more"); _ = s.revert(own, z); same(look(page), before, "undo inside the copy as well")
  print("layers \(s.made)"); let left = look(page); same(try fresh(), left, "the same as a page built from nothing"); print(bad == 0 ? "all passed" : "\(bad) failed")
}
