import Foundation
import CoreGraphics
import FigCodec

// figtool file guard [out.txt] [before.txt]   times what people feel, writes a small table, and compares it with an earlier one.
// Page numbers are the only thing it says about the design.

private func ticks() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e6 }
private func timed<T>(_ f: () throws -> T) rethrows -> (T, Double) { let t = ticks(), r = try f(); return (r, ticks() - t) }

/// Asks for squares the way the window does and waits until all of them are finished.
final class Squares: @unchecked Sendable {
  private let l = NSCondition(); private var left = 0; private(set) var spent: [Double] = []
  func draw(_ e: Engine, _ page: Node, _ list: [CGRect], scale: CGFloat, rank: Int = 0, live: @escaping () -> Bool = { true }) {
    l.lock(); left += list.count; l.unlock()
    for r in list { let t = ticks(); e.tile(page, r, scale: scale, rank: rank, live: live) { [self] out in if case .draft = out { return }; l.lock(); left -= 1; spent.append(ticks() - t); l.broadcast(); l.unlock() } } }
  func wait() { l.lock(); while left > 0 { l.wait() }; l.unlock() }
}
struct Window { let page: Node, ids: [Int]
  static let size = CGSize(width: 1240, height: 860)
  /// Builds a page as the window does: an empty page first, then its layers in turns.
  init(_ e: Engine, _ n: Int) throws {
    let (p, l) = try e.sync { e.scene.loosenSteps(); e.scene.trim(); e.painter.trim(); return try e.scene.emptyPage(n) }; page = p; ids = l; e.scene.shown = p
    let g = DispatchGroup(), lock = NSLock(); var made: [Int: Node] = [:]
    for (k, i) in l.enumerated() { g.enter(); e.run(urgent: false, keep: true) { let n = try? e.scene.layer(i); lock.lock(); made[k] = n; lock.unlock(); g.leave() } }
    g.wait(); e.sync { p.children = made.sorted { $0.key < $1.key }.map(\.value) } }
  static func squares(_ v: CGRect, _ zoom: CGFloat) -> ([CGRect], CGFloat) {
    let s = CanvasLevel.size(CanvasLevel.level(zoom * 2)); guard v.width.isFinite, v.width / s < 40, v.height / s < 40 else { return ([], 1) }
    return ((Int(floor(v.minY / s))...Int(floor(v.maxY / s))).flatMap { y in (Int(floor(v.minX / s))...Int(floor(v.maxX / s))).map { CGRect(x: CGFloat($0) * s, y: CGFloat(y) * s, width: s, height: s) } }, CanvasLevel.tile / s) }
  /// The whole page in view.
  func fit(_ e: Engine) -> (CGRect, CGFloat) {
    let b = e.sync { Painter.bounds(page) }; guard !b.isNull, b.width > 0, b.width.isFinite, b.height.isFinite else { return (.zero, 1) }
    let z = min(max(min((Self.size.width - 80) / b.width, (Self.size.height - 80) / max(b.height, 1)), 0.003), 4); return (Self.view(CGPoint(x: b.midX, y: b.midY), z), z) }
  static func view(_ c: CGPoint, _ z: CGFloat) -> CGRect { CGRect(x: c.x - size.width / 2 / z, y: c.y - size.height / 2 / z, width: size.width / z, height: size.height / z) }
  func show(_ e: Engine, _ v: CGRect, _ z: CGFloat) -> Int { let (l, s) = Self.squares(v, z), q = Squares(); q.draw(e, page, l, scale: s); q.wait(); return l.count }
  /// The layer deepest under a point, as a click finds it.
  static func deepest(_ page: Node, _ p: CGPoint, _ kids: (Node) -> [Node]) -> Node? {
    for k in kids(page).reversed() where k.p.visible != false { guard let t = k.p.transform, abs(t.a * t.d - t.b * t.c) > 1e-9 else { continue }; let r = p.applying(t.inverted())
      if CGRect(origin: .zero, size: k.p.size ?? .zero).contains(r) { return deepest(k, r, kids) ?? k } }; return nil }
}
/// The pages with most records first.
func heaviest(_ s: Scene, empty: Bool = true) -> [Int] { s.pages.indices.map { ($0, s.everything(in: s.pages[$0]).count) }.filter { empty || $0.1 > 8 }.sorted { ($0.1, $1.0) > ($1.1, $0.0) }.map(\.0) }

func guardSpeed(_ u: URL, _ out: String?, _ before: String?) throws {
  setvbuf(stdout, nil, _IOLBF, 0)
  var rows: [(String, Double, Double, String)] = []
  func row(_ n: String, _ l: [Double], _ unit: String = "ms") { guard !l.isEmpty else { return }; let s = l.sorted(); rows.append((n, s[s.count / 2], unit == "ms" ? s.last! : s[0], unit)) }
  var a: [Double] = [], b: [Double] = []
  for _ in 0..<5 { try autoreleasepool { let t = ticks(), e = try Engine(u); a.append(ticks() - t); let w = try Window(e, heaviest(e.scene).last ?? 0), (v, z) = w.fit(e); _ = w.show(e, v, z); b.append(ticks() - t); e.stop() }; Kept.settle(); usleep(200_000) }
  row("open the file", a); row("open to first picture", b)
  let e = try Engine(u), s = e.scene, order = heaviest(s); defer { e.stop() }; var c: [Double] = [], d: [Double] = []
  for n in order.prefix(6) { let (w, t) = try timed { try Window(e, n) }; let (v, z) = w.fit(e); let (_, t2) = timed { w.show(e, v, z) }; c.append(t); d.append(t + t2) }
  row("page switch, layers", c); row("page switch, drawn", d)
  // Scrolling over the fullest page at half size, and at full size over what is in its middle.
  let w = try Window(e, order[0]), first = w.page.children.first { ($0.p.size?.width ?? 0) > 100 }?.pageFrame ?? .zero
  for (name, z) in [("scroll at 25%", 0.25 as CGFloat), ("scroll at 100%", 1)] {
    var speed: [Double] = [], one: [Double] = []
    for turn in 0..<4 { var n = 0; let q = Squares(), t = ticks()
      for k in 0..<8 { let (l, sc) = Window.squares(Window.view(CGPoint(x: first.midX + CGFloat(turn * 3000), y: first.midY + CGFloat(k) * Window.size.height / z), z), z); q.draw(e, w.page, l, scale: sc); q.wait(); n += l.count }
      speed.append(Double(n) * 1000 / (ticks() - t)); one += q.spent }
    row(name, speed, "squares/s"); row("  one square", one) }
  var under: [Double] = [], hits: [Node] = [], rng = Steady(7)
  for _ in 0..<400 { let p = CGPoint(x: first.minX + rng.part() * first.width * 3, y: first.minY + rng.part() * max(first.height, 800)); let (n, t) = timed { e.peek { Window.deepest(w.page, p, $0) } }; under.append(t); if let n { hits.append(n) } }
  row("select", under)
  let own = hits.filter { !$0.insideInstance }.prefix(12), inside = hits.filter(\.insideInstance).prefix(12)
  for (name, l) in [("a layer", Array(own)), ("a layer in a copy", Array(inside))] { var x: [Double] = [], y: [Double] = [], r: [Double] = []
    for (k, n) in l.enumerated() { guard let (st, t) = try? timed({ try e.sync { try s.change([(n, [.opacity(0.4 + CGFloat(k) / 50)])]) } }) else { continue }; x.append(t); let (again, t1) = timed { e.sync { s.revert(st, e.archive) } }; y.append(t1); let (z, t2) = timed { e.sync { s.revert(again, e.archive) } }; r.append(t2); e.sync { _ = s.revert(z, e.archive); s.catchUp() } }
    row("edit \(name)", x); row("  undo", y); row("  redo", r) }
  if let n = own.first ?? w.page.children.first { let to = FileManager.default.temporaryDirectory.appendingPathComponent("guard-\(getpid()).fig"); defer { try? FileManager.default.removeItem(at: to) }
    let st = try s.change([(n, [.opacity(0.77)])]); row("save the file", [try timed { try s.export(from: e.archive, to: to) }.1]); _ = s.revert(st, e.archive) }
  row("memory, fullest page", [Double(footprint()) / 1048576], "MB"); row("memory, highest", [Double(topFootprint())], "MB")
  var old: [String: Double] = [:]
  for l in ((before.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }) ?? "").split(separator: "\n") { let q = l.split(separator: "|"); if q.count >= 3, let v = Double(q[1].trimmingCharacters(in: .whitespaces)) { old[q[0].trimmingCharacters(in: .init(charactersIn: " "))] = v } }
  // A name is told apart by the line above it where it starts with spaces.
  var text = "", group = ""
  for (n, m, x, unit) in rows { if !n.hasPrefix(" ") { group = n }; let key = n.hasPrefix(" ") ? "\(group),\(n.dropFirst())" : n
    text += key.padding(toLength: 34, withPad: " ", startingAt: 0) + String(format: "| %9.2f | %9.2f | ", m, x) + unit
    if let o = old[key], o > 0 { let k = unit == "squares/s" ? o / max(m, 0.001) : m / o; text += String(format: " | was %.2f, %@", o, k > 1.25 && abs(m - o) > 0.2 ? String(format: "SLOWER %.2f times", k) : k < 0.8 ? String(format: "better %.2f times", 1 / k) : "same") }; text += "\n" }
  print("what".padding(toLength: 34, withPad: " ", startingAt: 0) + "|    middle |     worst | unit"); print(text, terminator: "")
  if let out { try text.write(toFile: out, atomically: true, encoding: .utf8) }
}
/// Random places that are the same every time.
struct Steady { private var s: UInt64; init(_ v: UInt64) { s = v &* 0x9E3779B97F4A7C15 | 1 }
  mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s }
  mutating func part() -> CGFloat { CGFloat(next() >> 11) / CGFloat(1 << 53) }
  mutating func pick<T>(_ l: [T]) -> T? { l.isEmpty ? nil : l[Int(next() % UInt64(l.count))] } }
func topFootprint() -> Int { var i = rusage_info_v4(); _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) } }; return Int(i.ri_lifetime_max_phys_footprint) >> 20 }
