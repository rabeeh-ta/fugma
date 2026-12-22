import AppKit

/// Tern's control set. One 28 pt height, 6 pt corners, 8 pt grid, and the same states everywhere.
enum UI {
  static let height: CGFloat = 28, radius: CGFloat = 6
  static func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a) }
  static let panel = c(252, 252, 250), field = c(242, 242, 238), fieldHover = c(236, 236, 231), line = c(226, 226, 220), lineHover = c(190, 191, 183)
  static let raised = c(238, 239, 234), raisedHover = c(229, 231, 224), raisedDown = c(218, 221, 212)
  static let accent = c(22, 92, 74), accentHover = c(28, 110, 89), accentDown = c(16, 74, 59), onAccent = c(255, 255, 255)
  static let ink = c(27, 30, 28), dim = c(98, 104, 99), faint = c(148, 153, 147)
  static func font(_ s: CGFloat = 12, _ w: NSFont.Weight = .regular) -> NSFont { .monospacedDigitSystemFont(ofSize: s, weight: w) }
}

/// Shared hover, press, focus and disabled handling.
class Control: NSControl {
  var hovering = false { didSet { needsDisplay = true } }
  var pressed = false { didSet { needsDisplay = true } }
  override var isEnabled: Bool { didSet { alphaValue = isEnabled ? 1 : 0.42; needsDisplay = true } }
  override var isFlipped: Bool { true }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: UI.height) }
  override func updateTrackingAreas() {
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)); super.updateTrackingAreas()
  }
  override func mouseEntered(with e: NSEvent) { hovering = isEnabled }
  override func mouseExited(with e: NSEvent) { hovering = false }
  override func becomeFirstResponder() -> Bool { needsDisplay = true; return super.becomeFirstResponder() }
  override func resignFirstResponder() -> Bool { needsDisplay = true; return super.resignFirstResponder() }
  override var focusRingType: NSFocusRingType { get { .none } set {} }
  func box(_ fill: NSColor, _ stroke: NSColor?, focus: Bool) {
    let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: UI.radius, yRadius: UI.radius)
    fill.setFill(); p.fill()
    if focus { UI.accent.setStroke(); p.lineWidth = 1.5; p.stroke() } else if let s = stroke { s.setStroke(); p.lineWidth = 1; p.stroke() }
  }
  func symbol(_ name: String, _ size: CGFloat, _ color: NSColor) -> NSImage? {
    NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: size, weight: .medium).applying(.init(paletteColors: [color])))
  }
}

final class Button: Control {
  enum Style { case primary, secondary, ghost }
  let title: String, icon: String?, style: Style, run: () -> Void
  var chosen = false { didSet { needsDisplay = true } }   // the active tool
  var isOn = true { didSet { needsDisplay = true } }   // ghost icons dim when off
  init(_ title: String, icon: String? = nil, _ style: Style = .secondary, help: String? = nil, run: @escaping () -> Void) {
    self.title = title; self.icon = icon; self.style = style; self.run = run; super.init(frame: .zero)
    toolTip = help; setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(title.isEmpty ? help : title)
    setContentHuggingPriority(.defaultHigh, for: .horizontal)
  }
  required init?(coder: NSCoder) { nil }
  private var text: NSAttributedString {
    let c = style == .primary ? UI.onAccent : UI.ink
    return NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: c])
  }
  override var intrinsicContentSize: NSSize {
    if title.isEmpty { return NSSize(width: UI.height, height: UI.height) }
    return NSSize(width: ceil(text.size().width) + 24 + (icon == nil ? 0 : 20), height: UI.height)
  }
  override var acceptsFirstResponder: Bool { isEnabled }
  override func draw(_ r: NSRect) {
    let focus = window?.firstResponder === self
    switch style {
    case .primary: box(pressed ? UI.accentDown : hovering ? UI.accentHover : UI.accent, nil, focus: false)
      if focus { NSColor.white.withAlphaComponent(0.8).setStroke(); let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 4, yRadius: 4); p.lineWidth = 1.5; p.stroke() }
    case .secondary: box(pressed ? UI.raisedDown : hovering ? UI.raisedHover : UI.raised, nil, focus: focus)
    case .ghost: if chosen { box(UI.accent.withAlphaComponent(0.13), nil, focus: focus) } else if hovering || pressed || focus { box(pressed ? UI.raisedDown : UI.raised, nil, focus: focus) } }
    let t = text.size(), im = icon.flatMap { symbol($0, 12, style == .primary ? UI.onAccent : isOn ? UI.ink : UI.faint) }
    let iw = im?.size.width ?? 0, gap: CGFloat = im == nil || title.isEmpty ? 0 : 6
    var x = (bounds.width - iw - gap - (title.isEmpty ? 0 : t.width)) / 2
    if let im { im.draw(in: NSRect(x: x, y: (bounds.height - im.size.height) / 2, width: iw, height: im.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil); x += iw + gap }
    if !title.isEmpty { text.draw(at: NSPoint(x: x, y: (bounds.height - t.height) / 2)) }
  }
  override func mouseDown(with e: NSEvent) {
    guard isEnabled else { return }; pressed = true
    while let n = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
      let inside = bounds.contains(convert(n.locationInWindow, from: nil)); pressed = inside
      if n.type == .leftMouseUp { pressed = false; if inside { run() }; return } }
  }
  override func keyDown(with e: NSEvent) { if [36, 49, 76].contains(e.keyCode), isEnabled { run() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { guard isEnabled else { return false }; run(); return true }
}

/// Text or number input with its label inside. Drag the label to scrub, arrows to step, sums are evaluated.
final class Field: Control, NSTextFieldDelegate {
  let caption: String, numeric: Bool, suffix: String, range: ClosedRange<Double>
  var commit: (String) -> Void = { _ in }, scrubbed: (Double) -> Void = { _ in }
  var typed: ((String) -> Void)?
  var placeholder = "" { didSet { input.placeholderString = placeholder } }
  func controlTextDidChange(_ n: Notification) { typed?(input.stringValue) }
  private let input = NSTextField(), tag2: NSTextField, unit: NSTextField
  private var editing = false { didSet { needsDisplay = true } }
  private var original = "", cancelled = false
  var value: String { get { input.stringValue } set { if !editing { input.stringValue = newValue } } }
  init(_ caption: String, numeric: Bool = true, suffix: String = "", range: ClosedRange<Double> = -1e6...1e6, help: String) {
    self.caption = caption; self.numeric = numeric; self.suffix = suffix; self.range = range
    tag2 = NSTextField(labelWithString: caption); unit = NSTextField(labelWithString: suffix); super.init(frame: .zero)
    toolTip = help; tag2.textColor = UI.dim; unit.textColor = UI.dim; tag2.font = UI.font(11, .medium); unit.font = UI.font(11)
    input.isBordered = false; input.drawsBackground = false; input.focusRingType = .none; input.font = UI.font(); input.textColor = UI.ink; input.delegate = self
    input.cell?.isScrollable = true; input.cell?.wraps = false; input.setAccessibilityLabel(help)
    for v in [tag2, input, unit] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v); v.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true }
    let w: CGFloat = caption.isEmpty ? 0 : 16
    NSLayoutConstraint.activate([tag2.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8), tag2.widthAnchor.constraint(equalToConstant: w),
      input.leadingAnchor.constraint(equalTo: tag2.trailingAnchor, constant: caption.isEmpty ? -2 : 2), input.trailingAnchor.constraint(equalTo: unit.leadingAnchor, constant: -2), unit.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8)])
    unit.setContentHuggingPriority(.required, for: .horizontal); unit.setContentCompressionResistancePriority(.required, for: .horizontal)
  }
  required init?(coder: NSCoder) { nil }
  override var isEnabled: Bool { didSet { input.isEnabled = isEnabled; input.isEditable = isEnabled; window?.invalidateCursorRects(for: self) } }
  override func draw(_ r: NSRect) { box(hovering || editing ? UI.fieldHover : UI.field, hovering ? UI.lineHover : UI.line, focus: editing) }
  private var grip: NSRect { NSRect(x: 0, y: 0, width: numeric && !caption.isEmpty ? 24 : 0, height: bounds.height) }
  override func resetCursorRects() { if isEnabled, numeric { addCursorRect(grip, cursor: .resizeLeftRight) } }
  override func hitTest(_ p: NSPoint) -> NSView? { let q = convert(p, from: superview); return bounds.contains(q) && grip.contains(q) ? self : super.hitTest(p) }
  static func text(_ v: Double) -> String { let r = (v * 100).rounded() / 100; return r == r.rounded() ? String(Int(r)) : String(r) }
  override func mouseDown(with e: NSEvent) {
    guard isEnabled else { return }
    guard numeric, grip.contains(convert(e.locationInWindow, from: nil)), let start = Double(input.stringValue) else { window?.makeFirstResponder(input); return }
    window?.makeFirstResponder(nil)
    let x0 = e.locationInWindow.x; var v = start
    while let n = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
      let step: Double = n.modifierFlags.contains(.shift) ? 10 : 1
      v = min(max(start + Double(((n.locationInWindow.x - x0) / 2).rounded()) * step, range.lowerBound), range.upperBound); input.stringValue = Self.text(v)
      if n.type == .leftMouseUp { if v != start { scrubbed(v) } else { window?.makeFirstResponder(input) }; return } }
  }
  /// + - * / and brackets, parsed here so stray input can never crash the app.
  static func evaluate(_ s: String) -> Double? {
    let c = Array(s.replacingOccurrences(of: ",", with: ".").filter { !$0.isWhitespace && $0 != "%" }); var i = 0, depth = 0
    func atom() -> Double? {
      depth += 1; defer { depth -= 1 }; guard i < c.count, depth < 50 else { return nil }
      if c[i] == "-" { i += 1; return atom().map { -$0 } }
      if c[i] == "(" { i += 1; guard let v = sum(), i < c.count, c[i] == ")" else { return nil }; i += 1; return v }
      let s = i; while i < c.count, c[i].isNumber || c[i] == "." { i += 1 }; return Double(String(c[s..<i]))
    }
    func product() -> Double? { guard var v = atom() else { return nil }; while i < c.count, c[i] == "*" || c[i] == "/" { let m = c[i] == "*"; i += 1; guard let r = atom() else { return nil }; v = m ? v * r : v / r }; return v }
    func sum() -> Double? { guard var v = product() else { return nil }; while i < c.count, c[i] == "+" || c[i] == "-" { let p = c[i] == "+"; i += 1; guard let r = product() else { return nil }; v += p ? r : -r }; return v }
    guard let v = sum(), i == c.count, v.isFinite else { return nil }; return v
  }
  func controlTextDidBeginEditing(_ n: Notification) { begin() }
  private func begin() { if !editing { original = input.stringValue; editing = true; cancelled = false } }
  func controlTextDidEndEditing(_ n: Notification) {
    let was = editing; editing = false; guard was, !cancelled else { input.stringValue = was ? original : input.stringValue; return }
    if numeric { guard let v = Self.evaluate(input.stringValue) else { input.stringValue = original; NSSound.beep(); return }
      input.stringValue = Self.text(min(max(v, range.lowerBound), range.upperBound)) }
    if input.stringValue != original { commit(input.stringValue) }
  }
  func control(_ c: NSControl, textView t: NSTextView, doCommandBy s: Selector) -> Bool {
    if s == #selector(cancelOperation(_:)) { begin(); cancelled = true; window?.makeFirstResponder(nil); return true }
    guard numeric, s == #selector(moveUp(_:)) || s == #selector(moveDown(_:)) || s == #selector(moveUpAndModifySelection(_:)) || s == #selector(moveDownAndModifySelection(_:)), let v = Self.evaluate(t.string) else { return false }
    begin(); let up = s == #selector(moveUp(_:)) || s == #selector(moveUpAndModifySelection(_:)), big = NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false
    t.string = Self.text(min(max(v + (up ? 1 : -1) * (big ? 10 : 1), range.lowerBound), range.upperBound)); t.selectAll(nil); return true
  }
}

final class Dropdown: Control {
  var items: [String] = [] { didSet { needsDisplay = true } }
  var index = 0 { didSet { needsDisplay = true; setAccessibilityValue(items.indices.contains(index) ? items[index] : "") } }
  var pick: (Int) -> Void = { _ in }
  init(help: String) { super.init(frame: .zero); toolTip = help; setAccessibilityElement(true); setAccessibilityRole(.popUpButton); setAccessibilityLabel(help) }
  required init?(coder: NSCoder) { nil }
  override var acceptsFirstResponder: Bool { isEnabled }
  override func draw(_ r: NSRect) {
    box(pressed ? UI.raisedDown : hovering ? UI.fieldHover : UI.field, hovering ? UI.lineHover : UI.line, focus: window?.firstResponder === self)
    let st = NSMutableParagraphStyle(); st.lineBreakMode = .byTruncatingTail
    let s = NSAttributedString(string: items.indices.contains(index) ? items[index] : "", attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: UI.ink, .paragraphStyle: st]), h = s.size().height
    s.draw(in: NSRect(x: 10, y: (bounds.height - h) / 2, width: bounds.width - 34, height: h))
    if let im = symbol("chevron.down", 9, UI.dim) { im.draw(in: NSRect(x: bounds.width - 10 - im.size.width, y: (bounds.height - im.size.height) / 2, width: im.size.width, height: im.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil) }
  }
  private func show() {
    guard isEnabled, !items.isEmpty else { return }; pressed = true; defer { pressed = false; hovering = false }
    let m = NSMenu(); m.autoenablesItems = false; m.font = .systemFont(ofSize: 12); m.minimumWidth = bounds.width
    for (i, t) in items.enumerated() { let x = NSMenuItem(title: t, action: #selector(chosen), keyEquivalent: ""); x.target = self; x.tag = i; x.state = i == index ? .on : .off; m.addItem(x) }
    m.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.height + 4), in: self)
  }
  @objc private func chosen(_ i: NSMenuItem) { guard i.tag != index else { return }; index = i.tag; pick(i.tag) }
  override func mouseDown(with e: NSEvent) { show() }
  override func keyDown(with e: NSEvent) { if [36, 49, 125].contains(e.keyCode) { show() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { show(); return true }
}

/// Swatch, hex and opacity in one row.
final class ColorField: NSStackView {
  let hex = Field("", numeric: false, help: "Hex colour"), alpha = Field("", suffix: "%", range: 0...100, help: "Layer opacity"), swatch = Swatch()
  var pick: (NSColor) -> Void = { _ in }
  init() {
    super.init(frame: .zero); spacing = 6; distribution = .fill
    hex.setContentHuggingPriority(.init(1), for: .horizontal)
    for v in [swatch, hex, alpha] { addArrangedSubview(v) }
    alpha.widthAnchor.constraint(equalToConstant: 58).isActive = true
    hex.commit = { [weak self] s in guard let self else { return }
      if let c = Self.parse(s) { self.pick(c) } else { self.hex.value = self.swatch.color.map(Self.hex) ?? ""; NSSound.beep() } }
    swatch.pick = { [weak self] in self?.pick($0) }
  }
  required init?(coder: NSCoder) { nil }
  func set(_ c: NSColor?, enabled: Bool) { swatch.color = c; hex.value = c.map(Self.hex) ?? ""; swatch.isEnabled = enabled; hex.isEnabled = enabled }
  static func hex(_ c: NSColor) -> String { let s = c.usingColorSpace(.sRGB) ?? c; return String(format: "%02X%02X%02X", Int((s.redComponent * 255).rounded()), Int((s.greenComponent * 255).rounded()), Int((s.blueComponent * 255).rounded())) }
  static func parse(_ s: String) -> NSColor? {
    var h = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "")
    if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }; guard h.count == 6, let v = Int(h, radix: 16), v >= 0 else { return nil }
    return UI.c(CGFloat(v >> 16), CGFloat(v >> 8 & 255), CGFloat(v & 255))
  }
}
final class Swatch: Control {
  var color: NSColor? { didSet { needsDisplay = true } }
  var pick: (NSColor) -> Void = { _ in }
  private var timer: Timer?
  init() { super.init(frame: .zero); toolTip = "Choose a colour"; setAccessibilityElement(true); setAccessibilityRole(.colorWell); setAccessibilityLabel("Fill colour") }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: UI.height, height: UI.height) }
  override func draw(_ r: NSRect) {
    box(UI.field, hovering ? UI.lineHover : UI.line, focus: false)
    let q = bounds.insetBy(dx: 5, dy: 5), p = NSBezierPath(roundedRect: q, xRadius: 3, yRadius: 3)
    if let c = color { c.setFill(); p.fill(); NSColor.white.withAlphaComponent(0.18).setStroke(); p.stroke() }
    else { UI.faint.setStroke(); let l = NSBezierPath(); l.move(to: NSPoint(x: q.minX + 2, y: q.maxY - 2)); l.line(to: NSPoint(x: q.maxX - 2, y: q.minY + 2)); l.lineWidth = 1.5; l.stroke() }
  }
  override func mouseDown(with e: NSEvent) {
    guard isEnabled else { return }; let p = NSColorPanel.shared; p.showsAlpha = false; p.setTarget(nil); p.color = color ?? .white; p.setTarget(self); p.setAction(#selector(changed)); p.orderFront(nil)
  }
  /// Waits until dragging in the picker settles, so one drag is one undo step.
  @objc private func changed(_ p: NSColorPanel) { let c = p.color; color = c; timer?.invalidate(); timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: false) { [weak self] _ in self?.pick(c) } }
}

/// Titled inspector group with a hairline above.
final class Group: NSStackView {
  init(_ title: String, _ rows: [NSView], accessory: NSView? = nil) {
    super.init(frame: .zero); orientation = .vertical; alignment = .leading; spacing = 8; edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 14, right: 12)
    let t = NSTextField(labelWithString: title); t.font = .systemFont(ofSize: 11, weight: .semibold); t.textColor = UI.ink
    let head = NSStackView(views: [t, NSView()] + (accessory.map { [$0] } ?? [])); head.heightAnchor.constraint(equalToConstant: 24).isActive = true
    for v in [head] + rows { addArrangedSubview(v); v.widthAnchor.constraint(equalTo: widthAnchor, constant: -24).isActive = true }
  }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) { UI.line.setFill(); NSRect(x: 0, y: isFlipped ? 0 : bounds.height - 1, width: bounds.width, height: 1).fill() }
  static func pair(_ a: NSView, _ b: NSView) -> NSStackView { let s = NSStackView(views: [a, b]); s.distribution = .fillEqually; s.spacing = 8; return s }
}

/// Rounded selection and hover for layer rows.
final class LayerRow: NSTableRowView {
  private var hover = false { didSet { needsDisplay = true; eye?.isHidden = !(hover || forced) } }
  weak var eye: NSView?
  var forced = false { didSet { eye?.isHidden = !(hover || forced) } }
  override func updateTrackingAreas() { trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)); super.updateTrackingAreas() }
  override func mouseEntered(with e: NSEvent) { hover = true }
  override func mouseExited(with e: NSEvent) { hover = false }
  override func drawBackground(in r: NSRect) {
    guard hover || isSelected else { return }
    (isSelected ? UI.accent.withAlphaComponent(isEmphasized ? 0.26 : 0.16) : UI.raised.withAlphaComponent(0.6)).setFill()
    NSBezierPath(roundedRect: bounds.insetBy(dx: 4, dy: 1), xRadius: 5, yRadius: 5).fill()
  }
  override func drawSelection(in r: NSRect) {}
  override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
}

/// Slim scroller without a track.
final class SlimScroller: NSScroller {
  override class func scrollerWidth(for c: NSControl.ControlSize, scrollerStyle: NSScroller.Style) -> CGFloat { 10 }
  override class var isCompatibleWithOverlayScrollers: Bool { true }
  override func draw(_ r: NSRect) { drawKnob() }
  override func drawKnob() {
    let k = rect(for: .knob); guard k.height > 0, knobProportion < 1 else { return }
    UI.lineHover.setFill(); NSBezierPath(roundedRect: NSRect(x: bounds.width - 7, y: k.minY + 2, width: 4, height: max(k.height - 4, 12)), xRadius: 2, yRadius: 2).fill()
  }
}
