import AppKit
import FigCodec

/// Room between paragraphs, first lines and list items, and what can be varied in the font.
final class TextRoom: NSStackView {
  private let send: (TextChange) -> Void, on: Bool, styles: Bool
  private let gap = Field(icon: "text.append", range: 0...1000, help: "Paragraph spacing"), first = Field(icon: "increase.indent", range: 0...1000, help: "Paragraph indent"), items = Field(icon: "list.dash", range: 0...1000, help: "List spacing")
  private var bars: [AxisBar] = [], shape = "", group: Group?
  init(on: Bool, styles: Bool, _ f: @escaping (TextChange) -> Void) {
    send = f; self.on = on; self.styles = styles; super.init(frame: .zero); orientation = .vertical; alignment = .leading; spacing = 0
    func wire(_ v: Field, _ c: @escaping (CGFloat) -> TextChange) { v.commit = { if let n = Double($0) { f(c(CGFloat(n))) } }; v.scrubbed = { f(c(CGFloat($0))) }; v.isEnabled = on }
    wire(gap) { .paragraphGap($0) }; wire(first) { .firstLine($0) }; wire(items) { .listGap($0) }
    if !styles { gap.codes = Bound.paragraphGap; first.codes = Bound.indent } }
  required init?(coder: NSCoder) { nil }
  func show(_ m: TextModel, _ r: Range<Int>?) {
    gap.value = Field.text(Double(m.paragraphGap)); first.value = Field.text(Double(m.indent)); items.value = Field.text(Double(m.listRoom))
    let looks = m.looks(r), one = looks.allSatisfy { $0.fontName == looks[0].fontName }, axes = one && on ? Fonts.axes(looks[0]) : []
    let now = axes.map { "\($0.tag)" }.joined(separator: " ") + (m.hasList ? "l" : "")
    if now != shape || group == nil {
      shape = now; group?.removeFromSuperview(); bars = axes.map { a in AxisBar(a) { [weak self] in self?.send(.axis(a.tag, $0)) } }
      let g = Group("Paragraph", [Captioned("Paragraph spacing", "Indentation", row: Group.pair(gap, first))] + (m.hasList ? [Captioned("List spacing", row: Group.pair(items, NSView()))] : []) + (bars.isEmpty ? [] : [label("Variable font", 11)] + bars)); group = g; addArrangedSubview(g); g.widthAnchor.constraint(equalTo: widthAnchor).isActive = true }
    for (b, a) in zip(bars, axes) { b.show(a, mixed: !looks.allSatisfy { x in x.variations.first { $0.tag == a.tag }?.value == looks[0].variations.first { $0.tag == a.tag }?.value }) } }
}

/// One axis of a font: its name, a bar to drag and the number.
final class AxisBar: NSStackView {
  private let bar: Track, number: Field
  init(_ a: FontAxis, _ f: @escaping (CGFloat) -> Void) {
    let name = a.name.isEmpty ? "Variation" : a.name; bar = Track(name); number = Field("", range: Double(a.low)...Double(a.high), help: name)
    super.init(frame: .zero); spacing = 8; distribution = .fill; let t = label(name, 11); t.lineBreakMode = .byTruncatingTail; t.toolTip = name
    for v in [t, bar, number] as [NSView] { addArrangedSubview(v) }
    t.widthAnchor.constraint(equalToConstant: 68).isActive = true; number.widthAnchor.constraint(equalToConstant: 56).isActive = true; bar.setContentHuggingPriority(.init(1), for: .horizontal); bar.heightAnchor.constraint(equalToConstant: UI.height).isActive = true
    // Whole steps where the axis is long, fine ones where it is short.
    let fine: CGFloat = a.high - a.low > 20 ? 1 : 0.01, whole = { (v: CGFloat) in (v / fine).rounded() * fine }
    bar.moved = { [weak self] k in self?.number.value = Field.text(Double(whole(a.low + (a.high - a.low) * k))) }; bar.done = { f(whole(a.low + (a.high - a.low) * $0)) }
    bar.stride = max(fine / (a.high - a.low), 0.01); number.commit = { if let v = Double($0) { f(CGFloat(v)) } }; number.scrubbed = { f(CGFloat($0)) }; show(a, mixed: false) }
  required init?(coder: NSCoder) { nil }
  func show(_ a: FontAxis, mixed: Bool) { bar.at = (a.now - a.low) / (a.high - a.low); if mixed { number.isMixed = true } else { number.value = Field.text(Double(a.now)) } }

  /// The bar. One change when the mouse is let go, or for each press of an arrow key.
  final class Track: Control {
    var at: CGFloat = 0 { didSet { needsDisplay = true; setAccessibilityValue(Int(at * 100)) } }
    var stride: CGFloat = 0.01, moved: (CGFloat) -> Void = { _ in }, done: (CGFloat) -> Void = { _ in }
    init(_ name: String) { super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.slider); setAccessibilityLabel(name) }
    required init?(coder: NSCoder) { nil }
    override var acceptsFirstResponder: Bool { takesFocus }
    private var line: NSRect { NSRect(x: 7, y: bounds.midY - 1.5, width: max(1, bounds.width - 14), height: 3) }
    override func draw(_ r: NSRect) {
      let l = line, x = l.minX + l.width * min(max(at, 0), 1); UI.line.setFill(); NSBezierPath(roundedRect: l, xRadius: 1.5, yRadius: 1.5).fill()
      (isEnabled ? UI.accent : UI.faint).setFill(); NSBezierPath(roundedRect: NSRect(x: l.minX, y: l.minY, width: x - l.minX, height: 3), xRadius: 1.5, yRadius: 1.5).fill()
      let k = NSBezierPath(ovalIn: NSRect(x: x - 6, y: bounds.midY - 6, width: 12, height: 12)); UI.popover.setFill(); k.fill(); (focused || hovering ? UI.accent : UI.lineHover).setStroke(); k.lineWidth = focused ? 2 : 1.5; k.stroke() }
    private func set(_ e: NSEvent) { at = min(max((convert(e.locationInWindow, from: nil).x - line.minX) / line.width, 0), 1); moved(at) }
    override func mouseDown(with e: NSEvent) { guard isEnabled else { return }; let was = at; set(e); while let n = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), n.type != .leftMouseUp { set(n); displayIfNeeded() }; if at != was { done(at) } }
    override func keyDown(with e: NSEvent) { switch e.keyCode { case 123, 125: step(-1); case 124, 126: step(1); default: super.keyDown(with: e) } }
    private func step(_ d: CGFloat) { at = min(max(at + d * stride, 0), 1); moved(at); done(at) }
    override func accessibilityPerformIncrement() -> Bool { step(1); return true }
    override func accessibilityPerformDecrement() -> Bool { step(-1); return true }
  }
}

/// Keys that make text a little larger, heavier, looser or wider, and that align it.
enum TextNudge {
  case align(Int), size(CGFloat), weight(Int), line(CGFloat), spacing(CGFloat)
  init?(_ e: NSEvent) {
    let f = e.modifierFlags.intersection([.command, .option, .shift, .control]), up: CGFloat = e.keyCode == 47 ? 1 : -1
    if f == [.command, .option], let a = ["l": 0, "t": 1, "r": 2, "j": 3][e.charactersIgnoringModifiers?.lowercased() ?? ""] { self = .align(a); return }
    guard e.keyCode == 43 || e.keyCode == 47 else { return nil }     // the comma and the full stop, where < and > are
    switch f { case [.command, .shift]: self = .size(up); case [.command, .option]: self = .weight(Int(up)); case [.option, .shift]: self = .line(up); case [.option]: self = .spacing(up); default: return nil } }
  func change(_ s: TextStyle) -> TextChange? {
    switch self {
    case .align(let v): return .alignH(v)
    case .size(let d): return .size(max(1, s.size + d))
    case .weight(let d): return Fonts.heavier(s, d).map { .font(s.family, $0) }
    case .line(let d): switch s.line.units { case 1: return .line(.init(max(1, s.line.value + d), 1)); case 0: return .line(.init(max(0.01, s.line.value + d / 100), 0)); default: return s.line.value == 100 ? .line(.init(max(1, Fonts.lineHeight(s).rounded() + d), 1)) : .line(.init(max(1, s.line.value + d), 2)) }
    case .spacing(let d): return .spacing(.init(s.spacing.value + (s.spacing.units == 1 ? d / 10 : d), s.spacing.units)) } }
}

extension TextPanel {
  /// Works on whole layers and on the letters selected while typing. Letters of different sizes each take one step.
  func nudge(_ e: NSEvent) -> Bool {
    guard let k = TextNudge(e), let l = targets else { return false }
    if let t = editor?.texting { t.alter { s, m, r in try s.nudge(&m, r, k.change) }; return true }
    editor?.act { g in (try g.scene.nudge(l, k.change), nil) }; return true }
}
