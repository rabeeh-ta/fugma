import Foundation
import CoreGraphics
import FigCodec

/// Every brush of our own around closed lines, on a page with nothing else. It is a test of its own because there are many of them.
func brushTest(_ u: URL) throws -> Bool {
  try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); let file = u.appendingPathComponent("brushes.fig"); try Blank.write(to: file); let g = try Engine(file); defer { g.stop() }; let s = g.scene, page = try s.page(0); s.shown = page
  var right = 0, wrong = 0; func check(_ t: String, _ ok: Bool) { if ok { right += 1 } else { wrong += 1; print("  FAILED", t) } }
  let all = OwnBrush.all; check("no two have the same name", Set(all.map(\.name)).count == all.count); check("some are stretched and some scattered", all.contains(where: \.scatters) && all.contains { !$0.scatters })
  // Around a closed line every brush meets itself where the line starts, and is nowhere further apart there than elsewhere.
  let round = CGMutablePath(); round.move(to: CGPoint(x: 0, y: 0)); round.addLine(to: CGPoint(x: 80, y: 10)); round.addCurve(to: CGPoint(x: 30, y: 80), control1: CGPoint(x: 90, y: 50), control2: CGPoint(x: 60, y: 80)); round.closeSubpath()
  for own in Scene.ownBrushes.indices { for kind in ["rectangle", "ellipse", "pen"] { for side in [0, 1, 2] { try autoreleasepool { let f = CGRect(x: 2000, y: 0, width: 80, height: 80); var n: Node!
    let made = try s.recorded { n = kind == "pen" ? try s.createVector(round, evenOdd: false, fill: nil, stroke: [0, 0, 0, 1], weight: 8, cap: 0, join: 0, name: "Pen", in: page, at: f.origin) : try s.create(kind == "ellipse" ? "ELLIPSE" : "ROUNDED_RECTANGLE", name: "Round", in: page, frame: f)
      if kind != "pen" { _ = try s.change([(n, [.paint(.fills, .visible(0, false)), .paint(.strokes, .add), .paint(.strokes, .color(0, [0, 0, 0, 1])), .strokeWeight(8)])]) }; _ = try s.change([(n, [.shape(.align(side))])]); _ = try s.paint([n], brush: nil, own: own) }
    // The start: a corner of the rectangle and the pen path, the right end of the ellipse. In and out are measured from there.
    let start = kind == "ellipse" ? CGPoint(x: 80, y: 40) : .zero, out = kind == "ellipse" ? CGPoint(x: 1, y: 0) : CGPoint(x: -0.707, y: -0.707), along = kind == "ellipse" ? [CGPoint(x: 0, y: 1), CGPoint(x: 0, y: -1)] : kind == "pen" ? [CGPoint(x: 0.99, y: 0.12), CGPoint(x: 0.35, y: 0.94)] : [CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1)]
    let area = f.insetBy(dx: -20, dy: -20), im = g.painter.render(page, area, scale: 4)!, p = [UInt8](im.dataProvider!.data! as Data), back = Int(p[2]); func ink(_ q: CGPoint) -> Bool { let i = Int((q.x + 20) * 4), j = Int((q.y + 20) * 4); return back - Int(p[j * im.bytesPerRow + i * 4 + 2]) > 90 }
    // Whatever side the line was on, a brush puts it on the edge.
    check("brush \(own) on a \(kind), \(side), is centred", n.p.strokeAlign == 0); let to: CGFloat = 0; var holes = 0, seen = 0
    if OwnBrush.all[own].scatters { // stamps: looks for any within a step and a half of the start
      var any = 0; for j in stride(from: -9, through: 9, by: 0.5) { for i in stride(from: -9, through: 9, by: 0.5) where ink(CGPoint(x: start.x + i, y: start.y + j)) { any += 1 } }; check("brush \(own) on a \(kind), \(side), starts with a mark", any > 20) } else {
      for d in along { for l in stride(from: 0, through: 9, by: 0.5) as StrideThrough<CGFloat> { let c = CGPoint(x: start.x + d.x * l, y: start.y + d.y * l), bow = kind == "ellipse" ? l * l / 80 : 0, m = kind == "ellipse" ? out : CGPoint(x: d.y * (d.x > d.y ? 1 : -1), y: d.x * (d.x > d.y ? -1 : 1)); seen += 1
        if !ink(CGPoint(x: c.x + m.x * (to - bow), y: c.y + m.y * (to - bow))) { holes += 1 } } }
      if !ink(CGPoint(x: start.x + out.x * to, y: start.y + out.y * to)) { holes += 1 }; check("brush \(own) on a \(kind), \(side), has \(holes) holes of \(seen) at its start", holes == 0 || OwnBrush.all[own].open) }
    _ = s.revert(made, g.archive) } } } }
  print("brushes: \(right) passed, \(wrong) failed"); return wrong == 0
}
