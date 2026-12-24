import AppKit
import FigCodec

/// A long replacement while the design stays open: it can be looked at and moved, but not changed, until the replacement is done or stopped.
final class Replacing {
  /// Tests decide for themselves whether to wait.
  static var always = false
  private let editor: Editor, work: SwapWork, total: Int, note: Waiting, done: (SwapWork.End) -> Void
  private var timer: Timer?, keys: Any?

  private init(_ e: Editor, _ w: SwapWork, _ n: Int, _ f: @escaping (SwapWork.End) -> Void) { editor = e; work = w; total = n; note = Waiting(n); done = f }
  static func start(_ e: Editor, _ w: SwapWork, _ total: Int, _ done: @escaping (SwapWork.End) -> Void) {
    let r = Replacing(e, w, total, done); e.replacement = r; w.start {}
    let t = Timer(timeInterval: 0.06, repeats: true) { [weak r] _ in r?.look() }; RunLoop.main.add(t, forMode: .common); r.timer = t
    r.keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak r] e in guard let r, e.keyCode == 53, e.window === r.editor.window, Popup.current == nil else { return e }; r.stop(); return nil } }
  func stop() { work.stop() }
  /// Takes everything back and waits for that. Before the design is closed, or another one comes to the front.
  func leave() { work.stop(); while work.end == nil { usleep(1000) }; look() }
  private func look() {
    guard editor.replacement === self else { return }
    guard let end = work.end else { if let v = editor.root { note.say(work.progress, over: v); note.frame.origin.y = v.isFlipped ? v.bounds.height - note.frame.height - 24 : 24 }; return }
    timer?.invalidate(); timer = nil; if let k = keys { NSEvent.removeMonitor(k) }; keys = nil; note.removeFromSuperview(); editor.replacement = nil; done(end) }
}

extension Editor {
  private static var work: UInt8 = 0
  /// The replacement under way, if any.
  var replacement: Replacing? { get { objc_getAssociatedObject(self, &Self.work) as? Replacing } set { objc_setAssociatedObject(self, &Self.work, newValue, .OBJC_ASSOCIATION_RETAIN) } }
  /// Says so and returns true while a replacement is under way, for whatever would change the design.
  func isReplacing() -> Bool { guard replacement != nil else { return false }; say(SwapWork.busy); return true }
  /// Reads the page again, in the same place. Some of its layers may have been read halfway through a change that was taken back.
  func reread() { guard let p = canvas.page, let i = engine?.scene.pages.firstIndex(of: p.index) else { return }; load(i, LastView(page: i, x: canvas.origin.x, y: canvas.origin.y, zoom: canvas.zoom)) }
}
extension Canvas {
  func replacing() -> Bool { (window?.delegate as? Editor)?.isReplacing() == true }
}
