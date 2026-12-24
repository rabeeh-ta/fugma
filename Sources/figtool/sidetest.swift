import Foundation
import CoreGraphics
import FigCodec

/// Part of effectstest: brush and hand-drawn lines are centred, whatever the file says, and only a change to the line changes what the file says.
func lineSides(_ x: EffectSheet, _ see: () -> [UInt8], _ check: (String, Bool) -> Void) throws {
  let g = x.engine, s = g.scene, looks: [(String, (Node) throws -> Step)] = [
    ("brush", { try s.paint([$0], brush: nil, own: 1) }), ("hand-drawn", { try s.change([($0, [.shape(.rough(.drawn((frequency: 2, wiggle: 0.3, smoothen: 1))))])]) })]
  /// Share of the values that differ by more than a trace.
  func apart(_ a: [UInt8], _ b: [UInt8]) -> Double {
    guard a.count == b.count, !a.isEmpty else { return 1 }; var n = 0; for i in a.indices { let d: Int = Int(a[i]) - Int(b[i]); if abs(d) > 24 { n += 1 } }; return Double(n) / Double(a.count) }
  let kinds = ["ROUNDED_RECTANGLE", "ELLIPSE", "STAR", "VECTOR"], round = CGMutablePath(); round.addEllipse(in: CGRect(x: 0, y: 0, width: 90, height: 70))
  func fresh(_ kind: String) throws -> Node {
    if kind == "VECTOR" { let pink: [CGFloat] = [1, 0.5, 0.5, 1]; return try s.createVector(round, evenOdd: false, fill: pink, stroke: [0, 0, 0, 1], weight: 6, cap: 0, join: 0, name: "Side", in: x.page, at: CGPoint(x: 2000, y: 500)) }
    let n = try s.create(kind, name: "Side", in: x.page, frame: CGRect(x: 2000, y: 500, width: 90, height: 70)), e: [Edit] = [.paint(.strokes, .add), .paint(.strokes, .color(0, [0, 0, 0, 1])), .strokeWeight(6)]; _ = try s.change([(n, e)]); return n }
  for kind in kinds { for side in [1, 2] { for (name, look) in looks { try autoreleasepool { var n: Node!; let what = "\(name) on \(kind), \(side)"
    let made = try s.recorded { n = try fresh(kind); _ = try s.change([(n, [.look(.side(side))])]) }
    let plain = see(); check("\(what): starts on its side", Int(n.p.strokeAlign ?? 9) == side)
    let one = try look(n), drawn = see(); check("\(what): goes to the middle", n.p.strokeAlign == 0 && n.p.strokeSide == 0 && drawn != plain)
    let back = s.revert(one, g.archive); check("\(what): one undo brings both back", Int(n.p.strokeAlign ?? 9) == side && !n.p.centred && see() == plain); _ = s.revert(back, g.archive); check("\(what): redo", n.p.strokeAlign == 0 && see() == drawn)
    for v in [1, 2] { do { _ = try s.change([(n, [.look(.side(v))])]); check("\(what): refuses side \(v)", false) } catch { check("\(what): refuses side \(v)", error as? Refusal == .centred) } }; _ = try s.change([(n, [.look(.side(0))])])
    // A file that says something else.
    let said = try s.sayForTests(n, side: side); check("\(what): a file that says \(side) looks the same", n.p.strokeAlign.map(Int.init) == side && n.p.strokeSide == 0 && apart(see(), drawn) < 0.002)
    _ = try s.change([(n, [.opacity(0.5)])]); _ = try s.change([(n, [.opacity(1)])]); check("\(what): other changes leave it", n.p.strokeAlign.map(Int.init) == side)
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("sides-\(UUID().uuidString).fig"); defer { try? FileManager.default.removeItem(at: u) }
    try s.export(from: g.archive, to: u); let e = try Engine(u); let page = try e.scene.page(0); let m = page.children.first { $0.p.name == "Side" }
    check("\(what): saved as it was", m?.p.strokeAlign.map(Int.init) == side && m?.p.strokeSide == 0)
    let wide = try s.change([(n, [.strokeWeight(9)])]); check("\(what): a change to the line says centred", n.p.strokeAlign == 0 && n.p.strokeWeight == 9); let nine = see(); check("\(what): and is drawn wider", nine != drawn)
    _ = s.revert(wide, g.archive); check("\(what): undo brings the word back", n.p.strokeAlign.map(Int.init) == side && apart(see(), drawn) < 0.002); _ = s.revert(said, g.archive)
    // A changing width may lie on a side, like a plain line.
    _ = try s.change([(n, [.shape(.rough(.widths(Rough.shapes[4].stops)))])]); _ = try s.change([(n, [.look(.side(side))])]); check("\(what): a changing width may have a side", !n.p.centred && n.p.strokeSide.map(Int.init) == side)
    _ = s.revert(made, g.archive) } } } }
}

/// Part of effectstest: pictures of an open design read right, also after its file was written over or cut short.
func picturesHeld(_ dir: URL, _ design: URL, _ check: (String, Bool) -> Void) throws {
  let u = dir.appendingPathComponent("held.fig"), fm = FileManager.default; try? fm.removeItem(at: u); defer { try? fm.removeItem(at: u) }; try fm.copyItem(at: design, to: u); try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: u.path)
  let e = try Engine(u), names = Array(e.archive.entries.filter { $0.key.hasPrefix("images/") && $0.value.method == 0 && $0.value.size > 0 }.keys.sorted().prefix(40)), was = names.map(bytes)
  func bytes(_ n: String) -> Data? { (try? e.archive.view(n)).flatMap { $0 }.map { Data($0) } }
  guard !names.isEmpty else { return }; check("pictures read alike", names.allSatisfy(e.archive.readsAlikeForTests))
  let f = try FileHandle(forWritingTo: u); try f.write(contentsOf: Data(repeating: 7, count: 1 << 20)); check("alike after the file was written over", names.allSatisfy(e.archive.readsAlikeForTests) && names.map(bytes) == was)
  try f.truncate(atOffset: 100); try f.close(); check("alike after it was cut short", names.allSatisfy(e.archive.readsAlikeForTests) && names.map(bytes) == was)
}
