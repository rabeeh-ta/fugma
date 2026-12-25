import Foundation
import CoreGraphics

/// Quick ways to draw what designs have most of: small letters, and outlines with far more detail than there are pixels.
/// Each can be switched off, so that tests can compare it with the exact way.
extension Painter {
  nonisolated(unsafe) public static var exactText = false, exactOutlines = false, exactBlurs = false
  public static func exact(_ on: Bool) { exactShadows = on; exactText = on; exactOutlines = on; exactBlurs = on; exactTints = on; exactPlains = on }

  /// A letter as straight lines, in parts of its size. `box` holds all of it.
  final class Strokes { let box: (Float, Float, Float, Float), lines: [SIMD4<Float>]
    init(_ l: [SIMD4<Float>]) { lines = l; var b = (Float.infinity, Float.infinity, -Float.infinity, -Float.infinity)
      for s in l { b = (min(b.0, s.x, s.z), min(b.1, s.y, s.w), max(b.2, s.x, s.z), max(b.3, s.y, s.w)) }; box = b } }
  /// Letters up to this many pixels high are drawn here. Larger ones are few, and are left to Core Graphics.
  static let smallText: CGFloat = 28

  /// Straight lines that stay within `off` of the outline.
  static func flat(_ p: CGPath, _ off: CGFloat, _ move: (CGPoint) -> Void, _ line: (CGPoint) -> Void, _ close: () -> Void) {
    var at = CGPoint.zero, from = CGPoint.zero
    func mix(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) }
    func bend(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> CGFloat { let x: CGFloat = a.x - 2 * b.x + c.x, y: CGFloat = a.y - 2 * b.y + c.y; return hypot(x, y) }
    p.applyWithBlock { (e: UnsafePointer<CGPathElement>) -> Void in let q = e.pointee.points
      // The furthest a curve can be from its chords goes down with the square of their number.
      func steps(_ far: CGFloat) -> Int { let v: CGFloat = (far / off).squareRoot().rounded(.up); return min(max(Int(v), 1), 512) }
      switch e.pointee.type {
      case .moveToPoint: at = q[0]; from = at; move(at)
      case .addLineToPoint: at = q[0]; line(at)
      case .addQuadCurveToPoint:
        let a = at, b = q[0], d = q[1], n = steps(bend(a, b, d) / 4)
        for i in 1...n { let t = CGFloat(i) / CGFloat(n); line(mix(mix(a, b, t), mix(b, d, t), t)) }; at = d
      case .addCurveToPoint:
        let a = at, b = q[0], d = q[1], f = q[2], n = steps(max(bend(a, b, d), bend(b, d, f)) * 0.75)
        for i in 1...n { let t = CGFloat(i) / CGFloat(n), u = mix(a, b, t), v = mix(b, d, t), w = mix(d, f, t); line(mix(mix(u, v, t), mix(v, w, t), t)) }; at = f
      case .closeSubpath: close(); at = from
      @unknown default: break }
    }
  }
  private func strokes(_ blob: Int, fine: Bool) -> Strokes? {
    let key = blob * 2 + (fine ? 1 : 0); if let s = desk.strokes[key] { return s }
    if let s = stores.strokes(key) { if job.fetch != nil { desk.strokes[key] = s }; return s }
    guard let p = path(blob) else { return nil }
    var l: [SIMD4<Float>] = [], at = CGPoint.zero, from = CGPoint.zero
    // Level lines count too: in turned text they are not level any more.
    func add(_ q: CGPoint) { if q != at { l.append(SIMD4(Float(at.x), Float(at.y), Float(q.x), Float(q.y))) }; at = q }
    Self.flat(p, fine ? 0.0018 : 0.005, { if at != from { add(from) }; at = $0; from = $0 }, add, { add(from) }); if at != from { add(from) }
    let s = Strokes(l); stores.keep(s, key); return s
  }

  /// Draws small letters in plain colours. Works out how much of each pixel is covered from the outline itself, for all letters of a layer at once.
  /// Returns false when the text has to be drawn the usual way.
  func quickText(_ n: Node, _ c: CGContext) -> Bool {
    guard !Self.exactText, let gs = n.p.glyphs, !gs.isEmpty else { return false }
    let base = n.p.fills ?? [], table = n.p.styleTable ?? [:], ids = n.p.charStyles ?? [], m = c.ctm, k = sqrt(abs(m.a * m.d - m.b * m.c))
    func plain(_ l: [Paint]) -> Bool { l.allSatisfy { !$0.visible || $0.opacity <= 0 || $0.type == 0 && Self.blends[$0.blend] == nil } }
    var big: CGFloat = 0; for g in gs { big = max(big, g.size) }
    guard big * k <= Self.smallText, plain(base), table.values.allSatisfy(plain) else { return false }
    if n.p.lineLook != nil || n.p.lineLooks != nil, (n.p.decorations ?? []).contains(where: { let l = n.p.ruled($0.style); return l.kind > 0 || l.paints != nil }) { return false }
    let seen = c.boundingBoxOfClipPath.applying(m).integral; guard seen.width >= 1, seen.height >= 1, seen.width < 8192, seen.height < 8192 else { return seen.isEmpty }
    // Find the letters that show, and where.
    var found: [(style: Int, s: Strokes, t: CGAffineTransform)] = []; found.reserveCapacity(gs.count); var area = CGRect.null, one = true
    let lo = SIMD2(Float(seen.minX), Float(seen.minY)), hi = SIMD2(Float(seen.maxX), Float(seen.maxY))
    for g in gs where g.emoji.isEmpty {
      guard let s = strokes(g.blob, fine: g.size * k > 9), !s.lines.isEmpty else { continue }
      let t = (g.rotation == 0 ? CGAffineTransform(a: g.size, b: 0, c: 0, d: -g.size, tx: g.position.x, ty: g.position.y) : CGAffineTransform(translationX: g.position.x, y: g.position.y).rotated(by: g.rotation).scaledBy(x: g.size, y: -g.size)).concatenating(m)
      let b = CGRect(x: CGFloat(s.box.0), y: CGFloat(s.box.1), width: CGFloat(s.box.2 - s.box.0), height: CGFloat(s.box.3 - s.box.1)).applying(t)
      if Float(b.maxX) < lo.x || Float(b.minX) > hi.x || Float(b.maxY) < lo.y || Float(b.minY) > hi.y { continue }
      let id = g.char < ids.count ? ids[g.char] : 0, key = table[id] == nil ? 0 : id
      if key != found.last?.style, !found.isEmpty { one = false }; found.append((key, s, t)); area = area.union(b)
    }
    let marks = (n.p.decorations ?? []).map { d in (style: table[d.style] == nil ? 0 : d.style, rects: d.rects) }
    for d in marks { for r in d.rects { area = area.union(r.applying(m)) }; if let f = found.first, d.style != f.style { one = false } }
    area = area.insetBy(dx: -1, dy: -1).integral.intersection(seen); guard !area.isNull, area.width >= 1, area.height >= 1 else { return true }
    let sheet = desk.sheet; for id in one ? [found.first?.style ?? marks.first?.style ?? 0] : Array(Set(found.map(\.style) + marks.map(\.style))).sorted() {
      let paints = (table[id] ?? base).filter { $0.visible && $0.opacity > 0 }; guard !paints.isEmpty else { continue }
      sheet.start(area)
      for f in found where one || f.style == id { sheet.add(f.s.lines, f.t) }
      for d in marks where d.style == id { for r in d.rects { let p = [r.origin, CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)].map { SIMD2(Float($0.x), Float($0.y)) }
        sheet.add((0..<4).map { SIMD4(p[$0].x, p[$0].y, p[($0 + 1) % 4].x, p[($0 + 1) % 4].y) }, m) } }
      sheet.finish()
      for p in paints { sheet.with([p.color[0], p.color[1], p.color[2], p.color[3] * p.opacity], space, lasting: c.data == nil) { im in onDevice(c) { c.draw(im, in: area) } } }
      sheet.clear()
    }
    return true
  }

  /// How much of each pixel is covered. Every line adds the area to its right, row by row; adding up a row then gives the coverage.
  /// Its memory is used again for the next text. Between two texts all of it is zero, and only the part of each row that letters touch is ever looked at.
  final class Sheet {
    private(set) var w = 0, h = 0; private var row = 0, x: Float = 0, y: Float = 0, room = 0, rows = 0
    private var cells = UnsafeMutablePointer<Float>.allocate(capacity: 1), covered = UnsafeMutablePointer<UInt8>.allocate(capacity: 1), dots = UnsafeMutablePointer<UInt32>.allocate(capacity: 1), ends = UnsafeMutablePointer<SIMD2<Int32>>.allocate(capacity: 1)
    private var inks: [SIMD4<Double>: [UInt32]] = [:]
    static let none = SIMD2<Int32>(.max, -1), most = 1 << 21
    private func drop() { cells.deallocate(); covered.deallocate(); dots.deallocate(); ends.deallocate() }
    deinit { drop() }
    func start(_ r: CGRect) {
      w = Int(r.width); h = Int(r.height); row = w + 2; x = Float(r.minX); y = Float(r.maxY)
      if row * h > room || h > rows {
        drop(); room = max(row * h, room); rows = max(h, rows)
        cells = .allocate(capacity: room); cells.initialize(repeating: 0, count: room); covered = .allocate(capacity: room); dots = .allocate(capacity: room); dots.initialize(repeating: 0, count: room)
        ends = .allocate(capacity: rows); ends.initialize(repeating: Self.none, count: rows)
      }
    }
    /// Makes everything zero again. A very large text does not keep its memory.
    func clear() {
      if room > Self.most { drop(); room = 0; rows = 0; cells = .allocate(capacity: 1); covered = .allocate(capacity: 1); dots = .allocate(capacity: 1); ends = .allocate(capacity: 1); return }
      for y in 0..<h { let e = ends[y]; if e.y < 0 { continue }; let a = Int(e.x), n = min(Int(e.y) + 1, w) - a; if n > 0 { (dots + y * w + a).update(repeating: 0, count: n) }; ends[y] = Self.none }
    }
    /// Rows run from the top, device coordinates from the bottom.
    func add(_ l: [SIMD4<Float>], _ t: CGAffineTransform) {
      let a = Float(t.a), b = Float(-t.b), c = Float(t.c), d = Float(-t.d), tx = Float(t.tx) - x, ty = y - Float(t.ty), right = Float(w), h = h, row = row, down = Float(h), o = cells, ends = ends
      l.withUnsafeBufferPointer { l in
        for s in l {
          var x0 = a * s.x + c * s.y + tx, y0 = b * s.x + d * s.y + ty, x1 = a * s.z + c * s.w + tx, y1 = b * s.z + d * s.w + ty, way: Float = 1
          if y0 == y1 { continue }; if y0 > y1 { swap(&x0, &x1); swap(&y0, &y1); way = -1 }
          if y1 <= 0 || y0 >= down { continue }
          let slope = (x1 - x0) / (y1 - y0); if y0 < 0 { x0 -= y0 * slope; y0 = 0 }; y1 = min(y1, down)
          var x = x0, i = Int(y0), top = y0
          while top < y1, i < h {
            let bottom = min(Float(i + 1), y1), dy = bottom - top, next = x + slope * dy, share = dy * way, line = o + i * row
            let l = min(max(min(x, next), 0), right), r = min(max(max(x, next), 0), right), li = Int(l); var far = li + 1
            if r <= Float(li + 1) { let mid = (l + r) * 0.5 - Float(li); line[li] += share * (1 - mid); line[li + 1] += share * mid }
            else {     // crosses several pixels in this row
              let inv = 1 / (r - l), lf = l - Float(li), first = 0.5 * inv * (1 - lf) * (1 - lf), ri = Int(r.rounded(.up)), rf = r - Float(ri) + 1, last = 0.5 * inv * rf * rf
              line[li] += share * first
              if ri == li + 2 { line[li + 1] += share * (1 - first - last) }
              else { let second = inv * (1.5 - lf); line[li + 1] += share * (second - first); var k = li + 2; while k < ri - 1 { line[k] += share * inv; k += 1 }
                let before = second + Float(ri - li - 3) * inv; line[ri - 1] += share * (1 - before - last) }
              line[ri] += share * last; far = ri
            }
            let e = ends[i]; ends[i] = SIMD2(min(e.x, Int32(truncatingIfNeeded: li)), max(e.y, Int32(truncatingIfNeeded: far)))
            x = next; top = bottom; i += 1
          }
        } }
    }
    func finish() {
      for y in 0..<h { let e = ends[y]; if e.y < 0 { continue }; var sum: Float = 0; let from = cells + y * row, to = covered + y * w, a = Int(e.x), b = Int(e.y) + 1
        for x in a..<max(min(b, w), a) { sum += from[x]; to[x] = UInt8(min(abs(sum), 1) * 255 + 0.5) }
        (from + a).update(repeating: 0, count: b - a)
        // An outline that is not closed goes on to the end of the row.
        let rest = UInt8(min(abs(sum), 1) * 255 + 0.5); if rest > 0, b < w { (to + b).update(repeating: rest, count: w - b); ends[y].y = Int32(w - 1) } }
    }
    /// Every strength of a colour, worked out once.
    private func ink(_ c: [CGFloat]) -> [UInt32] {
      let key = SIMD4(Double(c[0]), Double(c[1]), Double(c[2]), Double(c[3])); if let l = inks[key] { return l }
      let l: [UInt32] = (0..<256).map { i in let a = Double(i) * min(max(key.w, 0), 1); func v(_ k: Int) -> UInt32 { UInt32((min(max(key[k], 0), 1) * a).rounded()) }; return v(2) | v(1) << 8 | v(0) << 16 | UInt32(a.rounded()) << 24 }
      if inks.count > 200 { inks = [:] }; inks[key] = l; return l
    }
    /// The letters in one colour, as a picture that is only good while `f` runs, unless it has to be `lasting`.
    func with(_ c: [CGFloat], _ space: CGColorSpace, lasting: Bool, _ f: (CGImage) -> Void) {
      let ink = ink(c)
      ink.withUnsafeBufferPointer { ink in for y in 0..<h { let e = ends[y]; if e.y < 0 { continue }; let from = covered + y * w, to = dots + y * w; for x in Int(e.x)..<max(min(Int(e.y) + 1, w), Int(e.x)) { to[x] = ink[Int(from[x])] } } }
      let n = w * h * 4
      guard let from = lasting ? CGDataProvider(data: Data(bytes: dots, count: n) as CFData) : CGDataProvider(dataInfo: nil, data: dots, size: n, releaseData: { _, _, _ in }),
        let im = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: from, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return }
      f(im)
    }
  }
  /// What one painter keeps to itself, so that threads need not ask each other for it.
  final class Desk { let sheet = Sheet(); var glaze: Glaze?, all: [CGPoint] = [], on: [CGPoint] = [], steps: [CGPoint] = [], strokes: [Int: Strokes] = [:], paths: [Int: CGPath] = [:], colors: [SIMD4<Double>: CGColor] = [:], era = -1 }

  /// An outline without the detail that is much finer than a pixel. Made once for each doubling of the zoom.
  final class Lean { let path: CGPath?; init(_ p: CGPath?) { path = p } }
  func lean(_ g: PathRef, _ n: Node, _ c: CGContext) -> CGPath? {
    let blobs = scene.doc.blobs, m = c.ctm, px = sqrt(abs(m.a * m.d - m.b * m.c))
    guard !Self.exactOutlines, px > 0, blobs.indices.contains(g.blob), blobs[g.blob].count > 500 else { return path(n, g) }
    let k = n.p.geoScale ?? 1, level = Int((log2(px * k)).rounded(.up)); guard level < 8, level > -30 else { return path(n, g) }
    let key = "\(g.blob)@\(level)" as NSString; var l = stores.leans.object(forKey: key)
    if l == nil {
      guard let whole = path(g.blob) else { return nil }
      let off = 0.05 / pow(2, CGFloat(level)), out = CGMutablePath(); var count = 0, at = CGPoint.zero, from = CGPoint.zero, held: CGPoint?, before = 0
      func put(_ p: CGPoint) { out.addLine(to: p); at = p; count += 1; held = nil }
      func end() { if let h = held, h != from { put(h) }; held = nil }
      Self.flat(whole, off, { end(); out.move(to: $0); at = $0; from = $0; count += 1 }, { if abs($0.x - at.x) < off && abs($0.y - at.y) < off { held = $0 } else { put($0) } }, { end(); out.closeSubpath(); at = from; count += 1 }); end()
      whole.applyWithBlock { _ in before += 1 }
      // Curves cost several lines each to draw, so a few more lines than curves is still a gain.
      l = Lean(count < before * 2 ? out.copy() : nil); stores.leans.setObject(l!, forKey: key, cost: 64 + (l!.path == nil ? 0 : count * 24))
    }
    guard let p = l?.path else { return path(n, g) }; guard k != 1 else { return p }
    var t = CGAffineTransform(scaleX: k, y: k); return p.copy(using: &t)
  }
}
