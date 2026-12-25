import AppKit
import FigCodec

/// Which of nine points stays where it is while something is scaled by a number.
/// https://help.figma.com/hc/en-us/articles/360040451453
final class AnchorBox: Control {
  /// 0 to 2 from the left and from the top.
  private(set) var x: Int, y: Int; var pick: (Int, Int) -> Void = { _, _ in }
  private var hot: Int? { didSet { if hot != oldValue { needsDisplay = true } } }
  init(_ x: Int, _ y: Int) { self.x = x; self.y = y; super.init(frame: .zero); toolTip = "Anchor. The point that stays where it is"; setAccessibilityElement(true); setAccessibilityRole(.radioGroup); setAccessibilityLabel("Anchor") }
  required init?(coder: NSCoder) { nil }
  private static let names = [["Top left", "Top", "Top right"], ["Left", "Center", "Right"], ["Bottom left", "Bottom", "Bottom right"]]
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 64) }
  override var acceptsFirstResponder: Bool { isEnabled }
  private func cell(_ i: Int) -> NSRect { let w = (bounds.width - 8) / 3, h = (bounds.height - 8) / 3; return NSRect(x: 4 + CGFloat(i % 3) * w, y: 4 + CGFloat(i / 3) * h, width: w, height: h) }
  private func at(_ e: NSEvent) -> Int? { let p = convert(e.locationInWindow, from: nil); return bounds.contains(p) ? (0..<9).first { cell($0).contains(p) } : nil }
  override func draw(_ r: NSRect) {
    box(UI.field, hovering ? UI.line : nil, focus: focused)
    for i in 0..<9 { let c = cell(i), on = i == y * 3 + x, side: CGFloat = on || hot == i ? 7 : 2.5, q = NSRect(x: c.midX - side / 2, y: c.midY - side / 2, width: side, height: side)
      (on ? UI.accent : UI.faint).setFill(); (on || hot == i ? NSBezierPath(roundedRect: q, xRadius: 1.5, yRadius: 1.5) : NSBezierPath(ovalIn: q)).fill() } }
  private func choose(_ i: Int) { guard i != y * 3 + x else { return }; x = i % 3; y = i / 3; needsDisplay = true; pick(x, y); NSAccessibility.post(element: self, notification: .valueChanged) }
  override func mouseMoved(with e: NSEvent) { hot = isEnabled ? at(e) : nil }
  override func mouseExited(with e: NSEvent) { hot = nil; super.mouseExited(with: e) }
  override func mouseDown(with e: NSEvent) { guard isEnabled else { return }; window?.makeFirstResponder(self); if let i = at(e), press(in: cell(i), { pressed = $0 }) { choose(i) } }
  override func keyDown(with e: NSEvent) {
    guard e.modifierFlags.intersection([.command, .control, .option]).isEmpty else { Field.returnFocus?.keyDown(with: e); return }
    switch e.keyCode {
    case 123: choose(y * 3 + max(x - 1, 0)); case 124: choose(y * 3 + min(x + 1, 2)); case 126: choose(max(y - 1, 0) * 3 + x); case 125: choose(min(y + 1, 2) * 3 + x)
    case 53: if let c = Field.returnFocus { window?.makeFirstResponder(c) }
    case 48: super.keyDown(with: e)
    default: Field.returnFocus?.keyDown(with: e) } }
  override func accessibilityChildren() -> [Any]? { kept((0..<9).map { i in Part(self, .radioButton, Self.names[i / 3][i % 3], value: i == y * 3 + x ? 1 : 0, on: isEnabled, { [weak self] in self?.cell(i) ?? .zero }) { [weak self] in self?.choose(i) } }) }
}

extension Scaler {
  /// How large everything becomes, as a factor or as a width or height, and the point that stays.
  func show() {
    guard on, !editor.picked.isEmpty, editor.picked.allSatisfy(canScale), let f = editor.canvas.selectionFrame else { return }
    func go(_ k: CGFloat) { guard k > 0, abs(k - 1) > 1e-9, let f = editor.canvas.selectionFrame else { return }; run(k, CGPoint(x: f.minX + f.width * CGFloat(anchor.x) / 2, y: f.minY + f.height * CGFloat(anchor.y) / 2)) }
    let times = Field(icon: "multiply", suffix: "x", range: 0.01...100, help: "Scale multiplier"); times.value = "1"; times.commit = { if let v = Double($0) { go(CGFloat(v)) } }; times.scrubbed = { go(CGFloat($0)) }
    times.options = { [0.25, 0.5, 0.75, 1.5, 2, 3, 4].map { v in MenuEntry(Field.text(v) + "x") { go(CGFloat(v)) } } }
    func side(_ letter: String, _ help: String, _ now: CGFloat) -> Field {
      let v = Field(letter, range: 0.01...1_000_000, help: help); v.value = Field.text(Double(now)); v.isEnabled = now > 0
      let set = { (t: Double) in if t > 0, now > 0, Field.text(t) != Field.text(Double(now)) { go(CGFloat(t) / now) } }; v.commit = { if let t = Double($0) { set(t) } }; v.scrubbed = set; return v }
    let pad = AnchorBox(anchor.x, anchor.y); pad.pick = { [weak self] x, y in self?.anchor = (x, y) }
    let wide = side("W", "Scale to width", f.width), high = side("H", "Scale to height", f.height); shown = Shown(times: times, wide: wide, high: high, size: f.size); let sides = NSStackView(views: [wide, high]); sides.orientation = .vertical; sides.spacing = 8; for v in sides.arrangedSubviews { v.widthAnchor.constraint(equalTo: sides.widthAnchor).isActive = true }
    let g = Group("Scale", [times, Group.pair(sides, pad)]); editor.extra.addArrangedSubview(g); g.widthAnchor.constraint(equalTo: editor.extra.widthAnchor).isActive = true }
}
