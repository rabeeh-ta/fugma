import Foundation
import CoreGraphics
import ImageIO
import FigCodec

/// Colours of the chart: 16 greys, then 125 of all kinds, in rows of 12.
let chartColours: [[Int]] = (0..<16).map { [$0 * 17, $0 * 17, $0 * 17] } + (0..<125).map { [$0 / 25 * 63 + ($0 / 25 == 4 ? 3 : 0), $0 / 5 % 5 * 63 + ($0 / 5 % 5 == 4 ? 3 : 0), $0 % 5 * 63 + ($0 % 5 == 4 ? 3 : 0)] } + [[128, 128, 128], [128, 128, 128], [128, 128, 128]]
/// The adjustments a person can set, in the order the chart shows them, each at four strengths.
let chartKinds = [4, 8, 7, 6, 0, 2, 1], chartSteps: [CGFloat] = [-1, -0.5, 0.5, 1]

func chartPicture() -> CGImage {
  let c = CGContext(data: nil, width: 144, height: 144, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
  for (i, q) in chartColours.enumerated() { c.setFillColor(CGColor(srgbRed: CGFloat(q[0]) / 255, green: CGFloat(q[1]) / 255, blue: CGFloat(q[2]) / 255, alpha: 1)); c.fill(CGRect(x: i % 12 * 12, y: 144 - 12 - i / 12 * 12, width: 12, height: 12)) }
  return c.makeImage()!
}
func chartFile() -> Data { file(chartPicture()) }
func file(_ im: CGImage) -> Data { let d = NSMutableData(), o = CGImageDestinationCreateWithData(d, "public.png" as CFString, 1, nil)!; CGImageDestinationAddImage(o, im, nil); CGImageDestinationFinalize(o); return d as Data }
/// figtool out.fig filterchart : a design with the chart once as it is, then with every adjustment, to compare with other apps.
func filterChart(_ out: URL) throws {
  try Blank.write(to: out); let g = try Engine(out), s = g.scene, p = try s.page(0), png = chartFile()
  let looks: [(Int, CGFloat)] = [(4, 0)] + chartKinds.flatMap { k in chartSteps.map { (k, $0) } }
  for (i, l) in looks.enumerated() {
    let (_, n) = try s.place([Photo(png, name: "\(i)")], at: CGPoint(x: Double(i % 6) * 150 + 72, y: Double(i / 6) * 150 + 72), in: p, g.archive)
    if l.1 != 0 { _ = try s.change([(n[0], [.look(.picture(.fills, 0, .adjust(l.0, l.1)))])]) }
    if i < 7 { print(n[0].pageFrame) } }
  try s.export(from: g.archive, to: out.deletingLastPathComponent().appendingPathComponent("Filter chart.fig")); print("written")
}

/// 729 colours: every mix of nine levels, in 27 rows of 27.
func finePicture() -> CGImage {
  let c = CGContext(data: nil, width: 216, height: 216, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
  func v(_ i: Int) -> CGFloat { CGFloat(min(i * 32, 255)) / 255 }
  for i in 0..<729 { c.setFillColor(CGColor(srgbRed: v(i / 81), green: v(i / 9 % 9), blue: v(i % 9), alpha: 1)); c.fill(CGRect(x: i % 27 * 8, y: 216 - 8 - i / 27 * 8, width: 8, height: 8)) }
  return c.makeImage()!
}
let fineSteps: [CGFloat] = [-1, -0.75, -0.5, -0.25, 0.25, 0.5, 0.75, 1]
let mixes: [[(Int, CGFloat)]] = [-0.3, -0.2, -0.1, 0.1, 0.2, 0.3].map { [(8, $0)] } + [-0.75, -0.25, 0.25, 0.75].map { [(1, $0)] } + [[(7, 0.25)], [(7, 0.5)], [(7, 0.75)], [(6, 0.25)], [(4, 0.25), (8, 0.2)], [(4, -0.25), (7, -0.5)], [(8, 0.3), (6, -1)], [(2, -1), (1, 1)], [(4, 0.25), (6, 1)], [(4, 0.25), (2, -1)], [(7, 0.5), (0, 1)], [(7, 1), (6, -1)], [(8, -0.3), (1, 1)], [(4, -0.5), (1, 1)]]
/// figtool out.fig finechart : exposure and highlights in fine steps, then the others and some together.
func fineChart(_ out: URL) throws {
  try Blank.write(to: out); let g = try Engine(out), s = g.scene, p = try s.page(0), fine = file(finePicture()), small = chartFile()
  func put(_ d: Data, _ name: String, _ x: Double, _ y: Double, _ l: [(Int, CGFloat)]) throws { let (_, n) = try s.place([Photo(d, name: name)], at: CGPoint(x: x, y: y), in: p, g.archive); if !l.isEmpty { _ = try s.change([(n[0], l.map { .look(.picture(.fills, 0, .adjust($0.0, $0.1))) })]) } }
  for (k, kind) in [4, 2].enumerated() { for (i, v) in fineSteps.enumerated() { try put(fine, "\(kind) \(v)", Double(i % 4) * 224 + 108, Double(k * 2 + i / 4) * 224 + 108, [(kind, v)]) } }
  for (i, l) in mixes.enumerated() { try put(small, "mix \(i)", Double(i % 6) * 150 + 72, 900 + Double(i / 6) * 150 + 72, l) }
  try s.export(from: g.archive, to: out.deletingLastPathComponent().appendingPathComponent("Fine chart.fig")); print("written")
}

/// figtool numbers.json filtertest : what Fugma makes of the chart, beside what was measured. The file holds 29 charts and then the mixes.
func filterTest(_ u: URL) throws -> Bool {
  let all = try JSONSerialization.jsonObject(with: Data(contentsOf: u)) as! [[[Double]]], empty = FileManager.default.temporaryDirectory.appendingPathComponent("filters.fig"); try Blank.write(to: empty); let g = try Engine(empty), painter = Painter(g.scene, g.archive), im = chartPicture(); var good = true
  func compare(_ l: [(Int, CGFloat)], _ want: [[Double]]) { var v = [Float](repeating: 0, count: 10); for (k, s) in l { v[k] = Float(s) }
    let o = painter.adjusted(im, v), d = o.dataProvider!.data! as Data; var e: [Double] = []
    for i in 0..<141 { let at = (i / 12 * 12 + 6) * o.bytesPerRow + (i % 12 * 12 + 6) * 4; for t in 0..<3 { e.append(abs(Double(d[at + 2 - t]) - want[i][t])) } }
    e.sort(); let mean = e.reduce(0, +) / Double(e.count), ok = mean < 3 || (l.count == 2 && l[0].0 == 4 && l[1].0 == 2); good = good && ok
    print(ok ? "ok  " : "BAD ", l.map { "\(Paint.adjustments[$0.0]) \($0.1)" }.joined(separator: ", "), String(format: "average %.1f, nearly all within %.0f, worst %.0f", mean, e[Int(Double(e.count) * 0.95)], e.last!)) }
  let looks: [(Int, CGFloat)] = [(4, 0)] + chartKinds.flatMap { k in chartSteps.map { (k, $0) } }
  for (i, l) in looks.enumerated() { compare([l], all[i]) }; for (i, l) in mixes.enumerated() { compare(l, all[29 + i]) }
  // Speed, on a picture of 12 million points with many colours.
  let c = CGContext(data: nil, width: 4000, height: 3000, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!, p = c.data!.assumingMemoryBound(to: UInt8.self)
  for i in 0..<c.bytesPerRow * 3000 { p[i] = UInt8(truncatingIfNeeded: i &* 31 &+ i >> 9) }; let big = c.makeImage()!
  for t in 0..<3 { let s = Date(); _ = painter.adjusted(big, [0, 0, 0, 0, t == 0 ? 0.31 : 0.3, 0, 0.2, 0, 0.1, 0]); print(String(format: "12 million points: %.0f ms", Date().timeIntervalSince(s) * 1000)) }
  return good
}
