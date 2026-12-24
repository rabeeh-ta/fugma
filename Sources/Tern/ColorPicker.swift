import AppKit

/// Checkerboard under see-through colours.
enum Checker {
  static func draw(under c: NSColor, _ clip: NSBezierPath, _ r: NSRect) {
    guard c.alphaComponent < 0.999 else { return }
    NSGraphicsContext.saveGraphicsState(); clip.addClip(); NSColor.white.setFill(); r.fill(); UI.c(204, 206, 202).setFill(); let s: CGFloat = 4.5; var y = 0
    while CGFloat(y) * s < r.height { var x = y % 2; while CGFloat(x) * s < r.width { NSRect(x: r.minX + CGFloat(x) * s, y: r.minY + CGFloat(y) * s, width: s, height: s).fill(); x += 2 }; y += 1 }
    NSGraphicsContext.restoreGraphicsState()
  }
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
  static var format = 0
  private(set) var value: HSBA
  let area = ColorArea(), hue = ColorSlider(.hue), fade = ColorSlider(.opacity)
  private var committed: HSBA, entries: [Field] = [], opacity: Field?, format: Segmented!, usable: Bool, chips: ChipGrid?
  private let row = NSStackView()
  override var isFlipped: Bool { true }

  init(_ c: NSColor, alpha: Bool = true) {
    value = HSBA(c); committed = value; usable = alpha; if !alpha { value.a = 1; committed.a = 1 }; super.init(frame: .zero)
    let w: CGFloat = 256, pad: CGFloat = 12, inner = w - pad * 2; var y = pad
    func put(_ v: NSView, _ r: NSRect) { v.frame = r; addSubview(v) }
    put(area, NSRect(x: pad, y: y, width: inner, height: 156)); y += 168
    let dropper = Button("", icon: "eyedropper", .secondary, help: "Pick from the screen") { [weak self] in self?.sample() }
    put(dropper, NSRect(x: pad, y: y + (alpha ? 6 : 0), width: 28, height: 28))
    put(hue, NSRect(x: pad + 38, y: y + (alpha ? 0 : 4), width: inner - 38, height: 20)); if alpha { put(fade, NSRect(x: pad + 38, y: y + 20, width: inner - 38, height: 20)) }; y += alpha ? 52 : 40
    format = Segmented([.init("Hex"), .init("RGB"), .init("HSL")], index: Self.format, help: "Colour format"); format.pick = { [weak self] in Self.format = $0; self?.build() }
    put(format, NSRect(x: pad, y: y, width: alpha ? inner - 78 : inner, height: 28))
    if alpha { let f = Field(icon: "tern.opacity", suffix: "%", range: 0...100, help: "Opacity"); wire(f) { $0.a = $1 / 100 }; put(f, NSRect(x: w - pad - 70, y: y, width: 70, height: 28)); opacity = f }; y += 36
    row.distribution = .fillEqually; row.spacing = 8; put(row, NSRect(x: pad, y: y, width: inner, height: 28)); y += 28
    let own = Self.documentColors()
    if !own.isEmpty {
      let l = NSTextField(labelWithString: "In this file"); l.font = .systemFont(ofSize: 11, weight: .semibold); l.textColor = UI.dim; put(l, NSRect(x: pad - 2, y: y + 22, width: 150, height: 15))
      let g = ChipGrid(own); g.pick = { [weak self] c in guard let self else { return }; self.change { v in let a = v.a; v = HSBA(c, keeping: v); v.a = a }; self.finish() }; chips = g
      let s = PanelScroll(frame: NSRect(x: pad - 4, y: y + 42, width: inner + 12, height: min(g.tall, 120))); s.drawsBackground = false; s.hasVerticalScroller = g.tall > 120; s.verticalScroller = SlimScroller(); s.scrollerStyle = .overlay; g.frame = NSRect(x: 0, y: 0, width: inner + 8, height: g.tall); s.documentView = g; addSubview(s); y += 42 + s.frame.height - 4 }
    frame = NSRect(x: 0, y: 0, width: w, height: y + pad)
    area.changed = { [weak self] s, b in self?.change { $0.s = s; $0.b = b } }; hue.changed = { [weak self] h in self?.change { $0.h = h } }; fade.changed = { [weak self] a in self?.change { $0.a = a } }
    for v in [area, hue, fade] as [DragControl] { v.ended = { [weak self] in self?.finish() } }
    build(); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Colour picker")
  }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) { if chips != nil { UI.line.setFill(); NSRect(x: 1, y: row.frame.maxY + 11, width: bounds.width - 2, height: 1).fill() } }

  /// Shows a colour set elsewhere, for example by undo. Calls nothing.
  func sync(_ c: NSColor) {
    guard !area.dragging, !hue.dragging, !fade.dragging else { return }
    var n = HSBA(c, keeping: value); if !usable { n.a = 1 }
    if ColorField.hex(n.color) == ColorField.hex(value.color), abs(n.a - value.a) < 0.006 { return }   // same colour: keep the exact hue
    value = n; committed = n; refresh() }
  func change(_ f: (inout HSBA) -> Void) { let was = value; f(&value); guard value != was else { return }; refresh(); if value.color != was.color { preview(value.color) } }
  /// Ends one change. Dragging back to the start commits nothing.
  func finish() { guard value.color != committed.color else { committed = value; return }; let old = committed; committed = value; commit(value.color, old.color) }
  private func wire(_ f: Field, _ set: @escaping (inout HSBA, CGFloat) -> Void) {
    f.scrubbing = { [weak self] v in self?.change { set(&$0, CGFloat(v)) } }; f.scrubbed = { [weak self] _ in self?.finish() }
    f.commit = { [weak self] t in guard let v = Double(t) else { return }; self?.change { set(&$0, CGFloat(v)) }; self?.finish(); self?.refresh() } }
  private func build() {
    row.arrangedSubviews.forEach { $0.removeFromSuperview() }; entries = []
    func add(_ t: String, _ top: Double, _ help: String, _ set: @escaping (inout HSBA, CGFloat) -> Void) { let f = Field(t, range: 0...top, help: help); wire(f, set); entries.append(f) }
    func rgb(_ v: inout HSBA, _ k: Int, _ x: CGFloat) { let c = v.color; var p = [c.redComponent, c.greenComponent, c.blueComponent]; p[k] = x / 255; v = HSBA(NSColor(srgbRed: p[0], green: p[1], blue: p[2], alpha: v.a), keeping: v) }
    switch Self.format {
    case 1: for (k, n) in ["Red", "Green", "Blue"].enumerated() { add(String(n.prefix(1)), 255, n) { rgb(&$0, k, $1) } }
    case 2: add("H", 360, "Hue") { $0.h = $1 / 360 }
      add("S", 100, "Saturation") { let q = $0.hsl; $0 = HSBA(h: q.0, sl: $1 / 100, l: q.2, a: $0.a) }; add("L", 100, "Lightness") { let q = $0.hsl; $0 = HSBA(h: q.0, sl: q.1, l: $1 / 100, a: $0.a) }
    default: let f = Field("#", numeric: false, help: "Hex colour"); f.commit = { [weak self] t in guard let self else { return }
      if let c = ColorField.deep(t) { self.change { v in v = HSBA(c, keeping: v); if !self.usable { v.a = 1 } }; self.finish() } else if let c = ColorField.parse(t) { self.change { v in let a = v.a; v = HSBA(c, keeping: v); v.a = a }; self.finish() } else { NSSound.beep() }; self.refresh() }; entries = [f] }
    entries.forEach(row.addArrangedSubview); refresh()
  }
  private func refresh() {
    area.hue = value.h; area.point = (value.s, value.b); hue.value = value.h; fade.value = value.a; fade.base = value.color; let c = value.color
    opacity?.value = Field.text(Double(value.a * 100).rounded())
    let q = value.hsl, v: [CGFloat] = Self.format == 1 ? [c.redComponent * 255, c.greenComponent * 255, c.blueComponent * 255] : [q.0 * 360, q.1 * 100, q.2 * 100]
    if Self.format == 0 { entries.first?.value = ColorField.hex(c) } else { for (f, x) in zip(entries, v) { f.value = Field.text(Double(x).rounded()) } }
    chips?.current = ColorField.hex(c)
  }
  private func sample() {
    let p = Popup.current; p?.holding = true
    NSColorSampler().show { [weak self] c in p?.holding = false; p?.makeKey(); guard let self, let c else { return }; self.change { v in let a = v.a; v = HSBA(c, keeping: v); v.a = a }; self.finish() } }
}

/// A control changed by dragging or arrow keys. One drag, or one held key, ends exactly once.
class DragControl: Control {
  var ended: () -> Void = {}; private(set) var dragging = false; private var keyed = false
  func move(to p: NSPoint) {}
  func nudge(_ dx: CGFloat, _ dy: CGFloat) {}
  override var acceptsFirstResponder: Bool { isEnabled }
  override func mouseDown(with e: NSEvent) { guard isEnabled else { return }; settle(); dragging = true; pressed = true; move(to: convert(e.locationInWindow, from: nil)) }
  override func mouseDragged(with e: NSEvent) { if dragging { move(to: convert(e.locationInWindow, from: nil)) } }
  override func mouseUp(with e: NSEvent) { guard dragging else { return }; move(to: convert(e.locationInWindow, from: nil)); dragging = false; pressed = false; ended() }
  override func keyDown(with e: NSEvent) {
    let k: CGFloat = e.modifierFlags.contains(.shift) ? 0.1 : 0.01
    switch e.keyCode { case 123: nudge(-k, 0); case 124: nudge(k, 0); case 125: nudge(0, -k); case 126: nudge(0, k); default: super.keyDown(with: e); return }; keyed = true }
  override func keyUp(with e: NSEvent) { if keyed { keyed = false; ended() } else { super.keyUp(with: e) } }
  override func resignFirstResponder() -> Bool { if keyed { keyed = false; ended() }; return super.resignFirstResponder() }
  func knob(at p: NSPoint, _ fill: NSColor, _ size: CGFloat) {
    let r = NSRect(x: p.x - size / 2, y: p.y - size / 2, width: size, height: size), o = NSBezierPath(ovalIn: r)
    if focused { let f = NSBezierPath(ovalIn: r.insetBy(dx: -2, dy: -2)); UI.accent.setFill(); f.fill() }
    NSGraphicsContext.saveGraphicsState(); let s = NSShadow(); s.shadowBlurRadius = 3; s.shadowOffset = NSSize(width: 0, height: -1); s.shadowColor = NSColor.black.withAlphaComponent(0.4); s.set(); NSColor.white.setFill(); o.fill(); NSGraphicsContext.restoreGraphicsState()
    let i = NSBezierPath(ovalIn: r.insetBy(dx: pressed ? 2 : 2.5, dy: pressed ? 2 : 2.5)); Checker.draw(under: fill, i, r); fill.setFill(); i.fill(); NSColor.black.withAlphaComponent(0.14).setStroke(); i.lineWidth = 0.5; i.stroke()
  }
}

/// Saturation left to right, brightness bottom to top.
final class ColorArea: DragControl {
  var hue: CGFloat = 0 { didSet { needsDisplay = true } }; var point: (s: CGFloat, b: CGFloat) = (0, 0) { didSet { needsDisplay = true; setAccessibilityValue("Saturation \(Int((point.s * 100).rounded()))%, brightness \(Int((point.b * 100).rounded()))%") } }
  var changed: (CGFloat, CGFloat) -> Void = { _, _ in }
  init() { super.init(frame: .zero); toolTip = "Saturation and brightness"; setAccessibilityElement(true); setAccessibilityRole(.slider); setAccessibilityLabel("Saturation and brightness") }
  required init?(coder: NSCoder) { nil }
  override func mouseEntered(with e: NSEvent) { hovering = isEnabled }
  override func move(to p: NSPoint) { changed(min(max(p.x / bounds.width, 0), 1), 1 - min(max(p.y / bounds.height, 0), 1)) }
  override func nudge(_ dx: CGFloat, _ dy: CGFloat) { changed(min(max(point.s + dx, 0), 1), min(max(point.b + dy, 0), 1)) }
  override func draw(_ r: NSRect) {
    let p = NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7); NSGraphicsContext.saveGraphicsState(); p.addClip()
    NSGradient(starting: .init(srgbRed: 1, green: 1, blue: 1, alpha: 1), ending: HSBA(h: hue, s: 1, b: 1).color)?.draw(in: bounds, angle: 0)
    NSGradient(starting: UI.c(0, 0, 0, 0), ending: UI.c(0, 0, 0, 1))?.draw(in: bounds, angle: 90); NSGraphicsContext.restoreGraphicsState()
    let e = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6.5, yRadius: 6.5); (hovering ? UI.lineHover : UI.popoverEdge).setStroke(); e.stroke()
    knob(at: NSPoint(x: min(max(point.s * bounds.width, 9), bounds.width - 9), y: min(max((1 - point.b) * bounds.height, 9), bounds.height - 9)), HSBA(h: hue, s: point.s, b: point.b).color, pressed ? 17 : 15)
  }
}

final class ColorSlider: DragControl {
  enum Kind { case hue, opacity }
  let kind: Kind; var value: CGFloat = 0 { didSet { needsDisplay = true; setAccessibilityValue(kind == .hue ? "\(Int((value * 360).rounded())) degrees" : "\(Int((value * 100).rounded()))%") } }
  var base = NSColor.black { didSet { needsDisplay = true } }; var changed: (CGFloat) -> Void = { _ in }
  init(_ k: Kind) { kind = k; super.init(frame: .zero); toolTip = k == .hue ? "Hue" : "Opacity"; setAccessibilityElement(true); setAccessibilityRole(.slider); setAccessibilityLabel(toolTip) }
  required init?(coder: NSCoder) { nil }
  private var track: NSRect { NSRect(x: 0, y: (bounds.height - 10) / 2, width: bounds.width, height: 10) }
  // The knob stays inside the track, so its centre travels between the two inset ends.
  override func move(to p: NSPoint) { changed(min(max((p.x - 8) / (bounds.width - 16), 0), 1)) }
  override func nudge(_ dx: CGFloat, _ dy: CGFloat) { changed(min(max(value + dx + dy, 0), 1)) }
  override func accessibilityPerformIncrement() -> Bool { nudge(0.01, 0); ended(); return true }
  override func accessibilityPerformDecrement() -> Bool { nudge(-0.01, 0); ended(); return true }
  override func draw(_ r: NSRect) {
    let t = track, p = NSBezierPath(roundedRect: t, xRadius: 5, yRadius: 5), solid = base.withAlphaComponent(1)
    if kind == .opacity { Checker.draw(under: .clear, p, t) }
    let g = kind == .hue ? NSGradient(colors: (0...6).map { HSBA(h: CGFloat($0) / 6, s: 0.92, b: 0.96).color }) : NSGradient(starting: solid.withAlphaComponent(0), ending: solid); g?.draw(in: p, angle: 0)
    let e = NSBezierPath(roundedRect: t.insetBy(dx: 0.5, dy: 0.5), xRadius: 4.5, yRadius: 4.5); (hovering ? UI.lineHover : UI.popoverEdge).setStroke(); e.stroke()
    knob(at: NSPoint(x: 8 + value * (bounds.width - 16), y: bounds.midY), kind == .hue ? HSBA(h: value, s: 0.92, b: 0.96).color : base, pressed ? 17 : 15)
  }
}

/// Colours in rows of eight. Arrows move, Return picks.
final class ChipGrid: Control {
  let colors: [NSColor]; var pick: (NSColor) -> Void = { _ in }; var current = "" { didSet { needsDisplay = true } }
  private var hot: Int? { didSet { if hot != oldValue { needsDisplay = true } } }; private var cursor = 0 { didSet { needsDisplay = true; scrollToVisible(rect(cursor)) } }
  private let side: CGFloat = 22
  init(_ c: [NSColor]) { colors = c; super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Colours in this file") }
  required init?(coder: NSCoder) { nil }
  var tall: CGFloat { CGFloat((colors.count + 7) / 8) * 30 }
  private func rect(_ i: Int) -> NSRect { NSRect(x: 4 + CGFloat(i % 8) * 30, y: 4 + CGFloat(i / 8) * 30, width: side, height: side) }
  private func at(_ e: NSEvent) -> Int? { let p = convert(e.locationInWindow, from: nil); return colors.indices.first { rect($0).insetBy(dx: -4, dy: -4).contains(p) } }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) {
    for (i, c) in colors.enumerated() { let q = rect(i); guard q.intersects(r) else { continue }
      let p = NSBezierPath(roundedRect: q, xRadius: 5, yRadius: 5); Checker.draw(under: c, p, q); c.setFill(); p.fill(); let e = NSBezierPath(roundedRect: q.insetBy(dx: 0.5, dy: 0.5), xRadius: 4.5, yRadius: 4.5); UI.popoverEdge.setStroke(); e.stroke()
      if ColorField.hex(c) == current || i == hot || (focused && i == cursor) { let o = NSBezierPath(roundedRect: q.insetBy(dx: -2.25, dy: -2.25), xRadius: 7, yRadius: 7); o.lineWidth = 1.5; (i == hot && ColorField.hex(c) != current ? UI.lineHover : UI.accent).setStroke(); o.stroke() } }
  }
  override func mouseEntered(with e: NSEvent) { mouseMoved(with: e) }
  override func mouseMoved(with e: NSEvent) { let h = at(e); if h != hot { hot = h; if let h { Tooltip.schedule("#" + ColorField.hex(colors[h]), for: rect(h), in: self) } else { Tooltip.hide() } } }
  override func mouseExited(with e: NSEvent) { hot = nil; Tooltip.hide() }
  override func mouseDown(with e: NSEvent) { settle(); if let i = at(e) { cursor = i; pick(colors[i]) } }
  override func keyDown(with e: NSEvent) {
    switch e.keyCode { case 123: cursor = max(cursor - 1, 0); case 124: cursor = min(cursor + 1, colors.count - 1); case 125: cursor = min(cursor + 8, colors.count - 1); case 126: cursor = max(cursor - 8, 0); case 36, 49: pick(colors[cursor]); default: super.keyDown(with: e) } }
  override func accessibilityChildren() -> [Any]? { colors.indices.map { i in Part(self, .button, "#" + ColorField.hex(colors[i]), { [weak self] in self?.rect(i) ?? .zero }) { [weak self] in self.map { $0.pick($0.colors[i]) } } } }
}
