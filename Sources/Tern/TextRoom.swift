import AppKit
import FigCodec

/// Room between paragraphs, first lines and list items, and what can be varied in the font. Its rows stand beside those of `TextTools`.
final class TextRoom {
  private let send: (TextChange) -> Void, on: Bool
  private let gap = Field("", range: 0...1000, help: "Paragraph spacing"), first = Field("", range: 0...1000, help: "Paragraph indent"), items = Field("", range: 0...1000, help: "List spacing")
  private(set) lazy var gaps = Setting("Paragraph spacing", gap, wide: 72)
  private(set) lazy var indents = Setting("Paragraph indent", first, wide: 72)
  private(set) lazy var lists = Setting("List spacing", items, wide: 72)
  /// Opening quotation marks, and bullets and numbers, outside the box.
  private let marks = Segmented([.init(icon: "minus", help: "Off"), .init(icon: "checkmark", help: "On")], help: "Hanging quotes"), signs = Segmented([.init(icon: "minus", help: "Off"), .init(icon: "checkmark", help: "On")], help: "Hanging lists")
  private(set) lazy var hangMarks = Setting("Hanging quotes", marks, wide: 64)
  private(set) lazy var hangLists = Setting("Hanging lists", signs, wide: 64)
  private(set) var bars: [AxisBar] = []; private var shape = ""
  /// A sum about one of these numbers, for each text.
  var sum: ((LayerNumber, @escaping (Double) -> Double) -> Void)?
  init(on: Bool, styles: Bool, _ f: @escaping (TextChange) -> Void) {
    send = f; self.on = on
    func wire(_ v: Field, _ c: @escaping (CGFloat) -> TextChange) { v.commit = { if let n = Double($0) { f(c(CGFloat(n))) } }; v.scrubbed = { f(c(CGFloat($0))) }; v.isEnabled = on }
    wire(gap) { .paragraphGap($0) }; wire(first) { .firstLine($0) }; wire(items) { .listGap($0) }
    for (v, k) in [(gap, LayerNumber.paragraphSpacing), (first, .paragraphIndent), (items, .listSpacing)] { v.each = { [weak self] in self?.sum?(k, $0) } }
    marks.pick = { f(.hangMarks($0 == 1)) }; signs.pick = { f(.hangList($0 == 1)) }; marks.isEnabled = on; signs.isEnabled = on
    if !styles { gap.codes = Bound.paragraphGap; first.codes = Bound.indent } }
  var axes: [NSView] { bars }
  /// Under one another in the panel, for a shared style.
  var inline: [NSView] { [gaps, indents, hangMarks, hangLists] + bars }
  func show(_ m: TextModel, _ r: Range<Int>?, others: [TextModel] = []) {
    gap.value = Field.text(Double(m.paragraphGap)); first.value = Field.text(Double(m.indent)); items.value = Field.text(Double(m.listRoom)); marks.index = m.hangsMarks ? 1 : 0; signs.index = m.hangsList ? 1 : 0
    func shared<T: Equatable>(_ f: (TextModel) -> T) -> Bool { let v = f(m); return others.allSatisfy { f($0) == v } }
    if !shared(\.paragraphGap) { gap.isMixed = true }; if !shared(\.indent) { first.isMixed = true }; if !shared(\.listRoom) { items.isMixed = true }; if !shared(\.hangsMarks) { marks.index = nil }; if !shared(\.hangsList) { signs.index = nil }
    let looks = m.looks(r) + others.flatMap { $0.looks(nil) }, one = looks.allSatisfy { $0.fontName == looks[0].fontName }, axes = one && on ? Fonts.axes(looks[0]) : [], now = axes.map { "\($0.tag)" }.joined(separator: " ")
    if now != shape { shape = now; bars = axes.map { a in AxisBar(a) { [weak self] in self?.send(.axis(a.tag, $0)) } }; for (b, a) in zip(bars, axes) { b.sum = { [weak self] in self?.sum?(.axis(a.tag), $0) } } }
    for (b, a) in zip(bars, axes) { b.show(a, mixed: !looks.allSatisfy { x in x.variations.first { $0.tag == a.tag }?.value == looks[0].variations.first { $0.tag == a.tag }?.value }) } }
}

/// One axis of a font: its name and the number, and under them a bar to drag.
final class AxisBar: NSStackView {
  private let bar: Track, number: Field; private var axis: FontAxis
  /// A sum typed while texts differ.
  var sum: ((@escaping (Double) -> Double) -> Void)? { didSet { number.each = sum } }
  /// The pointer came to this axis, or left.
  var pointed: ((FontAxis?) -> Void)?
  override func updateTrackingAreas() { super.updateTrackingAreas(); trackingAreas.filter { $0.owner === self }.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self)) }
  override func mouseEntered(with e: NSEvent) { pointed?(axis) }
  override func mouseExited(with e: NSEvent) { pointed?(nil) }
  init(_ a: FontAxis, _ f: @escaping (CGFloat) -> Void) {
    let name = a.name.isEmpty ? "Variation" : a.name; axis = a; bar = Track(name); number = Field("", range: Double(a.low)...Double(a.high), help: name)
    super.init(frame: .zero); orientation = .vertical; alignment = .leading; spacing = 4; let head = Setting(name, number, wide: 96); head.words.toolTip = name
    for v in [head, bar] as [NSView] { addArrangedSubview(v); v.widthAnchor.constraint(equalTo: widthAnchor).isActive = true }; bar.heightAnchor.constraint(equalToConstant: UI.height).isActive = true
    // Whole steps where the axis is long, fine ones where it is short.
    let fine: CGFloat = a.high - a.low > 20 ? 1 : 0.01, whole = { (v: CGFloat) in (v / fine).rounded() * fine }
    bar.moved = { [weak self] k in self?.number.value = Field.text(Double(whole(a.low + (a.high - a.low) * k))) }; bar.done = { f(whole(a.low + (a.high - a.low) * $0)) }
    bar.stride = max(fine / (a.high - a.low), 0.01); number.commit = { if let v = Double($0) { f(CGFloat(v)) } }; number.scrubbed = { f(CGFloat($0)) }; show(a, mixed: false) }
  required init?(coder: NSCoder) { nil }
  func show(_ a: FontAxis, mixed: Bool) { axis = a; bar.at = (a.now - a.low) / (a.high - a.low); if mixed { number.isMixed = true } else { number.value = Field.text(Double(a.now)) } }

  /// The bar. One change when the mouse is let go, or for each press of an arrow key.
  final class Track: Control {
    var at: CGFloat = 0 { didSet { needsDisplay = true; setAccessibilityValue(Int(at * 100)) } }
    var stride: CGFloat = 0.01, moved: (CGFloat) -> Void = { _ in }, done: (CGFloat) -> Void = { _ in }
    init(_ name: String) { super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.slider); setAccessibilityLabel(name) }
    required init?(coder: NSCoder) { nil }
    override var acceptsFirstResponder: Bool { takesFocus }
    /// The middle of the knob goes from one end of this to the other.
    private var line: NSRect { NSRect(x: 7, y: bounds.midY - 7, width: max(1, bounds.width - 14), height: 14) }
    override func draw(_ r: NSRect) {
      let l = line, x = l.minX + l.width * min(max(at, 0), 1), all = NSRect(x: 0, y: l.minY, width: bounds.width, height: 14); UI.raised.setFill(); NSBezierPath(roundedRect: all, xRadius: 7, yRadius: 7).fill()
      (isEnabled ? UI.brand : UI.faint).setFill(); NSBezierPath(roundedRect: NSRect(x: 0, y: l.minY, width: x + 7, height: 14), xRadius: 7, yRadius: 7).fill()
      let k = NSBezierPath(ovalIn: NSRect(x: x - 6, y: bounds.midY - 6, width: 12, height: 12)); UI.onAccent.setFill(); k.fill(); if focused { UI.brand.setStroke(); let q = NSBezierPath(roundedRect: all.insetBy(dx: -1.5, dy: -1.5), xRadius: 8.5, yRadius: 8.5); q.lineWidth = 1; q.stroke() } }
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
  init?(_ raw: NSEvent) {
    let e = KeyMap.turn(raw)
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
    guard let k = TextNudge(e), let l = targets else { return false }; if case .align(let v) = k { editor?.lastAlignment = v }
    if let t = editor?.texting { let by = t.node?.grown ?? 1, two = k.isGap ? t.pair : nil; t.alter { s, m, r in try s.nudge(&m, r ?? two) { k.change($0.enlarged(by: by))?.written(at: by) } }; return true }
    editor?.act { g in (try g.scene.nudge(l, k.change), nil) }; return true }
}
