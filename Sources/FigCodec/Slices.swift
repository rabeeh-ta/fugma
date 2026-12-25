import Foundation
import CoreGraphics

/// A slice is a region to export. It has nothing to see itself: the canvas shows a dashed line where it is, a file shows what lies inside it.
/// https://help.figma.com/hc/en-us/articles/360040028114
extension Node { public var isSlice: Bool { p.type == "SLICE" } }

extension Painter {
  /// The dashed line on the canvas, one point wide at every zoom and inside the edge, so it is never cut off by what is redrawn.
  func slice(_ n: Node, _ c: CGContext) {
    guard job.slices, let z = n.p.size else { return }
    c.saveGState(); defer { c.restoreGState() }; c.concatenate(n.p.transform ?? .identity)
    let m = c.ctm, px = sqrt(abs(m.a * m.d - m.b * m.c)); guard px > 0, max(z.width, z.height) * px >= 2 else { return }
    let g = (job.ground?.components ?? [1, 1, 1]).prefix(3).map(Double.init), dark = g.count == 3 && Contrast.light(g) < 0.3
    c.setStrokeColor(dark ? color([0.86, 0.88, 0.87, 0.75]) : color([0.13, 0.16, 0.15, 0.6])); c.setLineWidth(1 / px); c.setLineDash(phase: 0, lengths: [4 / px, 3 / px]); c.stroke(CGRect(origin: .zero, size: z).insetBy(dx: min(0.5 / px, z.width / 2), dy: min(0.5 / px, z.height / 2))) }

  /// What a file made from this layer draws. For a slice that is the frame or group it is in; with the layers that overlap, or when it lies on the page or in a section, everything there.
  func subject(_ n: Node, _ s: ExportSpec) -> Node {
    guard n.isSlice, let u = n.parent else { return n }; if s.alone, !["CANVAS", "SECTION"].contains(u.p.type ?? "") { return u }
    var top = u; while let k = top.parent { top = k }; return top }
}

extension Scene {
  /// A new slice. In auto layout it takes no place of its own, so it never moves the design.
  public func createSlice(in parent: Node, frame f: CGRect) throws -> Node {
    let n = try create("SLICE", name: numbered("Slice", near: parent), in: parent, frame: f); if parent.arranges { try edit(n, .flow(.absolute(true))); try edit(n, .move(f.origin)) }; return n }
}
