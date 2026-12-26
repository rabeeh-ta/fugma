import Foundation
import CoreGraphics
import ImageIO
import PDFKit
import FigCodec

/// figtool folder exportstest : pictures and PDF files made from layers and pages: how large they are, what they say about their size, what is in them and what their files are called.
/// https://help.figma.com/hc/en-us/articles/13402894554519 and https://help.figma.com/hc/en-us/articles/360040028114
func exportsTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () throws -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL \(w) \((try? more()) ?? "")") } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("exports.fig"); defer { try? fm.removeItem(at: u) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p; let pen = g.painter
  func box(_ name: String, _ r: CGRect, _ c: [CGFloat], in home: Node? = nil, _ type: String = "ROUNDED_RECTANGLE") throws -> Node { var n: Node!; _ = try s.recorded { n = try s.create(type, name: name, in: home ?? p, frame: r); _ = try s.change([(n, [.fill(c)])]) }; return n }
  func word(_ t: String, _ at: CGPoint, _ z: CGFloat = 16) throws -> Node { var m = TextModel(), n: Node!; m.base.size = z; m.autoSize = 1; m.replace(0..<0, with: t, style: 0); _ = try s.recorded { n = try s.createText(m, in: p, at: at) }; return n }
  /// Width, height and dots per inch as the file itself says, and its color at a point.
  func seen(_ d: Data) -> (w: Int, h: Int, dpi: Double, at: (Int, Int) -> [Int]) {
    let q = CGImageSourceCreateWithData(d as CFData, nil)!, i = CGImageSourceCreateImageAtIndex(q, 0, nil)!, k = CGImageSourceCopyPropertiesAtIndex(q, 0, nil) as! [CFString: Any], w = i.width, h = i.height; var b = [UInt8](repeating: 0, count: w * h * 4)
    b.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h)) }
    return (w, h, (k[kCGImagePropertyDPIWidth] as? Double) ?? 0, { x, y in (0..<4).map { Int(b[(y * w + x) * 4 + $0]) } }) }
  func made(_ n: Node, _ f: ExportSpec.Format, _ z: String) throws -> (w: Int, h: Int, dpi: Double, at: (Int, Int) -> [Int]) { seen(try pen.export(n, ExportSpec(f, ExportSpec.Size(z)!)).data) }

  // Sizes
  let a = try box("Icon/Small/Default", CGRect(x: 10, y: 20, width: 300, height: 100), [1, 0, 0])
  for (z, w, h, dpi) in [("0.5x", 150, 50, 36.0), ("0.75x", 225, 75, 54), ("1x", 300, 100, 72), ("1.1x", 330, 110, 79.2), ("1.5x", 450, 150, 108), ("2x", 600, 200, 144), ("3x", 900, 300, 216), ("4x", 1200, 400, 288), ("512w", 512, 171, 72), ("512h", 1536, 512, 72), ("77w", 77, 26, 72), ("3", 900, 300, 216)] {
    for f in [ExportSpec.Format.png, .jpg] { let q = try made(a, f, z), m = pen.measure(a, ExportSpec(f, ExportSpec.Size(z)!)); check("\(f.rawValue) at \(z)", q.w == w && q.h == h, "\(q.w)x\(q.h)"); check("\(f.rawValue) at \(z): the panel says the same", Int(m.width) == q.w && Int(m.height) == q.h, "\(m) \(q.w)x\(q.h)"); check("\(f.rawValue) at \(z): dots per inch", abs(q.dpi - dpi) < 1, "\(q.dpi)")
      let e = q.at(q.w - 1, h * 3 == w ? q.h - 1 : q.h - 2), c = q.at(0, 0); check("\(f.rawValue) at \(z): full to the edges", c[0] > 250 && c[3] == 255 && e[0] > 200 && e[1] < 60, "\(c) \(e)") } }
  // Every width from 1 to 200 gives exactly that many pixels.
  let odd = try box("Odd", CGRect(x: 400, y: 20, width: 37, height: 23), [0, 0, 1]); var off: [Int] = []; for w in 1...200 where try made(odd, .png, "\(w)w").w != w { off.append(w) }; check("each width as asked", off.isEmpty, "\(off)")
  off = []; for w in 1...200 where try made(odd, .png, "\(w)h").h != w { off.append(w) }; check("each height as asked", off.isEmpty, "\(off)")
  off = []; for k in 1...80 { let z = CGFloat(k) / 20, q = seen(try pen.export(odd, ExportSpec(.png, .times(z))).data), m = pen.measure(odd, ExportSpec(.png, .times(z))); if q.w != Int(m.width) || q.h != Int(m.height) { off.append(k) } }; check("the panel says every scale right", off.isEmpty, "\(off)")

  off = []; for k in 1...80 { var x = ExportSpec(.png, .times(CGFloat(k) / 20)); x.alone = false; let q = seen(try pen.export(odd, x).data), m = pen.measure(odd, x); if q.w != Int(m.width) || q.h != Int(m.height) { off.append(k) } }; check("also with the layers that overlap", off.isEmpty, "\(off)")

  // What a picture holds
  let f = try box("Card", CGRect(x: 0, y: 200, width: 100, height: 80), [0, 1, 0], "FRAME"), in1 = try box("Inside", CGRect(x: 80, y: 60, width: 60, height: 60), [0, 0, 1], in: f); _ = try s.recorded { try s.setClip(f, true) }; check("cut off at the frame", try made(f, .png, "1x").w == 100)
  _ = try s.recorded { try s.setClip(f, false) }; let open = try made(f, .png, "1x"); check("what stands out of a frame counts", open.w == 140 && open.h == 120 && open.at(139, 119) == [0, 0, 255, 255] && open.at(130, 10)[3] == 0, "\(open.w)x\(open.h)"); let white = try made(f, .jpg, "1x").at(130, 10); check("nothing is see-through in a JPG", white[3] == 255 && white[0] > 250 && white[1] > 250, "\(white)")
  _ = try s.show(fills: false, inExportsOf: [f]); let bare = try made(f, .png, "1x"); check("without the frame's fill", bare.at(10, 10)[3] == 0 && bare.at(139, 119)[2] == 255, "\(bare.at(10, 10))"); _ = try s.show(fills: true, inExportsOf: [f]); _ = in1
  let over = try box("Over", CGRect(x: 0, y: 200, width: 20, height: 20), [1, 0, 0]); check("layers over it are left out", try made(f, .png, "1x").at(5, 5) == [0, 255, 0, 255]); var with = ExportSpec(.png, .times(1)); with.alone = false; check("or not", seen(try pen.export(f, with).data).at(5, 5) == [255, 0, 0, 255]); _ = try s.delete([over])
  let line = try box("Line", CGRect(x: 0, y: 400, width: 50, height: 50), [1, 1, 1]); _ = try s.change([(line, [.paint(.strokes, .add), .strokeWeight(6), .look(.side(2))])]); check("a stroke outside makes it larger", try made(line, .png, "1x").w == 62); _ = try s.change([(line, [.look(.side(1))])]); check("one inside doesn't", try made(line, .png, "1x").w == 50)
  let sunk = try box("Shadow", CGRect(x: 0, y: 500, width: 50, height: 50), [1, 1, 1]); _ = try s.change([(sunk, [.effect(.add(1))])]); let e = sunk.p.effects![0], sh = try made(sunk, .png, "1x"); check("a shadow too", sh.w == 50 + Int(2 * (e.radius + e.spread)) && sh.h >= sh.w, "\(sh.w)x\(sh.h)")

  // Words
  let t = try word("Hello, words", CGPoint(x: 0, y: 700)); var whole = ExportSpec(.png, .times(1)); whole.box = true; let z = t.p.size!, big = seen(try pen.export(t, whole).data), tight = try made(t, .png, "1x")
  check("with its box", big.w == Int(z.width.rounded(.up)) && big.h == Int(z.height.rounded(.up)), "\(big.w)x\(big.h) \(z)"); check("only its letters", tight.h < big.h && tight.w <= big.w, "\(tight.w)x\(tight.h)")

  // PDF files
  func pdf(_ n: Node, _ x: ExportSpec) throws -> (CGSize, Int, String) { let d = try pen.export(n, x).data, q = PDFDocument(data: d)!; return (q.page(at: 0)!.bounds(for: .mediaBox).size, q.pageCount, q.string ?? "") }
  let one = try pdf(a, ExportSpec(.pdf, .times(3))); check("a PDF always has the size of the design", one.0 == CGSize(width: 300, height: 100) && one.1 == 1, "\(one)")
  let said = try pdf(t, ExportSpec(.pdf)); check("words can be selected in a PDF", said.2.contains("Hello") && said.2.contains("words"), said.2.debugDescription)

  func drawn(_ n: Node) throws -> [UInt8] { let d = try pen.export(n, ExportSpec(.pdf)).data, q = CGPDFDocument(CGDataProvider(data: d as CFData)!)!.page(at: 1)!, r = q.getBoxRect(.mediaBox), w = Int(r.width * 2), h = Int(r.height * 2); var b = [UInt8](repeating: 0, count: w * h * 4)
    b.withUnsafeMutableBytes { let c = CGContext(data: $0.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h)); c.scaleBy(x: 2, y: 2); c.drawPDFPage(q) }; return b }
  _ = try s.changeText(t) { s in var m = try s.textModel(t); try s.restyle(&m, nil, .color([1, 0, 0, 1])); try s.write(t, m) }; let red = try drawn(t); check("nobody sees them", stride(from: 0, to: red.count, by: 4).allSatisfy { red[$0] > 240 } && stride(from: 0, to: red.count, by: 4).contains { red[$0 + 1] < 60 })
  let para = try word("First line of this text\nand a second one", CGPoint(x: 0, y: 760)); _ = try s.changeText(para) { s in var m = try s.textModel(para); try s.restyle(&m, 0..<5, .size(30)); try s.restyle(&m, nil, .textCase(1)); try s.write(para, m) }
  let lines = try pdf(para, ExportSpec(.pdf)).2.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }; check("line by line, as they show", lines.joined(separator: " ").split(separator: " ") == ["FIRST", "LINE", "OF", "THIS", "TEXT", "AND", "A", "SECOND", "ONE"], "\(lines)")
  // Where a word is marked is where it stands.
  var boxed = ExportSpec(.pdf); boxed.box = true; let d = PDFDocument(data: try pen.export(para, boxed).data)!, hit = d.findString("SECOND", withOptions: []).first, at = hit?.bounds(for: d.page(at: 0)!) ?? .null, m = TextLayout(try s.textModel(para))!, l = m.caret(30).minX, r2 = m.caret(36).minX
  check("marked where it stands", abs(at.minX - l) < 4 && abs(at.maxX - r2) < 4, "\(at) \(l) \(r2)")
  let short = try word("A long text that is cut off after some words", CGPoint(x: 0, y: 840)); _ = try s.changeText(short) { s in var m = try s.textModel(short); try s.restyle(&m, nil, .autoSize(2)); try s.restyle(&m, nil, .truncate(true)); try s.restyle(&m, nil, .maxLines(1)); try s.write(short, m) }; _ = try s.change([(short, [.resize(CGSize(width: 120, height: short.p.size!.height))])])
  let brief = try pdf(short, ExportSpec(.pdf)).2; check("what is cut off stays out", brief.contains("A long") && !brief.contains("words"), brief.debugDescription)

  // A page
  let all = try made(p, .png, "1x"), r = p.children.reduce(CGRect.null) { $0.union($1.pageFrame) }; check("a page holds everything on it", all.w >= Int(r.width) && all.h >= Int(r.height), "\(all.w)x\(all.h) \(r)"); check("a page in a PDF", try pdf(p, ExportSpec(.pdf)).0.width >= r.width)

  // Names
  func file(_ n: String, _ tail: String = "") -> String { let q = ExportSpec.path(n, tail); return (q.folders + [q.file]).joined(separator: " > ") }
  check("a slash makes folders", file("button/pill/default") == "button > pill > default"); check("the suffix right behind the name", file("HomePage", "draft") == "HomePagedraft" && file("a/b", "@2x") == "a > b@2x"); check("empty parts are left out", file("a//b/") == "a > b" && file(" a / b ") == "a > b", file(" a / b "))
  check("no way out of the folder", file("../../x") == "x" && file("/etc/x") == "etc > x" && file("..") == "Layer"); check("no hidden files", file(".x") == "Layer.x"); check("letters a Mac can't have", file("a:b") == "a-b" && file("a\nb") == "a-b")

  print("exportstest: \(ok) checks passed, \(bad) failed"); return bad == 0
}
