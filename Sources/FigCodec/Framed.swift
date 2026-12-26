import CoreGraphics

/// Where a layer stands in the frame, the section or on the page around it. A group and a combined shape don't count: they are only the box around their layers.
/// That is what the panel shows as X, Y and rotation. "Just like in the properties panel, it is not relative to its direct parent if the parent is a group or a boolean operation":
/// https://developers.figma.com/docs/plugins/api/properties/nodes-relativetransform/
extension Node {
  /// From the group or combined shape around this layer to the frame around that.
  private var bundled: CGAffineTransform { var t = CGAffineTransform.identity, n = parent; while let k = n, k.isBundle { t = t.concatenating(k.p.transform ?? .identity); n = k.parent }; return t }
  public var framed: CGAffineTransform { (p.transform ?? .identity).concatenating(bundled) }
  /// The same place, as it is written on the layer.
  public func written(_ t: CGAffineTransform) -> CGAffineTransform { let b = bundled; return abs(b.a * b.d - b.b * b.c) > 1e-9 && !b.isIdentity ? t.concatenating(b.inverted()) : t }
}
