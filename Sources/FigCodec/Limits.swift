import CoreGraphics

extension Node {
  /// The smallest and largest size a layer may take, across (0) or down (1). nil where there is no limit.
  public func limits(_ d: Int) -> (least: CGFloat?, most: CGFloat?) {
    func one(_ z: CGSize?) -> CGFloat? { z.map { d == 0 ? $0.width : $0.height }.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } }
    return (one(p.flow?.least), one(p.flow?.most)) }
  /// Whether the limits count at all: only in a frame that lines up its layers, or for such a frame.
  public var takesLimits: Bool { arranges || parent?.arranges == true && p.absolute != true }
  /// A side that follows the contents and can't go on, because it is as small or as large as it may be.
  public func stopped(_ d: Int) -> Bool {
    guard takesLimits, sizing(d) == .hug, let z = p.size else { return false }; let v = d == 0 ? z.width : z.height, l = limits(d)
    return [l.least, l.most].contains { $0.map { abs($0 - v) < 0.01 } ?? false } }
  /// The outermost layer that can look different when this one changes its size. nil when nothing around it takes notice.
  public var stirs: Node? {
    var q = self, out: Node?
    while let u = q.parent, u.p.type != "CANVAS" {
      if u.isGroup || u.isCombined { out = u } else if u.arranges, q.p.absolute != true { out = u; if u.sizing(0) != .hug, u.sizing(1) != .hug { break } } else { break }
      q = u }
    return out }
}
