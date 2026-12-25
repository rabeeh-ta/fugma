import Foundation
import CoreGraphics

/// A picture in its layer while it is being cropped. Everything is in the layer's own lengths as they were when this was read, so a turned or mirrored layer needs nothing special.
public struct Crop: Equatable, Sendable {
  /// What shows of the picture: the layer itself.
  public var box: CGRect
  /// Where the whole picture lies: from its own square, 0 to 1, to the layer.
  public var place: CGAffineTransform
  /// The picture in its own dots.
  public let size: CGSize
  public init(box: CGRect, place: CGAffineTransform, size: CGSize) { self.box = box; self.place = place; self.size = size }

  /// The corners of the whole picture, going around from its own top left.
  public var corners: [CGPoint] { Self.square.map { $0.applying(place) } }
  static let square = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)]
  /// The box around the whole picture.
  public var bounds: CGRect { CGRect(x: 0, y: 0, width: 1, height: 1).applying(place) }
  /// The picture stands along the sides of the layer, perhaps turned by quarters.
  public var isStraight: Bool { let m = max(abs(place.a), abs(place.b), abs(place.c), abs(place.d)) * 1e-5; return abs(place.b) < m && abs(place.c) < m || abs(place.a) < m && abs(place.d) < m }
  public var middle: CGPoint { CGPoint(x: 0.5, y: 0.5).applying(place) }
  private func about(_ c: CGPoint, _ t: CGAffineTransform) -> CGAffineTransform { CGAffineTransform(translationX: -c.x, y: -c.y).concatenating(t).concatenating(CGAffineTransform(translationX: c.x, y: c.y)) }

  // MARK: The box

  /// The box after one of its eight handles went to a point: `grip` from 0,0 at the top left to 1,1. The picture stays. A corner keeps the shape of the box unless `free`;
  /// `both` moves the opposite side as well. Within `reach` a side comes to rest on the picture's own side. `whole` makes the sides whole lengths.
  public func boxed(_ grip: CGPoint, to p: CGPoint, free: Bool = false, both: Bool = false, reach: CGFloat = 0, whole: Bool = false) -> Crop {
    let b = bounds, corner = grip.x != 0.5 && grip.y != 0.5, least: CGFloat = 1; var out = self
    /// How long a side becomes when its end goes to `v`, and whether it came to rest on the picture.
    func long(_ g: CGFloat, _ v: CGFloat, _ lo: CGFloat, _ hi: CGFloat, _ low: CGFloat, _ high: CGFloat) -> (CGFloat, Bool) {
      guard g != 0.5 else { return (hi - lo, false) }; let edge = g == 0 ? low : high, rest = isStraight && abs(v - edge) <= reach, q = rest ? edge : v
      let l = g == 0 ? hi - q : q - lo; return (max(both ? l * 2 - (hi - lo) : l, least), rest) }
    var (w, stopX) = long(grip.x, p.x, box.minX, box.maxX, b.minX, b.maxX), (h, stopY) = long(grip.y, p.y, box.minY, box.maxY, b.minY, b.maxY)
    if corner, !free, box.width > 0, box.height > 0 {
      // The side that came to rest decides, or else the one that is larger for its shape, so the box reaches the pointer.
      let kx = w / box.width, ky = h / box.height, k = max(stopX == stopY ? max(kx, ky) : stopX ? kx : ky, least / min(box.width, box.height)); if k != kx { stopX = false }; if k != ky { stopY = false }; w = box.width * k; h = box.height * k }
    // A side at rest on the picture goes to the whole length before it: past it there would be a thin empty line.
    // About the middle it grows by as much on both sides, so each of them stays on a whole length.
    func even(_ v: CGFloat, _ was: CGFloat, _ stop: Bool) -> CGFloat { let q = both ? (v - was) / 2 : v, r = stop ? (q + 0.001).rounded(.down) : q.rounded(); return max(both ? was + r * 2 : r, least) }
    if whole { if grip.x != 0.5 { w = even(w, box.width, stopX) }; if grip.y != 0.5 { h = even(h, box.height, stopY) } }
    func start(_ g: CGFloat, _ lo: CGFloat, _ hi: CGFloat, _ l: CGFloat) -> CGFloat { g == 0.5 ? lo : both ? (lo + hi - l) / 2 : g == 0 ? hi - l : lo }
    out.box = CGRect(x: start(grip.x, box.minX, box.maxX, w), y: start(grip.y, box.minY, box.maxY, h), width: w, height: h); return out }

  /// The box in another shape, about its own middle. Its longer side stays as long as it is; a box inside the picture stays inside it.
  public func shaped(_ ratio: CGFloat, whole: Bool = false) -> Crop {
    guard ratio > 0, box.width > 0, box.height > 0 else { return self }; let l = max(box.width, box.height), b = bounds, inside = isStraight && b.insetBy(dx: -0.01, dy: -0.01).contains(box); var w = ratio >= 1 ? l : l * ratio, h = ratio >= 1 ? l / ratio : l
    if inside { let k = min(1, b.width / w, b.height / h); w *= k; h *= k }; if whole { w = max(w.rounded(), 1); h = max(h.rounded(), 1) }
    var x = box.midX - w / 2, y = box.midY - h / 2; if inside { x = max(min(x, b.maxX - w), b.minX); y = max(min(y, b.maxY - h), b.minY) }; if whole { x = x.rounded(); y = y.rounded() }
    var out = self; out.box = CGRect(x: x, y: y, width: w, height: h); return out }
  /// The box around the whole picture, so that nothing is cropped any more.
  public var fitted: Crop { fitted(whole: false) }
  /// `whole` makes its sides whole lengths, inside the picture.
  public func fitted(whole: Bool) -> Crop {
    var b = bounds; if whole { let i = isStraight, x = i ? (b.minX - 0.001).rounded(.up) : b.minX.rounded(.down), y = i ? (b.minY - 0.001).rounded(.up) : b.minY.rounded(.down); b = CGRect(x: x, y: y, width: max((i ? (b.maxX + 0.001).rounded(.down) : b.maxX.rounded(.up)) - x, 1), height: max((i ? (b.maxY + 0.001).rounded(.down) : b.maxY.rounded(.up)) - y, 1)) }
    var out = self; out.box = b; return out }

  // MARK: The picture

  /// The picture moved. Within `reach` it comes to rest with a side or its middle on that of the box. `straight` keeps to one direction.
  public func moved(by d: CGPoint, straight: Bool = false, reach: CGFloat = 0) -> Crop {
    var v = d; if straight { if abs(v.x) >= abs(v.y) { v.y = 0 } else { v.x = 0 } }; let b = bounds.offsetBy(dx: v.x, dy: v.y)
    func rest(_ l: [(CGFloat, CGFloat)]) -> CGFloat { l.map { $0.1 - $0.0 }.filter { abs($0) <= reach }.min { abs($0) < abs($1) } ?? 0 }
    if reach > 0, isStraight { if !(straight && v.x == 0) { v.x += rest([(b.minX, box.minX), (b.maxX, box.maxX), (b.midX, box.midX)]) }; if !(straight && v.y == 0) { v.y += rest([(b.minY, box.minY), (b.maxY, box.maxY), (b.midY, box.midY)]) } }
    var out = self; out.place = place.concatenating(CGAffineTransform(translationX: v.x, y: v.y)); return out }
  /// The picture made larger or smaller by its side or corner `grip`, in the picture's own directions. It keeps its shape unless `free`; `both` moves the opposite side as well.
  public func resized(_ grip: CGPoint, to p: CGPoint, free: Bool = false, both: Bool = false) -> Crop {
    guard abs(place.a * place.d - place.b * place.c) > 1e-12 else { return self }; let u = p.applying(place.inverted()), o = CGPoint(x: both || grip.x == 0.5 ? 0.5 : 1 - grip.x, y: both || grip.y == 0.5 ? 0.5 : 1 - grip.y)
    var kx = grip.x == 0.5 ? 1 : (u.x - o.x) / (grip.x - o.x), ky = grip.y == 0.5 ? 1 : (u.y - o.y) / (grip.y - o.y)
    if !free { if grip.x == 0.5 { kx = ky } else if grip.y == 0.5 { ky = kx } else {
      // Along the line from the point that stays to this corner.
      let a = grip.applying(place), c = o.applying(place), v = CGPoint(x: a.x - c.x, y: a.y - c.y), l = v.x * v.x + v.y * v.y; kx = l > 0 ? ((p.x - c.x) * v.x + (p.y - c.y) * v.y) / l : 1; ky = kx } }
    let w = hypot(place.a, place.b), h = hypot(place.c, place.d), least = 1 / max(min(w, h), 1e-6); kx = max(kx, free ? 1 / max(w, 1e-6) : least); ky = max(ky, free ? 1 / max(h, 1e-6) : least)
    var out = self; out.place = about(o, CGAffineTransform(scaleX: kx, y: ky)).concatenating(place); return out }
  /// The picture turned about its own middle, clockwise where the layer isn't mirrored.
  public func turned(by a: CGFloat) -> Crop { var out = self; out.place = place.concatenating(about(middle, CGAffineTransform(rotationAngle: a))); return out }

  /// How much larger the picture is than it has to be to fill the box, seen from its middle: 1 fills it just so, less leaves some of it empty.
  public var zoom: CGFloat {
    guard abs(place.a * place.d - place.b * place.c) > 1e-12, box.width > 0, box.height > 0 else { return 1 }; var t = place; t.tx = 0; t.ty = 0; let i = t.inverted()
    let m = [CGPoint(x: box.width / 2, y: box.height / 2), CGPoint(x: box.width / 2, y: -box.height / 2)].map { $0.applying(i) }.map { max(abs($0.x), abs($0.y)) }.max() ?? 0; return m > 0 ? 0.5 / m : 1 }
  /// The picture at another zoom, about the middle of the box. From 1 on it fills the box, moved as little as that takes.
  public func zoomed(to z: CGFloat) -> Crop {
    let now = zoom; guard now > 0, z > 0 else { return self }; let k = z / now; var out = self; out.place = place.concatenating(about(CGPoint(x: box.midX, y: box.midY), CGAffineTransform(scaleX: k, y: k))); return z >= 1 ? out.filling : out }
  /// Moved so that the picture lies under the whole box, as far as it is large enough.
  var filling: Crop {
    guard abs(place.a * place.d - place.b * place.c) > 1e-12 else { return self }; let i = place.inverted(), u = [CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY), CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.minX, y: box.maxY)].map { $0.applying(i) }
    func off(_ v: [CGFloat]) -> CGFloat { let lo = v.min()!, hi = v.max()!; return hi - lo > 1 ? (lo + hi) / 2 - 0.5 : lo < 0 ? lo : hi > 1 ? hi - 1 : 0 }
    var out = self; out.place = CGAffineTransform(translationX: off(u.map(\.x)), y: off(u.map(\.y))).concatenating(place); return out }
}

extension Scene {
  /// How the picture of a paint lies in its layer now, whichever way it fills it. Refuses what has no picture, or one whose size isn't known.
  public func crop(_ n: Node, _ list: PaintList, _ i: Int) throws -> Crop {
    let l = (list == .fills ? n.p.fills : n.p.strokes) ?? []; guard l.indices.contains(i), l[i].type == 5 else { throw Refusal(message: "This layer has no picture to crop") }
    guard let z = pictureSize(n, list, i) else { throw Refusal(message: "This picture's own size isn't known, so it can't be cropped") }
    let b = n.p.size ?? .zero; guard b.width > 0, b.height > 0 else { throw Refusal(message: "This layer has no picture to crop") }; let t = l[i].placed(z, in: b); guard abs(t.a * t.d - t.b * t.c) > 1e-9 else { throw Refusal(message: "This picture can't be cropped") }
    return Crop(box: CGRect(origin: .zero, size: b), place: t.inverted().concatenating(CGAffineTransform(scaleX: b.width, y: b.height)), size: z) }
  /// The topmost picture in the fill that can be seen, or else in the stroke.
  public func cropped(_ n: Node) -> (list: PaintList, at: Int)? {
    for l in [PaintList.fills, .strokes] { if let i = ((l == .fills ? n.p.fills : n.p.strokes) ?? []).lastIndex(where: { $0.type == 5 && $0.visible && $0.still != nil }) { return (l, i) } }; return nil }
  /// Whether the layer can take the size of the box. Words and layers of a copy keep theirs; their picture still moves.
  public func canBox(_ n: Node) -> Bool { n.isLoose && n.p.type != "TEXT" && !n.isGroup && obstacle(n) == nil }

  /// Gives a layer the box and the place of its picture that were made from `crop(_:_:_:)`. Other pictures in it stay where they are on the page, and so does what lies in a frame.
  public func recrop(_ n: Node, _ list: PaintList, _ i: Int, to c: Crop) throws -> Step {
    guard abs(c.place.a * c.place.d - c.place.b * c.place.c) > 1e-12 else { throw Refusal(message: "This picture can't be cropped") }
    let was = n.p.size ?? .zero, r = c.box, same = abs(r.minX) + abs(r.minY) + abs(r.width - was.width) + abs(r.height - was.height) < 1e-4
    if same { return try change([(n, [.look(.picture(list, i, .crop(CGAffineTransform(scaleX: was.width, y: was.height).concatenating(c.place.inverted()))))])]) }
    guard canBox(n) else { throw obstacle(n) ?? Refusal(message: "This layer keeps its size") }; return try reframe(n, to: r, (list, i, c.place)) }

  /// Gives a layer another box, in its own lengths, while its pictures stay where they are on the page. `moved` is one that goes to a place of its own.
  func reframe(_ n: Node, to r: CGRect, _ moved: (list: PaintList, at: Int, place: CGAffineTransform)? = nil) throws -> Step {
    let was = n.p.size ?? .zero; var seen: [(PaintList, Int, CGAffineTransform)] = stills(n).filter { s in moved.map { $0.list != s.list || $0.at != s.at } ?? true }.map { s in
      let l = (s.list == .fills ? n.p.fills : n.p.strokes)!; return (s.list, s.at, l[s.at].placed(s.size, in: was).inverted().concatenating(CGAffineTransform(scaleX: was.width, y: was.height))) }
    if let moved { seen.append((moved.list, moved.at, moved.place)) }
    return try recorded {
      let own = CGSize(width: max(r.width, 0.01), height: max(r.height, 0.01)), free = !seated(n), t = n.p.transform ?? .identity
      /// The place of the new corner once the layer has its size, which may be another one than was asked for.
      func corner(_ z: CGSize) -> CGPoint { CGPoint(x: abs(r.minX) > 1e-4 ? r.minX + (own.width - z.width) : 0, y: abs(r.minY) > 1e-4 ? r.minY + (own.height - z.height) : 0) }
      var o = CGPoint(x: r.minX, y: r.minY)
      if canStay(n) { _ = try resizeAlone(n, own: CGRect(origin: o, size: own)) }
      else { _ = try change([(n, [.resize(own)])]); o = corner(n.p.size ?? own); if free, o != .zero { let q = o.applying(t); _ = try change([(n, [.move(q)])]) } }
      let now = n.p.size ?? own, to = CGAffineTransform(scaleX: now.width, y: now.height).concatenating(CGAffineTransform(translationX: o.x, y: o.y))
      _ = try change([(n, seen.map { .look(.picture($0.0, $0.1, .crop(to.concatenating($0.2.inverted())))) })]) } }
  /// The same for a frame, in its own lengths: what is in it keeps its size and its place on the page.
  func resizeAlone(_ n: Node, own r: CGRect) throws -> Step {
    if let o = obstacle(n) { throw o }; let up = [n.parent].compactMap { $0 }, free = !seated(n), t = n.p.transform ?? .identity
    return try step { s in
      watch(up + [n], s); note(n, s); try pin(n, r.size, s); try setSize(n, r.size, s)
      if free, abs(r.minX) > 0.001 || abs(r.minY) > 0.001 { try setTransform(n, CGAffineTransform(translationX: r.minX, y: r.minY).concatenating(t), s) }
      if abs(r.minX) > 0.001 || abs(r.minY) > 0.001 { for k in n.children { try setTransform(k, (k.p.transform ?? .identity).concatenating(CGAffineTransform(translationX: -r.minX, y: -r.minY)), s) } }
      try refit(up, s) } }
}

extension Painter {
  /// A whole picture as it looks in a design, with what is adjusted in it, to show it beside the drawing. It is read and unpacked here, so this is called beside the main thread.
  public func picture(_ hash: String, adjust: [Float]?) -> CGImage? { decoded(ImageRequest(name: hash, side: 2048, adjust: adjust, profile: profile)) }
}
