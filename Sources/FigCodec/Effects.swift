import Foundation
import CoreGraphics
import Accelerate

/// Blurs, shadows, noise and glass.
/// Anything softened by more than a few pixels is drawn small and enlarged. The small picture covers the whole layer and is kept until
/// something it shows changes, so neighbouring tiles use the same pixels and zooming costs nothing.
extension Painter {
  /// A blurred picture, the state of the layer it was made from, and the part it shows.
  final class Soft { let stamp: Int, image: CGImage, area: CGRect; init(_ s: Int, _ i: CGImage, _ r: CGRect) { stamp = s; image = i; area = r } }
  /// A layer that blurs what is behind it.
  struct Glass { weak var node: Node?; let reach: CGFloat }
  static let sharpest: CGFloat = 5, largest: CGFloat = 1_500_000

  /// A clear canvas whose coordinates continue those of the canvas it will be drawn on. `r` is in device pixels.
  func surface(_ r: CGRect) -> CGContext? {
    guard r.width >= 1, r.height >= 1, r.width * r.height < 40_000_000, let c = CGContext(data: nil, width: Int(r.width), height: Int(r.height), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
    c.translateBy(x: -r.minX, y: -r.minY); return c
  }
  /// The part of the canvas that can still be painted, in device pixels.
  func reachable(_ c: CGContext) -> CGRect { c.boundingBoxOfClipPath.applying(c.ctm).integral }
  /// Runs `f` with device pixels as coordinates.
  func onDevice(_ c: CGContext, _ f: () -> Void) { c.saveGState(); c.concatenate(c.ctm.inverted()); c.interpolationQuality = .none; f(); c.restoreGState() }

  static func blur(_ c: CGContext, _ strength: CGFloat) {
    guard let data = c.data, strength > 0.01 else { return }; let sigma = min(strength, 4096)
    var a = vImage_Buffer(data: data, height: vImagePixelCount(c.height), width: vImagePixelCount(c.width), rowBytes: c.bytesPerRow)
    guard let other = malloc(c.height * c.bytesPerRow) else { return }; defer { free(other) }
    var b = vImage_Buffer(data: other, height: a.height, width: a.width, rowBytes: a.rowBytes)
    let edge = vImage_Flags(kvImageEdgeExtend); var clear: [UInt8] = [0, 0, 0, 0]
    if sigma <= sharpest + 0.01 {
      let r = Int(ceil(sigma * 3)), g = (-r...r).map { exp(-Double($0 * $0) / Double(2 * sigma * sigma)) }, sum = g.reduce(0, +)
      var k = g.map { Int16(($0 / sum * 16384).rounded()) }; k[r] += Int16(16384 - k.reduce(0) { $0 + Int($1) })
      vImageConvolve_ARGB8888(&a, &b, nil, 0, 0, k, 1, UInt32(k.count), 16384, &clear, edge)
      vImageConvolve_ARGB8888(&b, &a, nil, 0, 0, k, UInt32(k.count), 1, 16384, &clear, edge); return
    }
    // Three averages in a row are very close to a true blur, and take the same time for any strength.
    let ideal = (4 * sigma * sigma + 1).squareRoot(); var low = Int(ideal); if low % 2 == 0 { low -= 1 }
    let few = Int(((12 * sigma * sigma - CGFloat(3 * low * low + 12 * low + 9)) / CGFloat(-4 * low - 4)).rounded())
    let d = (0..<3).map { UInt32($0 < few ? low : low + 2) }
    vImageBoxConvolve_ARGB8888(&a, &b, nil, 0, 0, d[0], d[0], &clear, edge)
    vImageBoxConvolve_ARGB8888(&b, &a, nil, 0, 0, d[1], d[1], &clear, edge)
    vImageBoxConvolve_ARGB8888(&a, &b, nil, 0, 0, d[2], d[2], &clear, edge)
    memcpy(data, other, c.height * c.bytesPerRow)
  }
  /// Blurs more and more from one line to another. `along` gives how far a pixel is between them.
  static func blur(_ c: CGContext, from: CGFloat, to: CGFloat, along t: CGAffineTransform) {
    let steps = 6, n = c.height * c.bytesPerRow; guard let data = c.data else { return }
    let source = Data(bytes: data, count: n)
    let made: [Data] = (0...steps).map { i in
      source.withUnsafeBytes { memcpy(data, $0.baseAddress!, n) }
      blur(c, from + (to - from) * CGFloat(i) / CGFloat(steps)); return Data(bytes: data, count: n) }
    let out = data.assumingMemoryBound(to: UInt8.self), w = c.width, h = c.height, row = c.bytesPerRow
    withExtendedLifetime(made) {
      let from = made.map { $0.withUnsafeBytes { $0.bindMemory(to: UInt8.self).baseAddress! } }
      for y in 0..<h { for x in 0..<w {
        // Rows run from the top, coordinates from the bottom.
        let q = CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(h - y) - 0.5).applying(t).x, f = min(max(q, 0), 1) * CGFloat(steps), k = min(Int(f), steps - 1), m = Int((f - CGFloat(k)) * 256), o = y * row + x * 4
        for j in o..<o + 4 { out[j] = UInt8((Int(from[k][j]) * (256 - m) + Int(from[k + 1][j]) * m) >> 8) }
      } }
    }
  }
  /// Turns a pixel of `r` into its position along the effect's direction.
  private func direction(_ x: EffectExtra, _ n: Node, _ toDevice: CGAffineTransform, _ r: CGRect) -> CGAffineTransform {
    let s = n.p.size ?? .zero, a = CGPoint(x: x.from.x * s.width, y: x.from.y * s.height), b = CGPoint(x: x.to.x * s.width, y: x.to.y * s.height)
    let d = CGPoint(x: b.x - a.x, y: b.y - a.y), l = max(d.x * d.x + d.y * d.y, 1e-6)
    let line = CGAffineTransform(a: d.x / l, b: 0, c: d.y / l, d: 0, tx: -(a.x * d.x + a.y * d.y) / l, ty: 0)
    return CGAffineTransform(translationX: r.minX, y: r.minY).concatenating(toDevice.inverted()).concatenating(line)
  }
  private func soften(_ s: CGContext, _ e: Effect, _ n: Node, _ toDevice: CGAffineTransform, _ r: CGRect, _ k: CGFloat) {
    if let x = e.extra, x.progressive { Self.blur(s, from: x.startRadius / 2 * k, to: e.radius / 2 * k, along: direction(x, n, toDevice, r)) } else { Self.blur(s, e.radius / 2 * k) }
  }
  /// A power of two at which a blur of `sigma` spans a few pixels.
  private func level(_ sigma: CGFloat) -> CGFloat { pow(2, floor(log2(Self.sharpest / sigma))) }
  /// The picture of an area at this level can be kept, so it is worth making even when the screen shows it smaller.
  private func small(_ r: CGRect, _ l: CGFloat) -> Bool { (r.width * l + 8) * (r.height * l + 8) <= Self.largest }
  private func name(_ n: Node, _ kind: String, _ level: CGFloat) -> NSString { "\(n.serial)\(kind)\(level)" as NSString }
  /// The kept picture, or the one `make` makes, which is then kept. When several threads want the same one, one of them makes it.
  private func shared(_ n: Node, _ kind: String, _ level: CGFloat, _ stamp: Int, _ r: CGRect, _ make: () -> CGImage?) -> (image: CGImage, area: CGRect)? {
    let k = name(n, kind, level); func have() -> Soft? { stores.softs.object(forKey: k).flatMap { $0.stamp == stamp ? $0 : nil } }
    if let s = have() { return (s.image, s.area) }
    // Whoever is making one does not wait for another, so nobody ever waits in a circle. Only threads that draw copies wait at all: those never hold the document.
    let mine = job.fetch != nil && job.claims == 0
    if mine { while !stores.claim(k) { if let s = have() { return (s.image, s.area) }; if job.pause?() == false { job.cancelled = true; return nil } } }
    job.claims += 1; defer { job.claims -= 1; if mine { stores.release(k) } }
    if mine, let s = have() { return (s.image, s.area) }
    guard let i = make() else { return nil }
    if job.missing.isEmpty, !job.cancelled { stores.softs.setObject(Soft(stamp, i, r), forKey: k, cost: i.bytesPerRow * i.height) }
    return (i, r)
  }

  /// Layer blur. Returns false when it is too small to see, and the layer is then drawn as usual.
  func blurred(_ n: Node, _ c: CGContext, _ e: Effect, _ px: CGFloat, _ body: (CGContext) -> Void) -> Bool {
    let sigma = max(e.radius, e.extra?.startRadius ?? 0) / 2, progressive = e.extra?.progressive == true
    guard sigma * px >= 0.3 else { return false }
    // While drawing what lies behind a layer inside this one, only part of this one exists.
    if job.stop != nil, job.around.contains(where: { $0 === n }) { return false }
    guard ready(n) else { return true }
    let l = level(sigma), near = progressive || Self.exactBlurs && sigma * px <= Self.sharpest || sigma * px <= Self.sharpest && !small(n.extent, l), grid = near ? c.ctm : CGAffineTransform(scaleX: l, y: -l), k = near ? px : l
    let whole = n.extent.applying(grid).integral, part = c.boundingBoxOfClipPath.applying(grid).insetBy(dx: -sigma * k * 3 - 3, dy: -sigma * k * 3 - 3).integral.intersection(whole)
    let all = !near && whole.width * whole.height <= Self.largest, r = all ? whole : part
    guard !r.isEmpty else { return true }
    func make() -> CGImage? {
      guard let s = surface(r) else { return nil }
      s.concatenate(grid); directly(s) { body(s) }; if job.cancelled { return nil }
      soften(s, e, n, grid, r, k); return s.makeImage()
    }
    let got = all ? shared(n, "layer", l, n.stamp, r, make) : make().map { ($0, r) }; if job.cancelled { return true }
    guard let (im, r) = got else { return false }
    c.saveGState(); c.concatenate(grid.inverted()); c.interpolationQuality = near ? .none : .high; c.draw(im, in: r); c.restoreGState(); return true
  }

  /// Blurs what is behind a layer, inside its outline.
  func backdrop(_ n: Node, _ c: CGContext, _ e: Effect, _ px: CGFloat) {
    guard let root = job.root, let s = shape(n) else { return }
    let sigma = max(e.radius, e.extra?.startRadius ?? 0) / 2, progressive = e.extra?.progressive == true
    // Nothing shows through a solid fill.
    guard sigma > 0, !(n.p.fills ?? []).contains(where: \.solid) else { return }
    var outer = CGAffineTransform.identity, found = false; let above = around(n)
    for k in [n] + above { outer = outer.concatenating(k.p.transform ?? .identity); if k === root { found = true; break } }
    guard found, abs(outer.a * outer.d - outer.b * outer.c) > 1e-9 else { return }
    let grow = sqrt(abs(outer.a * outer.d - outer.b * outer.c))
    stores.note(Glass(node: n.isCopy ? n.live : n, reach: sigma * grow * 3 + 2), n.serial)
    guard sigma * px >= 0.5 else { return }
    let base = outer.inverted().concatenating(c.ctm), l = level(sigma * grow), near = progressive || Self.exactBlurs && sigma * px <= Self.sharpest || sigma * px <= Self.sharpest && !small(s.boundingBox.applying(outer).insetBy(dx: -sigma * grow * 3, dy: -sigma * grow * 3), l), grid = near ? base : CGAffineTransform(scaleX: l, y: -l), k = near ? px : l * grow
    let local = near ? c.boundingBoxOfClipPath.intersection(s.boundingBox) : s.boundingBox; guard !local.isNull else { return }
    func area(_ q: CGRect) -> CGRect { q.applying(outer).applying(grid).insetBy(dx: -sigma * k * 3 - 3, dy: -sigma * k * 3 - 3).integral }
    var r = area(local); let all = !near && r.width * r.height <= Self.largest
    if !near, !all { r = area(c.boundingBoxOfClipPath.intersection(s.boundingBox)) }
    guard !r.isNull, !r.isEmpty else { return }
    func make() -> CGImage? {
      guard let t = surface(r) else { return nil }
      if let g = job.ground { t.setFillColor(g); t.fill(r) }
      t.concatenate(grid)
      let before = (job.stop, job.reached, job.trail, job.around); job.stop = n; job.reached = false; job.trail = []; job.around = above
      directly(t) { draw(root, t) }; let reached = job.reached; (job.stop, job.reached, job.trail, job.around) = before
      guard reached, !job.cancelled else { return nil }
      soften(t, e, n, outer.concatenating(grid), r, k); return t.makeImage()
    }
    guard let (im, r) = all ? shared(n, "behind", l, root.stamp, r, make) : make().map({ ($0, r) }) else { return }
    c.saveGState(); defer { c.restoreGState() }
    c.addPath(s); c.clip(using: rule(n)); c.concatenate(grid.inverted().concatenating(base).concatenating(c.ctm.inverted()))
    c.interpolationQuality = near ? .none : .high; c.draw(im, in: r)
  }
  /// Remembers a layer that blurs what is behind it, before it is drawn for the first time. Only while holding the document.
  func note(_ n: Node) {
    weaves(n)
    guard let e = (n.p.effects ?? []).first(where: { $0.visible && ($0.type == 3 || $0.type == 8) }) else { return }
    let t = n.toPage; stores.note(Glass(node: n, reach: max(e.radius, e.extra?.startRadius ?? 0) / 2 * sqrt(abs(t.a * t.d - t.b * t.c)) * 3 + 2), n.serial)
  }
  /// Everything to redraw when `r` of a page has changed: layers that blur what is behind them show it a little further out.
  public func affected(_ r: CGRect) -> CGRect { affected([r])[0] }
  /// The same for many areas, looking up those layers once.
  public func affected(_ l: [CGRect]) -> [CGRect] {
    let all = stores.glass().map { ($0.node.pageFrame, $0.reach) }
    return l.map { woven(affected($0, all)) }
  }
  private func affected(_ r: CGRect, _ all: [(CGRect, CGFloat)]) -> CGRect {
    var r = r, left = all, more = true
    while more { more = false; left.removeAll { f, reach in if f.insetBy(dx: -reach, dy: -reach).intersects(r) { if !r.contains(f) { r = r.union(f.intersection(r.insetBy(dx: -reach, dy: -reach))); more = true }; return true }; return false } }
    return r
  }

  // MARK: Shadows
  /// Offset of a shadow in device pixels. It turns with the layer.
  private func shift(_ e: Effect, _ c: CGContext) -> CGSize { let m = c.ctm; return CGSize(width: e.offset.x * m.a + e.offset.y * m.c, height: e.offset.x * m.b + e.offset.y * m.d) }
  /// Draws only the shadow of what `body` paints, by painting it far outside the canvas.
  private func shadowOnly(_ c: CGContext, _ e: Effect, _ px: CGFloat, _ area: CGRect, _ strength: CGFloat = 1, _ body: (CGContext) -> Void) {
    let away = CGFloat(c.width) * 2 + 20000, o = shift(e, c), m = c.ctm
    faded(c, e.color, strength, area.offsetBy(dx: e.offset.x, dy: e.offset.y).insetBy(dx: -e.radius * 1.5 - 2 / px, dy: -e.radius * 1.5 - 2 / px)) { c, q in
      c.setShadow(offset: CGSize(width: o.width + away, height: o.height), blur: e.radius * px, color: q)
      c.concatenate(m.concatenating(CGAffineTransform(translationX: -away, y: 0)).concatenating(m.inverted()))
      body(c)
    }
  }
  private func visibleSize(_ e: Effect, _ px: CGFloat) -> Bool { (e.radius + abs(e.offset.x) + abs(e.offset.y) + abs(e.spread)) * px >= 1 }
  /// Tests compare the quick way with this one.
  nonisolated(unsafe) public static var exactShadows = false
  /// A wide shadow, blurred once on a small picture that every tile and zoom level shares. `paint` draws what casts it, in the layer's own coordinates,
  /// and `area` holds all of that. Only the shape counts: the shadow brings its own colour. Returns false when the shadow is fine enough to draw as it is.
  private func wideShadow(_ n: Node, _ kind: String, _ c: CGContext, _ e: Effect, _ px: CGFloat, _ strength: CGFloat, _ area: CGRect, _ paint: (CGContext) -> Void) -> Bool {
    let sigma = e.radius / 2; guard !Self.exactShadows, sigma * px > Self.sharpest, !area.isNull, !area.isInfinite else { return false }
    let l = level(sigma), grid = CGAffineTransform(scaleX: l, y: -l), far = sigma * l * 3 + 3
    let whole = area.applying(grid).insetBy(dx: -far, dy: -far).integral, all = whole.width * whole.height <= Self.largest
    let seen = c.boundingBoxOfClipPath.offsetBy(dx: -e.offset.x, dy: -e.offset.y).applying(grid).insetBy(dx: -far, dy: -far).integral
    let r = all ? whole : whole.intersection(seen); guard !r.isNull, !r.isEmpty, whole.intersects(seen) else { return true }
    let name = "\(kind)\(e.radius),\(e.spread),\(e.color)"
    func make() -> CGImage? {
      guard let s = surface(r) else { return nil }
      s.saveGState(); s.concatenate(grid); paint(s); s.restoreGState(); if job.cancelled { return nil }
      // Full strength here and faded when drawn, so a faint shadow keeps its fine steps.
      s.setBlendMode(.sourceIn); s.setFillColor(color([e.color[0], e.color[1], e.color[2], 1])); s.fill(r)
      Self.blur(s, sigma * l); return s.makeImage()
    }
    let got = all ? shared(n, name, l, n.stamp, r, make) : make().map { ($0, r) }; if job.cancelled { return true }
    guard let (im, r) = got else { return false }
    c.saveGState(); c.translateBy(x: e.offset.x, y: e.offset.y); c.setAlpha(e.color[3] * strength); c.concatenate(grid.inverted()); c.interpolationQuality = .low; c.draw(im, in: r); c.restoreGState()
    return true
  }
  /// Designers stack several soft shadows on one box. This blends them once into a single small picture. Returns the shadows that still have to be drawn.
  private func stackedShadows(_ n: Node, _ c: CGContext, _ fx: [Effect], _ px: CGFloat, _ strength: CGFloat, _ cast: (Effect) -> CGPath, _ paint: (CGContext, CGPath) -> Void) -> [Effect] {
    guard !Self.exactShadows else { return fx }
    let wide = fx.filter { $0.radius / 2 * px > Self.sharpest }; guard wide.count > 1, wide.allSatisfy({ $0.behind == wide[0].behind }) else { return fx }
    // Fine shadows lie on top of the wide ones only if they come later, so the order has to allow taking the wide ones first.
    guard let last = fx.lastIndex(where: { $0.radius / 2 * px > Self.sharpest }), last == wide.count - 1 || fx.prefix(last + 1).allSatisfy({ $0.color.prefix(3) == wide[0].color.prefix(3) }) else { return fx }
    let rest = fx.filter { $0.radius / 2 * px <= Self.sharpest }
    let l = level(wide.map(\.radius).min()! / 2), grid = CGAffineTransform(scaleX: l, y: -l), paths = wide.map(cast)
    let r = zip(wide, paths).reduce(CGRect.null) { $0.union($1.1.boundingBoxOfPath.offsetBy(dx: $1.0.offset.x, dy: $1.0.offset.y).insetBy(dx: -$1.0.radius * 1.5, dy: -$1.0.radius * 1.5)) }.applying(grid).insetBy(dx: -3, dy: -3).integral
    guard !r.isNull, r.width * r.height <= Self.largest else { return fx }
    let name = "stack\(strength)" + wide.map { "\($0.radius),\($0.spread),\($0.offset),\($0.color)" }.joined(separator: ";")
    // The strongest it can get. The picture uses all its steps up to there, so faint shadows stay smooth.
    let most = max(1 - wide.reduce(1) { $0 * (1 - $1.color[3] * strength) }, 0.001)
    func make() -> CGImage? {
      let w = Int(r.width), h = Int(r.height); var sum = [Float](repeating: 0, count: w * h * 4)      // blue, green, red, how much is covered
      for (e, p) in zip(wide, paths) {
        guard let s = surface(r) else { return nil }
        s.saveGState(); s.concatenate(grid); s.translateBy(x: e.offset.x, y: e.offset.y); paint(s, p); s.restoreGState(); Self.blur(s, e.radius / 2 * l)
        guard let d = s.data?.assumingMemoryBound(to: UInt32.self) else { return nil }
        let row = s.bytesPerRow / 4, a = Float(e.color[3] * strength) / 255, tint = [Float(e.color[2]), Float(e.color[1]), Float(e.color[0]), 1]
        sum.withUnsafeMutableBufferPointer { o in for y in 0..<h { for x in 0..<w {
          let k = Float(d[y * row + x] >> 24) * a; if k == 0 { continue }; let i = (y * w + x) * 4; for j in 0..<4 { o[i + j] = o[i + j] * (1 - k) + tint[j] * k } } } }
      }
      guard let s = surface(r), let d = s.data?.assumingMemoryBound(to: UInt32.self) else { return nil }
      let row = s.bytesPerRow / 4, up = Float(255 / most)
      for y in 0..<h { for x in 0..<w { let i = (y * w + x) * 4; if sum[i + 3] == 0 { continue }; let q = (0..<4).map { UInt32(min(max(sum[i + $0] * up, 0), 255) + 0.5) }; let a = q[3]; d[y * row + x] = min(q[0], a) | min(q[1], a) << 8 | min(q[2], a) << 16 | a << 24 } }
      return s.makeImage()
    }
    guard let (im, r) = shared(n, name, l, n.stamp, r, make) else { return fx }
    c.saveGState(); c.setAlpha(most); c.concatenate(grid.inverted()); c.interpolationQuality = .low; c.draw(im, in: r); c.restoreGState(); return rest
  }
  func dropShadows(_ n: Node, _ c: CGContext, _ fx: [Effect], _ px: CGFloat) {
    let list = fx.filter { $0.type == 1 && visibleSize($0, px) && $0.color[3] > 0.001 }; guard !list.isEmpty else { return }
    let p = n.p, size = p.size ?? .zero, fills = (p.fills ?? []).filter { $0.visible && $0.opacity > 0 }, strokes = (p.strokes ?? []).filter { $0.visible && $0.opacity > 0 }
    // A picture with see-through parts, or text, casts the shadow of what it shows.
    let cutOut = !fills.contains(where: \.solid) && fills.contains { f in f.type == 5 && (f.image.flatMap { image($0, imagePixels(f, size, c), f.adjust) }.map { ![.none, .noneSkipFirst, .noneSkipLast].contains($0.alphaInfo) } ?? false) }
    if cutOut || p.type == "TEXT" || p.type == "TEXT_PATH" {
      let words = p.type == "TEXT" || p.type == "TEXT_PATH"
      let list = list.filter { !wideShadow(n, "cast", c, $0, px, 1, n.extent) { s in if words { self.text(n, s, size) } else { self.fills(n, s) } } }; guard !list.isEmpty else { return }
      let far = list.map(\.reach).max()! * px, all = n.extent.applying(c.ctm).integral, r = reachable(c).insetBy(dx: -far, dy: -far).integral.intersection(all)
      guard let s = surface(r) else { return }
      s.concatenate(c.ctm); if words { text(n, s, size) } else { self.fills(n, s) }
      guard let im = s.makeImage() else { return }
      for e in list { castImage(im, r, c, e, px) }
      return
    }
    var whole: CGPath = CGMutablePath(), strength: CGFloat = 0
    func add(_ s: CGPath) { if strength < 0.996, p.strokeAlign != 2, !whole.isEmpty { whole = whole.union(s) } else { let m = CGMutablePath(); m.addPath(whole); m.addPath(s); whole = m } }
    if !fills.isEmpty, let s = shape(n) { whole = s; strength = 1 - fills.reduce(1) { $0 * (1 - $1.cover) } }
    if !strokes.isEmpty, fills.isEmpty || p.strokeAlign != 1 {
      for g in p.strokeGeo ?? [] { if let s = path(n, g) { add(fills.isEmpty ? borderShape(n, s) : s) } }
      strength = max(strength, 1 - strokes.reduce(1) { $0 * (1 - $1.cover) })
    }
    guard !whole.isEmpty, strength > 0.004 else { return }
    // Under a solid box there is nothing to see. Most tiles of a screen with a wide shadow lie wholly inside it.
    if fills.contains(where: \.solid), Self.boxes.contains(p.type ?? ""), p.type != "ELLIPSE", (p.fillGeo?.count ?? 0) <= 1 {
      let round = (p.radii ?? []).max() ?? 0, inside = CGRect(origin: .zero, size: size).insetBy(dx: round, dy: 0), other = CGRect(origin: .zero, size: size).insetBy(dx: 0, dy: round), seen = c.boundingBoxOfClipPath
      if inside.contains(seen) || other.contains(seen) { return }
    }
    let spreads = Self.spreads(n)
    func outside() { c.addRect(c.boundingBoxOfClipPath.insetBy(dx: -4, dy: -4)); c.addPath(whole); c.clip(using: .evenOdd) }
    c.saveGState(); if !list[0].behind, strength < 0.996 { outside() }
    let rest = stackedShadows(n, c, list, px, strength, { $0.spread != 0 && spreads ? grown(n, $0.spread) : whole }) { c, s in c.setFillColor(CGColor(gray: 0, alpha: 1)); c.addPath(s); c.fillPath(using: s === whole ? self.rule(n) : .winding) }
    c.restoreGState()
    for e in rest {
      c.saveGState(); let open = plain; defer { plain = open }
      if !e.behind, strength < 0.996 { plain = nil; c.addRect(c.boundingBoxOfClipPath.insetBy(dx: -4, dy: -4)); c.addPath(whole); c.clip(using: .evenOdd) }
      let cast = e.spread != 0 && spreads ? grown(n, e.spread) : whole
      let paint = { (c: CGContext) in c.setFillColor(CGColor(gray: 0, alpha: 1)); c.addPath(cast); c.fillPath(using: cast === whole ? self.rule(n) : .winding) }
      if !wideShadow(n, "drop", c, e, px, strength, cast.boundingBoxOfPath, paint) { shadowOnly(c, e, px, cast.boundingBoxOfPath, strength) { paint($0) } }
      c.restoreGState()
    }
  }
  func castImage(_ im: CGImage, _ r: CGRect, _ c: CGContext, _ e: Effect, _ px: CGFloat) {
    let away = CGFloat(c.width) * 2 + 20000, o = shift(e, c)
    let far = e.radius * px * 1.5 + 2
    onDevice(c) { faded(c, e.color, 1, r.offsetBy(dx: o.width, dy: o.height).insetBy(dx: -far, dy: -far)) { c, q in c.setShadow(offset: CGSize(width: o.width + away, height: o.height), blur: e.radius * px, color: q); c.draw(im, in: r.offsetBy(dx: -away, dy: 0)) } }
  }
  /// A layer without a fill of its own casts the shadow of its contents.
  func contentsWithShadow(_ n: Node, _ c: CGContext, _ fx: [Effect], _ px: CGFloat, _ body: (CGContext) -> Void) -> Bool {
    let list = fx.filter { $0.type == 1 && visibleSize($0, px) }
    guard !list.isEmpty, n.hasChildren, !(n.p.fills ?? []).contains(where: { $0.visible && $0.opacity > 0 }) else { return false }
    // Behind a see-through layer inside this one, only part of this one exists: such a shadow is not kept.
    let partial = job.stop != nil && job.around.contains { $0 === n }
    if !partial, !ready(n) { return true }
    let fine = partial ? list : list.filter { !wideShadow(n, "contents", c, $0, px, 1, n.extent) { body($0) } }
    if job.cancelled { return true }; if fine.isEmpty { body(c); return true }
    let far = fine.map(\.reach).max()! * px, r = reachable(c).insetBy(dx: -far, dy: -far).integral.intersection(n.extent.applying(c.ctm).integral)
    guard !r.isEmpty, let s = surface(r) else { return false }
    s.concatenate(c.ctm); directly(s) { body(s) }; guard !job.cancelled, let im = s.makeImage() else { return true }
    for e in fine { castImage(im, r, c, e, px) }
    onDevice(c) { c.draw(im, in: r) }; return true
  }
  /// Whether a shadow's spread counts. The format gives it to rectangles and ellipses, and to frames only while they clip their contents and have a fill one can see.
  public static func spreads(_ n: Node) -> Bool {
    switch n.p.type ?? "" {
    case "FRAME", "SYMBOL", "INSTANCE": return n.clips && (n.p.fills ?? []).contains { $0.visible && $0.opacity >= 0.01 }
    case let t: return boxes.contains(t) }
  }
  private func grown(_ n: Node, _ d: CGFloat) -> CGPath {
    let f = CGRect(origin: .zero, size: n.p.size ?? .zero).insetBy(dx: -d, dy: -d); guard !f.isNull, f.width > 0, f.height > 0 else { return CGMutablePath() }
    if n.p.type == "ELLIPSE" { return CGPath(ellipseIn: f, transform: nil) }
    return Self.box(f, (n.p.radii ?? [0, 0, 0, 0]).map { $0 > 0 ? max($0 + d, 0) : 0 }, CGFloat(n.p.smoothing ?? 0))
  }
  /// The shape is a hole in a large sheet, and the sheet casts its shadow inward.
  func innerShadows(_ n: Node, _ c: CGContext, _ fx: [Effect], _ px: CGFloat) {
    for e in fx where e.type == 0 && visibleSize(e, px) {
      guard let s = shape(n) else { continue }
      let hole = e.spread != 0 && Self.spreads(n) ? grown(n, -e.spread) : s, pad = e.radius * 2 + abs(e.offset.x) + abs(e.offset.y) + abs(e.spread) + 10
      c.saveGState(); let open = plain; defer { plain = open }; clip(c, s, rule(n))
      let paint = { (c: CGContext) in c.addRect(s.boundingBox.insetBy(dx: -pad, dy: -pad)); c.addPath(hole); c.setFillColor(CGColor(gray: 0, alpha: 1)); c.fillPath(using: .evenOdd) }
      if !wideShadow(n, "inner", c, e, px, 1, s.boundingBox.insetBy(dx: -abs(e.offset.x), dy: -abs(e.offset.y)), paint) { shadowOnly(c, e, px, s.boundingBox) { paint($0) } }
      c.restoreGState()
    }
  }

  // MARK: Noise and glass
  /// Share of the surface that grains cover. Grain strength is spread like a bell around the middle and density moves the cut-off,
  /// so full density covers about half and half density only a few percent.
  static func covered(_ density: CGFloat) -> CGFloat { 0.5 * erfc((0.5 - 0.51 * density) / 0.12 / 2.squareRoot()) }
  func noise(_ n: Node, _ c: CGContext, _ e: Effect, _ px: CGFloat) {
    guard let x = e.extra, let s = shape(n), x.density > 0 else { return }
    let cell = max(min(x.grain.x, x.grain.y), 0.1), many = x.noise == 0, share = Self.covered(x.density)
    c.saveGState(); let open = plain; defer { c.restoreGState(); plain = open }; plain = nil; c.addPath(s); c.clip(using: rule(n))
    if cell * px < 0.6 {   // finer than the screen: what is left is an even tint
      let all = c.boundingBoxOfClipPath; if many { tint(c, [0.5, 0.5, 0.5, 1], x.opacity * share, all) } else { tint(c, e.color, share, all) }
      if x.noise == 2 { tint(c, x.second, share, all) }
      return
    }
    // Each pixel asks which grain it lies in, so a tile never depends on where it starts.
    let r = reachable(c); guard !r.isEmpty, let to = surface(r), let d = to.data?.assumingMemoryBound(to: UInt8.self) else { return }
    let back = c.ctm.inverted(), gx = max(x.grain.x, 0.1), gy = max(x.grain.y, 0.1), limit = UInt32(share * 65536), second = UInt32((1 - share) * 65536)
    func ink(_ q: [CGFloat]) -> UInt32 { let a = min(max(q[3], 0), 1); return [q[2], q[1], q[0], 1].enumerated().reduce(0) { $0 | UInt32(min(max($1.1, 0), 1) * a * 255) << UInt32($1.0 * 8) } }
    let first = ink(e.color), other = ink(x.second), alpha = UInt32(min(max(x.opacity, 0), 1) * 255)
    for row in 0..<to.height {
      let line = UnsafeMutableRawPointer(d + row * to.bytesPerRow).assumingMemoryBound(to: UInt32.self)
      var p = CGPoint(x: r.minX + 0.5, y: r.maxY - CGFloat(row) - 0.5).applying(back); p.x = p.x / gx + 0.37; p.y = p.y / gy + 0.37
      let sx = back.a / gx, sy = back.b / gy
      for i in 0..<to.width {
        let u = Int64(floor(p.x + sx * CGFloat(i))), v = Int64(floor(p.y + sy * CGFloat(i)))
        var h = UInt64(bitPattern: u &* 0x1F123BB5 ^ v &* 0x5D588B65 &+ 0x9E3779B9); h = (h ^ h >> 30) &* 0xBF58476D1CE4E5B9; h = (h ^ h >> 27) &* 0x94D049BB133111EB; h ^= h >> 31
        let level = UInt32(h & 0xFFFF)
        if level < limit {
          if !many { line[i] = first; continue }
          // Two dice per channel gather around the middle.
          var c: UInt32 = alpha << 24; for k in 0..<3 { let b = UInt32(h >> (16 + 16 * UInt64(k)) & 0xFF) + UInt32(h >> (24 + 16 * UInt64(k)) & 0xFF); c |= (b / 2 * alpha / 255) << UInt32(k * 8) }; line[i] = c
        } else if x.noise == 2, level > second { line[i] = other }
      }
    }
    if let im = to.makeImage() { onDevice(c) { c.draw(im, in: r) } }
  }
  /// A bright line along the lit edges of glass. Bending of what is behind is not drawn.
  func shine(_ n: Node, _ c: CGContext, _ px: CGFloat) {
    guard let s = shape(n), px > 0.2, let g = CGGradient(colorsSpace: space, colors: [color([1, 1, 1, 0.55]), color([1, 1, 1, 0]), color([1, 1, 1, 0]), color([1, 1, 1, 0.3])] as CFArray, locations: [0, 0.35, 0.65, 1]) else { return }
    let b = s.boundingBox; c.saveGState(); defer { c.restoreGState() }
    c.addPath(s); c.clip(using: rule(n)); c.addPath(s.copy(strokingWithWidth: 2, lineCap: .butt, lineJoin: .round, miterLimit: 4)); c.clip()
    c.drawLinearGradient(g, start: b.origin, end: CGPoint(x: b.maxX, y: b.maxY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
  }
}
extension Paint {
  /// Hides everything under it.
  var solid: Bool { type == 0 && visible && opacity * color[3] >= 0.999 && blend <= 1 }
  /// Rough share of what is behind that this paint hides.
  var cover: CGFloat { type == 0 ? opacity * color[3] : stops.isEmpty ? opacity : opacity * stops.reduce(0) { $0 + $1.0[3] } / CGFloat(stops.count) }
}
