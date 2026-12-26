import Foundation
import CoreGraphics
import ImageIO

public final class Painter {
  let scene: Scene, archive: Archive
  let stores: Stores; var images: NSCache<NSString, CGImage> { stores.images }      // safe to use from any thread
  var job = Job(); let desk = Desk(); var plain: Plain?
  /// While a file is made: the layer that leaves out its own fills, and how pictures are taken.
  var bare: Node?, taking: Taking?
  /// How strong the canvas paints by itself just now, and the colours used, see Tint.
  var veil: CGFloat = 1, dots: [UInt32: CGImage] = [:]
  public var skipped: [String: Int] = [:], drawn = 0
  /// For tests: seconds spent on each kind of work, while `measuring`.
  public var measuring = false, costs: [String: Double] = [:]
  @inline(__always) func timed<T>(_ name: @autoclosure () -> String, _ f: () -> T) -> T {
    if !measuring { return f() }; let t = DispatchTime.now().uptimeNanoseconds; defer { costs[name(), default: 0] += Double(DispatchTime.now().uptimeNanoseconds - t) / 1e9 }; return f() }
  public init(_ s: Scene, _ a: Archive) { scene = s; archive = a; stores = Stores() }
  /// Another painter for the same file, for use on another thread. It must be given copies of layers, see Stores.
  init(sharing p: Painter) { scene = p.scene; archive = p.archive; stores = p.stores }
  /// ImageIO takes tens of milliseconds to set itself up on first use, so start that while the file is being read.
  static let warmUp: Void = DispatchQueue.global(qos: .userInitiated).async {
    if let s = CGImageSourceCreateWithData(Data(base64Encoded: "R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7")! as CFData, nil) { _ = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true] as CFDictionary) }
  }
  public func trim() { stores.trim() }
  /// For when the Mac is short of memory. Pictures and outlines are made again when they are next drawn.
  public func ease() { stores.ease() }

  /// A text layer being typed in. The window draws it instead.
  public weak var hiding: Node?
  /// Layers that are being dragged, by their serial number. The window shows a picture of them.
  public var lifted = Set<UInt64>()
  /// Outlines of masks met in the picture being drawn, and whether someone looks at them at all, see MaskLines.
  var rims: [MaskRim] = []; nonisolated(unsafe) public static var showsRims = false
  func path(_ blob: Int) -> CGPath? {
    if let p = desk.paths[blob] { return p }
    if let p = stores.path(blob) { if job.fetch != nil { desk.paths[blob] = p }; return p }
    guard blob >= 0 else { return scene.centres.path(blob) }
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
    // An outline that was added and undone is empty until it is done again.
    if ok || old { stores.keep(out, blob) }; return out
  }
  /// An image to decode, at the nearest size that is sharp enough rather than full resolution.
  public struct ImageRequest: Hashable, Sendable { let name: String, side: Int; var adjust: [Float]?, profile = ColorProfile.srgb; var key: NSString { "\(name)@\(side)\(adjust.map { "\($0)" } ?? "")\(profile == .p3 ? "p3" : "")" as NSString } }
  /// Results of decoding. nil means the image is absent or unreadable, so it is not asked for again.
  public typealias Decoded = [ImageRequest: CGImage?]
  /// State of one picture. The cache may drop images at any time, so a picture holds on to the ones it was given.
  /// `root` is what is being drawn. While the background of a see-through layer is drawn, `stop` is that layer: everything from there on is left out.
  /// `wires` draws outlines only, see Wires.
  struct Job { var slices = false, wires: Wires = [], held: Decoded = [:], missing = Set<ImageRequest>(), wanted: ((ImageRequest) -> Void)?, hurry = false, pause: (() -> Bool)?, cancelled = false
    var root: Node?, stop: Node?, skip: Node?, reached = false, ground: CGColor?
    /// For copies: gets the contents of one, or says that its layer has changed. Layers being drawn, from the page down, and those around `stop`.
    var fetch: ((Node) -> Bool)?, trail: [Node] = [], around: [Node] = [], claims = 0
    /// For patterns: the layers being repeated just now, and for copies how to get a layer that is repeated, with what it is a copy of.
    var weaving: [GUID] = [], source: ((GUID) -> (live: Node, copy: Node)?)?, sources: [GUID: (live: Node, copy: Node)] = [:]
    /// How wide the lines around masks are, see MaskLines. 0: they are drawn later. nil: not wanted.
    var rims: CGFloat? }
  /// Has the contents of a layer at hand. False means the picture is given up.
  func ready(_ n: Node) -> Bool {
    if n.isCopy { if !n.opened, job.fetch?(n) != true { job.cancelled = true } } else if !n.prepare(job.pause ?? { true }) { job.cancelled = true }
    return !job.cancelled
  }
  func kids(_ n: Node) -> [Node] { ready(n) ? n.children : [] }
  /// The layers around the one being drawn, from the nearest out. A copy does not know them itself.
  func around(_ n: Node) -> [Node] {
    if n.isCopy { return (job.trail.lastIndex { $0 === n }.map { Array(job.trail[..<$0]) } ?? job.trail).reversed() }
    var l: [Node] = [], up = n.parent; while let k = up { l.append(k); up = k.parent }; return l
  }

  /// How a file takes its pictures: smoothed, or pixel by pixel.
  enum Taking { case smooth, hard }
  /// A layer's paints. The one a file is made from can leave out its own.
  func paints(_ n: Node) -> [Paint] { n === bare ? [] : n.p.fills ?? [] }

  func image(_ name: String, _ pixels: CGFloat, _ adjust: [Float]? = nil) -> CGImage? {
    var side = taking == .hard ? 16384 : taking != nil && pixels > 2048 ? pixels <= 4096 ? 4096 : pixels <= 8192 ? 8192 : 16384 : pixels <= 128 ? 128 : pixels <= 256 ? 256 : pixels <= 512 ? 512 : pixels <= 1024 ? 1024 : 2048
    if side > 128, let own = stores.side(name), own > 0, own < side { side = Self.sides.first { $0 >= own } ?? side }     // see `decoded`
    let r = ImageRequest(name: name, side: side, adjust: adjust, profile: profile)
    if let h = job.held[r] { if h == nil { skipped["missing image", default: 0] += 1 }; return h }
    if let i = images.object(forKey: r.key) { job.held[r] = i; return i }
    // Pictures of a GIF follow one another fast and are small, so they are read here instead of leaving a gap.
    if Self.reel(name) != nil { let i = decoded(r); job.held.updateValue(i, forKey: r); return i }
    if job.missing.insert(r).inserted { job.wanted?(r) }; return nil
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
  func decoded(_ r: ImageRequest) -> CGImage? {
    if let i = images.object(forKey: r.key) { return i }
    // Asked for larger than it is, an image comes at its own size. So all sizes from there up are one and the same picture, which is decoded and held once.
    let own = side(of: r.name); guard own > 0, own < r.side, let least = Self.sides.first(where: { $0 >= own }), least < r.side else { return once(r) }
    return once(ImageRequest(name: r.name, side: least, adjust: r.adjust, profile: r.profile))
  }
  static let sides = [128, 256, 512, 1024, 2048]
  /// The name of one picture of a GIF, taken apart. nil for any other picture.
  public static func reel(_ name: String) -> (hash: String, frame: Int)? { guard name.utf8.count > 41, let k = name.lastIndex(of: "#"), let i = Int(name[name.index(after: k)...]) else { return nil }; return (String(name[..<k]), i) }
  let reels = Reels()
  /// When several threads want the same picture, one of them decodes it.
  private func once(_ r: ImageRequest) -> CGImage? {
    let k = "image \(r.key)" as NSString
    while !stores.claim(k) { if let i = images.object(forKey: r.key) { return i } }
    defer { stores.release(k) }; return images.object(forKey: r.key) ?? autoreleasepool { decode(r) }
  }
  /// The longer side of an image, from its head. 0 when it can't be read.
  private func side(of name: String) -> Int {
    let name = Self.reel(name)?.hash ?? name
    if let n = stores.side(name) { return n }
    let n: Int = autoreleasepool { guard let d = try? archive.picture("images/" + name), let s = CGImageSourceCreateWithData(d as CFData, nil), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any] else { return 0 }
      return max(p[kCGImagePropertyPixelWidth] as? Int ?? 0, p[kCGImagePropertyPixelHeight] as? Int ?? 0) }
    stores.keep(n, name); return n
  }
  private func decode(_ r: ImageRequest) -> CGImage? {
    var i: CGImage
    if let q = Self.reel(r.name) { guard let k = reels.picture(q.hash, q.frame, r.side, archive) else { return nil }; i = k }
    else { guard let d = try? archive.picture("images/" + r.name), let s = CGImageSourceCreateWithData(d as CFData, nil),
      let k = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: r.side, kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { return nil }; i = k }
    if let v = r.adjust { i = adjusted(i, v) }
    i = Backed.copy(i, r.profile.space) ?? i
    images.setObject(i, forKey: r.key, cost: i.bytesPerRow * i.height); return i
  }
  static let blends: [Int: CGBlendMode] = [2: .darken, 3: .multiply, 4: .plusDarker, 5: .colorBurn, 6: .lighten, 7: .screen, 8: .plusLighter, 9: .colorDodge, 10: .overlay,
    11: .softLight, 12: .hardLight, 13: .difference, 14: .exclusion, 15: .hue, 16: .saturation, 17: .color, 18: .luminosity]
  /// What the numbers of the design mean. Taken over at the start of every picture, together with the layers.
  private(set) var profile = ColorProfile.srgb, space = ColorProfile.srgb.space
  func wear(_ p: ColorProfile) { guard p != profile else { return }; profile = p; space = p.space; desk.colors = [:]; desk.glaze = nil; dots = [:] }
  func color(_ c: [CGFloat], _ o: CGFloat = 1) -> CGColor {
    let k = SIMD4(Double(c[0]), Double(c[1]), Double(c[2]), Double(c[3] * o)); if let q = desk.colors[k] { return q }
    let q = CGColor(colorSpace: space, components: [c[0], c[1], c[2], c[3] * o])!; if desk.colors.count > 500 { desk.colors = [:] }; desk.colors[k] = q; return q
  }

  func fill(_ c: CGContext, _ shape: CGPath, _ evenOdd: Bool, _ paints: [Paint], _ size: CGSize) {
    if measuring { let t = DispatchTime.now().uptimeNanoseconds; defer { if DispatchTime.now().uptimeNanoseconds - t > 1_000_000 { var n = 0; shape.applyWithBlock { _ in n += 1 }; costs["outline of \(n) parts, \(shape.boundingBox.applying(c.ctm).integral.size)", default: 0] += Double(DispatchTime.now().uptimeNanoseconds - t) / 1e9 } }
      timed("fill \(paints.first?.type ?? -1)") { measuring = false; fill(c, shape, evenOdd, paints, size); measuring = true }; return }
    if job.hurry, !job.missing.isEmpty, !paints.contains(where: \.pictured) { return }   // this picture will be drawn again
    for p in paints where p.visible && p.opacity > 0 {
      c.saveGState(); defer { c.restoreGState() }
      if let b = Self.blends[p.blend] { c.setBlendMode(b) }
      if p.type == 0 { paint(c, shape, evenOdd ? .evenOdd : .winding, p.color, p.opacity, blended: Self.blends[p.blend] != nil); continue }
      let open = plain; defer { plain = open }; clip(c, shape, evenOdd ? .evenOdd : .winding); if p.blend > 1 { plain = nil }
      let w = max(size.width, 0.001), h = max(size.height, 0.001)
      switch p.type {
      case 1, 2, 3, 4:
        guard !p.stops.isEmpty, abs(p.transform.a * p.transform.d - p.transform.b * p.transform.c) > 1e-9,
          let g = CGGradient(colorsSpace: space, colors: p.stops.map { color($0.0, p.opacity) } as CFArray, locations: p.stops.map(\.1)) else { continue }
        c.scaleBy(x: w, y: h); c.concatenate(p.transform.inverted())
        let o: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation], m = CGPoint(x: 0.5, y: 0.5)
        if p.type == 1 { c.drawLinearGradient(g, start: CGPoint(x: 0, y: 0.5), end: CGPoint(x: 1, y: 0.5), options: o) }
        else if p.type == 3 { turning(g, c) } else if p.type == 4 { diamond(g, c) }
        else { c.drawRadialGradient(g, startCenter: m, startRadius: 0, endCenter: m, endRadius: 0.5, options: o) }
      case 5, 7:     // of a video, its still picture
        guard let id = p.still else { continue }
        guard let im = image(id, imagePixels(p, size, c), p.adjust) else { continue }
        c.setAlpha(p.opacity); c.interpolationQuality = taking == .hard ? .none : taking == .smooth ? .high : .medium
        let iw = CGFloat(im.width), ih = CGFloat(im.height)
        var r = CGRect(x: 0, y: 0, width: w, height: h)
        if p.scaleMode == 0, abs(p.transform.a * p.transform.d - p.transform.b * p.transform.c) > 1e-9 {
          c.scaleBy(x: w, y: h); c.concatenate(p.transform.inverted()); r = CGRect(x: 0, y: 0, width: 1, height: 1)
        } else if p.scaleMode == 3 { r.size = CGSize(width: iw * p.scale * tileScale(p, iw), height: ih * p.scale * tileScale(p, iw)) }
        else { let s = p.scaleMode == 1 ? min(w / iw, h / ih) : max(w / iw, h / ih); r = CGRect(x: (w - iw * s) / 2, y: (h - ih * s) / 2, width: iw * s, height: ih * s) }
        c.translateBy(x: 0, y: r.minY + r.maxY); c.scaleBy(x: 1, y: -1); c.draw(im, in: r, byTiling: p.scaleMode == 3)
      case 8: pattern(p, size, c)
      default: skipped["paint type \(p.type)", default: 0] += 1 }
    }
  }
  /// The contents of anything smaller than this many pixels are left out. Half as much would have twice as many layers read when a large page opens. It must not depend on what has been read so far, or neighbouring squares would differ.
  nonisolated(unsafe) public static var smallest: CGFloat = 6
  public static let boxes: Set<String> = ["FRAME", "SYMBOL", "INSTANCE", "ROUNDED_RECTANGLE", "RECTANGLE", "SECTION", "ELLIPSE"]
  func tileScale(_ p: Paint, _ w: CGFloat) -> CGFloat { p.imageWidth > 0 && w > 0 ? p.imageWidth / w : 1 }
  public func draw(_ n: Node, _ c: CGContext) {
    if let h = hiding, h.serial == n.serial { return }; if !lifted.isEmpty, lifted.contains(n.serial) { return }
    if job.cancelled || job.reached { return }
    if n === job.stop { job.reached = true; return }; if n === job.skip { return }
    if let pause = job.pause, !pause() { job.cancelled = true; return }
    let p = n.p
    guard p.visible != false || job.wires.contains(.hidden), (p.opacity ?? 1) > 0, p.type != "VARIABLE", p.type != "VARIABLE_SET" else { return }
    if n.isSlice { slice(n, c); return }
    if !job.wires.isEmpty { wire(n, c); return }
    // Most layers of a page are too small or lie elsewhere: find out before touching the canvas.
    let size = p.size ?? .zero, page = p.type == "CANVAS", t = p.transform ?? .identity, m = c.ctm, px = sqrt(abs((m.a * m.d - m.b * m.c) * (t.a * t.d - t.b * t.c)))
    // The extent is a generous guess until everything inside has been read. What is painted must not depend on that: even a layer that lies wholly outside
    // the clip leaves a trace in a pixel that both cover in part. So a layer that only might reach in through its contents paints nothing itself.
    var own = true
    if !page {
      let seen = c.boundingBoxOfClipPath; if max(size.width, size.height) * px < 0.75 || !seen.intersects(n.extent.applying(t)) { return }
      if n.hasChildren, p.copies == nil, !seen.intersects(n.ownExtent.applying(t)) { own = false; if n.clips { return }; if n.needsSettling, !ready(n) || !seen.intersects(n.extent.applying(t)) { return } }
    }
    c.saveGState(); defer { c.restoreGState() }
    c.concatenate(t)
    drawn += 1; job.trail.append(n); defer { job.trail.removeLast() }
    let open = plain; defer { plain = open }
    if let b = Self.blends[p.blend ?? 0] { c.setBlendMode(b); plain = nil }
    let group = (p.opacity ?? 1) < 1 || Self.blends[p.blend ?? 0] != nil
    let simple = group && plain(n)
    let before = veil; defer { veil = before }; veil = 1
    if simple { veil = Self.blends[p.blend ?? 0] != nil ? min(p.opacity ?? 1, 0.9999) : p.opacity ?? 1; c.setAlpha(veil) } else if group { plain = nil; timed("group") { c.setAlpha(p.opacity ?? 1); c.beginTransparencyLayer(in: n.extent, auxiliaryInfo: nil); c.setBlendMode(.normal) } }
    defer { if group, !simple { timed("group") { c.endTransparencyLayer() } } }
    let fx = page ? [] : (p.effects ?? []).filter { $0.visible && (own || $0.type == 1 || Self.isLast($0)) }
    if !own, fx.isEmpty { return contents(n, c, px) }
    // Copies lie over each other from the first up.
    if let list = p.copies { for t in Copies.all(list, size) where !job.reached { c.saveGState(); c.concatenate(t); finished(n, c, px, fx.filter { $0.type != 2 }); c.restoreGState() }; return }
    finished(n, c, px, fx)
  }
  /// Painted in one go in one colour, so it can be faded without a picture of its own.
  private func plain(_ n: Node) -> Bool {
    let p = n.p; guard !n.hasChildren, p.type != "CANVAS", p.copies == nil, p.styleTable?.isEmpty ?? true, !(p.effects ?? []).contains(where: \.visible), (p.fillGeo?.count ?? 1) <= 1, (p.strokeGeo?.count ?? 1) <= 1, !(p.glyphs ?? []).contains(where: { !$0.emoji.isEmpty }) else { return false }
    let a = (p.fills ?? []).filter { $0.visible && $0.opacity > 0 }, b = (p.strokes ?? []).filter { $0.visible && $0.opacity > 0 }
    return a.count + b.count == 1 && (a + b)[0].type == 0 && Self.blends[(a + b)[0].blend] == nil
  }
  func path(_ n: Node, _ g: PathRef) -> CGPath? {
    guard let k = n.p.geoScale, k != 1 else { return path(g.blob) }
    var t = CGAffineTransform(scaleX: k, y: k); return path(g.blob)?.copy(using: &t)
  }
  /// The outlines a layer fills. A box without one is filled as a box.
  func fills(_ n: Node, _ c: CGContext) {
    let size = n.p.size ?? .zero
    if let list = fillGeometry(n) { for g in list { if let s = lean(g, n, c) { fill(c, s, g.evenOdd, paints(n, g), size) } } }
    else if Self.boxes.contains(n.p.type ?? "") { fill(c, box(n), false, paints(n), size) }
  }
  /// Everything inside a layer, from the back: shadows, what shows through it, fills, contents, border.
  func layers(_ n: Node, _ c: CGContext, _ scale: CGFloat, _ fx: [Effect]) {
    let p = n.p, size = p.size ?? .zero, page = p.type == "CANVAS", ctm = c.ctm, px = page ? scale : sqrt(abs(ctm.a * ctm.d - ctm.b * ctm.c))
    if !fx.isEmpty {
      if fx.contains(where: { $0.type == 1 }) {
        if contentsWithShadow(n, c, fx, px, { self.layers(n, $0, px, fx.filter { $0.type != 1 }) }) { return }
        timed("shadow") { dropShadows(n, c, fx, px) }
      }
      if let e = fx.first(where: { $0.type == 3 || $0.type == 8 }) { timed("backdrop") { backdrop(n, c, e, px) } }
    }
    let isWords = n.isWords; if !page, !isWords { fills(n, c) }
    let over = {
      if fx.isEmpty { return }
      self.timed("inner") { self.innerShadows(n, c, fx, px) }
      let through = fx.first { $0.type == 3 || $0.type == 8 }?.type     // of glass and background blur only the first one shows
      for e in fx { if e.type == 8 { if through == 8 { self.shine(n, c, e, px) } } else if e.type == 4 || e.type == 5 || e.type == 9 { self.skipped["effect type \(e.type)", default: 0] += 1 } }
    }
    if isWords { words(n, c, size, over) } else { over() }
    contents(n, c, px)
    if page { return }
    if !n.isCopy { weaves(n) }
    if p.strokeGeo == nil, Self.boxes.contains(p.type ?? "") { drawBorder(n, c) }
    storedBorder(n, c)
  }
  private func contents(_ n: Node, _ c: CGContext, _ px: CGFloat) {
    let p = n.p, size = p.size ?? .zero
    if p.type != "BOOLEAN_OPERATION", n.hasChildren, p.type == "CANVAS" || max(size.width, size.height) * px >= Self.smallest {
      c.saveGState(); let open = plain; defer { plain = open }
      if n.clips { timed("clip") { if let s = shape(n) { clip(c, s, rule(n)) } else { clip(c, CGPath(rect: CGRect(origin: .zero, size: size), transform: nil), nil) } } }
      var masked: Masked?
      let list = kids(n)
      if n.isCopy, job.stop == nil, !list.isEmpty, let (list, spots) = n.placed {
        let seen = c.boundingBoxOfClipPath, m = c.ctm, d = m.a * m.d - m.b * m.c
        if !seen.isEmpty { for s in spots where !s.misses(seen, d) { draw(list[s.at], c); if job.cancelled { break } } }
        c.restoreGState(); return
      }
      let order = n.stacked(list)
      for (i, k) in order.enumerated() {
        if k.p.mask == true, k.p.visible != false {
          if let m = masked { end(m, c) }; if job.rims != nil { keepRim(k, over: order[(i + 1)...]) }
          masked = begin(k, c)
        } else if let m = masked { if let into = m.into { if into === c { draw(k, c) } else { directly(into) { draw(k, into) } } } } else { draw(k, c) }
      }
      if let m = masked { end(m, c) }
      c.restoreGState()
    }
  }
  func text(_ n: Node, _ c: CGContext, _ size: CGSize) {
    if measuring { timed("text") { measuring = false; text(n, c, size); measuring = true }; return }
    if job.hurry, !job.missing.isEmpty, !(n.p.fills ?? []).contains(where: \.pictured), n.p.styleTable == nil { return }
    // Below about 3 device pixels letters are unreadable: draw one soft bar per line instead.
    let m = c.ctm, k = sqrt(abs(m.a * m.d - m.b * m.c))
    if let gs = n.p.glyphs, let big = gs.map(\.size).max(), big * k < 3 {
      guard let f = (n.p.fills ?? []).first(where: { $0.visible && $0.type == 0 }) else { return }
      var y = CGFloat.nan, x0: CGFloat = 0, x1: CGFloat = 0, bars: [CGRect] = []
      for g in gs {
        if g.position.y != y { if !y.isNaN { bars.append(CGRect(x: x0, y: y - big * 0.5, width: x1 - x0, height: big * 0.5)) }; y = g.position.y; x0 = g.position.x; x1 = x0 }
        x0 = min(x0, g.position.x); x1 = max(x1, g.position.x + g.size * 0.5)
      }
      if !y.isNaN { bars.append(CGRect(x: x0, y: y - big * 0.5, width: x1 - x0, height: big * 0.5)) }
      if Self.exactTints { c.setFillColor(color(f.color, f.opacity * 0.4)); c.fill(bars); return }
      c.saveGState(); for b in bars { paint(c, CGPath(rect: b, transform: nil), .winding, f.color, f.opacity * 0.4, blended: false); c.restoreGState(); c.saveGState() }; c.restoreGState(); return
    }
    guard n.p.glyphs != nil else { skipped["text without outlines", default: 0] += 1; return }
    let table = n.p.styleTable ?? [:], base = n.p.fills ?? []
    if !quickText(n, c) { for l in ownLines(n) { fill(c, l.path, false, l.paints, size) }; for (id, s) in runs(n, all: false).sorted(by: { $0.key < $1.key }) { fill(c, s, false, table[id] ?? base, size) } }
    for g in n.p.glyphs ?? [] where !g.emoji.isEmpty { emoji(g, c) }
  }
  /// Letters and the lines drawn with them, joined by style.
  /// `all`: with the lines that have paints of their own.
  func runs(_ n: Node, all: Bool = true) -> [Int: CGMutablePath] {
    let gs = n.p.glyphs ?? [], ids = n.p.charStyles ?? [], table = n.p.styleTable ?? [:]
    var runs: [Int: CGMutablePath] = [:]
    for g in gs {
      if !g.emoji.isEmpty { continue }
      guard let s = path(g.blob) else { continue }
      let t = CGAffineTransform(translationX: g.position.x, y: g.position.y).rotated(by: g.rotation).scaledBy(x: g.size, y: -g.size)
      let id = g.char < ids.count ? ids[g.char] : 0
      let key = table[id] == nil ? 0 : id
      if runs[key] == nil { runs[key] = CGMutablePath() }
      runs[key]!.addPath(s, transform: t)
    }
    for d in n.p.decorations ?? [] { let key = table[d.style] == nil ? 0 : d.style, look = n.p.ruled(d.style); if !all, look.paints != nil { continue }
      if runs[key] == nil { runs[key] = CGMutablePath() }; if look.kind > 0 { runs[key]!.addPath(Underline.path(d.rects, look.kind)) } else { runs[key]!.addRects(d.rects) } }
    return runs
  }
  /// Lines under letters that have paints of their own. They lie behind the letters.
  func ownLines(_ n: Node) -> [(path: CGPath, paints: [Paint])] {
    guard n.p.lineLook != nil || n.p.lineLooks != nil else { return [] }
    return (n.p.decorations ?? []).compactMap { d in let look = n.p.ruled(d.style); guard let l = look.paints else { return nil }
      let p = CGMutablePath(); if look.kind > 0 { p.addPath(Underline.path(d.rects, look.kind)) } else { p.addRects(d.rects) }; return (p, l) } }
  func letters(_ n: Node) -> CGPath { let all = CGMutablePath(); for r in runs(n).values { all.addPath(r) }; return all }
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
  /// `fetch` gets the contents of a copied layer. `wanted` hears of each missing image at once, so its decoding need not wait for the rest of the picture.
  public func draft(_ page: Node, _ region: CGRect, scale: CGFloat, with held: Decoded = [:], pause: (() -> Bool)? = nil, fetch: ((Node) -> Bool)? = nil, source: ((GUID) -> (live: Node, copy: Node)?)? = nil, wanted: ((ImageRequest) -> Void)? = nil, wires: Wires = [], rims: CGFloat? = nil) -> (image: CGImage, missing: Set<ImageRequest>, held: Decoded)? {
    pass(page, region, scale, Job(slices: fetch != nil, wires: wires, held: held, wanted: wanted, pause: pause, fetch: fetch, source: source, rims: rims))
  }
  func pass(_ page: Node, _ region: CGRect, _ scale: CGFloat, _ j: Job) -> (image: CGImage, missing: Set<ImageRequest>, held: Decoded)? {
    if j.fetch == nil { wear(scene.profile) }     // for copies the engine has done it
    let w = Int((region.width * scale).rounded(.up)), h = Int((region.height * scale).rounded(.up))
    // Squares for the screen come one after the other in one size. Anything else gets a canvas of its own.
    let slab = j.fetch != nil && !Self.exactPlains ? stores.slabs.get(w, h, space) : nil; var kept = false; defer { if let slab, !kept { stores.slabs.back(slab) } }
    guard w > 0, h > 0, w * h < 100_000_000, let c = slab?.canvas ?? CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
    // A pause can let another picture be drawn in the middle of this one.
    let outer = job, old = rims; job = j; if j.rims != nil { rims = [] }; defer { job = outer; if outer.rims != nil { rims = old } }
    let era = stores.era; if desk.era != era { desk.era = era; desk.strokes = [:]; desk.paths = [:] }     // only filled by painters that draw copies
    let ground = page === bare ? CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0) : color(page.ground); job.root = page; job.ground = ground
    c.saveGState(); defer { c.restoreGState() }
    c.setFillColor(ground); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
    c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: scale, y: -scale); c.translateBy(x: -region.minX, y: -region.minY)
    directly(c) { draw(page, c) }; if job.cancelled { return nil }
    if let e = job.rims, e > 0 { c.restoreGState(); c.saveGState(); ink(c, region, scale, e) }
    if let im = slab?.image() { kept = true; return (im, job.missing, job.held) }; return c.makeImage().map { ($0, job.missing, job.held) }
  }
}
