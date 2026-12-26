import Foundation
import CoreGraphics

/// The stroke the pen, the pencil and the brush draw with: its color and weight, its ends and joins, its dashes, and whether it is made with a brush or drawn by hand.
/// It doesn't belong to any file, so it can be kept in the settings. A brush is remembered by its name too, since another file may have one like it.
public struct PenLook: Equatable, Codable {
  /// Without a color each line picks its own: black, or white on something dark.
  public var weight: CGFloat, color: [CGFloat]?, opacity: CGFloat = 1, cap = 0, join = 0, miter: CGFloat = 4, dash: [CGFloat] = []
  /// A gradient in place of the color: which kind, its colors with their places, and where it runs. And how the paint mixes with what is below it, see `Blend`.
  public struct Shade: Equatable, Codable, Sendable { public var kind: Int, stops: [[CGFloat]], turn: [CGFloat] }
  public var shade: Shade?, blend: Int?
  /// How far apart the bends of a line drawn by hand are, how far it strays, and how round they are.
  public var drawn: [CGFloat]?
  public var brush: String?, brushID: GUID?, backward = false
  /// How the marks of a brush lie: gap, wiggle, turn, rotation and sizes.
  public var marks: [CGFloat]?
  /// Widths along the line: where, and how much to both sides.
  public var stops: [[CGFloat]] = []
  public init(_ weight: CGFloat) { self.weight = weight }
  /// What the tools start with before anything was chosen.
  public static var pen: PenLook { PenLook(1) }
  public static var pencil: PenLook { var l = PenLook(3); l.cap = 1; l.join = 2; return l }
  public static var brush: PenLook { var l = PenLook(10); l.brush = "Ink"; return l }
  /// The same color and weight with the brush of another look.
  public func painted(as o: PenLook) -> PenLook { var l = o; l.weight = weight; l.color = color; l.opacity = opacity; l.shade = shade; l.blend = blend; return l }
  /// Another paint, a color or a gradient. The color a line would get anyway is no choice: it goes on changing with what lies behind.
  public mutating func take(_ p: Paint, ink: [CGFloat]) {
    opacity = p.opacity; blend = p.blend > 1 ? p.blend : nil; shade = p.isGradient ? Shade(p) : nil; let c = Array(p.color.prefix(3)); color = p.isGradient || Swift.zip(c, ink).allSatisfy { abs($0 - $1) < 0.002 } ? nil : c + [1] }
  /// Another brush, laid down the way it brings along, or none. Whatever can't go with a brush goes.
  public mutating func take(_ b: BrushChoice?) { drawn = nil; stops = []; dash = b == nil ? dash : []; backward = false; brushID = b?.id; brush = b?.name; marks = b.flatMap { $0.scatters ? $0.marks : nil } }
  /// `start` is the color the line began with. As long as nobody changed it, the next line picks its own again.
  public init(of n: Node, start: [CGFloat]?) {
    weight = n.p.sided == true ? n.strokeSides.max() ?? 1 : n.p.strokeWeight ?? 1; guard let p = n.p.strokes?.last(where: \.visible) ?? n.p.strokes?.last else { return }
    opacity = p.opacity; blend = p.blend > 1 ? p.blend : nil; if p.isGradient { shade = Shade(p); return }; guard let c = p.type == 0 ? p.color : p.stops.first?.0, c.count > 2 else { return }
    if let start, !Swift.zip(c.prefix(3), start.prefix(3)).contains(where: { abs($0 - $1) > 0.002 }) { return }; color = Array(c.prefix(3)) + [1] }
  public var isPlain: Bool { drawn == nil && brush == nil }
}

extension PenLook.Shade {
  init(_ p: Paint) { let t = p.transform; self.init(kind: p.type, stops: p.stops.map { s in (0..<4).map { s.0.count > $0 ? s.0[$0] : 1 } + [s.1] }, turn: [t.a, t.b, t.c, t.d, t.tx, t.ty]) }
}
extension Scene {
  /// What a line with this look is painted with, as it stands in a file.
  public func looseFill(of l: PenLook, ink: [CGFloat]) throws -> LooseFill {
    var f = try looseFill(color: l.color ?? ink, opacity: l.opacity)
    if let s = l.shade, (1...4).contains(s.kind), s.stops.count > 1, s.stops.allSatisfy({ $0.count == 5 }), s.turn.count == 6 { for c in [.kind(0, s.kind), .stops(0, s.stops.map { (Array($0.prefix(4)), $0[4]) }), .transform(0, CGAffineTransform(a: s.turn[0], b: s.turn[1], c: s.turn[2], d: s.turn[3], tx: s.turn[4], ty: s.turn[5]))] as [PaintChange] { f = try change(f, c) } }
    if let b = l.blend { f = try change(f, .blend(0, b)) }; return f }
  /// The stroke of a layer, as the next line would get it.
  public func penLook(_ n: Node, start: [CGFloat]? = nil) -> PenLook {
    var l = PenLook(of: n, start: start); let k = look(n); l.cap = n.p.dashCap; if n.p.type == "LINE" { l.cap = 0 }; l.join = k.join; l.miter = k.miter; l.dash = n.p.dash ?? []; if !l.dash.contains(where: { $0 > 0 }) { l.dash = [] }
    if n.p.type == "VECTOR", let q = try? shape(n.index) { let e = Set(q.net.ends.map(q.cap(of:))); if e.count == 1, let c = e.first { l.cap = c } }
    guard let r = rough(n) else { return l }
    if r.hasBrush, let id = r.brush, let b = allBrushes().first(where: { $0.id == id }) { l.brush = b.name; l.brushID = id; l.backward = r.backward == true; if b.scatters, let s = r.scatter { l.marks = [s.gap, s.wiggle, s.turn, s.rotation, s.sizes] } }
    else if r.isDrawn { l.drawn = [r.frequency ?? 1, r.wiggle ?? 0, r.smoothen ?? 0] } else if let s = r.stops, !s.isEmpty { l.stops = s.map { [$0.at, $0.up, $0.down] } }
    return l }
  /// The brush meant by a look, in this file: the same one, or one of that name.
  public func brush(for l: PenLook) -> (id: GUID?, own: Int?)? {
    guard let name = l.brush else { return nil }; let all = allBrushes(); if let b = all.first(where: { $0.id == l.brushID && $0.name == name }) ?? all.first(where: { $0.name == name }) { return (b.id, nil) }
    return Self.ownBrushes.firstIndex(of: name).map { (nil, $0) } }
  /// Draws a new vector with the pen or the pencil. The points are in the coordinates of `parent`; `ink` is the color where none was chosen.
  /// `seed` is what chance started from while the line was only shown.
  public func draw(_ q: Settled, in parent: Node, look l: PenLook, ink: [CGFloat], seed: UInt64? = nil) throws -> Node {
    // Settled points lie at 0, 0; where they were drawn is kept beside them.
    var s = q.shape, pen = l; s.net.transform(CGAffineTransform(translationX: q.origin.x, y: q.origin.y)); if pen.color == nil { pen.color = ink }; s.look = StrokeLook(); s.look.weight = l.weight; s.look.join = l.join; s.look.miter = l.miter; s.look.cap = 0; let plain = [0, 1, 2].contains(l.cap); if plain { s.look.cap = l.cap }
    // Set before the points, so that the outline is made only once.
    let n = try create(Settled(s), in: parent, pen: pen); if l.join == 0, l.miter != 4 { try edit(n, .shape(.miter(Miter.angle(l.miter)))) }; if !plain { try edit(n, .shape(.cap(l.cap))) }
    if let d = l.drawn, d.count == 3 { try edit(n, .shape(.rough(.drawn((frequency: d[0], wiggle: d[1], smoothen: d[2]))))) }
    else if let c = try laid(l, seed) { try edit(n, .shape(.rough(c))) }
    else { if !l.dash.isEmpty { try edit(n, .look(.dash(l.dash))) }; if !l.stops.isEmpty, l.stops.allSatisfy({ $0.count == 3 }), !s.net.forks { try edit(n, .shape(.rough(.widths(l.stops.map { .init(at: $0[0], up: $0[1], down: $0[2]) })))) } }
    if let seed, let r = rough(n)?.seed, r != seed { try edit(n, .shape(.rough(.seed(seed)))) }
    return n }
  /// How a line with this look is painted before it is in the file.
  public func sketch(_ l: PenLook, seed: UInt64) -> StrokeLook {
    var s = StrokeLook(); s.weight = l.weight; s.cap = l.cap; s.join = l.join; s.miter = l.miter; let r = Rough(); r.seed = seed
    if let d = l.drawn, d.count == 3 { (r.frequency, r.wiggle, r.smoothen) = (d[0], d[1], d[2]) }
    else if let b = brush(for: l) { r.brush = b.id ?? 1; r.backward = l.backward
      // One of its own, since this one is worked with beside the main thread.
      if let k = b.own { r.art = Rough.Brush(OwnBrush.all[k].path(k), scatters: OwnBrush.all[k].scatters); r.scatter = OwnBrush.all[k].scatter } else if let g = b.id, let a = brush(g) { r.art = Rough.Brush(a.shape, scatters: a.scatters, evenOdd: a.rule == .evenOdd); if a.scatters { r.scatter = scatter(of: g) } }
      if let m = l.marks, m.count == 5 { var t = Rough.Scatter(); (t.gap, t.wiggle, t.turn, t.rotation, t.sizes) = (m[0], m[1], m[2], m[3], m[4]); r.scatter = t } }
    else { s.dash = l.dash; if !l.stops.isEmpty, l.stops.allSatisfy({ $0.count == 3 }) { r.stops = l.stops.map { .init(at: $0[0], up: $0[1], down: $0[2]) } } }
    s.rough = r.counts ? r : nil; return s }
  /// For tests: which share of a line only one of them covers, the one in the file or the one that was shown while it was drawn. The points are where they were on the page.
  public func apartForTests(_ n: Node, _ net: Network, _ l: PenLook, seed: UInt64) -> CGFloat {
    var t = n.toPage; guard let a = n.p.strokeGeo.map({ outlines($0, n.p.geoScale ?? 1) })?.copy(using: &t), let b = net.stroke(CGSize(width: 1, height: 1), sketch(l, seed: seed)) else { return 1 }
    return Self.inkArea(a.symmetricDifference(b, using: .winding)) / max(Self.inkArea(a), 1e-6) }
}
