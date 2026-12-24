import AppKit

/// Shared hover, press, focus, disabled, tooltip and keyboard handling.
class Control: NSControl {
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  var hovering = false { didSet { if hovering != oldValue { needsDisplay = true } } }
  var pressed = false { didSet { if pressed != oldValue { needsDisplay = true } } }
  /// Draws the focus ring without real focus. Used by the gallery.
  var showsFocus = false { didSet { needsDisplay = true } }
  var focused: Bool { showsFocus || window?.firstResponder === self }
  private var tip: String?
  weak var openMenu: MenuList?
  override var toolTip: String? { get { tip } set { tip = newValue; setAccessibilityHelp(newValue) } }
  override var isEnabled: Bool { didSet { alphaValue = isEnabled ? 1 : 0.5; if !isEnabled { hovering = false }; needsDisplay = true } }
  override var isFlipped: Bool { true }
  override var mouseDownCanMoveWindow: Bool { false }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: UI.height) }
  /// Clicks do not take keyboard focus away from the canvas; Tab does reach every control.
  var takesFocus: Bool { isEnabled && NSApp.currentEvent?.type != .leftMouseDown }
  /// Off unless a control says it can be used from the keyboard. AppKit's own answer is yes for every control.
  override var acceptsFirstResponder: Bool { false }
  override var canBecomeKeyView: Bool { isEnabled && acceptsFirstResponder && window != nil && !isHiddenOrHasHiddenAncestor }
  override func updateTrackingAreas() {
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self)); super.updateTrackingAreas()
  }
  override func mouseEntered(with e: NSEvent) { hovering = isEnabled; Tooltip.schedule(tip, for: bounds, in: self) }
  override func mouseExited(with e: NSEvent) { hovering = false; Tooltip.hide() }
  override func mouseDragged(with e: NSEvent) { openMenu?.track(NSEvent.mouseLocation, release: false) }
  override func mouseUp(with e: NSEvent) { openMenu?.track(NSEvent.mouseLocation, release: true) }
  override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { hovering = false; pressed = false } }
  override func becomeFirstResponder() -> Bool { needsDisplay = true; return super.becomeFirstResponder() }
  override func resignFirstResponder() -> Bool { needsDisplay = true; return super.resignFirstResponder() }
  override var focusRingType: NSFocusRingType { get { .none } set {} }
  /// Commits a field that is still being typed in, before another control acts.
  func settle() { if let t = window?.firstResponder as? NSTextView, t.isFieldEditor { window?.makeFirstResponder(nil) } }
  /// Follows the pointer until release. True if it was released inside `area`.
  func press(in area: NSRect, _ inside: (Bool) -> Void) -> Bool {
    inside(true)
    while let n = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
      let i = area.contains(convert(n.locationInWindow, from: nil)); inside(i); if n.type == .leftMouseUp { inside(false); return i } }
    inside(false); return false
  }
  func shape(_ inset: CGFloat = 0.5, _ r: CGFloat = UI.radius) -> NSBezierPath { NSBezierPath(roundedRect: bounds.insetBy(dx: inset, dy: inset), xRadius: r - inset + 0.5, yRadius: r - inset + 0.5) }
  func ring(_ r: CGFloat = UI.radius) {
    let soft = shape(2.5, r); soft.lineWidth = 2; UI.tint.setStroke(); soft.stroke()
    let p = shape(0.75, r); p.lineWidth = 1.5; UI.accent.setStroke(); p.stroke() }
  func box(_ fill: NSColor, _ stroke: NSColor?, focus: Bool, radius: CGFloat = UI.radius) {
    let p = shape(0.5, radius); fill.setFill(); p.fill()
    if focus { ring(radius) } else if let s = stroke { s.setStroke(); p.lineWidth = 1; p.stroke() }
  }
  /// Slightly lit from above, with a firmer lower edge.
  func raised(_ fill: NSColor, edge: NSColor, focus: Bool, radius: CGFloat = UI.radius, flat: Bool = false) {
    let p = shape(0.5, radius), dark = effectiveAppearance.isDark; fill.setFill(); p.fill()
    if !flat { NSGraphicsContext.saveGraphicsState(); p.addClip()
      NSGradient(starting: NSColor.white.withAlphaComponent(dark ? 0.07 : 0.5), ending: NSColor.white.withAlphaComponent(0))?.draw(in: bounds, angle: 90)
      NSColor.black.withAlphaComponent(dark ? 0.22 : 0.07).setFill(); NSRect(x: 0, y: bounds.height - 2, width: bounds.width, height: 1).fill(); NSGraphicsContext.restoreGraphicsState() }
    if focus { ring(radius) } else { edge.setStroke(); p.lineWidth = 1; p.stroke() }
  }
  /// The main action: its own green, brighter at the top, never greyed by white laid over it.
  func solid(_ fill: NSColor, inset: CGFloat = 0.5, radius: CGFloat = UI.radius, flat: Bool = false) {
    let p = shape(inset, radius), dark = effectiveAppearance.isDark; fill.setFill(); p.fill(); guard !flat else { return }
    NSGraphicsContext.saveGraphicsState(); p.addClip()
    if let f = fill.usingColorSpace(.sRGB), let top = f.blended(withFraction: dark ? 0.16 : 0.2, of: dark ? .white : UI.c(58, 170, 134)) { NSGradient(starting: top, ending: f)?.draw(in: bounds, angle: 90) }
    NSColor.white.withAlphaComponent(dark ? 0.3 : 0.16).setFill(); NSRect(x: 0, y: inset, width: bounds.width, height: 1).fill()
    NSColor.black.withAlphaComponent(0.2).setFill(); NSRect(x: 0, y: bounds.height - inset - 1, width: bounds.width, height: 1).fill(); NSGraphicsContext.restoreGraphicsState()
  }
  func symbol(_ name: String, _ size: CGFloat, _ color: NSColor) -> NSImage? { UI.symbol(name, size, color) }
  func write(_ s: String, _ font: NSFont, _ color: NSColor, in r: NSRect, _ align: NSTextAlignment = .left) {
    let st = NSMutableParagraphStyle(); st.lineBreakMode = .byTruncatingTail; st.alignment = align
    let t = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: st]), h = ceil(t.size().height); t.draw(in: NSRect(x: r.minX, y: ((r.midY - h / 2) * 2).rounded() / 2, width: r.width, height: h))
  }
  func width(_ s: String, _ font: NSFont) -> CGFloat { ceil(NSAttributedString(string: s, attributes: [.font: font]).size().width) }
}

final class Button: Control {
  enum Style { case primary, secondary, ghost }
  enum Size { case regular, compact }
  var title: String { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
  var icon: String? { didSet { needsDisplay = true } }
  let style: Style, size: Size; private let run: () -> Void
  /// The active tool, or the on state of a toggle.
  var chosen = false { didSet { needsDisplay = true; if toggles { setAccessibilityValue(chosen ? 1 : 0) } } }
  /// Flips `chosen` on each press, before `run`.
  var toggles = false { didSet { setAccessibilityRole(toggles ? .checkBox : .button); setAccessibilitySubrole(toggles ? .toggle : nil); setAccessibilityValue(toggles ? (chosen ? 1 : 0) : nil) } }
  var isOn = true { didSet { needsDisplay = true } }   // ghost icons dim when off
  init(_ title: String, icon: String? = nil, _ style: Style = .secondary, size: Size = .regular, help: String? = nil, run: @escaping () -> Void) {
    self.title = title; self.icon = icon; self.style = style; self.size = size; self.run = run; super.init(frame: .zero)
    toolTip = help; setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(title.isEmpty ? help.map { Tooltip.split($0).0 } : title)
    setContentHuggingPriority(.defaultHigh, for: .horizontal)
  }
  required init?(coder: NSCoder) { nil }
  private var tall: CGFloat { size == .regular ? UI.height : UI.compact }
  private var font2: NSFont { .systemFont(ofSize: size == .regular ? 12 : 11, weight: .medium) }
  private var pad: CGFloat { size == .regular ? 12 : 8 }
  override var intrinsicContentSize: NSSize { title.isEmpty ? NSSize(width: tall, height: tall) : NSSize(width: width(title, font2) + pad * 2 + (icon == nil ? 0 : size == .regular ? 20 : 17), height: tall) }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) {
    let rad: CGFloat = size == .regular ? UI.radius : 5, on = chosen && style != .primary
    switch style {
    case .primary:
      let fill = pressed ? UI.accentDown : hovering ? UI.accentHover : UI.accent
      solid(fill, inset: focused ? 3 : 0.5, radius: rad, flat: pressed)
      if focused { let o = shape(0.75, rad); o.lineWidth = 1.5; UI.accent.setStroke(); o.stroke() }
    case .secondary: if on { box(pressed || hovering ? UI.tintDown : UI.tint, UI.accent.withAlphaComponent(0.5), focus: focused, radius: rad) }
      else { raised(pressed ? UI.raisedDown : hovering ? UI.raisedHover : UI.raised, edge: hovering || pressed ? UI.lineHover : UI.line, focus: focused, radius: rad, flat: pressed) }
    case .ghost: if on { box(pressed || hovering ? UI.tintDown : UI.tint, nil, focus: focused, radius: rad) } else if hovering || pressed || focused { box(pressed ? UI.raisedDown : hovering ? UI.raisedHover : .clear, nil, focus: focused, radius: rad) } }
    let c = style == .primary ? UI.onAccent : on ? UI.accent : isOn || hovering ? UI.ink : UI.faint
    let im = icon.flatMap { symbol($0, size == .regular ? 13 : 11, c) }
    if title.isEmpty { im?.paint(in: bounds); return }
    let iw = im == nil ? 0 : size == .regular ? 14 : 12 as CGFloat, gap: CGFloat = im == nil ? 0 : size == .regular ? 6 : 5, tw = min(width(title, font2), bounds.width - iw - gap - 8)
    let x = ((bounds.width - iw - gap - tw) / 2).rounded(); im?.paint(in: NSRect(x: x, y: 0, width: iw, height: bounds.height))
    write(title, font2, style == .primary ? UI.onAccent : on ? UI.accent : UI.ink, in: NSRect(x: x + iw + gap, y: 0, width: tw + 1, height: bounds.height))
  }
  private func fire() { if toggles { chosen.toggle() }; run() }
  override func mouseDown(with e: NSEvent) { guard isEnabled else { return }; settle(); if press(in: bounds, { pressed = $0 }) { fire() } }
  override func keyDown(with e: NSEvent) { if [36, 49, 76].contains(e.keyCode), isEnabled { fire() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { guard isEnabled else { return false }; fire(); return true }
}

/// A main action with a menu of related ones. Return or Space runs it, Down opens the menu.
final class SplitButton: Control {
  private enum Zone { case main, more }
  let title: String, icon: String?, style: Button.Style; private let run: () -> Void
  /// Built each time the menu opens.
  var entries: () -> [MenuEntry]
  private var zone: Zone? { didSet { needsDisplay = true } }; private var open = false { didSet { needsDisplay = true } }
  private let more: CGFloat = 24, font2 = NSFont.systemFont(ofSize: 12, weight: .medium), help: String?
  init(_ title: String, icon: String? = nil, _ style: Button.Style = .secondary, help: String? = nil, entries: @escaping () -> [MenuEntry], run: @escaping () -> Void) {
    self.title = title; self.icon = icon; self.style = style; self.run = run; self.entries = entries; self.help = help; super.init(frame: .zero)
    toolTip = help; setAccessibilityElement(true); setAccessibilityRole(.menuButton); setAccessibilityLabel(title.isEmpty ? help : title); setContentHuggingPriority(.defaultHigh, for: .horizontal)
  }
  required init?(coder: NSCoder) { nil }
  private var mainRect: NSRect { NSRect(x: 0, y: 0, width: bounds.width - more, height: bounds.height) }
  private var moreRect: NSRect { NSRect(x: bounds.width - more, y: 0, width: more, height: bounds.height) }
  override var intrinsicContentSize: NSSize { NSSize(width: (title.isEmpty ? 30 : width(title, font2) + 22 + (icon == nil ? 0 : 20)) + more, height: UI.height) }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) {
    let main = style == .primary, ink = main ? UI.onAccent : UI.ink
    if main { solid(UI.accent, inset: focused ? 3 : 0.5); if focused { let o = shape(0.75); o.lineWidth = 1.5; UI.accent.setStroke(); o.stroke() } }
    else { raised(UI.raised, edge: hovering ? UI.lineHover : UI.line, focus: focused) }
    let lit: Zone? = zone ?? (hovering ? .main : nil), down = pressed || open
    if let z = open ? .more : lit {     // the part under the pointer, lit the same way as a whole button
      NSGraphicsContext.saveGraphicsState(); NSBezierPath(rect: z == .main ? mainRect : moreRect).addClip()
      if main { solid(down ? UI.accentDown : UI.accentHover, inset: focused ? 3 : 0.5, flat: down) } else { shape(focused ? 3 : 1).addClip(); (down ? UI.raisedDown : UI.raisedHover).setFill(); bounds.fill() }
      NSGraphicsContext.restoreGraphicsState() }
    (main ? UI.onAccent.withAlphaComponent(0.3) : UI.lineHover).setFill(); NSRect(x: bounds.width - more, y: 7, width: 1, height: bounds.height - 14).fill()
    let im = icon.flatMap { symbol($0, 13, ink) }
    if title.isEmpty { im?.paint(in: mainRect) } else { var x: CGFloat = 11; if let im { im.paint(in: NSRect(x: x, y: 0, width: 14, height: bounds.height)); x += 20 }; write(title, font2, ink, in: NSRect(x: x, y: 0, width: mainRect.width - x - 4, height: bounds.height)) }
    symbol("chevron.down", 9, ink)?.paint(in: moreRect.offsetBy(dx: 0.5, dy: 0.5))
  }
  private func zone(_ e: NSEvent) -> Zone { moreRect.contains(convert(e.locationInWindow, from: nil)) ? .more : .main }
  override func mouseEntered(with e: NSEvent) { hovering = isEnabled; mouseMoved(with: e) }
  override func mouseMoved(with e: NSEvent) { guard isEnabled else { return }; let z = zone(e); if z != zone { zone = z; Tooltip.schedule(z == .main ? help : "More options", for: z == .main ? mainRect : moreRect, in: self) } }
  override func mouseExited(with e: NSEvent) { zone = nil; super.mouseExited(with: e) }
  private func show() { guard isEnabled else { return }; open = true; openMenu = MenuList.show(entries(), from: bounds, in: self) { [weak self] in self?.open = false; self?.zone = nil } }
  override func mouseDown(with e: NSEvent) {
    guard isEnabled else { return }; settle(); zone = zone(e)
    if zone == .more { show() } else if press(in: mainRect, { pressed = $0 }) { run() } }
  override func keyDown(with e: NSEvent) { if [36, 49, 76].contains(e.keyCode) { run() } else if e.keyCode == 125 { show() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { guard isEnabled else { return false }; run(); return true }
  override func accessibilityPerformShowMenu() -> Bool { show(); return isEnabled }
}

/// One choice out of a few. Arrow keys move the choice. `index` is nil when the selection is mixed.
final class Segmented: Control {
  struct Item { var title = "", icon: String?, help: String
    init(_ title: String, help: String? = nil) { self.title = title; self.help = help ?? title }
    init(icon: String, help: String) { self.icon = icon; self.help = help } }
  let items: [Item]
  var index: Int? { didSet { needsDisplay = true; setAccessibilityValue(index.map { items[$0].help } ?? "Mixed") } }
  var pick: (Int) -> Void = { _ in }
  var hot: Int? { didSet { if hot != oldValue { needsDisplay = true } } }
  private let font2 = NSFont.systemFont(ofSize: 11.5, weight: .medium)
  init(_ items: [Item], index: Int? = 0, help: String) {
    self.items = items; self.index = index; super.init(frame: .zero); toolTip = help
    setAccessibilityElement(true); setAccessibilityRole(.radioGroup); setAccessibilityLabel(help); setAccessibilityValue(index.map { items[$0].help } ?? "Mixed")
  }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: CGFloat(items.count) * (items.map { $0.icon == nil ? width($0.title, font2) + 20 : 32 }.max() ?? 0) + 4, height: UI.height) }
  override var acceptsFirstResponder: Bool { takesFocus }
  private lazy var needs = items.map { $0.icon == nil ? width($0.title, font2) : 14 }
  /// Equal parts, unless a word would touch its edges: then every part gets the same space around its word.
  func rect(_ i: Int) -> NSRect {
    let all = bounds.width - 4, w = all / CGFloat(max(items.count, 1)), h = bounds.height - 4
    guard let most = needs.max(), most + 14 > w else { return NSRect(x: 2 + CGFloat(i) * w, y: 2, width: w, height: h) }
    let spare = max(0, all - needs.reduce(0, +)) / CGFloat(items.count), x = needs[..<i].reduce(0) { $0 + $1 + spare }
    return NSRect(x: 2 + x, y: 2, width: needs[i] + spare, height: h) }
  private func at(_ e: NSEvent) -> Int? { let p = convert(e.locationInWindow, from: nil); return bounds.contains(p) ? items.indices.first { p.x < rect($0).maxX } ?? items.count - 1 : nil }
  override func draw(_ r: NSRect) {
    box(UI.field, UI.line, focus: false); defer { if focused { ring() } }
    for (i, x) in items.enumerated() {
      let q = rect(i).insetBy(dx: 0.5, dy: 0.5), p = NSBezierPath(roundedRect: q, xRadius: 4.5, yRadius: 4.5)
      if i == index {
        NSGraphicsContext.saveGraphicsState(); let t = NSAffineTransform(); t.translateX(by: 0, yBy: isFlipped ? 0.75 : -0.75); t.concat(); NSColor.black.withAlphaComponent(0.1).setFill(); p.fill(); NSGraphicsContext.restoreGraphicsState(); UI.thumb.setFill(); p.fill()
        UI.popoverEdge.setStroke(); p.lineWidth = 0.5; p.stroke()
      } else if i == hot { (pressed ? UI.raisedDown : UI.raisedHover).setFill(); p.fill() }
      else if i > 0, i != hot, i - 1 != index, i - 1 != hot { UI.line.setFill(); NSRect(x: q.minX - 0.5, y: 8, width: 1, height: bounds.height - 16).fill() }
      let c = i == index || i == hot ? UI.ink : UI.dim
      if let n = x.icon { symbol(n, 12, c)?.paint(in: rect(i)) } else { write(x.title, font2, c, in: rect(i), .center) }
    }
  }
  override func mouseEntered(with e: NSEvent) { mouseMoved(with: e) }
  override func mouseMoved(with e: NSEvent) { guard isEnabled else { return }; let h = at(e); if h != hot { hot = h; if let h { Tooltip.schedule(items[h].help, for: rect(h), in: self) } } }
  override func mouseExited(with e: NSEvent) { hot = nil; Tooltip.hide() }
  private func choose(_ i: Int) { guard isEnabled, i != index else { return }; index = i; pick(i) }
  override func mouseDown(with e: NSEvent) { guard isEnabled, let i = at(e) else { return }; settle(); if press(in: rect(i), { pressed = $0 }) { choose(i) } }
  override func keyDown(with e: NSEvent) {
    switch e.keyCode { case 123: choose(max((index ?? 1) - 1, 0)); case 124: choose(min((index ?? -1) + 1, items.count - 1)); default: super.keyDown(with: e) } }
  override func accessibilityChildren() -> [Any]? { items.indices.map { i in Part(self, .radioButton, items[i].help, value: i == index ? 1 : 0, on: isEnabled, { [weak self] in self?.rect(i) ?? .zero }) { [weak self] in self?.choose(i) } } }
}

/// On and off switch with its label. `isOn` is nil when the selection is mixed.
final class Toggle: Control {
  let title: String; var changed: (Bool) -> Void = { _ in }
  var isOn: Bool? { didSet { needsDisplay = true; setAccessibilityValue(isOn == nil ? 2 : isOn! ? 1 : 0) } }
  init(_ title: String, isOn: Bool? = false, help: String? = nil) { self.title = title; self.isOn = isOn; super.init(frame: .zero); toolTip = help; setAccessibilityElement(true); setAccessibilityRole(.checkBox); setAccessibilitySubrole(.switch); setAccessibilityLabel(title.isEmpty ? help : title); setAccessibilityValue(isOn == nil ? 2 : isOn! ? 1 : 0) }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: 30 + (title.isEmpty ? 6 : 14 + width(title, .systemFont(ofSize: 12))), height: UI.height) }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) {
    // The switch ends where fields end, so a column of them lines up; the label takes the rest. The focus ring needs 3 pt of its own.
    let q = NSRect(x: bounds.width - (focused ? 33 : 30), y: (bounds.height - 18) / 2, width: 30, height: 18), p = NSBezierPath(roundedRect: q.insetBy(dx: 0.5, dy: 0.5), xRadius: 8.5, yRadius: 8.5), on = isOn == true
    if !title.isEmpty { write(title, .systemFont(ofSize: 12), UI.ink, in: NSRect(x: 0, y: 0, width: q.minX - 8, height: bounds.height)) }
    (on ? (pressed ? UI.accentDown : hovering ? UI.accentHover : UI.accent) : (pressed ? UI.trackDown : hovering ? UI.trackHover : UI.track)).setFill(); p.fill()
    if focused { let f = NSBezierPath(roundedRect: q.insetBy(dx: -2.25, dy: -2.25), xRadius: 11, yRadius: 11); f.lineWidth = 1.5; UI.accent.setStroke(); f.stroke() }
    if isOn == nil { UI.knob.setFill(); NSBezierPath(roundedRect: NSRect(x: q.midX - 5, y: q.midY - 1, width: 10, height: 2), xRadius: 1, yRadius: 1).fill(); return }
    let k = NSBezierPath(ovalIn: NSRect(x: on ? q.maxX - 15.5 : q.minX + 2.5, y: q.minY + 2.5, width: 13, height: 13))
    NSGraphicsContext.saveGraphicsState(); let s = NSShadow(); s.shadowBlurRadius = 2; s.shadowOffset = NSSize(width: 0, height: -1); s.shadowColor = NSColor.black.withAlphaComponent(0.25); s.set(); (on ? UI.onAccent : UI.knob).setFill(); k.fill(); NSGraphicsContext.restoreGraphicsState()
  }
  private func flip() { let v = !(isOn ?? false); isOn = v; changed(v) }
  override func mouseDown(with e: NSEvent) { guard isEnabled else { return }; settle(); if press(in: bounds, { pressed = $0 }) { flip() } }
  override func keyDown(with e: NSEvent) { if [36, 49].contains(e.keyCode), isEnabled { flip() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { guard isEnabled else { return false }; flip(); return true }
}

/// The text inside a Field. Reports focus as soon as it arrives and selects everything on the first click.
private final class Input: NSTextField {
  var gained: () -> Void = {}
  override func becomeFirstResponder() -> Bool { let ok = super.becomeFirstResponder(); if ok { gained() }; return ok }
  /// Only the first click lands here, later ones go to the editor. The window may have given it the keyboard already.
  override func mouseDown(with e: NSEvent) { guard isEnabled else { return super.mouseDown(with: e) }; if currentEditor() == nil { window?.makeFirstResponder(self) }; currentEditor()?.selectAll(nil) }
  /// Before anything is typed, a right click means the field, not its text.
  override func rightMouseDown(with e: NSEvent) { if currentEditor() == nil, let f = superview as? Field, f.variable != nil { f.rightMouseDown(with: e) } else { super.rightMouseDown(with: e) } }
}

/// Text or number input with its label or icon inside. Drag the label to scrub, arrows to step, sums are evaluated.
final class Field: Control, NSTextFieldDelegate {
  let caption: String, icon: String?, numeric: Bool, suffix: String, range: ClosedRange<Double>
  var commit: (String) -> Void = { _ in }, scrubbed: (Double) -> Void = { _ in }
  /// Called for each step while the label is dragged. `scrubbed` still follows once, on release.
  var scrubbing: ((Double) -> Void)?
  var typed: ((String) -> Void)?
  /// Changes each of several different numbers in the same way.
  var each: ((@escaping (Double) -> Double) -> Void)?
  var placeholder = "" { didSet { hint() } }
  /// Takes what is typed before it is read as a number. True when it was something else, like "Auto" or "8, 16".
  var special: ((String) -> Bool)?
  /// A quiet word at the end, such as how a size comes about.
  var aside: String? { didSet { if aside != oldValue { needsDisplay = true } } }
  /// The selected layers differ. Shows "Mixed"; leaving it untouched changes nothing.
  var isMixed = false { didSet { if isMixed, !editing { input.stringValue = "" }; hint() } }
  /// Presets behind a small arrow at the end of the field.
  var options: (() -> [MenuEntry])? { didSet { room(); needsDisplay = true } }
  /// Which numbers of a layer this shows, see `Bound`, and the variable behind them. nil where none can be used.
  var codes: [Int] = [], plainHelp: String?
  var variable: FieldVariable? { didSet {
    if plainHelp == nil { plainHelp = toolTip }; let h = variable?.name.map { "\(plainHelp ?? ""). Follows \($0)" } ?? plainHelp; if h != toolTip { toolTip = h }; room(); needsDisplay = true } }
  override var hovering: Bool { didSet { if hovering != oldValue, variable != nil { room() } } }
  private var tailed: Bool { options != nil || variable?.name != nil || variable != nil && (hovering || open) && isEnabled }
  private func room() { let w: CGFloat = tailed ? -22 : -8; if tail.constant != w { tail.constant = w } }
  override func rightMouseDown(with e: NSEvent) { if variable != nil, isEnabled { show() } else { super.rightMouseDown(with: e) } }
  override func accessibilityPerformShowMenu() -> Bool { show(); return isEnabled }
  /// Gets the keyboard after Return or Escape. Set it to the canvas so shortcuts keep working.
  static weak var returnFocus: NSView?
  /// The keyboard goes to the text inside, never to the box around it.
  override var acceptsFirstResponder: Bool { false }
  override var focused: Bool { showsFocus || editing }
  func controlTextDidChange(_ n: Notification) { typed?(input.stringValue) }
  private let input = Input(), tag2: NSTextField, unit: NSTextField; private var tail: NSLayoutConstraint!
  private var editing = false { didSet { needsDisplay = true } }; private var open = false { didSet { needsDisplay = true } }
  private var original = "", cancelled = false, stepped = false
  var value: String { get { input.stringValue } set { if !editing { isMixed = false; input.stringValue = newValue } } }
  init(_ caption: String = "", icon: String? = nil, numeric: Bool = true, suffix: String = "", range: ClosedRange<Double> = -1e6...1e6, help: String) {
    self.caption = caption; self.icon = icon; self.numeric = numeric; self.suffix = suffix; self.range = range
    tag2 = NSTextField(labelWithString: icon == nil ? caption : ""); unit = NSTextField(labelWithString: suffix); super.init(frame: .zero)
    toolTip = help; tag2.textColor = UI.dim; unit.textColor = UI.dim; tag2.font = UI.font(11, .medium); unit.font = UI.font(11)
    input.isBordered = false; input.drawsBackground = false; input.focusRingType = .none; input.font = UI.font(); input.textColor = UI.ink; input.delegate = self
    input.cell?.isScrollable = true; input.cell?.wraps = false; input.setAccessibilityLabel(help); input.cell?.setAccessibilityLabel(help); input.gained = { [weak self] in self?.begin() }
    for v in [tag2, input, unit] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v); v.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true }
    tail = unit.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8)
    NSLayoutConstraint.activate([tag2.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8), tag2.widthAnchor.constraint(equalToConstant: leads ? max(16, icon == nil ? ceil(tag2.intrinsicContentSize.width) : 0) : 0),
      input.leadingAnchor.constraint(equalTo: tag2.trailingAnchor, constant: leads ? 2 : 0), input.trailingAnchor.constraint(equalTo: unit.leadingAnchor, constant: suffix.isEmpty ? 0 : -2), tail])
    unit.setContentHuggingPriority(.required, for: .horizontal); unit.setContentCompressionResistancePriority(.required, for: .horizontal); input.setContentCompressionResistancePriority(.init(1), for: .horizontal)
  }
  required init?(coder: NSCoder) { nil }
  private var leads: Bool { !caption.isEmpty || icon != nil }
  private func hint() { let s = isMixed ? "Mixed" : placeholder; input.placeholderAttributedString = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: UI.dim]); unit.stringValue = isMixed ? "" : suffix; input.setAccessibilityPlaceholderValue(s) }
  override var isEnabled: Bool { didSet { input.isEnabled = isEnabled; input.isEditable = isEnabled; window?.invalidateCursorRects(for: self) } }
  override func draw(_ r: NSRect) {
    let live = editing || showsFocus
    box(pressed ? UI.fieldDown : live ? UI.pair(UI.popover, UI.field) : hovering ? UI.fieldHover : UI.field, hovering || pressed ? UI.lineHover : UI.line, focus: live)
    if let n = icon { symbol(n, 12, pressed ? UI.accent : UI.dim)?.paint(in: NSRect(x: 7, y: 0, width: 16, height: bounds.height)) }
    if options != nil { if open || (hovering && isEnabled) { (open ? UI.raisedDown : UI.raisedHover).setFill(); NSBezierPath(roundedRect: arrow.insetBy(dx: 2, dy: 4), xRadius: 4, yRadius: 4).fill() }; symbol("chevron.down", 9, UI.dim)?.paint(in: arrow) }
    else if tailed { if open || hovering { (open ? UI.raisedDown : UI.raisedHover).setFill(); NSBezierPath(roundedRect: arrow.insetBy(dx: 2, dy: 4), xRadius: 4, yRadius: 4).fill() }; symbol(variable?.name == nil ? "hexagon" : "hexagon.fill", 10, variable?.name == nil ? UI.dim : UI.accent)?.paint(in: arrow) }
    // The name of the variable stands after the number, as far as there is room.
    if !editing, let n = variable?.name { let x = input.frame.minX + width(input.stringValue, UI.font()) + 8, end = bounds.width - 24 - (suffix.isEmpty ? 0 : 14); if end - x > 16 { write(FieldVariable.short(n), UI.font(11), UI.accent, in: NSRect(x: x, y: 0, width: end - x, height: bounds.height), .right) } }
    else if !editing, let n = aside { let x = input.frame.minX + width(input.stringValue, UI.font()) + 6, end = bounds.width - (tailed ? 24 : 8); if end - x > 14 { write(n, UI.font(11), UI.dim, in: NSRect(x: x, y: 0, width: end - x, height: bounds.height), .right) } }
  }
  /// The whole label can be dragged, however long its word is.
  private lazy var lead: CGFloat = numeric && leads ? 8 + max(16, icon == nil ? ceil(tag2.intrinsicContentSize.width) : 0) : 0
  private var grip: NSRect { NSRect(x: 0, y: 0, width: lead, height: bounds.height) }
  private var arrow: NSRect { NSRect(x: bounds.width - 22, y: 0, width: tailed ? 20 : 0, height: bounds.height) }
  override func resetCursorRects() { if isEnabled, numeric { addCursorRect(grip, cursor: .resizeLeftRight) }; if options != nil { addCursorRect(arrow, cursor: .arrow) } }
  override func hitTest(_ p: NSPoint) -> NSView? { let q = convert(p, from: superview); return bounds.contains(q) && (grip.contains(q) || arrow.contains(q)) ? self : super.hitTest(p) }
  static func text(_ v: Double) -> String { let r = (v * 100).rounded() / 100; return r == r.rounded() && abs(r) < 1e15 ? String(Int(r)) : String(r) }
  private func clamp(_ v: Double) -> Double { min(max(v, range.lowerBound), range.upperBound) }
  private func show() { guard isEnabled, options != nil || variable != nil else { return }; if editing { window?.makeFirstResponder(nil) }
    if options == nil, let v = variable, v.name == nil { v.choose(self); return }
    let more = variable?.entries { [weak self] in self } ?? []; open = true; openMenu = MenuList.show((options.map { $0() + (more.isEmpty ? [] : [.separator]) } ?? []) + more, from: bounds, in: self) { [weak self] in self?.open = false } }
  override func mouseDown(with e: NSEvent) {
    guard isEnabled else { return }
    let p = convert(e.locationInWindow, from: nil); if arrow.contains(p) { show(); return }
    if grip.contains(p), editing { window?.makeFirstResponder(nil) }
    guard numeric, grip.contains(p), let start = Double(input.stringValue) else { window?.makeFirstResponder(input); return }
    window?.makeFirstResponder(nil); pressed = true; defer { pressed = false }
    let x0 = e.locationInWindow.x; var v = start, moved = false
    while let n = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp, .keyDown]) {
      if n.type == .keyDown { if n.keyCode == 53 { input.stringValue = Self.text(start); if moved { scrubbing?(start) }; return }; continue }     // Escape puts it back
      NSCursor.resizeLeftRight.set(); let step: Double = n.modifierFlags.contains(.shift) ? Prefs.step : 1
      let was = v; v = clamp(start + Double(((n.locationInWindow.x - x0) / 2).rounded()) * step); input.stringValue = Self.text(v); if v != was { moved = true; scrubbing?(v) }
      if n.type == .leftMouseUp { if v != start { scrubbed(v) } else if !moved { window?.makeFirstResponder(input) }; return } }
  }
  override func mouseUp(with e: NSEvent) { if open { super.mouseUp(with: e) } }
  /// What people type or paste around a number: 1,440 or 24 px or 3 × 8.
  private static func plain(_ s: String) -> String {
    var t = s.lowercased().filter { !$0.isWhitespace }
    if t.range(of: "^-?[1-9][0-9]{0,2}(,[0-9]{3})+(\\.[0-9]+)?$", options: .regularExpression) != nil { t = t.replacingOccurrences(of: ",", with: "") }
    for (a, b) in [("px", ""), ("pt", ""), ("ms", ""), ("%", ""), ("°", ""), ("×", "*"), ("x", "*"), ("÷", "/"), ("−", "-"), (",", ".")] { t = t.replacingOccurrences(of: a, with: b) }
    return t }
  /// + - * / and brackets, parsed here so stray input can never crash the app.
  static func evaluate(_ s: String) -> Double? {
    let c = Array(plain(s)); var i = 0, depth = 0
    func atom() -> Double? {
      depth += 1; defer { depth -= 1 }; guard i < c.count, depth < 50 else { return nil }
      if c[i] == "-" { i += 1; return atom().map { -$0 } }; if c[i] == "+" { i += 1; return atom() }
      if c[i] == "(" { i += 1; guard let v = sum(), i < c.count, c[i] == ")" else { return nil }; i += 1; return v }
      let s = i; while i < c.count, c[i].isNumber || c[i] == "." { i += 1 }; return Double(String(c[s..<i]))
    }
    func product() -> Double? { guard var v = atom() else { return nil }; while i < c.count, c[i] == "*" || c[i] == "/" { let m = c[i] == "*"; i += 1; guard let r = atom() else { return nil }; v = m ? v * r : v / r }; return v }
    func sum() -> Double? { guard var v = product() else { return nil }; while i < c.count, c[i] == "+" || c[i] == "-" { let p = c[i] == "+"; i += 1; guard let r = product() else { return nil }; v += p ? r : -r }; return v }
    guard let v = sum(), i == c.count, v.isFinite else { return nil }; return v
  }
  func controlTextDidBeginEditing(_ n: Notification) { begin() }
  private func begin() { if !editing { original = input.stringValue; editing = true; cancelled = false; stepped = false } }
  func controlTextDidEndEditing(_ n: Notification) {
    let was = editing, sent = Double(original); editing = false; var kept = false
    defer { if stepped, !kept, let o = sent { scrubbing?(o) }; stepped = false }     // nothing changed after all, so the design goes back
    guard was, !cancelled else { if was { let t = input.stringValue != original; input.stringValue = original; if t { typed?(original) } }; return }
    guard input.stringValue != original else { return }
    if special?(input.stringValue) == true { isMixed = false; kept = true; return }
    // +10, *2 or /3 on layers that differ goes for each of them; 50% is half of what was there.
    if numeric, isMixed, let each { let t = input.stringValue.trimmingCharacters(in: .whitespaces); if let c = t.first, "+*/×÷".contains(c), let v = Self.evaluate(String(t.dropFirst())) { input.stringValue = ""; kept = true; each { c == "+" ? $0 + v : c == "/" || c == "÷" ? (v == 0 ? $0 : $0 / v) : $0 * v }; return } }
    if numeric, suffix != "%", input.stringValue.trimmingCharacters(in: .whitespaces).hasSuffix("%"), let o = sent, let v = Self.evaluate(input.stringValue) { input.stringValue = Self.text(clamp(o * v / 100)) }
    if numeric { guard let v = Self.evaluate(input.stringValue) else { input.stringValue = original; if !isMixed { NSSound.beep() }; return }
      input.stringValue = Self.text(clamp(v)) }
    if input.stringValue != original { isMixed = false; kept = true; commit(input.stringValue) }
  }
  private func leave() { let w = window; w?.makeFirstResponder(nil); if let c = Self.returnFocus, c.window === w { w?.makeFirstResponder(c) } }
  func control(_ c: NSControl, textView t: NSTextView, doCommandBy s: Selector) -> Bool {
    if s == #selector(cancelOperation(_:)) { begin(); cancelled = true; leave(); return true }
    if s == #selector(insertNewline(_:)) { begin(); leave(); return true }
    if s == #selector(insertTab(_:)) || s == #selector(insertBacktab(_:)) { window?.leave(input, s == #selector(insertTab(_:)) ? 1 : -1); return true }
    if s == #selector(insertTabIgnoringFieldEditor(_:)) { window?.walk(NSApp.currentEvent?.modifierFlags.contains(.shift) == true ? -1 : 1); return true }
    if options != nil, let e = NSApp.currentEvent, e.type == .keyDown, e.keyCode == 125, e.modifierFlags.contains(.option) { show(); return true }
    guard numeric, s == #selector(moveUp(_:)) || s == #selector(moveDown(_:)) || s == #selector(moveUpAndModifySelection(_:)) || s == #selector(moveDownAndModifySelection(_:)), special == nil || !t.string.contains(","), let v = Self.evaluate(t.string) else { return false }
    begin(); let up = s == #selector(moveUp(_:)) || s == #selector(moveUpAndModifySelection(_:)), big = s == #selector(moveUpAndModifySelection(_:)) || s == #selector(moveDownAndModifySelection(_:))
    let to = clamp(v + (up ? 1 : -1) * (big ? Prefs.step : 1)); t.string = Self.text(to); t.selectAll(nil)
    if let f = scrubbing, Double(original) != nil { stepped = true; f(to) }     // the design follows; it is recorded once, when the field is left
    return true
  }
}

/// Choice from a list. Long lists get a search box. Return, Space or an arrow opens it.
final class Dropdown: Control {
  var items: [String] = [] { didSet { needsDisplay = true } }
  var index = 0 { didSet { isMixed = false; needsDisplay = true; setAccessibilityValue(items.indices.contains(index) ? items[index] : "") } }
  var pick: (Int) -> Void = { _ in }
  /// Positions in `items` drawn as separators, which cannot be chosen.
  var dividers: Set<Int> = []
  var icon: String? { didSet { needsDisplay = true } }
  var isMixed = false { didSet { needsDisplay = true; if isMixed { setAccessibilityValue("Mixed") } } }
  /// Lists longer than this get a search box.
  var searchAbove = 12
  init(help: String) { super.init(frame: .zero); toolTip = help; setAccessibilityElement(true); setAccessibilityRole(.popUpButton); setAccessibilityLabel(help) }
  required init?(coder: NSCoder) { nil }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) {
    box(pressed ? UI.fieldDown : hovering ? UI.fieldHover : UI.field, hovering || pressed ? UI.lineHover : UI.line, focus: focused); var x: CGFloat = 8
    if let n = icon { symbol(n, 12, UI.dim)?.paint(in: NSRect(x: 7, y: 0, width: 16, height: bounds.height)); x = 26 }
    write(shown, UI.font(), isMixed ? UI.dim : UI.ink, in: NSRect(x: x, y: 0, width: bounds.width - x - 24, height: bounds.height))
    symbol("chevron.down", 9, UI.dim)?.paint(in: NSRect(x: bounds.width - 22, y: 0, width: 20, height: bounds.height))
  }
  private var shown: String { isMixed ? "Mixed" : items.indices.contains(index) ? items[index] : "" }
  /// A name that doesn't fit is told in full.
  override func mouseEntered(with e: NSEvent) { super.mouseEntered(with: e); if width(shown, UI.font()) > bounds.width - (icon == nil ? 32 : 50) { Tooltip.schedule(shown, for: bounds, in: self) } }
  var entries: [MenuEntry] { items.enumerated().map { i, t in dividers.contains(i) ? .separator : MenuEntry(t, checked: i == index && !isMixed) { [weak self] in self?.choose(i) } } }
  private func choose(_ i: Int) { guard i != index || isMixed else { return }; index = i; pick(i) }
  /// Makes the entries when the list opens, instead of the plain ones.
  var custom: (() -> [MenuEntry])?
  private func show() { guard isEnabled, !items.isEmpty else { return }; pressed = true; let l = custom?() ?? entries; openMenu = MenuList.show(l, from: bounds, in: self, search: l.count > searchAbove) { [weak self] in self?.pressed = false; self?.hovering = false } }
  override func mouseDown(with e: NSEvent) { guard isEnabled else { return }; settle(); show() }
  override func keyDown(with e: NSEvent) { if [36, 49, 125, 126].contains(e.keyCode) { show() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { show(); return isEnabled }
}

/// Swatch, hex and opacity in one row.
final class ColorField: NSStackView {
  let hex = Field("", numeric: false, help: "Hex colour"), alpha = Field("", suffix: "%", range: 0...100, help: "Opacity"), swatch = Swatch()
  /// A new colour, once per change. A new opacity goes to `alpha.commit`.
  var pick: (NSColor) -> Void = { _ in }
  /// Colour and opacity on every step of a drag, for drawing only. Never record undo here.
  var preview: ((NSColor) -> Void)?
  /// If set, the picker sends one colour with its opacity here instead of `pick` and `alpha.commit`.
  var commit: ((NSColor) -> Void)?
  init() {
    super.init(frame: .zero); spacing = 6; distribution = .fill
    hex.setContentHuggingPriority(.init(1), for: .horizontal)
    for v in [swatch, hex, alpha] { addArrangedSubview(v) }
    alpha.widthAnchor.constraint(equalToConstant: 58).isActive = true
    hex.commit = { [weak self] s in guard let self else { return }
      if let c = Self.deep(s) { self.show(c); if let f = self.commit { f(c) } else { self.pick(c.withAlphaComponent(1)); self.alpha.commit(self.alpha.value) } }
      else if let c = Self.parse(s) { self.swatch.color = c; self.hex.value = Self.hex(c); self.pick(c) } else { self.hex.value = self.swatch.color.map(Self.hex) ?? ""; NSSound.beep() } }
    swatch.owner = self
  }
  required init?(coder: NSCoder) { nil }
  func set(_ c: NSColor?, enabled: Bool) { swatch.isMixed = false; swatch.color = c; hex.value = c.map(Self.hex) ?? ""; swatch.isEnabled = enabled; hex.isEnabled = enabled }
  /// The selected layers have different colours.
  func setMixed() { swatch.color = nil; swatch.isMixed = true; hex.isMixed = true; alpha.isMixed = true }
  fileprivate var full: NSColor { (swatch.color ?? .white).withAlphaComponent(CGFloat(min(max(Double(alpha.value) ?? 100, 0), 100) / 100)) }
  fileprivate func show(_ c: NSColor) { swatch.isMixed = false; swatch.color = c.withAlphaComponent(1); hex.value = Self.hex(c); alpha.value = Field.text(Double(c.alphaComponent * 100).rounded()) }
  fileprivate func finish(_ c: NSColor, from old: NSColor) {
    show(c); if let f = commit { f(c); return }
    if Self.hex(c) != Self.hex(old) { pick(c.withAlphaComponent(1)) } else { alpha.commit(alpha.value) }
  }
  static func hex(_ c: NSColor) -> String { let s = c.usingColorSpace(.sRGB) ?? c; return String(format: "%02X%02X%02X", Int((s.redComponent * 255).rounded()), Int((s.greenComponent * 255).rounded()), Int((s.blueComponent * 255).rounded())) }
  /// Eight digits: the last two are the opacity.
  static func deep(_ s: String) -> NSColor? {
    let h = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: ""); guard h.count == 8, let a = Int(h.suffix(2), radix: 16) else { return nil }
    return parse(String(h.prefix(6)))?.withAlphaComponent(CGFloat(a) / 255) }
  static func parse(_ s: String) -> NSColor? {
    var h = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "")
    if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }; guard h.count == 6, h.allSatisfy(\.isHexDigit), let v = Int(h, radix: 16) else { return nil }
    return UI.c(CGFloat(v >> 16), CGFloat(v >> 8 & 255), CGFloat(v & 255))
  }
}

/// A colour chip that opens the colour picker beside it.
final class Swatch: Control {
  var color: NSColor? { didSet { needsDisplay = true; setAccessibilityValue(color.map { "#" + ColorField.hex($0) }) } }
  var isMixed = false { didSet { needsDisplay = true } }
  /// One call per change: a whole drag in the picker is one call.
  var pick: (NSColor) -> Void = { _ in }
  /// Every step of a drag.
  var preview: ((NSColor) -> Void)?
  fileprivate weak var owner: ColorField?
  init() { super.init(frame: .zero); toolTip = "Choose a colour"; setAccessibilityElement(true); setAccessibilityRole(.colorWell); setAccessibilityLabel("Colour") }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: UI.height, height: UI.height) }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) {
    box(pressed ? UI.fieldDown : hovering ? UI.fieldHover : UI.field, hovering || pressed ? UI.lineHover : UI.line, focus: focused)
    let q = bounds.insetBy(dx: 5, dy: 5), p = NSBezierPath(roundedRect: q, xRadius: 3.5, yRadius: 3.5)
    if let c = color { Checker.draw(under: c, p, q); c.setFill(); p.fill(); let e = NSBezierPath(roundedRect: q.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3); UI.popoverEdge.setStroke(); e.stroke() }
    else { UI.dim.setStroke(); let l = NSBezierPath(); l.lineWidth = 1.5; l.lineCapStyle = .round
      if isMixed { l.move(to: NSPoint(x: q.midX - 4, y: q.midY)); l.line(to: NSPoint(x: q.midX + 4, y: q.midY)) } else { l.move(to: NSPoint(x: q.minX + 3, y: q.maxY - 3)); l.line(to: NSPoint(x: q.maxX - 3, y: q.minY + 3)) }; l.stroke() }
  }
  private func open() { guard isEnabled else { return }; pressed = true; PickerSession(self).open() }
  override func mouseDown(with e: NSEvent) { guard isEnabled else { return }; settle(); open() }
  override func keyDown(with e: NSEvent) { if [36, 49, 125].contains(e.keyCode) { open() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { open(); return isEnabled }
  override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { PickerSession.current?.lost(self) } }
}

/// Ties an open picker to the swatch it changes. The inspector rebuilds its rows after an edit or undo, so the session moves to the swatch that took the old one's place, or closes if there is none.
final class PickerSession {
  static private(set) var current: PickerSession?
  private var swatch: Swatch, owner: ColorField?; private let picker: ColorPicker; private weak var popup: Popup?, host: NSWindow?
  init(_ s: Swatch) {
    swatch = s; owner = s.owner; host = s.window; picker = ColorPicker(Self.color(s), alpha: s.owner != nil)
    picker.preview = { [weak self] c in guard let self else { return }; if let o = self.owner { o.show(c); o.preview?(c) } else { self.swatch.color = c; self.swatch.preview?(c) } }
    picker.commit = { [weak self] c, old in guard let self else { return }; if let o = self.owner { o.finish(c, from: old) } else { self.swatch.color = c; self.swatch.pick(c) } }
  }
  private static func color(_ s: Swatch) -> NSColor { s.owner?.full ?? s.color ?? .white }
  func open() {
    popup = Popup.show(TitledPanel("Colour", picker), from: swatch.bounds, in: swatch, side: .left, focus: picker.area) { [self] in swatch.pressed = false; if PickerSession.current === self { PickerSession.current = nil } }
    if popup != nil { PickerSession.current = self } else { swatch.pressed = false }
  }
  fileprivate func lost(_ s: Swatch) {
    guard s === swatch else { return }
    DispatchQueue.main.async { [self] in
      guard PickerSession.current === self, let w = host, let p = popup, swatch.window == nil else { return }
      w.contentView?.layoutSubtreeIfNeeded()
      func find(_ v: NSView) -> Swatch? { if let s = v as? Swatch, !s.isHiddenOrHasHiddenAncestor, s.isEnabled { let q = w.convertToScreen(s.convert(s.bounds, to: nil)); if hypot(q.midX - p.anchor.midX, q.midY - p.anchor.midY) < 8 { return s } }; for k in v.subviews { if let f = find(k) { return f } }; return nil }
      guard let n = w.contentView.flatMap(find) else { p.close(); return }
      swatch = n; owner = n.owner; n.pressed = true; picker.sync(Self.color(n))
    }
  }
}

/// Titled inspector group with a hairline above.
final class Group: NSStackView {
  init(_ title: String, _ rows: [NSView], accessory: NSView? = nil) {
    super.init(frame: .zero); orientation = .vertical; alignment = .leading; spacing = 8; edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 14, right: 12)
    let t = NSTextField(labelWithString: title); t.font = .systemFont(ofSize: 11, weight: .semibold); t.textColor = UI.ink
    let head = NSStackView(views: [t, NSView()] + (accessory.map { [$0] } ?? [])); head.heightAnchor.constraint(equalToConstant: 24).isActive = true
    for v in [head] + rows { addArrangedSubview(v); v.widthAnchor.constraint(equalTo: widthAnchor, constant: -24).isActive = true }
    setAccessibilityRole(.group); setAccessibilityLabel(title)
  }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) { UI.line.setFill(); NSRect(x: 0, y: isFlipped ? 0 : bounds.height - 1, width: bounds.width, height: 1).fill() }
  static func pair(_ a: NSView, _ b: NSView) -> NSStackView { let s = NSStackView(views: [a, b]); s.distribution = .fillEqually; s.spacing = 8; return s }
}

/// Rounded selection and hover for layer rows.
final class LayerRow: NSTableRowView {
  var hover = false { didSet { if hover != oldValue { needsDisplay = true; showEye(); over?(hover) } } }
  /// Told when the pointer comes and goes, so the canvas can show which layer this is.
  var over: ((Bool) -> Void)?
  var lockable = false { didSet { showEye() } }
  /// The layer is locked, so its lock always shows.
  var locked = false { didSet { showEye() } }
  private(set) var lock: Button?
  /// Presses on the two buttons go to the list, which follows them over several rows.
  override func hitTest(_ p: NSPoint) -> NSView? { let v = super.hitTest(p); return v === eye || v === lock ? self : v }
  /// Shows or hides the layer. Nil where that can't be changed.
  var toggle: (() -> Void)? { didSet { showEye() } }
  /// The layer is hidden, so its eye always shows.
  var forced = false { didSet { showEye() } }
  private(set) var eye: Button?
  /// Most rows are never pointed at, so the button is made when it is first needed.
  private func showEye() {
    let on = toggle != nil && (hover || forced); if on, eye == nil { let b = Button("", icon: "eye", .ghost, size: .compact, help: "Show or hide layer") { [weak self] in self?.toggle?() }; addSubview(b); eye = b; needsLayout = true }
    eye?.isHidden = !on; eye?.icon = forced ? "eye.slash" : "eye"
    let shut = lockable && (hover || locked); if shut, lock == nil { let b = Button("", icon: "lock.open", .ghost, size: .compact, help: "Lock or unlock layer (⇧⌘L)") {}; addSubview(b); lock = b; needsLayout = true }; lock?.isHidden = !shut; lock?.icon = locked ? "lock" : "lock.open" }
  override func layout() { super.layout(); lock?.frame = NSRect(x: bounds.width - 53, y: ((bounds.height - 22) / 2).rounded(), width: 22, height: 22); eye?.frame = NSRect(x: bounds.width - 31, y: ((bounds.height - 22) / 2).rounded(), width: 22, height: 22) }
  override func updateTrackingAreas() { trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)); super.updateTrackingAreas() }
  override func mouseEntered(with e: NSEvent) { hover = true }
  override func mouseExited(with e: NSEvent) { hover = false }
  override func drawBackground(in r: NSRect) {
    guard hover || isSelected else { return }
    (isSelected ? (isEmphasized ? UI.tintDown : UI.tint) : UI.raised).setFill()
    NSBezierPath(roundedRect: bounds.insetBy(dx: 4, dy: 1), xRadius: 5, yRadius: 5).fill()
  }
  override func drawSelection(in r: NSRect) {}
  override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
}

/// Slim scroller without a track. Wider under the pointer.
final class SlimScroller: NSScroller {
  private var hover = false { didSet { needsDisplay = true } }
  override class func scrollerWidth(for c: NSControl.ControlSize, scrollerStyle: NSScroller.Style) -> CGFloat { 10 }
  override class var isCompatibleWithOverlayScrollers: Bool { true }
  override func updateTrackingAreas() { super.updateTrackingAreas(); trackingAreas.filter { $0.owner === self && $0.userInfo?["slim"] != nil }.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: ["slim": true])) }
  override func mouseEntered(with e: NSEvent) { hover = true; super.mouseEntered(with: e) }
  override func mouseExited(with e: NSEvent) { hover = false; super.mouseExited(with: e) }
  override func draw(_ r: NSRect) { drawKnob() }
  override func drawKnob() {
    let k = rect(for: .knob), w: CGFloat = hover ? 6 : 4; guard k.height > 0, knobProportion < 1 else { return }
    (hover ? UI.faint : UI.lineHover).setFill(); NSBezierPath(roundedRect: NSRect(x: bounds.width - w - 3, y: k.minY + 2, width: w, height: max(k.height - 4, 12)), xRadius: w / 2, yRadius: w / 2).fill()
  }
}
