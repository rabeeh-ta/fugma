import AppKit

/// Tooltip with an optional key hint. Text ending in a short bracket, such as "Undo (⌘Z)", shows the bracket as a key.
enum Tooltip {
  private static var panel: NSPanel?, timer: Timer?, monitor: Any?, last = Date.distantPast
  static func split(_ s: String) -> (String, String?) {
    guard s.hasSuffix(")"), let o = s.lastIndex(of: "("), o > s.startIndex else { return (s, nil) }
    let k = String(s[s.index(after: o)..<s.index(before: s.endIndex)]); guard !k.isEmpty, k.count <= 6 else { return (s, nil) }
    return (s[..<o].trimmingCharacters(in: .whitespaces), k)
  }
  static func schedule(_ text: String?, for rect: NSRect, in v: NSView) {
    timer?.invalidate(); let warm = panel != nil || Date().timeIntervalSince(last) < 0.4; if panel != nil { drop() }
    guard let text, !text.isEmpty, Popup.current == nil || v.window === Popup.current else { return }
    if monitor == nil { monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel]) { e in hide(); return e } }
    timer = Timer.scheduledTimer(withTimeInterval: warm ? 0.05 : 0.6, repeats: false) { [weak v] _ in if let v { show(text, rect, v) } }
  }
  static func hide() { timer?.invalidate(); timer = nil; drop(); if let m = monitor { NSEvent.removeMonitor(m) }; monitor = nil }
  private static func drop() { guard let p = panel else { return }; p.parent?.removeChildWindow(p); p.orderOut(nil); panel = nil; last = Date() }
  private static func show(_ text: String, _ rect: NSRect, _ v: NSView) {
    guard !Driver.hidden, let w = v.window, w.isVisible else { return }
    let t = TipView(text), s = t.frame.size, a = w.convertToScreen(v.convert(rect, to: nil)), screen = (w.screen ?? NSScreen.main)?.visibleFrame.insetBy(dx: 6, dy: 6) ?? a
    let p = NSPanel(contentRect: NSRect(origin: .zero, size: s), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.isReleasedWhenClosed = false; p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true; p.ignoresMouseEvents = true; p.level = .popUpMenu; p.appearance = v.effectiveAppearance; p.contentView = t
    var o = NSPoint(x: a.midX - s.width / 2, y: a.minY - s.height - 6); if o.y < screen.minY { o.y = a.maxY + 6 }
    o.x = max(screen.minX, min(o.x, screen.maxX - s.width)); p.setFrameOrigin(o); w.addChildWindow(p, ordered: .above); panel = p
  }
}
final class TipView: NSView {
  private let words: NSAttributedString, key: NSAttributedString?, size: NSSize
  override var isFlipped: Bool { true }
  init(_ s: String) {
    let (t, k) = Tooltip.split(s)
    words = NSAttributedString(string: t, attributes: [.font: NSFont.systemFont(ofSize: 11.5, weight: .medium), .foregroundColor: UI.onBubble])
    key = k.map { NSAttributedString(string: $0, attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: UI.onBubbleDim, .kern: 0.6]) }
    let b = words.boundingRect(with: NSSize(width: 260, height: 400), options: [.usesLineFragmentOrigin]); size = NSSize(width: ceil(b.width), height: ceil(b.height))
    super.init(frame: NSRect(x: 0, y: 0, width: size.width + 20 + (key.map { ceil($0.size().width) + 20 } ?? 0), height: size.height + 12))
  }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) {
    UI.bubble.setFill(); NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
    words.draw(with: NSRect(x: 10, y: 6, width: size.width + 1, height: size.height), options: [.usesLineFragmentOrigin])
    if let k = key { let s = k.size(), q = NSRect(x: 10 + size.width + 8, y: (bounds.height - 17) / 2, width: ceil(s.width) + 10, height: 17); NSColor.white.withAlphaComponent(0.13).setFill(); NSBezierPath(roundedRect: q, xRadius: 4, yRadius: 4).fill(); k.draw(at: NSPoint(x: q.minX + 5.3, y: q.minY + (17 - s.height) / 2)) }
  }
}

/// Small message at the bottom of a window. Never blocks, leaves by itself, waits while the pointer is over it.
final class Toast: NSView {
  enum Kind { case done, info, problem }
  private static weak var current: Toast?
  private var timer: Timer?, seconds = 3.5, action: Button?, close: Button!
  private let text: NSTextField, kind: Kind
  override var isFlipped: Bool { true }
  init(_ message: String, _ kind: Kind = .done, action: (title: String, run: () -> Void)? = nil) {
    text = NSTextField(labelWithString: message.replacingOccurrences(of: "'", with: "’")); self.kind = kind; super.init(frame: .zero)
    text.font = .systemFont(ofSize: 12, weight: .medium); text.textColor = UI.ink; text.lineBreakMode = .byTruncatingTail; addSubview(text)
    close = Button("", icon: "xmark", .ghost, size: .compact, help: "Dismiss") { [weak self] in self?.dismiss() }; addSubview(close)
    if let a = action { let b = Button(a.title, .secondary, size: .compact, help: a.title) { [weak self] in a.run(); self?.dismiss() }; self.action = b; addSubview(b) }
    let tw = min(ceil(text.intrinsicContentSize.width) + 4, 380), aw = self.action?.intrinsicContentSize.width ?? 0
    text.frame = NSRect(x: 38, y: 12, width: tw, height: 16); self.action?.frame = NSRect(x: 38 + tw + 14, y: 9, width: aw, height: 22)
    let end = 38 + tw + (aw > 0 ? 14 + aw + 4 : 8); close.frame = NSRect(x: end, y: 9, width: 22, height: 22)
    setFrameSize(NSSize(width: end + 31, height: 40))
    wantsLayer = true; let s = NSShadow(); s.shadowBlurRadius = 18; s.shadowOffset = NSSize(width: 0, height: -5); s.shadowColor = NSColor.black.withAlphaComponent(0.22); shadow = s
    setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel(message)
  }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) {
    let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10); UI.popover.setFill(); p.fill(); UI.popoverEdge.setStroke(); p.stroke()
    UI.symbol(kind == .done ? "checkmark.circle" : kind == .info ? "info.circle" : "exclamationmark.triangle", 14, kind == .problem ? UI.danger : UI.accent)?.paint(in: NSRect(x: 12, y: 0, width: 18, height: 40))
  }
  override func updateTrackingAreas() { trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)); super.updateTrackingAreas() }
  override func mouseEntered(with e: NSEvent) { timer?.invalidate() }
  override func mouseExited(with e: NSEvent) { wait() }
  private func wait() { timer?.invalidate(); timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in self?.dismiss() } }
  func dismiss() {
    timer?.invalidate(); if Toast.current === self { Toast.current = nil }
    NSAnimationContext.runAnimationGroup({ $0.duration = UI.calm ? 0 : 0.16; animator().alphaValue = 0 }, completionHandler: { self.removeFromSuperview() })
  }
  /// Takes away a message that no longer holds.
  static func clear() { current?.dismiss() }
  /// Shows a message over `host`, replacing the one before it. Problems stay longer.
  @discardableResult static func show(_ message: String, _ kind: Kind = .done, in host: NSView, action: (title: String, run: () -> Void)? = nil) -> Toast {
    current?.timer?.invalidate(); current?.removeFromSuperview()
    let t = Toast(message, kind, action: action); t.seconds = action != nil || kind == .problem ? 7 : 3.5; t.translatesAutoresizingMaskIntoConstraints = false; host.addSubview(t); current = t
    let y = t.bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: UI.calm ? -20 : -10)
    NSLayoutConstraint.activate([t.centerXAnchor.constraint(equalTo: host.centerXAnchor), y, t.widthAnchor.constraint(equalToConstant: t.frame.width), t.heightAnchor.constraint(equalToConstant: 40)])
    t.alphaValue = 0; host.layoutSubtreeIfNeeded()
    NSAnimationContext.runAnimationGroup { $0.duration = UI.calm ? 0 : 0.2; $0.allowsImplicitAnimation = true; t.animator().alphaValue = 1; y.animator().constant = -20 }
    t.wait(); NSAccessibility.post(element: NSApp.mainWindow ?? host, notification: .announcementRequested, userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue]); return t
  }
}

/// Shown where there is nothing yet: a small picture, one line, one sentence and one action.
final class EmptyState: NSView {
  private let icon: String
  override var isFlipped: Bool { true }
  init(icon: String, _ title: String, _ detail: String, action: Button? = nil) {
    self.icon = icon; super.init(frame: .zero)
    let t = NSTextField(labelWithString: title), d = NSTextField(wrappingLabelWithString: detail); t.font = .systemFont(ofSize: 14, weight: .semibold); t.textColor = UI.ink
    d.font = .systemFont(ofSize: 12); d.textColor = UI.dim; d.alignment = .center; d.isSelectable = false; d.preferredMaxLayoutWidth = 230
    let s = NSStackView(views: [t, d] + (action.map { [$0] } ?? [])); s.orientation = .vertical; s.spacing = 5; if action != nil { s.setCustomSpacing(16, after: d) }
    s.translatesAutoresizingMaskIntoConstraints = false; addSubview(s)
    NSLayoutConstraint.activate([s.topAnchor.constraint(equalTo: topAnchor, constant: 82), s.centerXAnchor.constraint(equalTo: centerXAnchor), s.bottomAnchor.constraint(equalTo: bottomAnchor), s.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor), widthAnchor.constraint(greaterThanOrEqualToConstant: 230)])
    setAccessibilityElement(false)
  }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) {
    // Two sheets fanned behind a front sheet that carries the icon.
    let c = NSPoint(x: bounds.midX, y: 36)
    for (turn, dx, fill) in [(-11.0, -15.0, UI.raisedHover), (11.0, 15.0, UI.raisedHover), (0.0, 0.0, UI.popover)] {
      NSGraphicsContext.saveGraphicsState(); let t = NSAffineTransform(); t.translateX(by: c.x + dx, yBy: c.y + (turn == 0 ? 0 : 4)); t.rotate(byDegrees: turn); t.concat()
      let p = NSBezierPath(roundedRect: NSRect(x: -22, y: -27, width: 44, height: 54), xRadius: 8, yRadius: 8)
      if turn == 0 { let s = NSShadow(); s.shadowBlurRadius = 10; s.shadowOffset = NSSize(width: 0, height: -3); s.shadowColor = NSColor.black.withAlphaComponent(0.14); NSGraphicsContext.saveGraphicsState(); s.set(); fill.setFill(); p.fill(); NSGraphicsContext.restoreGraphicsState() } else { fill.setFill(); p.fill() }
      (turn == 0 ? UI.lineHover : UI.line).setStroke(); p.stroke(); NSGraphicsContext.restoreGraphicsState() }
    UI.symbol(icon, 18, UI.accent)?.paint(in: NSRect(x: c.x - 22, y: c.y - 27, width: 44, height: 54))
  }
}
