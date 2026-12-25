import Foundation
import CoreGraphics
import ImageIO
import FigCodec

/// A moving picture of plain colors, one after the other. `rounds` nil says nothing about how often it plays.
func makeGif(_ colors: [[CGFloat]], _ delays: [Double], _ size: CGSize, rounds: Int?) -> Data {
  let out = NSMutableData(), d = CGImageDestinationCreateWithData(out, "com.compuserve.gif" as CFString, colors.count, nil)!; if let rounds { CGImageDestinationSetProperties(d, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: rounds]] as CFDictionary) }
  for (c, t) in Swift.zip(colors, delays) { let x = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    x.setFillColor(red: c[0], green: c[1], blue: c[2], alpha: 1); x.fill(CGRect(origin: .zero, size: size)); CGImageDestinationAddImage(d, x.makeImage()!, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: t]] as CFDictionary) }
  CGImageDestinationFinalize(d); return out as Data }

/// figtool folder giftest : GIFs that a file brings along: how they go, the still on the canvas, one picture after the other in the player, what can and can't be done with them, and that their bytes stay.
func gifTest(_ dir: URL) throws -> Bool {
  let x = try PaintLab(dir, "gif"), s = x.s, colors: [[CGFloat]] = [[1, 0, 0], [0, 1, 0], [0, 0, 1], [1, 1, 1]], gif = makeGif(colors, [0.1, 0.2, 0.3, 0.05], CGSize(width: 80, height: 60), rounds: 0)
  func near(_ a: Double?, _ b: Double) -> Bool { a.map { abs($0 - b) < 0.0015 } ?? false }
  func look(_ n: Node) -> String { (n.p.fills ?? []).map { "\($0.type) \($0.scaleMode) \(String(format: "%.2f", $0.opacity)) \($0.image?.prefix(6) ?? "-") \($0.gif.map { "\($0.hash.prefix(6)) \($0.frame)" } ?? "still")" }.joined(separator: ", ") }

  // MARK: How it goes
  let t = GifTime(delays: [0.1, 0.2, 0.3], rounds: 0); x.check("ends", Swift.zip(t.ends, [0.1, 0.3, 0.6]).allSatisfy { near($0, $1) }); x.check("the first", t.at(0).frame == 0 && near(t.at(0).next, 0.1)); x.check("the second", t.at(0.1).frame == 1 && t.at(0.299).frame == 1 && near(t.at(0.15).next, 0.3))
  x.check("round again", t.at(0.61).frame == 0 && near(t.at(0.61).next, 0.7) && t.at(6.05).frame == 0 && t.at(6000.45).frame == 2); x.check("before the start", t.at(-3).frame == 0)
  let two = GifTime(delays: [0.1, 0.1], rounds: 2); x.check("twice, then it stays", two.at(0.25).frame == 0 && two.at(0.35).frame == 1 && two.at(0.35).next == nil && two.at(9).frame == 1 && two.at(9).next == nil)
  x.check("no time means a tenth", near(GifTime(delays: [0, 0.01, 0.02], rounds: 0).length, 0.22)); x.check("one picture never moves", GifTime(delays: [0.1], rounds: 0).at(5).next == nil && GifTime(delays: [], rounds: 0).at(1).frame == 0)
  let r = GifTime(gif); x.check("read from its bytes", r?.ends.count == 4 && near(r?.length, 0.65) && r?.rounds == 0, "\(String(describing: r))"); x.check("no GIF", GifTime(Data([1, 2, 3])) == nil && GifTime(Data()) == nil && GifTime(Data([0x47, 0x49, 0x46, 0x38, 0x39])) == nil)
  x.check("without a number of rounds it plays once", GifTime(makeGif(Array(colors.prefix(2)), [0.1, 0.1], CGSize(width: 8, height: 8), rounds: nil))?.rounds == 1)

  // MARK: On the canvas
  let a = try x.box(CGRect(x: 0, y: 0, width: 80, height: 60), [1, 1, 1]), b = try x.box(CGRect(x: 100, y: 0, width: 80, height: 60), [1, 1, 1]), plain = try x.box(CGRect(x: 200, y: 0, width: 80, height: 60), [0.5, 0.5, 0.5]); x.check("a design without GIFs", !s.hasGifs && !a.p.fills![0].isGif)
  _ = try s.checkGif(a, .fills, 0, gif, x.g.archive); _ = try s.checkGif(b, .fills, 0, gif, frame: 2, still: false, x.g.archive); x.check("known as a GIF", a.p.fills![0].isGif && b.p.fills![0].isGif && s.hasGifs, look(a))
  func color(_ n: Node, _ e: Engine? = nil, _ p: Node? = nil) -> [Int] { let f = n.pageFrame; return x.shot(CGRect(x: f.minX, y: f.minY, width: f.width, height: f.height), 1, e, p).at(40, 30) }
  func close(_ c: [Int], _ to: [CGFloat]) -> Bool { Swift.zip(c, to).allSatisfy { abs(Double($0) - Double($1 * 255)) < 4 } }
  x.check("the still", close(color(a), colors[0]), "\(color(a))"); x.check("without one, the chosen picture", close(color(b), colors[2]), "\(color(b))")

  // MARK: One picture after the other
  let g = a.p.fills![0].gif!; x.check("its time", x.g.time(of: g) == r)
  for k in [1, 2, 3, 0, 9] { x.check("picture \(k)", x.g.sync { x.g.show(a) { _ in k } } && close(color(a), colors[min(k, 3)]), "\(color(a))") }; x.check("the same one again is no change", !x.g.sync { x.g.show(a) { _ in 9 } } && !x.g.sync { x.g.show(plain) { _ in 1 } } && !x.g.sync { x.g.show(a) { _ in nil } })
  _ = try s.change([(a, [.look(.picture(.fills, 0, .mode(1)))])]); x.check("showing pictures changes nothing in the design", close(color(a), colors[0]) && a.p.fills![0].isGif, look(a))

  // MARK: What can be done with it
  x.refused("adjusting") { _ = try s.change([(a, [.look(.picture(.fills, 0, .adjust(4, 0.5)))])]) }
  for (w, e) in [("fill mode", Edit.look(.picture(.fills, 0, .mode(3)))), ("turned", .look(.picture(.fills, 0, .turn))), ("opacity", .paint(.fills, .opacity(0, 0.4))), ("hidden", .paint(.fills, .visible(0, false)))] { try x.whole(w, a, { look($0) + " \($0.p.fills![0].visible)" }) { try s.change([(a, [e])]) }; x.check(w + ": still a GIF", a.p.fills![0].gif?.hash == g.hash, look(a)) }
  let (_, more) = try s.duplicate([b], by: CGPoint(x: 0, y: 100)); x.check("a copy moves too", more[0].p.fills![0].gif?.hash == g.hash)
  let photo = try Photo(gif, name: "Placed"); x.check("a GIF that is placed keeps only its first picture, and says so", photo.stopped && photo.size == CGSize(width: 80, height: 60)); x.check("a GIF of one picture loses nothing", try !Photo(makeGif([[1, 0, 0]], [0.1], CGSize(width: 9, height: 9), rounds: 0), name: "One").stopped && !Photo(photo.data, name: "PNG").stopped)
  let c = more[0]; try x.whole("another picture in its place", c, look) { try s.fill([c], with: photo, .fills, at: 0, x.g.archive) }; x.check("is a still one", !c.p.fills![0].isGif && c.p.fills![0].image == photo.hash, look(c))

  // MARK: Files made from it
  let still = try x.box(CGRect(x: 300, y: 0, width: 80, height: 60), [1, 1, 1]); _ = try s.checkGif(still, .fills, 0, gif, x.g.archive)
  for (n, k, w) in [(still, 0, "the still"), (b, 2, "the chosen picture")] {
    for (f, kind) in [(ExportSpec.Format.png, "PNG"), (.jpg, "JPG")] { let d = try x.g.painter.export(n, ExportSpec(f)).data, im = CGImageSourceCreateWithData(d as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }; x.check("\(kind) shows \(w)", im.map { close(PaintLab.dots($0, 40, 30), colors[k]) } == true) }
    for (f, kind) in [(ExportSpec.Format.svg, "SVG"), (.pdf, "PDF")] { let e = try x.g.painter.export(n, ExportSpec(f)); let im: CGImage? = f == .pdf ? PaintLab.page(e.data) : PaintLab.held(e.data); x.check("\(kind) shows \(w)", im.map { close(PaintLab.dots($0, $0.width / 2, $0.height / 2), colors[k]) } == true, "\(e.data.count) bytes") } }

  // MARK: Its bytes stay
  let hash = g.hash; try x.again { e, p in let l = p.children.filter { $0.p.fills?.first?.isGif == true }; x.check("saved and opened again", l.count == 3 && Set(l.compactMap { $0.p.fills?.first?.gif?.hash }) == [hash]); x.check("byte for byte", try e.archive.view("images/" + hash) == gif)
    if let n = l.first(where: { $0.p.fills![0].image == nil }) { x.check("the chosen picture too", close(color(n, e, p), colors[2]), "\(color(n, e, p))"); x.check("its time again", e.time(of: n.p.fills![0].gif!) == r) } }
  let other = dir.appendingPathComponent("gif-other.fig"); try Blank.write(to: other); let h = try Engine(other), q = try h.scene.page(0); h.scene.shown = q; let (_, l) = try h.scene.paste(s.parcel(s.copied([b]), x.g.archive), into: q, above: nil, h.archive) { $0 }
  x.check("into another file it goes with its bytes", l[0].p.fills![0].gif?.hash == hash && h.archive.has("images/" + hash) && close(color(l[0], h, q), colors[2]), look(l[0])); h.stop(); try? FileManager.default.removeItem(at: other)

  // MARK: Fast enough
  let long = makeGif((0..<60).map { [CGFloat($0) / 60, 0.3, 0.6] }, Array(repeating: 0.04, count: 60), CGSize(width: 640, height: 360), rounds: 0), v = try x.box(CGRect(x: 0, y: 400, width: 640, height: 360), [1, 1, 1]); _ = try s.checkGif(v, .fills, 0, long, x.g.archive); var most = 0.0, all = 0.0
  for k in 0..<60 { let t0 = Date(); _ = x.g.sync { x.g.show(v) { _ in k } }; _ = x.shot(v.pageFrame, 1); let o = Date().timeIntervalSince(t0) * 1000; most = max(most, o); all += o }; print(String(format: "GIF of 640 × 360: %.1f ms for each picture, %.1f at most", all / 60, most)); x.check("sixty pictures in a row", all / 60 < 60, "\(all / 60)")
  return x.done("giftest") }

extension PaintLab {
  /// One point of a picture, from its left top.
  static func dots(_ im: CGImage, _ x: Int, _ y: Int) -> [Int] {
    var d = [UInt8](repeating: 0, count: 4); d.withUnsafeMutableBytes { b in guard let c = CGContext(data: b.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
      c.interpolationQuality = .none; c.draw(im, in: CGRect(x: -x, y: y + 1 - im.height, width: im.width, height: im.height)) }; return d.prefix(3).map(Int.init) }
  /// The first page of a PDF.
  static func page(_ d: Data) -> CGImage? {
    guard let p = CGDataProvider(data: d as CFData).flatMap({ CGPDFDocument($0) })?.page(at: 1) else { return nil }; let r = p.getBoxRect(.mediaBox)
    guard let c = CGContext(data: nil, width: Int(r.width), height: Int(r.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }; c.drawPDFPage(p); return c.makeImage() }
  /// The first picture that stands in an SVG.
  static func held(_ d: Data) -> CGImage? {
    let s = String(decoding: d, as: UTF8.self); guard let a = s.range(of: ";base64,"), let z = s[a.upperBound...].firstIndex(of: "\""), let b = Data(base64Encoded: String(s[a.upperBound..<z])) else { return nil }
    return CGImageSourceCreateWithData(b as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) } }
}
