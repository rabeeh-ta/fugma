import AppKit
import FigCodec
import UniformTypeIdentifiers

/// Font, size, spacing, alignment and colour of a text layer, or of the letters selected while typing.
final class TextPanel: NSStackView {
  /// New text starts out like the last new text.
  static var lastStyle: TextStyle = { var s = TextStyle(); s.family = Fonts.has("Inter", "Regular") ? "Inter" : "Helvetica Neue"; s.size = 12; s.color = [0, 0, 0, 1]; return s }()
  /// Someone chose a color for the last new text. Until then a new one is black, or white on something dark.
  static var inked = false
  private static var families: [String] = [], loading = false

  private(set) weak var editor: Editor?; private let node: Node?; private(set) var model: TextModel, range: Range<Int>?
  private let family = Dropdown(help: "Font"), style = Dropdown(help: "Font weight"), size = Field(icon: "textformat.size", range: 1...2000, help: "Font size")
  private let line = Field(icon: "arrow.up.and.down.text.horizontal", numeric: false, range: 1...9999, help: "Line height"), tracking = Field(icon: "arrow.left.and.right.text.vertical", numeric: false, range: -999...999, help: "Letter spacing")
  private let across = Segmented([.init(icon: "text.alignleft", help: "Text align left"), .init(icon: "text.aligncenter", help: "Text align center"), .init(icon: "text.alignright", help: "Text align right")], help: "Horizontal alignment")
  private let down = Segmented([.init(icon: "arrow.up.to.line", help: "Align top"), .init(icon: "arrow.up.and.down", help: "Align middle"), .init(icon: "arrow.down.to.line", help: "Align bottom")], help: "Vertical alignment")
  /// How the layer gets its size. It stands in Layout.
  let box = Segmented([.init(icon: "arrow.left.and.right", help: "Auto width"), .init(icon: "arrow.up.and.down", help: "Auto height"), .init(icon: "square", help: "Fixed size")], help: "Resizing")
  /// The row of a shared style in place of font, size and spacing, and its own settings under everything.
  private let worn = Shelf(), below = NSStackView(); private var plainRows: [NSView] = [], gear: Button!, shown = "", way: Button!, wayRow: NSView!
  private let color = ColorField()
  private var styles: [String] = []

  /// Set when a shared style is edited here: its changes go there.
  private let instead: ((TextChange) -> Void)?; private var tools: TextTools?, room: TextRoom?
  /// The layers a key works on, or nil when their text can't be changed.
  var targets: [Node]? { guard instead == nil, model.missingFonts.isEmpty, model.untouchable == nil, crowd.allSatisfy({ $0.model.missingFonts.isEmpty && $0.model.untouchable == nil }) else { return nil }; return crowd.isEmpty ? [node].compactMap { $0 } : crowd.map(\.node) }
  /// Several texts are selected: every change goes to all of them.
  private var crowd: [(node: Node, model: TextModel)] = []
  /// The variables for the font and its weight, first in their lists.
  func tie(_ f: (name: String?, entries: () -> [MenuEntry])?, _ s: (name: String?, entries: () -> [MenuEntry])?) { family.ahead = f?.entries; style.ahead = s?.entries; if family.follows != f?.name { family.follows = f?.name }; if style.follows != s?.name { style.follows = s?.name } }
  init(_ e: Editor, _ n: Node?, _ m: TextModel, instead: ((TextChange) -> Void)? = nil, crowd: [(node: Node, model: TextModel)] = []) {
    self.instead = instead; self.crowd = crowd; editor = e; node = n; model = m; super.init(frame: .zero); orientation = .vertical; alignment = .leading; spacing = 0
    var rows: [NSView] = []
    let missing = m.missingFonts, closed = crowd.contains { $0.model.untouchable != nil || !$0.model.missingFonts.isEmpty }, why = closed ? "Some of these texts can only be changed one by one" : m.untouchable
    if let why { rows.append(Self.words(why + ".")) }
    else if !missing.isEmpty {
      rows.append(Self.words((missing.count == 1 ? "\(missing[0]) isn't on this Mac." : missing.joined(separator: ", ") + " aren't on this Mac.") + " Add the font or choose another to edit this text."))
      let pick = Button("Choose font", .secondary, help: "Use another font instead") { [weak self] in self?.replace() }, add = Button("Add font file…", .secondary, help: "Use a font file you have") { [weak self] in self?.addFont() }
      rows.append(Group.pair(add, pick)); rows.append(Button("Replace in whole file…", .secondary, help: "Use another font everywhere this one is used") { [weak e] in e?.missingFonts() }) }; if closed ? crowd.contains(where: { !$0.model.missingFonts.isEmpty }) : !missing.isEmpty { family.icon = "tern.missing" }
    way = Button("", icon: "tern.reads.left", .ghost, help: "Text direction") { [weak self] in guard let self else { return }; change(.side(model.side(editor?.texting?.selection ?? range) == 2 ? 1 : 2)) }
    let two = Group.pair(style, size); plainRows = [family, two, Captioned("Line height", "Letter spacing", row: Group.pair(line, tracking))]; let turns = readsBack && instead == nil; way.isEnabled = missing.isEmpty && why == nil
    gear = Button("", icon: "slider.horizontal.3", .ghost, help: "Type settings") { [weak e] in if let e, let a = e.asides["type"] { SideWindow.toggle(a, e) } }
    rows += [worn] + plainRows + (instead == nil ? [Captioned("Alignment", row: Group.row(Group.pair(across, down), gear))] + (turns ? [Captioned("Text direction", row: Group.pair(Button.cells([way]), NSView()))] : []) + [color] : [])
    let g = Group("Typography", rows, accessory: instead == nil ? e.styling(.text, nil) : nil); addArrangedSubview(g); g.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
    do { let on = missing.isEmpty && why == nil, t = TextTools(e, on: on, styles: instead != nil) { [weak self] in self?.change($0) }, q = TextRoom(on: on, styles: instead != nil) { [weak self] in self?.change($0) }; tools = t; room = q; t.sum = { [weak self] in self?.sum($0, $1) }; q.sum = { [weak self] in self?.sum($0, $1) }; gear.isEnabled = on; t.again = { [weak self] in if let self { show(model, range) } } }
    below.orientation = .vertical; below.spacing = 0; addArrangedSubview(below); below.widthAnchor.constraint(equalTo: widthAnchor).isActive = true; wear()
    for v in [family, style, size, line, tracking, across, down, box] as [Control] { v.isEnabled = missing.isEmpty && why == nil }
    size.options = { [weak self] in [10, 12, 14, 16, 18, 20, 24, 32, 40, 48, 64, 96].map { v in var m = MenuEntry("\(v)") { self?.change(.size(CGFloat(v))) }; if self?.instead == nil { m.tries = { self?.tryOut(.size(CGFloat(v))) } }; return m } }
    size.commit = { [weak self] in if let v = Double($0) { self?.change(.size(CGFloat(v))) } }; size.scrubbed = { [weak self] in self?.change(.size(CGFloat($0))) }
    if instead == nil { size.codes = Bound.fontSize; line.codes = Bound.line; tracking.codes = Bound.spacing }
    count(size, .fontSize); count(line, .lineHeight); count(tracking, .letterSpacing); color.alpha.each = { [weak self] in self?.sum(.textOpacity, $0) }
    line.placeholder = "Auto"; line.commit = { [weak self] in self?.setLine($0) }; tracking.commit = { [weak self] in self?.setSpacing($0) }
    line.options = { [weak self] in [MenuEntry("Auto") { self?.change(.line(.init(100, 2))) }] + [100, 120, 140, 150, 160].map { v in MenuEntry("\(v)%") { self?.change(.line(.init(CGFloat(v) / 100, 0))) } } }
    family.custom = { [weak self, weak e] in guard let self, let e else { return [] }; FontList.look(e); let l = model.looks(range); return FontList.entries(Self.families, now: l.allSatisfy { $0.family == l[0].family } ? l[0].family : nil, file: FontList.inFile(e), tries: instead == nil ? { [weak self] in self?.tryOut(.font($0, nil)) } : nil) { [weak self] in self?.change(.font($0, nil)) } }
    family.sieve = { [weak e] in FontList.sieve(e.map(FontList.inFile) ?? []) }
    family.pick = { [weak self] in guard let self, Self.families.indices.contains($0) else { return }; self.change(.font(Self.families[$0], nil)) }
    style.pick = { [weak self] in guard let self, self.styles.indices.contains($0), let f = self.model.looks(self.range).first?.family else { return }; self.change(.font(f, self.styles[$0])) }
    if instead == nil {
      style.custom = { [weak self] in guard let self, let s = model.looks(range).first else { return [] }; return styleEntries(style, s) }
      let back = { [weak self] in guard let self else { return }; editor?.texting?.unchange(); editor?.hands.stop() }; for d in [family, style] { d.untry = back }; for f in [size, line, tracking] { f.untry = back }
      style.tries = { [weak self] in guard let self, styles.indices.contains($0), let f = model.looks(range).first?.family else { return }; tryOut(.font(f, styles[$0])) } }
    across.pick = { [weak self] in self?.change(.alignH($0)) }; down.pick = { [weak self] in self?.change(.alignV($0)) }; box.pick = { [weak self] in self?.change(.autoSize([1, 2, 0][$0])) }
    func parts(_ c: NSColor) -> [CGFloat]? { c.usingColorSpace(.sRGB).map { [$0.redComponent, $0.greenComponent, $0.blueComponent, $0.alphaComponent] } }
    color.commit = { [weak self] in if let q = parts($0) { self?.change(.color(q)) } }
    color.pick = { [weak self] in guard let self, var q = parts($0) else { return }; q[3] = CGFloat((Double(self.color.alpha.value) ?? 100) / 100); self.change(.color(q)) }
    color.alpha.commit = { [weak self] t in guard let self, let v = Double(t), let s = self.model.looks(self.range).first else { return }; var q = self.model.color(s); q[3] = CGFloat(v / 100); self.change(.color(q)) }
    color.preview = { [weak self] in if let q = parts($0) { self?.editor?.texting?.change(.color(q), live: true) } }
    show(m, nil); Self.warm { [weak self] in guard let self else { return }; self.show(self.model, self.range) }
  }
  required init?(coder: NSCoder) { nil }
  /// Some letters in these texts are read from right to left. https://help.figma.com/hc/en-us/articles/4972283635863
  var readsBack: Bool { model.hasRTL || crowd.contains { $0.model.hasRTL } }
  private func showWay(_ m: TextModel, _ r: Range<Int>?) { let s = m.side(r); way.icon = s == 2 ? "tern.reads.right" : "tern.reads.left"; way.toolTip = s == 2 ? "Right to left. Click for left to right" : "Left to right. Click for right to left"; way.setAccessibilityLabel("Text direction"); way.setAccessibilityValue(s == 2 ? "Right to left" : "Left to right") }
  /// Lists, links, letter case, paragraphs and what the font offers come in a window behind the button at the end of the alignment row. A shared style has them under its font.
  private func unfold(_ m: TextModel) {
    guard let t = tools, let q = room else { return }; let s = m.looks(range)[0], now = "\(q.axes.count) \(m.hasList) \(m.truncates) \(s.fontName) \(s.features) \(t.shape)"; defer { shown = now }
    if instead != nil { guard shown.isEmpty || now != shown else { return }; below.arrangedSubviews.forEach { $0.removeFromSuperview() }; let g = Group("Type settings", t.inline + q.inline); below.addArrangedSubview(g); g.widthAnchor.constraint(equalTo: below.widthAnchor).isActive = true; return }
    guard let e = editor, gear.isEnabled else { return }; let a = Aside("type", "Type settings", from: gear, tabs: [("Basics", { [weak t, weak q] in if let t, let q { return t.basics(q) }; return [] }), ("Details", { [weak t, weak q] in if let t, let q { return t.details(q) }; return [] })] + (q.axes.isEmpty ? [] : [("Variable", { [weak t, weak q] in if let t, let q { return t.variable(q) }; return [] })]))
    let again = !shown.isEmpty && now != shown; if shown.isEmpty { e.offer(a) } else { e.asides["type"] = a }; if again, SideWindow.current?.aside.key == "type" { e.settle() } }
  /// A shared style takes the place of the fields it decides.
  private func wear() {
    guard instead == nil else { return }; let l = editor?.stylePanel?.rows(.text); worn.fill(l ?? []); for v in plainRows { v.isHidden = l != nil }
    below.arrangedSubviews.forEach { $0.removeFromSuperview() } }
  private static func words(_ s: String) -> NSTextField { let l = label(s, 12); l.maximumNumberOfLines = 0; l.lineBreakMode = .byWordWrapping; l.preferredMaxLayoutWidth = 180; return l }
  /// The list of fonts takes a moment to read, so it is read once, away from the main thread.
  static func warm(_ done: @escaping () -> Void) {
    guard families.isEmpty, !loading else { return }; loading = true
    DispatchQueue.global(qos: .userInitiated).async { let f = Fonts.families; defer { _ = Fonts.kinds }; DispatchQueue.main.async { families = f; loading = false; done() } }
  }
  static func reload() { families = []; (NSApp.delegate as? App)?.editor?.fonts.look(after: 0.2, again: true) }

  /// While typing: the text that is typed in, and those that change along.
  func typing(_ m: TextModel, _ r: Range<Int>, _ n: Node?, _ others: [(node: Node, model: TextModel)]) {
    if !crowd.isEmpty { for i in crowd.indices { if crowd[i].node === n { crowd[i].model = m } else if let o = others.first(where: { $0.node === crowd[i].node }) { crowd[i].model = o.model } }; busy = n }; show(m, r) }
  private weak var busy: Node?
  /// In a scaled instance lengths are shown, and typed, as large as they are drawn.
  private var drawn: CGFloat { (busy ?? node ?? crowd.first?.node)?.grown ?? 1 }
  /// Whoever else shows the words of the text hears of new ones.
  var told: ((TextModel) -> Void)?
  func show(_ m: TextModel, _ r: Range<Int>?) {
    told?(m)
    model = m; range = r?.isEmpty == true ? nil : r; let m = m.enlarged(by: drawn), crowd = self.crowd.map { (node: $0.node, model: $0.model.enlarged(by: $0.node.grown)) }
    var all = m.looks(range); let s = all[0]; if !crowd.isEmpty { var seen = Set(all.indices.map { all[$0] }.map { "\($0)" }); for x in crowd where range == nil || x.node !== busy { for k in x.model.looks(nil) where seen.insert("\(k)").inserted { all.append(k) } } }
    func one<T: Equatable>(_ f: (TextStyle) -> T) -> Bool { all.allSatisfy { f($0) == f(s) } }
    let list = Self.families.contains(s.family) ? Self.families : Self.families.isEmpty ? [s.family] : Self.families
    if family.items != list { family.items = list }
    if one(\.family), let i = list.firstIndex(of: s.family) { family.index = i } else if one(\.family) { family.items = [s.family] + list; family.index = 0 } else { family.isMixed = true }
    styles = Fonts.styles(s.family).map(\.name); if !styles.contains(where: { $0.lowercased().filter { $0 != " " } == s.style.lowercased().filter { $0 != " " } }) { styles.insert(s.style, at: 0) }
    if style.items != styles { style.items = styles }; if instead == nil, one(\.family), let e = editor, !Fonts.axes(s).isEmpty { AxisMenu.look(e, s.family) }
    if one(\.fontName) { style.index = styles.firstIndex { $0.lowercased().filter { $0 != " " } == s.style.lowercased().filter { $0 != " " } } ?? 0 } else { style.isMixed = true }
    if !crowd.isEmpty { style.isEnabled = style.isEnabled && one(\.family) }     // a weight belongs to one font
    func set(_ f: Field, _ v: String, _ same: Bool) { if same { f.value = v } else { f.isMixed = true } }
    set(size, Field.text(Double(s.size)), one(\.size)); set(line, Self.lineText(s.line), one(\.line)); set(tracking, Field.text(Double(s.spacing.value)) + (s.spacing.units == 1 ? "" : "%"), one(\.spacing))
    if let p = editor?.texting?.pair { let s = m.looks(p)[0]; set(tracking, Field.text(Double(s.spacing.value)) + (s.spacing.units == 1 ? "" : "%"), true) }
    across.index = m.alignH < 3 ? m.alignH : nil; down.index = min(m.alignV, 2); box.index = [2, 0, 1][min(m.autoSize, 2)]
    func differ(_ f: (TextModel) -> Int) -> Bool { crowd.contains { f($0.model) != f(m) } }
    if differ(\.alignH) { across.index = nil }; if differ(\.alignV) { down.index = nil }; if differ(\.autoSize) { box.index = nil }
    // The Fill section below colours the whole layer. This row is for letters of their own colour.
    let own = editor?.texting != nil || node == nil, c = m.color(s); color.isHidden = !crowd.isEmpty || !m.missingFonts.isEmpty || m.untouchable != nil || !(own || !m.looks(nil).allSatisfy { m.color($0) == m.color(m.looks(nil)[0]) })
    if all.allSatisfy({ m.color($0) == c }) { color.set(NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: 1), enabled: true); color.alpha.value = Field.text(Double(c[3]) * 100) } else { color.setMixed() }
    let at = instead == nil ? editor?.texting?.selection : nil; let rest = crowd.filter { $0.node !== (busy ?? crowd[0].node) }.map(\.model); tools?.show(m, range, caret: at, others: rest); room?.show(m, range, others: rest); showWay(m, at ?? range); unfold(m); if at != nil, editor?.stylePanel?.typing(m, range) == true { wear() }
  }
  private static func lineText(_ m: TextStyle.Measure) -> String { m.units == 2 ? (m.value == 100 ? "" : Field.text(Double(m.value)) + "%") : m.units == 1 ? Field.text(Double(m.value)) : Field.text(Double(m.value) * 100) + "%" }
  /// "24" is pixels, "140%" is times the font size, "Auto" or nothing is the font's own.
  private func setLine(_ t: String) { if let m = Self.line(t) { change(.line(m)) } else { NSSound.beep(); show(model, range) } }
  private func setSpacing(_ t: String) { if let m = Self.spacing(t, now: model.looks(editor?.texting?.pair ?? range)[0].spacing.units) { change(.spacing(m)) } else { NSSound.beep(); show(model, range) } }
  /// Arrow keys, dragging and sums for size, line height and letter spacing. The canvas follows each step.
  private func count(_ f: Field, _ k: LayerNumber) {
    f.each = { [weak self] in self?.sum(k, $0) }; switch k {
    case .lineHeight: f.trying = { [weak self] t in if let m = Self.line(t) { self?.tryOut(.line(m)) } }
      f.measure = { [weak self] t in Self.measure(t) { guard let self, let s = self.model.looks(self.range).first else { return nil }; return Double(Fonts.lineHeight(s.enlarged(by: self.drawn)).rounded()) } }
    case .letterSpacing: f.trying = { [weak self] t in guard let self, let m = Self.spacing(t, now: model.looks(editor?.texting?.pair ?? range)[0].spacing.units) else { return }; tryOut(.spacing(m)) }; f.measure = { t in Self.measure(t) { 0 } }
    default: f.scrubbing = { [weak self] in self?.tryOut(.size(CGFloat($0))) } } }
  /// Shows a font, a weight or a size on the canvas while the pointer rests on it in a list: of the letters selected while typing, or of the selected texts in view.
  private func tryOut(_ c: TextChange) {
    guard let e = editor, instead == nil else { return }; if let t = e.texting { t.change(c, live: true); return }; if e.tooSoon(c, crowd.isEmpty ? [node].compactMap { $0 } : crowd.map(\.node), quiet: true) { return }
    let view = e.canvas.visiblePage, l = Array((crowd.isEmpty ? [node].compactMap { $0 } : crowd.map(\.node)).filter { $0.pageFrame.intersects(view) }.prefix(40)); guard !l.isEmpty else { return }
    // What is around a text moves with it.
    func outer(_ n: Node) -> Node { var k = n; while let p = k.parent, p.arranges || p.isGroup { k = p }; return k }
    e.hands.attempt(l.map(outer)) { g in try g.scene.changeTexts(l) { _ in c } } }
  func change(_ c: TextChange) {
    guard let e = editor else { return }; if let instead { instead(c); return }; if case .alignH(let v) = c { e.lastAlignment = v }
    if let t = e.texting { t.change(c); return }
    if e.tooSoon(c, crowd.isEmpty ? [node].compactMap { $0 } : crowd.map(\.node)) { show(model, range); return }
    if !crowd.isEmpty { many { _ in c }; return }
    guard let n = node, e.canvas.selected === n else { return }
    e.changeText(n) { s in var m = try s.textModel(n); try s.restyle(&m, nil, c.written(at: n.grown)); try s.write(n, m) }
  }
  private func many(_ f: @escaping (TextModel) -> TextChange?) {
    guard let e = editor else { return }; let l = crowd.map(\.node); guard e.picked.count == l.count, zip(e.picked, l).allSatisfy({ $0 === $1 }) else { return }
    e.act { g in (try g.scene.changeTexts(l, f), nil) } }
  /// ⌘B, ⌘I and ⌘U on whole text layers, the same as while typing.
  func key(_ c: String) -> Bool {
    guard ["b", "i", "u"].contains(c), model.missingFonts.isEmpty else { return false }; if !crowd.isEmpty { return keys(c) }; let l = model.looks(range); guard let s = l.first else { return false }
    if c == "u" { change(.decoration(l.allSatisfy { $0.decoration == 1 } ? 0 : 1)); return true }
    let slant = c == "i"; if Fonts.toggled(s, italic: slant) != nil { change(.emphasis(italic: slant, on: !Fonts.has(s, italic: slant))) } else { NSSound.beep() }; return true }
  /// All of them get what the first one gets, each in its own font.
  private func keys(_ c: String) -> Bool {
    guard crowd.allSatisfy({ $0.model.missingFonts.isEmpty && $0.model.untouchable == nil }), let first = model.looks(nil).first else { return false }
    if c == "u" { let on = first.decoration != 1; many { _ in .decoration(on ? 1 : 0) }; return true }
    let slant = c == "i", on = !Fonts.has(first, italic: slant)
    if crowd.contains(where: { x in x.model.looks(nil).contains { Fonts.has($0, italic: slant) != on && Fonts.toggled($0, italic: slant) != nil } }) { many { _ in .emphasis(italic: slant, on: on) } } else { NSSound.beep() }; return true }
  private func replace() { FontChoice.list(from: family.bounds, in: family) { [weak self] f in self?.change(.replaceMissing(f)) } }
  private func addFont() { guard let e = editor, let n = node else { return }; FontChoice.add(e) { e.fill(n); e.canvas.drawSelection() } }
}

/// Asks what to do when a text layer uses a font this Mac does not have. Nothing changes until the user picks.
enum FontChoice {
  static func ask(_ m: TextModel, from r: NSRect, in v: NSView, _ e: Editor, then: @escaping (String?) -> Void) {
    let names = m.missingFonts, body = NSStackView(), w: CGFloat = 316
    let title = label(names.count == 1 ? "\(names[0]) isn't on this Mac" : "Some fonts aren't on this Mac", 13, UI.ink, .semibold)
    let words = label((names.count == 1 ? "" : names.joined(separator: ", ") + ". ") + "Add the font file, or choose another font for this text. Nothing changes until you do.", 12)
    title.lineBreakMode = .byWordWrapping; title.maximumNumberOfLines = 2; title.preferredMaxLayoutWidth = w - 32; words.maximumNumberOfLines = 0; words.lineBreakMode = .byWordWrapping; words.preferredMaxLayoutWidth = w - 32
    let add = Button("Add font file…", .secondary, help: "Use a font file you have") { Popup.current?.close(); FontChoice.add(e) { then(nil) } }
    let pick = Button("Choose font", .primary, help: "Use another font instead") { Popup.current?.close(); DispatchQueue.main.async { list(from: r, in: v) { then($0) } } }
    let row = NSStackView(views: [add, pick]); row.spacing = 8
    for x in [title, words, row] as [NSView] { body.addArrangedSubview(x) }
    body.orientation = .vertical; body.alignment = .leading; body.spacing = 6; body.setCustomSpacing(14, after: words); body.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
    body.widthAnchor.constraint(equalToConstant: w).isActive = true; body.frame.size = body.fittingSize
    Popup.show(body, from: r, in: v, focus: pick)
  }
  static func list(from r: NSRect, in v: NSView, _ then: @escaping (String) -> Void) { MenuList.show(FontList.entries(Fonts.families, now: nil, file: [], then), from: r, in: v, search: true, sieve: FontList.sieve([])) }
  static func add(_ e: Editor, then: @escaping () -> Void) {
    let p = NSOpenPanel(); p.allowedContentTypes = [.font]; p.allowsMultipleSelection = true; p.message = "Choose font files to use in \(appName)"; p.prompt = "Add"
    guard p.ask() == .OK, let root = e.root else { return }
    let got = p.urls.compactMap(Fonts.add).flatMap { $0 }
    TextPanel.reload(); Toast.show(got.isEmpty ? "That file isn't a font \(appName) can use" : "Added " + Array(Set(got)).sorted().prefix(3).joined(separator: ", "), got.isEmpty ? .problem : .done, in: root)
    if !got.isEmpty { then() }
  }
}
