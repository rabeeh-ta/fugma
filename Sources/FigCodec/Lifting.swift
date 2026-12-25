import Foundation
import CoreGraphics

extension Painter {
  /// Some layers by themselves, as they look at the end of what lies around them, on a transparent ground. For layers that are dragged.
  /// `pause` is called between layers and lets others in; when it says false the picture is given up.
  public func sheet(_ l: [Node], _ region: CGRect, scale: CGFloat, pause: @escaping () -> Bool) -> CGImage? {
    let w = Int((region.width * scale).rounded(.up)), h = Int((region.height * scale).rounded(.up)), outer = job; defer { job = outer }; var held = Decoded(); wear(scene.profile)
    guard w > 0, h > 0, w < 20000, h < 20000, w * h < 60_000_000 else { return nil }
    while true {
      job = Job(held: held, hurry: true, pause: pause, root: l.first)
      guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
      c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: scale, y: -scale); c.translateBy(x: -region.minX, y: -region.minY)
      for n in l { c.saveGState(); if let up = n.parent?.toPage { c.concatenate(up) }; draw(n, c); c.restoreGState(); if job.cancelled { return nil } }
      if job.missing.isEmpty { return c.makeImage() }
      held.merge(job.held) { $1 }; held.merge(decode(job.missing)) { $1 }
    } }
}
