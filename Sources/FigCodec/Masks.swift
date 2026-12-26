import Foundation
import CoreGraphics

extension Node {
  /// Where the page can look different when this layer changes, in the coordinates of the page. A mask decides what shows of every layer above it, so their places belong to it.
  public var reach: CGRect {
    var r = extent.applying(toPage); if Painter.showsRims, let m = masker { r = r.union(m.extent.applying(m.toPage)) }     // its outline comes and goes with what it masks
    guard p.mask == true, let q = parent, let i = q.children.firstIndex(where: { $0 === self }) else { return r }
    let t = q.toPage; for k in q.children[(i + 1)...] where k.p.visible != false { r = r.union(k.extent.applying((k.p.transform ?? .identity).concatenating(t))) }; return r }
}

extension Scene {
  /// Where the layers a step has changed were before it, on this page. When one layer goes, grows or is hidden, others around it move, and what they leave has to be painted again too.
  public func left(by s: Step, on page: Node) -> [CGRect] {
    var from: [ObjectIdentifier: Node] = [:]; for (p, before) in s.parents { for k in before { from[ObjectIdentifier(k)] = p } }
    func up(_ n: Node) -> Node? { from[ObjectIdentifier(n)] ?? n.parent }
    func was(_ n: Node) -> Props { s.props[ObjectIdentifier(n)]?.p ?? n.p }
    return s.props.values.compactMap { n, p in guard n !== page, let z = p.size else { return nil }; var t = p.transform ?? .identity, u = up(n), deep = 0
      while let q = u, q !== page { t = t.concatenating(was(q).transform ?? .identity); u = up(q); deep += 1; if deep > 512 { return nil } }; guard u === page else { return nil }
      let edge = max(32, (p.strokeWeight ?? 0) * 2) + (p.effects ?? []).filter(\.visible).map(\.reach).reduce(0, +); return n.extent.union(CGRect(origin: .zero, size: z).insetBy(dx: -edge, dy: -edge)).applying(t) } }
}

/// Masks. A plain opaque shape becomes a clip. Anything else is drawn, turned into grey, and laid over the layers it masks.
extension Painter {
  /// One run of layers under a mask. `into` is where they are drawn. nil means nothing of them can show.
  struct Masked { var into: CGContext?, grey: CGImage?, area = CGRect.zero, clipped = false, open: Plain? }

  func begin(_ k: Node, _ c: CGContext) -> Masked {
    if let s = clipShape(k) {
      c.saveGState(); var t = k.p.transform ?? .identity
      let open = plain; if let q = s.path.copy(using: &t) { clip(c, q, s.rule) }
      return Masked(into: c.boundingBoxOfClipPath.isEmpty ? nil : c, clipped: true, open: open)
    }
    let r = reachable(c).intersection(k.extent.applying(k.p.transform ?? .identity).applying(c.ctm).integral)
    guard !r.isNull, !r.isEmpty, let m = surface(r), let body = surface(r) else { return Masked() }
    m.concatenate(c.ctm); draw(k, m)
    guard let grey = grey(m, bright: k.p.maskType == 2) else { return Masked() }
    body.concatenate(c.ctm); return Masked(into: body, grey: grey, area: r)
  }
  func end(_ m: Masked, _ c: CGContext) {
    if m.clipped { c.restoreGState(); plain = m.open; return }
    guard let grey = m.grey, let im = m.into?.makeImage() else { return }
    onDevice(c) { c.clip(to: m.area, mask: grey); c.draw(im, in: m.area) }
  }
  /// The outline of a mask that hides or shows but never fades. nil when it has to be drawn.
  func clipShape(_ k: Node) -> (path: CGPath, rule: CGPathFillRule)? {
    let p = k.p
    if p.maskType == 1 || p.maskType == nil && p.maskOutline == true {
      let own = p.allFills.contains { $0.visible }
      if !k.hasChildren || own, let s = shape(k) { return (s, rule(k)) }
      return (outline(k, .identity, 0), .winding)
    }
    guard p.maskType != 2, (p.opacity ?? 1) >= 0.999, !(p.effects ?? []).contains(where: \.visible), hidesBehind(k), !(p.strokes ?? []).contains(where: { $0.visible && $0.opacity > 0 }) || p.strokeSide == 1,
      !k.hasChildren || k.clips, let s = shape(k) else { return nil }
    return (s, rule(k))
  }
  /// The outline of any mask, whatever it hides by.
  func whole(_ k: Node) -> CGPath? {
    let own = !k.hasChildren || k.clips || k.p.type == "BOOLEAN_OPERATION" || k.p.allFills.contains { $0.visible }, s = own ? (k.isWords ? letters(k) : shape(k)) : outline(k, .identity, 0)
    if let s, !s.isEmpty { return s }; return k.p.size.map { CGPath(rect: CGRect(origin: .zero, size: $0), transform: nil) } }
  /// Everything a group of shapes covers, as one outline.
  private func outline(_ n: Node, _ t: CGAffineTransform, _ depth: Int) -> CGPath {
    var out: CGPath = CGMutablePath(); guard depth < 32 else { return out }
    for k in kids(n) where k.p.visible != false {
      var u = (k.p.transform ?? .identity).concatenating(t)
      let own = !k.hasChildren || k.p.allFills.contains { $0.visible } || k.p.type == "BOOLEAN_OPERATION"
      let q = own ? (k.isWords ? letters(k) : shape(k))?.copy(using: &u) : outline(k, u, depth + 1)
      if let q, !q.isEmpty { out = out.isEmpty ? q : out.union(q, using: own ? rule(k) : .winding) }
    }
    return out
  }
  /// Coverage or brightness of a picture, as a grey image.
  private func grey(_ c: CGContext, bright: Bool) -> CGImage? {
    guard let d = c.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
    let w = c.width, h = c.height; var g = Data(count: w * h)
    g.withUnsafeMutableBytes { raw in let o = raw.bindMemory(to: UInt8.self).baseAddress!
      for y in 0..<h { var p = d + y * c.bytesPerRow, q = o + y * w
        for _ in 0..<w { q.pointee = bright ? UInt8((Int(p[0]) * 18 + Int(p[1]) * 183 + Int(p[2]) * 55) >> 8) : p[3]; p += 4; q += 1 } } }
    guard let from = CGDataProvider(data: g as CFData) else { return nil }
    return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: from, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  }
}
