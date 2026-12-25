import AppKit
import ImageIO
import FigCodec

extension Driver {
  /// gifmake : the picked layer gets a moving picture, as from a file. gifsee : where GIFs are named. gifplay : what the player does with them.
  func gifLine(_ w: [String]) -> Double {
    func say(_ s: String) { log += "   " + s + "\n" }
    switch w[0] {
    case "gifmake":
      let n = 24, z = CGSize(width: 320, height: 200), out = NSMutableData(), d = CGImageDestinationCreateWithData(out, "com.compuserve.gif" as CFString, n, nil)!; CGImageDestinationSetProperties(d, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
      for i in 0..<n { let c = CGContext(data: nil, width: Int(z.width), height: Int(z.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!, k = CGFloat(i) / CGFloat(n)
        c.setFillColor(red: 0.1, green: 0.2, blue: 0.35, alpha: 1); c.fill(CGRect(origin: .zero, size: z)); c.setFillColor(red: 0.95, green: 0.35 + k * 0.4, blue: 0.4, alpha: 1); c.fillEllipse(in: CGRect(x: 20 + k * 220, y: 70, width: 60, height: 60)); CGImageDestinationAddImage(d, c.makeImage()!, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: 0.05]] as CFDictionary) }
      CGImageDestinationFinalize(d); let l = editor.picked; editor.act { g in var s: Step!; for q in l { s = try g.scene.checkGif(q, .fills, 0, out as Data, g.archive) }; return (s, l) }; return 0.6
    case "gifsee": let s = editor.canvas.selected; say("fills \((s?.p.fills ?? []).map { $0.isGif ? "GIF" : "\($0.type)" }), badge \(editor.canvas.badgeText)")
    default:
      guard let p = editor.browser.player else { say("not playing"); return 0.05 }; say("GIF layers \(p.gifs.count), pictures shown \(p.gifs.shown), longest \(String(format: "%.1f", p.gifs.slowest * 1000)) ms (worked \(String(format: "%.1f", p.gifs.worked * 1000)), waiting \(String(format: "%.1f", p.gifs.held * 1000)), over 16: \(p.gifs.long)), coverage \(p.now.canvas.coverage.any)") }
    return 0.05 }
}
