import Foundation
import CoreGraphics
import ImageIO

extension Painter {
  /// Draws one layer by itself on a transparent background.
  public func picture(_ n: Node, scale: CGFloat) -> CGImage? {
    // The drawing thread may be paused in the middle of a tile, so its place is kept.
    let outer = job; defer { job = outer }; var held = Decoded()
    while true {
      job = Job(held: held, hurry: true, root: n)
      let im = shot(n, scale); if job.missing.isEmpty { return im }
      held.merge(job.held) { $1 }; held.merge(decode(job.missing)) { $1 }
    }
  }
  private func shot(_ n: Node, _ scale: CGFloat) -> CGImage? {
    let f = n.pageFrame, w = Int((f.width * scale).rounded(.up)), h = Int((f.height * scale).rounded(.up))
    guard w > 0, h > 0, w < 20000, h < 20000, w * h < 120_000_000,
      let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
    c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: scale, y: -scale); c.translateBy(x: -f.minX, y: -f.minY)
    if let up = n.parent?.toPage { c.concatenate(up) }
    draw(n, c); return c.makeImage()
  }
  /// The first page at 400 by 300, as the picture that goes with a saved design. Nil when the page is empty.
  public func cover(_ page: Node, pause: (() -> Bool)? = nil) -> Data? {
    let b = Self.bounds(page); guard !b.isNull, b.width > 0 || b.height > 0 else { return nil }
    let size = CGSize(width: 400, height: 300), k = min(1, size.width * 0.92 / max(b.width, 1), size.height * 0.92 / max(b.height, 1))
    let r = CGRect(x: b.midX - size.width / k / 2, y: b.midY - size.height / k / 2, width: size.width / k, height: size.height / k)
    return render(page, r, scale: k, pause: pause).flatMap(Self.png)
  }
  public static func png(_ im: CGImage) -> Data? {
    let d = NSMutableData(); guard let w = CGImageDestinationCreateWithData(d, "public.png" as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(w, im, nil); return CGImageDestinationFinalize(w) ? d as Data : nil
  }
}
