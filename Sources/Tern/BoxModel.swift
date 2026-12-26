import AppKit
import FigCodec

/// A layer as boxes in each other: the space to the frame it is in, its border, its padding, and in the middle its size. Click a number to copy it.
/// https://help.figma.com/hc/en-us/articles/15023202277399
final class BoxModel: Control {
  /// One ring of it, from the outside in. `values`: top, right, bottom, left. nil where a layer has no such thing.
  private struct Ring { let name: String, values: [CGFloat]?, side: CGFloat, top: CGFloat }
  private let rings: [Ring], title: String, middle: CGSize; private var hot: Int? { didSet { if hot != oldValue { needsDisplay = true } } }; private var copied: Int?
  private static let sides = ["top", "right", "bottom", "left"], head: CGFloat = 18
  /// Without `border` and `padding` only the space around it is shown, as for a text.
  init(_ b: Specs.Box, parent: String?, size: CGSize, whole: Bool = true) {
    middle = size; title = parent.map { "Inside \($0)" } ?? "On the page"
    rings = [Ring(name: "Margin", values: b.margin, side: whole ? 28 : 58, top: whole ? 24 : 28)] + (whole ? [Ring(name: "Border", values: b.border, side: 20, top: 20), Ring(name: "Padding", values: b.padding, side: 22, top: 22)] : [])
    super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Box model, \(title)") }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: Self.head + rings.reduce(0) { $0 + $1.top * 2 } + 34 + 1) }
  /// The box of a ring. The one after the last is the layer's content.
  private func box(_ i: Int) -> NSRect { var r = NSRect(x: 0.5, y: Self.head + 0.5, width: bounds.width - 1, height: bounds.height - Self.head - 1); for k in rings.prefix(i) { r = r.insetBy(dx: k.side, dy: k.top) }; return r }
  /// Where the number of a side stands: `i` counts four for each ring.
  private func zone(_ i: Int) -> NSRect {
    let o = box(i / 4), n = box(i / 4 + 1); return [NSRect(x: n.minX, y: o.minY + 1, width: n.width, height: n.minY - o.minY - 2), NSRect(x: n.maxX + 1, y: n.midY - 11, width: o.maxX - n.maxX - 2, height: 22), NSRect(x: n.minX, y: n.maxY + 1, width: n.width, height: o.maxY - n.maxY - 2), NSRect(x: o.minX + 1, y: n.midY - 11, width: n.minX - o.minX - 2, height: 22)][i % 4] }
  private func value(_ i: Int) -> CGFloat? { rings[i / 4].values?[i % 4] }
  private func words(_ i: Int) -> String { rings[i / 4].name + " " + Self.sides[i % 4] }
  private var count: Int { rings.count * 4 }

  override func draw(_ r: NSRect) {
    write(title, UI.font(11), UI.dim, in: NSRect(x: 0, y: 0, width: bounds.width, height: 14))
    for i in 0...rings.count { let last = i == rings.count, q = NSBezierPath(roundedRect: box(i), xRadius: 5, yRadius: 5); (last ? UI.tint : i % 2 == 0 ? UI.field : UI.panel).setFill(); q.fill()
      (last ? UI.accent.withAlphaComponent(0.5) : i == 0 && focused ? UI.accent : UI.line).setStroke(); q.lineWidth = i == 0 && focused ? 2 : 1; q.stroke()
      if !last, rings.count > 1 { write(rings[i].name, UI.font(9), UI.dim, in: NSRect(x: box(i).minX + 6, y: box(i).minY + 2, width: 48, height: 12)) } }
    let c = box(rings.count).insetBy(dx: 2, dy: 0), w = Handover.brief(middle.width), h = Handover.brief(middle.height), one = "\(w) × \(h)", font = UI.font(11, .medium)
    if NSAttributedString(string: one, attributes: [.font: font]).size().width <= c.width { write(one, font, UI.accent, in: c, .center) } else { write("\(w) ×", font, UI.accent, in: NSRect(x: c.minX, y: c.midY - 15, width: c.width, height: 15), .center); write(h, font, UI.accent, in: NSRect(x: c.minX, y: c.midY, width: c.width, height: 15), .center) }
    for i in 0..<count { let q = zone(i), v = value(i); if hot == i, v != nil { UI.raisedHover.setFill(); let w = min(q.width, 44); NSBezierPath(roundedRect: NSRect(x: q.midX - w / 2, y: q.midY - 9, width: w, height: 18), xRadius: 4, yRadius: 4).fill() }
      let done = copied == i, s = done ? (q.width < 40 ? "✓" : "Copied") : v.map { abs($0) < 0.005 && i > 3 ? "–" : Handover.brief($0) } ?? "–"; write(s, UI.font(fit(s, q.width), .medium), done ? UI.accent : v == nil || s == "–" ? UI.faint : UI.ink, in: q, .center) } }

  /// Long numbers are smaller, so that they stay in their ring.
  private func fit(_ s: String, _ w: CGFloat) -> CGFloat { [11, 10, 9, 8].first { NSAttributedString(string: s, attributes: [.font: UI.font($0, .medium)]).size().width <= w } ?? 7 }
  private func at(_ e: NSEvent) -> Int? { let p = convert(e.locationInWindow, from: nil); return (0..<count).first { value($0) != nil && zone($0).contains(p) } }
  override func mouseEntered(with e: NSEvent) { mouseMoved(with: e) }
  override func mouseMoved(with e: NSEvent) { let h = at(e); if h != hot { hot = h; if let h { Tooltip.schedule("\(words(h)) \(Handover.length(value(h) ?? 0)). Click to copy", for: zone(h), in: self) } } }
  override func mouseExited(with e: NSEvent) { hot = nil; Tooltip.hide() }
  private func press(_ i: Int) { guard let v = value(i) else { return }; Share.copy(Handover.length(v).replacingOccurrences(of: " ", with: "")); copied = i; needsDisplay = true; DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in self?.copied = nil; self?.needsDisplay = true } }
  override func mouseDown(with e: NSEvent) { if let i = at(e) { press(i) } }

  // The arrows go to the side they point at, pressed again a ring further out, and back in on the way to the other side. Return and Space copy.
  override var acceptsFirstResponder: Bool { takesFocus }
  override func becomeFirstResponder() -> Bool { if hot == nil { hot = (0..<count).first { value($0) != nil } }; return super.becomeFirstResponder() }
  override func resignFirstResponder() -> Bool { hot = nil; return super.resignFirstResponder() }
  private func go(_ side: Int) {
    guard let h = hot else { hot = (rings.count - 1) * 4 + side; return }; var ring = h / 4, at = h % 4
    if at == side { ring -= 1 } else if at == (side + 2) % 4 { if ring < rings.count - 1 { ring += 1 } else { at = side } } else { at = side }
    if ring >= 0, rings[ring].values != nil { hot = ring * 4 + at } }
  override func keyDown(with e: NSEvent) { switch e.keyCode { case 126: go(0); case 124: go(1); case 125: go(2); case 123: go(3); case 36, 49, 76: if let i = hot { press(i) }; default: super.keyDown(with: e) } }
  override func accessibilityChildren() -> [Any]? { kept((0..<count).filter { value($0) != nil }.map { i in Part(self, .button, "\(words(i)) \(Handover.length(value(i) ?? 0)), copy", { [weak self] in self?.zone(i) ?? .zero }) { [weak self] in self?.press(i) } }) }
  /// For the test driver.
  var report: String { rings.map { "\($0.name) \($0.values.map { $0.map(Handover.brief).joined(separator: " ") } ?? "none")" }.joined(separator: ", ") + ", \(Handover.brief(middle.width)) × \(Handover.brief(middle.height))" }
  func click(_ i: Int) { hot = i; press(i) }
}

/// A few letters in the font of a text, with the lines its height is counted between: where Code begins for a text.
final class LetterPreview: NSView {
  private let words: Specs.Words, style: TextStyle
  init(_ w: Specs.Words) { words = w; var s = TextStyle(); s.family = w.family; s.style = w.face; style = s; super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.staticText); setAccessibilityLabel("Typographic preview"); setAccessibilityValue("\(w.family) \(w.face), \(detail)") }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 96) }
  /// The size and the line height, as designers say it, and the letter spacing when there is any.
  var detail: String { "\(Handover.brief(words.size))/\(words.lineHeight.map(Handover.brief) ?? "Auto")" + (abs(words.tracking) > 0.004 ? ", \(Handover.brief(words.tracking))" : "") }
  override func draw(_ r: NSRect) {
    let o = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6); UI.field.setFill(); o.fill(); UI.line.setStroke(); o.stroke()
    let big: CGFloat = 44, f = Fonts.sample(style, big) ?? UI.font(big), known = Fonts.sample(style, big) != nil, a = NSAttributedString(string: "Ag", attributes: [.font: f, .foregroundColor: UI.ink, .kern: words.tracking / max(words.size, 1) * big]), z = a.size()
    // The lines above and below stand as far apart as the line height is beside the size.
    let tall = min(max((words.lineHeight ?? (f.ascender - f.descender + f.leading) / big * words.size) / max(words.size, 1) * big, 12), 84), y = bounds.midY - tall / 2, ink = UI.accent.withAlphaComponent(0.6), left: CGFloat = 16
    ink.setFill(); for v in [y, y + tall] { NSRect(x: left, y: v.rounded(), width: z.width + 8, height: 1).fill() }
    NSGraphicsContext.saveGraphicsState(); NSBezierPath(rect: bounds.insetBy(dx: 1, dy: 1)).addClip(); a.draw(at: NSPoint(x: left + 4, y: bounds.midY - (f.ascender - f.descender) / 2)); NSGraphicsContext.restoreGraphicsState()
    let x = left + z.width + 24, w = bounds.width - x - 12, cut = NSMutableParagraphStyle(); cut.lineBreakMode = .byTruncatingTail; func say(_ s: String, _ y: CGFloat, _ face: NSFont, _ c: NSColor) { NSAttributedString(string: s, attributes: [.font: face, .foregroundColor: c, .paragraphStyle: cut]).draw(in: NSRect(x: x, y: y, width: w, height: 16)) }
    guard w > 24 else { return }; say(words.family, bounds.midY - 24, UI.font(11, .semibold), UI.ink); say(words.face + (known ? "" : ", not on this Mac"), bounds.midY - 8, UI.font(11), UI.dim); say(detail, bounds.midY + 8, UI.font(11), UI.dim) }
}
