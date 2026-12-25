import AppKit
import FigCodec

/// Alignment, lists, links, letter case, lines under or through text, cutting off, and what the font offers. For the whole text, or the letters selected while typing.
/// Its rows stand in the window beside the panel, under the words Figma has there: Basics and Details.
final class TextTools {
  private weak var editor: Editor?; private let send: (TextChange) -> Void, styles: Bool, on: Bool
  private let along = Segmented([.init(icon: "text.alignleft", help: "Text align left"), .init(icon: "text.aligncenter", help: "Text align center"), .init(icon: "text.alignright", help: "Text align right"), .init(icon: "text.justify", help: "Text align justified")], help: "Alignment")
  private let list = Segmented([.init(icon: "minus", help: "No list"), .init(icon: "list.bullet", help: "Bulleted list"), .init(icon: "list.number", help: "Numbered list")], help: "List style")
  private let lines = Segmented([.init(icon: "minus", help: "None"), .init(icon: "underline", help: "Underline"), .init(icon: "strikethrough", help: "Strikethrough")], help: "Decoration")
  private let letters = Segmented([.init(icon: "minus", help: "As typed"), .init("AG", help: "Uppercase"), .init("ag", help: "Lowercase"), .init("Ag", help: "Title case"), .init(icon: "tern.smallcaps", help: "Small caps")], help: "Case")
  private let position = Segmented([.init(icon: "minus", help: "None"), .init("X₂", help: "Subscript"), .init("X²", help: "Superscript")], help: "Position")
  private let trim = Segmented([.init(icon: "tern.trim.line", help: "Standard"), .init(icon: "tern.trim.caps", help: "Cap height to baseline")], help: "Vertical trim")
  private let cut = Segmented([.init(icon: "minus", help: "Off"), .init("A…", help: "End long text with dots")], help: "Truncate text")
  private let link = Field(icon: "link", numeric: false, help: "Link to a web address"), most = Field("", range: 0...999, help: "Max lines; 0 is until the box is full"); let sample = TypeSample()
  private var out: Button!, deeper: Button!, open: Button!, shapes: Button!, look: TextStyle?, goal: LinkGoal?, named = ""
  /// `styles` leaves out what a shared style can't hold.
  init(_ e: Editor, on: Bool, styles: Bool, _ f: @escaping (TextChange) -> Void) {
    editor = e; send = f; self.styles = styles; self.on = on
    out = Button("", icon: "decrease.indent", .ghost, help: "One level up (Shift-Tab)") { f(.indent(-1)) }; deeper = Button("", icon: "increase.indent", .ghost, help: "One level deeper (Tab)") { f(.indent(1)) }
    open = Button("", icon: "arrow.up.right", .ghost, help: "Open the link") { [weak self] in guard let g = self?.goal else { NSSound.beep(); return }; self?.editor?.follow(g) }
    shapes = Button("OpenType features", icon: "textformat.alt", .secondary, help: "Ligatures, stylistic sets and other letters this font has") { [weak self] in self?.shapeMenu() }
    along.pick = { f(.alignH($0)) }; list.pick = { f(.list([0, 2, 1][$0])) }; lines.pick = { f(.decoration($0)) }; letters.pick = { f(.textCase($0)) }; position.pick = { f(.position($0)) }; cut.pick = { f(.truncate($0 == 1)) }; trim.pick = { f(.trim($0 == 1)) }; most.commit = { if let v = Double($0) { f(.maxLines(Int(v))) } }; most.scrubbed = { f(.maxLines(Int($0))) }
    link.placeholder = "Add a link"; link.commit = { [weak self] t in guard let self, t != named, let c = editor?.link(typed: t) else { self?.link.value = self?.named ?? ""; return }; f(c) }
    for v in [along, list, lines, letters, position, link, cut, most, trim, shapes!, out!, deeper!] as [Control] { v.isEnabled = on } }

  /// The rows in the panel itself, for a shared style.
  var inline: [NSView] { [Setting("Decoration", lines, wide: 80), Setting("Case", letters, wide: 136), Setting("Position", position, wide: 96), shapes] }
  /// The first page of the window. `room` has the rows for paragraphs.
  func basics(_ room: TextRoom) -> [NSView] {
    let deep = NSStackView(views: [out, deeper]); deep.spacing = 0; let hasList = list.index.map { $0 > 0 } ?? true
    // Pointing at the name of a row shows it in use, pointing at a choice shows that one.
    var l: [NSView] = [sample]
    l.append(row("Alignment", along, 104) { .align($0) }); l.append(row("Decoration", lines, 80) { .line($0) }); l.append(row("Case", letters, 136) { .letters($0) }); l.append(SideLine())
    l.append(row("Vertical trim", trim, 56) { .trim($0) }); l.append(row("List style", list, 80) { .list($0) })
    if hasList { l.append(Setting("List level", deep, wide: nil).shows(on: sample) { _ in .level }); l.append(room.lists.shows(on: sample) { _ in .listGap }) }
    l.append(room.gaps.shows(on: sample) { _ in .gap }); l.append(row("Truncate text", cut, 64) { .cut($0) }); if cut.index == 1 { l.append(Setting("Max lines", most, wide: 72).shows(on: sample) { _ in .cut(1) }) }
    l.append(SideLine()); l.append(Setting("Link", link, wide: 132, end: open)); return l }
  private func row(_ n: String, _ c: Segmented, _ w: CGFloat, _ f: @escaping (Int) -> TypeSample.Show) -> NSView { Setting(n, c, wide: w).shows(on: sample) { [weak c] i in f(i ?? max(c?.index ?? 1, 1)) } }
  /// The second page. What the font offers is only read when someone looks.
  func details(_ room: TextRoom) -> [NSView] {
    var l: [NSView] = [sample, Setting.head("Indentation"), room.indents.shows(on: sample) { _ in .indent }, room.hangMarks.shows(on: sample) { .hangMarks($0 != 0) }, room.hangLists.shows(on: sample) { .hangList($0 != 0) }]; guard let s = look else { return l }; let all = Fonts.letterings(s).filter { !["sups", "subs"].contains($0.tag) }; l.append(Setting.head("Letters and numbers")); l.append(row("Position", position, 96) { .position($0) })
    for t in all { let isOn = s.features[t.tag].map { $0 > 0 } ?? t.isUsual, r = Setting.onOff(t.name, isOn, "\(t.name) (\(t.tag))", wide: 64) { [weak self] in self?.send(.feature(t.tag, $0)) }; (r.arrangedSubviews.last as? Segmented)?.isEnabled = on; r.words.toolTip = t.name; l.append(r.shows(on: sample) { .feature(t.tag, $0 != 0) }) }
    return l }
  func variable(_ room: TextRoom) -> [NSView] { for b in room.bars { b.pointed = { [weak sample] a in sample?.show = a.map { .axis($0) } } }; return [sample] + room.axes }

  private func shapeMenu() {
    guard let s = look else { return }; let l = Fonts.letterings(s).filter { !["sups", "subs"].contains($0.tag) }; guard !l.isEmpty else { editor?.say(Refusal("\(s.family) has no other letter shapes")); return }
    MenuList.show(l.map { t in let on = s.features[t.tag].map { $0 > 0 } ?? t.isUsual; return MenuEntry(t.name, shortcut: t.tag, checked: on) { [weak self] in self?.send(.feature(t.tag, !on)) } }, from: shapes.bounds, in: shapes, search: l.count > 14) }
  func show(_ m: TextModel, _ r: Range<Int>?, caret: Range<Int>?) {
    guard let g = editor?.engine else { return }; let all = m.looks(r), s = all[0]; look = s; sample.style = s; trim.index = m.trimmed ? 1 : 0; along.index = min(m.alignH, 3); func one<T: Equatable>(_ f: (TextStyle) -> T) -> Bool { all.allSatisfy { f($0) == f(s) } }
    let k = m.list(r ?? caret); list.index = k.map { [0: 0, 1: 2, 2: 1][$0] ?? 0 }; out.isEnabled = k != 0 && list.isEnabled; deeper.isEnabled = out.isEnabled
    lines.index = one(\.decoration) ? min(s.decoration, 2) : nil; letters.index = one(\.textCase) ? min(s.textCase, 4) : nil; func script(_ s: TextStyle) -> Int { s.position > 0 ? s.position : s.features["sups"] == 1 ? 2 : s.features["subs"] == 1 ? 1 : 0 }; position.index = one(script) ? script(s) : nil
    let to = all.map { g.scene.goal(of: $0) }, same = one { g.scene.goal(of: $0) }; goal = same ? to[0] : nil; named = goal.map { g.scene.called($0) ?? "Missing layer" } ?? ""; if same { link.value = named } else { link.isMixed = true }; open.isEnabled = goal != nil
    cut.index = m.truncates ? 1 : 0; most.isEnabled = on; most.value = String(m.maxLines)
  }
}

extension Fonts {
  /// The font of a style for words in the panel, with its features and axes.
  static func sample(_ s: TextStyle, _ size: CGFloat) -> NSFont? {
    var a: [NSFontDescriptor.AttributeName: Any] = [.family: s.family, .face: s.style]
    if !s.features.isEmpty { a[.featureSettings] = s.features.sorted { $0.key < $1.key }.map { [kCTFontOpenTypeFeatureTag as String: $0.key, kCTFontOpenTypeFeatureValue as String: $0.value] as [String: Any] } }
    if !s.variations.isEmpty { a[.variation] = Dictionary(s.variations.map { ($0.tag, $0.value) }, uniquingKeysWith: { $1 }) }
    return NSFont(descriptor: NSFontDescriptor(fontAttributes: a), size: size) }
}
