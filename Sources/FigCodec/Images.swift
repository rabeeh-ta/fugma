import Foundation
import CoreGraphics
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

/// A picture ready to go into a design: bytes in a kind the format knows, named after their sum. Making one takes a while, so do it away from the main thread.
public struct Photo: Sendable {
  public let hash: String, data: Data, size: CGSize, name: String
  /// How large it is placed. "Figma assumes that images with a DPI of 144 will be used in designs for high-density screens and automatically scales them in half": https://help.figma.com/hc/en-us/articles/13402894554519
  public let placed: CGSize
  /// It came from a moving picture, of which only the first one is kept.
  public let stopped: Bool
  /// Longer sides than this are scaled down, as other apps do when they open the file.
  public static let largest = 4096
  /// Kinds of file that can be placed.
  public static let kinds: [UTType] = [.png, .jpeg, .gif, .heic, .heif, .tiff, .webP, .bmp]

  public init(_ raw: Data, name: String) throws {
    let bad = Refusal(message: "“\(name.prefix(40))” isn't a picture that can be read")
    guard let s = CGImageSourceCreateWithData(raw as CFData, nil), let kind = CGImageSourceGetType(s).flatMap({ UTType($0 as String) }), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any],
      let w = (p[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue, let h = (p[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue, w > 0, h > 0 else { throw bad }
    let turned = (p[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1, plain = p[kCGImagePropertyColorModel] as? String != kCGImagePropertyColorModelCMYK as String
    self.name = name; stopped = kind == .gif && CGImageSourceGetCount(s) > 1
    if kind == .png || kind == .jpeg, turned == 1, plain, max(w, h) <= Self.largest { data = raw; size = CGSize(width: w, height: h) }
    else {
      guard let im = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: min(max(w, h), Self.largest), kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { throw bad }
      let clear = p[kCGImagePropertyHasAlpha] as? Bool == true
      guard let c = CGContext(data: nil, width: im.width, height: im.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: (clear ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue) else { throw bad }
      c.draw(im, in: CGRect(x: 0, y: 0, width: im.width, height: im.height))
      let out = NSMutableData(), exact = clear || [.png, .gif, .tiff, .bmp].contains(kind)
      guard let flat = c.makeImage(), let d = CGImageDestinationCreateWithData(out, (exact ? UTType.png : .jpeg).identifier as CFString, 1, nil) else { throw bad }
      CGImageDestinationAddImage(d, flat, exact ? nil : [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary); guard CGImageDestinationFinalize(d) else { throw bad }
      data = out as Data; size = CGSize(width: im.width, height: im.height)
    }
    let dots = (p[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue ?? 72; placed = abs(dots - 144) < 1 ? CGSize(width: size.width / 2, height: size.height / 2) : size
    hash = Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }
  public init(contentsOf u: URL) throws { try self.init(Data(contentsOf: u, options: .mappedIfSafe), name: u.deletingPathExtension().lastPathComponent) }
}

public enum PictureChange {
  case use(Photo)
  /// 0 crop, 1 fit, 2 fill, 3 tile.
  case mode(Int)
  /// A quarter to the right, about the middle of the layer.
  case turn
  /// The part of the picture that shows, as the paint's own transform from the layer's box to the picture, both seen as 0 to 1.
  case crop(CGAffineTransform)
  /// The size of one tile next to the picture's own.
  case tile(CGFloat)
  /// One of the ten adjustments, -1 to 1, in the order of `Paint.adjust`.
  case adjust(Int, CGFloat)
}

extension Paint {
  public static let adjustments = ["tint", "shadows", "highlights", "detail", "exposure", "vignette", "temperature", "vibrance", "contrast", "brightness"]
  /// The transform that shows a picture of this size just as fill or fit does now, for a layer of `box`.
  public func placed(_ picture: CGSize, in box: CGSize) -> CGAffineTransform {
    if scaleMode == 0 { return transform }
    let w = max(box.width, 0.001), h = max(box.height, 0.001), pw = max(picture.width, 0.001), ph = max(picture.height, 0.001)
    if scaleMode == 3 { return CGAffineTransform(scaleX: w / (pw * scale), y: h / (ph * scale)) }
    let k = scaleMode == 1 ? min(w / pw, h / ph) : max(w / pw, h / ph), a = w / (pw * k), d = h / (ph * k)
    return CGAffineTransform(a: a, b: 0, c: 0, d: d, tx: (1 - a) / 2, ty: (1 - d) / 2) }
  /// The same picture turned a quarter to the right about the middle of the box, at the same size.
  public func turned(_ picture: CGSize, in box: CGSize) -> CGAffineTransform {
    let w = max(box.width, 0.001), h = max(box.height, 0.001), size = CGAffineTransform(scaleX: picture.width, y: picture.height)
    let own = CGAffineTransform(scaleX: 1 / w, y: 1 / h).concatenating(placed(picture, in: box)).concatenating(size)      // from the box to the picture, both in their own lengths
    let back = CGAffineTransform(translationX: -w / 2, y: -h / 2).concatenating(CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 0)).concatenating(CGAffineTransform(translationX: w / 2, y: h / 2))
    return CGAffineTransform(scaleX: w, y: h).concatenating(back).concatenating(own).concatenating(size.inverted()) }
}

extension Scene {
  /// A paint that shows this picture, with the same fields as in files made elsewhere.
  func record(_ p: Photo) throws -> [String: Data?] {
    let bytes = stride(from: 0, to: p.hash.count, by: 2).map { i -> UInt8 in let s = p.hash.index(p.hash.startIndex, offsetBy: i); return UInt8(p.hash[s..<p.hash.index(s, offsetBy: 2)], radix: 16)! }
    var name = Writer(); name.string(p.name); let image = try rewrite("Image", Data([0]), ["hash": encoded(bytes.count) + Data(bytes), "name": name.d])
    return ["type": encoded(5), "image": image, "imageThumbnail": nil, "animatedImage": nil, "animationFrame": encoded(0), "imageShouldColorManage": Data([0]), "originalImageWidth": encoded(Int(p.size.width)), "originalImageHeight": encoded(Int(p.size.height)),
      "thumbHash": encoded(0), "thumbHashBase64": nil, "altText": Data([0]), "imageVar": nil, "video": nil, "color": nil, "colorVar": nil, "authoredColor": nil, "stops": nil, "stopsVar": nil, "authoredStops": nil, "gradientVar": nil, "interpolationColorSpace": nil, "interpolationHueMethod": nil]
  }
  /// Keeps a part of a picture inside it, where it fits.
  private func held(_ v: CGFloat, _ part: CGFloat) -> CGFloat { part <= 1 ? min(max(v, 0), 1 - part) : v }
  func picture(_ n: Node, _ list: PaintList, _ i: Int, _ c: PictureChange) throws {
    var raw = try rawPaints(n, list); let shown = (list == .fills ? n.p.fills : n.p.strokes) ?? []
    guard raw.indices.contains(i) || { if case .use = c { return i == raw.count }; return false }() else { throw Refusal(message: "That picture isn't there any more") }
    guard var ch = try pictured(raw.indices.contains(i) ? raw[i] : Data([0]), shown.indices.contains(i) ? shown[i] : nil, c, in: n.p.size ?? .zero) else { return }
    if i == raw.count { ch.merge(["opacity": encoded(1 as CGFloat), "visible": Data([1]), "blendMode": encoded(1)]) { $1 }; raw.append(Data([0])) }
    raw[i] = try rewrite("Paint", raw[i], ch.filter { (try? fieldID("Paint", $0.key)) != nil })
    let style = list == .fills ? "styleIdForFill" : "styleIdForStrokeFill"
    try put(n, [list.rawValue: encoded(list: raw), style: nil as Data?])
    if list == .fills { n.p.fills = shownPaints(n, .fills) ?? []; n.p.fillStyle = nil } else { n.p.strokes = shownPaints(n, .strokes) ?? []; n.p.strokeStyle = nil }
  }
  /// What a change of its picture writes into a paint. `old` is what the paint shows so far, `box` the size of the layer. nil when there is nothing to change.
  func pictured(_ raw: Data, _ old: Paint?, _ c: PictureChange, in box: CGSize) throws -> [String: Data?]? {
    if case .use(let p) = c {
      var ch = try record(p)
      if old?.type != 5 { ch.merge(["imageScaleMode": encoded(2), "transform": matrix(.identity), "scale": encoded(0.5), "rotation": encoded(0), "paintFilter": nil, "filterColorAdjust": nil]) { $1 } }
      // A crop stays where it was. In a picture of another shape it takes as much of the width, or less where that would reach past its edge, so that nothing is stretched.
      else if let old, old.scaleMode == 0 { let t = old.transform, was = pictureSize(raw, old), k = was.width > 0 && was.height > 0 ? (p.size.width / p.size.height) / (was.width / was.height) : 1
        if abs(k - 1) > 0.001 { if abs(t.b) + abs(t.c) > 1e-6 { ch["imageScaleMode"] = encoded(2); ch["transform"] = matrix(.identity) } else { let m = t.d * k > 1 && t.d <= 1 ? 1 / (t.d * k) : 1, a = t.a * m, d = t.d * k * m; ch["transform"] = matrix(CGAffineTransform(a: a, b: 0, c: 0, d: d, tx: held(t.tx + (t.a - a) / 2, a), ty: held(t.ty + (t.d - d) / 2, d))) } } }
      return ch }
    guard let p = old, p.type == 5 else { throw Refusal(message: "That picture isn't there any more") }; let size = pictureSize(raw, p); var ch: [String: Data?]
    switch c {
    case .mode(let m): ch = ["imageScaleMode": encoded(min(max(m, 0), 3))]
      if m == 0, p.scaleMode != 0 { try known(size); ch["transform"] = matrix(p.placed(size, in: box)) } else if m != 0, p.scaleMode == 0 { ch["transform"] = matrix(.identity) }
    // A turned picture is kept as a crop, which says where every corner goes.
    case .turn: try known(size); ch = ["transform": matrix(p.turned(size, in: box)), "imageScaleMode": encoded(0)]
    case .crop(let t): guard abs(t.a * t.d - t.b * t.c) > 1e-9 else { return nil }; ch = ["transform": matrix(t), "imageScaleMode": encoded(0)]
    case .tile(let k): ch = ["scale": encoded(min(max(k, 0.01), 100))]
    case .adjust(let k, let v): guard Paint.adjustments.indices.contains(k) else { return nil }; guard !p.isGif else { throw Refusal(message: "A GIF can't be adjusted") }
      let old = try fields("Paint", raw)["paintFilter"], new = try rewrite("PaintFilterMessage", old ?? Data([0]), [Paint.adjustments[k]: abs(v) < 0.0005 ? nil : encoded(min(max(v, -1), 1))]); ch = ["paintFilter": new == Data([0]) ? nil : new]
    case .use: return nil }
    return ch }
  private func known(_ z: CGSize) throws { if z.width <= 0 || z.height <= 0 { throw Refusal(message: "This picture's own size isn't known, so it can't be cropped") } }
  /// The picture's own size. The paint says it.
  private func pictureSize(_ raw: Data, _ p: Paint) -> CGSize {
    let h = (try? fields("Paint", raw)["originalImageHeight"].map { try read($0) { try $0.varuint() } }) ?? nil; return CGSize(width: p.imageWidth, height: CGFloat(h ?? 0)) }
  public func pictureSize(_ n: Node, _ list: PaintList, _ i: Int) -> CGSize? {
    let shown = (list == .fills ? n.p.fills : n.p.strokes) ?? []; guard shown.indices.contains(i), let raw = try? rawPaints(n, list), raw.indices.contains(i) else { return nil }
    let z = pictureSize(raw[i], shown[i]); return z.width > 0 && z.height > 0 ? z : nil }

  /// Gives layers a picture, in place of paint `i` or as a new one. The bytes go into the design as well.
  public func fill(_ l: [Node], with p: Photo, _ list: PaintList, at i: Int?, _ a: Archive) throws -> Step {
    try recorded(a) { addImage("images/" + p.hash, p.data, recorder!, a)
      _ = try change(l.map { n in let c = ((list == .fills ? n.p.fills : n.p.strokes) ?? []).count; return (n, [.look(.picture(list, min(i ?? c, c), .use(p)))]) }) } }
  /// Gives layers a picture instead of all the fills they have. As a new fill, because one that is hidden or see-through would keep that.
  public func fill(_ l: [Node], only p: Photo, _ a: Archive) throws -> Step {
    try recorded(a) { addImage("images/" + p.hash, p.data, recorder!, a)
      _ = try change(l.map { n in (n, (n.p.fills ?? []).indices.reversed().map { .paint(.fills, .remove($0)) } + [.look(.picture(.fills, 0, .use(p)))]) }) } }
  /// Places pictures side by side at their own size, the first with its middle at `at` on the page.
  /// Puts pictures in the place of layers, in the same order and in one step. Each has the name of its layer.
  public func rasterize(_ l: [(node: Node, photo: Photo, frame: CGRect)], _ a: Archive) throws -> (Step, [Node]) {
    guard l.allSatisfy({ !$0.node.insideInstance }) else { throw Refusal(message: "Layers in an instance can't be rasterized") }; var made: [Node] = []
    let s = try recorded(a) { for x in l { guard let p = x.node.parent, let i = p.children.firstIndex(where: { $0 === x.node }) else { continue }
      addImage("images/" + x.photo.hash, x.photo.data, recorder!, a); let loose = x.node.p.absolute == true
      var top = p; while let q = top.parent { top = q }
      // On the page first: a frame that arranges its layers takes a new one only at the end.
      let n = try create("ROUNDED_RECTANGLE", name: x.node.p.name ?? "Image", in: top, frame: x.frame); note(n, recorder!); try edit(n, .look(.picture(.fills, 0, .use(x.photo))))
      _ = try move([n], into: p, at: i + 1); if loose { _ = try change([(n, [.flow(.absolute(true))])]) }
      if loose || (p.p.stack ?? 0) == 0 { _ = try change([(n, [.transform(CGAffineTransform(translationX: x.frame.minX, y: x.frame.minY).concatenating(p.p.type == "CANVAS" ? .identity : p.toPage.inverted()))])]) }
      _ = try delete([x.node]); made.append(n) } }
    return (s, made) }
  public func place(_ l: [Photo], at c: CGPoint, in parent: Node, _ a: Archive) throws -> (Step, [Node]) {
    if let o = obstacle(into: parent) { throw o }; var made: [Node] = []
    let s = try recorded(a) { try fitted(parent, recorder!) {
      var x: CGFloat = 0; let down = parent.p.type == "CANVAS" ? .identity : parent.toPage.inverted()
      for (k, p) in l.enumerated() {
        if k == 0 { x = c.x - p.placed.width / 2 }; let o = CGPoint(x: x.rounded(), y: (c.y - (l[0].placed.height) / 2).rounded()).applying(down); x += p.placed.width + 20
        addImage("images/" + p.hash, p.data, recorder!, a)
        let n = try create("ROUNDED_RECTANGLE", name: p.name.isEmpty || p.name == "Image" ? numbered("image", near: parent) : p.name, in: parent, frame: CGRect(origin: o, size: p.placed)); note(n, recorder!); try edit(n, .look(.picture(.fills, 0, .use(p)))); made.append(n) } } }
    return (s, made) }
}
