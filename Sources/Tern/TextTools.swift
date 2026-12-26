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
  private let wrap = Segmented([.init("Auto"), .init("Balance"), .init("Pretty")], help: "Wrap style")
  private let kind = Segmented([.init(icon: "tern.line.solid", help: "Solid"), .init(icon: "tern.line.dotted", help: "Dotted"), .init(icon: "tern.line.wavy", help: "Wavy")], help: "Underline style"), skips = Segmented([.init(icon: "minus", help: "Off"), .init(icon: "checkmark", help: "On")], help: "Skip ink")
  private let thick = Field("", numeric: false, range: 0...1000, help: "Underline thickness: pixels, or a part of the font size with %"), away = Field("", numeric: false, range: -1000...1000, help: "Underline offset: pixels, or a part of the font size with %"), tint = ColorField()
  private var more: Button!, plain: Button!, underlined = false
  /// Underline details are unfolded.
  private static var unfolded = false
  private let link = Field(icon: "link", numeric: false, help: "Link to a web address"), most = Field("", range: 0...999, help: "Max lines; 0 is until the box is full"); let sample = TypeSample()
  /// A sum about one of these numbers, for each text and each stretch that differs.
  var sum: ((LayerNumber, @escaping (Double) -> Double) -> Void)?
  private var out: Button!, deeper: Button!, open: Button!, shapes: Button!, look: TextStyle?, goal: LinkGoal?, named = ""
  /// `styles` leaves out what a shared style can't hold.
  init(_ e: Editor, on: Bool, styles: Bool, _ f: @escaping (TextChange) -> Void) {
    editor = e; send = f; self.styles = styles; self.on = on
    out = Button("", icon: "decrease.indent", .ghost, help: "One level up (Shift-Tab)") { f(.indent(-1)) }; deeper = Button("", icon: "increase.indent", .ghost, help: "One level deeper (Tab)") { f(.indent(1)) }
    open = Button("", icon: "arrow.up.right", .ghost, help: "Open the link") { [weak self] in guard let g = self?.goal else { NSSound.beep(); return }; self?.editor?.follow(g) }
    shapes = Button("OpenType features", icon: "textformat.alt", .secondary, help: "Ligatures, stylistic sets and other letters this font has") { [weak self] in self?.shapeMenu() }
    along.pick = { f(.alignH($0)) }; list.pick = { f(.list([0, 2, 1][$0])) }; lines.pick = { f(.decoration($0)) }; letters.pick = { f(.textCase($0)) }; position.pick = { f(.position($0)) }; cut.pick = { f(.truncate($0 == 1)) }; trim.pick = { f(.trim($0 == 1)) }; most.commit = { if let v = Double($0) { f(.maxLines(Int(v))) } }; most.scrubbed = { f(.maxLines(Int($0))) }
    wrap.pick = { f(.wrap($0)) }; kind.pick = { f(.lineKind($0)) }; skips.pick = { f(.lineSkips($0 == 1)) }; thick.placeholder = "Auto"; away.placeholder = "Auto"
    func length(_ v: Field, _ low: CGFloat, _ make: @escaping (TextStyle.Measure?) -> TextChange) { v.commit = { [weak self] t in
      let s = t.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: "px", with: ""); if s.isEmpty || s == "auto" { f(make(nil)) } else if let n = Field.evaluate(s.replacingOccurrences(of: "%", with: "")), n >= Double(low), abs(n) <= 1000 { f(make(.init(CGFloat(n), s.contains("%") ? 2 : 1))) } else { NSSound.beep(); self?.again?() } } }
    for (v, k) in [(thick, LayerNumber.underlineThickness), (away, .underlineOffset), (most, .maxLines), (tint.alpha, .underlineOpacity)] { v.each = { [weak self] in self?.sum?(k, $0) } }
    thick.measure = { [weak self] t in TextPanel.measure(t) { self?.look.map { Double(max(Fonts.underline($0).rounded(), 1)) } } }; away.measure = { t in TextPanel.measure(t) { 0 } }
    length(thick, 0) { .lineThickness($0) }; length(away, -1000) { .lineOffset($0) }
    func parts(_ c: NSColor) -> [CGFloat]? { c.usingColorSpace(.sRGB).map { [$0.redComponent, $0.greenComponent, $0.blueComponent, $0.alphaComponent] } }
    tint.commit = { if let q = parts($0) { f(.lineColor(q)) } }; tint.pick = { [weak self] in if let self, var q = parts($0) { q[3] = CGFloat((Double(tint.alpha.value) ?? 100) / 100); f(.lineColor(q)) } }; tint.alpha.commit = { [weak self] t in if let self, let v = Double(t), var q = parts(tint.full) { q[3] = CGFloat(v / 100); f(.lineColor(q)) } }
    tint.spot.role = "underline"; plain = Button("", icon: "arrow.uturn.backward", .ghost, help: "Use the color of the text") { f(.lineColor(nil)) }
    more = Button("", icon: "chevron.right", .ghost, help: "Underline details") { [weak self] in Self.unfolded.toggle(); self?.editor?.settle() }
    link.placeholder = "Add a link"; link.commit = { [weak self] t in guard let self, t != named, let c = editor?.link(typed: t) else { self?.link.value = self?.named ?? ""; return }; f(c) }
    for v in [along, list, lines, letters, position, link, cut, most, trim, shapes!, out!, deeper!, wrap, kind, skips, thick, away, plain!] as [Control] { v.isEnabled = on } }

  /// The rows in the panel itself, for a shared style.
  var inline: [NSView] { [Setting("Decoration", lines, wide: 80), Setting("Case", letters, wide: 136), Setting("Position", position, wide: 96), Setting("Wrap style", wrap, wide: 140), shapes] }
  /// What the panel has to do when a field held something that can't be read.
  var again: (() -> Void)?
  /// What decides which rows there are.
  var shape: String { "\(underlined) \(Self.unfolded)" }
  /// The line under letters, one row for each thing about it.
  private var details: [NSView] {
    func so(_ f: (inout Underline) -> Void) -> TypeSample.Show { var u = look?.under ?? Underline(); f(&u); return .under(u) }
    let l: [NSView] = [Setting("Style", kind, wide: 96).shows(on: sample) { i in so { if let i { $0.kind = i } } }, Setting("Thickness", thick, wide: 72).shows(on: sample) { _ in so { _ in } }, Setting("Offset", away, wide: 72).shows(on: sample) { _ in so { _ in } },
      Setting("Skip ink", skips, wide: 64).shows(on: sample) { i in so { if let i { $0.skips = i == 1 } } }, Setting("Color", tint, wide: 132, end: plain).shows(on: sample) { _ in so { _ in } }]
    return l.map { v in
      let s = NSStackView(views: [v]); s.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 0); v.trailingAnchor.constraint(equalTo: s.trailingAnchor).isActive = true; v.leadingAnchor.constraint(equalTo: s.leadingAnchor, constant: 12).isActive = true; return s } }
  /// The first page of the window. `room` has the rows for paragraphs.
  func basics(_ room: TextRoom) -> [NSView] {
    let deep = NSStackView(views: [out, deeper]); deep.spacing = 0; let hasList = list.index.map { $0 > 0 } ?? true
    // Pointing at the name of a row shows it in use, pointing at a choice shows that one.
    var l: [NSView] = [sample]
    l.append(row("Alignment", along, 104) { .align($0) }); more.icon = Self.unfolded ? "chevron.down" : "chevron.right"; more.setAccessibilityExpanded(Self.unfolded); l.append(Setting("Decoration", lines, wide: 80, end: underlined ? more : nil).shows(on: sample) { [weak self] i in .line(i ?? max(self?.lines.index ?? 1, 1)) }); if underlined, Self.unfolded { l += details }; l.append(row("Case", letters, 136) { .letters($0) }); l.append(SideLine())
    l.append(row("Vertical trim", trim, 56) { .trim($0) }); l.append(row("List style", list, 80) { .list($0) })
    if hasList { l.append(Setting("List level", deep, wide: nil).shows(on: sample) { _ in .level }); l.append(room.lists.shows(on: sample) { _ in .listGap }) }
    l.append(room.gaps.shows(on: sample) { _ in .gap }); l.append(row("Truncate text", cut, 64) { .cut($0) }); if cut.index == 1 { l.append(Setting("Max lines", most, wide: 72).shows(on: sample) { _ in .cut(1) }) }; l.append(row("Wrap style", wrap, 140) { .wrap($0) })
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
  /// `others` are texts selected along with this one. What they don't have in common shows as mixed.
  func show(_ m: TextModel, _ r: Range<Int>?, caret: Range<Int>?, others: [TextModel] = []) {
    guard let g = editor?.engine else { return }; let all = m.looks(r) + others.flatMap { $0.looks(nil) }, s = all[0]; func shared<T: Equatable>(_ f: (TextModel) -> T) -> Bool { let v = f(m); return others.allSatisfy { f($0) == v } }; look = s; sample.style = s; trim.index = m.trimmed ? 1 : 0; along.index = min(m.alignH, 3); func one<T: Equatable>(_ f: (TextStyle) -> T) -> Bool { all.allSatisfy { f($0) == f(s) } }
    let k = m.list(r ?? caret); list.index = k.map { [0: 0, 1: 2, 2: 1][$0] ?? 0 }; out.isEnabled = k != 0 && list.isEnabled; deeper.isEnabled = out.isEnabled
    lines.index = one(\.decoration) ? min(s.decoration, 2) : nil; letters.index = one(\.textCase) ? min(s.textCase, 4) : nil; func script(_ s: TextStyle) -> Int { s.position > 0 ? s.position : s.features["sups"] == 1 ? 2 : s.features["subs"] == 1 ? 1 : 0 }; position.index = one(script) ? script(s) : nil
    underlined = all.contains { $0.decoration == 1 }; wrap.index = one(\.wrap) ? s.wrap : nil; let u = all.first { $0.decoration == 1 } ?? s, drawn = all.filter { $0.decoration == 1 }; func alike<T: Equatable>(_ f: (Underline) -> T) -> Bool { drawn.allSatisfy { f($0.under) == f(u.under) } }
    kind.index = alike(\.kind) ? u.under.kind : nil; skips.index = alike(\.skips) ? (u.under.skips ? 1 : 0) : nil; func said(_ v: TextStyle.Measure?) -> String { v.map { Field.text(Double($0.value)) + ($0.units == 2 ? "%" : "") } ?? "" }
    if alike(\.thickness) { thick.value = said(u.under.thickness) } else { thick.isMixed = true }; if alike(\.offset) { away.value = said(u.under.offset) } else { away.isMixed = true }
    let c = u.under.color ?? m.color(u), same = drawn.allSatisfy { ($0.under.color ?? m.color($0)) == c }; if same { tint.set(NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: 1), enabled: on); tint.alpha.isEnabled = on; tint.alpha.value = Field.text(Double(c[3]) * 100) } else { tint.setMixed() }; plain.isHidden = !drawn.contains { $0.under.color != nil }
    let to = all.map { g.scene.goal(of: $0) }, linked = one { g.scene.goal(of: $0) }; goal = linked ? to[0] : nil; named = goal.map { g.scene.called($0) ?? "Missing layer" } ?? ""; if linked { link.value = named } else { link.isMixed = true }; open.isEnabled = goal != nil
    cut.index = m.truncates ? 1 : 0; most.isEnabled = on; most.value = String(m.maxLines)
    guard !others.isEmpty else { return }
    if !shared(\.trimmed) { trim.index = nil }; if !shared(\.alignH) { along.index = nil }; if !shared(\.truncates) { cut.index = nil }; if !shared(\.maxLines) { most.isMixed = true }
    if !shared({ $0.list(nil) }) { list.index = nil }; out.isEnabled = on && ([m] + others).contains { $0.hasList }; deeper.isEnabled = out.isEnabled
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
