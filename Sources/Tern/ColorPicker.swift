import AppKit
import FigCodec

/// Checkerboard under see-through colours.
enum Checker {
  static func draw(under c: NSColor, _ clip: NSBezierPath, _ r: NSRect) {
    guard c.alphaComponent < 0.999 else { return }
    NSGraphicsContext.saveGraphicsState(); clip.addClip(); NSColor.white.setFill(); r.fill(); UI.c(204, 206, 202).setFill(); let s: CGFloat = 4.5; var y = 0
    while CGFloat(y) * s < r.height { var x = y % 2; while CGFloat(x) * s < r.width { NSRect(x: r.minX + CGFloat(x) * s, y: r.minY + CGFloat(y) * s, width: s, height: s).fill(); x += 2 }; y += 1 }
    NSGraphicsContext.restoreGraphicsState()
  }
  /// A small sample. A see-through colour is solid on the left and as it is on the right, so both can be told.
  static func split(_ c: NSColor, _ p: NSBezierPath, _ r: NSRect) {
    let c = c.seen; draw(under: c, p, r); c.setFill(); p.fill(); guard c.alphaComponent < 0.999 else { return }
    NSGraphicsContext.saveGraphicsState(); p.addClip(); c.withAlphaComponent(1).setFill(); NSRect(x: r.minX, y: r.minY, width: (r.width / 2).rounded(), height: r.height).fill(); NSGraphicsContext.restoreGraphicsState() }
}

/// A colour to choose from, and the variable it belongs to if there is one.
struct Chip { var color: NSColor; var name: String? = nil; var id: GUID? = nil }
struct Palette { var name: String, chips: [Chip] }
/// The colours chosen last, newest first, kept between designs.
enum RecentColours {
  private static let key = "recentColours", most = 24
  static var all: [NSColor] { (Share.store.stringArray(forKey: key) ?? []).compactMap { ColorField.deep($0) } }
  static func add(_ c: NSColor) { let t = ColorField.hex(c) + String(format: "%02X", Int((c.alphaComponent * 255).rounded())); var l = Share.store.stringArray(forKey: key) ?? []; guard l.first != t else { return }; l.removeAll { $0 == t }; Share.store.set([t] + l.prefix(most - 1), forKey: key) }
}

/// Hue, saturation, brightness and opacity, each 0...1. Kept apart from RGB so the hue survives greys and black.
struct HSBA: Equatable {
  var h: CGFloat, s: CGFloat, b: CGFloat, a: CGFloat
  init(h: CGFloat, s: CGFloat, b: CGFloat, a: CGFloat = 1) { self.h = h; self.s = s; self.b = b; self.a = a }
  init(_ c: NSColor, keeping old: HSBA? = nil) {
    let q = c.usingColorSpace(.sRGB) ?? .white, r = min(max(q.redComponent, 0), 1), g = min(max(q.greenComponent, 0), 1), u = min(max(q.blueComponent, 0), 1), hi = max(r, g, u), d = hi - min(r, g, u)
    b = hi; a = q.alphaComponent; s = hi > 0 ? d / hi : old?.s ?? 0
    if d < 1e-6 { h = old?.h ?? 0 } else { let t = hi == r ? (g - u) / d : hi == g ? (u - r) / d + 2 : (r - g) / d + 4; h = (t < 0 ? t + 6 : t) / 6 }
  }
  var color: NSColor {
    let k = (h >= 1 ? 0 : h) * 6, i = Int(k), f = k - CGFloat(i), p = b * (1 - s), q = b * (1 - s * f), t = b * (1 - s * (1 - f))
    let (r, g, u) = [(b, t, p), (q, b, p), (p, b, t), (p, q, b), (t, p, b), (b, p, q)][min(max(i, 0), 5)]; return NSColor(srgbRed: r, green: g, blue: u, alpha: a) }
  /// Hue, saturation and lightness, each 0...1.
  var hsl: (CGFloat, CGFloat, CGFloat) { let l = b * (1 - s / 2); return (h, l <= 0 || l >= 1 ? 0 : (b - l) / min(l, 1 - l), l) }
  init(h: CGFloat, sl: CGFloat, l: CGFloat, a: CGFloat) { let v = l + sl * min(l, 1 - l); self.init(h: h, s: v <= 0 ? 0 : 2 * (1 - l / v), b: v, a: a) }
}

/// Colour picker. `preview` follows every step of a drag; `commit` comes once when it ends, with the colour it started from.
final class ColorPicker: NSView {
  var preview: (NSColor) -> Void = { _ in }, commit: (_ new: NSColor, _ old: NSColor) -> Void = { _, _ in }
  /// Colours used in the open file, asked for each time a picker opens.
  static var documentColors: () -> [NSColor] = { [] }
  /// In which way colours are written, see `ColourCode.Format`.
  static var format = 0
  /// A variable's colour was chosen. Without this, its colour is taken and nothing follows it.
  var follow: ((GUID) -> Void)?
  /// After every change, also ones from outside.
  var moved: () -> Void = {}
  /// Sets of colours besides the ones on the page.
  var more: [Palette] = [] { didSet { showChips() } }
  private static var shown = "On this page"
  private(set) var value: HSBA
  let area = ColorArea(), hue = ColorSlider(.hue), fade = ColorSlider(.opacity)
  private var committed: HSBA, entries: [Field] = [], opacity: Field?, format: Dropdown!, usable: Bool, chips: ChipGrid?, sets: Dropdown?; private let shelf = PanelScroll(), inner: CGFloat = 208, own: [NSColor]
  private let row = CodeRow()
  override var isFlipped: Bool { true }

  init(_ c: NSColor, alpha: Bool = true) {
    own = Self.documentColors(); value = HSBA(c); committed = value; usable = alpha; if !alpha { value.a = 1; committed.a = 1 }; super.init(frame: .zero)
    let w: CGFloat = 240, pad: CGFloat = 16; var y = pad
    func put(_ v: NSView, _ r: NSRect) { v.frame = r; addSubview(v) }
    put(area, NSRect(x: pad, y: y, width: inner, height: inner)); y += inner + 12
    let dropper = Button("", icon: "eyedropper", .ghost, help: "Pick color (⌃C)") { [weak self] in self?.sample() }
    put(dropper, NSRect(x: pad - 4, y: y + (alpha ? 10 : -4), width: 24, height: 24))
    put(hue, NSRect(x: 52, y: y, width: w - pad - 52, height: 16)); if alpha { put(fade, NSRect(x: 52, y: y + 28, width: w - pad - 52, height: 16)) }; y += alpha ? 56 : 28
    format = Dropdown(help: "Color model"); format.items = ColourCode.Format.allCases.map(\.title); format.index = min(max(Self.format, 0), 4); format.pick = { [weak self] in Self.format = $0; self?.build() }
    put(format, NSRect(x: pad, y: y, width: 56, height: 24)); put(row, NSRect(x: pad + 64, y: y, width: inner - 64, height: 24)); y += 24
    if alpha { let f = Field("", suffix: "%", range: 0...100, help: "Opacity"); wire(f) { $0.a = $1 / 100 }; f.bare = true; opacity = f }
    if !own.isEmpty || !RecentColours.all.isEmpty {
      let d = Dropdown(help: "Color library"); put(d, NSRect(x: pad, y: y + 32, width: inner, height: 24)); sets = d; d.pick = { [weak self] i in guard let self else { return }; Self.shown = palettes[i].name; showChips() }
      shelf.frame = NSRect(x: pad - 4, y: y + 64, width: inner + 14, height: 96); shelf.drawsBackground = false; shelf.verticalScroller = SlimScroller(); shelf.scrollerStyle = .overlay; addSubview(shelf); y += 64 + 96 - 8 }
    frame = NSRect(x: 0, y: 0, width: w, height: y + pad)
    area.changed = { [weak self] s, b in self?.change { $0.s = s; $0.b = b } }; hue.changed = { [weak self] h in self?.change { $0.h = h } }; fade.changed = { [weak self] a in self?.change { $0.a = a } }
    for v in [area, hue, fade] as [DragControl] { v.ended = { [weak self] in self?.finish() } }
    build(); showChips(); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Color picker")
  }
  required init?(coder: NSCoder) { nil }
  private var palettes: [Palette] { [Palette(name: "On this page", chips: own.map { Chip(color: $0) }), Palette(name: "Recent", chips: RecentColours.all.map { Chip(color: $0) })].filter { !$0.chips.isEmpty } + more }
  private func showChips() {
    guard let sets else { return }; let l = palettes; sets.items = l.map(\.name); let i = l.firstIndex { $0.name == Self.shown } ?? 0; sets.index = i; guard l.indices.contains(i) else { return }
    let g = ChipGrid(l[i].chips); chips = g; g.frame = NSRect(x: 0, y: 0, width: inner + 8, height: max(g.tall, 1)); shelf.hasVerticalScroller = g.tall > 100; shelf.documentView = g; g.current = ColorField.hex(value.color)
    g.pick = { [weak self] c in guard let self else { return }; if let id = c.id, let f = follow { f(id); return }; set(c.color) } }
  /// Takes over a colour as one change. A see-through one brings its opacity along.
  func set(_ c: NSColor) { change { v in let a = v.a; v = HSBA(c, keeping: v); if c.alphaComponent > 0.999 || !usable { v.a = a } }; finish() }
  override func draw(_ r: NSRect) { if chips != nil { UI.line.setFill(); NSRect(x: 0, y: row.frame.maxY + 16, width: bounds.width, height: 1).fill() } }

  /// Shows a colour set elsewhere, for example by undo. Calls nothing.
  func sync(_ c: NSColor) {
    guard !area.dragging, !hue.dragging, !fade.dragging else { return }
    var n = HSBA(c, keeping: value); if !usable { n.a = 1 }
    if ColorField.hex(n.color) == ColorField.hex(value.color), abs(n.a - value.a) < 0.006 { return }   // same colour: keep the exact hue
    value = n; committed = n; refresh() }
  /// Puts the keyboard in the field for the code.
  func type() { if let f = entries.first?.subviews.compactMap({ $0 as? NSTextField }).first(where: \.isEditable) { window?.makeFirstResponder(f); f.currentEditor()?.selectAll(nil) } }
  func change(_ f: (inout HSBA) -> Void) { let was = value; f(&value); guard value != was else { return }; refresh(); if value.color != was.color { preview(value.color) } }
  /// Ends one change. Dragging back to the start commits nothing.
  func finish() { guard value.color != committed.color else { committed = value; return }; let old = committed, now = value, k = Editor.refusals; committed = now; commit(now.color, old.color)
    // Only what was really applied counts as used.
    if k == Editor.refusals { RecentColours.add(now.color) } else if value == now { value = old; committed = old; refresh() } }
  private func wire(_ f: Field, _ set: @escaping (inout HSBA, CGFloat) -> Void) {
    f.scrubbing = { [weak self] v in self?.change { set(&$0, CGFloat(v)) } }; f.scrubbed = { [weak self] _ in self?.finish() }
    f.commit = { [weak self] t in guard let v = Double(t) else { return }; self?.change { set(&$0, CGFloat(v)) }; self?.finish(); self?.refresh() } }
  private func build() {
    row.arrangedSubviews.forEach { $0.removeFromSuperview() }; entries = []
    func add(_ t: String, _ top: Double, _ help: String, _ set: @escaping (inout HSBA, CGFloat) -> Void) { let f = Field("", range: 0...top, help: help); wire(f, set); entries.append(f) }
    func rgb(_ v: inout HSBA, _ k: Int, _ x: CGFloat) { let c = v.color; var p = [c.redComponent, c.greenComponent, c.blueComponent]; p[k] = x / 255; v = HSBA(NSColor(srgbRed: p[0], green: p[1], blue: p[2], alpha: v.a), keeping: v) }
    let kind = ColourCode.Format(rawValue: Self.format) ?? .hex
    switch kind {
    case .rgb: for (k, n) in ["Red", "Green", "Blue"].enumerated() { add(String(n.prefix(1)), 255, n) { rgb(&$0, k, $1) } }
    case .hsb: add("H", 360, "Hue") { $0.h = $1 / 360 }; add("S", 100, "Saturation") { $0.s = $1 / 100 }; add("B", 100, "Brightness") { $0.b = $1 / 100 }
    case .hsl: add("H", 360, "Hue") { $0.h = $1 / 360 }
      add("S", 100, "Saturation") { let q = $0.hsl; $0 = HSBA(h: q.0, sl: $1 / 100, l: q.2, a: $0.a) }; add("L", 100, "Lightness") { let q = $0.hsl; $0 = HSBA(h: q.0, sl: q.1, l: $1 / 100, a: $0.a) }
    case .hex, .css: let f = Field("", numeric: false, help: "Any code or name: 22AA66, rgb(), hsl(), oklch(), oklab(), color(display-p3 1 0 0) or tomato"); f.commit = { [weak self] t in guard let self else { return }
      if let c = ColourCode.parse(ColorField.long(t), in: Desk.profile) { self.change { v in let a = v.a; v = HSBA(NSColor(c.rgb), keeping: v); v.a = self.usable ? c.alpha ?? a : 1 }; self.finish() } else { NSSound.beep() }; self.refresh() }; entries = [f] }
    entries.forEach { $0.bare = true; row.addArrangedSubview($0) }; if let o = opacity { row.addArrangedSubview(o) }; row.fit(entries, opacity); refresh()
  }
  private func refresh() {
    area.hue = value.h; area.point = (value.s, value.b); hue.value = value.h; fade.value = value.a; fade.base = value.color; let c = value.color
    opacity?.value = Field.text(Double(value.a * 100).rounded())
    let q = value.hsl, kind = ColourCode.Format(rawValue: Self.format) ?? .hex, v: [CGFloat]
    switch kind {
    case .hex: v = []; entries.first?.value = ColorField.hex(c); case .css: v = []; entries.first?.value = ColourCode.text(c.parts, value.a, .css)
    case .rgb: v = [c.redComponent * 255, c.greenComponent * 255, c.blueComponent * 255]; case .hsl: v = [q.0 * 360, q.1 * 100, q.2 * 100]; case .hsb: v = [value.h * 360, value.s * 100, value.b * 100] }
    for (f, x) in zip(entries, v) { f.value = Field.text(Double(x).rounded()) }
    chips?.current = ColorField.hex(c); moved()
  }
  /// A picked color may bring along what it comes from, or be made into a style or variable. Without these only the color is taken.
  var take: ((ColorOrigin) -> Bool)?, make: (() -> Void)?
  func sample() {
    if let e = (NSApp.delegate as? App)?.editor, e.engine != nil, e.canvas.page != nil, e.canvas.window != nil, !e.canvas.isHiddenOrHasHiddenAncestor {
      Dropper.start(e) { [weak self] x in self?.window?.makeKey(); guard let self, let x else { return }; if x.way == .origin, let o = x.origin, take?(o) == true { return }
        change { v in let a = v.a; v = HSBA(x.color, keeping: v); v.a = a }; finish(); if x.way == .make { make?() } }; return }
    let p = Popup.current; p?.holding = true
    NSColorSampler().show { [weak self] c in p?.holding = false; p?.makeKey(); guard let self, let c else { return }; let q = c.numbers(in: Desk.profile) ?? c; self.change { v in let a = v.a; v = HSBA(q, keeping: v); v.a = a }; self.finish() } }
}

/// The code of a color and its opacity as one gray box with a gap between the parts.
final class CodeRow: NSStackView {
  private var widths: [NSLayoutConstraint] = []
  init() { super.init(frame: .zero); spacing = 1; distribution = .fill; translatesAutoresizingMaskIntoConstraints = true }
  required init?(coder: NSCoder) { nil }
  func fit(_ l: [Field], _ o: Field?) { NSLayoutConstraint.deactivate(widths); widths = l.dropFirst().map { $0.widthAnchor.constraint(equalTo: l[0].widthAnchor) }; if let o { widths.append(o.widthAnchor.constraint(equalToConstant: l.count > 1 ? 45 : 54)) }; NSLayoutConstraint.activate(widths); needsDisplay = true }
  override func layout() { super.layout(); needsDisplay = true }
  override func draw(_ r: NSRect) { let p = NSBezierPath(roundedRect: bounds, xRadius: UI.radius, yRadius: UI.radius); UI.field.setFill(); p.fill(); UI.popover.setFill(); for v in arrangedSubviews.dropFirst() { NSRect(x: v.frame.minX - 1, y: 0, width: 1, height: bounds.height).fill() } }
}

/// A control changed by dragging or arrow keys. One drag, or one held key, ends exactly once.
class DragControl: Control {
  var ended: () -> Void = {}; private(set) var dragging = false; private var keyed = false
  func move(to p: NSPoint) {}
  func nudge(_ dx: CGFloat, _ dy: CGFloat) {}
  /// The ring around the knob is for the keyboard only.
  private(set) var byKeys = false { didSet { if byKeys != oldValue { needsDisplay = true } } }
  override func becomeFirstResponder() -> Bool { byKeys = NSApp.currentEvent?.type == .keyDown; return super.becomeFirstResponder() }
  override var acceptsFirstResponder: Bool { isEnabled }
  override func mouseDown(with e: NSEvent) { guard isEnabled else { return }; byKeys = false; settle(); dragging = true; pressed = true; move(to: convert(e.locationInWindow, from: nil)) }
  override func mouseDragged(with e: NSEvent) { if dragging { move(to: convert(e.locationInWindow, from: nil)) } }
  override func mouseUp(with e: NSEvent) { guard dragging else { return }; move(to: convert(e.locationInWindow, from: nil)); dragging = false; pressed = false; ended() }
  override func keyDown(with e: NSEvent) {
    let k: CGFloat = e.modifierFlags.contains(.shift) ? 0.1 : 0.01
    byKeys = true
    switch e.keyCode { case 123: nudge(-k, 0); case 124: nudge(k, 0); case 125: nudge(0, -k); case 126: nudge(0, k); default: super.keyDown(with: e); return }; keyed = true }
  override func keyUp(with e: NSEvent) { if keyed { keyed = false; ended() } else { super.keyUp(with: e) } }
  override func resignFirstResponder() -> Bool { if keyed { keyed = false; ended() }; return super.resignFirstResponder() }
  func knob(at p: NSPoint, _ fill: NSColor, _ size: CGFloat) {
    let r = NSRect(x: p.x - size / 2, y: p.y - size / 2, width: size, height: size), o = NSBezierPath(ovalIn: r)
    if focused, byKeys { let f = NSBezierPath(ovalIn: r.insetBy(dx: -2, dy: -2)); UI.accent.setFill(); f.fill() }
    NSGraphicsContext.saveGraphicsState(); let s = NSShadow(); s.shadowBlurRadius = 3; s.shadowOffset = NSSize(width: 0, height: -1); s.shadowColor = NSColor.black.withAlphaComponent(0.4); s.set(); NSColor.white.setFill(); o.fill(); NSGraphicsContext.restoreGraphicsState()
    let i = NSBezierPath(ovalIn: r.insetBy(dx: pressed ? 3.5 : 4, dy: pressed ? 3.5 : 4)); Checker.draw(under: fill, i, r); fill.seen.setFill(); i.fill(); NSColor.black.withAlphaComponent(0.14).setStroke(); i.lineWidth = 0.5; i.stroke()
  }
}

/// Saturation left to right, brightness bottom to top.
final class ColorArea: DragControl {
  var hue: CGFloat = 0 { didSet { needsDisplay = true } }; var point: (s: CGFloat, b: CGFloat) = (0, 0) { didSet { needsDisplay = true; setAccessibilityValue("Saturation \(Int((point.s * 100).rounded()))%, brightness \(Int((point.b * 100).rounded()))%") } }
  var changed: (CGFloat, CGFloat) -> Void = { _, _ in }
  /// Which colours stand out enough. The line shows where that ends, and dots cover the ones that don't.
  var field: ContrastField? { didSet { if field != oldValue { edges = field?.curves(48) ?? []; needsDisplay = true } } }; private var edges: [[CGPoint]] = []
  init() { super.init(frame: .zero); toolTip = "Saturation and brightness"; setAccessibilityElement(true); setAccessibilityRole(.slider); setAccessibilityLabel("Saturation and brightness") }
  required init?(coder: NSCoder) { nil }
  override func mouseEntered(with e: NSEvent) { hovering = isEnabled }
  override func move(to p: NSPoint) { changed(min(max(p.x / bounds.width, 0), 1), 1 - min(max(p.y / bounds.height, 0), 1)) }
  override func nudge(_ dx: CGFloat, _ dy: CGFloat) { changed(min(max(point.s + dx, 0), 1), min(max(point.b + dy, 0), 1)) }
  private func limits() {
    guard let f = field else { return }; let w = bounds.width, h = bounds.height, pale = NSBezierPath(), dark = NSBezierPath(); var x: CGFloat = 5, odd = false
    while x < w { let s = x / w, e = f.borders(s); var y: CGFloat = odd ? 5 : 9; while y < h { let b = 1 - y / h
          if b > e.dark ?? -1, b < e.light ?? 2 { (b * (1 - s / 2) > 0.62 ? dark : pale).appendOval(in: NSRect(x: x - 0.9, y: y - 0.9, width: 1.8, height: 1.8)) }; y += 8 }; x += 8; odd.toggle() }
    NSColor.white.withAlphaComponent(0.6).setFill(); pale.fill(); NSColor.black.withAlphaComponent(0.4).setFill(); dark.fill()
    let l = NSBezierPath(); l.lineJoinStyle = .round; for c in edges { for (i, q) in c.enumerated() { let o = NSPoint(x: q.x * w, y: (1 - q.y) * h); if i == 0 { l.move(to: o) } else { l.line(to: o) } } }
    NSColor.black.withAlphaComponent(0.35).setStroke(); l.lineWidth = 3; l.stroke(); NSColor.white.setStroke(); l.lineWidth = 1.5; l.stroke() }
  override func draw(_ r: NSRect) {
    let p = NSBezierPath(roundedRect: bounds, xRadius: UI.radius, yRadius: UI.radius); NSGraphicsContext.saveGraphicsState(); p.addClip()
    NSGradient(starting: NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1).seen, ending: HSBA(h: hue, s: 1, b: 1).color.seen)?.draw(in: bounds, angle: 0)
    NSGradient(starting: UI.c(0, 0, 0, 0), ending: UI.c(0, 0, 0, 1))?.draw(in: bounds, angle: 90); limits(); NSGraphicsContext.restoreGraphicsState()
    let e = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: UI.radius - 0.5, yRadius: UI.radius - 0.5); (hovering ? UI.lineHover : UI.popoverEdge).setStroke(); e.stroke()
    knob(at: NSPoint(x: min(max(point.s * bounds.width, 9), bounds.width - 9), y: min(max((1 - point.b) * bounds.height, 9), bounds.height - 9)), HSBA(h: hue, s: point.s, b: point.b).color, 16)
  }
}

final class ColorSlider: DragControl {
  enum Kind { case hue, opacity }
  let kind: Kind; var value: CGFloat = 0 { didSet { needsDisplay = true; setAccessibilityValue(kind == .hue ? "\(Int((value * 360).rounded())) degrees" : "\(Int((value * 100).rounded()))%") } }
  var base = NSColor.black { didSet { needsDisplay = true } }; var changed: (CGFloat) -> Void = { _ in }
  init(_ k: Kind) { kind = k; super.init(frame: .zero); toolTip = k == .hue ? "Hue" : "Opacity"; setAccessibilityElement(true); setAccessibilityRole(.slider); setAccessibilityLabel(toolTip) }
  required init?(coder: NSCoder) { nil }
  private var track: NSRect { NSRect(x: 0, y: (bounds.height - 16) / 2, width: bounds.width, height: 16) }
  // The knob stays inside the track, so its centre travels between the two inset ends.
  override func move(to p: NSPoint) { changed(min(max((p.x - 8) / (bounds.width - 16), 0), 1)) }
  // One degree of the hue, or one hundredth.
  override func nudge(_ dx: CGFloat, _ dy: CGFloat) { let k: CGFloat = kind == .hue ? 100 / 360 : 1; changed(min(max(value + (dx + dy) * k, 0), 1)) }
  override func accessibilityPerformIncrement() -> Bool { nudge(0.01, 0); ended(); return true }
  override func accessibilityPerformDecrement() -> Bool { nudge(-0.01, 0); ended(); return true }
  override func draw(_ r: NSRect) {
    let t = track, p = NSBezierPath(roundedRect: t, xRadius: 8, yRadius: 8), solid = base.withAlphaComponent(1).seen
    if kind == .opacity { Checker.draw(under: .clear, p, t) }
    let g = kind == .hue ? NSGradient(colors: (0...6).map { HSBA(h: CGFloat($0) / 6, s: 1, b: 1).color.seen }) : NSGradient(starting: solid.withAlphaComponent(0), ending: solid); g?.draw(in: p, angle: 0)
    let e = NSBezierPath(roundedRect: t.insetBy(dx: 0.5, dy: 0.5), xRadius: 7.5, yRadius: 7.5); (hovering ? UI.lineHover : UI.popoverEdge).setStroke(); e.stroke()
    knob(at: NSPoint(x: 8 + value * (bounds.width - 16), y: bounds.midY), kind == .hue ? HSBA(h: value, s: 1, b: 1).color : base, 16)
  }
}

/// Colours in rows of nine. Arrows move, Return picks.
final class ChipGrid: Control {
  let colors: [Chip]; var pick: (Chip) -> Void = { _ in }; var current = "" { didSet { needsDisplay = true } }
  private var hot: Int? { didSet { if hot != oldValue { needsDisplay = true } } }; private var cursor = 0 { didSet { needsDisplay = true; scrollToVisible(rect(cursor)) } }
  private let side: CGFloat = 16
  init(_ c: [Chip]) { colors = c; super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Colors") }
  required init?(coder: NSCoder) { nil }
  var tall: CGFloat { CGFloat((colors.count + 8) / 9) * 24 }
  private func rect(_ i: Int) -> NSRect { NSRect(x: 4 + CGFloat(i % 9) * 24, y: 4 + CGFloat(i / 9) * 24, width: side, height: side) }
  private func said(_ i: Int) -> String { let c = colors[i], t = ColourCode.text(c.color.parts, c.color.alphaComponent, .hex); return c.name.map { $0 + "\n" + t } ?? t }
  private func at(_ e: NSEvent) -> Int? { let p = convert(e.locationInWindow, from: nil); return colors.indices.first { rect($0).insetBy(dx: -4, dy: -4).contains(p) } }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) {
    for (i, k) in colors.enumerated() { let c = k.color, q = rect(i); guard q.intersects(r) else { continue }
      let p = NSBezierPath(roundedRect: q, xRadius: 3, yRadius: 3); Checker.split(c, p, q); let e = NSBezierPath(roundedRect: q.insetBy(dx: 0.5, dy: 0.5), xRadius: 2.5, yRadius: 2.5); UI.popoverEdge.setStroke(); e.stroke()
      if ColorField.hex(c) == current || i == hot || (focused && i == cursor) { let o = NSBezierPath(roundedRect: q.insetBy(dx: -2.25, dy: -2.25), xRadius: 5, yRadius: 5); o.lineWidth = 1.5; (i == hot && ColorField.hex(c) != current ? UI.lineHover : UI.accent).setStroke(); o.stroke() } }
  }
  override func mouseEntered(with e: NSEvent) { mouseMoved(with: e) }
  override func mouseMoved(with e: NSEvent) { let h = at(e); if h != hot { hot = h; if let h { Tooltip.schedule(said(h), for: rect(h), in: self) } else { Tooltip.hide() } } }
  override func mouseExited(with e: NSEvent) { hot = nil; Tooltip.hide() }
  override func mouseDown(with e: NSEvent) { settle(); if let i = at(e) { cursor = i; pick(colors[i]) } }
  override func keyDown(with e: NSEvent) {
    switch e.keyCode { case 123: cursor = max(cursor - 1, 0); case 124: cursor = min(cursor + 1, colors.count - 1); case 125: cursor = min(cursor + 9, colors.count - 1); case 126: cursor = max(cursor - 9, 0); case 36, 49: pick(colors[cursor]); default: super.keyDown(with: e) } }
  override func accessibilityChildren() -> [Any]? { kept(colors.indices.map { i in Part(self, .button, said(i), { [weak self] in self?.rect(i) ?? .zero }) { [weak self] in self.map { $0.pick($0.colors[i]) } } }) }
}
