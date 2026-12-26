import Foundation
import CoreGraphics
import FigCodec
import ImageIO

/// figtool folder inspacetest : layers turned in space and frames with a perspective. They are told, and whatever happens to the layer, the settings stay with it.
func inSpaceTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("space.fig"), v = dir.appendingPathComponent("space-out.fig"), w = dir.appendingPathComponent("space-other.fig"); defer { try? fm.removeItem(at: u); try? fm.removeItem(at: w) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, page = try s.page(0); defer { g.stop() }; s.shown = page; var f: Node!, card: Node!, far: Node!
  _ = try s.recorded { f = try s.create("FRAME", name: "Scene", in: page, frame: CGRect(x: 0, y: 0, width: 400, height: 300)); card = try s.create("ROUNDED_RECTANGLE", name: "Card", in: f, frame: CGRect(x: 100, y: 80, width: 160, height: 100)); far = try s.create("ELLIPSE", name: "Hidden", in: f, frame: CGRect(x: 20, y: 20, width: 40, height: 40)) }
  check("nothing on a plain layer", s.inSpace(card).isEmpty && s.inSpace(f).isEmpty); let plain = s.recordForTests(card)
  let a = try s.inSpaceForTests(card, turned: true); _ = try s.inSpaceForTests(far, turned: true, shown: false); _ = try s.inSpaceForTests(f, far: 800, keeps: true); let turn = s.spaceForTests(card), scene = s.spaceForTests(f)
  check("turned", s.inSpace(card).turned && s.inSpace(card).shown && !s.inSpace(card).perspective); check("turned, but switched off", s.inSpace(far).turned && !s.inSpace(far).shown); check("perspective and one space", s.inSpace(f).perspective && s.inSpace(f).looks && s.inSpace(f).keeps && !s.inSpace(f).turned)
  do { let st = s.revert(a, g.archive); check("undone", s.recordForTests(card) == plain && s.inSpace(card).isEmpty); _ = s.revert(st, g.archive); check("done again", s.spaceForTests(card) == turn) }
  do { var q: Node!; let st = try s.recorded { q = try s.create("FRAME", name: "Flat", in: page, frame: CGRect(x: 900, y: 0, width: 40, height: 40)); _ = try s.inSpaceForTests(q, far: -1) }; check("a perspective below 0 is none", s.inSpace(q).isEmpty); _ = s.revert(st, g.archive) }

  /// Everything a hand does to a layer leaves the settings alone.
  func keeps(_ name: String, _ f2: () throws -> Step) throws { let st = try f2(); check(name, s.spaceForTests(card) == turn && s.spaceForTests(f) == scene); _ = s.revert(st, g.archive); check(name + ", undone", s.spaceForTests(card) == turn && s.spaceForTests(f) == scene) }
  try keeps("moved") { try s.change([(card, [.move(CGPoint(x: 5, y: 5))])]) }; try keeps("resized") { try s.change([(card, [.resize(CGSize(width: 90, height: 90))])]) }; try keeps("turned flat") { try s.change([(card, [.transform(CGAffineTransform(rotationAngle: 0.4))])]) }; try keeps("painted") { try s.change([(card, [.fill([1, 0, 0, 1]), .paint(.strokes, .add), .radius(12), .opacity(0.5), .effect(.add(1))])]) }
  try keeps("renamed") { try s.change([(card, [.rename("Other")])]) }; try keeps("the frame resized") { try s.change([(f, [.resize(CGSize(width: 800, height: 600))])]) }; try keeps("the frame with auto layout") { try s.change([(f, [.flow(.start)])]) }; try keeps("scaled") { try s.scale([f], by: 2, about: .zero).0 }; try keeps("grouped") { try s.group([card, far], frame: false).0 }
  do { let (st, l) = try s.duplicate([f], by: CGPoint(x: 500, y: 0)); let k = l[0].children.first { $0.p.name == "Card" }!; check("a copy of the frame", s.spaceForTests(l[0]) == scene && s.spaceForTests(k) == turn && k !== card); _ = s.revert(st, g.archive) }
  do { try Blank.write(to: w); let e = try Engine(w), o = e.scene, p = try o.page(0); defer { e.stop() }; o.shown = p; let l = try o.paste(s.parcel(s.copied([f]), g.archive), into: p, above: nil, e.archive) { $0 }.1, k = l[0].children.first { $0.p.name == "Card" }!; check("in another file", o.spaceForTests(l[0]) == scene && o.spaceForTests(k) == turn)
    let c = try FigmaClip(FigmaClip.html(s.parcel(s.copied([f]), g.archive), bare: true)), m = try o.paste(c.parcel, into: p, above: nil, e.archive) { $0 }.1, y = m[0].children.first { $0.p.name == "Card" }!; check("through the clipboard of Figma", o.spaceForTests(m[0]) == scene && o.spaceForTests(y) == turn) }
  // In a component: its copies take both from it.
  do { var one: Node!; let st = try s.recorded { let m = try s.makeComponent([f]).1; check("a component of it", s.spaceForTests(m) == scene); one = try s.placeCopy(of: m.index, in: page, at: CGPoint(x: 1200, y: 200)).1 }; let k = one.children.first { $0.p.name == "Card" }!; check("in a copy", s.inSpace(one).perspective && s.inSpace(one).keeps && s.inSpace(k).turned && s.spaceForTests(k) == turn, "\(s.inSpace(one)) \(s.inSpace(k))"); try s.export(from: g.archive, to: v)
    let e = try Engine(v), p = try e.scene.page(0); defer { e.stop() }; let q = p.children.first { $0.p.type == "INSTANCE" }!, r = p.children.first { $0.p.type == "SYMBOL" }!; check("saved and opened", e.scene.spaceForTests(r) == scene && e.scene.spaceForTests(r.children.first { $0.p.name == "Card" }!) == turn && e.scene.inSpace(q).perspective); _ = s.revert(st, g.archive) }
  do { let (st, l) = try s.detach([try s.placeCopy(of: s.makeComponent([f]).1.index, in: page, at: CGPoint(x: 1200, y: 200)).1]); check("a copy cut loose", s.spaceForTests(l[0]) == scene && s.spaceForTests(l[0].children.first { $0.p.name == "Card" }!) == turn); _ = st }
  print(ok, "passed,", bad, "failed"); return bad == 0
}

/// figtool file realexport [layers of one kind] [largest page] : layers of a real design as PNG and as PDF. The PDF is drawn again and has to look like the PNG; both have to be as large as the layer looks. SVG and JPG have to come out.
func realExport(_ u: URL, _ count: Int, _ most: Int) throws {
  setvbuf(stdout, nil, _IOLBF, 0); var n = 0, none: [String: Int] = [:], far: [(Double, String)] = [], slow = 0.0
  try RealCheck.each(u, count, most: most) { g, k, tag in
    guard let z = k.p.size, max(z.width, z.height) < 1500 else { return }; let p = Painter(g.scene, g.archive), t = Date(); n += 1
    do { let png = try p.export(k, ExportSpec(.png, .times(4))), pdf = try p.export(k, ExportSpec(.pdf)), svg = try p.export(k, ExportSpec(.svg)), jpg = try p.export(k, ExportSpec(.jpg)); slow = max(slow, -t.timeIntervalSinceNow)
      if svg.data.isEmpty || jpg.data.isEmpty { print("EMPTY", tag) }
      // As wide or as high as asked for, at least one pixel; with what lies over it as large as alone; a text in its box as large as the box.
      func pixels(_ x: ExportSpec) throws -> (Int, Int) { let i = CGImageSourceCreateWithData(try p.export(k, x).data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }; return (i?.width ?? 0, i?.height ?? 0) }
      let one = try pixels(ExportSpec(.png)), wide = try pixels(ExportSpec(.png, .width(200))), high = try pixels(ExportSpec(.png, .height(64))); if wide.0 != 200 || high.1 != 64 { print("SET SIZE", tag, "width 200 gives \(wide), height 64 gives \(high), alone \(one)") }
      var over = ExportSpec(.png); over.alone = false; let more = try pixels(over); if more != one { print("WITH WHAT OVERLAPS", tag, more, "alone", one) }
      if k.isWords { var box = ExportSpec(.png); box.box = true; let b = try pixels(box), t = k.toPage, f = CGRect(origin: .zero, size: z).applying(CGAffineTransform(a: t.a, b: t.b, c: t.c, d: t.d, tx: 0, ty: 0)); if abs(CGFloat(b.0) - f.width) > 1.5 || abs(CGFloat(b.1) - f.height) > 1.5 { print("BOX", tag, b, f.size) } }
      guard let q = CGPDFDocument(CGDataProvider(data: pdf.data as CFData)!)?.page(at: 1), let was = CGImageSourceCreateWithData(png.data as CFData, nil).flatMap({ CGImageSourceCreateImageAtIndex($0, 0, nil) }) else { print("UNREADABLE", tag); return }
      let c = CGContext(data: nil, width: was.width, height: was.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!; let box = q.getBoxRect(.mediaBox); c.scaleBy(x: CGFloat(was.width) / box.width, y: CGFloat(was.height) / box.height); c.drawPDFPage(q)
      if abs(box.width * 4 - png.size.width) > 4.01 || abs(box.height * 4 - png.size.height) > 4.01 { print("SIZE", tag, "PDF \(box.size) PNG \(png.size)") }
      if let d = farApart(was, c.makeImage()) { far.append((Double(d.0), tag + " \(Int(box.width))x\(Int(box.height)) #\(k.index)")) } else { print("NO COMPARING", tag) }
    } catch { none["\(error)", default: 0] += 1 } }
  for (d, w) in far.sorted(by: { $0.0 > $1.0 }).prefix(20) where d > 0.01 { print(String(format: "%.3f", d), w) }
  print("\(n) layers exported, slowest \(String(format: "%.2f", slow)) s, further apart than 2 in 100: \(far.filter { $0.0 > 0.02 }.count), not exported: \(none)")
}
