import Foundation
import CoreGraphics

/// A layer repeated over another one.
public final class Pattern {
  public var source: GUID = 0
  /// Space between the copies, as a part of the size of one copy.
  public var gap = CGPoint.zero
  /// 0 in rows and columns, 1 with every other row moved half a step across, 2 with every other column moved half a step down.
  public var kind = 0
  /// 0 from the start, 1 around the middle, 2 up to the end.
  public var across = 0, down = 0
}

/// Where the copies go inside a layer of one size.
struct Weave {
  let copy: CGSize, step: CGSize, start: CGPoint, kind: Int
  init?(_ p: Pattern, _ source: CGSize, _ scale: CGFloat, over size: CGSize) {
    copy = CGSize(width: source.width * scale, height: source.height * scale); kind = p.kind
    step = CGSize(width: copy.width * (1 + p.gap.x), height: copy.height * (1 + p.gap.y))
    guard copy.width > 0.01, copy.height > 0.01, step.width > 0.01, step.height > 0.01, step.width < 1e7, step.height < 1e7 else { return nil }
    func first(_ side: Int, _ whole: CGFloat, _ one: CGFloat) -> CGFloat { side == 1 ? (whole - one) / 2 : side == 2 ? whole - one : 0 }
    start = CGPoint(x: first(p.across, size.width, copy.width), y: first(p.down, size.height, copy.height))
  }
  /// The smallest part that repeats in straight rows and columns.
  var cell: CGRect { CGRect(x: start.x, y: start.y, width: step.width * (kind == 2 ? 2 : 1), height: step.height * (kind == 1 ? 2 : 1)) }
  func columns(_ r: CGRect) -> ClosedRange<Int> { Int(((r.minX - start.x) / step.width).rounded(.down)) - 1...Int(((r.maxX - start.x) / step.width).rounded(.up)) }
  func rows(_ r: CGRect) -> ClosedRange<Int> { Int(((r.minY - start.y) / step.height).rounded(.down)) - 1...Int(((r.maxY - start.y) / step.height).rounded(.up)) }
  func place(_ x: Int, _ y: Int) -> CGPoint {
    CGPoint(x: start.x + (CGFloat(x) + (kind == 1 && y & 1 != 0 ? 0.5 : 0)) * step.width, y: start.y + (CGFloat(y) + (kind == 2 && x & 1 != 0 ? 0.5 : 0)) * step.height) }
}

extension Painter {
  /// The layer to repeat. A square drawn from copies must not touch the document, so it asks for a copy of this one too.
  private func source(_ g: GUID) -> Node? {
    if let get = job.source {
      if job.sources[g] == nil { job.sources[g] = get(g) }     // the job holds on to the layer itself: its copy asks it for its contents
      return job.sources[g]?.copy
    }
    return patternSource(g)
  }
  /// Only while holding the document.
  func patternSource(_ g: GUID) -> Node? { guard let i = scene.byGUID[g], let n = try? scene.layer(i) else { return nil }; n.p.visible = true; return n }
  /// Fills the clipped area with copies of another layer. The clip is already set to the layer's outline.
  func pattern(_ p: Paint, _ size: CGSize, _ c: CGContext) {
    guard let w = p.pattern, !job.weaving.contains(w.source), job.weaving.count < 4, let n = source(w.source) else { skipped["pattern without its layer", default: 0] += 1; return }
    let box = CGRect(origin: .zero, size: n.p.size ?? .zero).applying(n.p.transform ?? .identity)
    let area = c.boundingBoxOfClipPath, m = c.ctm, px = sqrt(abs(m.a * m.d - m.b * m.c))
    guard let g = Weave(w, box.size, p.scale, over: size), !area.isNull, !area.isEmpty, px > 0 else { return }
    let trail = job.trail; job.trail = []; job.weaving.append(w.source); defer { job.weaving.removeLast(); job.trail = trail }
    let spills = n.hasChildren && !n.clips || !(n.p.effects ?? []).isEmpty
    func lay(_ c: CGContext, _ r: CGRect) {
      for y in g.rows(r) { for x in g.columns(r) where !job.cancelled {
        let o = g.place(x, y); guard CGRect(origin: o, size: g.copy).intersects(r) else { continue }
        c.saveGState(); let open = plain; plain = nil; defer { plain = open }; c.translateBy(x: o.x, y: o.y); c.scaleBy(x: p.scale, y: p.scale); if spills { c.clip(to: CGRect(origin: .zero, size: box.size)) }; c.translateBy(x: -box.minX, y: -box.minY); draw(n, c); c.restoreGState() } }
    }
    let group = p.opacity < 1 || Self.blends[p.blend] != nil
    if group { plain = nil; c.setAlpha(p.opacity); c.beginTransparencyLayer(auxiliaryInfo: nil); c.setBlendMode(.normal) }; defer { if group { c.endTransparencyLayer() } }
    // Copies that touch would show hairlines between them, and very many take long. Those are drawn once, on whole pixels, and repeated.
    // The choice depends on the whole layer, so that tiles next to each other always agree.
    let cell = g.cell, few = size.width / g.step.width * size.height / g.step.height <= 64, apart = w.gap.x > 0 && w.gap.y > 0
    if few, apart || max(cell.width, cell.height) * px > 1024 { return lay(c, area) }
    let k = min(px, 2048 / max(cell.width, cell.height)), r = CGRect(x: 0, y: 0, width: max(1, (cell.width * k / 2).rounded(.up)) * 2, height: max(1, (cell.height * k / 2).rounded(.up)) * 2)
    guard let s = surface(r) else { return }
    s.translateBy(x: 0, y: r.height); s.scaleBy(x: r.width / cell.width, y: -r.height / cell.height); s.translateBy(x: -cell.minX, y: -cell.minY); lay(s, cell)
    guard !job.cancelled, let im = s.makeImage() else { return }
    c.saveGState(); c.translateBy(x: 0, y: cell.minY + cell.maxY); c.scaleBy(x: 1, y: -1); c.interpolationQuality = .high; c.draw(im, in: cell, byTiling: true); c.restoreGState()
  }
  /// Remembers which layers show copies of others, so they are redrawn when those change.
  func weaves(_ n: Node) {
    for p in (n.p.fills ?? []) + (n.p.strokes ?? []) where p.type == 8 { if let g = p.pattern?.source { stores.note(Woven(node: n, source: g), n.serial) } }
  }
  struct Woven { weak var node: Node?; let source: GUID }
  /// `r` and every layer that shows a copy of something in it.
  func woven(_ r: CGRect) -> CGRect {
    let all = stores.wovens(); if all.isEmpty { return r }
    var out = r
    for w in all { guard let n = w.node, var i = scene.byGUID[w.source], let s = (try? scene.load(i))?.size else { continue }
      var f = CGRect(origin: .zero, size: s), depth = 0
      while depth < 64, let p = try? scene.load(i) { if let t = p.transform { f = f.applying(t) }; guard let up = scene.byGUID[scene.heads[i].parent] else { break }; i = up; depth += 1 }
      if f.intersects(r) { out = out.union(n.pageFrame) } }
    return out
  }
  /// The drawing rules for patterns on made-up layers. `figtool <file> patterncheck`.
  public static func patternChecks(_ scene: Scene, _ a: Archive) throws -> [(String, Bool)] {
    var out: [(String, Bool)] = []
    let page = try scene.page(0), src = try scene.create("FRAME", name: "Copy me", in: page, frame: CGRect(x: 9000, y: 9000, width: 20, height: 10))
    try scene.edit(src, .fill([1, 0, 0, 1])); let g = scene.heads[src.index].guid
    func look(_ size: CGSize, scale: CGFloat = 1, zoom: CGFloat = 1, opacity: CGFloat = 1, _ set: (Pattern) -> Void) -> (Int, Int) -> Int {
      let w = Pattern(); w.source = g; set(w); var p = Paint(); p.type = 8; p.pattern = w; p.scale = scale; p.opacity = opacity
      var d = PropsData(); d.type = "RECTANGLE"; d.size = size; d.transform = .identity; d.fills = [p]; let n = Node(Props(d), 0)
      var q = PropsData(); q.type = "CANVAS"; q.background = [1, 1, 1, 1]; let pg = Node(Props(q), 0); pg.children = [n]
      guard let im = Painter(scene, a).render(pg, CGRect(origin: .zero, size: size), scale: zoom), let b = im.dataProvider?.data as Data? else { return { _, _ in -1 } }
      return { x, y in Int(b[y * im.bytesPerRow + x * 4 + 1]) } }       // green: 0 where a copy is, 255 between them
    let s = CGSize(width: 100, height: 60)
    var at = look(s) { $0.gap = CGPoint(x: 1, y: 1) }
    out.append(("copies start in the corner, a gap of 1 is one copy wide", at(5, 5) == 0 && at(30, 5) == 255 && at(45, 5) == 0 && at(5, 15) == 255 && at(5, 25) == 0))
    at = look(s) { $0.gap = CGPoint(x: 1, y: 1); $0.across = 1; $0.down = 1 }
    out.append(("one copy in the middle", at(50, 30) == 0 && at(41, 30) == 0 && at(38, 30) == 255 && at(50, 23) == 255))
    at = look(CGSize(width: 90, height: 55)) { $0.gap = CGPoint(x: 1, y: 1); $0.across = 2; $0.down = 2 }
    out.append(("last copy touches the end", at(88, 53) == 0 && at(60, 53) == 255 && at(88, 40) == 255))
    at = look(s) { $0.gap = CGPoint(x: 1, y: 1); $0.kind = 1 }
    out.append(("every other row moves half a step", at(5, 5) == 0 && at(5, 25) == 255 && at(30, 25) == 0))
    at = look(s) { $0.gap = CGPoint(x: 1, y: 1); $0.kind = 2 }
    out.append(("every other column moves half a step", at(5, 5) == 0 && at(45, 5) == 255 && at(45, 15) == 0))
    at = look(s, scale: 2) { $0.gap = CGPoint(x: 1, y: 1) }; out.append(("copies at twice the size", at(35, 15) == 0 && at(45, 5) == 255 && at(85, 5) == 0))
    at = look(s, opacity: 0.5) { _ in }; out.append(("half see-through", abs(at(50, 30) - 128) < 3))
    // Many copies are drawn once and repeated. Both ways have to agree.
    at = look(CGSize(width: 1000, height: 600)) { $0.gap = CGPoint(x: 1, y: 1); $0.kind = 1 }
    out.append(("many copies", at(805, 5) == 0 && at(825, 5) == 255 && at(805, 25) == 255 && at(830, 25) == 0 && at(805, 405) == 0))
    at = look(CGSize(width: 1000, height: 600), zoom: 0.5) { $0.gap = CGPoint(x: 1, y: 1) }; out.append(("many copies, zoomed out", at(402, 2) == 0 && at(415, 2) == 255))
    at = look(s) { $0.source = 1 << 40 }; out.append(("nothing where the layer is gone", at(5, 5) == 255))
    at = look(s) { $0.gap = CGPoint(x: -1, y: 0) }; out.append(("a step of nothing is refused", at(5, 5) == 255))
    // As stored in a file: the schema of the file writes it and the scene reads it back.
    if let f = try scene.patternBytes(g), let r = try? f.withUnsafeBytes({ raw -> Paint in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: raw.count); return try scene.paint(&r) }) {
      out.append(("read back from stored bytes", r.type == 8 && r.scale == 1.5 && r.pattern?.source == g && r.pattern?.gap == CGPoint(x: 0.25, y: 0.5) && r.pattern?.kind == 2 && r.pattern?.across == 1 && r.pattern?.down == 2)) } else { out.append(("read back from stored bytes", false)) }
    // A layer filled with copies of itself has to end.
    var d = src.p; var p = Paint(); p.type = 8; let w = Pattern(); w.source = g; p.pattern = w; d.fills = [p]; scene.cache[src.index] = d; at = look(s) { _ in }; out.append(("a layer filled with itself ends", true)); scene.cache[src.index] = nil
    return out
  }
}
extension Scene {
  /// A pattern paint written with this file's own schema, or nil if the file is too old to have them. Only for checks.
  func patternBytes(_ g: GUID) throws -> Data? {
    let s = doc.schema; guard let i = s.index["Paint"], let t = s.index["PaintType"], let type = s.defs[t].fields.first(where: { $0.name == "PATTERN" })?.id else { return nil }
    func u(_ v: Int...) -> Data { var w = Writer(); for x in v { w.uint(x) }; return w.d }; func f(_ v: CGFloat...) -> Data { var w = Writer(); for x in v { w.float(x) }; return w.d }
    var w = Writer()
    for (n, d) in [("type", u(type)), ("scale", f(1.5)), ("sourceNodeId", u(Int(g >> 32), Int(g & 0xffffffff))), ("patternSpacing", f(0.25, 0.5)), ("patternTileType", u(2)), ("horizontalAlignment", u(1)), ("verticalAlignment", u(2))] {
      guard let q = s.defs[i].fields.first(where: { $0.name == n }) else { return nil }; w.uint(q.id); w.d.append(d) }
    w.uint(0); return w.d
  }
}
extension Engine {
  /// A layer filled with copies of a frame that holds others, drawn by the square threads and by one thread: the pixels have to be the same.
  public func patternsMatch() throws -> Bool {
    let page: Node = try sync {
      let real = try scene.page(0), src = try scene.create("FRAME", name: "Copy me", in: real, frame: CGRect(x: 9000, y: 9000, width: 60, height: 40)); try scene.edit(src, .fill([1, 0, 0, 1]))
      let dot = try scene.create("ELLIPSE", name: "Inside", in: src, frame: CGRect(x: 10, y: 5, width: 30, height: 20)); try scene.edit(dot, .fill([0, 0, 1, 1]))
      func over(_ gap: CGFloat, _ x: CGFloat) -> Node { let w = Pattern(); w.source = scene.heads[src.index].guid; w.gap = CGPoint(x: gap, y: gap); w.kind = 1; var p = Paint(); p.type = 8; p.pattern = w; p.opacity = 0.7
        var d = PropsData(); d.type = "RECTANGLE"; d.size = CGSize(width: 240, height: 400); d.transform = CGAffineTransform(translationX: x, y: 3.3); d.fills = [p]; return Node(Props(d), 0) }
      var q = PropsData(); q.type = "CANVAS"; q.background = [1, 1, 1, 1]; let pg = Node(Props(q), 0); pg.children = [over(0.5, 4.4), over(0, 260.2)]; return pg }
    let r = CGRect(x: 0, y: 0, width: 512, height: 512), want = sync { painter.render(page, r, scale: 1)?.dataProvider?.data as Data? }
    let all = DispatchGroup(), l = NSLock(); var same = 0
    for _ in 0..<40 { all.enter(); tile(page, r, scale: 1, live: { true }) { if case .final(let im) = $0 { let ok = (im.dataProvider?.data as Data?) == want; l.lock(); if ok { same += 1 }; l.unlock(); all.leave() } else if case .cancelled = $0 { all.leave() } } }
    guard all.wait(timeout: .now() + 20) == .success, let want else { return false }
    let blue = stride(from: 0, to: want.count - 4, by: 4).contains { want[$0] > 200 && want[$0 + 2] < 100 }     // the frame's contents are there at all
    return same == 40 && blue
  }
}
