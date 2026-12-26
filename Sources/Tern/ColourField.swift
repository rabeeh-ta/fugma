import AppKit
import FigCodec

/// A variable or style that decides a colour from outside the layer.
struct ColourTag {
  var id: GUID, isStyle = false, name: String, worth = ""; var drop: (() -> Void)? = nil
  var help: String { [name, worth, isStyle ? "Shared style. Click to use another" : "Variable. Click to use another"].filter { !$0.isEmpty }.joined(separator: "\n") }
  static func fit(_ s: String, _ room: CGFloat, _ width: (String) -> CGFloat) -> String { NameFit.short(s, room, width) }
}
extension Editor {
  /// Counts changes that were asked for but not made. Whoever showed the new value already puts the old one back when it went up.
  static var refusals = 0 { didSet { PaintWindow.current?.refused() } }
  /// What the panel says of a variable that decides a colour.
  func tag(_ g: GUID?, _ c: [CGFloat], drop: (() -> Void)? = nil) -> ColourTag? {
    guard let g, let e = engine else { return nil }
    return ColourTag(id: g, name: e.sync { e.scene.modes.name(g) } ?? "Missing variable", worth: ColourCode.text(c, c.count > 3 ? c[3] : 1, .hex), drop: drop) }
}

/// The name of what decides a colour, in place of its code. Under the pointer it shows a way to let go.
final class NameTag: Control, Pickable {
  var source: ColourTag? { didSet { toolTip = source?.help; setAccessibilityLabel(source?.name); needsDisplay = true } }
  /// A small picture before the name, where no swatch stands beside it.
  var sample: ((NSRect) -> Void)? { didSet { needsDisplay = true } }
  var open: () -> Void = {}
  // Used where the name stands for a whole paint and has no swatch beside it.
  var spot = PickSpot(), colour = NSColor.white, preview: (NSColor) -> Void = { _ in }, commit: (NSColor) -> Void = { _ in }
  var chosen: NSColor { colour }; var sees: Bool { true }; var glows: Bool { get { pressed } set { pressed = newValue } }
  func show(picked c: NSColor) { colour = c; preview(c) }
  func finish(picked c: NSColor, from old: NSColor) { let k = Editor.refusals; colour = c; commit(c); if k != Editor.refusals { colour = old } }
  /// Stands on the ground of the row around it.
  var bare = false
  /// What a right click offers.
  var choices: (() -> [MenuEntry])?
  override func rightMouseDown(with e: NSEvent) { if let l = choices?(), !l.isEmpty { ContextMenu.show(l, at: e, in: self) } else { super.rightMouseDown(with: e) } }
  /// What the buttons beside it do, for assistive tools.
  var actions: [(String, () -> Void)] = []
  override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { PaintWindow.current?.lost(self) } }
  private var hot = false { didSet { if hot != oldValue { needsDisplay = true; Tooltip.schedule(hot ? (source?.isStyle == true ? "Detach style" : "Detach variable") : toolTip, for: hot ? out : bounds, in: self) } } }
  init() { super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.button); setContentHuggingPriority(.init(1), for: .horizontal); setContentCompressionResistancePriority(.init(1), for: .horizontal) }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: 60, height: UI.height) }
  override var acceptsFirstResponder: Bool { takesFocus }
  private var loose: Bool { source?.drop != nil && isEnabled }
  private var out: NSRect { NSRect(x: bounds.width - 24, y: 0, width: loose ? 24 : 0, height: bounds.height) }
  override func draw(_ r: NSRect) {
    if !bare || pressed || focused || hovering { box(pressed ? UI.fieldDown : hovering ? UI.fieldHover : UI.field, nil, focus: focused) }; guard let source else { return }
    var x: CGFloat = 8; if let sample { sample(NSRect(x: 6, y: bounds.midY - 8, width: 16, height: 16)); x = 29 }
    let shows = loose && (hovering || focused), room = bounds.width - x - (shows ? 24 : 8), f = UI.font()
    write(ColourTag.fit(source.name, room) { width($0, f) }, f, UI.ink, in: NSRect(x: x, y: 0, width: room, height: bounds.height))
    if shows { if hot { UI.raisedHover.setFill(); NSBezierPath(roundedRect: out.insetBy(dx: 2, dy: 4), xRadius: 4, yRadius: 4).fill() }; symbol("tern.detach", 12, hot ? UI.ink : UI.dim)?.paint(in: out) } }
  override func mouseEntered(with e: NSEvent) { super.mouseEntered(with: e); mouseMoved(with: e) }
  override func mouseMoved(with e: NSEvent) { hot = hovering && out.contains(convert(e.locationInWindow, from: nil)) }
  override func mouseExited(with e: NSEvent) { hot = false; super.mouseExited(with: e) }
  override func mouseDown(with e: NSEvent) { guard isEnabled else { return }; settle(); let off = out.contains(convert(e.locationInWindow, from: nil))
    if press(in: off ? out : bounds, { pressed = $0 && !off }) { if off { Tooltip.hide(); source?.drop?() } else { open() } } }
  override func keyDown(with e: NSEvent) { switch e.keyCode { case 36, 49, 76: open(); case 51, 117: if let d = source?.drop, isEnabled { d() } else { NSSound.beep() }; default: super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { open(); return isEnabled }
  override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? { ((source?.drop.map { [("Detach", $0)] } ?? []) + actions).map { t, f in NSAccessibilityCustomAction(name: t) { f(); return true } } }
}

/// Swatch, code and opacity in one row. When a variable or style decides the colour, its name stands where the code would.
final class ColorField: NSStackView {
  let hex = Field("", numeric: false, help: "Color"), alpha = Field("", suffix: "%", range: 0...100, help: "Opacity"), swatch = Swatch(), name = NameTag()
  /// A new colour, once per change. A new opacity goes to `alpha.commit`.
  var pick: (NSColor) -> Void = { _ in }
  /// Colour and opacity on every step of a drag, for drawing only. Never record undo here.
  var preview: ((NSColor) -> Void)?
  /// If set, the picker sends one colour with its opacity here instead of `pick` and `alpha.commit`.
  var commit: ((NSColor) -> Void)?
  /// The variable or style that decides the colour, and what happens when another is chosen. Without these the picker offers plain colours only.
  var source: ColourTag? { didSet { name.source = source; name.isHidden = source == nil; hex.isHidden = source != nil; tend() } }
  var spot = PickSpot()
  let room: NSLayoutConstraint
  /// Whether an opacity belongs to this colour.
  var hasAlpha = true { didSet { tend() } }
  /// The buttons beside it in the same row. `keeps` is for one that says something and so always shows.
  var extras: [(view: NSView, keeps: Bool)] = []
  init() {
    room = alpha.widthAnchor.constraint(equalToConstant: 54); super.init(frame: .zero); spacing = 0; hex.bare = true; alpha.bare = true; swatch.bare = true; name.bare = true; distribution = .fill
    hex.setContentHuggingPriority(.init(1), for: .horizontal); name.isHidden = true
    for v in [swatch, hex, name, alpha] { addArrangedSubview(v) }; setCustomSpacing(1, after: hex)
    room.isActive = true
    hex.commit = { [weak self] s in guard let self else { return }; let old = self.full, k = Editor.refusals; defer { if k != Editor.refusals { self.show(old) } }
      if let c = Self.deep(s) { self.show(c); if let f = self.commit { f(c) } else { self.pick(c.withAlphaComponent(1)); self.alpha.commit(self.alpha.value) } }
      else if let c = Self.parse(s) { self.swatch.color = c; self.hex.value = Self.hex(c); self.pick(c) } else { self.hex.value = self.swatch.color.map(Self.hex) ?? ""; NSSound.beep() } }
    // An opacity that is dragged or stepped shows at once, and is one change in the end, wherever this row stands.
    alpha.scrubbing = { [weak self] v in guard let self, let c = swatch.color else { return }; swatch.needsDisplay = true; preview?(c.withAlphaComponent(CGFloat(v / 100))) }
    alpha.scrubbed = { [weak self] v in self?.swatch.needsDisplay = true; self?.alpha.commit(Field.text(v)) }
    swatch.owner = self; name.open = { [weak self] in self?.swatch.open(library: true) }
  }
  required init?(coder: NSCoder) { nil }
  // A name gets the whole row: colour and opacity come back once it is detached.
  private func tend() { alpha.isHidden = !hasAlpha || source != nil; needsDisplay = true }
  override func draw(_ r: NSRect) {
    let p = NSBezierPath(roundedRect: bounds, xRadius: UI.radius, yRadius: UI.radius); UI.field.setFill(); p.fill()
    if !alpha.isHidden { UI.panel.setFill(); NSRect(x: alpha.frame.minX - 1, y: 0, width: 1, height: bounds.height).fill() } }
  func set(_ c: NSColor?, enabled: Bool) { swatch.isMixed = false; swatch.color = c; hex.value = c.map(Self.hex) ?? ""; swatch.isEnabled = enabled; hex.isEnabled = enabled; PaintWindow.follow(swatch) }
  /// The selected layers have different colours.
  func setMixed() { swatch.color = nil; swatch.isMixed = true; hex.isMixed = true; alpha.isMixed = true }
  var full: NSColor { (swatch.color ?? .white).withAlphaComponent(CGFloat(min(max(Double(alpha.value) ?? 100, 0), 100) / 100)) }
  func show(_ c: NSColor) { swatch.isMixed = false; swatch.color = c.withAlphaComponent(1); hex.value = Self.hex(c); alpha.value = Field.text(Double(c.alphaComponent * 100).rounded()); tend() }
  func finish(_ c: NSColor, from old: NSColor) {
    let k = Editor.refusals; defer { if k != Editor.refusals { show(old) } }; show(c); if let f = commit { f(c); return }
    if Self.hex(c) != Self.hex(old) { pick(c.withAlphaComponent(1)) } else { alpha.commit(alpha.value) }
  }
  static func hex(_ c: NSColor) -> String { let s = c.usingColorSpace(.sRGB) ?? c; return String(format: "%02X%02X%02X", Int((s.redComponent * 255).rounded()), Int((s.greenComponent * 255).rounded()), Int((s.blueComponent * 255).rounded())) }
  /// A colour that says how see-through it is: eight digits, rgba() and the like.
  static func deep(_ s: String) -> NSColor? { ColourCode.parse(long(s), in: Desk.profile).flatMap { f in f.alpha.map { NSColor(f.rgb + [$0]) } } }
  /// A colour that doesn't.
  /// "Figma will take the single F we entered, and assume we want to set the hex code to #FFFFFF": https://help.figma.com/hc/en-us/articles/30981948843927. Two letters are repeated the same way.
  static func long(_ s: String) -> String {
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines), h = t.hasPrefix("#") ? String(t.dropFirst()) : t; guard (1...2).contains(h.count), h.allSatisfy(\.isHexDigit) else { return s }; return String(repeating: h, count: 6 / h.count) }
  static func parse(_ s: String) -> NSColor? { ColourCode.parse(long(s), in: Desk.profile).flatMap { $0.alpha == nil ? NSColor($0.rgb) : nil } }
}

/// What an open picker has to know about the place it changes, beyond a colour.
struct PickSpot {
  /// Which place it is, such as "fillPaints 0". The picker finds the same place again after the panel was made anew or other layers were selected.
  var role = "", node: Node?, paint: (list: PaintList, at: Int)?
  /// The colour lies on the page, so its contrast can be told.
  var seen = false
  var follow: ((GUID) -> Void)?, wear: ((SharedStyle) -> Void)?
  /// The paint in hand, which is no layer's yet.
  weak var loose: (any LoosePaint)?
  var seat: PickSeat { PickSeat(role: role, list: paint?.list) }
}
/// A paint that is only in hand so far: the fill of the Paint tool, or the stroke the next line gets. `plain` takes a color or a gradient and nothing else.
protocol LoosePaint: AnyObject { var fill: LooseFill? { get }; var plain: Bool { get }; func change(_ c: PaintChange); func change(picture c: PictureChange) }
/// Whether it lies on layers already, so that it can be tried on the canvas and made into a style.
extension LoosePaint { var onLayers: Bool { (self as? SelectionPaint) != nil }; func attempt(_ c: PaintChange) { if let s = self as? SelectionPaint { s.attempt(c) } else { change(c) } } }
/// Something in the panel a picker can open from.
protocol Pickable: NSView { var spot: PickSpot { get }; var source: ColourTag? { get }; var chosen: NSColor { get }; var glows: Bool { get set }
  func show(picked c: NSColor); func finish(picked c: NSColor, from old: NSColor); var sees: Bool { get } }

/// A colour chip that opens the colour picker beside it.
final class Swatch: Control, Pickable {
  var color: NSColor? { didSet { needsDisplay = true; setAccessibilityValue(color.map { "#" + ColorField.hex($0) }) } }
  var isMixed = false { didSet { needsDisplay = true } }
  /// One call per change: a whole drag in the picker is one call.
  var pick: (NSColor) -> Void = { _ in }
  /// Every step of a drag.
  var preview: ((NSColor) -> Void)?
  /// Does something else than opening a picker.
  var tapped: ((_ clicks: Int) -> Void)?
  weak var owner: ColorField?
  /// Stands on the ground of the row around it.
  var bare = false
  init() { super.init(frame: .zero); toolTip = "Choose a color"; setAccessibilityElement(true); setAccessibilityRole(.colorWell); setAccessibilityLabel("Color") }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: UI.height, height: UI.height) }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) {
    if !bare || focused { box(pressed ? UI.fieldDown : hovering ? UI.fieldHover : UI.field, nil, focus: focused) }
    let q = NSRect(x: ((bounds.width - 16) / 2).rounded(), y: ((bounds.height - 16) / 2).rounded(), width: 16, height: 16), p = NSBezierPath(roundedRect: q, xRadius: 3.5, yRadius: 3.5)
    if let c = owner.map({ $0.alpha.isMixed || color == nil ? color : $0.full }) ?? color { Checker.split(c, p, q); let e = NSBezierPath(roundedRect: q.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3); UI.popoverEdge.setStroke(); e.stroke() }
    else { UI.dim.setStroke(); let l = NSBezierPath(); l.lineWidth = 1.5; l.lineCapStyle = .round
      if isMixed { l.move(to: NSPoint(x: q.midX - 4, y: q.midY)); l.line(to: NSPoint(x: q.midX + 4, y: q.midY)) } else { l.move(to: NSPoint(x: q.minX + 3, y: q.maxY - 3)); l.line(to: NSPoint(x: q.maxX - 3, y: q.minY + 3)) }; l.stroke() }
  }
  func open(library: Bool = false) { guard isEnabled else { return }; if let tapped { tapped(1); return }; PaintWindow.open(self, library: library) }
  override func mouseDown(with e: NSEvent) { guard isEnabled else { return }; settle(); if let tapped { tapped(e.clickCount) } else { open(library: source != nil) } }
  override func keyDown(with e: NSEvent) { if [36, 49, 125].contains(e.keyCode) { open(library: source != nil) } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { open(library: source != nil); return isEnabled }
  override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { PaintWindow.current?.lost(self) } }

  var spot: PickSpot { owner?.spot ?? PickSpot() }
  var source: ColourTag? { owner?.source }
  var chosen: NSColor { owner?.full ?? color ?? .white }
  var sees: Bool { owner != nil && owner?.hasAlpha == true }
  var glows: Bool { get { pressed } set { pressed = newValue } }
  func show(picked c: NSColor) { if let o = owner { o.show(c); o.preview?(c) } else { color = c; preview?(c) } }
  func finish(picked c: NSColor, from old: NSColor) { if let o = owner { o.finish(c, from: old) } else { let k = Editor.refusals; color = c; pick(c); if k != Editor.refusals { color = old } } }
}
