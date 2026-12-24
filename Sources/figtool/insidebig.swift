import Foundation
import FigCodec

/// figtool file insidebig out.fig : what goes through a whole design, on a real one: counting, replacing, undoing, saving. Only numbers are told.
func insideBig(_ from: URL, _ out: URL) throws {
  let g = try Engine(from), s = g.scene; defer { g.stop(); try? FileManager.default.removeItem(at: out) }; var bad = 0
  func check(_ w: String, _ b: Bool, _ more: String = "") { print(b ? "ok  " : "FAIL", w, more); if !b { bad += 1 } }
  func timed<T>(_ w: String, _ f: () throws -> T) rethrows -> T { let t = Date(), v = try f(); print("    ", w, String(format: "%.0f ms", Date().timeIntervalSince(t) * 1000)); return v }
  timed("finding the styles") { s.readyStyles() }
  // Styles
  for k in [StyleKind.fill, .text, .effect] {
    let l = s.sharedStyles(k), u = timed("counting \(l.count) styles") { s.styleUses(of: l) }, order = l.sorted { u.count($0) > u.count($1) }; print("     uses", order.prefix(4).map(u.count), "unused", l.filter { u.count($0) == 0 }.count)
    guard order.count > 1, u.count(order[0]) > 0 else { continue }; let a = order[1], b = order[0]; guard u.count(a) > 0 else { continue }
    let r = try timed("replacing") { try s.replaceStyle(a, with: b) }; timed("the rest of it") { s.finishStyles() }; let v = s.styleUses(of: l)
    check("every use moved", v.count(a) == 0 && v.count(b) == u.count(a) + u.count(b), "\(r.count) layers, \(u.count(a)) + \(u.count(b)) = \(v.count(b)), left \(v.count(a))")
    let back = timed("undoing") { s.revert(r.step, g.archive) }; s.finishStyles(); let w = s.styleUses(of: l); check("undone", l.allSatisfy { w.count($0) == u.count($0) }); _ = back
  }
  // Components
  var long = 0.0; func turn(_ f: () -> Void) { let t = Date(); f(); long = max(long, Date().timeIntervalSince(t) * 1000) }; _ = s.styleUses(of: s.sharedStyles(.fill), turn: turn); let first = long; long = 0; _ = s.componentUses(turn: turn); print("     longest turn: styles", String(format: "%.0f ms, components %.0f ms", first, long))
  let n = timed("counting copies") { s.componentUses() }; let all = (0..<s.total()).filter { s.kind($0) == "SYMBOL" }.sorted { s.copies(of: $0, n) > s.copies(of: $1, n) }; print("     components", all.count, "most copies", all.prefix(4).map { s.copies(of: $0, n) }, "unused", all.filter { s.isUnused($0, n) }.count)
  if let a = all.first(where: { s.copies(of: $0, n) < 400 && s.copies(of: $0, n) > 100 }), let b = all.first(where: { $0 != a && s.copies(of: $0, n) < s.copies(of: a, n) && s.parent($0) != s.parent(a) }) {
    let r = try timed("replacing \(s.copies(of: a, n)) copies") { try s.replaceUses(of: a, with: b) }, m = s.componentUses(); check("the copies show the other one", s.copies(of: a, m) == r.left, "done \(r.done), left \(r.left), counted \(s.copies(of: a, m))")
    try timed("saving") { try s.export(from: g.archive, to: out) }; let e = try Engine(out), q = e.scene.componentUses(); check("the same after saving and opening", all.allSatisfy { s.copies(of: $0, m) == e.scene.copies(of: $0, q) }); e.stop()
    _ = timed("undoing") { s.revert(r.step, g.archive) }; let z = s.componentUses(); check("undone", all.allSatisfy { s.copies(of: $0, z) == s.copies(of: $0, n) }) }
  // What a click on a copy asks for
  var slow = 0.0, sum = 0.0, tried = 0; for i in stride(from: 0, to: s.total(), by: 1) where s.kind(i) == "INSTANCE" && i % 97 == 0 && tried < 400 { try autoreleasepool { let l = try s.layer(i), t = Date(); _ = s.exposed(l).map { s.properties($0).count }; _ = s.exposure(l); let ms = Date().timeIntervalSince(t) * 1000; slow = max(slow, ms); sum += ms; tried += 1 } }
  print("     settings of \(tried) copies: mean", String(format: "%.2f ms, slowest %.1f ms", sum / Double(max(1, tried)), slow)); print(bad == 0 ? "PASS" : "FAIL")
}
