// Draws Tern's icon and writes it as an .icns file. Usage: swift assets/icon.swift out.icns [preview.png]
// The mark is a tern seen from the side: two long wings and a forked tail.
import AppKit

func draw(_ px: Int) -> CGImage {
  let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  let k = CGFloat(px) / 1024; c.scaleBy(x: k, y: k); c.setShouldAntialias(true)
  func rgb(_ h: UInt32, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }
  // The tile, on the grid macOS uses: 824 points with room for a shadow.
  let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
  c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 22 * k, color: rgb(0x000000, 0.28)); c.addPath(tile); c.setFillColor(rgb(0x14503F)); c.fillPath(); c.restoreGState()
  c.saveGState(); c.addPath(tile); c.clip()
  let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [rgb(0x1F6B56), rgb(0x0E3D31)] as CFArray, locations: [0, 1])!
  c.drawLinearGradient(g, start: CGPoint(x: 300, y: 924), end: CGPoint(x: 700, y: 100), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
  c.translateBy(x: 0, y: -48)
  func shape(_ h: CGColor, _ f: (CGMutablePath) -> Void) { let p = CGMutablePath(); f(p); p.closeSubpath(); c.addPath(p); c.setFillColor(h); c.fillPath() }
  func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
  // Far wing, then the body with its forked tail, then the near wing over both.
  shape(rgb(0x9CCBBB)) { p in p.move(to: at(560, 508)); p.addCurve(to: at(812, 770), control1: at(600, 640), control2: at(690, 735)); p.addCurve(to: at(668, 500), control1: at(752, 700), control2: at(706, 610)) }
  shape(rgb(0xF4F8F5)) { p in
    p.move(to: at(806, 446)); p.addCurve(to: at(640, 520), control1: at(764, 486), control2: at(712, 520))
    p.addCurve(to: at(214, 420), control1: at(480, 520), control2: at(330, 470)); p.addCurve(to: at(392, 424), control1: at(280, 428), control2: at(340, 430))
    p.addCurve(to: at(250, 336), control1: at(340, 402), control2: at(292, 372)); p.addCurve(to: at(640, 408), control1: at(390, 384), control2: at(520, 392)); p.addCurve(to: at(806, 446), control1: at(706, 416), control2: at(752, 430)) }
  shape(rgb(0xFFFFFF)) { p in p.move(to: at(632, 506)); p.addCurve(to: at(262, 784), control1: at(560, 650), control2: at(424, 752)); p.addCurve(to: at(470, 478), control1: at(376, 706), control2: at(430, 600)) }
  c.restoreGState(); return c.makeImage()!
}
func save(_ i: CGImage, _ u: URL) { let d = CGImageDestinationCreateWithURL(u as CFURL, "public.png" as CFString, 1, nil)!; CGImageDestinationAddImage(d, i, nil); CGImageDestinationFinalize(d) }
let out = URL(fileURLWithPath: CommandLine.arguments[1]), set = FileManager.default.temporaryDirectory.appendingPathComponent("tern-\(UUID().uuidString).iconset")
try! FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] { save(draw(s), set.appendingPathComponent("icon_\(s)x\(s).png")); save(draw(s * 2), set.appendingPathComponent("icon_\(s)x\(s)@2x.png")) }
let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil"); p.arguments = ["-c", "icns", set.path, "-o", out.path]; try! p.run(); p.waitUntilExit(); try? FileManager.default.removeItem(at: set)
if CommandLine.arguments.count > 2 {   // every size side by side, for looking at
  let c = CGContext(data: nil, width: 1000, height: 560, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; c.setFillColor(CGColor(gray: 0.93, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 1000, height: 560))
  var x = 10; for s in [512, 256, 128, 64, 32, 16] { c.draw(draw(s), in: CGRect(x: x, y: 24, width: s, height: s)); x += s + 4 }; save(c.makeImage()!, URL(fileURLWithPath: CommandLine.arguments[2])) }
exit(p.terminationStatus)
