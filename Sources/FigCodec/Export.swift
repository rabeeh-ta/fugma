import Foundation
import CoreGraphics
import ImageIO

/// One file to make from a layer.
public struct ExportSpec: Equatable, Sendable {
  public enum Format: String, CaseIterable, Sendable { case png = "PNG", jpg = "JPG", svg = "SVG", pdf = "PDF"
    public var ending: String { rawValue.lowercased() }
    public var vector: Bool { self == .svg || self == .pdf } }
  public enum Size: Equatable, Sendable { case times(CGFloat), width(CGFloat), height(CGFloat) }
  public var format = Format.png, size = Size.times(1), suffix = "", alone = true, box = false, quality: CGFloat = 0.9
  /// Pictures keep hard pixels (false), or are smoothed with care (true). nil: the file says nothing.
  public var smooth: Bool? = true
  /// SVG only: every layer carries its name.
  public var ids = false
  /// SVG only: letters become shapes, or stay words that can be edited. And whether strokes inside or outside become plain shapes, or stay strokes under a mask.
  public var outline = true, simple = true
  /// The profile of the file that is made. `print` stands in some files and can't be made here: those keep it, and get the one of the design.
  public enum Profile: Equatable, Sendable { case design, srgb, p3, print }
  public var profile = Profile.design
  func profile(in d: ColorProfile) -> ColorProfile { switch profile { case .srgb: .srgb; case .p3: .p3; default: d } }
  public init(_ f: Format = .png, _ s: Size = .times(1), suffix: String = "") { format = f; size = s; self.suffix = suffix }
  /// SVG and PDF files always come in the size of the design.
  func scale(_ r: CGRect) -> CGFloat { if format.vector { return 1 }; switch size { case .times(let v): return v; case .width(let v): return v / max(r.width, 0.01); case .height(let v): return v / max(r.height, 0.01) } }
}
extension ExportSpec.Size {
  /// "2x", "512w" or "512h", as they are typed. A number alone is a scale.
  public init?(_ s: String) {
    var t = s.lowercased().filter { !$0.isWhitespace }.replacingOccurrences(of: ",", with: "."); var kind: Character = "x"; if let c = t.last, "xwh".contains(c) { kind = c; t.removeLast() }
    guard !t.isEmpty, t.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }), let v = Double(t), v.isFinite, v > 0, v < 1e5 else { return nil }; self = kind == "w" ? .width(v) : kind == "h" ? .height(v) : .times(v) }
  public var word: String { func n(_ v: CGFloat) -> String { let r = (v * 100).rounded() / 100; return r == r.rounded() ? "\(Int(r))" : "\(r)" }; switch self { case .times(let v): return n(v) + "x"; case .width(let v): return n(v) + "w"; case .height(let v): return n(v) + "h" } }
}
extension ExportSpec {
  /// Where a layer's file goes: a slash in its name makes folders. Nothing in a name can lead out of the chosen folder.
  public static func path(_ name: String, _ tail: String = "") -> (folders: [String], file: String) {
    func plain(_ s: some StringProtocol, _ most: Int) -> String { String(s.map { "/:\\\n\r\0".contains($0) ? "-" : $0 }.prefix(most)) }
    var l = name.split(separator: "/").map { plain($0, 120).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && $0 != "." && $0 != ".." }.map { $0.hasPrefix(".") ? "Layer" + $0 : $0 }
    let last = l.popLast() ?? "Layer"; return (l, last + plain(tail, 60)) }
}
public struct ExportProblem: Error { public let message: String }
public struct Exported { public let data: Data, size: CGSize
  /// What a vector file holds as pictures, and what looks different in it.
  public let pictures: [String: Int], different: [String: Int] }

extension Scene {
  /// The export settings a designer saved with a layer. Formats Tern can't make are left out.
  public func exports(_ n: Node) -> [ExportSpec] {
    guard let l = (try? shown(n, ["exportSettings"]))?["exportSettings"] as? [[String: Any]] else { return [] }
    return l.compactMap { ExportSpec(raw: $0) }
  }
}
extension ExportSpec {
  /// One setting as the file has it, or nil for a format that can't be made here.
  init?(raw d: [String: Any]) {
    let kinds: [String: ExportSpec.Format] = ["PNG": .png, "JPEG": .jpg, "SVG": .svg, "PDF": .pdf]
    guard let f = kinds[d["imageType"] as? String ?? "PNG"] else { return nil }
    var s = ExportSpec(f); s.suffix = d["suffix"] as? String ?? ""; s.alone = d["contentsOnly"] as? Bool ?? true; s.box = d["useAbsoluteBounds"] as? Bool ?? false
    func number(_ v: Any?) -> CGFloat? { (v as? NSNumber).map { CGFloat($0.doubleValue) } ?? (v as? CGFloat) }
    if let q = number(d["quality"]), q > 0, q <= 1 { s.quality = q }; s.smooth = d["useBicubicSampler"] as? Bool; s.ids = d["svgIDMode"] as? String == "ALWAYS"
    // The words for the second one are the other way round in the file: whether strokes are forced under masks. No file here has either of them switched.
    s.outline = d["svgOutlineText"] as? Bool ?? true; s.simple = !(d["svgForceStrokeMasks"] as? Bool ?? false)
    s.profile = ["SRGB": .srgb, "DISPLAY_P3_V4": .p3, "CMYK": .print][d["colorProfile"] as? String ?? ""] ?? .design
    if let c = d["constraint"] as? [String: Any], let v = number(c["value"]), v > 0 { let t = c["type"] as? String ?? ""; s.size = t.hasSuffix("WIDTH") ? .width(v) : t.hasSuffix("HEIGHT") ? .height(v) : .times(v) }
    self = s
  }
}

extension Painter {
  func ground(of page: Node) -> [CGFloat] { page.ground }
  /// The box a file made from this layer covers, in the layer's own coordinates: the layer, and what it paints outside itself.
  func painted(_ n: Node, from start: CGRect? = nil) -> CGRect {
    let p = n.p; var r = start ?? CGRect(origin: .zero, size: p.size ?? .zero)
    if (p.strokes ?? []).contains(where: { $0.visible && $0.opacity > 0 }) {
      if let g = scene.lineGeo(n) { for q in g where p.strokeSide != 1 { if let b = path(n, q)?.boundingBoxOfPath, !b.isNull { r = r.union(b) } } }
      else if Self.boxes.contains(p.type ?? ""), p.strokeSide != 1, let b = border(n) { r = r.union(b.path.boundingBoxOfPath) }
      if let l = scene.letterLine(n), l.side != 1 { let b = l.line.boundingBoxOfPath; if !b.isNull { r = r.union(b) } } }
    if !n.clips, p.type != "BOOLEAN_OPERATION" { var mask: CGRect?     // what lies over a mask shows only inside it
      for k in n.children where k.p.visible != false && !k.isSlice { let b = painted(k).applying(k.p.transform ?? .identity); if k.p.mask == true { mask = b; continue }; let seen = mask.map(b.intersection) ?? b; if !seen.isNull { r = r.union(seen) } } }
    let whole = r
    for e in p.effects ?? [] where e.visible {
      if e.type == 1 { let d = e.radius + e.spread; r = r.union(whole.offsetBy(dx: e.offset.x, dy: e.offset.y).insetBy(dx: -d, dy: -d)) } else if e.type == 2 || e.type == 6 && e.extra?.clip != true { r = r.union(whole.insetBy(dx: -e.radius, dy: -e.radius)) } }
    return r
  }
  /// The letters, lines and emoji of a text, without the empty room of its box. nil when nothing is drawn.
  private func written(_ n: Node) -> CGRect? {
    guard let g = n.p.glyphs else { return CGRect(origin: .zero, size: n.p.size ?? .zero) }; let l = letters(n); var r = l.isEmpty ? CGRect.null : l.boundingBoxOfPath
    for e in g where !e.emoji.isEmpty { r = r.union(CGRect(x: e.position.x, y: e.position.y - e.size, width: e.size * 1.2, height: e.size * 1.2)) }; return r.isNull ? nil : r }
  /// What a file made from this layer covers, on the page.
  private func covers(_ n: Node, _ s: ExportSpec) -> CGRect {
    if n.p.type == "CANVAS" { return n.children.filter { $0.p.visible != false && !$0.isSlice }.reduce(CGRect.null) { $0.union(painted($1).applying($1.p.transform ?? .identity)) } }
    if s.box || n.isSlice { return n.pageFrame }
    // Whole pixels, or the letters would come out soft.
    if n.p.type == "TEXT" || n.p.type == "TEXT_PATH" { return written(n).map { painted(n, from: $0).applying(n.toPage).integral } ?? .null }
    return painted(n).applying(n.toPage) }
  /// Makes one file. Use a painter of its own, so tiles being drawn are not disturbed.
  public func export(_ n: Node, _ s: ExportSpec, pause: (() -> Bool)? = nil) throws -> Exported {
    let what = subject(n, s), up = what.parent?.toPage ?? .identity, region = covers(n, s), k = s.scale(region); bare = scene.hidesFill(n) ? n : nil; taking = s.smooth ?? true ? .smooth : .hard; defer { bare = nil; taking = nil }
    guard region.width > 0, region.height > 0, region.width.isFinite, region.height.isFinite else { throw ExportProblem(message: "This layer has no size") }
    if s.format.vector { return try vector(what, up, region, k, s, pause) }
    guard region.width * k * region.height * k < 100_000_000, max(region.width, region.height) * k < 20_000 else { throw ExportProblem(message: "Too large as a picture at this size") }
    var im: CGImage?
    if s.alone, what.p.type != "CANVAS" { im = sheet(what, up, region, k, pause) } else { var top = n; while let u = top.parent { top = u }; im = render(top, region, scale: k, pause: pause) }
    guard var im else { throw ExportProblem(message: "It couldn’t be drawn") }
    if s.format == .jpg {   // there is nothing see-through in a JPG
      guard let c = CGContext(data: nil, width: im.width, height: im.height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { throw ExportProblem(message: "There isn’t enough memory") }
      let r = CGRect(x: 0, y: 0, width: im.width, height: im.height); c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(r); c.draw(im, in: r); if let j = c.makeImage() { im = j } }
    im = turned(im, s.profile(in: profile))
    // "Assets exported as images from Figma have a DPI of 72. To calculate the DPI of an image exported at scale, multiply 72 by the chosen scale": https://help.figma.com/hc/en-us/articles/13402894554519
    var dots: CGFloat = 72; if case .times(let v) = s.size { dots *= v }
    guard let d = Self.file(im, s.format == .jpg ? "public.jpeg" : "public.png", s.quality, dots: dots) else { throw ExportProblem(message: "It couldn’t be written") }
    return Exported(data: d, size: CGSize(width: im.width, height: im.height), pictures: [:], different: [:])
  }
  /// Several layers in one file, each where it stands, from back to front: what Copy as PNG and Copy as SVG make of a selection.
  public func export(together l: [Node], _ s: ExportSpec, pause: (() -> Bool)? = nil) throws -> Exported {
    let l = scene.tops(l); guard let one = l.first else { throw ExportProblem(message: "Nothing is selected") }; if l.count == 1 { return try export(one, s, pause: pause) }
    let r = l.reduce(CGRect.null) { let c = covers($1, s); return c.width > 0 && c.height > 0 ? $0.union(c) : $0 }, k = s.scale(r), ups = l.map { subject($0, s) }.map { ($0, $0.parent?.toPage ?? .identity) }
    guard !r.isNull, r.width > 0, r.height > 0, r.width.isFinite, r.height.isFinite else { throw ExportProblem(message: "These layers have no size") }
    taking = s.smooth ?? true ? .smooth : .hard; defer { taking = nil }
    if s.format.vector {
      let size = CGSize(width: r.width * k, height: r.height * k), to = CGAffineTransform(translationX: -r.minX, y: -r.minY).concatenating(CGAffineTransform(scaleX: k, y: k))
      let made: Exported? = complete(one, pause) {
        let svg = s.format == .svg ? SVGPen(size) : nil; svg?.ids = s.ids; guard let pen: Pen = svg ?? PDFPen(size) else { return nil }; pen.profiles = (profile, s.profile(in: profile)); var pictures: [String: Int] = [:], different: [String: Int] = [:]
        for (n, up) in ups { job.root = n; let w = VectorWalk(self, pen, n, k); w.spec = s; pen.moved(up.concatenating(to)) { w.layer(n) }; pictures.merge(w.pictures, uniquingKeysWith: +); different.merge(w.different, uniquingKeysWith: +) }
        if let q = pen as? PDFPen, q.faded > 0 { pictures["gradient fade"] = q.faded }; return Exported(data: pen.finish(), size: size, pictures: pictures, different: different) }
      guard let made else { throw ExportProblem(message: "It couldn’t be drawn") }; return made }
    guard r.width * k * r.height * k < 100_000_000, max(r.width, r.height) * k < 20_000 else { throw ExportProblem(message: "Too large as a picture at this size") }
    let w = max(Int((r.width * k - 0.01).rounded(.up)), 1), h = max(Int((r.height * k - 0.01).rounded(.up)), 1)
    let im: CGImage? = complete(one, pause) {
      guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
      c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: k, y: -k); c.translateBy(x: -r.minX, y: -r.minY)
      for (n, up) in ups { c.saveGState(); c.concatenate(up); job.root = n; draw(n, c); c.restoreGState() }; return c.makeImage() }
    var dots: CGFloat = 72; if case .times(let v) = s.size { dots *= v }
    guard let im, let d = Self.file(turned(im, s.profile(in: profile)), s.format == .jpg ? "public.jpeg" : "public.png", s.quality, dots: dots) else { throw ExportProblem(message: "It couldn’t be drawn") }
    return Exported(data: d, size: CGSize(width: w, height: h), pictures: [:], different: [:]) }
  /// How many pixels, or points in a vector file, the file made from this layer has.
  public func measure(_ n: Node, _ s: ExportSpec) -> CGSize { let r = covers(n, s), k = s.scale(r); guard r.width > 0, r.height > 0, r.width.isFinite, r.height.isFinite else { return .zero }
    return s.format.vector ? CGSize(width: r.width * k, height: r.height * k) : CGSize(width: max((r.width * k - 0.01).rounded(.up), 1), height: max((r.height * k - 0.01).rounded(.up), 1)) }
  /// How large Copy as PNG makes a picture: as the largest export setting of these layers says, else as Pixel preview does while that is on, else twice the size.
  /// "Copy As PNG now defaults to 2x … You can control the PNG copy multiplier by adding an export setting (the largest multiplier will be used), or by copying when in Pixel Preview mode": Figma's release notes, 15 October 2020.
  public func copyScale(_ l: [Node], preview: Int) -> CGFloat {
    let set = l.flatMap { n in scene.exports(n).filter { !$0.format.vector }.map { $0.scale(covers(n, $0)) } }.filter { $0.isFinite && $0 > 0 }; return set.max() ?? (preview > 0 ? CGFloat(preview) : 2) }
  /// How the file will look, no larger than `most`. For the panel, so it never costs what the file itself does.
  public func preview(_ n: Node, _ s: ExportSpec, in most: CGSize, pause: (() -> Bool)? = nil) -> CGImage? {
    let r = covers(n, s); guard r.width > 0, r.height > 0, r.width.isFinite, r.height.isFinite else { return nil }; let k = min(most.width / r.width, most.height / r.height)
    bare = scene.hidesFill(n) ? n : nil; taking = s.smooth ?? true ? .smooth : .hard; defer { bare = nil; taking = nil }
    let what = subject(n, s); if s.alone || s.format == .pdf, what.p.type != "CANVAS" { return sheet(what, what.parent?.toPage ?? .identity, r, k, pause).map { turned($0, s.profile(in: profile)) } }; var top = n; while let u = top.parent { top = u }; return render(top, r, scale: k, pause: pause).map { turned($0, s.profile(in: profile)) } }
  /// The same picture in another profile.
  func turned(_ im: CGImage, _ p: ColorProfile) -> CGImage { Self.turned(im, p) }
  static func turned(_ im: CGImage, _ p: ColorProfile) -> CGImage {
    guard im.colorSpace?.model == .rgb, ColorProfile.of(im.colorSpace) != p, let c = CGContext(data: nil, width: im.width, height: im.height, bitsPerComponent: 8, bytesPerRow: 0, space: p.space, bitmapInfo: im.bitmapInfo.rawValue) else { return im }
    c.setBlendMode(.copy); c.interpolationQuality = .none; c.draw(im, in: CGRect(x: 0, y: 0, width: im.width, height: im.height)); return c.makeImage() ?? im }
  /// A layer as a picture, and the part of the page it covers.
  public func raster(_ n: Node, scale k: CGFloat, pause: (() -> Bool)? = nil) throws -> (photo: Photo, frame: CGRect) {
    let r = painted(n).applying(n.toPage).integral; guard r.width > 0, r.height > 0, r.width.isFinite, r.height.isFinite else { throw Refusal(message: "This layer has no size") }
    let s = min(k, CGFloat(Photo.largest) / max(r.width, r.height)); guard let im = sheet(n, n.parent?.toPage ?? .identity, r, s, pause), let d = Self.file(im, "public.png") else { throw Refusal(message: "It couldn’t be drawn") }
    return (try Photo(d, name: n.p.name ?? "Image"), r) }
  static func file(_ im: CGImage, _ type: String, _ quality: CGFloat = 0.9, dots: CGFloat? = nil) -> Data? {
    let d = NSMutableData(); guard let w = CGImageDestinationCreateWithData(d, type as CFString, 1, nil) else { return nil }
    var look: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]; if let dots { look[kCGImagePropertyDPIWidth] = dots; look[kCGImagePropertyDPIHeight] = dots }
    CGImageDestinationAddImage(w, im, look as CFDictionary); return CGImageDestinationFinalize(w) ? d as Data : nil
  }
  /// Draws until every image it needs has been read.
  func complete<T>(_ n: Node, _ pause: (() -> Bool)?, _ f: () -> T?) -> T? {
    let outer = job; defer { job = outer }; var held = Decoded(); wear(scene.profile)
    while true {
      job = Job(held: held, pause: pause, root: n); let r = f(); if job.cancelled { return nil }; if job.missing.isEmpty { return r }
      held.merge(job.held) { $1 }; held.merge(decode(job.missing)) { $1 }
    }
  }
  private func sheet(_ n: Node, _ up: CGAffineTransform, _ r: CGRect, _ k: CGFloat, _ pause: (() -> Bool)?) -> CGImage? {
    let w = max(Int((r.width * k - 0.01).rounded(.up)), 1), h = max(Int((r.height * k - 0.01).rounded(.up)), 1)
    return complete(n, pause) {
      guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
      c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: k, y: -k); c.translateBy(x: -r.minX, y: -r.minY); c.concatenate(up); draw(n, c); return c.makeImage() }
  }
  private func vector(_ n: Node, _ up: CGAffineTransform, _ r: CGRect, _ k: CGFloat, _ s: ExportSpec, _ pause: (() -> Bool)?) throws -> Exported {
    // With the layers that overlap, or a whole page: everything on the page that reaches into the box.
    var top = n; while let u = top.parent { top = u }; let all = n.p.type == "CANVAS" || !s.alone && s.format == .svg && top.p.type == "CANVAS"
    let size = CGSize(width: r.width * k, height: r.height * k), at = (all ? .identity : up).concatenating(CGAffineTransform(translationX: -r.minX, y: -r.minY)).concatenating(CGAffineTransform(scaleX: k, y: k))
    let made: Exported? = complete(all ? top : n, pause) {
      let svg = s.format == .svg ? SVGPen(size) : nil; svg?.ids = s.ids; guard let pen: Pen = svg ?? PDFPen(size) else { return nil }; pen.profiles = (profile, s.profile(in: profile))
      let w = VectorWalk(self, pen, all ? top : n, k); w.spec = s; pen.moved(at) { if all { w.page(top, r) } else { w.layer(n) } }
      if let q = pen as? PDFPen, q.faded > 0 { w.pictures["gradient fade"] = q.faded }; return Exported(data: pen.finish(), size: size, pictures: w.pictures, different: w.different) }
    guard let made else { throw ExportProblem(message: "It couldn’t be drawn") }; return made
  }
}

/// Where vector drawing goes. Coordinates run down, as in a design.
protocol Pen: AnyObject {
  /// What is drawn in `f` belongs to a layer of this name.
  func named(_ s: String, _ f: () -> Void)
  func moved(_ t: CGAffineTransform, _ f: () -> Void)
  func together(_ opacity: CGFloat, _ blend: Int, _ f: () -> Void)
  func clipped(_ p: CGPath, _ rule: CGPathFillRule, _ f: () -> Void)
  func fill(_ p: CGPath, _ rule: CGPathFillRule, _ c: [CGFloat], _ opacity: CGFloat)
  /// `t` turns gradient coordinates, 0 to 1, into those of the layer.
  func blend(_ p: CGPath, _ rule: CGPathFillRule, _ g: Paint, _ t: CGAffineTransform)
  func picture(_ im: CGImage, _ r: CGRect, _ opacity: CGFloat)
  /// These say whether the format can do it. Words as words; a stroke inside or outside a shape, twice as wide under a mask; colors that turn or spread as a diamond; blurring what is behind a shape.
  func say(_ s: Saying, _ size: CGSize) -> Bool
  func edge(_ p: CGPath, _ r: CGPathFillRule, inside: Bool, _ e: Edge, _ g: Paint, _ t: CGAffineTransform) -> Bool
  func around(_ p: CGPath, _ r: CGPathFillRule, _ g: Paint, _ t: CGAffineTransform) -> Bool
  func behind(_ p: CGPath, _ r: CGPathFillRule, _ sigma: CGFloat) -> Bool
  /// What the numbers of the design mean, and what those in the file are to mean.
  var profiles: (from: ColorProfile, to: ColorProfile) { get set }
  /// Blend modes the file format has no name for.
  var unknown: Set<Int> { get }
  func finish() -> Data
}

/// Goes through a layer the way `draw` does and keeps shapes as shapes. What a vector file has no words for becomes a picture, and is counted.
final class VectorWalk {
  let painter: Painter, pen: Pen, root: Node, detail: CGFloat; var pictures: [String: Int] = [:], different: [String: Int] = [:]
  private var scales: [CGFloat] = [1]
  /// How the file is wanted.
  var spec = ExportSpec(.svg)
  init(_ p: Painter, _ o: Pen, _ r: Node, _ k: CGFloat) { painter = p; pen = o; root = r; detail = min(max(2, k), 4) }

  /// Paints part of a layer as a picture, at twice its size.
  private func shot(_ name: String?, _ area: CGRect, soft: CGFloat = 0, _ f: (CGContext, CGFloat) -> Void) {
    guard !area.isNull, area.width > 0, area.height > 0 else { return }
    let k = min(detail * scales.last!, soft > 0 ? max(16 / soft, 0.5) : .infinity, (16_000_000 / (area.width * area.height)).squareRoot()), grid = CGAffineTransform(scaleX: k, y: -k), r = area.applying(grid).integral
    guard k > 0, let s = painter.surface(r) else { return }
    s.concatenate(grid); f(s, k); guard let d = s.data?.assumingMemoryBound(to: UInt32.self) else { return }
    let all = s.bytesPerRow / 4 * s.height; var i = 0; while i < all, d[i] == 0 { i += 1 }; guard i < all, let im = s.makeImage() else { return }
    if let name { pictures[name, default: 0] += 1 }; pen.picture(im, r.applying(grid.inverted()), 1)
  }
  private func area(_ n: Node) -> CGRect { painter.painted(n).insetBy(dx: -2, dy: -2) }
  private func mixed(_ b: Int?, _ o: CGFloat, _ f: () -> Void) {
    let b = Painter.blends[b ?? 0] == nil ? 0 : b ?? 0; if b == 0, o >= 1 { return f() }
    // The nearest modes both formats know. They agree where it matters most: black adds nothing, white takes nothing away.
    if pen.unknown.contains(b) { different["blend mode", default: 0] += 1; return pen.together(o, b == 8 ? 7 : 3, f) }
    pen.together(o, b, f)
  }

  /// The page's color and the layers that reach into `r`.
  func page(_ top: Node, _ r: CGRect) {
    if painter.bare !== top { pen.fill(CGPath(rect: r, transform: nil), .winding, painter.ground(of: top), 1) }
    pen.clipped(CGPath(rect: r, transform: nil), .winding) { for k in top.stacked(top.children) where k.p.visible != false && painter.painted(k).applying(k.p.transform ?? .identity).intersects(r) { layer(k) } } }
  func layer(_ n: Node) { pen.named(n.p.name ?? "") { whole(n) } }
  private func whole(_ n: Node) {
    if painter.job.cancelled { return }; if let pause = painter.job.pause, !pause() { painter.job.cancelled = true; return }
    let p = n.p; guard p.visible != false, (p.opacity ?? 1) > 0, p.type != "VARIABLE", p.type != "VARIABLE_SET" else { return }
    let t = p.transform ?? .identity, grow = abs(t.a * t.d - t.b * t.c).squareRoot(); scales.append(scales.last! * grow); defer { scales.removeLast() }
    pen.moved(t) { mixed(p.blend, p.opacity ?? 1) {
      let fx = (p.effects ?? []).filter(\.visible)
      for c in Copies.all(p.copies ?? [], p.size ?? .zero) { pen.moved(c) { body(n, fx) } } } }
  }
  private func body(_ n: Node, _ fx: [Effect]) {
    if painter.needsPicture(n, fx) { let blur = fx.first { $0.type == 2 && max($0.radius, $0.extra?.startRadius ?? 0) > 0 }, wide = blur?.radius ?? 0
      shot(blur != nil ? "blurred layer" : fx.contains { $0.type == 6 && $0.radius > 0 } ? "texture" : "noise", area(n).insetBy(dx: -wide, dy: -wide)) { painter.finished(n, $0, $1, fx) }; return }
    let p = n.p, size = p.size ?? .zero, here = painter.shape(n)?.boundingBoxOfPath ?? CGRect(origin: .zero, size: size), drops = fx.filter { $0.type == 1 }, inside = fx.filter { $0.type > 3 }
    // A soft shadow under a solid shape has no fine detail, and large ones would make the file big.
    let least = painter.hidesBehind(n) ? drops.map(\.radius).min() ?? 0 : 0
    // Shadows that blend differently from Normal are pictures of their own.
    for drops in drops.contains(where: \.mixes) ? drops.map({ [$0] }) : drops.isEmpty ? [] : [drops] { let fx = drops.map(\.unmixed); mixed(drops[0].mixes ? drops[0].blend : 1, 1) { shot("shadow", area(n), soft: least) { s, k in
      if n.hasChildren, !painter.paints(n).contains(where: { $0.visible && $0.opacity > 0 }) {
        let r = area(n).applying(s.ctm).integral; guard let b = painter.surface(r) else { return }; b.concatenate(s.ctm); painter.layers(n, b, k, inside)
        if let im = b.makeImage() { for e in drops { painter.castImage(im, r, s, e, k) } }
      } else { painter.dropShadows(n, s, fx, k) } } } }
    if let e = fx.first(where: { $0.type == 3 || $0.type == 8 }) {
      // A plain blur is one for the web page the file is shown on as well. Glass, and a blur that changes on the way, come as pictures of what is behind them here.
      let even = e.type == 3 && e.extra?.progressive != true && e.radius > 0
      if even, painter.hidesBehind(n) {} else if even, let s = painter.shape(n), pen.behind(s, painter.rule(n), e.radius / 2) {} else if n !== root { shot("blurred background", here) { painter.backdrop(n, $0, e, $1) } } }
    if p.type == "TEXT" || p.type == "TEXT_PATH" { words(n, size) }
    else if let l = painter.fillGeometry(n) { for g in l { if let s = painter.path(n, g) { paint(s, g.evenOdd ? .evenOdd : .winding, painter.paints(n, g), size) } } }
    else if Painter.boxes.contains(p.type ?? "") { paint(painter.box(n), .winding, painter.paints(n), size) }
    let inner = fx.filter { $0.type == 0 }; for l in inner.contains(where: \.mixes) ? inner.map({ [$0] }) : inner.isEmpty ? [] : [inner] { mixed(l[0].mixes ? l[0].blend : 1, 1) { shot("inner shadow", here) { painter.innerShadows(n, $0, l.map(\.unmixed), $1) } } }
    for e in fx { if e.type == 8 { shot("glass edge", here) { painter.shine(n, $0, e, $1) } } else if e.type > 3, !Painter.isLast(e) { different["effect", default: 0] += 1 } }
    defer { for e in fx where e.type == 7 { mixed(e.mixes ? e.blend : 1, 1) { shot("noise", here) { painter.noise(n, $0, e, $1) } } } }     // over the border and all that is inside
    if p.type != "BOOLEAN_OPERATION", n.hasChildren {
      if n.clips { pen.clipped(painter.shape(n) ?? CGPath(rect: CGRect(origin: .zero, size: size), transform: nil), painter.rule(n)) { contents(n) } } else { contents(n) } }
    let masked = self.masked(n, size)
    if !masked, p.strokeGeo == nil, Painter.boxes.contains(p.type ?? ""), !(p.strokes ?? []).isEmpty, let b = painter.border(n) {
      let line = { self.paint(b.path, p.sided == true && p.type != "ELLIPSE" ? .evenOdd : .winding, p.strokes ?? [], size) }
      if b.inside { pen.clipped(painter.box(n), .winding, line) }
      else if b.outside { let m = CGMutablePath(); m.addRect(b.path.boundingBox.insetBy(dx: -8, dy: -8)); m.addPath(painter.box(n)); pen.clipped(m, .evenOdd, line) } else { line() } }
    if !masked, let g = painter.scene.lineGeo(n), !g.isEmpty, (p.strokes ?? []).contains(where: { $0.visible && $0.opacity > 0 }) {
      let line = { for q in g { if let s = self.painter.path(n, q) { self.paint(s, q.evenOdd ? .evenOdd : .winding, p.strokes ?? [], size) } } }
      if let s = painter.borderSide(n) { pen.clipped(s.path, s.rule, line) } else { line() } }
  }
  private func contents(_ n: Node) {
    let l = n.stacked(n.children); var i = 0
    func masks(_ k: Node) -> Bool { k.p.mask == true && k.p.visible != false }
    while i < l.count {
      let k = l[i]; i += 1; if !masks(k) { layer(k); continue }
      let from = i; while i < l.count, !masks(l[i]) { i += 1 }; let under = Array(l[from..<i])
      if let s = painter.clipShape(k) { var t = k.p.transform ?? .identity; if let q = s.path.copy(using: &t) { pen.clipped(q, s.rule) { under.forEach(layer) } }; continue }
      shot("soft mask", area(k).applying(k.p.transform ?? .identity)) { s, _ in let m = painter.begin(k, s); if let into = m.into { under.forEach { painter.draw($0, into) } }; painter.end(m, s) }
    }
  }
  private func words(_ n: Node, _ size: CGSize) {
    if !spec.outline { if let l = sayings(n) { if l.allSatisfy({ pen.say($0, size) }) { return } } else if n.p.glyphs?.isEmpty == false { different["text kept as shapes", default: 0] += 1 } }
    guard let gs = n.p.glyphs else { if n.p.text?.isEmpty == false { different["text without outlines", default: 0] += 1 }; return }
    let table = n.p.styleTable ?? [:]; let l = painter.scene.letterLine(n), ink = n.p.strokes ?? [], under = l.map { $0.side == 2 && painter.hides(n) } ?? false; if let l, under { paint(l.line, .winding, ink, size) }
    for l in painter.ownLines(n) { paint(l.path, .winding, l.paints, size) }
    for (id, s) in painter.runs(n, all: false).sorted(by: { $0.key < $1.key }) { paint(s, .winding, table[id] ?? n.p.fills ?? [], size) }
    for g in gs where !g.emoji.isEmpty { shot("emoji", CGRect(x: g.position.x - g.size * 0.2, y: g.position.y - g.size * 1.2, width: g.size * 1.7, height: g.size * 1.7)) { s, _ in painter.emoji(g, s) } }
    if let pdf = pen as? PDFPen { pdf.whisper(whispers(n)) }
    guard let l, !under else { return }; func line(_ left: ArraySlice<CGPath>) { if let q = left.first { pen.clipped(Painter.outside(q, l.line), .evenOdd) { line(left.dropFirst()) } } else { paint(l.line, .winding, ink, size) } }
    if l.side == 1 { pen.clipped(l.letters, .winding) { line([]) } } else { line(l.side == 2 ? l.parts[...] : []) }
  }
  private func paint(_ s: CGPath, _ rule: CGPathFillRule, _ paints: [Paint], _ size: CGSize) {
    guard !s.isEmpty else { return }; let w = max(size.width, 0.001), h = max(size.height, 0.001)
    for p in paints where p.visible && p.opacity > 0 { mixed(p.blend, 1) {
      let sound = abs(p.transform.a * p.transform.d - p.transform.b * p.transform.c) > 1e-9
      func whole(_ name: String?) { var q = p; q.blend = 1; let b = s.boundingBoxOfPath.insetBy(dx: -1, dy: -1); pen.clipped(s, rule) { shot(name, b) { c, _ in painter.fill(c, CGPath(rect: b, transform: nil), false, [q], size) } } }
      switch p.type {
      case 0: pen.fill(s, rule, p.color, p.opacity)
      case 1, 2: if sound, !p.stops.isEmpty { pen.blend(s, rule, p, p.transform.inverted().concatenating(CGAffineTransform(scaleX: w, y: h))) }
      case 3, 4: if sound, !pen.around(s, rule, p, p.transform.inverted().concatenating(CGAffineTransform(scaleX: w, y: h))) { whole(p.type == 3 ? "angular gradient" : "diamond gradient") }
      case 5, 7:
        if p.scaleMode == 3 { return whole("repeated image") }
        guard let id = p.still, let im = painter.image(id, max(w, h) * detail * scales.last! * (p.scaleMode == 0 ? 1.5 : 1), p.adjust) else { return }
        pen.clipped(s, rule) {
          if p.scaleMode == 0, sound { pen.moved(p.transform.inverted().concatenating(CGAffineTransform(scaleX: w, y: h))) { pen.picture(im, CGRect(x: 0, y: 0, width: 1, height: 1), p.opacity) }; return }
          let iw = CGFloat(im.width), ih = CGFloat(im.height), z = p.scaleMode == 1 ? min(w / iw, h / ih) : max(w / iw, h / ih)
          pen.picture(im, CGRect(x: (w - iw * z) / 2, y: (h - ih * z) / 2, width: iw * z, height: ih * z), p.opacity) }
      case 8: whole("pattern fill")
      default: different["unknown fill", default: 0] += 1 } } }
  }
}

final class PDFPen: Pen {
  func named(_ s: String, _ f: () -> Void) { f() }
  private let data = NSMutableData(); let c: CGContext; private var space: CGColorSpace { profiles.to.space }; var profiles = (from: ColorProfile.srgb, to: ColorProfile.srgb); let unknown: Set<Int> = [4, 8]
  init?(_ s: CGSize) { var box = CGRect(origin: .zero, size: s); guard let d = CGDataConsumer(data: data), let c = CGContext(consumer: d, mediaBox: &box, nil) else { return nil }
    self.c = c; c.beginPDFPage(nil); c.translateBy(x: 0, y: s.height); c.scaleBy(x: 1, y: -1) }
  private func kept(_ f: () -> Void) { c.saveGState(); f(); c.restoreGState() }
  func moved(_ t: CGAffineTransform, _ f: () -> Void) { kept { c.concatenate(t); f() } }
  func together(_ o: CGFloat, _ b: Int, _ f: () -> Void) { kept { if let m = Painter.blends[b] { c.setBlendMode(m) }; c.setAlpha(o); c.beginTransparencyLayer(auxiliaryInfo: nil); c.setBlendMode(.normal); f(); c.endTransparencyLayer() } }
  func clipped(_ p: CGPath, _ r: CGPathFillRule, _ f: () -> Void) { if Painter.isFlat(p) { return }; kept { c.addPath(p); c.clip(using: r); f() } }
  private func color(_ q: [CGFloat], _ o: CGFloat) -> CGColor { let q = profiles.from.turned(q, into: profiles.to); return CGColor(colorSpace: space, components: [q[0], q[1], q[2], q[3] * o])! }
  func fill(_ p: CGPath, _ r: CGPathFillRule, _ q: [CGFloat], _ o: CGFloat) { c.setFillColor(color(q, o)); c.addPath(p); c.fillPath(using: r) }
  func blend(_ p: CGPath, _ r: CGPathFillRule, _ g: Paint, _ t: CGAffineTransform) {
    // Core Graphics leaves see-through colours out of gradients in a PDF, so the fade is laid over solid colours.
    guard let q = CGGradient(colorsSpace: space, colors: g.stops.map { color([$0.0[0], $0.0[1], $0.0[2], 1], 1) } as CFArray, locations: g.stops.map(\.1)) else { return }
    let o: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation], m = CGPoint(x: 0.5, y: 0.5), fades = g.stops.map { $0.0[3] * g.opacity }, even = fades.allSatisfy { abs($0 - fades[0]) < 0.002 }
    clipped(p, r) {
      c.concatenate(t)
      if even { c.setAlpha(fades[0]) } else { let a = p.boundingBoxOfPath.applying(t.inverted()); guard a.width > 0, a.height > 0, let k = fade(g, fades, a) else { return }; c.clip(to: a, mask: k); faded += 1 }
      if g.type == 1 { c.drawLinearGradient(q, start: CGPoint(x: 0, y: 0.5), end: CGPoint(x: 1, y: 0.5), options: o) } else { c.drawRadialGradient(q, startCenter: m, startRadius: 0, endCenter: m, endRadius: 0.5, options: o) } }
  }
  var faded = 0
  /// How strong a gradient is at each place of `a`, as a grey picture.
  private func fade(_ g: Paint, _ v: [CGFloat], _ a: CGRect) -> CGImage? {
    let w = g.type == 1 ? 2048 : 512, h = g.type == 1 ? 1 : 512; var d = Data(count: w * h); let at = g.stops.map(\.1)
    for y in 0..<h { for x in 0..<w {
      let px = a.minX + (CGFloat(x) + 0.5) / CGFloat(w) * a.width, py = a.maxY - (CGFloat(y) + 0.5) / CGFloat(h) * a.height
      let q = g.type == 1 ? px : hypot(px - 0.5, py - 0.5) * 2, i = at.firstIndex { $0 >= q }
      let s: CGFloat; if let i { s = i == 0 ? v[0] : v[i - 1] + (v[i] - v[i - 1]) * (q - at[i - 1]) / max(at[i] - at[i - 1], 1e-6) } else { s = v.last! }
      d[y * w + x] = UInt8((min(max(s, 0), 1) * 255).rounded()) } }
    return CGDataProvider(data: d as CFData).flatMap { CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0), provider: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent) }
  }
  func picture(_ im: CGImage, _ r: CGRect, _ o: CGFloat) { kept { c.setAlpha(o); c.translateBy(x: 0, y: r.minY + r.maxY); c.scaleBy(x: 1, y: -1); c.draw(Painter.turned(im, profiles.to), in: r) } }
  func finish() -> Data { c.endPDFPage(); c.closePDF(); return data as Data }
}

final class SVGPen: Pen {
  var out: [String] = [], defs: [String] = []; private var clips: [String: String] = [:], images: [ObjectIdentifier: (String, CGImage)] = [:], count = 0; private let size: CGSize; let unknown: Set<Int> = [4]; var profiles = (from: ColorProfile.srgb, to: ColorProfile.srgb)
  private static let names: [Int: String] = [2: "darken", 3: "multiply", 5: "color-burn", 6: "lighten", 7: "screen", 8: "plus-lighter", 9: "color-dodge", 10: "overlay", 11: "soft-light", 12: "hard-light", 13: "difference", 14: "exclusion", 15: "hue", 16: "saturation", 17: "color", 18: "luminosity"]
  init?(_ s: CGSize) { size = s }
  /// Layers carry their names, each only once.
  var ids = false; private var taken: [String: Int] = [:]
  func named(_ s: String, _ f: () -> Void) {
    guard ids else { return f() }; let plain = s.unicodeScalars.filter { $0.value >= 32 && !(0xFFFE...0xFFFF).contains($0.value) }.reduce(into: "") { $0.unicodeScalars.append($1) }, n = (taken[plain] ?? 0) + 1; taken[plain] = n
    var word = plain + (n > 1 ? "_\(n)" : ""); for (a, b) in [("&", "&amp;"), ("<", "&lt;"), (">", "&gt;"), ("\"", "&quot;")] { word = word.replacingOccurrences(of: a, with: b) }; inside("id=\"\(word)\"", f) }
  func num(_ v: CGFloat, _ places: Int = 3) -> String {
    guard v.isFinite else { return "0" }; let k = pow(10, CGFloat(places)), r = (v * k).rounded() / k; if r == r.rounded(), abs(r) < 1e15 { return "\(Int(r))" }
    var s = String(format: "%.\(places)f", r); while s.hasSuffix("0") { s.removeLast() }; return s }
  private func matrix(_ t: CGAffineTransform) -> String { t.a == 1 && t.b == 0 && t.c == 0 && t.d == 1 ? "translate(\(num(t.tx)) \(num(t.ty)))" : "matrix(" + [t.a, t.b, t.c, t.d].map { num($0, 7) }.joined(separator: " ") + " \(num(t.tx, 5)) \(num(t.ty, 5)))" }
  func id(_ k: String) -> String { count += 1; return k + "\(count)" }
  /// A group that is left out when nothing was put in it.
  private func inside(_ attributes: String, alone: Bool = false, _ f: () -> Void) {
    let at = out.count, tag = "<g \(attributes)>"; out.append(tag); open.append((tag, alone)); f(); open.removeLast(); if out.count == at + 1 { out.removeLast() } else { out.append("</g>") } }
  /// Groups that are open now. One that fades or blends as a whole is `alone`: nothing in it mixes with what is behind it.
  private var open: [(tag: String, alone: Bool)] = []
  func moved(_ t: CGAffineTransform, _ f: () -> Void) { if t.isIdentity { f() } else { inside("transform=\"\(matrix(t))\"", f) } }
  func together(_ o: CGFloat, _ b: Int, _ f: () -> Void) {
    // A moved or clipped group also keeps blending inside itself, so a blended layer steps out of those and takes their places and clips along.
    let from = (open.lastIndex(where: \.alone) ?? -1) + 1, out = b == 0 ? [] : Array(open[from...]); for _ in out { self.out.append("</g>") }
    group(o, b) { out.forEach { self.out.append($0.tag) }; f(); for _ in out { self.out.append("</g>") } }
    out.forEach { self.out.append($0.tag) }
  }
  private func group(_ o: CGFloat, _ b: Int, _ f: () -> Void) { inside([o < 1 ? "opacity=\"\(num(o))\"" : "", Self.names[b].map { "style=\"mix-blend-mode:\($0)\"" } ?? ""].filter { !$0.isEmpty }.joined(separator: " "), alone: true, f) }
  func clipped(_ p: CGPath, _ r: CGPathFillRule, _ f: () -> Void) {
    let d = data(p) + (r == .evenOdd ? "\" clip-rule=\"evenodd" : ""), i: String
    if let c = clips[d] { i = c } else { i = id("clip"); clips[d] = i; defs.append("<clipPath id=\"\(i)\"><path d=\"\(d)\"/></clipPath>") }
    inside("clip-path=\"url(#\(i))\"", f) }
  func data(_ p: CGPath) -> String {
    var s = ""; func q(_ a: CGPoint) -> String { num(a.x) + " " + num(a.y) }
    p.applyWithBlock { e in let v = e.pointee.points
      switch e.pointee.type { case .moveToPoint: s += "M" + q(v[0]); case .addLineToPoint: s += "L" + q(v[0]); case .addQuadCurveToPoint: s += "Q" + q(v[0]) + " " + q(v[1])
      case .addCurveToPoint: s += "C" + q(v[0]) + " " + q(v[1]) + " " + q(v[2]); case .closeSubpath: s += "Z"; @unknown default: break } }
    return s }
  /// In Display P3 the exact color stands beside the nearest one that every program knows.
  private func exact(_ word: String, _ q: [CGFloat]) -> String { wide(word, q).map { " style=\"\($0)\"" } ?? "" }
  func wide(_ word: String, _ q: [CGFloat]) -> String? {
    guard profiles.to == .p3 else { return nil }; let c = profiles.from.turned(q, into: .p3); return "\(word):\(hex(q));\(word):color(display-p3 \(c.prefix(3).map { String(format: "%.4f", min(max($0, 0), 1)) }.joined(separator: " ")))" }
  func hex(_ q: [CGFloat]) -> String { "#" + profiles.from.turned(q, into: .srgb).prefix(3).map { String(format: "%02X", Int((min(max($0, 0), 1) * 255).rounded())) }.joined() }
  private func shape(_ p: CGPath, _ r: CGPathFillRule, _ paint: String) { out.append("<path d=\"\(data(p))\"\(r == .evenOdd ? " fill-rule=\"evenodd\"" : "") \(paint)/>") }
  func fill(_ p: CGPath, _ r: CGPathFillRule, _ q: [CGFloat], _ o: CGFloat) { let a = q[3] * o; shape(p, r, "fill=\"\(hex(q))\"" + exact("fill", q) + (a < 0.9995 ? " fill-opacity=\"\(num(a))\"" : "")) }
  func blend(_ p: CGPath, _ r: CGPathFillRule, _ g: Paint, _ t: CGAffineTransform) { shape(p, r, "fill=\"url(#\(shade(g, t)))\"") }
  /// Writes a gradient down and gives its name.
  func shade(_ g: Paint, _ t: CGAffineTransform) -> String {
    let i = id("paint"), kind = g.type == 1 ? "linearGradient" : "radialGradient", at = g.type == 1 ? "x1=\"0\" y1=\"0.5\" x2=\"1\" y2=\"0.5\"" : "cx=\"0.5\" cy=\"0.5\" r=\"0.5\""
    let stops = g.stops.map { s in "<stop offset=\"\(num(s.1, 5))\" stop-color=\"\(hex(s.0))\"" + exact("stop-color", s.0) + (s.0[3] * g.opacity < 0.9995 ? " stop-opacity=\"\(num(s.0[3] * g.opacity))\"" : "") + "/>" }.joined()
    defs.append("<\(kind) id=\"\(i)\" gradientUnits=\"userSpaceOnUse\" \(at) gradientTransform=\"\(matrix(t))\">\(stops)</\(kind)>"); return i
  }
  func picture(_ im: CGImage, _ r: CGRect, _ o: CGFloat) {
    let k = ObjectIdentifier(im), i: String
    if let h = images[k] { i = h.0 } else {
      let solid = [.none, .noneSkipFirst, .noneSkipLast].contains(im.alphaInfo); guard let d = Painter.file(Painter.turned(im, profiles.to), solid ? "public.jpeg" : "public.png") else { return }
      i = id("image"); images[k] = (i, im); defs.append("<image id=\"\(i)\" width=\"\(im.width)\" height=\"\(im.height)\" preserveAspectRatio=\"none\" xlink:href=\"data:image/\(solid ? "jpeg" : "png");base64,\(d.base64EncodedString())\"/>") }
    out.append("<use xlink:href=\"#\(i)\" transform=\"\(matrix(CGAffineTransform(a: r.width / CGFloat(im.width), b: 0, c: 0, d: r.height / CGFloat(im.height), tx: r.minX, ty: r.minY)))\"" + (o < 1 ? " opacity=\"\(num(o))\"" : "") + "/>")
  }
  func finish() -> Data {
    let w = num(size.width), h = num(size.height); var d = Data("<svg xmlns=\"http://www.w3.org/2000/svg\" xmlns:xlink=\"http://www.w3.org/1999/xlink\" width=\"\(w)\" height=\"\(h)\" viewBox=\"0 0 \(w) \(h)\" fill=\"none\">\n".utf8)
    if !defs.isEmpty { d += Data("<defs>\n".utf8); for s in defs { d += Data((s + "\n").utf8) }; d += Data("</defs>\n".utf8) }
    for s in out { d += Data((s + "\n").utf8) }; return d + Data("</svg>\n".utf8)
  }
}
// For made-up layers in tests.
extension Paint { public static var plain: Paint { Paint() } }
extension Effect { public static var plain: Effect { Effect() } }
