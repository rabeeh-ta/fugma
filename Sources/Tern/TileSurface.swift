import CoreGraphics
import IOSurface

/// Pixels the window server can show as they are. A CGImage would be colour-converted on the main thread when it is put on
/// screen, 5 to 20 ms per tile; a surface carries its colour space along and the graphics chip converts it.
enum TileSurface {
  private static let space = CGColorSpace(name: CGColorSpace.sRGB)!, info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
  /// Call away from the main thread.
  static func make(_ im: CGImage) -> IOSurface? {
    let w = im.width, h = im.height
    guard let s = IOSurface(properties: [.width: w, .height: h, .bytesPerElement: 4, .pixelFormat: 0x42475241 as UInt32]) else { return nil }   // 'BGRA'
    if let p = space.copyPropertyList() { IOSurfaceSetValue(s, kIOSurfaceColorSpace, p) }
    s.lock(options: [], seed: nil); defer { s.unlock(options: [], seed: nil) }
    guard let g = CGContext(data: s.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: s.bytesPerRow, space: space, bitmapInfo: info) else { return nil }
    g.setBlendMode(.copy); g.interpolationQuality = .none; g.draw(im, in: CGRect(x: 0, y: 0, width: w, height: h)); return s
  }
  /// A copy of the pixels, for pictures made of tiles.
  static func image(_ s: IOSurface) -> CGImage? {
    s.lock(options: .readOnly, seed: nil); defer { s.unlock(options: .readOnly, seed: nil) }
    return CGContext(data: s.baseAddress, width: s.width, height: s.height, bitsPerComponent: 8, bytesPerRow: s.bytesPerRow, space: space, bitmapInfo: info)?.makeImage()
  }
}
