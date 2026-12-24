import Foundation
import FigCodec

/// figtool file toolspeed font <page|full|all> <rounds> | words <page|all> <rounds> | set <rounds> | typing <component> <rounds> | scale <page> <rounds> | copies <rounds> | variable <page> <rounds>
/// How long replacing, scaling, resizing and typing in a set of variants take. Every line ends with a number for what would be written after the change
/// and after undo, so that two versions of the code can be compared. Never prints names or texts of the design.
private func timed<T>(_ f: () throws -> T) rethrows -> (T, Double) { let t = DispatchTime.now().uptimeNanoseconds, r = try f(); return (r, Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6) }
private func peak() -> Int { var i = rusage_info_v4(); _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) } }; return Int(i.ri_lifetime_max_phys_footprint) >> 20 }
private func tell(_ name: String, _ l: [Double], _ marks: Set<String>) {
  let s = l.sorted(); print(name.padding(toLength: 34, withPad: " ", startingAt: 0), String(format: "first %8.1f  middle %8.1f  worst %8.1f ms", l[0], s[s.count / 2], s.last!), marks.sorted().joined(separator: " ")) }

func toolSpeed(_ u: URL, _ a: [String]) throws {
  setvbuf(stdout, nil, _IOLBF, 0)
  if a[0] == "copies" { return try manyCopies(Int(a[1])!) }
  let e = try Engine(u), s = e.scene; defer { e.stop(); print("peak \(peak()) MB") }
  switch a[0] {
  case "font", "words":
    let search = e.sync { FileSearch(s) }; search.prepare(); let families = e.sync { SwapFinder(s, search) }.families(only: nil)
    let what: Swap = a[0] == "font" ? .font(families.first { $0.name != "Helvetica" }!.name, with: "Helvetica", linked: true) : .text("e", with: "a", matchCase: true, wholeWord: false)
    func find(_ page: Int?) -> [Place] { var l: [Place] = []; let f = e.sync { () -> SwapFinder in search.refresh(); return SwapFinder(s, search) }; f.find(what, only: page, in: e, live: { true }) { l += $0 }; return l }
    var page = Int(a[1]); if a[1] == "full" { var n: [Int: Int] = [:]; for p in find(nil) where !p.quiet { n[p.page, default: 0] += 1 }; page = n.max { ($0.value, $1.key) < ($1.value, $0.key) }!.key }
    let places = find(page); print(page.map { "page \($0)" } ?? "all pages", places.filter { !$0.quiet }.count, "places,", places.filter { !$0.quiet && $0.inCopy }.count, "in copies,", places.filter(\.quiet).count, "that follow")
    if let page { s.shown = try s.page(page) }
    var go: [Double] = [], back: [Double] = [], m = Set<String>(), z = Set<String>()
    for _ in 0..<Int(a[2])! { try autoreleasepool { let ((step, r), x) = try timed { try e.sync { try s.swap(places, what) } }; go.append(x); m.insert(s.fingerprint() + "/\(r.layers)/\(r.refused.count)/\(r.loose)"); if !r.refused.isEmpty { print("  stayed:", Dictionary(grouping: r.refused, by: { $0.reason ?? "" }).map { "\($0.value.count) \($0.key)" }.sorted().prefix(5).joined(separator: "; ")) }; let (_, y) = timed { e.sync { _ = s.revert(step, e.archive); s.catchUp(); s.renewed = [] } }; back.append(y); z.insert(s.fingerprint()) } }
    tell("replace", go, m); tell("  undo", back, z)
    // The same beside the window, which asks for the document all the time. Then stopped halfway.
    for halt in [false, true] { try autoreleasepool { let w = SwapWork(e, places, what), t0 = DispatchTime.now().uptimeNanoseconds; var waits: [Double] = [], refused = true; w.start {}
      while w.end == nil { let (_, x) = timed { e.sync {} }; waits.append(x); if (e.sync { s.working != nil && (try? s.change([])) != nil }) { refused = false }; if halt, w.progress > places.count / 3 { w.stop() }; usleep(2000) }
      let ms = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6; waits.sort(); let line = String(format: "%.0f ms, the window waited %.1f ms at most, 99 of 100 times under %.1f ms", ms, waits.last ?? 0, waits.isEmpty ? 0 : waits[waits.count * 99 / 100])
      switch w.end! { case .done(let step, let r): print("  stayed:", Dictionary(grouping: r.refused, by: { $0.reason ?? "" }).map { "\($0.value.count) \($0.key)" }.sorted().prefix(5)); print("beside:", line, s.fingerprint() + "/\(r.layers)/\(r.refused.count)/\(r.loose)", refused ? "" : "FAILED: something else could change the design"); e.sync { _ = s.revert(step, e.archive); s.catchUp(); s.renewed = [] }; print("  undo:", s.fingerprint())
      case .stopped: print("stopped:", line, s.fingerprint()); case .failed(let x): print("FAILED:", x) } } }
  case "set":
    var best: (links: Int, page: Int, set: Node, id: UInt64)?
    for i in s.largestSets(12) { guard let c = s.climb(i) else { continue }; let p = try s.page(c.page); var n: Node? = p; for k in c.chain.reversed() where k != p.index { n = n?.children.first { $0.index == k } }
      guard let n, let q = s.mainProperties(n).filter({ $0.kind == .text }).max(by: { $0.links < $1.links }), q.links > best?.links ?? 0 else { continue }
      func text(_ n: Node) -> Node? { if s.linkFields(n).contains(where: { $0.field == .text && $0.now == q.id }) { return n }; if n.p.type == "INSTANCE" { return nil }; for k in n.children { if let t = text(k) { return t } }; return nil }
      guard let t = text(n), let m = try? s.textModel(t), m.missingFonts.isEmpty else { continue }; best = (q.links, c.page, n, q.id) }
    guard let best else { print("no set shares a text"); return }
    let p = best.set.top0; s.shown = p; s.held = { _ in false }
    func all(_ n: Node) -> [Node] { [n] + (n.p.type == "INSTANCE" ? [] : n.children.flatMap(all)) }
    let texts = all(best.set).filter { n in s.linkFields(n).contains { $0.field == .text && $0.now == best.id } }, t = texts[0]; print("\(best.set.children.count) variants, \(texts.count) texts follow, page \(best.page)")
    s.near = { t.pageFrame.insetBy(dx: -700, dy: -450) }
    var go: [Double] = [], rest: [Double] = [], back: [Double] = [], m = Set<String>(), z = Set<String>()
    for k in 0..<Int(a[1])! { try autoreleasepool { let x = "Label \(k % 2)"; let (step, a1) = try timed { try e.sync { var q = try s.textModel(t); q.replace(0..<q.chars.count, with: x, style: q.ids.first ?? 0); return try s.changeText(t) { try $0.write(t, q) } } }
      go.append(a1); rest.append(timed { e.sync { while s.catchUp(for: 0.005) {} } }.1); m.insert(s.fingerprint()); back.append(timed { e.sync { _ = s.revert(step, e.archive) } }.1); e.sync { s.catchUp() }; z.insert(s.fingerprint()) } }
    tell("typing in a set", go, m); tell("  the rest", rest, []); tell("  undo", back, z)
  case "typing":
    let i = Int(a[1])!; guard let c = s.climb(i) else { return }; let p = try s.page(c.page); var n: Node? = p; for k in c.chain.reversed() where k != p.index { n = n?.children.first { $0.index == k } }; s.shown = p; s.held = { _ in false }
    func text(_ n: Node) -> Node? { if n.p.type == "INSTANCE" { return nil }; if n.p.type == "TEXT" { return n }; for k in n.children { if let t = text(k) { return t } }; return nil }
    guard let n, let t = text(n) else { print("no text there"); return }; s.near = { t.pageFrame.insetBy(dx: -700, dy: -450) }; var go: [Double] = [], rest: [Double] = [], back: [Double] = [], m = Set<String>(), z = Set<String>()
    for k in 0..<Int(a[2])! { try autoreleasepool { let (step, x) = try timed { try e.sync { var q = try s.textModel(t); q.replace(0..<q.chars.count, with: "Label number \(k % 2)", style: q.ids.first ?? 0); return try s.changeText(t) { try $0.write(t, q) } } }
      go.append(x); rest.append(timed { e.sync { while s.catchUp(for: 0.005) {} } }.1); m.insert(s.fingerprint()); back.append(timed { e.sync { _ = s.revert(step, e.archive) } }.1); e.sync { s.catchUp() }; z.insert(s.fingerprint()) } }
    tell("typing in a component", go, m); tell("  the rest", rest, []); tell("  undo", back, z)
  case "scale":
    let p = try s.page(Int(a[1])!), rounds = Int(a[2])!; s.shown = p; var l: [Node] = [], seen: [String: Int] = [:]
    func go(_ n: Node, _ deep: Int) { for k in n.children where k.p.visible != false && deep < 7 { let t = k.p.type ?? "", z = k.p.size ?? .zero
      if z.width > 8, z.height > 8, z.width < 900, z.height < 900, seen[t, default: 0] < 20, s.unscalable(k) == nil, !s.holdsMain(k.index) { seen[t, default: 0] += 1; l.append(k) } else if !k.insideInstance, k.p.type != "INSTANCE" { go(k, deep + 1) } } }
    go(p, 0)
    /// The slowest of these is measured several times, and the outcome of all of them goes into the number.
    func run(_ name: String, _ l: [Node], _ f: (Node) throws -> Step?) throws {
      var worst: (ms: Double, n: Node)?, mark = "", all: [Double] = []
      for n in l { try autoreleasepool { let (x, ms) = timed { try? f(n) }; guard let x else { return }; all.append(ms); mark = String((mark + (a[0] == "scale" ? s.gist() : s.fingerprint())).hashed); _ = s.revert(x, e.archive); if ms > worst?.ms ?? 0 { worst = (ms, n) } } }
      guard let worst else { print(name, "none"); return }; var t: [Double] = []
      for _ in 0..<rounds { try autoreleasepool { let (x, ms) = try timed { try f(worst.n) }; t.append(ms); if let x { _ = s.revert(x, e.archive) } } }
      all.sort(); print(String(format: "%@: %d layers, middle %.1f, worst %.1f ms", name, all.count, all[all.count / 2], all.last!)); tell("  the slowest, \(s.family(size: worst.n.index)) records", t, [mark, s.fingerprint()]) }
    try run("scale a screen", Array(p.children.prefix(40).filter { s.unscalable($0) == nil })) { try s.scale([$0], by: 1.5, about: .zero).0 }
    try run("scale a layer", l) { try s.scale([$0], by: 1.5, about: $0.pageFrame.origin).0 }
    try run("resize", l.filter { ["INSTANCE", "FRAME"].contains($0.p.type ?? "") && !$0.isGroup && $0.p.stack != 3 && !s.seated($0) }) { n in let z = n.p.size!; return try s.change([(n, [.resize(CGSize(width: z.width * 1.25, height: z.height * 1.25))])]) }
  case "variable":
    let p = try s.page(Int(a[1])!); s.shown = p; let l = s.modes.groups(items: true).flatMap { g in g.items.compactMap { i in i.values.first.flatMap { $0 }.map { (i, g.modes[0].id, $0) } } }
    for (name, kind) in [("a colour", Modes.Kind.color), ("a number", .number)] {
      guard let (i, mode, was) = l.first(where: { if $0.0.kind != kind { return false }; switch $0.2 { case .color, .number: return true; default: return false } }) else { print("no variable for", name); continue }
      var go: [Double] = [], back: [Double] = [], m = Set<String>(), z = Set<String>()
      for _ in 0..<Int(a[2])! { let to: Modes.Value = if case .number(let d) = was { .number(d + 3) } else { .color([0.2, 0.4, 0.6, 1]) }
        let (x, t) = try timed { try e.sync { try s.modes.assign(to, to: i.id, mode: mode) } }; go.append(t); m.insert(s.fingerprint() + "/\(s.modes.numbers)"); back.append(timed { e.sync { _ = s.revert(x, e.archive) } }.1); z.insert(s.fingerprint() + "/\(s.modes.numbers)") }
      tell(name, go, m); tell("  undo", back, z) }
  default: print("unknown") }
}
private extension String { var hashed: UInt64 { utf8.reduce(14695981039346656037) { ($0 ^ UInt64($1)) &* 1099511628211 } } }
private extension Node { var top0: Node { var n = self; while let p = n.parent { n = p }; return n } }

/// A component with 19,000 copies gets another size, with a window looking at some of them.
private func manyCopies(_ rounds: Int) throws {
  let u = FileManager.default.temporaryDirectory.appendingPathComponent("copies-\(getpid()).fig"); defer { try? FileManager.default.removeItem(at: u) }; try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); s.shown = p; s.held = { _ in false }; defer { g.stop() }
  let f = try s.create("FRAME", name: "Many", in: p, frame: CGRect(x: 0, y: 0, width: 80, height: 40)); for k in 0..<4 { _ = try s.create("ROUNDED_RECTANGLE", name: "Part \(k)", in: f, frame: CGRect(x: 4 + 18 * k, y: 4, width: 14, height: 30)) }
  _ = try s.makeComponent([f]); let holder = try s.create("FRAME", name: "Rows", in: p, frame: CGRect(x: 0, y: 100, width: 19000, height: 9000)); _ = try s.placeCopy(of: f.index, in: holder, at: CGPoint(x: 40, y: 120)); var all = holder.children
  while all.count < 19_000 { let (_, n) = try s.duplicate(Array(all.prefix(19_000 - all.count)), by: CGPoint(x: Double(all.count % 7) * 90 + 90, y: Double(all.count / 500) * 10)); all += n }
  for n in all { _ = n.children }; s.near = { CGRect(x: 0, y: 0, width: 1500, height: 1000) }
  var go: [Double] = [], rest: [Double] = [], back: [Double] = [], back2: [Double] = [], m = Set<String>(), z = Set<String>()
  func finish() { while s.catchUp(for: 0.005) {} }
  for _ in 0..<rounds { let (x, a) = try timed { try s.change([(f, [.resize(CGSize(width: 100, height: 40))])]) }; go.append(a); rest.append(timed(finish).1); m.insert(s.fingerprint() + "/\(all.filter { $0.p.size?.width == 100 }.count)")
    back.append(timed { _ = s.revert(x, g.archive) }.1); back2.append(timed(finish).1); z.insert(s.fingerprint() + "/\(all.filter { $0.p.size?.width == 80 }.count)"); for n in all { _ = n.children } }
  tell("a size with 19,000 copies", go, m); tell("  the rest", rest, []); tell("  undo", back, z); tell("  the rest", back2, []); print("peak \(peak()) MB")
}
