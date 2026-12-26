import Foundation
import CoreGraphics
import ImageIO
import FigCodec

/// figtool folder svgouttest   SVG files made from layers: gradients that turn or spread as a diamond, blurs of what is behind, words that stay words and strokes that stay strokes.
/// With a second folder the files are left there, each with the picture Fugma draws, to look at them in a browser.
func svgOutTest(_ dir: URL, keep: URL?) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () throws -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL \(w) \((try? more()) ?? "")") } }
  let u = dir.appendingPathComponent("svgout.fig"); try Blank.write(to: u); defer { try? FileManager.default.removeItem(at: u) }; let g = try Engine(u), s = g.scene, p = try s.page(0); s.shown = p; defer { g.stop() }
  func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
  func dots(_ n: Node) throws -> (w: Int, h: Int, b: [UInt8]) { let d = try g.painter.export(n, ExportSpec(.png, .times(2))).data, i = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(d as CFData, nil)!, 0, nil)!; var b = [UInt8](repeating: 0, count: i.width * i.height * 4)
    b.withUnsafeMutableBytes { q in let c = CGContext(data: q.baseAddress, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; c.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)) }; return (i.width, i.height, b) }
  /// The share of dots that look different.
  func apart(_ a: Node, _ b: Node, _ by: Int = 24) throws -> Double { let x = try dots(a), y = try dots(b); guard x.w == y.w, x.h == y.h else { return 1 }; var n = 0; for i in stride(from: 0, to: x.b.count, by: 4) where (0..<4).contains(where: { abs(Int(x.b[i + $0]) - Int(y.b[i + $0])) > by }) { n += 1 }; return Double(n) / Double(x.b.count / 4) }
  func code(_ n: Node, _ f: (inout ExportSpec) -> Void = { _ in }) throws -> (String, Exported) { var e = ExportSpec(.svg); f(&e); let x = try g.painter.export(n, e); return (String(decoding: x.data, as: UTF8.self), x) }
  func save(_ n: Node, _ name: String, _ c: String) throws { guard let keep else { return }; try Data(c.utf8).write(to: keep.appendingPathComponent(name + ".svg")); try g.painter.export(n, ExportSpec(.png, .times(2))).data.write(to: keep.appendingPathComponent(name + ".png")) }
  func back(_ c: String, _ y: CGFloat) throws -> (Node, SVGDrawing) { let d = try SVGDrawing(c); return (try s.place(d, at: CGPoint(x: 3000, y: y), in: p, g.archive).1, d) }
  func all(_ n: Node) -> [Node] { [n] + n.children.flatMap(all) }
  func box(_ n: String, _ f: CGRect, in h: Node, _ t: String = "ROUNDED_RECTANGLE", _ e: [Edit] = []) throws -> Node { var k: Node!; _ = try s.recorded { k = try s.create(t, name: n, in: h, frame: f); for x in e { try s.edit(k, x) } }; return k }

  // Colors that turn, or spread as a diamond, in shapes that are stretched, turned and have round corners, and with colors that let light through.
  let art = try box("Art", r(0, 0, 320, 220), in: p, "FRAME", [.paint(.fills, .color(0, [1, 1, 1]))]); let stops: [([CGFloat], CGFloat)] = [([1, 0.2, 0.1, 1], 0), ([1, 0.8, 0, 1], 0.35), ([0.1, 0.4, 0.9, 0.5], 0.8), ([0.1, 0.7, 0.3, 1], 1)]
  for (k, f) in [(3, r(20, 20, 120, 80)), (4, r(180, 20, 120, 80)), (3, r(20, 120, 80, 80)), (4, r(200, 120, 80, 80))].enumerated() { let n = try box("Shape \(k)", f.1, in: art, k == 2 ? "ELLIPSE" : "ROUNDED_RECTANGLE", [.paint(.fills, .kind(0, f.0)), .paint(.fills, .stops(0, stops))]); if k < 2 { _ = try s.edit(n, .radius(16)) }
    if k == 3 { _ = try s.change([(n, [.transform(CGAffineTransform(rotationAngle: 0.4).concatenating(CGAffineTransform(translationX: 220, y: 115)))])]) } }
  let (a, ax) = try code(art); check("no pictures in it", !a.contains("<image") && ax.pictures.isEmpty, "\(ax.pictures)"); check("two that turn, two diamonds", a.components(separatedBy: "conic-gradient(from 90deg").count == 3 && a.components(separatedBy: "linear-gradient(to bottom right").count == 3); try save(art, "gradients", a)
  let (an, ad) = try back(a, 0); check("nothing left out when it is read", ad.skipped.isEmpty, "\(ad.skipped)"); check("the same kinds again", all(an).flatMap { $0.p.fills ?? [] }.map(\.type).filter { $0 > 2 }.sorted() == [3, 3, 4, 4], "\(all(an).flatMap { $0.p.fills ?? [] }.map(\.type))"); check("and the same picture", try apart(art, an) < 0.012, "\(try apart(art, an))")

  // A blur of what is behind, also on the layer the file is made from, where nothing is behind it yet.
  let glass = try box("Glass", r(0, 300, 200, 140), in: p, "FRAME", [.paint(.fills, .color(0, [1, 1, 1]))]); for k in 0..<6 { _ = try box("Bar \(k)", r(CGFloat(k) * 34, 0, 17, 140), in: glass, "ROUNDED_RECTANGLE", [.paint(.fills, .color(0, [0.9, 0.2, 0.2]))]) }
  let pane = try box("Pane", r(40, 30, 120, 80), in: glass, "ROUNDED_RECTANGLE", [.radius(20), .paint(.fills, .color(0, [1, 1, 1])), .paint(.fills, .opacity(0, 0.3)), .effect(.add(3)), .effect(.radius(0, 12))]); let (b, bx) = try code(glass); try save(glass, "blur", b)
  check("a blur, not a picture", b.contains("backdrop-filter:blur(6px)") && !b.contains("<image") && bx.pictures.isEmpty, "\(bx.pictures)"); check("its shape is on the piece itself", b.contains("clip-path:url(#behind")); let (bn, bd) = try back(b, 300), read = all(bn).flatMap { $0.p.effects ?? [] }; check("read as a blur again", bd.skipped.isEmpty && read.count == 1 && read[0].type == 3 && abs(read[0].radius - 12) < 0.01, "\(bd.skipped) \(read.map { "\($0.type) \($0.radius)" })"); check("and the same picture", try apart(glass, bn) < 0.01, "\(try apart(glass, bn))")
  check("alone it has its blur too", try code(pane).0.contains("backdrop-filter:blur(6px)")); _ = try s.change([(pane, [.paint(.fills, .opacity(0, 1))])]); check("nothing to blur behind a full color", try !code(glass).0.contains("backdrop-filter"))
  // The quarters of a turned diamond share dots along their edges. With colors that let light through no line shows there.
  let gem = try box("Gem", r(400, 0, 100, 100), in: p, "FRAME", [.paint(.fills, .color(0, [1, 1, 1]))]), even: [([CGFloat], CGFloat)] = [([0, 0, 0, 0.4], 0), ([0, 0, 0, 0.4], 1)], one = try box("One", r(0, 0, 60, 60), in: gem, "ROUNDED_RECTANGLE", [.paint(.fills, .kind(0, 4)), .paint(.fills, .stops(0, even))]); _ = try s.change([(one, [.transform(CGAffineTransform(rotationAngle: 0.4).concatenating(CGAffineTransform(translationX: 32, y: 10)))])])
  let q = try dots(gem), tones = Set((60..<140).flatMap { y in (60..<140).map { x in Int(q.b[(y * q.w + x) * 4]) } }); check("no lines between the quarters of a diamond", tones.max()! - tones.min()! <= 2, "\(tones.sorted())")
  check("in a PDF they are pictures still", try g.painter.export(art, ExportSpec(.pdf)).pictures["angular gradient"] == 2)

  // Words that stay words.
  let page = try box("Words", r(0, 500, 300, 160), in: p, "FRAME", [.paint(.fills, .color(0, [1, 1, 1]))]); var m = TextModel(); m.base.size = 20; m.autoSize = 2; m.box = CGSize(width: 220, height: 20); m.replace(0..<0, with: "Fast & <simple> words that go over lines", style: 0); let text = try s.createText(m, in: page, at: CGPoint(x: 20, y: 20))
  _ = try s.changeText(text) { var q = try $0.textModel(text); try $0.restyle(&q, 0..<4, .font("Inter", "Bold")); try $0.restyle(&q, 7..<15, .color([0.8, 0.1, 0.2, 1])); try $0.restyle(&q, 0..<4, .textCase(1)); try $0.write(text, q) }
  let (drawn, _) = try code(page); check("shapes unless asked otherwise", !drawn.contains("<text")); let (w, wx) = try code(page) { $0.outline = false }; try save(page, "words", w); let lines = Set((text.p.glyphs ?? []).map { ($0.position.y * 100).rounded() }).count
  check("words in the file", w.contains(">FAST</tspan>") && w.contains("&amp;") && w.contains("&lt;simple&gt;") && wx.different.isEmpty, "\(wx.different)\n" + w); check("bold is bold, color is color", w.contains("font-weight=\"700\"") && w.contains("fill=\"#CC1A33\"") && w.contains("font-family=\"Inter\" font-size=\"20\""), w); check("every line where it is", lines > 1 && Set(w.components(separatedBy: " y=\"").dropFirst().compactMap { Double($0.prefix { $0 != "\"" }) }.map { ($0 * 100).rounded() }).isSuperset(of: Set((text.p.glyphs ?? []).map { (Double($0.position.y) * 1000).rounded() / 1000 }.map { ($0 * 100).rounded() })), w)
  let (wn, wd) = try back(w, 500); check("read as words again", wd.skipped.isEmpty && all(wn).filter { $0.p.type == "TEXT" }.compactMap(\.p.text).joined(separator: " ").contains("FAST"), "\(all(wn).compactMap(\.p.text))"); check("where they were", try apart(page, wn, 60) < 0.03, "\(try apart(page, wn, 60))")
  _ = try s.changeTexts([text]) { _ in .list(1) }; let (l, lx) = try code(page) { $0.outline = false }; check("a list keeps its shapes, and it is said", !l.contains("<text") && lx.different["text kept as shapes"] == 1, "\(lx.different)")

  // Strokes that stay strokes.
  let edges = try box("Edges", r(0, 700, 300, 120), in: p, "FRAME", [.paint(.fills, .color(0, [1, 1, 1]))]); for (k, side) in [1, 2, 0].enumerated() { _ = try s.change([(try box("Edge \(k)", r(20 + CGFloat(k) * 95, 25, 70, 70), in: edges, k == 1 ? "STAR" : k == 0 ? "ELLIPSE" : "ROUNDED_RECTANGLE", [.paint(.fills, .color(0, [0.9, 0.95, 1])), .paint(.strokes, .add), .paint(.strokes, .color(0, [0.1, 0.2, 0.7])), .strokeWeight(6), .look(.side(side))]), [])]) }
  let (e0, _) = try code(edges), (e, _) = try code(edges) { $0.simple = false }; try save(edges, "strokes", e); check("plain shapes unless asked otherwise", !e0.contains("<mask") && !e0.contains("stroke-width")); check("two strokes, twice as wide, with a mask each", e.components(separatedBy: "stroke-width=\"12\"").count == 3 && e.components(separatedBy: "<mask ").count == 3, e)
  let (en, ed) = try back(e, 700); check("the same picture again", try ed.skipped.isEmpty && apart(edges, en, 40) < 0.012, "\(ed.skipped) \(try apart(edges, en, 40))")

  // In the file the settings stand as in real ones, and only what was switched differs.
  func kept() throws -> [String: String] { try s.exportFieldsForTests(edges) }; _ = try s.keep(exports: [ExportSpec(.svg)], on: [edges]); let plain = try kept(); check("as in real files", plain["svgOutlineText"] == "1" && plain["svgForceStrokeMasks"] == "0", "\(plain)")
  var other = ExportSpec(.svg); other.outline = false; _ = try s.keep(exports: [other], on: [edges]); var now = try kept(); check("one switched", now["svgOutlineText"] == "0" && now["svgForceStrokeMasks"] == "0" && now.filter { plain[$0.key] != $0.value }.keys.sorted() == ["svgOutlineText"], "\(now)"); other.simple = false; _ = try s.keep(exports: [other], on: [edges]); now = try kept(); check("both", now["svgOutlineText"] == "0" && now["svgForceStrokeMasks"] == "1"); check("and read again", s.exports(edges) == [other])

  // A color beyond sRGB, as it is written for Display P3.
  let far = try SVGDrawing("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"><rect width=\"10\" height=\"10\" style=\"fill:#FF0000;fill:color(display-p3 0.9 0.3 0.2)\"/></svg>").pieces.first?.fill ?? []; check("Display P3 is read, not black", far.count == 4 && far[0] > 0.9 && far[1] > 0.15 && far[1] < 0.35, "\(far)")
  print("svgouttest: \(ok) checks passed, \(bad) failed"); return bad == 0 }

/// figtool file svgoutsurvey [most]   the top layers of a real design as SVG, plain and with words and strokes kept: whether each file can be read, and what had to be drawn another way. Numbers only.
func svgOutSurvey(_ u: URL, most: Int) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); let g = try Engine(u), s = g.scene; defer { g.stop() }; var n = 0, broken = 0, failed: [String: Int] = [:], pictures = [[String: Int](), [:]], different = [[String: Int](), [:]], count = ["foreignObject": 0, "<text ": 0, "<mask ": 0], slow = 0.0
  for i in s.pages.indices { s.trim(); let p = try s.page(i); s.shown = p; for k in p.children.flatMap({ $0.p.type == "SECTION" ? $0.children : [$0] }).prefix(most) where k.p.visible != false && (k.p.size?.width ?? 0) * (k.p.size?.height ?? 0) < 6_000_000 { try autoreleasepool {
    for (w, off) in [false, true].enumerated() { var e = ExportSpec(.svg); e.outline = !off; e.simple = !off; let t = Date()
      do { let x = try g.painter.export(k, e); n += 1; let took = Date().timeIntervalSince(t); slow = max(slow, took); if took > 3 { print("  slow: #\(k.index) page \(i), \(Int(took)) s, \(x.data.count / 1000) KB, \(x.pictures)") }; let q = XMLParser(data: x.data); if !q.parse() { broken += 1; if broken < 6 { print("FAIL #\(k.index) page \(i): \(q.parserError.map { "\($0)" } ?? "")") } }
        pictures[w].merge(x.pictures, uniquingKeysWith: +); different[w].merge(x.different, uniquingKeysWith: +); if off { let c = String(decoding: x.data, as: UTF8.self); for m in count.keys { count[m]! += c.components(separatedBy: m == "foreignObject" ? "<foreignObject" : m).count - 1 } }
      } catch let e as ExportProblem { failed[e.message, default: 0] += 1 } } } } }
  print("\(n) files, \(broken) can't be read, refused \(failed)"); print("as pictures: \(pictures[0]) / with words and strokes kept: \(pictures[1])"); print("drawn differently: \(different[0]) / \(different[1])"); print("in the second kind: \(count), slowest \(Int(slow * 1000)) ms"); return broken == 0 }
