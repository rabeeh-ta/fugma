import Foundation
import CoreGraphics

/// Areas where every pixel is covered completely, so nothing has to be worked out about edges: see-through colours are mixed straight into the pixels
/// and clips that cut nothing off are left out.
/// Core Graphics still does all edges. The pixels are the same as if it did everything; `figtool plaincheck` compares the two.
extension Painter {
  nonisolated(unsafe) public static var exactPlains = false
  /// Pixels that can be written directly. `open` is a part of the canvas, in its pixels from the bottom left, where the clip hides nothing for certain.
  /// It only counts for the canvas it was made for, so anything drawn elsewhere takes the usual way.
  struct Plain { let canvas: ObjectIdentifier, data: UnsafeMutableRawPointer, height: Int, row: Int; var open: CGRect }
  func plain(on c: CGContext) -> Plain? {
    guard !Self.exactPlains, let d = c.data, c.bitsPerPixel == 32, c.bitmapInfo.rawValue == CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue else { return nil }
    return Plain(canvas: ObjectIdentifier(c), data: d, height: c.height, row: c.bytesPerRow, open: CGRect(x: 0, y: 0, width: c.width, height: c.height)) }
  /// Runs `f` with `c` as the canvas that can be written to. Nothing may be clipped on it yet.
  func directly<T>(_ c: CGContext, _ f: () -> T) -> T { let before = plain; plain = plain(on: c); defer { plain = before }; return f() }
  func isPlain(_ c: CGContext) -> Bool { plain.map { $0.canvas == ObjectIdentifier(c) } ?? false }
  static func straight(_ m: CGAffineTransform) -> Bool { m.b == 0 && m.c == 0 || m.a == 0 && m.d == 0 }

  /// A rectangle that lies wholly inside an outline, in the outline's coordinates. nil unless the outline is one simple bulging shape, such as a box with round corners.
  func inside(_ s: CGPath) -> CGRect? {
    var r = CGRect.zero; if s.isRect(&r) { return r }
    var all = desk.all, on = desk.on, steps = desk.steps; desk.all = []; desk.on = []; desk.steps = []; defer { desk.all = all; desk.on = on; desk.steps = steps }
    all.removeAll(keepingCapacity: true); on.removeAll(keepingCapacity: true); steps.removeAll(keepingCapacity: true)
    var fine = true, starts = 0, closed = false
    s.applyWithBlock { e in guard fine else { return }; let q = e.pointee.points
      switch e.pointee.type {
      case .moveToPoint: starts += 1; if starts > 1 { fine = false } else { all.append(q[0]); on.append(q[0]) }
      case .addLineToPoint: all.append(q[0]); on.append(q[0])
      case .addQuadCurveToPoint: all.append(q[0]); all.append(q[1]); on.append(q[1])
      case .addCurveToPoint: all.append(q[0]); all.append(q[1]); all.append(q[2]); on.append(q[2])
      case .closeSubpath: closed = true
      @unknown default: fine = false }
      if all.count > 48 || closed && e.pointee.type != .closeSubpath { fine = false } }
    guard fine, all.count > 3 else { return nil }
    let b = all.dropFirst().reduce(CGRect(origin: all[0], size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }, eps = max(b.width, b.height) * 1e-5
    // It bulges everywhere and goes round once: always the same turn, and only two changes of direction from side to side.
    var way: CGFloat = 0, last = CGPoint.zero, turns = 0, side: CGFloat = 0, first: CGPoint?
    for i in all.indices { let a = all[i], q = all[(i + 1) % all.count], d = CGPoint(x: q.x - a.x, y: q.y - a.y); if abs(d.x) > eps || abs(d.y) > eps { steps.append(d) } }
    guard steps.count > 2 else { return nil }
    for i in 0...steps.count { let d = steps[i % steps.count]
      if first == nil { first = d } else { let z = last.x * d.y - last.y * d.x; if abs(z) > eps * (hypot(last.x, last.y) + hypot(d.x, d.y)) { if way * z < 0 { return nil }; way = z } else if last.x * d.x + last.y * d.y < 0 { return nil } }
      if abs(d.x) > eps { if side * d.x < 0 { turns += 1 }; side = d.x }; last = d }
    guard way != 0, turns <= 2 else { return nil }
    func span(_ at: (CGPoint) -> CGFloat, _ v: CGFloat, _ of: (CGPoint) -> CGFloat) -> (CGFloat, CGFloat) { on.reduce((.infinity, -.infinity)) { abs(at($1) - v) <= eps ? (min($0.0, of($1)), max($0.1, of($1))) : $0 } }
    let t = span(\.y, b.minY, \.x), u = span(\.y, b.maxY, \.x), l = span(\.x, b.minX, \.y), g = span(\.x, b.maxX, \.y)
    let x0 = max(t.0, u.0), x1 = min(t.1, u.1), y0 = max(l.0, g.0), y1 = min(l.1, g.1)
    let tall = x1 > x0 ? CGRect(x: x0, y: b.minY, width: x1 - x0, height: b.height) : .zero, wide = y1 > y0 ? CGRect(x: b.minX, y: y0, width: b.width, height: y1 - y0) : .zero
    let best = (tall.width * tall.height > wide.width * wide.height ? tall : wide).insetBy(dx: eps * 2, dy: eps * 2)
    return best.isNull || best.width <= 0 || best.height <= 0 ? nil : best
  }
  /// The same in pixels of the canvas.
  func inside(_ s: CGPath, _ c: CGContext) -> CGRect? { let m = c.ctm; return Self.straight(m) ? inside(s)?.applying(m) : nil }
  /// Whole pixels in a rectangle.
  static func whole(_ r: CGRect) -> CGRect { let x = (r.minX - 1e-6).rounded(.up), y = (r.minY - 1e-6).rounded(.up), u = (r.maxX + 1e-6).rounded(.down), v = (r.maxY + 1e-6).rounded(.down); return u > x && v > y ? CGRect(x: x, y: y, width: u - x, height: v - y) : .null }
  /// Everything that can still be painted, as whole pixels.
  func paintable(_ c: CGContext) -> CGRect { let s = c.boundingBoxOfClipPath; if s.isEmpty { return .null }; let r = s.applying(c.ctm); return CGRect(x: (r.minX + 1e-6).rounded(.down), y: (r.minY + 1e-6).rounded(.down), width: 0, height: 0).union(CGRect(x: (r.maxX - 1e-6).rounded(.up), y: (r.maxY - 1e-6).rounded(.up), width: 0, height: 0)) }

  /// Clips to an outline, unless it cuts nothing off. Without a rule the outline is a plain rectangle. The caller saves and restores the canvas, and `plain`.
  /// Whether a path has no area at all, like the fill of a layer that is 0 wide. Clipping to one leaves everything open, and a gradient would run over all that is around it.
  static func isFlat(_ s: CGPath) -> Bool { let b = s.boundingBoxOfPath; return b.isNull || b.width <= 0 || b.height <= 0 }
  func clip(_ c: CGContext, _ s: CGPath, _ rule: CGPathFillRule?) {
    if Self.isFlat(s) { c.clip(to: .zero); return }
    if isPlain(c) {
      let m = c.ctm, b = s.boundingBoxOfPath.applying(m)
      if b.width * b.height > 4000, let r = inside(s, c) { if r.insetBy(dx: -1e-6, dy: -1e-6).contains(paintable(c)) { return }; plain!.open = plain!.open.intersection(r) } else { plain!.open = .null }
    }
    guard let rule else { c.clip(to: s.boundingBoxOfPath); return }
    c.addPath(s); c.clip(using: rule)
  }
  /// Mixes a see-through colour straight into the pixels where a shape covers all that can be painted. False when it does not.
  /// A shape with edges in sight is left to Core Graphics completely: a canvas remembers its clips, so leaving out a part changes the edges of what is drawn later.
  func wash(_ c: CGContext, _ s: CGPath, _ q: [CGFloat], _ alpha: CGFloat) -> Bool {
    guard isPlain(c), let p = plain else { return false }
    let z = paintable(c); guard !z.isNull, z.width * z.height >= (s.isRect(nil) ? 1500 : 40_000), p.open.contains(z), let i = inside(s, c), Self.whole(i).contains(z) else { return false }
    let (ink, a) = mixed(q, alpha), k = 255 - a
    if a > 0 {
      let w = Int(z.width), from = p.height - Int(z.maxY)
      for y in from..<from + Int(z.height) {
        let o = (p.data + y * p.row).assumingMemoryBound(to: UInt32.self) + Int(z.minX)
        for x in 0..<w { o[x] = ink &+ Self.faded(o[x], k) }
      }
    }
    return true
  }
  /// A colour at a strength as it goes into a pixel, and that strength of 255.
  private func mixed(_ q: [CGFloat], _ alpha: CGFloat) -> (UInt32, UInt32) {
    func part(_ v: CGFloat) -> UInt32 { UInt32((min(max(v, 0), 1) * 255).rounded()) }
    let a = UInt32((min(max(q[3] * alpha, 0), 1) * veil * 255).rounded()); return (Self.faded(part(q[2]) | part(q[1]) << 8 | part(q[0]) << 16 | 255 << 24, a), a) }

  /// A see-through layer of our own, as large as the canvas. Core Graphics makes a new one every time and takes several times as long to lay it down.
  /// Between uses all of it is clear.
  final class Glaze { let width: Int, height: Int, row: Int, data: UnsafeMutablePointer<UInt32>, space: CGColorSpace
    init?(_ w: Int, _ h: Int, _ space: CGColorSpace) {
      row = (w + 15) / 16 * 16; width = w; height = h; self.space = space; guard let d = calloc(row * h, 4) else { return nil }
      data = d.assumingMemoryBound(to: UInt32.self) }
    /// A new canvas on the same memory. A canvas remembers earlier clips, and the edges of later ones can come out differently for it. Making one takes no time.
    func canvas() -> CGContext? { CGContext(data: data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: row * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) }
    deinit { free(data) } }
  private func glaze(_ c: CGContext) -> Glaze? {
    guard c.width * c.height <= 1 << 20 else { return nil }
    if desk.glaze == nil || desk.glaze!.width != c.width || desk.glaze!.height != c.height { desk.glaze = Glaze(c.width, c.height, space) }; return desk.glaze }
  /// Draws with `f` on a layer of our own and lays it over the canvas at strength `a`. Nothing outside `area`, in the canvas's coordinates, may be painted.
  /// False when Core Graphics has to do it.
  func glazed(_ c: CGContext, _ a: CGFloat, _ area: CGRect, _ f: (CGContext) -> Void) -> Bool {
    guard isPlain(c), let p = plain, let g = glaze(c), let to = g.canvas() else { return false }
    let r = paintable(c).intersection(area.applying(c.ctm).integral); if r.isNull || r.isEmpty { return true }
    guard p.open.contains(r) else { return false }
    to.clip(to: r); to.concatenate(c.ctm); f(to); to.flush()
    let w = Int(r.width), top = p.height - Int(r.maxY), k = UInt32((a * 255).rounded())
    for y in top..<top + Int(r.height) {
      let from = g.data + y * g.row + Int(r.minX), o = (p.data + y * p.row).assumingMemoryBound(to: UInt32.self) + Int(r.minX)
      for x in 0..<w { o[x] = Self.over(Self.faded(from[x], k), o[x]) }
      from.update(repeating: 0, count: w)
    }
    return true
  }
  /// A pixel at strength `k` of 255, rounded as Core Graphics does.
  @inline(__always) static func faded(_ d: UInt32, _ k: UInt32) -> UInt32 {
    let u = (d & 0xff00ff) &* k &+ 0x800080, v = (d >> 8 & 0xff00ff) &* k &+ 0x800080
    return (u &+ (u >> 8 & 0xff00ff)) >> 8 & 0xff00ff | (v &+ (v >> 8 & 0xff00ff)) & 0xff00ff00 }
  @inline(__always) static func over(_ s: UInt32, _ d: UInt32) -> UInt32 { s &+ faded(d, 255 &- (s >> 24)) }
}

/// The memory of a square. The picture made from it uses it without a copy, and once nobody holds the picture any more the memory is used for another square.
/// Each square gets a new canvas on it, see `Glaze.canvas`.
final class Slab {
  private(set) var canvas: CGContext; private let data: UnsafeMutableRawPointer, size: Int; fileprivate weak var home: Slabs?
  private static func canvas(_ d: UnsafeMutableRawPointer?, _ w: Int, _ h: Int, _ row: Int, _ space: CGColorSpace) -> CGContext? {
    CGContext(data: d, width: w, height: h, bitsPerComponent: 8, bytesPerRow: row, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) }
  init?(_ w: Int, _ h: Int, _ space: CGColorSpace) {
    // The same row length as Core Graphics takes by itself.
    guard let row = Self.canvas(nil, w, 1, 0, space)?.bytesPerRow, let d = calloc(row * h, 1) else { return nil }
    guard let c = Self.canvas(d, w, h, row, space) else { free(d); return nil }
    data = d; size = row * h; canvas = c }
  deinit { free(data) }
  fileprivate func renew(_ space: CGColorSpace) -> Bool { guard let c = Self.canvas(data, canvas.width, canvas.height, canvas.bytesPerRow, space) else { return false }; canvas = c; return true }
  func image() -> CGImage? {
    canvas.flush(); let me = Unmanaged.passRetained(self)
    guard let from = CGDataProvider(dataInfo: me.toOpaque(), data: data, size: size, releaseData: { info, _, _ in let s = Unmanaged<Slab>.fromOpaque(info!).takeRetainedValue(); s.home?.back(s) }) else { me.release(); return nil }
    return CGImage(width: canvas.width, height: canvas.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: canvas.bytesPerRow, space: canvas.colorSpace!, bitmapInfo: canvas.bitmapInfo, provider: from, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
  }
}
/// Canvases waiting for their next square. Safe to use from any thread.
final class Slabs: @unchecked Sendable {
  private let lock = NSLock(); private var free: [Slab] = []
  static let most = 6
  func get(_ w: Int, _ h: Int, _ space: CGColorSpace) -> Slab? {
    guard w * h <= 1 << 20 else { return nil }; lock.lock()
    if let i = free.lastIndex(where: { $0.canvas.width == w && $0.canvas.height == h }) { let s = free.remove(at: i); lock.unlock(); return s.renew(space) ? s : nil }
    lock.unlock(); let s = Slab(w, h, space); s?.home = self; return s }
  func back(_ s: Slab) { lock.lock(); var old: Slab?; if free.count >= Self.most { old = free.removeFirst() }; free.append(s); lock.unlock(); withExtendedLifetime(old) {} }
  func trim() { lock.lock(); let l = free; free = []; lock.unlock(); withExtendedLifetime(l) {} }
}
