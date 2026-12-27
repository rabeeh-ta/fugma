import AppKit
import FigCodec

/// One property of a component, or one value of a variant property, in the panel: what it is, and what it is set to. A double click renames it, dragging moves it, a right click offers the rest, and Delete takes it away.
/// "Double-click a property name. Hover over a property to reveal handles. Right-click a property and click Delete property. Or, select a property and press delete." https://help.figma.com/hc/en-us/articles/5579474826519
final class PropertyRow: Control {
  let name: String, detail: String; private let icon: String, edit: (() -> Void)?, rename: (String) -> Void, move: ((Int) -> Void)?, erase: (() -> Void)?, menuName: String; private var gear: Button?, typing: Field?
  /// Rows that can change places with this one, from the top down.
  var peers: () -> [PropertyRow] = { [] }
  /// The pointer is on it, or left.
  var pointed: (Bool) -> Void = { _ in }
  private var from: NSPoint?, gap: Int?; private let mark = CALayer()
  override var hovering: Bool { didSet { if hovering != oldValue { gear?.isHidden = !(hovering || gear?.chosen == true); pointed(hovering) } } }
  init(_ name: String, _ detail: String, icon: String, what: String = "property", edit: (() -> Void)? = nil, rename: @escaping (String) -> Void, move: ((Int) -> Void)? = nil, erase: (() -> Void)? = nil) {
    self.name = name; self.detail = detail; self.icon = icon; self.edit = edit; self.rename = rename; self.move = move; self.erase = erase; menuName = what; super.init(frame: .zero)
    toolTip = detail.isEmpty ? name : "\(name): \(detail)"; setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(detail.isEmpty ? name : "\(name), \(detail)"); setAccessibilityHelp("Double-click to rename")
    if let edit { let b = Button("", icon: "slider.horizontal.3", .ghost, help: "Edit \(what)", run: edit); b.translatesAutoresizingMaskIntoConstraints = false; b.isHidden = true; addSubview(b); gear = b; NSLayoutConstraint.activate([b.trailingAnchor.constraint(equalTo: trailingAnchor), b.centerYAnchor.constraint(equalTo: centerYAnchor), b.widthAnchor.constraint(equalToConstant: 24)]) }
    var l = [NSAccessibilityCustomAction(name: "Rename") { [weak self] in self?.type(); return true }]; if let move { l += [NSAccessibilityCustomAction(name: "Move up") { [weak self] in self?.step(-1, move) ?? false }, NSAccessibilityCustomAction(name: "Move down") { [weak self] in self?.step(1, move) ?? false }] }; if let erase { l.append(NSAccessibilityCustomAction(name: "Delete \(what)") { erase(); return true }) }; setAccessibilityCustomActions(l) }
  required init?(coder: NSCoder) { nil }
  var hasGear: Bool { gear != nil }
  /// Looks like a field, which a single press opens. Only its left edge moves it then.
  var isField = false { didSet { needsDisplay = true } }
  /// Its settings are open.
  func opened(_ on: Bool, _ b: (Button) -> Void) { if let g = gear { g.chosen = on; g.isHidden = !(on || hovering); b(g) } }
  override var acceptsFirstResponder: Bool { isEnabled }
  override var intrinsicContentSize: NSSize { NSSize(width: 120, height: UI.height) }
  private func step(_ d: Int, _ f: (Int) -> Void) -> Bool { let l = peers(); guard let i = l.firstIndex(where: { $0 === self }), l.indices.contains(i + d) else { return false }; f(i + d); return true }

  override func draw(_ r: NSRect) {
    // The lit part reaches over the margins, as rows of fills do.
    if focused, !isField { UI.tint.setFill(); NSBezierPath(roundedRect: NSRect(x: -4, y: 0, width: bounds.width + 4, height: bounds.height), xRadius: UI.radius, yRadius: UI.radius).fill() }
    if move != nil, hovering || gap != nil { UI.dim.setFill(); for x in 0..<2 { for y in -1...1 { NSBezierPath(ovalIn: NSRect(x: 4 + CGFloat(x) * 4, y: bounds.midY + CGFloat(y) * 4 - 1, width: 2, height: 2)).fill() } } } else { symbol(icon, 11, UI.dim)?.paint(in: NSRect(x: -2, y: 0, width: 16, height: bounds.height)) }
    if isField, typing == nil { UI.field.setFill(); let q = NSBezierPath(roundedRect: NSRect(x: 16, y: 0, width: bounds.width - 16, height: bounds.height), xRadius: UI.radius, yRadius: UI.radius); q.fill(); if hovering { UI.line.setStroke(); q.stroke() } }
    guard typing == nil else { return }; let end = bounds.width - (gear == nil ? 2 : 28), left: CGFloat = isField ? 24 : 22, w = min(ceil(width(name, UI.font())) + 1, detail.isEmpty ? end - left : (end - left) * 0.62)
    write(name, UI.font(), UI.ink, in: NSRect(x: left, y: 0, width: w, height: bounds.height)); if !detail.isEmpty { write(detail, UI.font(11), UI.dim, in: NSRect(x: left + w + 8, y: 0, width: max(end - left - w - 8, 0), height: bounds.height), .right) } }
  override var clipsToBounds: Bool { get { false } set {} }

  // MARK: Mouse and keys
  override func mouseDown(with e: NSEvent) {
    guard isEnabled else { return }; let p = convert(e.locationInWindow, from: nil); settle(); if isField, p.x > 16 { type(); return }; window?.makeFirstResponder(self); if e.clickCount == 2 { type(); return }; from = p }
  override func mouseDragged(with e: NSEvent) {
    guard let from, move != nil, let up = superview else { return }; let p = convert(e.locationInWindow, from: nil); guard gap != nil || abs(p.y - from.y) > 3 else { return }; let l = peers(), y = up.convert(p, from: self).y; NSCursor.closedHand.set()
    // Before which of the others it would come. A stack counts from the bottom.
    let at = l.filter { up.isFlipped ? $0.frame.midY < y : $0.frame.midY > y }.count; gap = at; show(at, l, up); needsDisplay = true }
  private func show(_ at: Int, _ l: [PropertyRow], _ up: NSView) {
    up.wantsLayer = true; if mark.superlayer == nil { up.layer?.addSublayer(mark) }; mark.backgroundColor = UI.brand.cgColor; guard let first = l.first, let last = l.last else { return }
    let half: CGFloat = 4, y = at < l.count ? (up.isFlipped ? l[at].frame.minY - half : l[at].frame.maxY + half) : (up.isFlipped ? last.frame.maxY + half : last.frame.minY - half)
    CATransaction.begin(); CATransaction.setDisableActions(true); mark.frame = NSRect(x: first.frame.minX, y: y - 1, width: first.frame.width, height: 2); CATransaction.commit() }
  override func mouseUp(with e: NSEvent) {
    defer { from = nil; gap = nil; mark.removeFromSuperlayer(); NSCursor.arrow.set(); needsDisplay = true }
    guard let at = gap, let move, let i = peers().firstIndex(where: { $0 === self }) else { return }; let to = at > i ? at - 1 : at; if to != i { move(to) } }
  private var entries: [MenuEntry] { (edit.map { [MenuEntry("Edit \(menuName)", run: $0)] } ?? []) + [MenuEntry("Rename") { [weak self] in DispatchQueue.main.async { self?.type() } }] + (erase.map { [.separator, MenuEntry("Delete \(menuName)", shortcut: "⌫", destructive: true, run: $0)] } ?? []) }
  override func rightMouseDown(with e: NSEvent) { guard isEnabled else { return }; settle(); window?.makeFirstResponder(self); ContextMenu.show(entries, at: e, in: self) }
  override func accessibilityPerformShowMenu() -> Bool { MenuList.show(entries, from: bounds, in: self); return true }
  override func accessibilityPerformPress() -> Bool { if let edit { edit() } else { type() }; return true }
  override func keyDown(with e: NSEvent) {
    switch e.keyCode { case 51, 117: if let erase { erase() } else { NSSound.beep() }; case 36, 76: type(); case 49: edit?(); case 125, 126: let l = peers(), d = e.keyCode == 125 ? 1 : -1; if let i = l.firstIndex(where: { $0 === self }), l.indices.contains(i + d) { window?.makeFirstResponder(l[i + d]) }
    case 53: if let c = Field.returnFocus { window?.makeFirstResponder(c) }; default: super.keyDown(with: e) } }
  /// The name as a field, until Return, Escape or a click somewhere else.
  func type() {
    guard typing == nil, isEnabled else { return }; let f = Field(numeric: false, help: "Name of this \(menuName)"); f.value = name; f.translatesAutoresizingMaskIntoConstraints = false; addSubview(f); typing = f
    NSLayoutConstraint.activate([f.leadingAnchor.constraint(equalTo: leadingAnchor, constant: isField ? 16 : 14), f.trailingAnchor.constraint(equalTo: trailingAnchor, constant: gear == nil ? 0 : -28), f.centerYAnchor.constraint(equalTo: centerYAnchor), f.heightAnchor.constraint(equalToConstant: UI.height)])
    f.commit = { [weak self] t in guard let self else { return }; if t != name { rename(t) } }; f.ended = { [weak self, weak f] in DispatchQueue.main.async { f?.removeFromSuperview(); if self?.typing === f { self?.typing = nil }; self?.needsDisplay = true } }; needsDisplay = true; f.type() }
}

/// The property that decides a setting of a layer, as a pill in the section of that setting. A click switches to another one, the button beside it detaches it.
/// "You'll see a purple pill with the property name in the right sidebar. Click on the purple pill. Select an existing property of the same type." https://help.figma.com/hc/en-us/articles/5579474826519
final class PropertyPill: Control {
  private let name: String, choices: () -> [MenuEntry]
  init(_ name: String, help: String, menu: @escaping () -> [MenuEntry]) { self.name = name; choices = menu; super.init(frame: .zero); toolTip = help; setAccessibilityElement(true); setAccessibilityRole(.popUpButton); setAccessibilityLabel(help) }
  required init?(coder: NSCoder) { nil }
  override var acceptsFirstResponder: Bool { takesFocus }
  override var intrinsicContentSize: NSSize { NSSize(width: 60, height: UI.height) }
  override func draw(_ r: NSRect) {
    let w = min(ceil(width(name, UI.font(11, .medium))) + 32, bounds.width), q = NSRect(x: 0, y: 2, width: w, height: bounds.height - 4), p = NSBezierPath(roundedRect: q, xRadius: q.height / 2, yRadius: q.height / 2)
    UI.part.withAlphaComponent(pressed ? 0.28 : hovering || openMenu != nil ? 0.2 : 0.13).setFill(); p.fill(); if focused { let f = NSBezierPath(roundedRect: q.insetBy(dx: 0.5, dy: 0.5), xRadius: q.height / 2, yRadius: q.height / 2); UI.brand.setStroke(); f.stroke() }
    symbol("diamond", 9, UI.part)?.paint(in: NSRect(x: q.minX + 7, y: q.minY, width: 12, height: q.height)); write(name, UI.font(11, .medium), UI.part, in: NSRect(x: q.minX + 23, y: 0, width: q.width - 32, height: bounds.height)) }
  private func show() { openMenu = MenuList.show(choices(), from: bounds, in: self); needsDisplay = true }
  override func mouseDown(with e: NSEvent) { guard isEnabled else { return }; settle(); show() }
  override func rightMouseDown(with e: NSEvent) { mouseDown(with: e) }
  override func keyDown(with e: NSEvent) { if [36, 49, 125].contains(e.keyCode), isEnabled { show() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { guard isEnabled else { return false }; show(); return true }
  /// With its button.
  static func row(_ name: String, _ word: String, menu: @escaping () -> [MenuEntry], detach: @escaping () -> Void) -> NSStackView {
    Group.row(PropertyPill(name, help: "Component property for \(word): \(name)", menu: menu), Button("", icon: "xmark", .ghost, help: "Detach property", run: detach)) }
}

/// The name of a property beside its value, with one variant selected. A press on it opens it for typing:
/// "click on the property name in the Current variant section of the right sidebar and rename it" https://help.figma.com/hc/en-us/articles/39989625366423
final class AxisName: Control {
  let name: String; private let rename: (String) -> Void, words: NSTextField, typing = NameField()
  init(_ name: String, _ rename: @escaping (String) -> Void) {
    self.name = name; self.rename = rename; words = label(name, 12); super.init(frame: .zero)
    words.lineBreakMode = .byTruncatingTail; words.setContentCompressionResistancePriority(.init(1), for: .horizontal); words.translatesAutoresizingMaskIntoConstraints = false; addSubview(words)
    NSLayoutConstraint.activate([words.leadingAnchor.constraint(equalTo: leadingAnchor), words.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor), words.centerYAnchor.constraint(equalTo: centerYAnchor)])
    toolTip = name; setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(name); setAccessibilityHelp("Press to rename this property") }
  required init?(coder: NSCoder) { nil }
  override func hitTest(_ p: NSPoint) -> NSView? { let v = super.hitTest(p); return v === words ? self : v }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) { if hovering { UI.raised.setFill(); shape(0, UI.radius).fill() }; if focused { ring() } }
  override func mouseDown(with e: NSEvent) { guard isEnabled else { return }; settle(); if press(in: bounds, { pressed = $0 }) { type() } }
  override func keyDown(with e: NSEvent) { if [36, 76, 49].contains(e.keyCode), isEnabled { type() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { guard isEnabled else { return false }; type(); return true }
  func type() { Tooltip.hide(); typing.begin(name, help: "Name of this property", in: self, bounds) { [weak self] t in guard let self, t != name else { return }; rename(t) } }
}
