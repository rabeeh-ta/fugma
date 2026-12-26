import Foundation
import CoreGraphics
import ImageIO
import FigCodec

/// Copy as PNG and Copy as SVG: everything that is selected in one picture, as large as Figma makes it.
func copyOutTest(_ dir: URL) throws -> Bool {
  let k = try PartsKit("copyouttest", dir), s = k.s, p = k.g.painter
  func box(_ n: String, _ r: (Int, Int, Int, Int), _ c: [CGFloat], in f: Node? = nil) throws -> Node { let q = try f.map { try k.make("ROUNDED_RECTANGLE", n, r, in: $0) } ?? k.make("ROUNDED_RECTANGLE", n, r); _ = try s.change([(q, [.fill(c)])]); return q }
  /// Red, green, blue and how see-through, 0 to 255, at a pixel.
  func pixel(_ d: Data, _ x: Int, _ y: Int) -> [Int] {
    guard let i = CGImageSourceCreateWithData(d as CFData, nil).flatMap({ CGImageSourceCreateImageAtIndex($0, 0, nil) }), let c = CGContext(data: nil, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
    c.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)); let b = c.data!.assumingMemoryBound(to: UInt8.self); guard x < i.width, y < i.height else { return [] }; return (0..<4).map { Int(b[(y * i.width + x) * 4 + $0]) } }
  func near(_ a: [Int], _ b: [Int]) -> Bool { a.count == b.count && Swift.zip(a, b).allSatisfy { abs($0 - $1) < 4 } }

  let red = try box("Red", (0, 0, 100, 50), [1, 0, 0]), green = try box("Green", (90, 0, 80, 60), [0, 1, 0]), blue = try box("Blue", (150, 20, 50, 50), [0, 0, 1])
  let two = try p.export(together: [blue, red], ExportSpec(.png, .times(2)))
  k.check("one picture around both", two.size == CGSize(width: 400, height: 140), "\(two.size)")
  k.check("each where it stands", near(pixel(two.data, 10, 10), [255, 0, 0, 255]) && near(pixel(two.data, 390, 130), [0, 0, 255, 255]), "\(pixel(two.data, 10, 10)) \(pixel(two.data, 390, 130))")
  k.check("what isn't selected isn't in it", pixel(two.data, 250, 20) == [0, 0, 0, 0], "\(pixel(two.data, 250, 20))")
  let all = try p.export(together: [blue, green, red], ExportSpec(.png, .times(1))); k.check("in the order of the page, not of the clicks", near(pixel(all.data, 95, 10), [0, 255, 0, 255]) && near(pixel(all.data, 160, 30), [0, 0, 255, 255]), "\(pixel(all.data, 95, 10)) \(pixel(all.data, 160, 30))")
  let one = try p.export(together: [red], ExportSpec(.png, .times(2))), same = try p.export(red, ExportSpec(.png, .times(2))); k.check("one layer as when it is exported", one.data == same.data)
  let f = try k.make("FRAME", "Card", (0, 200, 100, 100)), glass = try box("Glass", (10, 10, 40, 40), [0, 0, 1], in: f); _ = try s.change([(glass, [.opacity(0.5)]), (f, [.fill([1, 1, 1])])])
  let nested = try p.export(together: [glass, f, red], ExportSpec(.png, .times(1))); k.check("a layer in a selected frame is there once", near(pixel(nested.data, 20, 220), [128, 128, 255, 255]), "\(pixel(nested.data, 20, 220))")
  let svg = String(decoding: try p.export(together: [blue, red], ExportSpec(.svg)).data, as: UTF8.self); k.check("both as SVG", svg.contains("200") && svg.components(separatedBy: "fill=").count >= 3 && !svg.lowercased().contains("#0f0") && !svg.lowercased().contains("#00ff00"), svg)

  k.check("twice the size", p.copyScale([red, blue], preview: 0) == 2); k.check("as Pixel preview says", p.copyScale([red, blue], preview: 1) == 1)
  _ = try s.keep(exports: [ExportSpec(.png, .times(1)), ExportSpec(.png, .times(3)), ExportSpec(.svg)], on: [blue]); k.check("the largest export setting", p.copyScale([red, blue], preview: 1) == 3 && p.copyScale([red], preview: 0) == 2, "\(p.copyScale([red, blue], preview: 1))")
  _ = try s.keep(exports: [ExportSpec(.png, .width(200))], on: [blue]); k.check("a set width counts as the scale it makes", p.copyScale([blue], preview: 0) == 4, "\(p.copyScale([blue], preview: 0))")
  k.check("nothing selected", (try? p.export(together: [], ExportSpec(.png))) == nil); return k.end()
}
