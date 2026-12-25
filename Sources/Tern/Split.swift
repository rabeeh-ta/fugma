import AppKit
import FigCodec

/// Two files side by side in one window. The window belongs to one editor, its host; the second half is a whole editor of its own, the guest,
/// with its own panels, undo and selection. The pair belongs to the host's tab: with another tab in front both halves are away.
/// https://help.figma.com/hc/en-us/articles/5601429983767
final class Split {
  let guest: Editor, partner: Session, left: Bool
  /// The part of the width the half at the left has.
  var share: CGFloat = 0.5
  /// The half used last is the guest's.
  var guestIn = true
  /// Whether the host's half shows as little as possible around the design. The host keeps its own answer for tabs that have the whole window.
  var slim = false
  init(_ g: Editor, _ p: Session, left: Bool) { guest = g; partner = p; self.left = left }
  /// A half narrower than this starts without its lists, or there would be no design left between the panels.
  static let roomy: CGFloat = 800
}

extension Editor {
  var top: Editor { host ?? self }
  /// The half of this window that is worked in.
  var half: Editor { let t = top; guard let s = t.browser.split, s.guestIn else { return t }; return s.guest }
  var isHalf: Bool { top.half === self }
  /// The half a view of this window is in. The tabs above belong to neither.
  func holder(of v: NSView) -> Editor? { if v.isDescendant(of: browser.shell.content) { return self }; if let g = browser.split?.guest, v.isDescendant(of: g.browser.shell) { return g }; return nil }
  /// The name of the window and the dot in its red button tell about the half that is worked in.
  func titled() { guard isHalf else { return }; let t = browser.session?.title ?? appName; window.isDocumentEdited = browser.session != nil && unsaved; if window.title != t { window.title = t } }
}

extension NSView {
  /// The editor this view belongs to. With two halves in a window each has its own.
  var pane: Editor? { var v: NSView? = self; while let k = v { if let s = k as? Shell { return s.editor }; v = k.superview }; return (window?.parent ?? window)?.pane }
}

/// What is below the tabs: one file, or two with a line between them that can be dragged.
final class Halves: NSView {
  let main = NSView(); private(set) weak var other: NSView?; private var left = false, share: CGFloat = 0.5
  /// Only this one, for as long as a design is shown on the full screen.
  weak var solo: NSView? { didSet { if solo !== oldValue { arrange() } } }
  static let least: CGFloat = 440
  var moved: (CGFloat) -> Void = { _ in }
  private lazy var grip = SplitGrip(self); private let shade = NSView()
  init() { super.init(frame: .zero); main.autoresizingMask = []; addSubview(main); shade.wantsLayer = true; shade.isHidden = true }
  required init?(coder: NSCoder) { nil }
  override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); arrange() }
  /// Puts a second half beside the first, or takes it away again. It stays in the window, hidden, so that nothing in it has to be made anew.
  func show(_ v: NSView?, left: Bool = false, share: CGFloat = 0.5) {
    if let o = other, o !== v { o.isHidden = true }; other = v; self.left = left; self.share = share
    if let v { if v.superview !== self { v.translatesAutoresizingMaskIntoConstraints = true; v.autoresizingMask = []; addSubview(v) }; if grip.superview !== self { addSubview(grip) }; addSubview(grip, positioned: .above, relativeTo: v) }
    arrange() }
  /// Where the line stands, in this view's points.
  var line: CGFloat { let w = bounds.width - 1; return (w < Self.least * 2 ? w / 2 : min(max(w * share, Self.least), w - Self.least)).rounded() }
  var widths: (left: CGFloat, right: CGFloat) { (line, max(bounds.width - line - 1, 0)) }
  private func arrange() {
    let v = other, only = v == nil ? main : solo; func put(_ x: NSView, _ r: NSRect) { if x.frame != r { x.frame = r } }
    main.isHidden = only != nil && only !== main; v?.isHidden = only != nil && only !== v; grip.isHidden = v == nil || only != nil
    if let only { put(only, bounds); return }; guard let v else { return }
    let x = line, l = NSRect(x: 0, y: 0, width: x, height: bounds.height), r = NSRect(x: x + 1, y: 0, width: max(bounds.width - x - 1, 0), height: bounds.height)
    put(main, left ? r : l); put(v, left ? l : r); put(grip, NSRect(x: x - 4, y: 0, width: 9, height: bounds.height)) }
  func drag(to x: CGFloat) { guard other != nil, bounds.width > 1 else { return }; share = x / (bounds.width - 1); share = line / (bounds.width - 1); arrange(); moved(share) }

  /// The side a tab would go to when it is let go here. The middle means nothing.
  func side(_ p: NSPoint) -> Bool? { guard bounds.contains(p), bounds.width > Self.least * 2 else { return nil }; return p.x < bounds.width / 3 ? true : p.x > bounds.width * 2 / 3 ? false : nil }
  /// The blue over that half.
  func mark(_ left: Bool?) {
    guard let left else { shade.isHidden = true; return }; let w = (bounds.width / 2).rounded(); shade.frame = NSRect(x: left ? 0 : w, y: 0, width: left ? w : bounds.width - w, height: bounds.height)
    effectiveAppearance.performAsCurrentDrawingAppearance { shade.layer?.backgroundColor = UI.accent.withAlphaComponent(0.25).cgColor; shade.layer?.borderColor = UI.accent.cgColor }; shade.layer?.borderWidth = 2
    addSubview(shade, positioned: .above, relativeTo: nil); shade.isHidden = false }
  var marked: NSRect? { shade.isHidden ? nil : shade.frame }
}

/// The line between two halves with a handle in its middle.
final class SplitGrip: NSView {
  private unowned let halves: Halves; private var from: CGFloat?; private var over = false { didSet { if over != oldValue { needsDisplay = true } } }
  init(_ h: Halves) {
    halves = h; super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.splitter); setAccessibilityLabel("Split")
    addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)) }
  required init?(coder: NSCoder) { nil }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
  override func mouseEntered(with e: NSEvent) { over = true }
  override func mouseExited(with e: NSEvent) { if from == nil { over = false } }
  override func mouseDown(with e: NSEvent) { from = halves.line - halves.convert(e.locationInWindow, from: nil).x; over = true; needsDisplay = true }
  override func mouseDragged(with e: NSEvent) { if let f = from { halves.drag(to: halves.convert(e.locationInWindow, from: nil).x + f) } }
  override func mouseUp(with e: NSEvent) { from = nil; over = bounds.contains(convert(e.locationInWindow, from: nil)); needsDisplay = true }
  /// The line behind it is the split's own, one point wide. The handle is there all the time.
  override func draw(_ r: NSRect) {
    let on = over || from != nil; (on ? UI.accent : UI.line).setFill(); NSRect(x: on ? 3 : 4, y: 0, width: on ? 3 : 1, height: bounds.height).fill()
    let h = NSRect(x: 2, y: (bounds.midY - 16).rounded(), width: 5, height: 32), p = NSBezierPath(roundedRect: h, xRadius: 2.5, yRadius: 2.5); (on ? UI.accent : UI.lineHover).setFill(); p.fill() }
  override func accessibilityValue() -> Any? { NSNumber(value: Double(halves.line / max(halves.bounds.width, 1))) }
  override func accessibilityPerformIncrement() -> Bool { halves.drag(to: halves.line + 40); return true }
  override func accessibilityPerformDecrement() -> Bool { halves.drag(to: halves.line - 40); return true }
}

// MARK: The strip

extension Browser {
  /// The pair that belongs to the tab in front.
  var split: Split? { session.flatMap(split) }
  func split(_ s: Session) -> Split? { splits.first { $0.partner === s || $0.guest.browser.session === s } }
  typealias Tabbed = (browser: Browser, session: Session)
  /// The tabs as they stand in the strip. A file in a second half stands beside the one it belongs to, on its side.
  var strip: [Tabbed] {
    sessions.flatMap { s -> [Tabbed] in guard let p = splits.first(where: { $0.partner === s }), let g = p.guest.browser.session else { return [(self, s)] }
      let a: Tabbed = (self, s), b: Tabbed = (p.guest.browser, g); return p.left ? [b, a] : [a, b] } }
  /// The tab of this window's own that stands for a file: for the one in a second half, the one beside it.
  func lead(_ s: Session) -> Session { splits.first { $0.guest.browser.session === s }?.partner ?? s }
  /// Brings the tab with this number in the strip to the front, and its half.
  func pick(_ i: Int) { if strip.indices.contains(i) { face(strip[i].session) } }
  func face(_ s: Session) {
    let l = lead(s); if let p = splits.first(where: { $0.partner === l }) { p.guestIn = l !== s }
    if session !== l { activate(l) } else { let h = editor.half; Desk.came(h); if h.ready { h.window.makeFirstResponder(h.canvas) } } }
  func drop(tab i: Int) { guard strip.indices.contains(i) else { return }; let x = strip[i]; if let k = x.browser.sessions.firstIndex(where: { $0 === x.session }) { x.browser.close(k) } }
  /// Closes files of this window one after the other, whatever half they are in. It ends where someone decides to keep a file open.
  func shut(tabs l: [Session]) {
    let front = editor.half.browser.session, l = l.filter { $0 !== front } + l.filter { $0 === front }
    for s in l { guard let x = strip.first(where: { $0.session === s }) else { continue }; x.browser.shut([s]); if strip.contains(where: { $0.session === s }) { return } } }

  // MARK: The halves

  /// Shows the tab in front alone or with its second half, before the file itself is shown.
  func halve() {
    let p = split, h = shell.halves; guard p !== paired else { return }
    let was = slim; if let old = paired { old.slim = slim; slim = alone }; if let p { alone = slim; slim = p.slim }; paired = p
    h.moved = { [weak p] in p?.share = $0 }; h.show(p?.guest.browser.shell, left: p?.left ?? false, share: p?.share ?? 0.5)
    if slim != was, editor.ready { frame(panels: !panelsHidden, strip: true) } }
  /// A tab let go here goes beside the file that is in front.
  func side(for s: Session, at p: NSPoint) -> Bool? {
    guard editor.host == nil, editor.ready, player == nil, showing == nil, mate(for: s) != nil else { return nil }; return shell.halves.side(shell.halves.convert(p, from: nil)) }
  /// The file it would stand beside: the one in front. A press on a tab already brings that to the front, so for that one it is the file seen before.
  func mate(for s: Session) -> Session? {
    let m = session === s ? before.flatMap { b in sessions.contains { $0 === b } ? b : nil } ?? tabPlan.heir(s.id).flatMap { id in sessions.first { $0.id == id } } : session
    guard let m, m !== s, m.problem == nil, split(m) == nil, split(s) == nil else { return nil }; return m }
  @objc func separateTabs() { let b = editor.top.browser; if let p = b.split { Desk.separate(p, in: b.editor) } else { NSSound.beep() } }
}

// MARK: Windows with two halves

extension Desk {
  /// The editors that have a window of their own.
  static var windows: [Editor] { editors.filter { $0.host == nil } }

  /// Puts a file beside another one that is open in this window.
  static func split(_ s: Session, beside m: Session, in h: Editor, left: Bool, share: CGFloat = 0.5) {
    guard h.host == nil, let old = holding(s), h.browser.sessions.contains(where: { $0 === m }), m !== s, h.browser.split(m) == nil else { return }
    if let p = old.top.browser.split(s) { separate(p, in: old.top) }; guard let old = holding(s) else { return }
    if h.browser.session !== m { h.browser.activate(m) }; let wide = old.canvas.bounds.size
    old.browser.release(s); seat(s, beside: m, in: h, left: left, share: share, was: wide); if old !== h, old.browser.sessions.isEmpty { shut(old) }; keep() }
  /// Makes the second half, with a file that is in no window at this moment.
  static func seat(_ s: Session, beside m: Session, in h: Editor, left: Bool, share: CGFloat, was wide: CGSize) {
    let g = spared(); g.host = h; g.window.makeFirstResponder(nil); let p = Split(g, m, left: left), z = h.browser.shell.halves; p.share = share
    let halves = z.bounds.width / 2; p.slim = h.browser.slim || halves < Split.roomy; g.browser.shell.inside(true); g.browser.slim = halves < Split.roomy; g.browser.panelsHidden = false
    h.keepMiddle { h.browser.splits.append(p); h.browser.halve() }
    g.browser.take(s); if g.ready { g.browser.frame(panels: true, strip: true); if g.canvas.page != nil { g.middle(of: s, was: wide) } }
    came(g); h.browser.showTabs(); g.titled(); keep() }
  /// Both files get tabs of their own again, beside each other. The one worked in last stays in front.
  static func separate(_ p: Split, in h: Editor, front: Session? = nil) {
    guard let s = p.guest.browser.session, let k = h.browser.sessions.firstIndex(where: { $0 === p.partner }) else { return }
    let shown = h.browser.session === p.partner, to = front ?? (p.guestIn ? s : p.partner), wide = p.guest.canvas.bounds.size
    p.guest.browser.release(s); part(p.guest); h.browser.insert(s, at: p.left ? k : k + 1, like: p.partner)
    if shown, to === s { h.browser.activate(s); if h.canvas.page != nil { h.middle(of: s, was: wide) } }; h.browser.showTabs(); keep() }
  /// The second half goes away. What was in it has been closed or taken elsewhere.
  static func part(_ g: Editor) {
    guard let h = g.host, let p = h.browser.splits.first(where: { $0.guest === g }) else { return }; let mine = front === g
    h.keepMiddle { h.browser.splits.removeAll { $0 === p }; h.browser.halve() }; g.host = nil; g.browser.shell.removeFromSuperview(); g.browser.shell.inside(false); g.browser.slim = false; retire(g); g.home()
    if mine { came(h); if h.ready { h.window.makeFirstResponder(h.canvas) } }; h.titled(); h.browser.showTabs() }
}

extension Editor {
  /// Changes the size of the canvas, and what is in the middle of it stays there.
  func keepMiddle(_ f: () -> Void) {
    let c = canvas, m = middle, was = c.page; f(); browser.shell.layoutSubtreeIfNeeded(); guard let was, c.page === was, c.bounds.width > 1 else { return }
    c.origin = CGPoint(x: m.x - c.bounds.width / 2 / c.zoom, y: m.y - c.bounds.height / 2 / c.zoom); c.arrange() }
  /// The same for a file that came from a canvas of another size.
  func middle(of s: Session, was z: CGSize) {
    let c = canvas; browser.shell.layoutSubtreeIfNeeded(); guard z.width > 1, c.bounds.width > 1, s === browser.session else { return }
    c.origin.x += (z.width - c.bounds.width) / 2 / c.zoom; c.origin.y += (z.height - c.bounds.height) / 2 / c.zoom; c.arrange() }
}
