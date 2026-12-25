import Foundation
import CoreGraphics

/// What a layer lines up with in itself while its sides are dragged: the shape of its picture, the height of its words, or the middle around what is in it.
/// Release notes of March 28, 2023, and November 16, 2023, on help.figma.com.
public struct OwnSnaps: Equatable {
  /// Width divided by height of the picture in it.
  public var ratio: CGFloat?
  /// The height at which the space above and below the words is the same.
  public var words: CGFloat?
  /// The box around the layers inside, in the frame's own coordinates, and from which side they are counted: the near side, the far side, or neither, as their constraints say.
  public var inside: CGRect?, fromLeft: Bool?, fromTop: Bool?
  public init() {}
  public var isEmpty: Bool { ratio == nil && words == nil && inside == nil }

  /// `size` is that of the frame before. With `still`, the layers inside stay where they are on the page, whatever their constraints say.
  func width(_ size: CGSize, still: Bool, left: Bool) -> CGFloat? {
    guard let k = inside, let near = still ? !left : fromLeft else { return nil }
    let edge: CGFloat = near ? k.minX : size.width - k.maxX, w = edge * 2 + k.width; return w >= 1 ? w : nil }
  func height(_ size: CGSize, still: Bool, top: Bool) -> CGFloat? {
    guard let k = inside, let near = still ? !top : fromTop else { return nil }
    let edge: CGFloat = near ? k.minY : size.height - k.maxY, h = edge * 2 + k.height; return h >= 1 ? h : nil }
}

extension Scene {
  /// nil for a layer that has nothing of its own to line up with, or doesn't stand straight.
  public func ownSnaps(_ n: Node) -> OwnSnaps? {
    let t = n.toPage; guard abs(t.b) < 1e-6, abs(t.c) < 1e-6, abs(t.a - 1) < 1e-6, abs(t.d - 1) < 1e-6, let z = n.p.size else { return nil }; var o = OwnSnaps()
    if n.p.type == "TEXT" { if n.p.words != nil || n.p.text != nil, var m = try? textModel(n), m.missingFonts.isEmpty { m.autoSize = 2; m.box = z; if let l = TextLayout(m) { o.words = l.size.height } } }
    else if n.p.type == "SECTION" || ["FRAME", "SYMBOL"].contains(n.p.type ?? ""), !n.isGroup, !n.arranges, n.children.count <= 500 {
      let l = n.children.filter { $0.p.visible != false && $0.p.size != nil }
      if !l.isEmpty { o.inside = l.map { CGRect(origin: .zero, size: $0.p.size!).applying($0.p.transform ?? .identity) }.reduce(CGRect.null) { $0.union($1) }
        // Only when all of them are held at the same side. Centered ones and those that stretch keep their place by themselves.
        func side(_ v: (Node) -> Int) -> Bool? { let s = Set(l.map(v)); return s == [0] ? true : s == [2] ? false : nil }
        if n.p.type == "SECTION" { o.fromLeft = true; o.fromTop = true } else { o.fromLeft = side { $0.p.flow?.across ?? 0 }; o.fromTop = side { $0.p.flow?.down ?? 0 } } } }
    if let i = n.p.fills?.lastIndex(where: { $0.type == 5 && $0.visible }), let q = pictureSize(n, .fills, i), q.width > 0, q.height > 0 { o.ratio = q.width / q.height }
    return o.isEmpty ? nil : o }
}

extension Snapper {
  /// Nothing around to line up with.
  public init() { self.init([], inside: nil) }
  /// Lines up the sides being dragged, with what is around and with what the layer holds.
  public func resize(_ r: CGRect, from: CGRect, _ grip: CGPoint, reach: CGFloat, whole: Bool = false, own: OwnSnaps?, still: Bool = false) -> (CGRect, [Guide]) {
    let (q, g) = resize(r, from: from, grip, reach: reach, whole: whole); guard let own else { return (q, g) }
    /// How far the pointer is from a size, or nil when it is too far. A line nearby that is closer wins.
    func near(_ want: CGFloat?, _ now: CGFloat, _ got: CGFloat) -> CGFloat? { guard let want else { return nil }; let d = abs(want - now), taken = abs(got - (whole ? now.rounded() : now)) > 0.01 ? abs(got - now) : .infinity; return d <= reach && d < taken ? want : nil }
    var o = q, lines = g; func wide(_ w: CGFloat) { if grip.x == 0 { o.origin.x = q.maxX - w }; o.size.width = w }; func tall(_ h: CGFloat) { if grip.y == 0 { o.origin.y = q.maxY - h }; o.size.height = h }
    if grip.x != 0.5, let w = near(own.width(from.size, still: still, left: grip.x == 0), r.width, q.width) { wide(w); lines.append(.line(CGPoint(x: o.midX, y: o.minY), CGPoint(x: o.midX, y: o.maxY))) }
    if grip.y != 0.5 {
      if let h = near(own.words, r.height, q.height), grip.x == 0.5 { tall(h) }
      else if let h = near(own.height(from.size, still: still, top: grip.y == 0), r.height, q.height) { tall(h); lines.append(.line(CGPoint(x: o.minX, y: o.midY), CGPoint(x: o.maxX, y: o.midY))) } }
    if let k = own.ratio, o == q {
      if grip.y == 0.5 { if let w = near(r.height * k, r.width, q.width) { wide(w); lines = [] } }
      else if grip.x == 0.5 { if let h = near(r.width / k, r.height, q.height) { tall(h); lines = [] } }
      else if let w = near(o.height * k, r.width, q.width) { wide(w) } }
    return (o, lines) }
}
