import CoreGraphics
import Foundation

/// Building a design layer by layer, for agents. Everything here is part of a step that is already being recorded, see `recorded`.
extension Scene {
  /// Why new layers can't go in here, or nil.
  public func unfit(for parent: Node) -> String? {
    guard ["CANVAS", "FRAME", "SECTION", "SYMBOL"].contains(parent.p.type ?? ""), !parent.insideInstance else { return "New layers can go on a page, or in a frame, section or main component" }
    if parent.isGroup { return "New layers can't go in a group. Use a frame" }; if isVariantSet(parent) { return "New layers can't go in a set of variants. Make a component, then use combine_variants" }
    return obstacle(into: parent)?.message }
  /// Adds something to a frame, which then arranges its layers again if it has auto layout.
  public func adding(to parent: Node, _ f: () throws -> Node) throws -> Node {
    guard parent.arranges, let r = recorder else { return try f() }; var n: Node!; try fitted(parent, r) { n = try f() }; return n }
  private func solid(_ c: [CGFloat]) throws -> Data { try rewrite("Paint", Data([0]), ["type": encoded(0), "color": encoded(c[0], c[1], c[2], 1), "opacity": encoded(c.count > 3 ? c[3] : 1), "visible": Data([1]), "blendMode": encoded(1)]) }

  /// A vector from an outline. `o` is where the zero point of the outline goes in the parent. Colours are red, green, blue and opacity.
  public func createVector(_ path: CGPath, evenOdd: Bool, fill: [CGFloat]?, stroke: [CGFloat]?, weight: CGFloat, cap: Int, join: Int, name: String, in parent: Node, at o: CGPoint) throws -> Node {
    var q = Shape(); q.net = Network(path, evenOdd: evenOdd, filled: fill != nil); q.look.cap = cap; q.look.join = join; q.look.weight = weight
    guard !q.net.pieces.isEmpty else { throw Refusal(message: "The path draws nothing") }; let s = Settled(q)
    let n = try create("VECTOR", name: name, in: parent, frame: CGRect(origin: o, size: CGSize(width: 1, height: 1))); if let r = recorder { note(n, r) }
    try patch(n.index, ["fillPaints": try fill.map { encoded(list: [try solid($0)]) }, "strokePaints": try stroke.map { encoded(list: [try solid($0)]) }, "strokeWeight": encoded(weight), "strokeAlign": encoded(0), "strokeCap": cap == 0 ? nil : encoded(cap), "strokeJoin": encoded(join)])
    n.p = try load(n.index); try edit(n, .shape(.points(s))); return n }

  /// A section, with the look it has in files made elsewhere.
  public func createSection(_ name: String, in parent: Node, frame f: CGRect, color: [CGFloat]?) throws -> Node {
    let n = try create("SECTION", name: name, in: parent, frame: f)
    try patch(n.index, ["cornerRadius": encoded(2.0 as CGFloat), "fillPaints": encoded(list: [try solid(color ?? [1, 1, 1, 1])]), "strokePaints": encoded(list: [try solid([0, 0, 0, 0.1])]), "frameMaskDisabled": Data([1])]); n.p = try load(n.index); return n }

  /// Whether a frame hides what lies outside it.
  public func setClip(_ n: Node, _ on: Bool) throws {
    guard ["FRAME", "SYMBOL"].contains(n.p.type ?? ""), !n.insideInstance else { throw Refusal(message: "Only frames can cut off what lies outside them") }
    if let r = recorder { note(n, r) }; try put(n, ["frameMaskDisabled": Data([on ? 0 : 1])]); n.p.noClip = !on; n.dirty() }
  /// One radius per corner: top left, top right, bottom right, bottom left.
  public func setCorners(_ n: Node, _ r: [CGFloat]) throws {
    if Set(r).count == 1 { try edit(n, .radius(r[0])); return }; if let s = recorder { note(n, s) }; let r = r.map { max($0, 0) }
    var ch: [String: Data?] = ["cornerRadius": nil as Data?, "rectangleCornerRadiiIndependent": Data([1]), "fillGeometry": nil as Data?, "strokeGeometry": nil as Data?]
    for (k, v) in zip(["TopLeft", "TopRight", "BottomRight", "BottomLeft"], r) { ch["rectangle\(k)CornerRadius"] = encoded(v) }
    try put(n, ch); n.p.radii = r; n.p.fillGeo = nil; n.p.strokeGeo = nil; n.dirty() }
  /// A name given to a text by hand stays when the words change.
  public func nameText(_ n: Node, _ name: String) throws { if let r = recorder { note(n, r) }; try patch(n.index, ["name": encoded(text: name), "autoRename": Data([0])]); n.p.name = name; n.dirty() }
  /// The colour around the screens of a page.
  public func setPageColor(_ page: Node, _ c: [CGFloat]) throws {
    guard page.p.type == "CANVAS" else { throw Refusal(message: "That isn't a page") }; if let r = recorder { note(page, r) }
    let v = [c[0], c[1], c[2], 1]; try patch(page.index, ["backgroundColor": encoded(v[0], v[1], v[2], 1), "backgroundOpacity": encoded(1.0 as CGFloat), "backgroundEnabled": Data([1])]); page.p.background = v; page.dirty() }

  /// Fills a layer with a gradient, in place of fill `i`, or adds one. Points are parts of the layer's box. Without `to`, a radial one reaches the sides.
  public func setGradient(_ n: Node, _ i: Int, radial: Bool, from: CGPoint, to: CGPoint?, stops: [([CGFloat], CGFloat)]) throws {
    var i = i; let have = n.p.fills ?? [], type = radial ? 2 : 1
    if have.isEmpty { try edit(n, .paint(.fills, .add)); i = 0 }
    else { guard have.indices.contains(i) else { throw Refusal(message: "There is no fill \(i). This layer has \(have.count)") }
      if have[i].type > 4 { guard i == have.count - 1 else { throw Refusal(message: "That fill is a picture with others in front of it. Remove it first") }; try edit(n, .paint(.fills, .remove(i))); try edit(n, .paint(.fills, .add)) } }
    try edit(n, .paint(.fills, .kind(i, type))); try edit(n, .paint(.fills, .stops(i, stops)))
    let z = n.p.size ?? .zero, w = max(z.width, 0.001), h = max(z.height, 0.001); var l = GradientLine(n.p.fills![i]); l.from = from
    if let to { l.to = to; let k: CGFloat = radial ? 1 : 0.5, dx = (to.x - from.x) * w, dy = (to.y - from.y) * h; l.side = CGPoint(x: from.x - dy * k / w, y: from.y + dx * k / h) }
    else { l.to = CGPoint(x: from.x + 0.5, y: from.y); l.side = CGPoint(x: from.x, y: from.y + 0.5) }
    guard let t = l.transform(type) else { throw Refusal(message: "A gradient has to start and end in different places") }
    try edit(n, .paint(.fills, .transform(i, t))); if have.indices.contains(i) { try edit(n, .paint(.fills, .opacity(i, 1))); try edit(n, .paint(.fills, .visible(i, true))) } }
  /// The ends of a line at an angle as CSS has it: 0 goes up, 90 to the right, and the corners get the first and the last colour.
  public static func gradientEnds(_ degrees: CGFloat, _ z: CGSize) -> (CGPoint, CGPoint) {
    let a = degrees * .pi / 180, w = max(z.width, 0.001), h = max(z.height, 0.001), l = (abs(w * sin(a)) + abs(h * cos(a))) / 2, x = sin(a) * l / w, y = -cos(a) * l / h
    return (CGPoint(x: 0.5 - x, y: 0.5 - y), CGPoint(x: 0.5 + x, y: 0.5 + y)) }
}
