import Foundation
import CoreGraphics

/// figtool file threads : Core Graphics alone, no design. Which ways of painting give the same picture when several threads paint at once, each on a canvas of its own?
/// Those marked "used" are the ones the squares are drawn with, and have to be right every time. The others show what goes wrong in this version of macOS.
func threadsCheck() {
  let space = CGColorSpace(name: CGColorSpace.sRGB)!, info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
  func ctx(_ w: Int, _ h: Int) -> CGContext { CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info)! }
  func col(_ v: [CGFloat]) -> CGColor { CGColor(colorSpace: space, components: v)! }
  func full(_ v: [CGFloat]) -> CGColor { col([v[0], v[1], v[2], 1]) }
  func stripes(_ c: CGContext) -> CGImage { for i in 0..<c.width { c.setFillColor(col([CGFloat(i % 7) / 7, CGFloat(i % 31) / 31, 0.5, 1])); c.fill(CGRect(x: i, y: 0, width: 1, height: c.height)) }; return c.makeImage()! }
  let pic = stripes(ctx(400, 300)), grey = stripes(CGContext(data: nil, width: 90, height: 90, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!)
  func box(_ r: CGRect) -> CGPath { let p = CGMutablePath(); p.addLines(between: [r.origin, CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)]); p.closeSubpath(); return p }
  func dot(_ v: [CGFloat]) -> CGImage { let c = ctx(1, 1); c.setFillColor(full(v)); c.fill(CGRect(x: 0, y: 0, width: 1, height: 1)); return c.makeImage()! }
  func fill(_ c: CGContext, _ q: CGRect, _ k: CGColor) { c.addPath(box(q)); c.setFillColor(k); c.fillPath() }
  func clipped(_ c: CGContext, _ q: CGRect) { c.addPath(box(q)); c.clip() }
  func shade(_ c: CGContext, _ q: CGRect, _ v: [CGFloat]) { clipped(c, q); c.drawLinearGradient(CGGradient(colorsSpace: space, colors: [col(v), full(v)] as CFArray, locations: [0, 1])!, start: q.origin, end: CGPoint(x: q.maxX, y: q.maxY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]) }
  func group(_ c: CGContext, _ q: CGRect, _ a: CGFloat, _ f: () -> Void) { c.setAlpha(a); c.beginTransparencyLayer(in: q.insetBy(dx: -20, dy: -20), auxiliaryInfo: nil); c.setBlendMode(.normal); f(); c.endTransparencyLayer() }
  func shadow(_ c: CGContext, _ k: CGColor) { c.setShadow(offset: CGSize(width: 0, height: 3), blur: 6, color: k) }
  let ways: [(name: String, used: Bool, draw: (CGContext, CGRect, [CGFloat]) -> Void)] = [
    ("opaque colour", true, { c, q, v in fill(c, q, full(v)) }),
    ("opaque colour, clipped", true, { c, q, v in clipped(c, q); fill(c, q.offsetBy(dx: 5, dy: 3), full(v)) }),
    ("picture, tiled", true, { c, q, v in clipped(c, q); c.interpolationQuality = .high; c.draw(pic, in: CGRect(x: q.minX, y: q.minY, width: 90, height: 70), byTiling: true) }),
    ("one pixel, clipped", true, { c, q, v in clipped(c, q); c.setAlpha(v[3]); c.interpolationQuality = .none; c.draw(dot(v), in: q.insetBy(dx: -12, dy: -12)) }),
    ("one pixel, clipped, blended", true, { c, q, v in clipped(c, q); c.setBlendMode(.multiply); c.setAlpha(v[3]); c.interpolationQuality = .none; c.draw(dot(v), in: q.insetBy(dx: -12, dy: -12)) }),
    ("one pixel, clipped to boxes", true, { c, q, v in c.clip(to: [q, q.offsetBy(dx: 7.3, dy: q.height + 9.1)]); c.setAlpha(v[3]); c.interpolationQuality = .none; c.draw(dot(v), in: q.insetBy(dx: -12, dy: -2000)) }),
    ("gradient", true, { c, q, v in shade(c, q, v) }),
    ("gradient, blended", true, { c, q, v in c.setBlendMode(.multiply); shade(c, q, v) }),
    ("picture, clipped", true, { c, q, v in clipped(c, q); c.setAlpha(v[3]); c.interpolationQuality = .high; c.draw(pic, in: q) }),
    ("picture, its own edges", true, { c, q, v in c.setAlpha(v[3]); c.interpolationQuality = .medium; c.draw(pic, in: q) }),
    ("picture, blended", true, { c, q, v in clipped(c, q); c.setBlendMode(.overlay); c.interpolationQuality = .low; c.draw(pic, in: q) }),
    ("picture through a mask", true, { c, q, v in c.clip(to: q, mask: grey); c.interpolationQuality = .none; c.draw(pic, in: q) }),
    ("faded group", true, { c, q, v in group(c, q, v[3]) { fill(c, q, full(v)) } }),
    ("blended group", true, { c, q, v in c.setBlendMode(.softLight); group(c, q, v[3]) { fill(c, q, full(v)) } }),
    ("clipped faded group", true, { c, q, v in clipped(c, q); group(c, q, v[3]) { fill(c, q.insetBy(dx: 3, dy: 3), full(v)) } }),
    ("opaque shadow", true, { c, q, v in shadow(c, full(v)); fill(c, q, full(v)) }),
    ("opaque shadow in a faded group", true, { c, q, v in group(c, q, v[3]) { shadow(c, full(v)); fill(c, q, full(v)) } }),
    ("opaque shadow of a picture", true, { c, q, v in group(c, q, v[3]) { shadow(c, full(v)); c.draw(pic, in: q) } }),
    ("see-through colour", false, { c, q, v in fill(c, q, col(v)) }),
    ("opaque colour, faded canvas", false, { c, q, v in c.setAlpha(v[3]); fill(c, q, full(v)) }),
    ("opaque colour, blended", false, { c, q, v in c.setBlendMode(.multiply); fill(c, q, full(v)) }),
    ("see-through shadow", false, { c, q, v in shadow(c, col(v)); fill(c, q, full(v)) }),
  ]
  func scene(_ list: [Int], _ seed: Int) -> Data {
    var s = UInt64(seed) &* 77 &+ 5; func f(_ a: CGFloat, _ b: CGFloat) -> CGFloat { s = s &* 6364136223846793005 &+ 1442695040888963407; return a + (b - a) * CGFloat(s >> 40) / CGFloat(1 << 24) }
    let c = ctx(512, 512); c.setFillColor(col([0.9, 0.9, 0.9, 1])); c.fill(CGRect(x: 0, y: 0, width: 512, height: 512)); c.scaleBy(x: 0.25, y: 0.25)
    for i in 0..<40 { let q = CGRect(x: f(-400, 1800), y: f(-400, 1800), width: f(20, 900), height: f(20, 700)), v = [f(0, 1), f(0, 1), f(0, 1), f(0.1, 1)]; c.saveGState(); ways[list[i % list.count]].draw(c, q, v); c.restoreGState() }
    return Data(bytes: c.data!, count: c.bytesPerRow * 512)
  }
  func test(_ list: [Int]) -> Int {
    let want = (0..<16).map { scene(list, $0) }, l = NSLock(); var wrong = 0
    DispatchQueue.concurrentPerform(iterations: 600) { j in if scene(list, j % 16) != want[j % 16] { l.lock(); wrong += 1; l.unlock() } }; return wrong
  }
  var bad = 0
  for (i, w) in ways.enumerated() { let n = test([i]); if w.used { bad += n }; print(w.used ? n == 0 ? "pass" : "FAIL" : "not used:", w.name, "\(n) of 600 pictures wrong") }
  let n = test(ways.indices.filter { ways[$0].used }); bad += n; print(n == 0 ? "pass" : "FAIL", "all that are used, together: \(n) of 600 pictures wrong"); print(bad == 0 ? "all passed" : "FAILED")
}
