// Draws Fugma's icon and writes it as an .icns file. Usage: swift assets/icon.swift out.icns [preview.png]
// The mark is Fugma's face on a plain light tile.
import AppKit

let face = NSImage(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../docs/img/face.svg").standardizedFileURL)!

func draw(_ px: Int) -> CGImage {
  let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  let k = CGFloat(px) / 1024; c.scaleBy(x: k, y: k); c.setShouldAntialias(true)
  func rgb(_ h: UInt32, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }
  // The tile, on the grid macOS uses: 824 points with room for a shadow.
  let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
  c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 22 * k, color: rgb(0x000000, 0.28)); c.addPath(tile); c.setFillColor(rgb(0xE9E9E6)); c.fillPath(); c.restoreGState()
  c.saveGState(); c.addPath(tile); c.clip()
  let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [rgb(0xF7F7F5), rgb(0xD9D9D5)] as CFArray, locations: [0, 1])!
  c.drawLinearGradient(g, start: CGPoint(x: 300, y: 924), end: CGPoint(x: 700, y: 100), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
  // Fugma himself. The same drawing as on the page; docs/art/draw.py makes it.
  let g2 = NSGraphicsContext(cgContext: c, flipped: false); NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g2
  face.draw(in: CGRect(x: 208, y: 150, width: 608, height: 665), from: .zero, operation: .sourceOver, fraction: 1); NSGraphicsContext.restoreGraphicsState()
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
