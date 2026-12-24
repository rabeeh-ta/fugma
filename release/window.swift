// Draws the picture behind the download's window: swift release/window.swift <folder>
import AppKit

let size = NSSize(width: 560, height: 440), ink = NSColor(srgbRed: 0.09, green: 0.12, blue: 0.11, alpha: 1), soft = NSColor(srgbRed: 0.36, green: 0.41, blue: 0.39, alpha: 1), green = NSColor(srgbRed: 0.08, green: 0.42, blue: 0.29, alpha: 1)
func draw(_ scale: CGFloat, _ path: String) {
  let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  rep.size = size; NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  NSColor(srgbRed: 0.985, green: 0.988, blue: 0.98, alpha: 1).setFill(); NSRect(origin: .zero, size: size).fill()
  func text(_ s: String, _ font: CGFloat, _ weight: NSFont.Weight, _ color: NSColor, _ y: CGFloat) {
    let c = NSMutableParagraphStyle(); c.alignment = .center
    (s as NSString).draw(in: NSRect(x: 20, y: y, width: size.width - 40, height: font * 1.6), withAttributes: [.font: NSFont.systemFont(ofSize: font, weight: weight), .foregroundColor: color, .paragraphStyle: c]) }
  text("Drag Fugma into Applications", 22, .semibold, ink, 382)
  text("Then open it from there.", 13, .regular, soft, 358)
  // The icons are 112 points wide, with their middles at 150 and 410.
  let a = NSBezierPath(); a.lineWidth = 3; a.lineCapStyle = .round; a.lineJoinStyle = .round
  a.move(to: NSPoint(x: 246, y: 262)); a.line(to: NSPoint(x: 312, y: 262)); a.move(to: NSPoint(x: 300, y: 274)); a.line(to: NSPoint(x: 312, y: 262)); a.line(to: NSPoint(x: 300, y: 250)); green.setStroke(); a.stroke()
  let card = NSBezierPath(roundedRect: NSRect(x: 40, y: 66, width: 480, height: 98), xRadius: 12, yRadius: 12)
  NSColor.white.setFill(); card.fill(); NSColor(srgbRed: 0.87, green: 0.89, blue: 0.87, alpha: 1).setStroke(); card.stroke()
  text("Does your Mac say Apple could not verify Fugma?", 13, .semibold, ink, 126)
  text("Click Done. Open System Settings, then Privacy & Security.", 12, .regular, soft, 102)
  text("Scroll down to Security and click Open Anyway.", 12, .regular, soft, 82)
  NSGraphicsContext.restoreGraphicsState(); try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
let folder = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
draw(1, folder + "/window.png"); draw(2, folder + "/window@2x.png")
