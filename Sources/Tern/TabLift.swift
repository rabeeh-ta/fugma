import AppKit
import FigCodec

/// A tab on its way out of its window. A small picture of the file goes along with the pointer; let go over the tabs of another window it goes in there,
/// at the left or right side of a design it goes beside that one, and outside all windows it gets a window of its own.
/// https://help.figma.com/hc/en-us/articles/5601429983767
final class TabLift {
  enum Place: Equatable { case strip(Int, to: Int, group: String?), half(Int, left: Bool), window, nowhere }
  private let session: Session, from: Editor, card: TabCard, ghost: NSWindow; private var place = Place.nowhere

  init(_ s: Session, _ e: Editor) {
    session = s; from = e; let live = e.browser.session === s
    card = TabCard(.init(s.title, edited: live ? e.unsaved : s.unsaved), nil); let z = card.frame.size
    ghost = NSWindow(contentRect: NSRect(origin: .zero, size: z.big), styleMask: .borderless, backing: .buffered, defer: false); ghost.isReleasedWhenClosed = false
    ghost.isOpaque = false; ghost.backgroundColor = .clear; ghost.hasShadow = true; ghost.ignoresMouseEvents = true; ghost.level = .popUpMenu; ghost.alphaValue = 0.92; ghost.contentView = Magnifier(card)
    if live, let k = e.canvas.keep() { DispatchQueue.global(qos: .userInitiated).async { [weak card] in let im = k.picture(); DispatchQueue.main.async { if let im { card?.show(im) } } } }
    else if let i = e.browser.sessions.firstIndex(where: { $0 === s }) { e.browser.picture(i) { [weak card] in if let p = $0 { card?.show(p) } } } }

  /// Where a tab let go here would go.
  static func place(_ s: Session, _ from: Editor, at p: NSPoint) -> Place {
    for w in NSApp.orderedWindows where w.isVisible && w.frame.contains(p) { guard let e = Desk.windows.first(where: { $0.window === w }) else { continue }
      return place(s, over: e, from, w.convertPoint(fromScreen: p)) }
    return .window }
  static func place(_ s: Session, over e: Editor, _ from: Editor, _ p: NSPoint) -> Place {
    guard let n = Desk.windows.firstIndex(where: { $0 === e }) else { return .nowhere }; if let l = e.browser.side(for: s, at: p) { return .half(n, left: l) }; let bar = e.browser.shell.bar, t = e.browser.shell.tabs
    guard e !== from.top, !bar.isHidden, bar.bounds.contains(bar.convert(p, from: nil)) else { return .nowhere }
    let k = t.landing(t.convert(p, from: nil).x); return .strip(n, to: k.to, group: k.group) }

  func move(_ p: NSPoint) {
    let z = ghost.frame.size; ghost.setFrameOrigin(NSPoint(x: p.x + 10, y: p.y - z.height - 10)); if !ghost.isVisible { ghost.orderFront(nil) }
    mark(Self.place(session, from, at: p)) }
  private func mark(_ q: Place) { guard q != place else { return }; place = q
    for (n, e) in Desk.windows.enumerated() { if case .half(n, let l) = q { e.browser.shell.halves.mark(l) } else { e.browser.shell.halves.mark(nil) }; if case .strip(n, let to, let g) = q { e.browser.shell.tabs.gap = (to, g) } else if e.browser.shell.tabs.gap != nil { e.browser.shell.tabs.gap = nil } } }
  /// The tab goes back to where it was.
  func end() { mark(.nowhere); ghost.orderOut(nil) }
  func drop(_ p: NSPoint) { let q = Self.place(session, from, at: p); end(); Self.drop(session, from, q, at: p) }
  static func drop(_ s: Session, _ from: Editor, _ q: Place, at p: NSPoint) {
    switch q {
    case .nowhere: break
    case .strip(let n, let to, let g): if Desk.windows.indices.contains(n) { Desk.move(s, to: Desk.windows[n], at: to, group: g) }
    case .half(let n, let left): if Desk.windows.indices.contains(n) { let e = Desk.windows[n]; if let m = e.browser.mate(for: s) { Desk.split(s, beside: m, in: e, left: left) } }
    case .window:
      // The tab lands under the pointer. A window with nothing else in it goes there as it is.
      let top = NSPoint(x: p.x - 170 * UI.scale, y: p.y + 19 * UI.scale)
      if from.top.browser.strip.count == 1 { from.window.setFrameTopLeftPoint(top); Desk.keep() } else { Desk.open(at: top, size: from.window.styleMask.contains(.fullScreen) ? nil : from.window.frame.size, with: s) } } }
}

extension Browser {
  @objc func newWindow() { Desk.open() }
  @objc func tabToWindow() { if let s = session, editor.top.browser.strip.count > 1 { Desk.open(with: s) } else { NSSound.beep() } }
}
