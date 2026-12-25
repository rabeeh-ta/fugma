import AppKit

/// Tooltip with an optional key hint. Text ending in a short bracket, such as "Undo (⌘Z)", shows the bracket as a key.
enum Tooltip {
  private static var panel: NSPanel?, timer: Timer?, monitor: Any?, last = Date.distantPast
  static func split(_ s: String) -> (String, String?) {
    guard s.hasSuffix(")"), let o = s.lastIndex(of: "("), o > s.startIndex else { return (s, nil) }
    let k = String(s[s.index(after: o)..<s.index(before: s.endIndex)]); guard !k.isEmpty, k.count <= 6 else { return (s, nil) }
    return (s[..<o].trimmingCharacters(in: .whitespaces), k)
  }
  /// `card` can hand over a view to show instead of the words. Where that takes a moment, only the last one asked for shows.
  private static var asked = 0
  static func schedule(_ text: String?, for rect: NSRect, in v: NSView, card: ((@escaping (NSView?) -> Void) -> Void)? = nil) {
    asked += 1; let mine = asked
    timer?.invalidate(); let warm = panel != nil || Date().timeIntervalSince(last) < 0.4; if panel != nil { drop() }
    guard let text, !text.isEmpty, Popup.current == nil || v.window === Popup.current else { return }
    if monitor == nil { monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel]) { e in hide(); return e } }
    timer = Timer.scheduledTimer(withTimeInterval: warm ? 0.05 : 0.6, repeats: false) { [weak v] _ in guard let v else { return }; guard let card else { show(text, rect, v); return }
      card { [weak v] c in guard let v, mine == asked else { return }; if let c { place(c, rect, v, near: 4) } else { show(text, rect, v) } } }
  }
  static func hide() { asked += 1; timer?.invalidate(); timer = nil; drop(); if let m = monitor { NSEvent.removeMonitor(m) }; monitor = nil }
  /// A view of its own under a place, which lets every press through.
  private static func place(_ c: NSView, _ rect: NSRect, _ v: NSView, near: CGFloat) {
    guard !Driver.hidden, let w = v.window, w.isVisible else { return }; if panel != nil { drop() }; let s = c.frame.size.big, a = w.convertToScreen(v.convert(rect, to: nil)), screen = (w.screen ?? NSScreen.main)?.visibleFrame.insetBy(dx: 6, dy: 6) ?? a
    let p = NSPanel(contentRect: NSRect(origin: .zero, size: s), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.isReleasedWhenClosed = false; p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true; p.ignoresMouseEvents = true; p.level = .popUpMenu; p.appearance = v.effectiveAppearance; p.contentView = Magnifier(c)
    p.setFrameOrigin(NSPoint(x: max(screen.minX, min(a.minX, screen.maxX - s.width)).rounded(), y: a.minY - s.height - near)); w.addChildWindow(p, ordered: .above); panel = p }
  private static func drop() { guard let p = panel else { return }; p.parent?.removeChildWindow(p); p.orderOut(nil); panel = nil; last = Date() }
  private static func show(_ text: String, _ rect: NSRect, _ v: NSView) {
    guard !Driver.hidden, let w = v.window, w.isVisible else { return }
    let t = TipView(text); t.setFrameSize(NSSize(width: t.frame.width, height: t.frame.height + TipView.point)); let s = t.frame.size.big, a = w.convertToScreen(v.convert(rect, to: nil)), screen = (w.screen ?? NSScreen.main)?.visibleFrame.insetBy(dx: 6, dy: 6) ?? a
    let p = NSPanel(contentRect: NSRect(origin: .zero, size: s), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.isReleasedWhenClosed = false; p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true; p.ignoresMouseEvents = true; p.level = .popUpMenu; p.appearance = v.effectiveAppearance; p.contentView = Magnifier(t)
    var o = NSPoint(x: (a.midX - s.width / 2).rounded(), y: a.minY - s.height - 2), up = true; if o.y < screen.minY { o.y = a.maxY + 2; up = false }
    o.x = max(screen.minX, min(o.x, screen.maxX - s.width)); t.pointer = (min(max((a.midX - o.x) / UI.scale, 11), t.frame.width - 11), up); p.setFrameOrigin(o); w.addChildWindow(p, ordered: .above); panel = p
  }
}
final class TipView: NSView {
  private let words: NSAttributedString, key: NSAttributedString?, size: NSSize
  /// The small pointer to what this is about: how far from the left, and whether it is on top.
  var pointer: (x: CGFloat, up: Bool)? { didSet { needsDisplay = true } }
  static let point: CGFloat = 5
  override var isFlipped: Bool { true }
  // Everything is worked out before the view is made: Swift 6.3 stops with an error of its own when that happens in its `init`.
  convenience init(_ s: String) {
    let (t, k) = Tooltip.split(s), words = NSAttributedString(string: t, attributes: [.font: UI.font(11), .foregroundColor: UI.onBubble]), key = k.map { NSAttributedString(string: $0, attributes: [.font: UI.font(11), .foregroundColor: UI.onBubbleDim]) }
    let b = words.boundingRect(with: NSSize(width: UI.balanced(words, 232), height: 400), options: [.usesLineFragmentOrigin])
    self.init(words: words, key: key, size: NSSize(width: ceil(b.width), height: ceil(b.height))) }
  private init(words: NSAttributedString, key: NSAttributedString?, size: NSSize) {
    self.words = words; self.key = key; self.size = size
    super.init(frame: NSRect(x: 0, y: 0, width: size.width + 16 + (key.map { ceil($0.size().width) + 8 } ?? 0), height: size.height + 10)) }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) {
    var q = bounds; UI.bubble.setFill()
    if let p = pointer { q.size.height -= Self.point; if p.up { q.origin.y += Self.point }; let t = NSBezierPath(), base = p.up ? q.minY + 1 : q.maxY - 1, tip = p.up ? bounds.minY : bounds.maxY
      t.move(to: NSPoint(x: p.x - 6, y: base)); t.line(to: NSPoint(x: p.x, y: tip)); t.line(to: NSPoint(x: p.x + 6, y: base)); t.close(); t.fill() }
    NSBezierPath(roundedRect: q, xRadius: 5, yRadius: 5).fill()
    words.draw(with: NSRect(x: 8, y: q.minY + 5, width: size.width + 1, height: size.height), options: [.usesLineFragmentOrigin])
    if let k = key { k.draw(at: NSPoint(x: 8 + size.width + 8, y: q.minY + (q.height - k.size().height) / 2)) }
  }
}

/// Small dark message at the bottom of a window. Never blocks, leaves by itself, waits while the pointer is over it.
final class Toast: NSView {
  enum Kind { case done, info, problem }
  private static weak var current: Toast?
  private var timer: Timer?, seconds = 3.5, action: Button?, close: Button!
  private let text: NSTextField, kind: Kind
  override var isFlipped: Bool { true }
  init(_ message: String, _ kind: Kind = .done, action: (title: String, run: () -> Void)? = nil) {
    text = NSTextField(labelWithString: message.replacingOccurrences(of: "'", with: "’")); self.kind = kind; super.init(frame: .zero); appearance = NSAppearance(named: .darkAqua)
    text.font = UI.font(11); text.textColor = UI.onBubble; addSubview(text)
    close = Button("", icon: "xmark", .ghost, size: .compact, help: "Dismiss") { [weak self] in self?.dismiss() }; close.isOn = false; addSubview(close)
    if let a = action { let b = Button(a.title, .secondary, size: .compact, help: a.title) { [weak self] in a.run(); self?.dismiss() }; self.action = b; addSubview(b) }
    // Long messages take a second or third line instead of being cut off.
    let s = NSAttributedString(string: text.stringValue, attributes: [.font: text.font!]), most: CGFloat = 380, wraps = s.size().width > most || text.stringValue.contains("\n")
    text.lineBreakMode = wraps ? .byWordWrapping : .byTruncatingTail; text.maximumNumberOfLines = wraps ? 3 : 1; text.cell?.truncatesLastVisibleLine = true
    let tw = UI.balanced(s, most) + 6, th = wraps ? min(ceil(s.boundingRect(with: NSSize(width: tw - 4, height: 400), options: [.usesLineFragmentOrigin]).height), 48) : 16, h = th + 24
    let aw = self.action?.intrinsicContentSize.width ?? 0
    let lead: CGFloat = kind == .problem ? 36 : 14     // only a problem carries a mark
    text.frame = NSRect(x: lead, y: 12, width: tw, height: th); self.action?.frame = NSRect(x: lead + tw + 8, y: (h - 24) / 2, width: aw, height: 24)
    let end = lead + tw + (aw > 0 ? 8 + aw + 4 : 4); close.frame = NSRect(x: end, y: (h - 24) / 2, width: 24, height: 24)
    setFrameSize(NSSize(width: end + 32, height: h))
    wantsLayer = true; let d = NSShadow(); d.shadowBlurRadius = 18; d.shadowOffset = NSSize(width: 0, height: -5); d.shadowColor = NSColor.black.withAlphaComponent(0.22); shadow = d
    setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel(message)
  }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) {
    let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: UI.big, yRadius: UI.big); UI.menu.setFill(); p.fill(); UI.menuEdge.setStroke(); p.stroke()
    if kind == .problem { UI.symbol("exclamationmark.triangle", 12, UI.danger)?.paint(in: NSRect(x: 10, y: 0, width: 24, height: bounds.height)) }
  }
  override func updateTrackingAreas() { trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)); super.updateTrackingAreas() }
  override func mouseEntered(with e: NSEvent) { timer?.invalidate() }
  override func mouseExited(with e: NSEvent) { wait() }
  private func wait() { timer?.invalidate(); timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in self?.dismiss() } }
  func dismiss() {
    timer?.invalidate(); if Toast.current === self { Toast.current = nil }
    NSAnimationContext.runAnimationGroup({ $0.duration = UI.calm ? 0 : 0.16; animator().alphaValue = 0 }, completionHandler: { self.removeFromSuperview() })
  }
  /// What its button does.
  func press() { _ = action?.accessibilityPerformPress() }
  /// Takes away a message that no longer holds.
  static func clear() { current?.dismiss() }
  /// Shows a message over `host`, replacing the one before it. Problems stay longer, and what can be pressed at least ten seconds, or for as long as the pointer is on it.
  @discardableResult static func show(_ message: String, _ kind: Kind = .done, in host: NSView, stay: Double? = nil, action: (title: String, run: () -> Void)? = nil) -> Toast {
    current?.timer?.invalidate(); current?.removeFromSuperview()
    let t = Toast(message, kind, action: action); t.seconds = stay ?? (action != nil ? 10 : kind == .problem ? 7 : min(7, max(3.5, Double(message.count) * 0.06))); t.translatesAutoresizingMaskIntoConstraints = false; host.addSubview(t); current = t
    let low = -ToolDock.room(in: host), y = t.bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: UI.calm ? low : low + 10)
    NSLayoutConstraint.activate([t.centerXAnchor.constraint(equalTo: host.centerXAnchor), y, t.widthAnchor.constraint(equalToConstant: t.frame.width), t.heightAnchor.constraint(equalToConstant: t.frame.height)])
    t.alphaValue = 0; host.layoutSubtreeIfNeeded()
    NSAnimationContext.runAnimationGroup { $0.duration = UI.calm ? 0 : 0.2; $0.allowsImplicitAnimation = true; t.animator().alphaValue = 1; y.animator().constant = low }
    t.wait(); NSAccessibility.post(element: NSApp.mainWindow ?? host, notification: .announcementRequested, userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue]); return t
  }
}

/// Shown where there is nothing yet: one line, one sentence and one action, quiet and in the middle.
final class EmptyState: NSView {
  private let icon: String
  override var isFlipped: Bool { true }
  init(icon: String, _ title: String, _ detail: String, action: Button? = nil) {
    self.icon = icon; super.init(frame: .zero)
    let t = NSTextField(labelWithString: title), d = NSTextField(wrappingLabelWithString: detail); t.font = UI.font(11, .semibold); t.textColor = UI.ink
    d.font = UI.font(11); d.textColor = UI.dim; d.alignment = .center; d.isSelectable = false; d.preferredMaxLayoutWidth = UI.balanced(NSAttributedString(string: detail, attributes: [.font: d.font!]), 224) + 6
    let s = NSStackView(views: [t, d] + (action.map { [$0] } ?? [])); s.orientation = .vertical; s.spacing = 5; if action != nil { s.setCustomSpacing(16, after: d) }
    s.translatesAutoresizingMaskIntoConstraints = false; addSubview(s)
    NSLayoutConstraint.activate([s.topAnchor.constraint(equalTo: topAnchor, constant: 48), s.centerXAnchor.constraint(equalTo: centerXAnchor), s.bottomAnchor.constraint(equalTo: bottomAnchor), s.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor), widthAnchor.constraint(greaterThanOrEqualToConstant: 230)])
    setAccessibilityElement(false)
  }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) { UI.symbol(icon, 18, UI.faint)?.paint(in: NSRect(x: bounds.midX - 20, y: 6, width: 40, height: 36)) }
}
