import CoreGraphics

/// Layer blur, noise and texture lie over all the rest of a layer: its border, what is in it, its fills. They work one after the other, from the bottom row of the list to the top one.
/// https://help.figma.com/hc/en-us/articles/360041488473, "Render order".
extension Painter {
  static func isLast(_ e: Effect) -> Bool { e.type == 2 || e.type == 6 || e.type == 7 }
  /// Paint that reaches past the edge of the layer. Noise that comes after it reaches as far.
  private static func spills(_ e: Effect) -> Bool { e.type == 2 && max(e.radius, e.extra?.progressive == true ? e.extra!.startRadius : 0) > 0 || e.type == 6 && e.radius > 0 && e.extra?.clip != true }
  /// A frame or group without a fill has no edge of its own: what is in it counts, as for its shadow.
  private func hollow(_ n: Node) -> Bool { n.hasChildren && n.p.type != "BOOLEAN_OPERATION" && !paints(n).contains { $0.visible && $0.opacity > 0 } }
  /// Whether these effects need a picture of the layer, where one is kept as shapes otherwise.
  func needsPicture(_ n: Node, _ fx: [Effect]) -> Bool { fx.contains { Self.spills($0) || $0.type == 6 && $0.radius > 0 || $0.type == 7 && hollow(n) } }

  func finished(_ n: Node, _ c: CGContext, _ px: CGFloat, _ fx: [Effect]) { let last = fx.filter(Self.isLast); if last.isEmpty { layers(n, c, px, fx) } else { finish(n, c, px, fx.filter { !Self.isLast($0) }, last[...]) } }
  private func finish(_ n: Node, _ c: CGContext, _ px: CGFloat, _ rest: [Effect], _ last: ArraySlice<Effect>) {
    guard let e = last.last else { return layers(n, c, px, rest) }; let under = last.dropLast(), body: (CGContext) -> Void = { self.finish(n, $0, px, rest, under) }
    if e.type == 2 { if !blurred(n, c, e, px, body) { body(c) }; return }
    if e.type == 6 { if !textured(n, c, e, px, body) { body(c) }; return }
    // While what lies behind a layer inside this one is drawn, this one isn't done yet, so nothing goes over it.
    let part = job.stop != nil && job.around.contains { $0 === n }
    guard under.contains(where: Self.spills) || hollow(n) else { body(c); if !part, !job.cancelled { blending(e, n, c) { noise(n, $0, e, px) } }; return }
    if part { return body(c) }; guard ready(n) else { return }
    // Noise exactly where something was painted.
    let r = visible(c, n.extent); guard !r.isNull, r.width >= 1, r.height >= 1, let s = surface(r), let g = surface(r) else { return body(c) }
    s.concatenate(c.ctm); directly(s) { body(s) }; guard !job.cancelled, let im = s.makeImage() else { return }
    g.concatenate(c.ctm); directly(g) { noise(n, g, e, px, CGPath(rect: n.extent, transform: nil)) }; g.setBlendMode(.destinationIn); onDevice(g) { g.draw(im, in: r) }; let grain = g.makeImage()
    let before = plain; plain = nil; defer { plain = before }; onDevice(c) { c.draw(im, in: r) }; if let grain { blending(e, n, c) { k in onDevice(k) { k.draw(grain, in: r) } } } }
}
