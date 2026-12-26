import Foundation
import CoreGraphics

/// View > Mask outlines: "masks in your file are outlined in green". https://help.figma.com/hc/en-us/articles/360040450253
/// The lines lie over everything in view and are only on the screen, never in what is exported.
extension Painter {
  /// The outline of a mask on the page, and the frames that cut it off.
  struct MaskRim { let path: CGPath, within: [CGPath] }
  /// Keeps the outline of a mask for later. "If all layers being masked are hidden or have zero percent opacity, then the object's mask outlines won't appear."
  func keepRim(_ k: Node, over l: ArraySlice<Node>) {
    guard job.stop == nil, job.weaving.isEmpty, !lifted.contains(k.serial) else { return }
    guard l.prefix(while: { !($0.p.mask == true && $0.p.visible != false) }).contains(where: { $0.p.visible != false && ($0.p.opacity ?? 1) > 0 }) else { return }
    var t = CGAffineTransform.identity, around: [CGPath] = []
    for n in job.trail { t = (n.p.transform ?? .identity).concatenating(t); if n.clips, n.p.type != "CANVAS", let s = shape(n)?.copy(using: &t) { around.append(s) } }
    t = (k.p.transform ?? .identity).concatenating(t); guard let s = whole(k)?.copy(using: &t) else { return }
    let b = s.boundingBoxOfPath; rims.append(MaskRim(path: s, within: around.filter { var r = CGRect.zero; return !($0.isRect(&r) && r.insetBy(dx: 0.01, dy: 0.01).contains(b)) }))
  }
  /// Draws the kept outlines on a picture of `region`, `width` pixels wide.
  func ink(_ c: CGContext, _ region: CGRect, _ scale: CGFloat, _ width: CGFloat) {
    guard !rims.isEmpty else { return }; c.saveGState(); defer { c.restoreGState() }
    c.translateBy(x: 0, y: CGFloat(c.height)); c.scaleBy(x: scale, y: -scale); c.translateBy(x: -region.minX, y: -region.minY)
    c.setBlendMode(.normal); c.setAlpha(1); c.setLineWidth(width / scale); c.setStrokeColor(color([0.08, 0.68, 0.36, 1]))
    for r in rims { c.saveGState(); for w in r.within { c.addPath(w); c.clip() }; c.addPath(r.path); c.strokePath(); c.restoreGState() }
  }
}
extension Node {
  /// The mask that decides what shows of this layer.
  var masker: Node? { guard p.mask != true, let q = parent, let i = q.children.firstIndex(where: { $0 === self }) else { return nil }; return q.children[..<i].last { $0.p.mask == true && $0.p.visible != false } }
}
