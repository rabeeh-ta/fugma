import CoreGraphics
import Foundation

/// One moving part between two looks of a design: a colour, a picture, or a frame with parts of its own.
/// It is worked out once, away from the screen; after that nothing has to be drawn again until the movement is over.
public final class Piece {
  /// Where a part is in the part around it.
  public struct Seat: Equatable { public var middle = CGPoint.zero, size = CGSize.zero, turn: CGFloat = 0, flipped = false, alpha: CGFloat = 1
    public var box: CGRect { CGRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height) } }
  public struct Paintable: Equatable { public var fill: [CGFloat] = [0, 0, 0, 0], edge: [CGFloat] = [0, 0, 0, 0], thick: CGFloat = 0 }
  public enum Face {
    case none
    /// A box in one colour, with a border inside it.
    case flat(Paintable, Paintable)
    /// The same picture all the way. The box is where it lies in the part.
    case picture(CGImage, CGRect)
    /// One shape that changes colour.
    case tinted(CGImage, CGRect, [CGFloat], [CGFloat])
    /// One picture turns into another. `covers`: the new one hides the old one, which can stay until then. `stretch`: both follow the size.
    case fade(CGImage?, CGRect, CGImage?, CGRect, covers: Bool, stretch: Bool) }
  /// Its place among the names around it, the same each time the design is looked at.
  public let key: String
  public internal(set) var from: Seat?, to: Seat?, face = Face.none, kids: [Piece] = [], clips = false, round: (CGFloat, CGFloat) = (0, 0)
  init(_ k: String) { key = k }
  public var count: Int { kids.reduce(1) { $0 + $1.count } }
  /// Pixels of all its pictures.
  public var pixels: Int { var n = 0; func add(_ i: CGImage?) { n += (i?.width ?? 0) * (i?.height ?? 0) }
    switch face { case .picture(let i, _), .tinted(let i, _, _, _): add(i); case .fade(let a, _, let b, _, _, _): add(a); add(b); default: break }; return kids.reduce(n) { $0 + $1.pixels } }
}
/// A whole movement, ready to be shown.
public struct Motion {
  public let pieces: [Piece]
  /// What lies behind and in front of the parts that move, and the part of the page they cover.
  public let ground: CGImage?, front: CGImage?, area: CGRect
  /// The old look fades into the new one as a whole.
  public var dissolves = false
  /// What its colors mean.
  public var profile = ColorProfile.srgb
  /// What the screen can show at once instead of a picture. Made by whoever shows it.
  public var ready: [ObjectIdentifier: AnyObject] = [:]
  /// Every picture in it.
  public var pictures: [CGImage] { var l = [ground, front].compactMap { $0 }; func add(_ q: Piece) { switch q.face { case .picture(let i, _), .tinted(let i, _, _, _): l.append(i); case .fade(let a, _, let b, _, _, _): l += [a, b].compactMap { $0 }; case .none, .flat: break }; q.kids.forEach(add) }; pieces.forEach(add); return l }
}

/// How part of a screen looked before something changed. Taking it only notes which values the layers had.
public final class Before {
  public let root: Node; let page: Node; fileprivate var props: [ObjectIdentifier: Props] = [:], lists: [ObjectIdentifier: [Node]] = [:], held: [Node] = []
  fileprivate init(_ r: Node, _ p: Node) { root = r; page = p }
  func p(_ n: Node) -> Props { props[ObjectIdentifier(n)] ?? n.p }
  func kids(_ n: Node) -> [Node] { lists[ObjectIdentifier(n)] ?? n.children }
}

extension Stage {
  /// Notes how things are around a copy before another state is shown. nil if that would take too long to look through.
  public func before(_ n: Node) -> Before? {
    guard let up = n.parent else { return nil }; var top = up, k = up
    while k.p.type != "CANVAS", k.arranges { top = k; if !k.hugs(0) && !k.hugs(1) { break }; guard let q = k.parent, q.p.type != "CANVAS" else { break }; k = q }
    let b = Before(top, page); var left = 6000
    func go(_ q: Node, _ deep: Bool) { left -= 1; let id = ObjectIdentifier(q); b.props[id] = q.p; b.held.append(q); guard q !== n, q.loaded, q.hasChildren, left > 0 else { return }; b.lists[id] = q.children; if deep { for c in q.children { go(c, true) } } else { for c in q.children { let i = ObjectIdentifier(c); b.props[i] = c.p; b.held.append(c); left -= 1 } } }
    go(top, top.arranges); return left > 0 ? b : nil }
  /// The other screen as it is now, for going from one to the other.
  public var asIs: Before { Before(screen, page) }
}

/// Works out how the layers of one look become those of the next. Layers belong together when they have the same name in the same place of the tree.
public final class Mover {
  let painter: Painter, was: Before, scale: CGFloat, view: CGRect, until: Date; private var left: Int, tights: [ObjectIdentifier: CGRect] = [:]
  /// From the old page to the new one, for screens scrolled to different places.
  private let shift: CGPoint
  /// Set when there wasn't enough time; then nothing is shown rather than half of it.
  public private(set) var late = false
  /// Called between pictures, so others can have the document. Returning false gives up.
  public var pause: (() -> Bool)?
  /// Runs what doesn't need the document.
  public var apart: ((() -> Void) -> Void)?
  /// `scale` is pixels for each unit of the page, `view` the part of the page in sight.
  public init(_ p: Painter, _ b: Before, scale s: CGFloat, view v: CGRect, shift d: CGPoint = .zero, pictures: Int = 160, within: Double = 0.12) { painter = p; was = b; scale = s; view = v; shift = d; left = pictures; until = Date().addingTimeInterval(within) }

  /// Where a layer that is on only one of the screens comes from, or goes to. nil: it fades where it is.
  public struct Slide { struct Way { var by: CGVector, alpha: CGFloat }; var comes: Way?, goes: Way?
    /// `size` is the part of the screen in view. nil for a movement without a direction.
    public init?(_ move: String, _ size: CGSize) {
      guard let end = move.split(separator: "_").last, let v = ["LEFT": CGVector(dx: -size.width, dy: 0), "RIGHT": CGVector(dx: size.width, dy: 0), "TOP": CGVector(dx: 0, dy: -size.height), "BOTTOM": CGVector(dx: 0, dy: size.height)][String(end)] else { return nil }
      let full = Way(by: v, alpha: 1), slow = Way(by: CGVector(dx: v.dx * -0.3, dy: v.dy * -0.3), alpha: 0), out = move.contains("_OUT_TO_"); if out { goes = full } else { comes = full }
      if move.hasPrefix("SLIDE") { if out { comes = slow } else { goes = slow } } else if move.hasPrefix("PUSH") { goes = Way(by: CGVector(dx: -v.dx, dy: -v.dy), alpha: 1) } else if !move.hasPrefix("MOVE") { return nil } } }
  /// Set where only matching layers move by themselves and the rest follows another movement.
  /// https://help.figma.com/hc/en-us/articles/360039818874 (Smart animate matching layers)
  public var slide: Slide?
  /// Whether a layer stays in place while its frame scrolls. With a `slide`, those that match don't move and the others fade. The second value: it is one of the screen before.
  public var fixed: (Node, Bool) -> Bool = { _, _ in false }
  /// The other end of the way of a layer that is on one of the screens only. `way` goes from the layer around it to the page.
  private func far(_ s: Piece.Seat, _ w: Slide.Way?, _ way: CGAffineTransform) -> Piece.Seat? {
    guard let w, abs(way.a * way.d - way.b * way.c) > 1e-9 else { return nil }; let i = way.inverted(); var o = s; o.middle.x += w.by.dx * i.a + w.by.dy * i.c; o.middle.y += w.by.dx * i.b + w.by.dy * i.d; o.alpha *= w.alpha; return o }
  /// The same place in the window, for a layer around it that is somewhere else at the other end.
  private func held(_ s: Piece.Seat, _ here: CGAffineTransform, _ there: CGAffineTransform, _ alpha: CGFloat) -> Piece.Seat { var o = s; if abs(there.a * there.d - there.b * there.c) > 1e-9 { o.middle = s.middle.applying(here.concatenating(there.inverted())) }; o.alpha *= alpha; return o }

  // MARK: Comparing
  private func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 0.01 }
  private func near(_ a: CGSize?, _ b: CGSize?) -> Bool { near(a?.width ?? 0, b?.width ?? 0) && near(a?.height ?? 0, b?.height ?? 0) }
  private func near(_ a: CGAffineTransform?, _ b: CGAffineTransform?) -> Bool { let a = a ?? .identity, b = b ?? .identity; return near(a.tx, b.tx) && near(a.ty, b.ty) && lined(a, b) }
  private func lined(_ a: CGAffineTransform, _ b: CGAffineTransform) -> Bool { abs(a.a - b.a) + abs(a.b - b.b) + abs(a.c - b.c) + abs(a.d - b.d) < 1e-3 }
  private func same(_ a: [CGFloat]?, _ b: [CGFloat]?) -> Bool { (a ?? []).count == (b ?? []).count && zip(a ?? [], b ?? []).allSatisfy { abs($0 - $1) < 0.001 || $0.isNaN && $1.isNaN } }
  private func same(_ a: [Paint]?, _ b: [Paint]?) -> Bool {
    let x = (a ?? []).filter { $0.visible && $0.opacity > 0 }, y = (b ?? []).filter { $0.visible && $0.opacity > 0 }
    return x.count == y.count && zip(x, y).allSatisfy { p, q in p.type == q.type && near(p.opacity, q.opacity) && p.blend == q.blend && p.pattern == nil && q.pattern == nil && (p.type != 0 || same(p.color, q.color)) && p.image == q.image && p.scaleMode == q.scaleMode && near(p.scale, q.scale) && (p.adjust ?? []) == (q.adjust ?? [])
      && (p.type == 0 || lined(p.transform, q.transform) && abs(p.transform.tx - q.transform.tx) + abs(p.transform.ty - q.transform.ty) < 1e-3) && p.stops.count == q.stops.count && zip(p.stops, q.stops).allSatisfy { same($0.0, $1.0) && near($0.1, $1.1) } } }
  private func same(_ a: [Effect]?, _ b: [Effect]?) -> Bool {
    let x = (a ?? []).filter(\.visible), y = (b ?? []).filter(\.visible)
    return x.count == y.count && zip(x, y).allSatisfy { $0.type == $1.type && $0.offset == $1.offset && near($0.radius, $1.radius) && near($0.spread, $1.spread) && $0.behind == $1.behind && $0.blend == $1.blend && same($0.color, $1.color) && $0.extra == nil && $1.extra == nil } }
  private func same(_ a: [PathRef]?, _ b: [PathRef]?) -> Bool { a == nil && b == nil || a?.count == b?.count && zip(a!, b!).allSatisfy { x, y in if x.evenOdd != y.evenOdd { return false }; if x.blob == y.blob { return true }; guard let p = painter.path(x.blob), let q = painter.path(y.blob) else { return false }; return p == q } }
  private func sameLetters(_ a: Props, _ b: Props) -> Bool { let x = a.glyphs ?? [], y = b.glyphs ?? []; return x.count == y.count && zip(x, y).allSatisfy { $0.blob == $1.blob && near($0.position.x, $1.position.x) && near($0.position.y, $1.position.y) && near($0.size, $1.size) && $0.rotation == $1.rotation && $0.emoji == $1.emoji } && (a.decorations ?? []).count == (b.decorations ?? []).count && (a.styleTable?.count ?? 0) == 0 && (b.styleTable?.count ?? 0) == 0 }
  /// The outline alone, whatever its colour.
  private func sameShape(_ a: Props, _ b: Props) -> Bool {
    guard a.type == b.type, near(a.size, b.size), same(a.radii, b.radii), near(a.strokeWeight ?? 0, b.strokeWeight ?? 0), a.strokeSide == b.strokeSide, a.strokeCap == b.strokeCap, a.strokeJoin == b.strokeJoin, a.miter == b.miter, a.sided == b.sided, same(a.sides, b.sides), same(a.dash, b.dash), same(a.arc, b.arc), a.smoothing == b.smoothing, near(a.geoScale ?? 1, b.geoScale ?? 1) else { return false }
    if a.type == "TEXT" || a.type == "TEXT_PATH" { return sameLetters(a, b) }
    return Painter.boxes.contains(a.type ?? "") && a.type != "ELLIPSE" || same(a.fillGeo, b.fillGeo) && same(a.strokeGeo, b.strokeGeo) }
  /// The layer itself, apart from its place, its fading and what is in it.
  private func sameFace(_ a: Props, _ b: Props) -> Bool { a.same(b) || sameShape(a, b) && same(a.fills, b.fills) && same(a.strokes, b.strokes) && same(a.effects, b.effects) && (a.blend ?? 1) == (b.blend ?? 1) && a.copies == nil && b.copies == nil }
  private func shown(_ l: [Node], _ old: Bool) -> [Node] { l.filter { (old ? was.p($0) : $0.p).visible != false && ((old ? was.p($0) : $0.p).opacity ?? 1) > 0 } }
  /// Everything looks the same, wherever it is.
  private func same(_ a: Node, _ b: Node, _ deep: Int = 0) -> Bool {
    let p = was.p(a), q = b.p; _ = pause?(); guard deep < 60, sameFace(p, q), (p.mask ?? false) == (q.mask ?? false), (p.noClip ?? false) == (q.noClip ?? false) else { return false }
    if !a.hasChildren && !b.hasChildren { return true }
    let x = shown(was.kids(a), true), y = shown(b.children, false); return x.count == y.count && zip(x, y).allSatisfy { c, d in near(was.p(c).transform, d.p.transform) && near(was.p(c).opacity ?? 1, d.p.opacity ?? 1) && same(c, d, deep + 1) } }

  // MARK: Pictures
  /// What a layer paints, in its own coordinates, without the wide margin that reading ahead needs.
  private func tight(_ n: Node, _ p: Props, _ kids: [Node], _ old: Bool, alone: Bool = false) -> CGRect {
    _ = pause?()
    let id = ObjectIdentifier(n); if !old, !alone, let r = tights[id] { return r }
    let box = CGRect(origin: .zero, size: p.size ?? .zero), has = !(p.strokes ?? []).filter({ $0.visible }).isEmpty, w = p.strokeWeight ?? 0; var out: CGFloat = 1
    if has { out += p.type == "LINE" || p.type == "VECTOR" ? w * 5 : p.strokeSide == 1 ? 0 : w }
    if p.type == "TEXT" { out += (p.glyphs?.map(\.size).max() ?? p.fontSize ?? 12) * 0.35 }
    if p.type == "VECTOR" || p.type == "BOOLEAN_OPERATION" { out += 2 }
    var r = box.insetBy(dx: -out, dy: -out)
    if !alone, !kids.isEmpty, !(p.type != "CANVAS" && p.noClip != true && p.resizeToFit != true && p.type != "SECTION" && p.type != "BOOLEAN_OPERATION") {
      for k in kids { let q = old ? was.p(k) : k.p; guard q.visible != false else { continue }; r = r.union(tight(k, q, old ? was.kids(k) : k.hasChildren ? k.children : [], old).applying(q.transform ?? .identity)) } }
    for e in p.effects ?? [] where e.visible { let d = e.reach; r = r.insetBy(dx: -d, dy: -d) }
    if p.copies != nil { r = r.union(n.extent) }
    if !old, !alone { tights[id] = r }; return r }
  /// Draws some layers of one parent, in the parent's coordinates. `place` goes from there to the page.
  private func picture(_ l: [Node], _ box: CGRect, _ place: [CGAffineTransform]) -> (CGImage, CGRect)? {
    if Date() > until || late || pause?() == false { late = true; return nil }; left -= 1
    // Only what comes into sight, a little more for what swings past its place.
    var seen = CGRect.null; let more = view.insetBy(dx: -view.width * 0.1, dy: -view.height * 0.1)
    for t in place { let d = t.a * t.d - t.b * t.c; guard abs(d) > 1e-9 else { continue }; seen = seen.union(more.applying(t.inverted())) }
    var r = box.intersection(seen); guard !r.isNull, r.width > 0, r.height > 0 else { return nil }
    var k = scale; let area = r.width * r.height * k * k; if area > 9_000_000 { k *= sqrt(9_000_000 / area) }
    r = CGRect(x: floor(r.minX * k) / k, y: floor(r.minY * k) / k, width: 0, height: 0).union(CGRect(x: ceil(r.maxX * k) / k, y: ceil(r.maxY * k) / k, width: 0, height: 0))
    guard let im = painter.sketch(l, r, scale: k, pause: pause, apart: apart) else { return nil }; return (im, CGRect(x: r.minX, y: r.minY, width: CGFloat(im.width) / k, height: CGFloat(im.height) / k)) }
  /// A layer by itself: straight, not faded, with the values it had then, and with or without what is in it.
  private func bare(_ n: Node, _ p: Props, _ kids: [Node]?) -> (draw: Node, hold: Node) {
    var q = p; q.transform = .identity; q.opacity = 1; q.visible = true; q.blend = nil; q.mask = nil
    let base = Node(q, n.index); base.insideInstance = n.insideInstance; base.hasChildren = !(kids ?? []).isEmpty
    let c = Node(copyOf: base); c.fill(kids ?? [], base.ownExtent.union(n.extent)); return (c, base) }
  private func shot(_ n: Node, old: Bool, alone: Bool = false, _ place: [CGAffineTransform]) -> (CGImage, CGRect)? {
    let p = old ? was.p(n) : n.p, kids = alone || !n.hasChildren ? [] : old ? was.kids(n) : n.children, d = bare(n, p, kids), box = tight(n, p, kids, old, alone: alone)
    return withExtendedLifetime(d.hold) { picture([d.draw], box, place) } }

  // MARK: Matching
  private func seat(_ p: Props) -> Piece.Seat {
    let t = p.transform ?? .identity, z = p.size ?? .zero, flip = t.a * t.d - t.b * t.c < 0
    return Piece.Seat(middle: CGPoint(x: z.width / 2, y: z.height / 2).applying(t), size: z, turn: atan2(t.b, t.a), flipped: flip, alpha: min(max(p.opacity ?? 1, 0), 1)) }
  /// Leaning layers can't be taken apart into a place, a size and an angle.
  private func straight(_ p: Props) -> Bool { let t = p.transform ?? .identity, l = hypot(t.a, t.b), m = hypot(t.c, t.d); return abs(l - 1) < 0.01 && abs(m - 1) < 0.01 && abs(t.a * t.c + t.b * t.d) < 0.01 }
  private func boxy(_ p: Props) -> Bool { ["FRAME", "SYMBOL", "INSTANCE", "SECTION"].contains(p.type ?? "") }
  private func opens(_ n: Node, _ p: Props, _ kids: [Node]) -> Bool {
    boxy(p) && straight(p) && p.copies == nil && (p.blend ?? 1) <= 1 && !(p.effects ?? []).contains { $0.visible && ($0.type == 2 || $0.type == 3 || $0.type > 3) } && !kids.contains { $0.p.mask == true || (Painter.blends[$0.p.blend ?? 0] != nil) } }
  /// The one colour of a box that can be painted without a picture.
  private func plain(_ p: Props) -> Piece.Paintable? {
    guard Painter.boxes.contains(p.type ?? ""), p.type != "ELLIPSE", (p.effects ?? []).allSatisfy({ !$0.visible }), Set((p.radii ?? [0]).map { ($0 * 100).rounded() }).count <= 1, (p.smoothing ?? 0) == 0, p.copies == nil, p.arc == nil else { return nil }
    var o = Piece.Paintable()
    for f in p.fills ?? [] where f.visible && f.opacity > 0 { guard f.type == 0, Painter.blends[f.blend] == nil, f.color.count == 4 else { return nil }
      let a = f.color[3] * f.opacity, b = o.fill[3], s = a + b * (1 - a); if s > 0 { for i in 0..<3 { o.fill[i] = (f.color[i] * a + o.fill[i] * b * (1 - a)) / s } }; o.fill[3] = s }
    let l = (p.strokes ?? []).filter { $0.visible && $0.opacity > 0 }; if !l.isEmpty, (p.strokeWeight ?? 0) > 0 {
      guard l.count == 1, l[0].type == 0, Painter.blends[l[0].blend] == nil, p.strokeSide == 1, p.sided != true, (p.dash ?? []).isEmpty, l[0].color.count == 4 else { return nil }
      o.edge = Array(l[0].color[0..<3]) + [l[0].color[3] * l[0].opacity]; o.thick = p.strokeWeight ?? 0 }
    // Nothing to see has the colour of what it turns into.
    return o }
  private func radius(_ p: Props) -> CGFloat { let z = p.size ?? .zero; return min(p.radii?.max() ?? 0, min(z.width, z.height) / 2) }
  /// The single plain colour of letters or a drawn shape.
  private func ink(_ p: Props) -> [CGFloat]? {
    if p.type != "TEXT", !p.regionFills.isEmpty { return nil }
    let a = (p.fills ?? []).filter { $0.visible && $0.opacity > 0 }, b = (p.strokes ?? []).filter { $0.visible && $0.opacity > 0 && (p.strokeWeight ?? 0) > 0 }
    let one = a.first ?? b.first; guard let one, a.count + b.count == 1 || a.count == 1 && b.count == 1 && same(a, b), one.type == 0, Painter.blends[one.blend] == nil, one.color.count == 4, (p.effects ?? []).allSatisfy({ !$0.visible }), !(p.glyphs ?? []).contains(where: { !$0.emoji.isEmpty }) else { return nil }
    return Array(one.color[0..<3]) + [one.color[3] * one.opacity] }

  /// One layer that was there, is there, or both. `a` is how it was. `up` and `down` go from the layer around it to the page, before and after.
  private func pair(_ a: Node?, _ b: Node?, _ key: String, _ up: CGAffineTransform, _ down: CGAffineTransform, _ deep: Int = 0) -> Piece? {
    let o = Piece(key), p = a.map(was.p), q = b?.p; o.from = p.map(seat); o.to = q.map(seat)
    let x = p.map { ($0.transform ?? .identity).concatenating(up) }, y = q.map { ($0.transform ?? .identity).concatenating(down) }, places = [x, y].compactMap { $0 }
    guard let a, let b, let p, let q, let x, let y else {      // comes or goes
      guard let n = b ?? a, let s = shot(n, old: b == nil, places) else { return nil }; o.face = .picture(s.0, s.1); if slide != nil { if let t = o.to, b != nil { o.from = fixed(n, false) ? held(t, down, up, 0) : far(t, slide?.comes, down) } else if let f = o.from { o.to = fixed(n, true) ? held(f, up, down, 0) : far(f, slide?.goes, up) } }; return o }
    if same(a, b) { guard let s = shot(b, old: false, places) else { return nil }; o.face = .picture(s.0, s.1); return o }
    let ka = shown(a.hasChildren ? was.kids(a) : [], true), kb = shown(b.hasChildren ? b.children : [], false)
    let whole = left <= 0 || deep > 24 || !opens(a, p, ka) || !opens(b, q, kb)
    if whole, boxy(p) || boxy(q) || p.type != q.type { return fade(o, a, b, places, false) }
    if !boxy(p) {
      if sameShape(p, q), let c = ink(p), let d = ink(q), (p.blend ?? 1) <= 1, (q.blend ?? 1) <= 1, let s = shot(b, old: false, places) {
        // A shape drawn in see-through ink would be faded twice.
        if c[3] > 0.995, d[3] > 0.995 { o.face = .tinted(s.0, s.1, c, d); return o } }
      if let c = plain(p), let d = plain(q) { o.face = .flat(clear(c, d), clear(d, c)); o.round = (radius(p), radius(q)); return o }
      return fade(o, a, b, places, p.type != "TEXT") }
    // A frame: its own look first, then what is in it.
    o.round = (radius(p), radius(q)); o.clips = (a.clips || b.clips) && (p.noClip != true || q.noClip != true); let hollow = Set((p.radii ?? [0]) + (q.radii ?? [0])).count > 2 || (p.radii ?? []).count > 1 && Set(p.radii!).count > 1 || (q.radii ?? []).count > 1 && Set(q.radii!).count > 1
    if hollow, o.clips { o.round = (0, 0) }
    if let c = plain(p), let d = plain(q) { o.face = .flat(clear(c, d), clear(d, c)) }
    else if sameFace(p, q) { if let s = shot(b, old: false, alone: true, places) { o.face = .picture(s.0, s.1) } }
    else { let s = shot(a, old: true, alone: true, [x]), t = shot(b, old: false, alone: true, [y]); if s != nil || t != nil { o.face = .fade(s?.0, s?.1 ?? .zero, t?.0, t?.1 ?? .zero, covers: solid(q), stretch: true) } }
    o.kids = match(b.stacked(kb), ka, key, x, y, deep + 1); return late ? nil : o }
  private func solid(_ p: Props) -> Bool { (p.fills ?? []).contains { $0.visible && $0.type == 0 && $0.opacity * ($0.color.last ?? 0) > 0.99 && Painter.blends[$0.blend] == nil } }
  /// A colour that fades out keeps its tone.
  private func clear(_ a: Piece.Paintable, _ b: Piece.Paintable) -> Piece.Paintable { var a = a; if a.fill[3] == 0 { a.fill = Array(b.fill[0..<3]) + [0] }; if a.thick == 0 || a.edge[3] == 0 { a.edge = Array(b.edge[0..<3]) + [0]; a.thick = b.thick }; return a }
  private func fade(_ o: Piece, _ a: Node, _ b: Node, _ places: [CGAffineTransform], _ stretch: Bool) -> Piece? {
    let s = shot(a, old: true, [places[0]]), t = shot(b, old: false, [places[1]]); guard s != nil || t != nil else { return nil }
    o.face = .fade(s?.0, s?.1 ?? .zero, t?.0, t?.1 ?? .zero, covers: false, stretch: stretch); return o }

  /// Texts that are called what they say have no name to go by: the nearest one in the same style is the same text. By new layer.
  /// https://help.figma.com/hc/en-us/articles/21523793229463 (Text layers)
  private func texts(_ new: [Node], _ old: [Node], _ up: CGAffineTransform, _ down: CGAffineTransform) -> [ObjectIdentifier: ObjectIdentifier] {
    let s = painter.scene, l = new.filter { $0.p.type == "TEXT" }, m = old.filter { was.p($0).type == "TEXT" }; guard !l.isEmpty, !m.isEmpty, l.count * m.count <= 900 else { return [:] }
    func place(_ p: Props, _ t: CGAffineTransform) -> CGPoint { CGPoint.zero.applying((p.transform ?? .identity).concatenating(t)) }
    let a = l.filter(s.namesItself).map { ($0, s.manner($0), place($0.p, down)) }, b = m.filter(s.namesItself).map { ($0, s.manner($0), place(was.p($0), up)) }
    var all: [(Int, Int, Int)] = []; for i in a.indices { for k in b.indices where a[i].1 == b[k].1 { all.append((i, k, Int(min(hypot(a[i].2.x - b[k].2.x, a[i].2.y - b[k].2.y), 1e9) * 100))) } }
    // Of two that are equally far the one that says the same.
    all.sort { x, y in (x.2, a[x.0].0.p.name == was.p(b[x.1].0).name ? 0 : 1, x.0, x.1) < (y.2, a[y.0].0.p.name == was.p(b[y.1].0).name ? 0 : 1, y.0, y.1) }
    var out: [ObjectIdentifier: ObjectIdentifier] = [:], used = Set<Int>(); for (i, k, _) in all where out[ObjectIdentifier(a[i].0)] == nil && !used.contains(k) { out[ObjectIdentifier(a[i].0)] = ObjectIdentifier(b[k].0); used.insert(k) }; return out }

  private func match(_ new: [Node], _ old: [Node], _ key: String, _ up: CGAffineTransform, _ down: CGAffineTransform, _ deep: Int) -> [Piece] {
    func kind(_ p: Props) -> String { boxy(p) ? "box" : ["ROUNDED_RECTANGLE", "RECTANGLE"].contains(p.type ?? "") ? "rectangle" : p.type ?? "" }
    var free = Array(old.enumerated()), rows: [(old: Node?, new: Node?, at: Int)] = []
    let named = texts(new, old, up, down)
    for n in new { let k = kind(n.p); if let i = named[ObjectIdentifier(n)].flatMap({ o in free.firstIndex { ObjectIdentifier($0.element) == o } }) ?? free.firstIndex(where: { o in !named.values.contains(ObjectIdentifier(o.element)) && was.p(o.element).name == n.p.name && kind(was.p(o.element)) == k }) { let o = free.remove(at: i); rows.append((o.element, n, o.offset)) } else { rows.append((nil, n, -1)) } }
    // What goes away stays just above what was under it.
    for f in free { let i = rows.lastIndex { $0.at >= 0 && $0.at < f.offset }.map { $0 + 1 } ?? 0; rows.insert((f.element, nil, f.offset), at: i) }
    var out: [Piece] = [], run: [(old: Node?, new: Node?)] = [], sort = 0, seen: [String: Int] = [:]      // 1 keeps still, 2 comes, 3 goes, 4 and 5 the same for those that stay in place
    func close() {
      guard !run.isEmpty else { return }; defer { run = [] }
      let isOld = sort == 3 || sort == 5, l = run.map { isOld ? $0.old! : $0.new! }, k = key + "/" + ["", "still", "part", "part", "held", "held"][sort] + (l.first.map { "\($0.p.name ?? "")#\(run.count)" } ?? "")
      func mine(_ n: Node) -> Props { isOld ? was.p(n) : n.p }
      let box = l.reduce(CGRect.null) { $0.union(tight($1, mine($1), $1.hasChildren ? (isOld ? was.kids($1) : $1.children) : [], isOld).applying(mine($1).transform ?? .identity)) }
      guard let s = picture(l, box, sort == 1 ? [up, down] : isOld ? [up] : [down]) else { return }
      let q = Piece(k), at = Piece.Seat(middle: CGPoint(x: s.1.midX, y: s.1.midY), size: s.1.size); q.from = sort == 2 ? far(at, slide?.comes, down) : sort == 4 ? held(at, down, up, 0) : at; q.to = sort == 3 ? far(at, slide?.goes, up) : sort == 5 ? held(at, up, down, 0) : at; q.face = .picture(s.0, CGRect(origin: .zero, size: s.1.size)); out.append(q) }
    for r in rows { if late || pause?() == false { late = true; return [] }
      let name = (r.new?.p.name ?? r.old.map { was.p($0).name ?? "" } ?? "") + "|" + kind(r.new?.p ?? was.p(r.old!)); let n = seen[name, default: 0]; seen[name] = n + 1; var s = 0
      if let a = r.old, let b = r.new { if near(was.p(a).transform, b.p.transform), near(was.p(a).opacity ?? 1, b.p.opacity ?? 1), same(a, b), b.p.mask != true { s = 1 } } else if let b = r.new { s = b === r.new && b.p.mask != true ? 2 : 0 } else { s = was.p(r.old!).same(r.old!.p) ? 3 : 0 }
      if slide != nil { if let b = r.new, r.old != nil, fixed(b, false) { close(); sort = 0; if let t = shot(b, old: false, [(b.p.transform ?? .identity).concatenating(down)]) { let q = Piece(key + "/" + name + "#\(n)"), at = seat(b.p); q.to = at; q.from = held(at, down, up, 1); q.face = .picture(t.0, t.1); out.append(q) }; continue }; if s > 1, fixed(r.new ?? r.old!, r.new == nil) { s += 2 } }
      if s == 0 || s != sort { close() }; sort = s
      if s > 0 { run.append((r.old, r.new)) } else if let q = pair(r.old, r.new, key + "/" + name + "#\(n)", up, down, deep) { out.append(q) } }
    close(); return out }

  // MARK: The whole
  /// The smallest part around everything that changed.
  private func start(_ a: Node, _ b: Node) -> (Node, Node, Node?) {
    var a = a, b = b, up = b.parent
    while a === b, sameFace(was.p(a), b.p), near(was.p(a).transform, b.p.transform), near(was.p(a).opacity ?? 1, b.p.opacity ?? 1) {
      let x = was.kids(a), y = b.children; guard x.count == y.count else { break }
      let d = x.indices.filter { i in x[i] !== y[i] || !near(was.p(x[i]).transform, y[i].p.transform) || !was.p(x[i]).same(y[i].p) && !same(x[i], y[i]) || x[i] === y[i] && !same(x[i], y[i]) }
      guard d.count == 1 else { break }; up = b; a = x[d[0]]; b = y[d[0]] }
    return (a, b, up) }
  private func name(_ n: Node) -> String { var o = "", k: Node? = n.parent; while let q = k, q.p.type != "CANVAS" { let at = q.parent?.children.firstIndex { $0 === q } ?? 0; o = "/\(q.p.name ?? "")#\(at)" + o; k = q.parent }; return o }
  /// Another state of a copy. `smart` lets every layer move by itself; otherwise the old look fades into the new one.
  public func change(smart: Bool, over: CGFloat = 0) -> Motion? {
    let (a, b, up) = start(was.root, was.root); guard let up, b !== was.page else { return nil }
    let t = up.toPage, p = was.p(a), q = b.p, x = (p.transform ?? .identity).concatenating(t), y = (q.transform ?? .identity).concatenating(t)
    let r0 = tight(a, p, a.hasChildren ? was.kids(a) : [], true).applying(x), r1 = tight(b, q, b.hasChildren ? b.children : [], false).applying(y)
    let dx = (max(abs(r0.minX - r1.minX), abs(r0.maxX - r1.maxX)) * over).rounded(.up) + 1, dy = (max(abs(r0.minY - r1.minY), abs(r0.maxY - r1.maxY)) * over).rounded(.up) + 1
    var area = r0.union(r1).insetBy(dx: -dx, dy: -dy).intersection(view), k: Node? = up; while let c = k { if c.clips { area = area.intersection(c.pageFrame) }; k = c.parent }
    guard !area.isNull, area.width > 0.5, area.height > 0.5 else { return nil }
    area = CGRect(x: floor(area.minX * scale) / scale, y: floor(area.minY * scale) / scale, width: 0, height: 0).union(CGRect(x: ceil(area.maxX * scale) / scale, y: ceil(area.maxY * scale) / scale, width: 0, height: 0))
    guard area.width * area.height * scale * scale < 24_000_000 else { return nil }
    // Everything behind it, and whatever lies over it.
    let above = self.above(b, area); if pause?() == false { late = true; return nil }; guard let ground = painter.behind(b, was.page, area, scale: scale, over: !above.isEmpty, pause: pause, apart: apart) else { return nil }; if Date() > until { late = true; return nil }
    let front = above.isEmpty ? nil : painter.sketch(above, area, scale: scale, onPage: true, pause: pause, apart: apart)
    var pieces: [Piece] = []; let key = name(b) + "/" + (b.p.name ?? "")
    if smart { guard let o = pair(a, b, key, t, t) else { return nil }; pieces = [o] }
    else { let o = Piece(key), s = shot(a, old: true, [x]), d = shot(b, old: false, [y]); o.from = seat(p); o.to = seat(q); o.face = .fade(s?.0, s?.1 ?? .zero, d?.0, d?.1 ?? .zero, covers: true, stretch: false); pieces = [o] }
    guard !late else { return nil }
    // The parts are placed in the layer around them, which may itself be turned: then only the whole can fade.
    if abs(t.b) + abs(t.c) > 1e-4 || t.a < 0 || t.d < 0 { return nil }
    if t.tx != 0 || t.ty != 0 || t.a != 1 { let holder = Piece(name(b)); holder.kids = pieces; let z = up.p.size ?? .zero, s = Piece.Seat(middle: CGPoint(x: z.width / 2, y: z.height / 2).applying(t), size: z); holder.from = s; holder.to = s; pieces = [holder] }
    return Motion(pieces: pieces, ground: ground, front: front, area: area, dissolves: !smart, profile: painter.scene.profile) }
  /// Layers of the screen that lie over `n` and reach into `area`.
  private func above(_ n: Node, _ area: CGRect) -> [Node] {
    var out: [Node] = [], k = n; while let up = k.parent { let l = up.stacked(up.children); if let i = l.firstIndex(where: { $0 === k }) { for c in l[(i + 1)...] where c.p.visible != false && c.extent.applying(c.toPage).intersects(area) { if tight(c, c.p, c.hasChildren ? c.children : [], false).applying(c.toPage).intersects(area) { out.append(c) } } }; k = up }; return out }

  /// From one screen to another.
  public func turn(to s: Stage) -> Motion? {
    let a = was.root, b = s.screen, o = CGAffineTransform(translationX: shift.x, y: shift.y); guard straight(a.p), straight(b.p) else { return nil }
    let q = Piece("screen"), up = (a.p.transform ?? .identity).concatenating(o), down = b.p.transform ?? .identity
    q.from = seat(a.p); q.from!.middle.x += shift.x; q.from!.middle.y += shift.y; q.to = seat(b.p); q.clips = a.clips || b.clips; q.round = (radius(a.p), radius(b.p))
    if let c = plain(a.p), let d = plain(b.p) { q.face = .flat(clear(c, d), clear(d, c)) } else if let x = shot(a, old: true, alone: true, [up]), let y = shot(b, old: false, alone: true, [down]) { q.face = .fade(x.0, x.1, y.0, y.1, covers: solid(b.p), stretch: true) }
    q.kids = match(b.stacked(shown(b.children, false)), shown(a.children, true), "screen", up, down, 1); return late ? nil : Motion(pieces: [q], ground: nil, front: nil, area: view, profile: painter.scene.profile) }
  /// A picture of some layers of the page, for screens that slide in over another.
  public func still(_ n: Node) -> (CGImage, CGRect)? { shot(n, old: false, [n.toPage]) }
}

extension Painter {
  /// Draws layers on a transparent ground, in the coordinates of the layer around them, or of the page.
  func sketch(_ l: [Node], _ r: CGRect, scale: CGFloat, onPage: Bool = false, pause: (() -> Bool)? = nil, apart: ((() -> Void) -> Void)? = nil) -> CGImage? {
    let w = Int((r.width * scale).rounded()), h = Int((r.height * scale).rounded()); guard w > 0, h > 0, w * h < 40_000_000 else { return nil }
    let outer = job; defer { job = outer }; var held = Decoded(); wear(scene.profile)
    while true {
      job = Job(held: held, hurry: true, pause: pause, root: l.first)
      guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
      c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: scale, y: -scale); c.translateBy(x: -r.minX, y: -r.minY)
      for n in l { c.saveGState()
        if onPage { var up: Node? = n.parent; while let k = up { if k.clips { c.clip(to: k.pageFrame) }; up = k.parent }; if let u = n.parent?.toPage { c.concatenate(u) } }
        draw(n, c); c.restoreGState() }
      if job.cancelled { return nil }; if job.missing.isEmpty { return c.makeImage() }
      held.merge(job.held) { $1 }; fetch(job.missing, &held, apart)
    }
  }
  private func fetch(_ m: Set<ImageRequest>, _ held: inout Decoded, _ apart: ((() -> Void) -> Void)?) { var new = Decoded(); if let apart { apart { new = self.decode(m) } } else { new = decode(m) }; held.merge(new) { $1 } }
  /// The page without one layer. `over`: also without everything that lies over it.
  func behind(_ n: Node, _ page: Node, _ r: CGRect, scale: CGFloat, over: Bool, pause: (() -> Bool)?, apart: ((() -> Void) -> Void)?) -> CGImage? {
    var held = Decoded()
    while true {
      var j = Job(held: held, hurry: true, pause: pause); if over { j.stop = n; j.around = around(n) } else { j.skip = n }
      guard let o = pass(page, r, scale, j) else { return nil }; if o.missing.isEmpty { return o.image }
      held.merge(o.held) { $1 }; fetch(o.missing, &held, apart) } }
}
