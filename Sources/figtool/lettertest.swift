import Foundation
import CoreGraphics
import FigCodec

/// figtool folder lettertest : the line around the letters of a text. Everything is measured in what the canvas shows.
func letterTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("letters.fig"), v = dir.appendingPathComponent("letters-out.fig"); defer { for x in [u, v] { try? fm.removeItem(at: x) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p
  func model(_ t: String, _ size: CGFloat = 60) -> TextModel { var m = TextModel(); m.base.size = size; m.autoSize = 1; m.replace(0..<0, with: t, style: 0); return m }
  func text(_ t: String, _ y: CGFloat, _ size: CGFloat = 60) throws -> Node { var n: Node!; _ = try s.recorded { n = try s.createText(model(t, size), in: p, at: CGPoint(x: 0, y: y)) }; _ = try s.change([(n, [.paint(.fills, .color(0, [0, 0, 0]))])]); return n }
  func type(_ n: Node, _ t: String) throws -> Step { try s.changeText(n) { var m = try $0.textModel(n); m.replace(0..<m.chars.count, with: t, style: 0); try $0.write(n, m) } }
  /// Points covered with red and with black around a layer, in points of the page.
  func seen(_ e: Engine, _ page: Node, _ r: CGRect, _ k: CGFloat = 4) -> (red: Double, black: Double) { let there = DispatchSemaphore(value: 0); var im: CGImage?
    e.tile(page, r, scale: k, live: { true }) { t in if case .final(let i) = t { im = i; there.signal() } }; there.wait()
    guard let im, let c = CGContext(data: nil, width: im.width, height: im.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return (-1, -1) }
    c.draw(im, in: CGRect(x: 0, y: 0, width: im.width, height: im.height)); let d = c.data!.assumingMemoryBound(to: UInt8.self); var red = 0.0, black = 0.0
    for y in 0..<im.height { for x in 0..<im.width { let i = y * c.bytesPerRow + x * 4, a = Int(d[i]), b = Int(d[i + 1]); if a > 150, b < 90 { red += 1 } else if a < 90, b < 90 { black += 1 } } }
    return (red / Double(k * k), black / Double(k * k)) }
  func look(_ n: Node) -> (red: Double, black: Double) { seen(g, p, n.pageFrame.insetBy(dx: -30, dy: -30)) }
  func about(_ a: Double, _ b: Double, _ off: Double = 0.03) -> Bool { abs(a - b) <= max(abs(b) * off, 3) }
  func line(_ n: Node, _ w: CGFloat = 4) throws { _ = try s.change([(n, [.paint(.strokes, .add), .paint(.strokes, .color(0, [1, 0, 0])), .strokeWeight(w)])]) }

  let a = try text("HOI", 0), plain = look(a); check("letters without a line", plain.red == 0 && plain.black > 500, "\(plain)")
  let first = try s.change([(a, [.paint(.strokes, .add), .paint(.strokes, .color(0, [1, 0, 0]))])]); let thin = look(a); check("a new line shows", thin.red > 100, "\(thin)"); check("outside, 1 wide", a.strokeSpot == 2 && about(thin.black, plain.black), "\(thin) \(plain)")
  _ = s.revert(first, g.archive); let gone = look(a); check("and goes with undo", gone.red == 0 && gone.black == plain.black, "\(gone)"); try line(a)
  let out = look(a); check("4 wide", out.red > thin.red * 3 && about(out.black, plain.black), "\(out) \(thin)")
  _ = try s.change([(a, [.look(.side(1))])]); let into = look(a); check("inside", into.black < plain.black - 200 && about(into.red + into.black, plain.black), "\(into) \(plain)")
  _ = try s.change([(a, [.look(.side(0))])]); let mid = look(a); check("in the middle", mid.black < plain.black && mid.black > into.black && mid.red > into.red, "\(mid) \(into)")
  let back = try s.change([(a, [.look(.side(2))])]); check("outside again", about(look(a).red, out.red, 0.001)); _ = s.revert(back, g.archive); check("undo of the side", about(look(a).red, mid.red, 0.001)); _ = try s.change([(a, [.look(.side(2))])])

  // Letters one can see through are not painted over, whichever way the line is cut.
  _ = try s.change([(a, [.paint(.fills, .opacity(0, 0.5))])]); let half = look(a); check("nothing under a see-through letter", about(half.red, out.red, 0.04), "\(half) \(out)")
  _ = try s.change([(a, [.paint(.fills, .remove(0))])]); let hollow = look(a); check("a line without a fill", about(hollow.red, out.red, 0.04) && hollow.black == 0, "\(hollow) \(out)"); _ = try s.change([(a, [.paint(.fills, .add), .paint(.fills, .color(0, [0, 0, 0]))])])

  // Words and type
  let far = try type(a, "HOI HOI"), twice = look(a); check("the line stays with new words", about(twice.red, out.red * 2, 0.05), "\(twice) \(out)"); _ = s.revert(far, g.archive); check("and with the old ones", about(look(a).red, out.red, 0.001), "\(look(a))")
  _ = try s.changeText(a) { var m = try $0.textModel(a); try $0.restyle(&m, nil, .size(120)); try $0.write(a, m) }; let big = look(a); check("twice as large, twice as long a line", about(big.red, out.red * 2, 0.08), "\(big) \(out)")
  _ = try s.changeText(a) { var m = try $0.textModel(a); try $0.restyle(&m, nil, .size(60)); try $0.write(a, m) }

  // Joins, dashes, width
  let sharp = look(a).red; _ = try s.change([(a, [.shape(.join(2))])]); let round = look(a).red; check("round corners take less", round < sharp - 2 && round > sharp * 0.8, "\(round) \(sharp)"); _ = try s.change([(a, [.shape(.join(0))])])
  _ = try s.change([(a, [.look(.dash([6, 6]))])]); let dashed = look(a).red; check("dashes", dashed < sharp * 0.75 && dashed > sharp * 0.3, "\(dashed) \(sharp)"); _ = try s.change([(a, [.shape(.dashCap(1))])]); check("round dashes are longer", look(a).red > dashed + 20, "\(look(a).red) \(dashed)"); _ = try s.change([(a, [.look(.dash([]))])])
  check("whole again", about(look(a).red, sharp, 0.001)); _ = try s.change([(a, [.shape(.rough(.widths(Rough.shapes[1].stops)))])]); let lean = look(a).red; check("a width that changes", lean < sharp * 0.8 && lean > 50, "\(lean) \(sharp)"); _ = try s.change([(a, [.shape(.rough(.widths(nil)))])])

  // Overlapping letters, underlines, many words
  let q = try text("ffi WAVE", 300); _ = try s.changeText(q) { var m = try $0.textModel(q); try $0.restyle(&m, nil, .decoration(1)); try $0.write(q, m) }; let bare = look(q); try line(q, 3); check("letters stay whole", about(look(q).black, bare.black), "\(look(q)) \(bare)")
  _ = try s.change([(q, [.paint(.fills, .opacity(0, 0.999))])]); let cut = look(q); _ = try s.change([(q, [.paint(.fills, .opacity(0, 1))])]); check("cut or covered, the same line", about(cut.red, look(q).red, 0.05), "\(cut) \(look(q))")
  let many = try text(String(repeating: "Many words in one text. ", count: 250), 700, 16); try line(many, 1); let t0 = DispatchTime.now().uptimeNanoseconds; let l = s.letterLineForTests(many); print("made the line of 6000 letters in", (DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000, "ms,", l, "parts"); check("few parts", l > 0 && l < 12, "\(l)")

  // A component and its copy
  let host = try { () throws -> Node in var n: Node!; _ = try s.recorded { n = try s.create("FRAME", name: "Card", in: p, frame: CGRect(x: 0, y: 1500, width: 300, height: 120)) }; return n }(), word = try text("CARD", 1600); try line(word); _ = try s.move([word], into: host, at: 0)
  let main = try s.makeComponent([host]).1, (_, made) = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 800, y: 1560)); let inner = made.children.first { $0.p.type == "TEXT" }!, one = look(inner).red
  check("a copy has the line", about(one, look(main.children[0]).red, 0.02), "\(one)"); _ = try s.change([(inner, [.strokeWeight(8)])]); check("and one of its own", look(inner).red > one * 1.6 && about(look(main.children[0]).red, one, 0.02), "\(look(inner).red) \(one)"); _ = try s.change([(inner, [.look(.side(1))])]); check("inside in the copy only", inner.strokeSpot == 1 && main.children[0].strokeSpot == 2)

  // Files
  func file(_ n: Node, _ f: ExportSpec.Format) throws -> Exported { try Painter(s, g.archive).export(n, ExportSpec(f)) }
  let svg = String(decoding: try file(a, .svg).data, as: UTF8.self); check("in an SVG", svg.lowercased().contains("#ff0000") || svg.contains("255") || svg.lowercased().contains("#f00") || svg.contains("red"), String(svg.prefix(300)))
  let small = try { () throws -> CGSize in _ = try s.change([(a, [.strokeWeight(1)])]); return try file(a, .png).size }(); _ = try s.change([(a, [.strokeWeight(10)])]); let wide = try file(a, .png).size; check("a picture has room for it", wide.width >= small.width + 16, "\(wide) \(small)"); _ = try s.change([(a, [.strokeWeight(4)])])
  let red = look(a).red, copy = look(inner).red; try s.export(from: g.archive, to: v); let h = try Engine(v), page = try h.scene.page(0); defer { h.stop() }; h.scene.shown = page
  check("the same when opened again", about(seen(h, page, a.pageFrame.insetBy(dx: -30, dy: -30)).red, red, 0.001) && about(seen(h, page, inner.pageFrame.insetBy(dx: -30, dy: -30)).red, copy, 0.001))
  // Made into shapes
  let (_, shapes) = try s.outlineStroke([a]); check("a shape for each letter, which keeps the line", shapes.count == 1 && shapes[0].isGroup && !shapes[0].children.isEmpty && shapes[0].children.allSatisfy { $0.p.type == "VECTOR" && $0.p.strokes?.isEmpty == false }, "\(shapes.count)"); if let z = shapes.first { check("in the same place", about(look(z).red, red, 0.03), "\(look(z).red) \(red)") }
  print("lettertest: \(ok) checks passed, \(bad) failed"); return withExtendedLifetime(g) { bad == 0 } }
