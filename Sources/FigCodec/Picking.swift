import Foundation
import CoreGraphics

/// Which layer a press means, and what lies under a point.
extension Node {
  /// From the layer directly on the page down to this one.
  private var line: [Node] { var out: [Node] = [], n: Node? = self; while let k = n, k.p.type != "CANVAS" { out.append(k); n = k.parent }; return out.reversed() }
  /// Sections, and frames on the page or in a section, are always open: a press reaches what is in them. A group never is: the first press takes all of it.
  public var isOpen: Bool { p.type == "SECTION" || p.type == "FRAME" && !isGroup && ["CANVAS", "SECTION"].contains(parent?.p.type ?? "") }
  /// Deep enough that a press beside it means its neighbours rather than the group around them.
  public var isNested: Bool { guard let q = parent, q.p.type != "CANVAS" else { return false }; return !q.isOpen }
  /// The layer a press on `self`, the innermost one there, picks. Whatever holds a selected layer is open too. `deeper`: a second press goes one level in.
  public func reach(_ chosen: [Node], deeper: Bool = false) -> Node {
    let l = line; guard !l.isEmpty else { return self }; var i = 0
    while i < l.count - 1, l[i].isOpen || chosen.contains(where: { $0.isInside(l[i]) }) { i += 1 }
    return deeper && i < l.count - 1 && chosen.contains(where: { $0 === l[i] }) ? l[i + 1] : l[i] }
}
extension Node {
  /// It, or something around it, is locked.
  public var isLocked: Bool { var n: Node? = self; while let k = n { if k.p.pinned == true { return true }; n = k.parent }; return false }
}
extension Scene {
  /// Every visible layer under a point of the page, the one in front first. `kids` gives what is in a layer.
  public static func under(_ p: CGPoint, _ page: Node, most: Int = 40, reach: CGFloat = 2, _ kids: (Node) -> [Node]) -> [Node] {
    var out: [Node] = []
    func go(_ n: Node, _ p: CGPoint) {
      guard out.count < most, n.p.visible != false, let t = n.p.transform, abs(t.a * t.d - t.b * t.c) > 1e-9 else { return }
      let q = p.applying(t.inverted()), box = CGRect(origin: .zero, size: n.p.size ?? .zero), inside = (n.p.type == "LINE" ? box.insetBy(dx: -reach, dy: -reach) : box).contains(q); if n.clips, !inside { return }
      for k in n.stacked(kids(n)).reversed() { go(k, q) }; if inside, out.count < most { out.append(n) } }
    for k in kids(page).reversed() { go(k, p) }; return out }
  /// Turns layers together about a point of the page. Positive is clockwise on screen, in radians.
  public func turned(_ l: [Node], by a: CGFloat, about c: CGPoint) -> [(Node, [Edit])] {
    let m = CGAffineTransform(translationX: -c.x, y: -c.y).concatenating(CGAffineTransform(rotationAngle: a)).concatenating(CGAffineTransform(translationX: c.x, y: c.y))
    return tops(l).map { n in let up = n.parent?.toPage ?? .identity; return (n, [.transform((n.p.transform ?? .identity).concatenating(up).concatenating(m).concatenating(up.inverted()))]) } }
}
/// A box pulled at one side or corner, with its middle staying where it is: the other side goes as far the other way.
public func fromMiddle(_ r: CGRect, _ f: CGRect) -> CGRect {
  let w = max(1, f.width + 2 * (r.width - f.width)), h = max(min(1, f.height), f.height + 2 * (r.height - f.height)); return CGRect(x: f.midX - w / 2, y: f.midY - h / 2, width: w, height: h) }
extension Scene {
  /// A frame drawn around layers takes in those that lie wholly inside it.
  public func adopt(_ n: Node) throws {
    guard let p = n.parent, !p.arranges, let z = n.p.size, let at = n.p.transform else { return }; let f = CGRect(origin: .zero, size: z).applying(at)
    let l = p.children.filter { k in guard k !== n, k.p.visible != false, k.p.pinned != true, k.p.type != "SECTION", obstacle(k) == nil, let s = k.p.size else { return false }; return f.contains(CGRect(origin: .zero, size: s).applying(k.p.transform ?? .identity)) }
    if !l.isEmpty { _ = try move(l, into: n, at: 0) } }
}
extension PageExtras.Grid {
  /// Where its columns and rows start and end on the page. Nothing for a turned frame, or for plain squares, which are finer than a hand.
  public func edges() -> (x: [CGFloat], y: [CGFloat]) {
    guard abs(toPage.b) < 1e-6, abs(toPage.c) < 1e-6 else { return ([], []) }; var x: [CGFloat] = [], y: [CGFloat] = []
    for g in grids where g.shown && g.shape != .squares { let across = g.shape == .columns; for s in g.strips(across ? size.width : size.height).prefix(200) { if across { x += [s.at, s.at + s.size].map { $0 * toPage.a + toPage.tx } } else { y += [s.at, s.at + s.size].map { $0 * toPage.d + toPage.ty } } } }
    return (x, y) }
}
