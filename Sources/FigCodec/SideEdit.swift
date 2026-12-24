import Foundation
import CoreGraphics

/// Borders with their own thickness per side.
extension Node {
  /// Top, right, bottom and left.
  public var borders: [CGFloat] {
    let w = p.strokeWeight ?? 1; guard p.sided == true, let s = p.sides, s.count == 4 else { return [w, w, w, w] }; return s.map { $0.isNaN ? 0 : $0 } }
  /// A box with straight sides, so each can have a border of its own.
  public var hasSides: Bool { isBox && !["ELLIPSE", "SECTION"].contains(p.type ?? "") && !isGroup }
}
extension Scene {
  static let sideNames = ["borderTopWeight", "borderRightWeight", "borderBottomWeight", "borderLeftWeight"]
  /// Gives sides their own thickness. All four are written, so that nothing depends on what a side was before it had its own.
  func setSides(_ n: Node, _ v: [CGFloat?]) throws {
    guard n.hasSides, v.count == 4 else { throw Refusal(message: "This layer has no separate sides") }
    let now = zip(n.borders, v).map { max($1 ?? $0, 0) }; var ch: [String: Data?] = ["borderStrokeWeightsIndependent": Data([1]), "fillGeometry": nil, "strokeGeometry": nil]
    for (k, x) in zip(Self.sideNames, now) { ch[k] = .some(encoded(x)) }
    try put(n, ch); n.p.sided = true; n.p.sides = now; n.p.fillGeo = nil; n.p.strokeGeo = nil }
}
