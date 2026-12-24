import AppKit
import FigCodec

/// Alignment, lists, links, letter case, lines under or through text, cutting off, and what the font offers. For the whole text, or the letters selected while typing.
/// Its rows stand in the window beside the panel, under the words Figma has there: Basics and Details.
final class TextTools {
  private weak var editor: Editor?; private let send: (TextChange) -> Void, styles: Bool, on: Bool
  private let along = Segmented([.init(icon: "text.alignleft", help: "Text align left"), .init(icon: "text.aligncenter", help: "Text align center"), .init(icon: "text.alignright", help: "Text align right"), .init(icon: "text.justify", help: "Text align justified")], help: "Alignment")
  private let list = Segmented([.init(icon: "minus", help: "No list"), .init(icon: "list.bullet", help: "Bulleted list"), .init(icon: "list.number", help: "Numbered list")], help: "List style")
  private let lines = Segmented([.init(icon: "minus", help: "None"), .init(icon: "underline", help: "Underline"), .init(icon: "strikethrough", help: "Strikethrough")], help: "Decoration")
  private let letters = Segmented([.init(icon: "minus", help: "As typed"), .init("AG", help: "Uppercase"), .init("ag", help: "Lowercase"), .init("Ag", help: "Title case")], help: "Case")
  private let trim = Segmented([.init(icon: "tern.trim.line", help: "Standard"), .init(icon: "tern.trim.caps", help: "Cap height to baseline")], help: "Vertical trim")
  private let cut = Segmented([.init(icon: "minus", help: "Off"), .init("A…", help: "End long text with dots")], help: "Truncate text")
  private let link = Field(icon: "link", numeric: false, help: "Link to a web address"), most = Field("", range: 0...999, help: "Max lines; 0 is until the box is full"), sample = TypeSample()
  private var out: Button!, deeper: Button!, open: Button!, shapes: Button!, look: TextStyle?
  /// `styles` leaves out what a shared style can't hold.
  init(_ e: Editor, on: Bool, styles: Bool, _ f: @escaping (TextChange) -> Void) {
    editor = e; send = f; self.styles = styles; self.on = on
    out = Button("", icon: "decrease.indent", .ghost, help: "One level up (Shift-Tab)") { f(.indent(-1)) }; deeper = Button("", icon: "increase.indent", .ghost, help: "One level deeper (Tab)") { f(.indent(1)) }
    open = Button("", icon: "arrow.up.right", .ghost, help: "Open the link") { [weak self] in guard let t = self?.link.value, let u = URL(string: t.contains(":") ? t : "https://" + t), ["http", "https", "mailto"].contains(u.scheme?.lowercased() ?? "") else { NSSound.beep(); return }; NSWorkspace.shared.open(u) }
    shapes = Button("OpenType features", icon: "textformat.alt", .secondary, help: "Ligatures, stylistic sets and other letters this font has") { [weak self] in self?.shapeMenu() }
    along.pick = { f(.alignH($0)) }; list.pick = { f(.list([0, 2, 1][$0])) }; lines.pick = { f(.decoration($0)) }; letters.pick = { f(.textCase($0)) }; cut.pick = { f(.truncate($0 == 1)) }; trim.pick = { f(.trim($0 == 1)) }; most.commit = { if let v = Double($0) { f(.maxLines(Int(v))) } }; most.scrubbed = { f(.maxLines(Int($0))) }
    link.placeholder = "Add a link"; link.commit = { let t = $0.trimmingCharacters(in: .whitespaces); f(.link(t.isEmpty ? nil : t.contains(":") || t.hasPrefix("#") || t.hasPrefix("/") ? t : "https://" + t)) }
    for v in [along, list, lines, letters, link, cut, most, trim, shapes!, out!, deeper!] as [Control] { v.isEnabled = on } }

  /// The rows in the panel itself, for a shared style.
  var inline: [NSView] { [Setting("Decoration", lines, wide: 80), Setting("Case", letters, wide: 112), shapes] }
  /// The first page of the window. `room` has the rows for paragraphs.
  func basics(_ room: TextRoom) -> [NSView] {
    let deep = NSStackView(views: [out, deeper]); deep.spacing = 0; let hasList = list.index.map { $0 > 0 } ?? true
    return [sample, Setting("Alignment", along, wide: 104), Setting("Decoration", lines, wide: 80), Setting("Case", letters, wide: 112), SideLine(), Setting("Vertical trim", trim, wide: 56), Setting("List style", list, wide: 80)] + (hasList ? [Setting("List level", deep, wide: nil), room.lists] : []) + [room.gaps,
      Setting("Truncate text", cut, wide: 64)] + (cut.index == 1 ? [Setting("Max lines", most, wide: 72)] : []) + [SideLine(), Setting("Link", link, wide: 132, end: open)] }
  /// The second page. What the font offers is only read when someone looks.
  func details(_ room: TextRoom) -> [NSView] {
    var l: [NSView] = [sample, Setting.head("Indentation"), room.indents]; guard let s = look else { return l }; let all = Fonts.letterings(s); if !all.isEmpty { l.append(Setting.head("Letters and numbers")) }
    for t in all { let isOn = s.features[t.tag].map { $0 > 0 } ?? t.isUsual, r = Setting.onOff(t.name, isOn, "\(t.name) (\(t.tag))", wide: 64) { [weak self] in self?.send(.feature(t.tag, $0)) }; (r.arrangedSubviews.last as? Segmented)?.isEnabled = on; r.words.toolTip = t.name; l.append(r) }
    return l }
  func variable(_ room: TextRoom) -> [NSView] { [sample] + room.axes }

  private func shapeMenu() {
    guard let s = look else { return }; let l = Fonts.letterings(s); guard !l.isEmpty else { editor?.say(Refusal("\(s.family) has no other letter shapes")); return }
    MenuList.show(l.map { t in let on = s.features[t.tag].map { $0 > 0 } ?? t.isUsual; return MenuEntry(t.name, shortcut: t.tag, checked: on) { [weak self] in self?.send(.feature(t.tag, !on)) } }, from: shapes.bounds, in: shapes, search: l.count > 14) }
  func show(_ m: TextModel, _ r: Range<Int>?, caret: Range<Int>?) {
    guard let g = editor?.engine else { return }; let all = m.looks(r), s = all[0]; look = s; sample.style = s; trim.index = m.trimmed ? 1 : 0; along.index = min(m.alignH, 3); func one<T: Equatable>(_ f: (TextStyle) -> T) -> Bool { all.allSatisfy { f($0) == f(s) } }
    let k = m.list(r ?? caret); list.index = k.map { [0: 0, 1: 2, 2: 1][$0] ?? 0 }; out.isEnabled = k != 0 && list.isEnabled; deeper.isEnabled = out.isEnabled
    lines.index = one(\.decoration) ? min(s.decoration, 2) : nil; letters.index = one(\.textCase) ? min(s.textCase, 3) : nil
    let to = Set(all.map { g.scene.address($0) }); if to.count > 1 { link.isMixed = true } else { let t = to.first! ?? ""; link.value = t; link.placeholder = to.first! == "" ? "Goes to a layer" : "Add a link" }; open.isEnabled = !link.value.isEmpty
    cut.index = m.truncates ? 1 : 0; most.isEnabled = on; most.value = String(m.maxLines)
  }
}

/// A few words in the font as it is set now, at the top of the type settings.
final class TypeSample: NSView {
  var style: TextStyle? { didSet { needsDisplay = true } }
  init() { super.init(frame: .zero); heightAnchor.constraint(equalToConstant: 112).isActive = true; setAccessibilityElement(true); setAccessibilityRole(.staticText); setAccessibilityLabel("Preview") }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  override func draw(_ r: NSRect) {
    UI.field.setFill(); NSBezierPath(roundedRect: bounds, xRadius: UI.radius, yRadius: UI.radius).fill(); guard let s = style else { return }
    var t = "Preview"; switch s.textCase { case 1: t = t.uppercased(); case 2: t = t.lowercased(); default: break }
    let p = NSMutableParagraphStyle(); p.lineBreakMode = .byClipping; var a: [NSAttributedString.Key: Any] = [.font: Fonts.sample(s, 24) ?? UI.font(24), .foregroundColor: UI.ink, .paragraphStyle: p]
    if s.decoration == 1 { a[.underlineStyle] = NSUnderlineStyle.single.rawValue }; if s.decoration == 2 { a[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }; if s.spacing.units == 2 { a[.kern] = 24 * s.spacing.value / 100 }
    let l = NSAttributedString(string: t, attributes: a), z = l.size(); NSGraphicsContext.saveGraphicsState(); NSBezierPath(rect: bounds.insetBy(dx: 16, dy: 0)).addClip(); l.draw(at: NSPoint(x: 16, y: ((bounds.height - z.height) / 2).rounded())); NSGraphicsContext.restoreGraphicsState() }
}

extension Fonts {
  /// The font of a style for words in the panel, with its features and axes.
  static func sample(_ s: TextStyle, _ size: CGFloat) -> NSFont? {
    var a: [NSFontDescriptor.AttributeName: Any] = [.family: s.family, .face: s.style]
    if !s.features.isEmpty { a[.featureSettings] = s.features.sorted { $0.key < $1.key }.map { [kCTFontOpenTypeFeatureTag as String: $0.key, kCTFontOpenTypeFeatureValue as String: $0.value] as [String: Any] } }
    if !s.variations.isEmpty { a[.variation] = Dictionary(s.variations.map { ($0.tag, $0.value) }, uniquingKeysWith: { $1 }) }
    return NSFont(descriptor: NSFontDescriptor(fontAttributes: a), size: size) }
}
