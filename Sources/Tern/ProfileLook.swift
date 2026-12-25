import AppKit
import FigCodec

/// Colors of a design as they look on the screen. All through the app a color of a design is an `NSColor` that carries its numbers as if they were sRGB.
/// Only what paints one asks what they mean in the file it belongs to.
extension Desk {
  /// Of the file in the window a view stands in, also in one that hangs on that window.
  static func profile(of v: NSView?) -> ColorProfile {
    var w = v?.window; while let x = w { if let e = editors.first(where: { $0.window === x }) { return e.profile }; w = x.parent }; return profile }
  /// Of the file in front, where colors are typed.
  static var profile: ColorProfile { front?.profile ?? .srgb }
}

extension NSColor {
  /// How it looks where something is being painted.
  var seen: NSColor { seen(in: Desk.profile(of: NSView.focusView)) }
  func seen(in p: ColorProfile) -> NSColor { guard p == .p3 else { return self }; let q = parts; return NSColor(displayP3Red: q[0], green: q[1], blue: q[2], alpha: q[3]) }
  /// A color of the screen in the numbers of a design.
  func numbers(in p: ColorProfile) -> NSColor? {
    guard let c = usingColorSpace(p == .p3 ? .displayP3 : .sRGB) else { return nil }; func held(_ v: CGFloat) -> CGFloat { min(max(v, 0), 1) }
    return NSColor(srgbRed: held(c.redComponent), green: held(c.greenComponent), blue: held(c.blueComponent), alpha: c.alphaComponent) }
}

extension Editor {
  /// Looks what the numbers of the file mean now: after a change, after undo, and when files without a profile follow another setting. When it is something else, everything with a color is painted again.
  func lookAtProfile(after s: Step? = nil) {
    guard let g = engine else { return }; let p = g.sync { g.scene.profile }; guard p != profile else { return }; profile = p; repaintColors()
    // Numbers that changed as well reach the layers a moment later. The page is drawn anew when those in view have them, so it doesn't look wrong in between.
    if s?.wide == true, canvas.page != nil { redraws = true } else { canvas.invalidate([.infinite]) } }
  /// The layers in view are up to date.
  func redrawIfNeeded() { if redraws { redraws = false; canvas.invalidate([.infinite]) } }
  func repaintColors() {
    func go(_ v: NSView) { v.needsDisplay = true; v.subviews.forEach(go) }; var l: [NSWindow] = [window]; while let w = l.popLast() { if let v = w.contentView { go(v) }; l += w.childWindows ?? [] } }
}
