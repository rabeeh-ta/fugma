import Foundation
import CoreGraphics
import ImageIO

public final class Painter {
  let scene: Scene, archive: Archive
  var paths: [Int: CGPath] = [:]
  let images = NSCache<NSString, CGImage>()      // safe to use from any thread
  private var job = Job()
  public var skipped: [String: Int] = [:], drawn = 0
  public init(_ s: Scene, _ a: Archive) { scene = s; archive = a; images.totalCostLimit = 128 << 20 }
  /// ImageIO takes tens of milliseconds to set itself up on first use, so start that while the file is being read.
  static let warmUp: Void = DispatchQueue.global(qos: .userInitiated).async {
    if let s = CGImageSourceCreateWithData(Data(base64Encoded: "R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7")! as CFData, nil) { _ = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true] as CFDictionary) }
  }
  public func trim() { paths = [:]; images.removeAllObjects() }

  /// A text layer being typed in. The window draws it instead.
  public weak var hiding: Node?
  func path(_ blob: Int) -> CGPath? {
    if let p = paths[blob] { return p }
    guard blob >= 0 else { return nil }
    let old = blob < scene.doc.blobs.count, out = CGMutablePath()
    guard let own = old ? scene.doc.message : scene.doc.blobRecord(blob) else { return nil }
    let range = old ? scene.doc.blobs[blob] : 0..<own.count
    let ok: Bool = own.withUnsafeBytes { raw in
      var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: range.upperBound, pos: range.lowerBound)
      guard (try? r.varuint()) != nil else { return false }
      func pt() -> CGPoint? {
        guard r.pos + 8 <= r.count else { return nil }
        let x = raw.loadUnaligned(fromByteOffset: r.pos, as: Float.self), y = raw.loadUnaligned(fromByteOffset: r.pos + 4, as: Float.self)
        r.pos += 8; return x.isFinite && y.isFinite ? CGPoint(x: CGFloat(x), y: CGFloat(y)) : nil
      }
      while r.pos < r.count, let c = try? r.byte() {
        if c != 0, c != 1, out.isEmpty { return false }
        switch c {
        case 0: if !out.isEmpty { out.closeSubpath() }
        case 1: guard let a = pt() else { return false }; out.move(to: a)
        case 2: guard let a = pt() else { return false }; out.addLine(to: a)
        case 3: guard let a = pt(), let b = pt() else { return false }; out.addQuadCurve(to: b, control: a)
        case 4: guard let a = pt(), let b = pt(), let e = pt() else { return false }; out.addCurve(to: e, control1: a, control2: b)
        default: return false }
      }
      return true
    }
    if !ok { skipped["bad path", default: 0] += 1 }
    paths[blob] = out; return out
  }
  /// An image to decode, at the nearest size that is sharp enough rather than full resolution.
  public struct ImageRequest: Hashable, Sendable { let name: String, side: Int; var key: NSString { "\(name)@\(side)" as NSString } }
  /// Results of decoding. nil means the image is absent or unreadable, so it is not asked for again.
  public typealias Decoded = [ImageRequest: CGImage?]
  /// State of one picture. The cache may drop images at any time, so a picture holds on to the ones it was given.
  private struct Job { var held: Decoded = [:], missing = Set<ImageRequest>(), hurry = false, pause: (() -> Bool)?, apart: ((() -> Void) -> Void)?, cancelled = false }

  func image(_ name: String, _ pixels: CGFloat) -> CGImage? {
    let r = ImageRequest(name: name, side: pixels <= 128 ? 128 : pixels <= 512 ? 512 : pixels <= 1024 ? 1024 : 2048)
    if let h = job.held[r] { if h == nil { skipped["missing image", default: 0] += 1 }; return h }
    if let i = images.object(forKey: r.key) { job.held[r] = i; return i }
    job.missing.insert(r); return nil
  }
  /// How many images are decoded at once. More was no faster on an M1.
  static let decoders = 6
  /// Decodes on several cores. Touches neither the scene nor this painter's drawing state, so it needs no lock.
  public func decode(_ list: some Collection<ImageRequest>) -> Decoded {
    // Largest first, so one big image does not start last.
    let todo = list.sorted { (archive.entries["images/" + $0.name]?.size ?? 0, $0.name, $0.side) > (archive.entries["images/" + $1.name]?.size ?? 0, $1.name, $1.side) }
    let lock = NSLock(); var next = 0, out: Decoded = [:]
    DispatchQueue.concurrentPerform(iterations: min(Self.decoders, todo.count)) { _ in
      while true {
        lock.lock(); let i = next; next += 1; lock.unlock()
        guard i < todo.count else { return }
        let im = decoded(todo[i])
        lock.lock(); out.updateValue(im, forKey: todo[i]); lock.unlock()
      }
    }
    return out
  }
  func decoded(_ r: ImageRequest) -> CGImage? { images.object(forKey: r.key) ?? autoreleasepool { decode(r) } }
  private func decode(_ r: ImageRequest) -> CGImage? {
    guard let d = try? archive.view("images/" + r.name), let s = CGImageSourceCreateWithData(d as CFData, nil),
      let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: r.side, kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { return nil }
    images.setObject(i, forKey: r.key, cost: i.bytesPerRow * i.height); return i
  }
  static let blends: [Int: CGBlendMode] = [2: .darken, 3: .multiply, 5: .colorBurn, 6: .lighten, 7: .screen, 8: .plusLighter, 9: .colorDodge, 10: .overlay,
    11: .softLight, 12: .hardLight, 13: .difference, 14: .exclusion, 15: .hue, 16: .saturation, 17: .color, 18: .luminosity]
  let space = CGColorSpace(name: CGColorSpace.sRGB)!
  func color(_ c: [CGFloat], _ o: CGFloat = 1) -> CGColor { CGColor(colorSpace: space, components: [c[0], c[1], c[2], c[3] * o])! }

  func fill(_ c: CGContext, _ shape: CGPath, _ evenOdd: Bool, _ paints: [Paint], _ size: CGSize, heavy: Bool = false) {
    if job.hurry, !job.missing.isEmpty, !paints.contains(where: { $0.type == 5 }) { return }   // this picture will be drawn again
    for p in paints where p.visible && p.opacity > 0 {
      c.saveGState(); defer { c.restoreGState() }
      if let b = Self.blends[p.blend] { c.setBlendMode(b) }
      if p.type == 0 { c.addPath(shape); c.setFillColor(color(p.color, p.opacity))
        // One huge outline can take longer than a frame. Filling it needs nothing from the document.
        if heavy, let apart = job.apart { apart { c.fillPath(using: evenOdd ? .evenOdd : .winding) } } else { c.fillPath(using: evenOdd ? .evenOdd : .winding) }
        continue }
      c.addPath(shape); c.clip(using: evenOdd ? .evenOdd : .winding)
      let w = max(size.width, 0.001), h = max(size.height, 0.001)
      switch p.type {
      case 1, 2, 3, 4:
        guard !p.stops.isEmpty, abs(p.transform.a * p.transform.d - p.transform.b * p.transform.c) > 1e-9,
          let g = CGGradient(colorsSpace: space, colors: p.stops.map { color($0.0, p.opacity) } as CFArray, locations: p.stops.map(\.1)) else { continue }
        if p.type > 2 { skipped["angular/diamond gradient drawn as radial", default: 0] += 1 }
        c.scaleBy(x: w, y: h); c.concatenate(p.transform.inverted())
        let o: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation], m = CGPoint(x: 0.5, y: 0.5)
        if p.type == 1 { c.drawLinearGradient(g, start: CGPoint(x: 0, y: 0.5), end: CGPoint(x: 1, y: 0.5), options: o) }
        else { c.drawRadialGradient(g, startCenter: m, startRadius: 0, endCenter: m, endRadius: 0.5, options: o) }
      case 5:
        guard let id = p.image else { continue }
        let q = c.ctm, z = sqrt(abs(q.a * q.d - q.b * q.c))
        // Cropped and tiled images show only part of themselves, so ask for more detail.
        guard let im = image(id, p.scaleMode == 3 ? 2048 : max(w, h) * z * (p.scaleMode == 0 ? 2 : 1.5)) else { continue }
        c.setAlpha(p.opacity); c.interpolationQuality = .medium
        let iw = CGFloat(im.width), ih = CGFloat(im.height)
        var r = CGRect(x: 0, y: 0, width: w, height: h)
        if p.scaleMode == 0, abs(p.transform.a * p.transform.d - p.transform.b * p.transform.c) > 1e-9 {
          c.scaleBy(x: w, y: h); c.concatenate(p.transform.inverted()); r = CGRect(x: 0, y: 0, width: 1, height: 1)
        } else if p.scaleMode == 3 { r.size = CGSize(width: iw * p.scale * tileScale(p, iw), height: ih * p.scale * tileScale(p, iw)) }
        else { let s = p.scaleMode == 1 ? min(w / iw, h / ih) : max(w / iw, h / ih); r = CGRect(x: (w - iw * s) / 2, y: (h - ih * s) / 2, width: iw * s, height: ih * s) }
        c.translateBy(x: 0, y: r.minY + r.maxY); c.scaleBy(x: 1, y: -1); c.draw(im, in: r, byTiling: p.scaleMode == 3)
      default: skipped["paint type \(p.type)", default: 0] += 1 }
    }
  }
  public static let boxes: Set<String> = ["FRAME", "SYMBOL", "INSTANCE", "ROUNDED_RECTANGLE", "RECTANGLE", "SECTION", "ELLIPSE"]
  func box(_ n: Node) -> CGPath {
    if n.p.type == "ELLIPSE" { return CGPath(ellipseIn: CGRect(origin: .zero, size: n.p.size ?? .zero), transform: nil) }
    let s = n.p.size ?? .zero, m = min(s.width, s.height) / 2, r = (n.p.radii ?? [0, 0, 0, 0]).map { min(max($0, 0), m) }, p = CGMutablePath()
    if r.allSatisfy({ $0 == 0 }) { p.addRect(CGRect(origin: .zero, size: s)); return p }
    p.move(to: CGPoint(x: r[0], y: 0))
    p.addArc(tangent1End: CGPoint(x: s.width, y: 0), tangent2End: CGPoint(x: s.width, y: s.height), radius: r[1])
    p.addArc(tangent1End: CGPoint(x: s.width, y: s.height), tangent2End: CGPoint(x: 0, y: s.height), radius: r[2])
    p.addArc(tangent1End: CGPoint(x: 0, y: s.height), tangent2End: .zero, radius: r[3])
    p.addArc(tangent1End: .zero, tangent2End: CGPoint(x: s.width, y: 0), radius: r[0]); p.closeSubpath(); return p
  }
  func tileScale(_ p: Paint, _ w: CGFloat) -> CGFloat { p.imageWidth > 0 && w > 0 ? p.imageWidth / w : 1 }
  func shape(_ n: Node) -> CGPath? {
    if n.p.fillGeo == nil, Self.boxes.contains(n.p.type ?? "") { return box(n) }
    guard let g = n.p.fillGeo, !g.isEmpty else { return nil }
    if g.count == 1 { return path(g[0].blob) }
    let m = CGMutablePath(); for q in g { if let p = path(q.blob) { m.addPath(p) } }; return m
  }

  private func heavy(_ g: PathRef) -> Bool { let b = scene.doc.blobs; return b.indices.contains(g.blob) && b[g.blob].count > 32 << 10 }
  public func draw(_ n: Node, _ c: CGContext) {
    if job.cancelled || n === hiding { return }
    if let pause = job.pause, !pause() { job.cancelled = true; return }
    let p = n.p
    guard p.visible != false, (p.opacity ?? 1) > 0, p.type != "VARIABLE", p.type != "VARIABLE_SET" else { return }
    c.saveGState(); defer { c.restoreGState() }
    if let t = p.transform { c.concatenate(t) }
    let size = p.size ?? .zero, page = p.type == "CANVAS", clips = n.clips
    let bounds = CGRect(origin: .zero, size: size)
    let fx = (p.effects ?? []).filter(\.visible)
    if !page, !c.boundingBoxOfClipPath.intersects(n.extent) { return }
    let ctm = c.ctm, px = sqrt(abs(ctm.a * ctm.d - ctm.b * ctm.c))
    if !page, max(size.width, size.height) * px < 0.75 { return }
    drawn += 1
    if let b = Self.blends[p.blend ?? 0] { c.setBlendMode(b) }
    let group = (p.opacity ?? 1) < 1 || Self.blends[p.blend ?? 0] != nil
    if group { c.setAlpha(p.opacity ?? 1); c.beginTransparencyLayer(auxiliaryInfo: nil); c.setBlendMode(.normal) }
    defer { if group { c.endTransparencyLayer() } }
    for e in fx where e.type > 1 { skipped["effect type \(e.type)", default: 0] += 1 }

    let shadow = fx.first { $0.type == 1 && ($0.radius + abs($0.offset.x) + abs($0.offset.y)) * px >= 1 }
    if let e = shadow {
      let m = c.ctm, k = sqrt(abs(m.a * m.d - m.b * m.c))
      c.saveGState(); c.setShadow(offset: CGSize(width: e.offset.x * k, height: -e.offset.y * k), blur: e.radius * k, color: color(e.color)); c.beginTransparencyLayer(auxiliaryInfo: nil)
    }
    if p.type == "TEXT" { text(n, c, size) }
    else if !page, p.fillGeo == nil, Self.boxes.contains(p.type ?? "") { fill(c, box(n), false, p.fills ?? [], size) }
    else if !page { for g in p.fillGeo ?? [] { if let s = path(g.blob) { fill(c, s, g.evenOdd, p.fills ?? [], size, heavy: heavy(g)) } } }
    if shadow != nil { c.endTransparencyLayer(); c.restoreGState() }
    // Inner shadow: clip to the shape and let an inverted copy cast its shadow inward.
    for e in fx where e.type == 0 && !page && (e.radius + abs(e.offset.x) + abs(e.offset.y)) * px >= 1 {
      guard let s = shape(n) else { continue }
      c.saveGState(); c.addPath(s); c.clip()
      c.setShadow(offset: CGSize(width: e.offset.x * px, height: -e.offset.y * px), blur: e.radius * px, color: color(e.color))
      let pad = e.radius * 2 + abs(e.offset.x) + abs(e.offset.y) + 10
      c.addRect(s.boundingBox.insetBy(dx: -pad, dy: -pad)); c.addPath(s)
      c.setFillColor(CGColor(gray: 0, alpha: 1)); c.fillPath(using: .evenOdd); c.restoreGState()
    }

    if p.type != "BOOLEAN_OPERATION", n.hasChildren, page || n.loaded || max(size.width, size.height) * px >= 8 {
      c.saveGState()
      if clips { if let s = shape(n) { c.addPath(s); c.clip() } else { c.clip(to: bounds) } }
      var masked = false
      if let pause = job.pause, !n.load(pause: pause) { job.cancelled = true }
      for k in job.cancelled ? [] : n.children {
        if k.p.mask == true, k.p.visible != false {
          if masked { c.restoreGState() }
          c.saveGState(); masked = true
          if let s = shape(k) { var t = k.p.transform ?? .identity; if let q = s.copy(using: &t) { c.addPath(q); c.clip() } } else { skipped["group mask", default: 0] += 1 }
        } else { draw(k, c) }
      }
      if masked { c.restoreGState() }
      c.restoreGState()
    }
    if !page, p.strokeGeo == nil, p.fillGeo == nil, !(p.strokes ?? []).isEmpty, let w = p.strokeWeight, w > 0, Self.boxes.contains(p.type ?? "") {
      c.saveGState(); let b = box(n); c.addPath(b); c.clip()
      fill(c, b.copy(strokingWithWidth: w * 2, lineCap: .butt, lineJoin: .miter, miterLimit: 4), false, p.strokes ?? [], size); c.restoreGState()
    }
    if !page { for g in p.strokeGeo ?? [] { if let s = path(g.blob) { fill(c, s, g.evenOdd, p.strokes ?? [], size, heavy: heavy(g)) } } }
  }
  func text(_ n: Node, _ c: CGContext, _ size: CGSize) {
    if job.hurry, !job.missing.isEmpty, !(n.p.fills ?? []).contains(where: { $0.type == 5 }), n.p.styleTable == nil { return }
    // Below about 3 device pixels letters are unreadable: draw one soft bar per line instead.
    let m = c.ctm, k = sqrt(abs(m.a * m.d - m.b * m.c))
    if let gs = n.p.glyphs, let big = gs.map(\.size).max(), big * k < 3 {
      guard let f = (n.p.fills ?? []).first(where: { $0.visible && $0.type == 0 }) else { return }
      c.setFillColor(color(f.color, f.opacity * 0.4))
      var y = CGFloat.nan, x0: CGFloat = 0, x1: CGFloat = 0, bars: [CGRect] = []
      for g in gs {
        if g.position.y != y { if !y.isNaN { bars.append(CGRect(x: x0, y: y - big * 0.5, width: x1 - x0, height: big * 0.5)) }; y = g.position.y; x0 = g.position.x; x1 = x0 }
        x0 = min(x0, g.position.x); x1 = max(x1, g.position.x + g.size * 0.5)
      }
      if !y.isNaN { bars.append(CGRect(x: x0, y: y - big * 0.5, width: x1 - x0, height: big * 0.5)) }
      c.fill(bars); return
    }
    guard let gs = n.p.glyphs else { skipped["text without outlines", default: 0] += 1; return }
    let ids = n.p.charStyles ?? [], table = n.p.styleTable ?? [:], base = n.p.fills ?? []
    var runs: [Int: CGMutablePath] = [:]
    for g in gs {
      if !g.emoji.isEmpty { emoji(g, c); continue }
      guard let s = path(g.blob) else { continue }
      let t = CGAffineTransform(translationX: g.position.x, y: g.position.y).rotated(by: g.rotation).scaledBy(x: g.size, y: -g.size)
      let id = g.char < ids.count ? ids[g.char] : 0
      let key = table[id] == nil ? 0 : id
      if runs[key] == nil { runs[key] = CGMutablePath() }
      runs[key]!.addPath(s, transform: t)
    }
    for (id, s) in runs { fill(c, s, false, table[id] ?? base, size) }
  }
  public static func bounds(_ n: Node) -> CGRect {
    n.children.filter { $0.p.visible != false }.reduce(CGRect.null) { $0.union(CGRect(origin: .zero, size: $1.p.size ?? .zero).applying($1.p.transform ?? .identity)) }
  }
  /// Renders a region of a page. Coordinates are page coordinates, y down. Images it needs are decoded first, on several cores.
  /// `pause` is called between layers, so another thread can be let in. Returning false gives the picture up.
  public func render(_ page: Node, _ region: CGRect, scale: CGFloat, pause: (() -> Bool)? = nil) -> CGImage? {
    var held: Decoded = [:]; let counts = (skipped, drawn)
    while true {
      (skipped, drawn) = counts
      guard let r = pass(page, region, scale, Job(held: held, hurry: true, pause: pause)) else { return nil }
      if r.missing.isEmpty { return r.image }
      // Every pass adds images to `held` and there are finitely many, so this ends.
      held.merge(r.held) { $1 }; held.merge(decode(r.missing)) { $1 }
    }
  }
  /// Renders with the images at hand and reports the ones that are not decoded yet.
  /// `apart` runs slow work that touches neither the scene nor this painter, so a lock can be let go meanwhile.
  public func draft(_ page: Node, _ region: CGRect, scale: CGFloat, with held: Decoded = [:], pause: (() -> Bool)? = nil, apart: ((() -> Void) -> Void)? = nil) -> (image: CGImage, missing: Set<ImageRequest>, held: Decoded)? {
    pass(page, region, scale, Job(held: held, pause: pause, apart: apart))
  }
  private func pass(_ page: Node, _ region: CGRect, _ scale: CGFloat, _ j: Job) -> (image: CGImage, missing: Set<ImageRequest>, held: Decoded)? {
    let w = Int((region.width * scale).rounded(.up)), h = Int((region.height * scale).rounded(.up))
    guard w > 0, h > 0, w * h < 100_000_000, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
    // A pause can let another picture be drawn in the middle of this one.
    let outer = job; job = j; defer { job = outer }
    c.setFillColor(CGColor(gray: 0.9, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
    c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: scale, y: -scale); c.translateBy(x: -region.minX, y: -region.minY)
    draw(page, c); return job.cancelled ? nil : c.makeImage().map { ($0, job.missing, job.held) }
  }
}
