import AppKit
import FigCodec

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
    addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeInActiveApp, .inVisibleRect], owner: self)); super.updateTrackingAreas()
  }
  override func mouseEntered(with e: NSEvent) { guard !isCovered else { return }; hovering = isEnabled; Tooltip.schedule(tip, for: bounds, in: self) }
  /// Another window of the app, such as a menu or a settings window, lies over this place.
  var isCovered: Bool { guard let w = window, w.isVisible, let l = w.childWindows, !l.isEmpty else { return false }; let p = NSEvent.mouseLocation; return l.contains { $0.isVisible && !$0.ignoresMouseEvents && $0.frame.contains(p) } }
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
  func ring(_ r: CGFloat = UI.radius) { let p = shape(0.5, r); p.lineWidth = 1; UI.brand.setStroke(); p.stroke() }
  func box(_ fill: NSColor, _ stroke: NSColor?, focus: Bool, radius: CGFloat = UI.radius) {
    let p = shape(0.5, radius); fill.setFill(); shape(0, radius).fill()
    if focus { ring(radius) } else if let s = stroke ?? (Enhanced.on ? UI.line : nil) { s.setStroke(); p.lineWidth = 1; p.stroke() }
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
  enum Size { case regular, compact, large }
  var title: String { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
  var icon: String? { didSet { needsDisplay = true } }
  let style: Style, size: Size; private let run: () -> Void
  /// What a right click offers.
  var other: (() -> [MenuEntry])?
  override func rightMouseDown(with e: NSEvent) { guard isEnabled, let l = other?(), !l.isEmpty else { return super.rightMouseDown(with: e) }; MenuList.show(l, from: bounds, in: self, search: l.count > 12) }
  override func accessibilityPerformShowMenu() -> Bool { guard isEnabled, let l = other?(), !l.isEmpty else { return super.accessibilityPerformShowMenu() }; MenuList.show(l, from: bounds, in: self, search: l.count > 12); return true }
  /// The active tool, or the on state of a toggle.
  var chosen = false { didSet { needsDisplay = true; if toggles { setAccessibilityValue(chosen ? 1 : 0) } } }
  /// Flips `chosen` on each press, before `run`.
  var toggles = false { didSet { setAccessibilityRole(toggles ? .checkBox : .button); setAccessibilitySubrole(toggles ? .toggle : nil); setAccessibilityValue(toggles ? (chosen ? 1 : 0) : nil) } }
  /// Only there while the pointer is over its row, or it is reached with the keyboard.
  var shy = false { didSet { needsDisplay = true } }
  var near = false { didSet { if near != oldValue { needsDisplay = true } } }
  /// For what can't be undone: its word is red.
  var harms = false { didSet { needsDisplay = true } }
  /// The one that is chosen among its neighbors, on a gray tile.
  var lies = false { didSet { needsDisplay = true } }
  /// Shows the active tool as a filled square instead of a tinted one.
  var fills = false
  /// One of several gray cells next to each other, such as those that align. Which of its ends are round.
  var tile: (first: Bool, last: Bool)? { didSet { needsDisplay = true } }
  /// Several buttons as one row of gray cells.
  static func cells(_ l: [Button]) -> NSStackView { for (i, b) in l.enumerated() { b.tile = (i == 0, i == l.count - 1); b.setContentHuggingPriority(.init(1), for: .horizontal) }; let s = NSStackView(views: l); s.distribution = .fillEqually; s.spacing = 1; return s }
  private func cellShape(_ inset: CGFloat) -> NSBezierPath {
    let q = bounds.insetBy(dx: inset, dy: inset), r = UI.radius - inset, a = tile?.first == true ? r : 0, z = tile?.last == true ? r : 0, p = NSBezierPath()
    p.move(to: NSPoint(x: q.minX + a, y: q.minY)); p.line(to: NSPoint(x: q.maxX - z, y: q.minY)); if z > 0 { p.appendArc(from: NSPoint(x: q.maxX, y: q.minY), to: NSPoint(x: q.maxX, y: q.minY + z), radius: z) }
    p.line(to: NSPoint(x: q.maxX, y: q.maxY - z)); if z > 0 { p.appendArc(from: NSPoint(x: q.maxX, y: q.maxY), to: NSPoint(x: q.maxX - z, y: q.maxY), radius: z) }
    p.line(to: NSPoint(x: q.minX + a, y: q.maxY)); if a > 0 { p.appendArc(from: NSPoint(x: q.minX, y: q.maxY), to: NSPoint(x: q.minX, y: q.maxY - a), radius: a) }
    p.line(to: NSPoint(x: q.minX, y: q.minY + a)); if a > 0 { p.appendArc(from: NSPoint(x: q.minX, y: q.minY), to: NSPoint(x: q.minX + a, y: q.minY), radius: a) }; p.close(); return p }
  var isOn = true { didSet { needsDisplay = true } }   // ghost icons dim when off
  init(_ title: String, icon: String? = nil, _ style: Style = .secondary, size: Size = .regular, help: String? = nil, run: @escaping () -> Void) {
    self.title = title; self.icon = icon; self.style = style; self.size = size; self.run = run; super.init(frame: .zero)
    toolTip = help; setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(title.isEmpty ? help.map { Tooltip.split($0).0 } : title)
    setContentHuggingPriority(.defaultHigh, for: .horizontal)
  }
  required init?(coder: NSCoder) { nil }
  private var tall: CGFloat { size == .large ? 32 : size == .regular ? UI.height : UI.compact }
  private var font2: NSFont { UI.font(11, .medium) }
  private var pad: CGFloat { size == .compact ? 8 : 12 }
  override var intrinsicContentSize: NSSize { title.isEmpty ? NSSize(width: tall, height: tall) : NSSize(width: width(title, font2) + (icon == nil ? pad * 2 : pad + 28), height: tall) }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) {
    if shy, !near, !hovering, !pressed, !focused, openMenu == nil { return }
    let rad: CGFloat = UI.radius, on = chosen && style != .primary
    if tile != nil {
      (on ? (pressed || hovering ? UI.tintDown : UI.tint) : pressed ? UI.raisedDown : hovering ? UI.raisedHover : UI.field).setFill(); cellShape(0).fill(); if focused { let p = cellShape(0.5); UI.brand.setStroke(); p.stroke() }
      icon.flatMap { symbol($0, 12, on ? UI.accent : UI.ink) }?.paint(in: bounds); return }
    switch style {
    case .primary:
      (pressed ? UI.brandDown : hovering ? UI.brandHover : UI.brand).setFill(); shape(focused ? 2 : 0, rad).fill(); if focused { ring(rad) }
    case .secondary: if on { box(pressed || hovering ? UI.tintDown : UI.tint, UI.accent.withAlphaComponent(0.5), focus: focused, radius: rad) }
      else { box(pressed ? UI.raisedDown : hovering ? UI.raised : .clear, UI.line, focus: focused, radius: rad) }
    case .ghost: if on, fills { (pressed ? UI.brandDown : hovering ? UI.brandHover : UI.brand).setFill(); shape(focused ? 2 : 0, rad).fill(); if focused { ring(rad) } } else if on { box(pressed || hovering ? UI.tintDown : UI.tint, nil, focus: focused, radius: rad) } else if hovering || pressed || focused || lies { box(pressed ? UI.raisedDown : hovering ? UI.raisedHover : lies ? UI.raised : .clear, nil, focus: focused, radius: rad) } }
    let c = style == .primary || on && fills ? UI.onAccent : on ? UI.accent : isOn || hovering ? UI.ink : UI.faint
    let im = icon.flatMap { symbol($0, fills ? 17.5 : size == .large ? 15 : 12, c) }
    if title.isEmpty { im?.paint(in: bounds); return }
    // An icon of 24 has its own air around it, so the word follows it at once.
    let iw: CGFloat = im == nil ? 0 : 20, tw = min(width(title, font2), bounds.width - iw - 8)
    let x = ((bounds.width - iw - tw) / 2).rounded(); im?.paint(in: NSRect(x: x - 4, y: 0, width: 24, height: bounds.height))
    write(title, font2, style == .primary ? UI.onAccent : harms ? UI.danger : on ? UI.accent : UI.ink, in: NSRect(x: x + iw, y: 0, width: tw + 1, height: bounds.height))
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
  private let more: CGFloat = 16, font2 = UI.font(11, .medium), help: String?
  /// What the menu is called.
  private let about: String
  init(_ title: String, icon: String? = nil, _ style: Button.Style = .secondary, help: String? = nil, more m: String = "More options", entries: @escaping () -> [MenuEntry], run: @escaping () -> Void) {
    self.title = title; self.icon = icon; self.style = style; self.run = run; self.entries = entries; self.help = help; about = m; super.init(frame: .zero)
    toolTip = help; setAccessibilityElement(true); setAccessibilityRole(.menuButton); setAccessibilityLabel(title.isEmpty ? help : title); setContentHuggingPriority(.defaultHigh, for: .horizontal)
  }
  required init?(coder: NSCoder) { nil }
  private var mainRect: NSRect { NSRect(x: 0, y: 0, width: bounds.width - more, height: bounds.height) }
  private var moreRect: NSRect { NSRect(x: bounds.width - more, y: 0, width: more, height: bounds.height) }
  override var intrinsicContentSize: NSSize { NSSize(width: (title.isEmpty ? 32 : width(title, font2) + 22 + (icon == nil ? 0 : 20)) + more, height: title.isEmpty ? 32 : UI.height) }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) {
    let main = style == .primary, ink = main ? UI.onAccent : UI.ink
    // An icon with its arrow stands on the panel without an outline.
    if main { UI.brand.setFill(); shape(0).fill(); if focused { ring() } } else { box(.clear, title.isEmpty ? nil : UI.line, focus: focused) }
    let lit: Zone? = zone ?? (hovering ? .main : nil), down = pressed || open
    if let z = open ? .more : lit {     // the part under the pointer, lit the same way as a whole button
      NSGraphicsContext.saveGraphicsState(); NSBezierPath(rect: z == .main ? mainRect : moreRect).addClip()
      if main || !title.isEmpty { shape(0).addClip() }; (main ? (down ? UI.brandDown : UI.brandHover) : down ? UI.raisedDown : UI.raisedHover).setFill(); if title.isEmpty { NSBezierPath(roundedRect: z == .main ? mainRect : moreRect, xRadius: UI.radius, yRadius: UI.radius).fill() } else { bounds.fill() }
      NSGraphicsContext.restoreGraphicsState() }
    if !title.isEmpty { (main ? UI.onAccent.withAlphaComponent(0.3) : UI.line).setFill(); NSRect(x: bounds.width - more, y: 7, width: 1, height: bounds.height - 14).fill() }
    let im = icon.flatMap { symbol($0, title.isEmpty ? 17.5 : 12, ink) }
    if title.isEmpty { im?.paint(in: mainRect) } else { var x: CGFloat = 11; if let im { im.paint(in: NSRect(x: x - 5, y: 0, width: 24, height: bounds.height)); x += 18 }; write(title, font2, ink, in: NSRect(x: x, y: 0, width: mainRect.width - x - 4, height: bounds.height)) }
    symbol("chevron.down", 7, ink)?.paint(in: moreRect)
  }
  private func zone(_ e: NSEvent) -> Zone { moreRect.contains(convert(e.locationInWindow, from: nil)) ? .more : .main }
  override func mouseEntered(with e: NSEvent) { hovering = isEnabled; mouseMoved(with: e) }
  override func mouseMoved(with e: NSEvent) { guard isEnabled else { return }; let z = zone(e); if z != zone { zone = z; Tooltip.schedule(z == .main ? help : about, for: z == .main ? mainRect : moreRect, in: self) } }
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
  var hot: Int? { didSet { if hot != oldValue { needsDisplay = true; looked?() } } }
  /// The pointer went to another part.
  var looked: (() -> Void)?
  /// Words side by side without a ground: the chosen one lies on a gray tile.
  var tabs = false { didSet { invalidateIntrinsicContentSize(); setContentHuggingPriority(.required, for: .horizontal); setContentCompressionResistancePriority(.required, for: .horizontal) } }
  /// As at the end of the tools: 32 points high, with the chosen picture in blue.
  var tall = false { didSet { invalidateIntrinsicContentSize() } }
  private let font2 = UI.font(11, .medium)
  init(_ items: [Item], index: Int? = 0, help: String) {
    self.items = items; self.index = index; super.init(frame: .zero); toolTip = help
    setAccessibilityElement(true); setAccessibilityRole(.radioGroup); setAccessibilityLabel(help); setAccessibilityValue(index.map { items[$0].help } ?? "Mixed")
  }
  required init?(coder: NSCoder) { nil }
  private static let bold = UI.font(11, .semibold)
  override var intrinsicContentSize: NSSize { if tabs { return NSSize(width: rect(items.count - 1).maxX, height: UI.height) }; return NSSize(width: CGFloat(items.count) * (items.map { $0.icon == nil ? width($0.title, font2) + 20 : 32 }.max() ?? 0) + (tall ? 0 : 4), height: tall ? 32 : UI.height) }
  override var acceptsFirstResponder: Bool { takesFocus }
  private lazy var needs = items.map { $0.icon == nil ? width($0.title, font2) : 14 }
  /// Equal parts, unless a word would touch its edges: then every part gets the same space around its word.
  func rect(_ i: Int) -> NSRect {
    if tabs { let w = items.map { width($0.title, Self.bold) + 16 }; return NSRect(x: w[..<i].reduce(0) { $0 + $1 + 4 }, y: 0, width: w[i], height: UI.height) }
    let all = bounds.width, w = all / CGFloat(max(items.count, 1)), h = bounds.height
    guard let most = needs.max(), most + 14 > w else { return NSRect(x: CGFloat(i) * w, y: 0, width: w, height: h) }
    let spare = max(0, all - needs.reduce(0, +)) / CGFloat(items.count), x = needs[..<i].reduce(0) { $0 + $1 + spare }
    return NSRect(x: x, y: 0, width: needs[i] + spare, height: h) }
  private func at(_ e: NSEvent) -> Int? { let p = convert(e.locationInWindow, from: nil); return bounds.contains(p) ? items.indices.first { p.x < rect($0).maxX } ?? items.count - 1 : nil }
  override func draw(_ r: NSRect) {
    if tabs {
      for (i, x) in items.enumerated() { let q = rect(i), on = i == index
        if on || i == hot { (on ? UI.raised : UI.raised.withAlphaComponent(pressed ? 1 : 0.6)).setFill(); NSBezierPath(roundedRect: q, xRadius: UI.radius, yRadius: UI.radius).fill() }; if on, focused { UI.brand.setStroke(); NSBezierPath(roundedRect: q.insetBy(dx: 0.5, dy: 0.5), xRadius: UI.radius, yRadius: UI.radius).stroke() }
        write(x.title, on ? Self.bold : font2, on || i == hot ? UI.ink : UI.dim, in: q.insetBy(dx: 0, dy: 0), .center) }
      return }
    box(UI.field, nil, focus: false); defer { if focused { ring() } }
    for (i, x) in items.enumerated() {
      let q = rect(i).insetBy(dx: tall ? 2 : 0.5, dy: tall ? 2 : 0.5), p = NSBezierPath(roundedRect: q, xRadius: 4, yRadius: 4)
      if i == index {
        UI.thumb.setFill(); p.fill(); UI.line.setStroke(); p.lineWidth = 1; p.stroke()
      } else if i == hot { (pressed ? UI.raisedDown : UI.raisedHover).setFill(); p.fill() }
      let c = i == index || i == hot ? UI.ink : UI.dim
      if let n = x.icon { symbol(n, 12, tall && i == index ? UI.accent : c)?.paint(in: rect(i)) } else { write(x.title, font2, c, in: rect(i), .center) }
    }
  }
  override func mouseEntered(with e: NSEvent) { if isEnabled { mouseMoved(with: e) } else { Tooltip.schedule(toolTip, for: bounds, in: self) } }
  override func mouseMoved(with e: NSEvent) { guard isEnabled else { return }; let h = at(e); if h != hot { hot = h; if let h { Tooltip.schedule(items[h].help, for: rect(h), in: self) } } }
  override func mouseExited(with e: NSEvent) { hot = nil; Tooltip.hide() }
  private func choose(_ i: Int) { guard isEnabled, i != index else { return }; index = i; pick(i) }
  override func mouseDown(with e: NSEvent) { guard isEnabled, let i = at(e) else { return }; settle(); if press(in: rect(i), { pressed = $0 }) { choose(i) } }
  override func keyDown(with e: NSEvent) {
    switch e.keyCode { case 123: choose(max((index ?? 1) - 1, 0)); case 124: choose(min((index ?? -1) + 1, items.count - 1)); default: super.keyDown(with: e) } }
  override func accessibilityChildren() -> [Any]? { kept(items.indices.map { i in Part(self, .radioButton, items[i].help, value: i == index ? 1 : 0, on: isEnabled, { [weak self] in self?.rect(i) ?? .zero }) { [weak self] in self?.choose(i) } }) }
}

/// A tick box with its label. `isOn` is nil when the selection is mixed.
final class Toggle: Control {
  let title: String; var changed: (Bool) -> Void = { _ in }
  var isOn: Bool? { didSet { needsDisplay = true; setAccessibilityValue(isOn == nil ? 2 : isOn! ? 1 : 0) } }
  init(_ title: String, isOn: Bool? = false, help: String? = nil) { self.title = title; self.isOn = isOn; super.init(frame: .zero); toolTip = help; setAccessibilityElement(true); setAccessibilityRole(.checkBox); setAccessibilitySubrole(.switch); setAccessibilityLabel(title.isEmpty ? help : title); setAccessibilityValue(isOn == nil ? 2 : isOn! ? 1 : 0) }
  required init?(coder: NSCoder) { nil }
  private static let words = UI.font(11, .medium)
  override var intrinsicContentSize: NSSize { NSSize(width: 16 + (title.isEmpty ? 0 : 9 + width(title, Self.words)), height: UI.height) }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) {
    // Gray with a dark tick in the panels, blue in windows of their own, as in Figma.
    let q = NSRect(x: 0, y: (bounds.height - 16) / 2, width: 16, height: 16), p = NSBezierPath(roundedRect: q.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4), on = isOn != false, loud = on && window is NSPanel
    if loud { (pressed ? UI.brandDown : hovering ? UI.brandHover : UI.brand).setFill(); NSBezierPath(roundedRect: q, xRadius: 4, yRadius: 4).fill() } else { (pressed ? UI.raisedDown : hovering ? UI.raisedHover : UI.field).setFill(); NSBezierPath(roundedRect: q, xRadius: 4, yRadius: 4).fill(); (hovering ? UI.lineHover : UI.line).setStroke(); p.stroke() }
    if focused { let f = NSBezierPath(roundedRect: q.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4); UI.brand.setStroke(); f.stroke() }
    if on { symbol(isOn == nil ? "minus" : "checkmark", 10, loud ? UI.onAccent : UI.ink)?.paint(in: q) }
    if !title.isEmpty { write(title, Self.words, UI.ink, in: NSRect(x: q.maxX + 8, y: 0, width: bounds.width - q.maxX - 8, height: bounds.height)) }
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
  override func mouseDown(with e: NSEvent) { guard isEnabled else { return super.mouseDown(with: e) }; if e.modifierFlags.contains(.command), let go = (superview as? Field)?.commanded { go(); return }; if currentEditor() == nil, e.modifierFlags.contains(.shift), let f = superview as? Field, !f.codes.isEmpty { f.follow(); return }; if currentEditor() == nil { window?.makeFirstResponder(self) }; currentEditor()?.selectAll(nil) }
  override func resetCursorRects() { if let f = superview as? Field, f.pulls { addCursorRect(bounds, cursor: .resizeLeftRight) } else { super.resetCursorRects() } }
  /// Before anything is typed, a right click means the field, not its text.
  override func rightMouseDown(with e: NSEvent) { if currentEditor() == nil, let f = superview as? Field, f.variable != nil { f.rightMouseDown(with: e) } else { super.rightMouseDown(with: e) } }
}

/// A number that follows the pointer sideways. Higher up it goes twice as fast, further down half and a quarter as fast.
struct Scrub {
  static let speeds: [(factor: Double, name: String)] = [(2, "2x"), (1, "1x"), (0.5, "1/2"), (0.25, "1/4")]
  let start: Double, y: CGFloat, up: CGFloat, down: CGFloat; private(set) var speed = 1, value: Double; private var total = 0.0
  /// `room` is what the screen has above and below the pointer.
  init(_ v: Double, at y: CGFloat, above: CGFloat, below: CGFloat) { start = v; value = v; self.y = y; up = min(80, above * 0.6); down = min(80, below * 0.35) }
  /// Two points are one step, and what is left over counts for the next one.
  mutating func move(_ dx: CGFloat, y at: CGFloat, step: Double) -> Double {
    let d = at - y; speed = d > up ? 0 : d < -2 * down ? 3 : d < -down ? 2 : 1; total += Double(dx) / 2 * Self.speeds[speed].factor * step
    value = start + (step > 0 ? (total / step + (total < 0 ? -1e-9 : 1e-9)).rounded(.toNearestOrAwayFromZero) * step : 0); return value }
}

/// Text or number input with its label or icon inside. Drag the label to scrub, arrows to step, sums are evaluated.
final class Field: Control, NSTextFieldDelegate {
  let caption: String, icon: String?, numeric: Bool, suffix: String, range: ClosedRange<Double>
  var commit: (String) -> Void = { _ in }, scrubbed: (Double) -> Void = { _ in }
  /// Lies on the ground of the row around it instead of its own.
  var bare = false { didSet { needsDisplay = true } }
  /// Called for each step while the label is dragged. `scrubbed` still follows once, on release.
  var scrubbing: ((Double) -> Void)?
  var typed: ((String) -> Void)?
  /// The label was pressed without a drag.
  var tapped: (() -> Void)?
  /// Typing is over, whatever came of it.
  var ended: (() -> Void)?
  /// Gives it the keyboard, with everything in it selected.
  func type() { window?.makeFirstResponder(input) }
  /// Return does this instead of leaving the field.
  var entered: (() -> Void)?
  /// A press with Command does this instead, such as one field for all four sides.
  var commanded: (() -> Void)?
  /// The list at the end of the field was closed, or the pointer left its entries. For what only the entries show, not what the field tries itself.
  var unlisted: (() -> Void)?
  /// Changes each of several different numbers in the same way.
  var each: ((@escaping (Double) -> Double) -> Void)?
  /// For a number that has its unit in the text, such as 150% or 20: the number, and how another one is written in the same unit. With it the field takes arrow keys and dragging like any other.
  var measure: ((String) -> (value: Double, write: (Double) -> String)?)?
  /// The text of such a field for each step of a drag. `commit` still follows once.
  var trying: ((String) -> Void)?
  private var counts: Bool { numeric || measure != nil }
  var placeholder = "" { didSet { hint() } }
  /// Takes what is typed before it is read as a number. True when it was something else, like "Auto" or "8, 16".
  var special: ((String) -> Bool)?
  /// A quiet word at the end, such as how a size comes about.
  var aside: String? { didSet { if aside != oldValue { needsDisplay = true } } }
  /// The selected layers differ. Shows "Mixed"; leaving it untouched changes nothing.
  var isMixed = false { didSet { if isMixed, !editing { input.stringValue = "" }; hint() } }
  /// Presets behind a small arrow at the end of the field.
  var options: (() -> [MenuEntry])? { didSet { room(); needsDisplay = true } }
  /// Takes back what an entry of the list showed on the canvas.
  var untry: (() -> Void)?
  /// Which numbers of a layer this shows, see `Bound`, and the variable behind them. nil where none can be used.
  var codes: [Int] = [], plainHelp: String?
  var variable: FieldVariable? { didSet {
    if plainHelp == nil { plainHelp = toolTip }; let h = variable?.name.map { n in "\(plainHelp ?? "")\nFollows " + (variable?.about?.told ?? n + (value.isEmpty ? "" : ", now \(value)\(suffix)")) } ?? plainHelp; if h != toolTip { toolTip = h }; room(); cover(); needsDisplay = true } }
  override var hovering: Bool { didSet { guard hovering != oldValue else { return }; if variable != nil { room() }; listen(hovering) } }
  private var tailed: Bool { options != nil || variable?.name != nil || variable != nil && (hovering || open) && isEnabled }
  /// The name of the variable stands in the field, until a number is typed over it.
  private var chip: NSRect { let x = input.frame.minX - 2; return NSRect(x: x, y: 4, width: max(bounds.width - 24 - x, 0), height: bounds.height - 8) }
  private var named: Bool { variable?.name != nil && !editing && !isMixed }
  private func cover() { let a: CGFloat = named ? 0 : 1; if input.alphaValue != a { input.alphaValue = a; unit.alphaValue = a } }
  private func room() { let w: CGFloat = tailed ? -22 : -8; if tail.constant != w { tail.constant = w } }
  override func rightMouseDown(with e: NSEvent) { if variable != nil, isEnabled { show() } else { super.rightMouseDown(with: e) } }
  override func accessibilityPerformShowMenu() -> Bool { show(); return isEnabled }
  /// Gets the keyboard after Return or Escape. Set it to the canvas so shortcuts keep working.
  static weak var returnFocus: NSView?
  /// The keyboard goes to the text inside, never to the box around it.
  override var acceptsFirstResponder: Bool { false }
  override var focused: Bool { showsFocus || editing }
  func controlTextDidChange(_ n: Notification) {
    // "=" opens the list of variables, and Delete lets go of the one that decides this number.
    if editing, !codes.isEmpty, input.stringValue == "=" { giveUp { [weak self] in self?.follow() }; return }
    if editing, let v = variable, v.name != nil, input.stringValue.isEmpty { giveUp { v.drop() }; return }
    typed?(input.stringValue) }
  /// Ends typing without a change, once the letter that asked for it is through.
  private func giveUp(_ then: @escaping () -> Void) { DispatchQueue.main.async { [weak self] in guard let self, editing else { return }; cancelled = true; leave(); then() } }
  /// The list of variables for this number.
  fileprivate func follow() { if let v = variable { v.choose(self) } else if let host = (window?.parent ?? window)?.stage { Toast.show("This file has no number variables", .info, in: host) } }
  private let input = Input(), tag2: NSTextField, unit: NSTextField; private var tail: NSLayoutConstraint!
  private var editing = false { didSet { cover(); needsDisplay = true } }; private var open = false { didSet { needsDisplay = true } }
  private var original = "", cancelled = false, stepped = false
  var value: String { get { input.stringValue } set { if !editing { isMixed = false; input.stringValue = newValue; if !suffix.isEmpty { needsDisplay = true } } } }
  init(_ caption: String = "", icon: String? = nil, numeric: Bool = true, suffix: String = "", range: ClosedRange<Double> = -1e6...1e6, help: String) {
    self.caption = caption; self.icon = icon; self.numeric = numeric; self.suffix = suffix; self.range = range
    tag2 = NSTextField(labelWithString: icon == nil ? caption : ""); unit = NSTextField(labelWithString: ""); super.init(frame: .zero)
    toolTip = help; tag2.textColor = UI.dim; unit.textColor = UI.dim; tag2.font = UI.font(11); unit.font = UI.font(11)
    input.isBordered = false; input.drawsBackground = false; input.focusRingType = .none; input.font = UI.font(); input.textColor = UI.ink; input.delegate = self
    input.cell?.isScrollable = true; input.cell?.wraps = false; input.setAccessibilityLabel(help); input.cell?.setAccessibilityLabel(help); input.gained = { [weak self] in self?.begin() }
    for v in [tag2, input, unit] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v); v.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true }
    tail = unit.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8)
    NSLayoutConstraint.activate([tag2.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8), tag2.widthAnchor.constraint(equalToConstant: leads ? max(16, icon == nil ? ceil(tag2.intrinsicContentSize.width) + (caption.count > 1 ? 6 : 0) : 0) : 0),
      input.leadingAnchor.constraint(equalTo: tag2.trailingAnchor, constant: leads ? -2 : -2), input.trailingAnchor.constraint(equalTo: unit.leadingAnchor), tail])
    unit.setContentHuggingPriority(.required, for: .horizontal); unit.setContentCompressionResistancePriority(.required, for: .horizontal); input.setContentCompressionResistancePriority(.init(1), for: .horizontal)
  }
  required init?(coder: NSCoder) { nil }
  private var leads: Bool { !caption.isEmpty || icon != nil }
  private func hint() { let s = isMixed ? "Mixed" : placeholder; input.placeholderAttributedString = NSAttributedString(string: s, attributes: [.font: UI.font(), .foregroundColor: UI.dim]); input.setAccessibilityPlaceholderValue(s) }
  override var isEnabled: Bool { didSet { input.isEnabled = isEnabled; input.isEditable = isEnabled; window?.invalidateCursorRects(for: self) } }
  override func draw(_ r: NSRect) {
    let live = editing || showsFocus
    if !bare { box(pressed ? UI.fieldDown : UI.field, hovering || pressed ? UI.line : nil, focus: live) } else if live { ring() }
    cover(); if let n = icon { symbol(n, 12, pressed ? UI.accent : UI.dim)?.paint(in: NSRect(x: 0, y: 0, width: 24, height: bounds.height)) }
    // The unit stands right behind the number, and goes while it is typed over.
    if bare, suffix == "%", !named { write(suffix, UI.font(), UI.dim, in: NSRect(x: bounds.width - 20, y: 0, width: 12, height: bounds.height), .right) }
    else if !suffix.isEmpty, !editing, !isMixed, !named, !input.stringValue.isEmpty { let x = input.frame.minX + 2 + width(input.stringValue, UI.font()); write(suffix, UI.font(), input.textColor ?? UI.ink, in: NSRect(x: x, y: 0, width: max(0, bounds.width - x - (tailed ? 22 : 4)), height: bounds.height)) }
    // Where there is no room for number, word and arrow, the arrow waits until the pointer is here.
    let from = input.frame.minX + width(isMixed ? "Mixed" : input.stringValue + suffix, UI.font()) + 5, need = aside.map { width($0, UI.font(11)) } ?? 0, tight = !editing && !named && aside != nil && options != nil && !open && !hovering && bounds.width - 20 - from < need && bounds.width - 6 - from >= need
    if tight {} else if options != nil { if open || (hovering && isEnabled) { (open ? UI.raisedDown : UI.raisedHover).setFill(); NSBezierPath(roundedRect: arrow.insetBy(dx: 2, dy: 4), xRadius: 4, yRadius: 4).fill() }; symbol("chevron.down", 7, UI.dim)?.paint(in: arrow) }
    else if tailed { if open || hovering { (open ? UI.raisedDown : UI.raisedHover).setFill(); NSBezierPath(roundedRect: arrow.insetBy(dx: 2, dy: 4), xRadius: 4, yRadius: 4).fill() }; symbol(variable?.name == nil ? "hexagon" : hovering ? "tern.detach" : "hexagon.fill", 10, variable?.name == nil || hovering ? UI.dim : UI.accent)?.paint(in: arrow) }
    if named, let n = variable?.name { let q = chip, p = NSBezierPath(roundedRect: q.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4); (open ? UI.fieldDown : UI.panel).setFill(); p.fill(); UI.line.setStroke(); p.stroke(); write(ColourTag.fit(n, q.width - 8) { self.width($0, UI.font()) }, UI.font(), UI.ink, in: q.insetBy(dx: 4, dy: 0)) }
    else if !editing, let n = aside { let end = bounds.width - (tailed && !tight ? 20 : 6); if end - from >= need { write(n, UI.font(11), UI.dim, in: NSRect(x: from, y: 0, width: end - from, height: bounds.height), .right) } }
  }
  /// The whole label can be dragged, however long its word is.
  private lazy var lead: CGFloat = counts && leads ? 8 + max(16, icon == nil ? ceil(tag2.intrinsicContentSize.width) + (caption.count > 1 ? 6 : 0) : 0) : 0
  private var grip: NSRect { NSRect(x: 0, y: 0, width: lead, height: bounds.height) }
  private var arrow: NSRect { NSRect(x: bounds.width - 22, y: 0, width: tailed ? 20 : 0, height: bounds.height) }
  /// With Option the whole field can be dragged, not only its label.
  fileprivate var pulls: Bool { counts && isEnabled && !named && !isMixed && NSEvent.modifierFlags.contains(.option) && read(input.stringValue) != nil }
  private var keys: Any?
  /// The pointer changes when Option goes down or up over the field.
  private func listen(_ on: Bool) {
    if let k = keys { NSEvent.removeMonitor(k); keys = nil }; guard on, counts else { return }
    keys = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] e in guard let self, let w = self.window else { return e }; w.invalidateCursorRects(for: self); w.invalidateCursorRects(for: self.input); if self.pulls { NSCursor.resizeLeftRight.set() } else if self.input.frame.contains(self.convert(w.mouseLocationOutsideOfEventStream, from: nil)) { NSCursor.iBeam.set() }; return e } }
  deinit { if let k = keys { NSEvent.removeMonitor(k) } }
  override func resetCursorRects() { if pulls { addCursorRect(bounds, cursor: .resizeLeftRight); return }; if isEnabled, counts { addCursorRect(grip, cursor: .resizeLeftRight) }; if options != nil { addCursorRect(arrow, cursor: .arrow) } }
  override func hitTest(_ p: NSPoint) -> NSView? { let q = convert(p, from: superview); return bounds.contains(q) && (grip.contains(q) || arrow.contains(q) || named && chip.contains(q) || pulls) ? self : super.hitTest(p) }
  static func text(_ v: Double) -> String { let r = (v * 100).rounded() / 100; return r == r.rounded() && abs(r) < 1e15 ? String(Int(r)) : String(r) }
  private func clamp(_ v: Double) -> Double { min(max(v, range.lowerBound), range.upperBound) }
  private func show() { guard isEnabled, options != nil || variable != nil else { return }; if editing { window?.makeFirstResponder(nil) }
    if options == nil, let v = variable, v.name == nil { v.choose(self); return }
    let number = variable?.name == nil ? [] : [MenuEntry(numeric ? "Type a Number" : "Type text", icon: numeric ? "number" : "character") { [weak self] in guard let self else { return }; window?.makeKey(); window?.makeFirstResponder(input) }]
    let more = variable?.entries { [weak self] in self } ?? []; open = true; openMenu = MenuList.show((options.map { $0() + (more.isEmpty ? [] : [.separator]) } ?? []) + more + number, from: bounds, in: self) { [weak self] in self?.open = false; self?.untry?(); self?.unlisted?() }; openMenu?.rows.untry = { [weak self] in self?.untry?(); self?.unlisted?() } }
  override func mouseDown(with e: NSEvent) {
    guard isEnabled else { return }; if e.modifierFlags.contains(.command), let go = commanded { go(); return }
    let p = convert(e.locationInWindow, from: nil); if e.modifierFlags.contains(.shift), !codes.isEmpty, !editing, !grip.contains(p) { follow(); return }
    if arrow.contains(p) { if options == nil, let v = variable, v.name != nil { v.drop() } else { show() }; return }
    if named, chip.contains(p) { show(); return }
    if grip.contains(p), editing { window?.makeFirstResponder(nil) }
    let hold = e.modifierFlags.contains(.option); if hold, editing { window?.makeFirstResponder(nil) }
    guard counts, grip.contains(p) || hold, !isMixed, let (start, write) = read(input.stringValue), let w = window else { window?.makeFirstResponder(input); return }
    window?.makeFirstResponder(nil); pressed = true; defer { pressed = false }; let first = input.stringValue
    var at = w.convertPoint(toScreen: e.locationInWindow), v = start, moved = false, told = -1; let all = w.screen?.frame ?? w.frame
    var s = Scrub(start, at: at.y, above: all.maxY - at.y, below: at.y - all.minY); defer { if told >= 0 { Toast.clear() } }
    while let n = w.nextEvent(matching: [.leftMouseDragged, .leftMouseUp, .keyDown]) {
      if n.type == .keyDown { if n.keyCode == 53 { input.stringValue = first; if moved { if let untry { untry() } else { show(trial: start, first) } }; return }; continue }     // Escape puts it back
      // At the edge of the screen the pointer stands still, but the mouse goes on.
      let q = w.convertPoint(toScreen: n.locationInWindow), dx = q.x == at.x && n.type == .leftMouseDragged && (q.x <= all.minX + 1 || q.x >= all.maxX - 2) ? n.deltaX : q.x - at.x; at = q
      NSCursor.resizeLeftRight.set(); let was = v; v = clamp(s.move(dx, y: q.y, step: n.modifierFlags.contains(.shift) ? Prefs.step : Prefs.small)); input.stringValue = v == start ? first : write(v); if v != was { moved = true; show(trial: v, input.stringValue) }
      if moved, n.type == .leftMouseDragged, s.speed != told, let host = (w.parent ?? w).stage { told = s.speed; Toast.show("Scrubbing speed: \(Scrub.speeds[told].name)", .info, in: host, stay: 60) }
      if n.type == .leftMouseUp { if v != start { let k = Editor.refusals; if measure != nil { commit(input.stringValue) } else { scrubbed(v) }; if k != Editor.refusals { input.stringValue = first } } else if !moved { tapped?(); w.makeFirstResponder(input) }; return } }
  }
  override func mouseUp(with e: NSEvent) { if open { super.mouseUp(with: e) } }
  /// Sums are worked out in the engine, see `FieldSum`.
  static func evaluate(_ s: String, x: Double? = nil) -> Double? { FieldSum.evaluate(s, x: x) }
  static func sum(_ s: String, mixed: Bool) -> String? { FieldSum.about(s, mixed: mixed) }
  /// The number in a text, and how another one is written in its place.
  private func read(_ s: String) -> (value: Double, write: (Double) -> String)? { if let measure { return measure(s) }; return numeric ? Self.evaluate(s).map { ($0, Self.text) } : nil }
  /// Shows a number while it is dragged or stepped.
  private func show(trial v: Double, _ t: String) { if measure != nil { trying?(t) } else { scrubbing?(v) } }
  func controlTextDidBeginEditing(_ n: Notification) { begin() }
  private func begin() { if !editing { original = input.stringValue; editing = true; cancelled = false; stepped = false } }
  /// Where the caret was when the keyboard went elsewhere.
  private var caret: Int?
  /// Puts text where the caret is or was, and gives the field the keyboard.
  func insert(_ s: String) {
    let at = min(editing ? input.currentEditor().map { NSMaxRange($0.selectedRange) } ?? .max : caret ?? .max, (input.stringValue as NSString).length); window?.makeFirstResponder(input)
    guard let t = input.currentEditor() as? NSTextView else { return }; let r = NSRange(location: at, length: 0); t.setSelectedRange(r); t.insertText(s, replacementRange: r) }
  /// For tests: types a text over what stands there and leaves the field.
  func enter(_ s: String) { window?.makeFirstResponder(input); guard let t = input.currentEditor() as? NSTextView else { return }; t.selectAll(nil); t.insertText(s, replacementRange: NSRange(location: 0, length: (t.string as NSString).length)); window?.makeFirstResponder(nil) }
  /// For tests: what a drag over so many steps does, in ten parts. nil when the field can't be dragged. `hold` doesn't let go.
  func drag(by d: Double, hold: Bool = false) -> String? {
    guard counts, isEnabled, !isMixed, let (start, write) = read(input.stringValue) else { return nil }; let first = input.stringValue, to = clamp(start + d)
    for i in 1...10 { let v = i == 10 ? to : clamp((start + d * Double(i) / 10).rounded()); input.stringValue = v == start ? first : write(v); show(trial: v, input.stringValue) }; if hold { return input.stringValue }
    let k = Editor.refusals; if measure != nil { commit(input.stringValue) } else { scrubbed(to) }; if k != Editor.refusals { input.stringValue = first }; return input.stringValue }
  func controlTextDidEndEditing(_ n: Notification) {
    defer { ended?() }
    caret = (n.userInfo?["NSFieldEditor"] as? NSText).map { NSMaxRange($0.selectedRange) }
    let was = editing, sent = Double(original); editing = false; var kept = false
    defer { if stepped, !kept, sent != nil || measure != nil { if let untry { untry() } else { show(trial: sent ?? 0, original) } }; stepped = false }     // nothing changed after all, so the design goes back
    guard was, !cancelled else { if was { let t = input.stringValue != original; input.stringValue = original; if t { typed?(original) } }; return }
    guard input.stringValue != original else { return }
    if special?(input.stringValue) == true { isMixed = false; kept = true; return }
    // +10, *2 or 50% on layers that differ goes for each of them. A field that can't do that changes nothing: one number for all of them is not what was asked for.
    if counts, isMixed, let t = FieldSum.about(input.stringValue, mixed: true, share: numeric && suffix != "%") {
      guard let each else { input.stringValue = original; NSSound.beep(); return }
      let r = range; input.stringValue = ""; kept = true; each { min(max(Self.evaluate(t, x: $0) ?? $0, r.lowerBound), r.upperBound) }; return }
    if measure != nil, !isMixed, let t = Self.sum(input.stringValue, mixed: false), let (o, write) = read(original), let v = Self.evaluate(t, x: o) { input.stringValue = write(clamp(v)) }
    if numeric, !isMixed, let o = sent, let t = Self.sum(input.stringValue, mixed: false), let v = Self.evaluate(t, x: o) { input.stringValue = Self.text(clamp(v)) }
    if numeric, suffix != "%", input.stringValue.trimmingCharacters(in: .whitespaces).hasSuffix("%"), let o = sent, let v = Self.evaluate(input.stringValue) { input.stringValue = Self.text(clamp(o * v / 100)) }
    if numeric { guard let v = Self.evaluate(input.stringValue) else { input.stringValue = original; if !isMixed { NSSound.beep() }; return }
      input.stringValue = Self.text(clamp(v)) }
    if input.stringValue != original { let mixed = isMixed, k = Editor.refusals; isMixed = false; kept = true; commit(input.stringValue); if k != Editor.refusals, !editing { input.stringValue = original; isMixed = mixed } }
  }
  private func leave() { let w = window; w?.makeFirstResponder(nil); if let c = Self.returnFocus, c.window === w { w?.makeFirstResponder(c) } }
  func control(_ c: NSControl, textView t: NSTextView, doCommandBy s: Selector) -> Bool {
    if s == #selector(cancelOperation(_:)) { begin(); cancelled = true; let w = window as? SideWindow; leave(); w?.light(); return true }
    if s == #selector(insertNewline(_:)), let go = entered { go(); return true }
    if s == #selector(insertNewline(_:)) { begin(); leave(); return true }
    if s == #selector(insertTab(_:)) || s == #selector(insertBacktab(_:)) { window?.leave(input, s == #selector(insertTab(_:)) ? 1 : -1); return true }
    if s == #selector(insertTabIgnoringFieldEditor(_:)) { window?.walk(NSApp.currentEvent?.modifierFlags.contains(.shift) == true ? -1 : 1); return true }
    if options != nil, let e = NSApp.currentEvent, e.type == .keyDown, e.keyCode == 125, e.modifierFlags.contains(.option) { show(); return true }
    guard counts, !(isMixed && t.string.isEmpty), s == #selector(moveUp(_:)) || s == #selector(moveDown(_:)) || s == #selector(moveUpAndModifySelection(_:)) || s == #selector(moveDownAndModifySelection(_:)), special == nil || !t.string.contains(","), let (v, write) = read(t.string) else { return false }
    begin(); let up = s == #selector(moveUp(_:)) || s == #selector(moveUpAndModifySelection(_:)), big = s == #selector(moveUpAndModifySelection(_:)) || s == #selector(moveDownAndModifySelection(_:))
    let to = clamp(v + (up ? 1 : -1) * (big ? Prefs.step : Prefs.small)); t.string = write(to); t.selectAll(nil)
    if measure != nil ? trying != nil : scrubbing != nil && Double(original) != nil { stepped = true; show(trial: to, t.string) }     // the design follows; it is recorded once, when the field is left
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
    box(pressed ? UI.fieldDown : .clear, hovering || pressed ? UI.lineHover : UI.line, focus: focused); var x: CGFloat = 8
    if let n = follows == nil ? icon : "hexagon.fill" { symbol(n, follows == nil ? 12 : 10, follows == nil ? UI.ink : UI.accent)?.paint(in: NSRect(x: 0, y: 0, width: 24, height: bounds.height)); x = 24 }
    write(shown, UI.font(), isMixed ? UI.dim : UI.ink, in: NSRect(x: x, y: 0, width: bounds.width - x - 24, height: bounds.height))
    symbol("chevron.down", 7, UI.dim)?.paint(in: NSRect(x: bounds.width - 22, y: 0, width: 20, height: bounds.height))
  }
  private var shown: String { if let s = says { return s }; return isMixed ? "Mixed" : items.indices.contains(index) ? items[index] : "" }
  /// A name that doesn't fit is told in full.
  override func mouseEntered(with e: NSEvent) { super.mouseEntered(with: e); if width(shown, UI.font()) > bounds.width - (icon == nil ? 32 : 50) { Tooltip.schedule(shown, for: bounds, in: self) } }
  var entries: [MenuEntry] { items.enumerated().map { i, t in dividers.contains(i) ? .separator : { var m = MenuEntry(t, checked: i == index && !isMixed) { [weak self] in self?.choose(i) }; if tries != nil { m.tries = { [weak self] in self?.tries?(i) } }; return m }() } }
  /// Shows an entry on the canvas while the pointer rests on it, and takes that back.
  var tries: ((Int) -> Void)?, untry: (() -> Void)?
  private func choose(_ i: Int) { guard i != index || isMixed else { return }; index = i; pick(i) }
  /// Makes the entries when the list opens, instead of the plain ones.
  var custom: (() -> [MenuEntry])?
  /// Filters over a list with a search box.
  var sieve: (() -> MenuSieve)?
  /// Entries before all others, such as those for variables, and the variable that decides what is chosen here.
  var ahead: (() -> [MenuEntry])?
  /// Shows the name of that variable in place of the choice.
  var says: String? { didSet { needsDisplay = true; setAccessibilityValue(says ?? (items.indices.contains(index) ? items[index] : "")) } }
  var follows: String? { didSet { needsDisplay = true; toolTip = follows.map { (accessibilityLabel() ?? "") + "\nFollows " + $0 } ?? accessibilityLabel() } }
  private func show() { guard isEnabled, !items.isEmpty else { return }; pressed = true; let l = (ahead?() ?? []) + (custom?() ?? entries); openMenu = MenuList.show(l, from: bounds, in: self, search: l.count > searchAbove, sieve: l.count > searchAbove ? sieve?() : nil) { [weak self] in self?.untry?(); self?.pressed = false; self?.hovering = false }; openMenu?.rows.untry = untry }
  override func mouseDown(with e: NSEvent) { guard isEnabled else { return }; settle(); show() }
  override func keyDown(with e: NSEvent) { if [36, 49, 125, 126].contains(e.keyCode) { show() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { show(); return isEnabled }
}

/// Titled inspector group with a hairline above. Rows end where fields end; icons at the end of a row stand in a column of their own.
final class Group: NSStackView {
  static let left: CGFloat = 16, right: CGFloat = 8, icons: CGFloat = 32
  private let name = NSTextField(labelWithString: "")
  var title: String { get { name.stringValue } set { if newValue != name.stringValue { name.stringValue = newValue; setAccessibilityLabel(newValue) } } }
  init(_ title: String, _ rows: [NSView], accessory: NSView? = nil, lead: NSView? = nil) {
    super.init(frame: .zero); orientation = .vertical; alignment = .leading; spacing = 8; edgeInsets = NSEdgeInsets(top: 8, left: Self.left, bottom: rows.isEmpty ? 8 : 16, right: Self.right)
    name.stringValue = title; name.font = UI.font(11, .semibold); name.textColor = rows.isEmpty ? UI.dim : UI.ink; name.lineBreakMode = .byTruncatingTail; name.setContentCompressionResistancePriority(.init(1), for: .horizontal)
    let head = NSStackView(views: [lead ?? name, NSView()] + (accessory.map { [$0] } ?? [])); head.spacing = 4; head.heightAnchor.constraint(equalToConstant: 32).isActive = true
    for v in [head] + rows { addArrangedSubview(v); v.widthAnchor.constraint(equalTo: widthAnchor, constant: -Self.left - Self.right - (v === head || Self.ends(v) ? 0 : v is ValueRow || v is CodeBox || v is BoxModel || v is SizeRow ? 8 : Self.icons)).isActive = true }
    if !rows.isEmpty { setCustomSpacing(5, after: head) }; for (a, b) in zip(rows, rows.dropFirst()) where b is Captioned { setCustomSpacing(5, after: a) }
    setAccessibilityRole(.group); setAccessibilityLabel(title)
  }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) { UI.line.setFill(); NSRect(x: 0, y: isFlipped ? 0 : bounds.height - 1, width: bounds.width, height: 1).fill(); hand?.draw() }
  /// Groups with rows that can be highlighted and moved.
  private lazy var hand: RowHand? = arrangedSubviews.contains { $0 is PanelRow } ? RowHand(self) : nil
  private var watch: NSTrackingArea?
  override func updateTrackingAreas() { super.updateTrackingAreas(); if let w = watch { removeTrackingArea(w); watch = nil }; if hand != nil { let w = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self); addTrackingArea(w); watch = w } }
  override func mouseMoved(with e: NSEvent) { hand?.hover(convert(e.locationInWindow, from: nil)) }
  override func mouseExited(with e: NSEvent) { hand?.hover(nil) }
  override func mouseDown(with e: NSEvent) { if hand?.down(convert(e.locationInWindow, from: nil), e.modifierFlags) != true { super.mouseDown(with: e) } }
  override func mouseDragged(with e: NSEvent) { hand?.drag(convert(e.locationInWindow, from: nil)) }
  override func mouseUp(with e: NSEvent) { hand?.up() }
  /// Whether something in this row belongs into the column of icons.
  static func ends(_ v: NSView) -> Bool {
    if let b = v as? Button { return b.title.isEmpty }; if v is IconSlot || v is Shelf || (v as? PropertyRow)?.hasGear == true { return true }; if let c = v as? Captioned { return ends(c.row) }
    guard let s = v as? NSStackView else { return false }; return s.orientation == .vertical ? s.arrangedSubviews.contains(where: ends) : s.arrangedSubviews.last.map(ends) ?? false }
  /// One more row, right under the title.
  func lead(_ v: NSView) { insertArrangedSubview(v, at: 1); edgeInsets.bottom = 16; setCustomSpacing(5, after: arrangedSubviews[0]); v.widthAnchor.constraint(equalTo: widthAnchor, constant: -Self.left - Self.right - (Self.ends(v) ? 0 : Self.icons)).isActive = true }
  static func pair(_ a: NSView, _ b: NSView) -> NSStackView { let s = NSStackView(views: [a, b]); s.distribution = .fillEqually; s.spacing = 8; return s }
  /// Fields with one icon after them, which stands under those of the other rows.
  static func row(_ main: NSView, _ end: NSView?) -> NSStackView {
    main.setContentHuggingPriority(.init(1), for: .horizontal); let e = end ?? IconSlot(); e.widthAnchor.constraint(equalToConstant: 24).isActive = true; e.setContentHuggingPriority(.required, for: .horizontal)
    let s = NSStackView(views: [main, e]); s.distribution = .fill; s.spacing = 8; return s }
  /// Rows under one another, each as wide as it would be on its own in a group.
  static func column(_ l: [NSView]) -> NSStackView {
    let s = NSStackView(views: l), wide = l.contains(where: ends); s.orientation = .vertical; s.alignment = .leading; s.spacing = 8
    for v in l { v.widthAnchor.constraint(equalTo: s.widthAnchor, constant: wide && !ends(v) ? -icons : 0).isActive = true }; for (a, b) in zip(l, l.dropFirst()) where b is Captioned { s.setCustomSpacing(5, after: a) }; return s }
}
/// The empty place where a row has no icon.
final class IconSlot: NSView { override var intrinsicContentSize: NSSize { NSSize(width: 24, height: 24) } }
/// Fields with small grey words above them: one for the row, or one for each of two fields.
final class Captioned: NSStackView {
  let row: NSView; private(set) var words: [NSTextField] = []; private let head = NSView()
  func showWords() { head.isHidden = !Prefs.labels }
  init(_ titles: String..., row: NSView) {
    self.row = row; super.init(frame: .zero); orientation = .vertical; alignment = .leading; spacing = 3
    words = titles.map { let t = label($0, 11); t.setAccessibilityElement(false); return t }
    head.heightAnchor.constraint(equalToConstant: 16).isActive = true; head.isHidden = !Prefs.labels
    for v in [head, row] { addArrangedSubview(v); v.widthAnchor.constraint(equalTo: widthAnchor).isActive = true }
    for (i, t) in words.enumerated() { t.translatesAutoresizingMaskIntoConstraints = false; head.addSubview(t); t.centerYAnchor.constraint(equalTo: head.centerYAnchor).isActive = true
      if i == 0 { t.leadingAnchor.constraint(equalTo: head.leadingAnchor).isActive = true; t.trailingAnchor.constraint(lessThanOrEqualTo: head.trailingAnchor).isActive = true }
      else { // The second word starts where the second field does.
        var f = row as? NSStackView; if let s = f, let x = s.arrangedSubviews.first as? NSStackView, Group.ends(s) { f = x }
        if let s = f, s.arrangedSubviews.count > 1 { t.leadingAnchor.constraint(equalTo: s.arrangedSubviews[1].leadingAnchor).isActive = true } } } }
  required init?(coder: NSCoder) { nil }
}

/// Rounded selection and hover for layer rows. The list says which row the pointer is on.
final class LayerRow: NSTableRowView {
  var hover = false { didSet { if hover != oldValue { needsDisplay = true; showEye() } } }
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
  /// In Dev Mode the rows only say what there is.
  private var still: Bool { (superview as? LayerList)?.drags?.editor.handover.inspecting == true }
  /// Most rows are never pointed at, so the button is made when it is first needed.
  private func showEye() {
    let on = !still && toggle != nil && (hover || forced); if on, eye == nil { let b = Button("", icon: "eye", .ghost, size: .compact, help: "Show/hide") { [weak self] in self?.toggle?() }; addSubview(b); eye = b; needsLayout = true }
    eye?.isHidden = !on; eye?.icon = forced ? "eye.slash" : "eye"
    let shut = !still && lockable && (hover || locked); if shut, lock == nil { let b = Button("", icon: "lock.open", .ghost, size: .compact, help: "Lock or unlock layer (⇧⌘L)") {}; addSubview(b); lock = b; needsLayout = true }; lock?.isHidden = !shut; lock?.icon = locked ? "lock" : "lock.open" }
  /// The part of the row that is in view, when the list is scrolled sideways. The lit part and the buttons stay in it.
  private var sight: (from: CGFloat, to: CGFloat) { guard let c = (superview as? LayerList)?.enclosingScrollView?.contentView.bounds, c.width > 0 else { return (0, bounds.width) }; return (max(c.minX, 0), min(c.maxX, bounds.width)) }
  /// Keeps a long name from showing through the buttons.
  private lazy var pad: RowPad = { let p = RowPad(self); addSubview(p, positioned: .below, relativeTo: [lock, eye].compactMap { $0 }.first); return p }()
  func sighted() { needsLayout = true; needsDisplay = true }
  fileprivate var light: NSColor? {
    let list = superview as? LayerList, r = list?.row(for: self) ?? -1, inside = !isSelected && r >= 0 && list?.holds(r) == true; guard hover || isSelected || inside else { return nil }
    return isSelected ? UI.tint : hover ? UI.raised : UI.tint.withAlphaComponent(0.45) }
  override func layout() { super.layout(); let end = sight.to
    let on = [lock, eye].compactMap { $0 }.filter { !$0.isHidden }; if on.isEmpty { if subviews.contains(where: { $0 is RowPad }) { pad.isHidden = true } } else { pad.isHidden = false; pad.frame = NSRect(x: end - (on.contains { $0 === lock } ? 54 : 30), y: (bounds.height - 24) / 2, width: on.contains { $0 === lock } ? 50 : 26, height: 24); pad.needsDisplay = true }
    lock?.frame = NSRect(x: end - 52, y: ((bounds.height - 24) / 2).rounded(), width: 24, height: 24); eye?.frame = NSRect(x: end - 28, y: ((bounds.height - 24) / 2).rounded(), width: 24, height: 24) }
  override func drawBackground(in r: NSRect) {
    guard let light else { return }; light.setFill(); let s = sight
    NSBezierPath(roundedRect: NSRect(x: s.from + 12, y: (bounds.height - 24) / 2, width: s.to - s.from - 16, height: 24), xRadius: 5, yRadius: 5).fill()
  }
  override func drawSelection(in r: NSRect) {}
  /// Made just now by a suggestion: a blue dot at the end of the row.
  var isNew = false { didSet { if isNew != oldValue { needsDisplay = true; toolTip = isNew ? "New frame with auto layout" : nil } } }
  override func draw(_ r: NSRect) { super.draw(r); guard isNew, eye?.isHidden != false else { return }; UI.accent.setFill(); NSBezierPath(ovalIn: NSRect(x: sight.to - 19, y: (bounds.height - 6) / 2, width: 6, height: 6)).fill() }
  override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
}

private final class RowPad: NSView {
  private unowned let row: LayerRow
  init(_ r: LayerRow) { row = r; super.init(frame: .zero) }
  required init?(coder: NSCoder) { nil }
  override func hitTest(_ p: NSPoint) -> NSView? { nil }
  override func draw(_ r: NSRect) { UI.panel.setFill(); bounds.fill(); if let l = row.light { l.setFill(); NSBezierPath(roundedRect: NSRect(x: -8, y: 0, width: bounds.width + 8, height: bounds.height), xRadius: 5, yRadius: 5).fill() } }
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
    if bounds.width > bounds.height { (hover ? UI.faint : UI.lineHover).setFill(); NSBezierPath(roundedRect: NSRect(x: k.minX + 2, y: bounds.height - w - 3, width: max(k.width - 4, 12), height: w), xRadius: w / 2, yRadius: w / 2).fill(); return }
    (hover ? UI.faint : UI.lineHover).setFill(); NSBezierPath(roundedRect: NSRect(x: bounds.width - w - 3, y: k.minY + 2, width: w, height: max(k.height - 4, 12)), xRadius: w / 2, yRadius: w / 2).fill()
  }
}
