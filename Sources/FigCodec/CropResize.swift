import Foundation
import CoreGraphics

extension Scene {
  /// The pictures in the fill of a layer that can stay where they are while the layer gets another size. A tiled one starts at the corner anyway, and one whose size isn't known can't be placed.
  private func stills(_ n: Node) -> [(at: Int, size: CGSize)] {
    guard n.p.type != "TEXT", !n.isGroup, let l = n.p.fills else { return [] }
    return l.indices.compactMap { i in l[i].type == 5 && l[i].visible && l[i].scaleMode != 3 ? pictureSize(n, .fills, i).map { (i, $0) } : nil } }
  /// Whether resizing with ⌘ crops the picture of this layer. Around other layers it means that those stay.
  public func canCrop(_ n: Node) -> Bool { !n.hasChildren && (n.p.size ?? .zero).width > 0 && (n.p.size ?? .zero).height > 0 && !stills(n).isEmpty }

  /// Gives a layer another box, measured on the page, while its picture stays where it is on the page, at its size: the layer becomes a window on it.
  public func resizeCropping(_ n: Node, to q: CGRect) throws -> Step {
    let f = n.pageFrame, was = n.p.size ?? .zero, there = n.toPage, seen = stills(n), d = CGPoint(x: q.minX - f.minX, y: q.minY - f.minY); guard canCrop(n) else { throw Refusal(message: "This layer has no picture to crop") }
    // The place on the page as it was dragged. In auto layout the layer itself may end up elsewhere, with the same part of the picture.
    let moved = there.concatenating(CGAffineTransform(translationX: d.x, y: d.y)).concatenating(there.inverted()), before = seen.map { n.p.fills![$0.at].placed($0.size, in: was) }
    var edits: [Edit] = []
    if !seated(n), d != .zero { var up = n.parent?.toPage ?? .identity; up.tx = 0; up.ty = 0; let v = d.applying(up.inverted()), t = n.p.transform ?? .identity; edits.append(.move(CGPoint(x: t.tx + v.x, y: t.ty + v.y))) }
    edits.append(.resize(CGSize(width: was.width * (f.width > 0 ? q.width / f.width : 1), height: was.height * (f.height > 0 ? q.height / f.height : 1))))
    return try recorded {
      _ = try change([(n, edits)]); let now = n.p.size ?? was
      let to = CGAffineTransform(scaleX: now.width, y: now.height).concatenating(moved).concatenating(CGAffineTransform(scaleX: 1 / was.width, y: 1 / was.height))
      _ = try change([(n, zip(seen, before).map { .look(.picture(.fills, $0.at, .crop(to.concatenating($1)))) })]) } }
}
