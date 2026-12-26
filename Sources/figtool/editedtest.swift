import Foundation
import CoreGraphics
import FigCodec

/// When a layer was last edited: read from the file, new for what is changed, and left alone everywhere else.
func editedTest(_ t: DevCheck) throws {
  let (g, s, p) = try t.open("edited"); defer { g.stop() }; let a = try t.make(s, "FRAME", "A", 0, 0, 200, 200, in: p), b = try t.make(s, "ROUNDED_RECTANGLE", "B", 10, 10, in: a), c = try t.make(s, "FRAME", "C", 300, 0, in: p), old = 1_764_994_092
  for n in [a, b, c] { _ = try s.plant(edited: n, at: old) }; let f = dirOut(t, "edited-1"); try s.export(from: g.archive, to: f)
  // A file in which nothing was changed yet.
  let e = try Engine(f); defer { e.stop() }; let x = e.scene; x.shown = try x.page(0); guard let a2 = node(e, s.guid(of: a.index)), let b2 = node(e, s.guid(of: b.index)), let c2 = node(e, s.guid(of: c.index)) else { t.check("found again", false); return }
  func at(_ n: Node) -> Int { x.edited(n).map { Int($0.timeIntervalSince1970) } ?? 0 }; func now(_ v: Int) -> Bool { abs(v - Int(Date().timeIntervalSince1970)) < 30 }
  t.check("the time the file says", at(a2) == old && at(b2) == old && at(c2) == old, "\(at(a2)) \(at(b2)) \(at(c2))"); let was = x.record(c2), before = x.record(b2)
  let st = try x.change([(b2, [.opacity(0.5)])]); t.check("what was changed was changed now", now(at(b2))); t.check("and so was the frame it is in", now(at(a2))); t.check("but nothing beside it", at(c2) == old); t.check("only the change itself is in the record", x.record(b2) != before)
  let f2 = dirOut(t, "edited-2"); try x.export(from: e.archive, to: f2); let e2 = try Engine(f2); defer { e2.stop() }; let y = e2.scene; y.shown = try y.page(0)
  if let b3 = node(e2, s.guid(of: b.index)), let c3 = node(e2, s.guid(of: c.index)) { t.check("written down with the change", now(y.edited(b3).map { Int($0.timeIntervalSince1970) } ?? 0)); t.check("a layer nobody touched stays as it was", y.record(c3) == was && y.edited(c3).map { Int($0.timeIntervalSince1970) } == old) } else { t.check("found again", false) }
  _ = x.revert(st, e.archive); t.check("undo brings back the time too", at(b2) == old && at(a2) == old && x.record(b2) == before, "\(at(b2)) \(at(a2))")
  // A design started here has none, and says nothing.
  let (g4, s4, p4) = try t.open("none"); defer { g4.stop() }; let n = try t.make(s4, "FRAME", "New", 0, 0, in: p4); _ = n; let f4 = dirOut(t, "none-1"); try s4.export(from: g4.archive, to: f4); let e4 = try Engine(f4); defer { e4.stop() }; e4.scene.shown = try e4.scene.page(0); t.check("a file that doesn't say", node(e4, s4.guid(of: n.index)).map { e4.scene.edited($0) == nil } == true) }
private func dirOut(_ t: DevCheck, _ n: String) -> URL { let u = t.dir.appendingPathComponent(n + ".fig"); try? FileManager.default.removeItem(at: u); return u }
