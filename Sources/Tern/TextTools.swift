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
  private let most = Field("", range: 0...999, help: "Max lines; 0 is until the box is full"); let sample = TypeSample()
  /// A sum about one of these numbers, for each text and each stretch that differs.
  var sum: ((LayerNumber, @escaping (Double) -> Double) -> Void)?
  private var shapes: Button!, look: TextStyle?
  /// `styles` leaves out what a shared style can't hold.
  init(_ e: Editor, on: Bool, styles: Bool, _ f: @escaping (TextChange) -> Void) {
    editor = e; send = f; self.styles = styles; self.on = on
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
    for v in [along, list, lines, letters, position, cut, most, trim, shapes!, wrap, kind, skips, thick, away, plain!] as [Control] { v.isEnabled = on } }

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
    let hasList = list.index.map { $0 > 0 } ?? true
    // Pointing at the name of a row shows it in use, pointing at a choice shows that one.
    var l: [NSView] = [sample]
    l.append(row("Alignment", along, 104) { .align($0) }); more.icon = Self.unfolded ? "chevron.down" : "chevron.right"; more.setAccessibilityExpanded(Self.unfolded); l.append(Setting("Decoration", lines, wide: 80, end: underlined ? more : nil).shows(on: sample) { [weak self] i in .line(i ?? max(self?.lines.index ?? 1, 1)) }); if underlined, Self.unfolded { l += details }; l.append(row("Case", letters, 136) { .letters($0) }); l.append(SideLine())
    l.append(row("Vertical trim", trim, 56) { .trim($0) }); l.append(row("List style", list, 80) { .list($0) })
    if hasList { l.append(room.lists.shows(on: sample) { _ in .listGap }) }
    l.append(room.gaps.shows(on: sample) { _ in .gap }); l.append(row("Truncate text", cut, 64) { .cut($0) }); if cut.index == 1 { l.append(Setting("Max lines", most, wide: 72).shows(on: sample) { _ in .cut(1) }) }; l.append(row("Wrap style", wrap, 140) { .wrap($0) })
    return l }
  private func row(_ n: String, _ c: Segmented, _ w: CGFloat, _ f: @escaping (Int) -> TypeSample.Show) -> NSView { Setting(n, c, wide: w).shows(on: sample) { [weak c] i in f(i ?? max(c?.index ?? 1, 1)) } }
  /// The second page, in the order of https://help.figma.com/hc/en-us/articles/4913951097367. What the font offers is only read when someone looks. "If a font doesn't support a specific OpenType feature, it will be greyed out."
  func details(_ room: TextRoom) -> [NSView] {
    var l: [NSView] = [sample, Setting.head("Indentation"), room.indents.shows(on: sample) { _ in .indent }, room.hangMarks.shows(on: sample) { .hangMarks($0 != 0) }, room.hangLists.shows(on: sample) { .hangList($0 != 0) }]; guard let s = look else { return l }
    let has = Fonts.offers(s), all = Fonts.letterings(s); func isOn(_ t: String) -> Bool { s.features[t].map { $0 > 0 } ?? Lettering.usual(t) }
    func dim(_ r: Setting, _ ok: Bool) -> Setting { if !ok { r.words.alphaValue = 0.45; r.words.toolTip = "\(s.family) doesn’t have this"; r.toolTip = r.words.toolTip }; for case let c as Control in r.arrangedSubviews { c.isEnabled = on && ok; if !ok { c.toolTip = r.words.toolTip } }; return r }
    func flip(_ t: String, _ name: String) -> NSView { let ok = has.contains(t), r = dim(Setting.onOff(name, isOn(t), "\(name) (\(t))", wide: 64) { [weak self] in self?.send(.feature(t, $0)) }, ok); if ok { r.words.toolTip = name }; return ok ? r.shows(on: sample) { .feature(t, $0 != 0) } : r }
    /// One of two kinds of figures. `b` is the feature for the second kind, `a` the one for the first, where the font has it.
    func pair(_ name: String, _ a: String, _ b: String, _ words: (String, String), _ wide: CGFloat) -> NSView {
      let second = has.contains(b) ? isOn(b) : has.contains(a) && !isOn(a), c = Segmented([.init(words.0), .init(words.1)], index: second ? 1 : 0, help: name)
      c.pick = { [weak self] i in guard (i == 1) != second else { return }; self?.send(has.contains(b) ? .feature(b, i == 1) : .feature(a, i == 0)) }; let ok = has.contains(a) || has.contains(b), r = dim(Setting(name, c, wide: wide), ok); return ok ? r.shows(on: sample) { .feature(has.contains(b) ? b : a, has.contains(b) ? $0 == 1 : $0 == 0) } : r }
    func none(_ s: String) -> NSView { let t = label(s, 11); t.heightAnchor.constraint(equalToConstant: 20).isActive = true; return t }
    l += [SideLine(), Setting.head("Letter case"), row("Case", letters, 136) { .letters($0) }, flip("case", "Case-sensitive forms"), flip("cpsp", "Capital spacing")]
    l += [SideLine(), Setting.head("Numbers"), pair("Style", "pnum", "tnum", ("Proportional", "Monospace"), 164), pair("Figures", "lnum", "onum", ("Lining", "Old-style"), 132), row("Position", position, 96) { .position($0) }, flip("frac", "Fractions"), flip("zero", "Slashed zero")]
    l += [SideLine(), Setting.head("Letterforms"), flip("liga", "Ligatures"), flip("dlig", "Rare ligatures"), flip("calt", "Contextual alternates"), flip("ordn", "Ordinals")]
    let sets = all.filter { $0.tag.hasPrefix("ss") }, forms = all.filter { $0.tag.hasPrefix("cv") }, said: Set<String> = ["case", "cpsp", "pnum", "tnum", "lnum", "onum", "frac", "zero", "liga", "dlig", "calt", "ordn", "kern", "numr", "dnom", "sups", "subs"]
    l += [SideLine(), Setting.head("Stylistic sets")] + (sets.isEmpty ? [none("None in this font")] : sets.map { flip($0.tag, $0.name) }); l += [SideLine(), Setting.head("Character variants")] + (forms.isEmpty ? [none("None in this font")] : forms.map { flip($0.tag, $0.name) })
    l += [SideLine(), Setting.head("Horizontal spacing"), flip("kern", "Kerning"), SideLine(), Setting.head("More features"), flip("numr", "Numerators"), flip("dnom", "Denominators")] + all.filter { !said.contains($0.tag) && !$0.tag.hasPrefix("ss") && !$0.tag.hasPrefix("cv") }.map { flip($0.tag, $0.name) }
    return l }
  func variable(_ room: TextRoom) -> [NSView] { for b in room.bars { b.pointed = { [weak sample] a in sample?.show = a.map { .axis($0) } } }; return [sample] + room.axes }

  private func shapeMenu() {
    guard let s = look else { return }; let l = Fonts.letterings(s).filter { !["sups", "subs"].contains($0.tag) }; guard !l.isEmpty else { editor?.say(Refusal("\(s.family) has no other letter shapes")); return }
    MenuList.show(l.map { t in let on = s.features[t.tag].map { $0 > 0 } ?? t.isUsual; return MenuEntry(t.name, shortcut: t.tag, checked: on) { [weak self] in self?.send(.feature(t.tag, !on)) } }, from: shapes.bounds, in: shapes, search: l.count > 14) }
  /// `others` are texts selected along with this one. What they don't have in common shows as mixed.
  func show(_ m: TextModel, _ r: Range<Int>?, caret: Range<Int>?, others: [TextModel] = []) {
    guard let g = editor?.engine else { return }; let all = m.looks(r) + others.flatMap { $0.looks(nil) }, s = all[0]; func shared<T: Equatable>(_ f: (TextModel) -> T) -> Bool { let v = f(m); return others.allSatisfy { f($0) == v } }; look = s; sample.style = s; trim.index = m.trimmed ? 1 : 0; along.index = min(m.alignH, 3); func one<T: Equatable>(_ f: (TextStyle) -> T) -> Bool { all.allSatisfy { f($0) == f(s) } }
    let k = m.list(r ?? caret); list.index = k.map { [0: 0, 1: 2, 2: 1][$0] ?? 0 };
    lines.index = one(\.decoration) ? min(s.decoration, 2) : nil; letters.index = one(\.textCase) ? min(s.textCase, 4) : nil; func script(_ s: TextStyle) -> Int { s.position > 0 ? s.position : s.features["sups"] == 1 ? 2 : s.features["subs"] == 1 ? 1 : 0 }; position.index = one(script) ? script(s) : nil
    underlined = all.contains { $0.decoration == 1 }; wrap.index = one(\.wrap) ? s.wrap : nil; let u = all.first { $0.decoration == 1 } ?? s, drawn = all.filter { $0.decoration == 1 }; func alike<T: Equatable>(_ f: (Underline) -> T) -> Bool { drawn.allSatisfy { f($0.under) == f(u.under) } }
    kind.index = alike(\.kind) ? u.under.kind : nil; skips.index = alike(\.skips) ? (u.under.skips ? 1 : 0) : nil; func said(_ v: TextStyle.Measure?) -> String { v.map { Field.text(Double($0.value)) + ($0.units == 2 ? "%" : "") } ?? "" }
    if alike(\.thickness) { thick.value = said(u.under.thickness) } else { thick.isMixed = true }; if alike(\.offset) { away.value = said(u.under.offset) } else { away.isMixed = true }
    let c = u.under.color ?? m.color(u), same = drawn.allSatisfy { ($0.under.color ?? m.color($0)) == c }; if same { tint.set(NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: 1), enabled: on); tint.alpha.isEnabled = on; tint.alpha.value = Field.text(Double(c[3]) * 100) } else { tint.setMixed() }; plain.isHidden = !drawn.contains { $0.under.color != nil }
    cut.index = m.truncates ? 1 : 0; most.isEnabled = on; most.value = String(m.maxLines)
    guard !others.isEmpty else { return }
    if !shared(\.trimmed) { trim.index = nil }; if !shared(\.alignH) { along.index = nil }; if !shared(\.truncates) { cut.index = nil }; if !shared(\.maxLines) { most.isMixed = true }
    if !shared({ $0.list(nil) }) { list.index = nil };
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
