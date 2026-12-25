import Foundation
import CoreGraphics

/// A blend mode for one effect: shadows and noise can have one, blurs, texture and glass can't.
extension EffectChange {
  public static func canBlend(_ type: Int) -> Bool { type == 0 || type == 1 || type == 7 }
}
extension Effect {
  /// Whether it is painted in another way than Normal.
  var mixes: Bool { EffectChange.canBlend(type) && Painter.blends[blend] != nil }
  /// The same effect painted as Normal.
  var unmixed: Effect { var e = self; e.blend = 1; return e }
}
extension Painter {
  /// Paints an effect whole and then lays it over what is there with its blend mode, so it mixes with what is behind it and never with itself.
  func blending<T>(_ e: Effect, _ n: Node, _ c: CGContext, _ paint: (CGContext) -> T) -> T {
    guard e.mixes, let m = Self.blends[e.blend] else { return paint(c) }
    let open = plain; plain = nil; c.saveGState(); c.setBlendMode(m); c.beginTransparencyLayer(in: n.extent.insetBy(dx: -2, dy: -2), auxiliaryInfo: nil); c.setBlendMode(.normal)
    defer { c.endTransparencyLayer(); c.restoreGState(); plain = open }; return paint(c)
  }
  /// Shadows of one kind of which some blend: each is painted by itself, in the same order. False when none does.
  func apart(_ n: Node, _ c: CGContext, _ fx: [Effect], _ type: Int, _ paint: (CGContext, [Effect]) -> Void) -> Bool {
    guard fx.contains(where: { $0.type == type && $0.mixes }) else { return false }
    for e in fx where e.type == type { blending(e, n, c) { paint($0, [e.unmixed]) } }; return true }
}
