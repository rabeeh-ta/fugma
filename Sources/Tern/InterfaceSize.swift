import AppKit
import FigCodec

/// How large everything in the app is: "Interface Scale" in Figma's desktop app.
/// https://help.figma.com/hc/en-us/articles/360049549913
extension UI {
  static let scales: [CGFloat] = [0.5, 0.67, 0.75, 0.8, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2]
  static private(set) var scale = scales.min { abs($0 - Prefs.scale) < abs($1 - Prefs.scale) } ?? 1
  static func rescale(_ k: CGFloat) { scale = k; Prefs.scale = k }
  /// How fine things on the screen are drawn that are layers of their own.
  static var sharp: CGFloat { 2 * max(scale, 1) }
}
extension Prefs {
  static var scale: CGFloat { get { let v = Share.store.double(forKey: "interfaceScale"); return v > 0 ? v : 1 } set { if newValue == 1 { Share.store.removeObject(forKey: "interfaceScale") } else { Share.store.set(Double(newValue), forKey: "interfaceScale") } } }
}
extension NSSize {
  /// This size of something in the interface, in points of the screen.
  var big: NSSize { NSSize(width: width * UI.scale, height: height * UI.scale) }
}
extension NSView {
  /// Points of the screen's own fineness in one point of the interface.
  var density: CGFloat { (window?.backingScaleFactor ?? 2) * UI.scale }
}

/// What a window shows, larger or smaller. Everything inside goes on counting as if nothing had happened.
final class Magnifier: NSView {
  let inner: NSView
  init(_ v: NSView) {
    inner = v; super.init(frame: NSRect(origin: .zero, size: v.frame.size.big)); v.translatesAutoresizingMaskIntoConstraints = true; v.autoresizingMask = []; addSubview(v); fit() }
  required init?(coder: NSCoder) { nil }
  func fit() {
    let z = NSSize(width: frame.width / UI.scale, height: frame.height / UI.scale); guard z.width > 0, z.height > 0 else { return }
    if bounds.size != z { setBoundsSize(z) }; let r = NSRect(origin: .zero, size: z); if inner.frame != r { inner.frame = r } }
  override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); fit() }
  /// The smallest of the interface is a point; a line between two of them would be blurred only where the size is not a whole number.
  override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); fit() }
}
extension NSWindow {
  /// What is in the window, in the interface's own points.
  var stage: NSView? { (contentView as? Magnifier)?.inner ?? contentView }
}

extension Editor {
  static let least = NSSize(width: 980, height: 600)
  @objc func largerInterface() { if let k = UI.scales.first(where: { $0 > UI.scale + 0.001 }), fits(k) { rescale(k) } else { NSSound.beep() } }
  @objc func smallerInterface() { if let k = UI.scales.last(where: { $0 < UI.scale - 0.001 }) { rescale(k) } else { NSSound.beep() } }
  @objc func usualInterface() { if UI.scale != 1 { rescale(1) } }
  /// Whether everything has room on this screen.
  private func fits(_ k: CGFloat) -> Bool { guard k > 1, let s = window.screen?.visibleFrame.size else { return true }; return Self.least.width * k <= s.width && Self.least.height * k <= s.height }
  /// ⌥⇧⌘ with 0, = and −. What these keys write with ⌥ differs, so the place on the keyboard counts.
  func sizeKey(_ e: NSEvent) -> Bool {
    guard e.modifierFlags.intersection([.command, .shift, .option, .control]) == [.command, .shift, .option] else { return false }
    switch e.keyCode { case 29: usualInterface(); case 24: largerInterface(); case 27: smallerInterface(); default: return false }; return true }
  /// All windows change together.
  func rescale(_ k: CGFloat) {
    guard k != UI.scale else { return }; endTrial(); Popup.closeAll(); SideWindow.current?.close(); PaintWindow.current?.close(); Playground.current?.close(); PairWindow.current?.close(); Tooltip.hide()
    let l = Desk.editors.map { ($0, $0.middle) }; UI.rescale(k); for (e, mid) in l { e.resized(around: mid) } }
  var middle: CGPoint { let c = canvas; return CGPoint(x: c.origin.x + c.bounds.width / 2 / c.zoom, y: c.origin.y + c.bounds.height / 2 / c.zoom) }
  private func resized(around mid: CGPoint) {
    // The middle of the view stays where it is.
    let c = canvas; smallest(); (window.contentView as? Magnifier)?.fit(); browser.shell.buttons(!window.styleMask.contains(.fullScreen)); browser.shell.layoutSubtreeIfNeeded()
    c.origin = CGPoint(x: mid.x - c.bounds.width / 2 / c.zoom, y: mid.y - c.bounds.height / 2 / c.zoom); c.arrange(); focusBoard.view?.canvas.arrange()
    // Words on layers of their own, and what was drawn for another size.
    func sharpen(_ l: CALayer) { if let t = l as? CATextLayer { t.contentsScale = UI.sharp }; l.sublayers?.forEach(sharpen) }; if let l = window.contentView?.layer { sharpen(l) }
    func again(_ v: NSView) { v.needsDisplay = true; v.subviews.forEach(again) }; again(browser.shell); window.invalidateCursorRects(for: c) }
  /// The smallest window that has room for everything. A window that is smaller grows.
  func smallest() {
    let s = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame, z = Self.least.big, m = NSSize(width: min(z.width, s?.width ?? z.width), height: min(z.height, s?.height ?? z.height)); window.minSize = m
    guard !window.styleMask.contains(.fullScreen), window.frame.width < m.width || window.frame.height < m.height else { return }
    var f = window.frame; let top = f.maxY; f.size = NSSize(width: max(f.width, m.width), height: max(f.height, m.height)); f.origin.y = top - f.height; if let s { f.origin.x = max(s.minX, min(f.minX, s.maxX - f.width)); f.origin.y = max(s.minY, f.minY) }; window.setFrame(f, display: true) }
}
