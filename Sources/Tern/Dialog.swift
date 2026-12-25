import AppKit

/// A question or a message in the middle of the main window: a title with a cross, the words, and the answers at the bottom right with the main one last.
/// It is made from an `NSAlert`, so whoever asks doesn't have to know how it looks, and answers with the same numbers.
final class Dialog: NSPanel {
  /// The one that is open.
  static private(set) weak var current: Dialog?
  private let page = Page(), done: (Int?) -> Void; private var main: Int?, away: Int?
  private final class Page: NSView {
    var line: CGFloat = 0; override var isFlipped: Bool { true }
    override func draw(_ r: NSRect) {
      let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 13, yRadius: 13); UI.popover.setFill(); p.fill(); if effectiveAppearance.isDark { UI.popoverEdge.setStroke(); p.stroke() }
      UI.line.setFill(); NSRect(x: 1, y: line, width: bounds.width - 2, height: 1).fill() }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true } }

  init(_ title: String, _ text: String, _ answers: [(title: String, harms: Bool, escapes: Bool)], _ f: @escaping (Int?) -> Void) {
    done = f; super.init(contentRect: NSRect(x: 0, y: 0, width: 400, height: 160), styleMask: [.borderless], backing: .buffered, defer: true)
    isOpaque = false; backgroundColor = .clear; hasShadow = true; isReleasedWhenClosed = false; self.title = title; contentView = Magnifier(page); setAccessibilityRole(.window); setAccessibilitySubrole(.dialog); setAccessibilityLabel(title)
    // The first answer is the main one. What calls it off also belongs to Escape and the cross; without such an answer there has to be a choice.
    main = 0; away = answers.count == 1 ? 0 : answers.firstIndex { $0.escapes }
    let l = answers.enumerated().map { i, a -> Button in let b = Button(a.title, i == main ? .primary : .secondary, size: .large) { [weak self] in self?.answer(i) }; b.harms = a.harms; return b }
    let gap: CGFloat = 8, need = l.reduce(0) { $0 + $1.intrinsicContentSize.width } + CGFloat(max(l.count - 1, 0)) * gap + 32 + (answers.contains(where: \.harms) ? 16 : 0), wide = min(max(400, need), 640)
    func words(_ s: String, _ f: NSFont, _ c: NSColor, _ w: CGFloat) -> NSTextField { let t = NSTextField(wrappingLabelWithString: s); t.font = f; t.textColor = c; t.isSelectable = false; t.preferredMaxLayoutWidth = w; let h = t.sizeThatFits(NSSize(width: w, height: 4000)).height; t.setFrameSize(NSSize(width: w, height: ceil(h))); page.addSubview(t); return t }
    let head = words(title, UI.font(13, .semibold), UI.ink, wide - 32 - (away == nil ? 0 : 32)); head.setFrameOrigin(NSPoint(x: 16, y: 16)); var y = head.frame.maxY + 15; page.line = y; y += 17
    if away != nil { let x = Button("", icon: "xmark", .ghost, help: "Close (Esc)") { [weak self] in self?.answer(self?.away) }; x.frame = NSRect(x: wide - 36, y: 12, width: 24, height: 24); page.addSubview(x) }
    if !text.isEmpty { let t = words(text, UI.font(11), UI.ink, wide - 32); t.setFrameOrigin(NSPoint(x: 16, y: y)); y = t.frame.maxY + 24 }
    // From the right: the main one, the one that calls it off, then the others. What can't be undone stands apart at the left.
    var x = wide - 16; let order = [main].compactMap { $0 } + answers.indices.filter { $0 != main && !answers[$0].harms }
    for i in order { let b = l[i], w = b.intrinsicContentSize.width; x -= w; b.frame = NSRect(x: x, y: y, width: w, height: 32); x -= gap }; x = 16
    for i in answers.indices where answers[i].harms && i != main { let b = l[i], w = b.intrinsicContentSize.width; b.frame = NSRect(x: x, y: y, width: w, height: 32); x += w + gap }
    for i in answers.indices where answers[i].harms && i != main { page.addSubview(l[i]) }; for i in order.reversed() { page.addSubview(l[i]) }
    setContentSize(NSSize(width: wide, height: y + 48).big) }
  override var canBecomeKey: Bool { true }
  override func selectNextKeyView(_ s: Any?) { walk(1) }
  override func selectPreviousKeyView(_ s: Any?) { walk(-1) }
  /// In the middle of the window it belongs to, and moving with it.
  func stand(over w: NSWindow?) {
    Dialog.current = self; guard let w else { center(); makeKeyAndOrderFront(nil); return }
    let f = w.frame; setFrameOrigin(NSPoint(x: (f.midX - frame.width / 2).rounded(), y: (f.midY - frame.height / 2 + 40).rounded())); w.addChildWindow(self, ordered: .above); guard !Popup.silent else { return }
    if UI.calm { makeKeyAndOrderFront(nil); return }
    alphaValue = 0; makeKeyAndOrderFront(nil); NSAnimationContext.runAnimationGroup { c in c.duration = 0.12; c.timingFunction = CAMediaTimingFunction(name: .easeOut); animator().alphaValue = 1 } }
  func answer(_ i: Int?) { guard Dialog.current === self else { return }; Dialog.current = nil; let p = parent; p?.removeChildWindow(self); orderOut(nil); if NSApp.isActive { p?.makeKey() }; done(i) }
  override func cancelOperation(_ s: Any?) { if let away { answer(away) } else { NSSound.beep() } }
  override func keyDown(with e: NSEvent) {
    switch e.keyCode { case 53: cancelOperation(nil); case 36, 76: answer(main); default: super.keyDown(with: e) } }
}

extension NSAlert {
  /// The same question as a `Dialog`.
  func dialog(_ f: @escaping (Int?) -> Void) -> Dialog {
    let l = buttons.map { b in (title: b.title, harms: b.hasDestructiveAction, escapes: b.keyEquivalent == "\u{1b}" || b.title == "Cancel" || buttons.count > 1 && b.title == "OK") }
    return Dialog(messageText, informativeText, l.isEmpty ? [(title: "OK", harms: false, escapes: false)] : l, f) }
}
