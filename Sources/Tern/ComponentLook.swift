import AppKit
import FigCodec

/// Main components, sets of variants, copies and everything in them have one colour of their own, on the canvas and in the layer list.
extension Editor {
  static func isComponent(_ n: Node, _ g: Engine?) -> Bool {
    if n.insideInstance || n.p.type == "SYMBOL" || n.p.type == "INSTANCE" { return true }
    if n.p.type == "FRAME", n.ready?.first?.p.type == "SYMBOL", g?.scene.isVariantSet(n) == true { return true }
    var k = n.parent, d = 0; while let q = k, d < 100 { if q.p.type == "SYMBOL" { return true }; k = q.parent; d += 1 }; return false }
}
extension Canvas {
  /// The colour of outlines and the size below them. With other layers among the selected ones it is the usual one.
  func marking(_ l: [Node], dark: Bool) -> NSColor {
    !l.isEmpty && l.prefix(200).allSatisfy { Editor.isComponent($0, engine) } ? dark ? UI.c(166, 142, 250) : UI.c(112, 74, 206) : dark ? UI.c(44, 164, 130) : Look.mark }
}
