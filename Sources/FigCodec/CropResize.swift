import Foundation
import CoreGraphics

extension Scene {
  /// The pictures of a layer that can stay where they are while the layer gets another size. A tiled one starts at the corner anyway, and one whose size isn't known can't be placed.
  func stills(_ n: Node) -> [(list: PaintList, at: Int, size: CGSize)] {
    guard n.p.type != "TEXT", !n.isGroup else { return [] }
    return [PaintList.fills, .strokes].flatMap { list -> [(list: PaintList, at: Int, size: CGSize)] in let l = (list == .fills ? n.p.fills : n.p.strokes) ?? []
      return l.indices.compactMap { i in l[i].type == 5 && l[i].visible && l[i].scaleMode != 3 ? pictureSize(n, list, i).map { (list, i, $0) } : nil } } }
  /// Whether resizing with ⌘ crops the picture of this layer. Around other layers it means that those stay.
  public func canCrop(_ n: Node) -> Bool { !n.hasChildren && (n.p.size ?? .zero).width > 0 && (n.p.size ?? .zero).height > 0 && !stills(n).isEmpty }

  /// Gives a layer another box, measured on the page, while its picture stays where it is on the page, at its size: the layer becomes a window on it.
  public func resizeCropping(_ n: Node, to q: CGRect) throws -> Step {
    let f = n.pageFrame, was = n.p.size ?? .zero, t = n.toPage; guard canCrop(n) else { throw Refusal(message: "This layer has no picture to crop") }
    // Straight layers become the box as it is. Around a turned one the box says how much, and its corner how far.
    if Self.straight(t) { return try reframe(n, to: q.applying(t.inverted())) }
    let d = CGPoint(x: q.minX - f.minX, y: q.minY - f.minY), i = t.inverted(), o = CGPoint(x: t.tx + d.x, y: t.ty + d.y).applying(i)
    return try reframe(n, to: CGRect(x: o.x, y: o.y, width: was.width * (f.width > 0 ? q.width / f.width : 1), height: was.height * (f.height > 0 ? q.height / f.height : 1))) }
  /// The same for the layer's own box as it stands, turned or mirrored, in its own lengths.
  public func resizeCropping(_ n: Node, own r: CGRect) throws -> Step { guard canCrop(n) else { throw Refusal(message: "This layer has no picture to crop") }; return try reframe(n, to: r) }
}
