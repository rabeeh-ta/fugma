import Foundation
import CoreGraphics
import FigCodec

/// figtool folder shapetest : shapes made, combined, changed point by point, undone, written, opened again and compared
func shapeTest(_ dir: URL) throws {
  var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("Shapes.fig"), v = dir.appendingPathComponent("Shapes out.fig"); defer { try? fm.removeItem(at: u); try? fm.removeItem(at: v) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, page = try s.page(0); var steps: [Step] = []
  func near(_ a: CGFloat, _ b: CGFloat, _ e: CGFloat = 0.02) -> Bool { abs(a - b) <= e }
  func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
  func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat = 100, _ h: CGFloat = 100, _ type: String = "ROUNDED_RECTANGLE") throws -> Node { var n: Node!; steps.append(try s.recorded { n = try s.create(type, name: type, in: page, frame: rect(x, y, w, h)) }); return n }
  /// Area covered, counted in dots of half a unit.
  func area(_ n: Node) -> Double { let p = s.covered(n), r = p.boundingBoxOfPath; guard !r.isNull else { return 0 }; let k: CGFloat = 4, w = Int(r.width * k) + 4, h = Int(r.height * k) + 4; var d = [UInt8](repeating: 0, count: w * h)
    d.withUnsafeMutableBytes { let c = CGContext(data: $0.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!; c.setFillColor(gray: 1, alpha: 1); c.translateBy(x: 1, y: 1); c.scaleBy(x: k, y: k); c.translateBy(x: -r.minX, y: -r.minY); c.addPath(p); c.fillPath(using: .winding) }
    return d.reduce(0.0) { $0 + Double($1) } / 255 / Double(k * k) }
  func state() throws -> String { func go(_ n: Node, _ d: Int) -> String { let t = n.p.transform ?? .identity, z = n.p.size ?? .zero
      return "\(d) \(n.p.type ?? "") \(n.p.name ?? "") \([t.a, t.b, t.c, t.d, t.tx, t.ty, z.width, z.height].map { String(format: "%.2f", $0) }) fill \(n.p.fillGeo?.count ?? 0) line \(n.p.strokeGeo?.count ?? 0) mask \(n.p.mask == true) area \(String(format: "%.0f", area(n)))\n" + n.children.map { go($0, d + 1) }.joined() }
    return page.children.map { go($0, 0) }.joined() }

  // Combining
  let areas: [(Combine, Double, CGRect)] = [(.union, 17500, rect(0, 0, 150, 150)), (.subtract, 7500, rect(0, 0, 150, 150)), (.intersect, 2500, rect(0, 0, 150, 150)), (.exclude, 15000, rect(0, 0, 150, 150))]
  var kept: Node!
  for (i, a) in areas.enumerated() { let x = CGFloat(i) * 300, l = [try box(x, 0), try box(x + 50, 50)], was = try state(); let (st, n) = try s.combine(l, a.0); steps.append(st)
    check("\(a.0.title) covers", abs(area(n) - a.1) < 40, "\(area(n))"); check("\(a.0.title) box", n.pageFrame.insetBy(dx: -0.01, dy: -0.01).contains(a.2.offsetBy(dx: x, dy: 0)) && near(n.pageFrame.width, a.2.width), "\(n.pageFrame)"); check("parts stay in place", near(l[1].pageFrame.minX, x + 50) && near(l[0].pageFrame.minY, 0))
    let back = s.revert(st, g.archive); check("\(a.0.title) undone", try state() == was); _ = s.revert(back, g.archive); check("\(a.0.title) done again", near(n.pageFrame.width, a.2.width) && n.children.count == 2); kept = n }
  // A part moves: the whole follows.
  let part = kept.children[1], t = part.p.transform!; steps.append(try s.change([(part, [.move(CGPoint(x: t.tx + 100, y: t.ty))])])); check("a moved part", near(kept.pageFrame.width, 250), "\(kept.pageFrame)"); check("exclude of two apart", abs(area(kept) - 20000) < 60, "\(area(kept))")
  steps.append(try s.change([(kept, [.shape(.combine(.union))])])); check("another way to combine", s.operation(kept) == .union)
  steps.append(try s.change([(kept, [.resize(CGSize(width: 500, height: 300))])])); check("made larger", near(kept.pageFrame.width, 500) && near(kept.children[0].pageFrame.width, 200) && abs(area(kept) - 80000) < 200, "\(kept.pageFrame) \(area(kept))")
  let (sf, flat) = try s.flatten([kept]); steps.append(sf); check("flattened", flat.p.type == "VECTOR" && abs(area(flat) - 80000) < 200 && near(flat.pageFrame.width, 500), "\(area(flat))"); check("flattened has points", try (s.shape(flat.index)?.net.points.count ?? 0) >= 8)
  do { let a = try box(0, 1000), b = try box(300, 1000); let (st, n) = try s.flatten([a, b]); steps.append(st); check("two flattened", abs(area(n) - 20000) < 40 && near(n.pageFrame.width, 400)); let (sg, l) = try s.ungroup([try { let q = try s.combine([try box(0, 1200), try box(50, 1250)], .union); steps.append(q.0); return q.1 }()]); steps.append(sg); check("taken apart", l.count == 2 && near(l[1].pageFrame.minX, 50)) }
  // Borders
  do { let r = try box(600, 1000); steps.append(try s.change([(r, [.paint(.strokes, .add), .strokeWeight(10)])])); let (st, l) = try s.outlineStroke([r]); steps.append(st); check("outlined border", l.count == 1 && abs(area(l[0]) - 3600) < 20 && r.p.strokes?.isEmpty != false, "\(l.map(area))") }
  // Stars, polygons and masks
  var star: Node!, poly: Node!; steps.append(try s.recorded { star = try s.create(true, in: page, frame: rect(0, 1500, 100, 100)); poly = try s.create(false, in: page, frame: rect(200, 1500, 100, 100)) })
  check("star", s.points(star)?.count == 5 && abs(area(star) - 2808) < 40, "\(area(star))"); check("triangle", abs(area(poly) - 3248) < 30, "\(area(poly))")
  steps.append(try s.change([(poly, [.shape(.count(4))])])); check("four corners", abs(area(poly) - 5000) < 30); steps.append(try s.change([(star, [.shape(.inner(1)), .radius(4)])])); check("star as ten sided", abs(area(star) - 7347) < 80, "\(area(star))")
  steps.append(try s.change([(poly, [.resize(CGSize(width: 200, height: 50))])])); check("stretched polygon", abs(area(poly) - 5000) < 30 && near(poly.pageFrame.width, 200))
  let (sm, mask) = try s.useAsMask([try box(0, 1700, 50, 50, "ELLIPSE"), try box(0, 1700)]); steps.append(sm); check("mask", mask.children.count == 2 && mask.children[0].p.mask == true && near(mask.pageFrame.width, 50), "\(mask.pageFrame)")
  // Arcs
  let pie = try box(0, 1900, 100, 100, "ELLIPSE"); steps.append(try s.change([(pie, [.shape(.arc([0, .pi, 0.5]))])])); check("half a ring", abs(area(pie) - 2945) < 30, "\(area(pie))"); check("arc is kept", pie.p.arc?.count == 3)
  let (sv, vec) = try s.flatten([pie]); steps.append(sv); check("arc as vector", abs(area(vec) - 2945) < 30, "\(area(vec))")

  // Points: a vector drawn, bent, split, opened, closed, joined
  var q = Shape(); q.look.weight = 2; q.net.points = [.init(at: SIMD2(0, 0)), .init(at: SIMD2(100, 0)), .init(at: SIMD2(100, 100))]; q.net.connect(0, 1); q.net.connect(1, 2); check("open run", q.net.areas.isEmpty && q.net.isEnd(0))
  var pen: Node!; steps.append(try s.recorded { pen = try s.create(Settled(q), in: page) }); check("a drawn line", near(pen.pageFrame.width, 100) && abs(area(pen) - 399) < 3, "\(area(pen))")
  func points(_ f: (inout Network) -> Void) throws { var x = try s.points(of: pen); f(&x.net); let r = try s.setPoints(pen, Settled(x)); steps.append(r.0); pen = r.1 }
  try points { $0.connect(2, 0) }; check("closed", try s.shape(pen.index)!.net.areas.count == 1); steps.append(try s.change([(pen, [.fill([1, 0, 0]), .strokeWeight(0)])])); check("filled inside", abs(area(pen) - 5000) < 20, "\(area(pen))")
  try points { let i = $0.split(0, 0.5); $0.points[i].at.y -= 50 }; check("a point more, moved", near(pen.pageFrame.height, 150) && near(pen.pageFrame.minY, -50) && abs(area(pen) - 7500) < 20, "\(pen.pageFrame) \(area(pen))")
  try points { $0.bend([3], true) }; check("curved", try s.shape(pen.index)!.net.pieces.filter { !$0.isStraight }.count == 2); let whole = try s.points(of: pen).net
  do { var a = whole; let i = a.split(0, 0.37); check("a point on a curve changes nothing", NetworkCheck.apart(a.fills(CGSize(width: 1, height: 1), StrokeLook())[0].path, .winding, whole.fills(CGSize(width: 1, height: 1), StrokeLook())[0].path, .winding) < 0.002); a.remove([i], mend: true); check("and goes again", a.points.count == whole.points.count && NetworkCheck.apart(a.fills(CGSize(width: 1, height: 1), StrokeLook())[0].path, .winding, whole.fills(CGSize(width: 1, height: 1), StrokeLook())[0].path, .winding) < 0.02) }
  do { var a = Network(around: CGSize(width: 900, height: 900), count: 1000, inner: 0.9); let l = Array(a.points.indices), all = a.ways(all: l); check("lines at many points", stride(from: 0, to: 2000, by: 97).allSatisfy { i in all[i]!.map(\.piece) == a.ways(i).map(\.piece) } && a.ends.isEmpty && a.sharp(l).count == 2000)
    a.bend(l, true); check("all of them curved", a.pieces.allSatisfy { !$0.isStraight } && a.sharp(l).isEmpty); a.remove(Set(stride(from: 1, to: 2000, by: 2)), mend: true); check("half of many points gone", a.points.count == 1000 && a.pieces.count == 1000 && a.areas.first?.loops.first?.count == 1000 && a.ends.isEmpty) }
  do { var l = Network(); l.points = [.init(at: SIMD2(0, 0)), .init(at: SIMD2(100, 0)), .init(at: SIMD2(100, 60))]; l.pieces = [.init(a: 0, b: 1), .init(a: 1, b: 2)]; var k = StrokeLook(); k.weight = 2; k.dash = [10, 10]; let d = l.stroke(CGSize(width: 1, height: 1), k)!
    check("dashes start and end with a half", d.contains(CGPoint(x: 4, y: 0)) && !d.contains(CGPoint(x: 6, y: 0)) && d.contains(CGPoint(x: 100, y: 58)) && d.contains(CGPoint(x: 100.9, y: -0.9)) && !d.contains(CGPoint(x: 100, y: 10))) }
  try points { $0.remove([3], mend: true) }; check("a point less", try s.shape(pen.index)!.net.points.count == 3 && s.shape(pen.index)!.net.areas.count == 1)
  try points { _ = $0.cut(1) }; check("opened", try s.shape(pen.index)!.net.areas.isEmpty && s.shape(pen.index)!.net.points.count == 4); try points { $0.join(3, to: 1) }; check("joined", try s.shape(pen.index)!.net.areas.count == 1 && s.shape(pen.index)!.net.points.count == 3)
  do { var x = try s.points(of: pen); try s.restyle(&x, [0], mirror: 2, radius: 12); try s.restyle(&x, [0, 1], cap: 1); let r = try s.setPoints(pen, Settled(x)); steps.append(r.0); let y = try s.shape(pen.index)!; check("a point of its own kind", y.mirror(of: 0) == 2 && y.radius(of: 0) == 12 && y.cap(of: 0) == 1 && y.mirror(of: 1) == 0 && y.cap(of: 1) == 1 && y.radius(of: 2) == 0) }
  let was = pen.pageFrame; steps.append(try s.change([(pen, [.resize(CGSize(width: was.width * 2, height: was.height))])])); check("stretched vector", near(pen.pageFrame.width, was.width * 2)); try points { $0.points[0].at += SIMD2(0, 0) }; check("still as wide", near(pen.pageFrame.width, was.width * 2))
  do { let l = (0...200).map { CGPoint(x: CGFloat($0) * 2, y: 60 * sin(CGFloat($0) / 20)) }, n = Network(drawn: l, slack: 1); let line = n.lines(CGSize(width: 1, height: 1), StrokeLook()); check("a line by hand gets few points", n.points.count > 3 && n.points.count < 24, "\(n.points.count)"); check("and stays close", l.allSatisfy { p in n.nearest(SIMD2(Float(p.x), Float(p.y)), within: 5).map { $0.away < 1.6 } ?? false }); check("in one box", near(line.boundingBoxOfPath.height, 120, 4)) }

  // Written and opened again
  let now = try state(); try s.export(from: g.archive, to: v); let e = try Engine(v), p2 = try e.scene.page(0)
  func go(_ a: Node, _ b: Node) -> Bool { a.p.type == b.p.type && near(a.pageFrame.width, b.pageFrame.width) && near(a.pageFrame.minX, b.pageFrame.minX) && a.p.fillGeo?.count ?? 0 == b.p.fillGeo?.count ?? 0 && a.p.strokeGeo?.count ?? 0 == b.p.strokeGeo?.count ?? 0 && NetworkCheck.apart(s.covered(a), .winding, e.scene.covered(b), .winding) < 0.001 && a.children.count == b.children.count && Swift.zip(a.children, b.children).allSatisfy(go) }
  check("as many layers", page.children.count == p2.children.count); for (a, b) in Swift.zip(page.children, p2.children) { check("\(a.p.type ?? "") opens the same", go(a, b)) }
  for i in e.scene.heads.indices { if let sh = try? e.scene.shape(i) { check("points are bytes again", Network(sh.net.data) == sh.net) } }
  try NetworkCheck.survey(e.scene, e.archive, quiet: true) { check("outline fits the points", $0 < 0.02, "\($0) \($1)"); if $0 >= 0.02, let i = Int($1.dropFirst().prefix { $0 != " " }) { try? NetworkCheck.show(e.scene, e.archive, i) } }
  // Everything back, one step at a time
  for st in steps.reversed() { _ = s.revert(st, g.archive) }; check("all undone", page.children.isEmpty && !s.doc.hasChanges, "\(page.children.count) layers left"); _ = now
  e.stop(); g.stop(); print(ok, "passed,", bad, "failed"); if bad > 0 { exit(1) }
}
