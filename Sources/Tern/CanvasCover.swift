import AppKit
import FigCodec

/// Lies over the canvas while a click there means something else than selecting. Scrolling and zooming go on as always, and Escape or another tool ends it.
class CanvasCover: NSView {
  /// The one that is there now. There is never more than one.
  private(set) static weak var current: CanvasCover?
  unowned let editor: Editor; private weak var engine: Engine?; private weak var page: Node?
  /// The pointer, while it is over the canvas.
  private(set) var at: NSPoint?
  init(_ e: Editor, _ name: String) {
    editor = e; engine = e.engine; page = e.canvas.page; super.init(frame: e.canvas.bounds); autoresizingMask = [.width, .height]; setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel(name) }
  required init?(coder: NSCoder) { nil }
  func begin() {
    CanvasCover.current?.end(); editor.tool(); editor.canvas.addSubview(self); CanvasCover.current = self; window?.makeFirstResponder(self); window?.invalidateCursorRects(for: self)
    if let w = window { let p = convert(w.mouseLocationOutsideOfEventStream, from: nil); if bounds.contains(p) { move(p) } } }
  /// Takes it away. Whoever adds something of its own does that first.
  func end() {
    guard CanvasCover.current === self else { return }; CanvasCover.current = nil; editor.canvas.hover(nil); let mine = window?.firstResponder === self, w = window; removeFromSuperview(); if mine { w?.makeFirstResponder(editor.canvas) } }
  /// Another design or page is there now.
  var stale: Bool { editor.engine !== engine || editor.canvas.page !== page }
  func spot(_ p: NSPoint) -> CGPoint { let c = editor.canvas; return CGPoint(x: c.origin.x + p.x / c.zoom, y: c.origin.y + p.y / c.zoom) }
  /// What lights up under a place, and what a click there does.
  func lit(_ p: CGPoint) -> Node? { nil }
  func clicked(_ p: CGPoint) {}
  func move(_ p: NSPoint) { if stale { end(); return }; at = p; editor.canvas.hover(lit(spot(p))); needsDisplay = true }

  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  override func updateTrackingAreas() { super.updateTrackingAreas(); trackingAreas.filter { $0.owner === self }.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self)) }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
  override func mouseMoved(with e: NSEvent) { move(convert(e.locationInWindow, from: nil)) }
  override func mouseEntered(with e: NSEvent) { mouseMoved(with: e) }
  override func mouseExited(with e: NSEvent) { at = nil; editor.canvas.hover(nil); needsDisplay = true }
  override func mouseDragged(with e: NSEvent) { mouseMoved(with: e) }
  override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(self); mouseMoved(with: e) }
  override func mouseUp(with e: NSEvent) { let p = convert(e.locationInWindow, from: nil); guard bounds.contains(p) else { return }; if stale { end() } else { clicked(spot(p)) } }
  override func rightMouseDown(with e: NSEvent) {}
  override func scrollWheel(with e: NSEvent) { editor.canvas.scrollWheel(with: e); if at != nil { move(convert(e.locationInWindow, from: nil)) } }
  override func magnify(with e: NSEvent) { editor.canvas.magnify(with: e) }
  override func smartMagnify(with e: NSEvent) { editor.canvas.smartMagnify(with: e) }
  override func keyDown(with e: NSEvent) { if e.keyCode == 53 { end() } else { super.keyDown(with: e) } }
}

/// One click on the canvas names a layer, such as the one a pattern repeats: "Click Select source, then select another object on the canvas", https://help.figma.com/hc/en-us/articles/31616030150167
final class LayerPick: CanvasCover {
  private let can: (Node) -> Refusal?, done: (Node) -> Void, over: () -> Void
  /// `can` says why a layer can't be taken, `over` follows in any case.
  init(_ e: Editor, _ words: String, can: @escaping (Node) -> Refusal?, over: @escaping () -> Void, done: @escaping (Node) -> Void) { self.can = can; self.done = done; self.over = over; super.init(e, words); if let r = e.root { Toast.show(words, .info, in: r) } }
  required init?(coder: NSCoder) { nil }
  /// The outermost layer there, or with Command the one that lies deepest.
  private func layer(_ p: CGPoint) -> Node? { editor.canvas.hit(p, deep: NSEvent.modifierFlags.contains(.command)) }
  override func lit(_ p: CGPoint) -> Node? { layer(p).flatMap { can($0) == nil ? $0 : nil } }
  override func clicked(_ p: CGPoint) { guard let n = layer(p) else { NSSound.beep(); return }; if let why = can(n) { editor.say(why); return }; end(); done(n) }
  override func end() { guard CanvasCover.current === self else { return }; Toast.clear(); super.end(); over() }
  override func flagsChanged(with e: NSEvent) { if let p = at { move(p) }; super.flagsChanged(with: e) }
}
