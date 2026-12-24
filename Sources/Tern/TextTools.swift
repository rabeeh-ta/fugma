import AppKit
import FigCodec

/// Lists, links, letter case, lines under or through text, and cutting off. For the whole text, or the letters selected while typing.
final class TextTools: NSStackView {
  private weak var editor: Editor?; private let send: (TextChange) -> Void
  private let justify = Toggle("Justify text", help: "Text align justified")
  private let list = Segmented([.init(icon: "text.alignleft", help: "No list"), .init(icon: "list.bullet", help: "Bulleted list"), .init(icon: "list.number", help: "Numbered list")], help: "List")
  private let lines = Segmented([.init(icon: "character", help: "No line"), .init(icon: "underline", help: "Underline"), .init(icon: "strikethrough", help: "Strikethrough")], help: "Line under or through")
  private let letters = Segmented([.init("–", help: "As typed"), .init("AG", help: "Uppercase"), .init("ag", help: "Lowercase"), .init("Ag", help: "Title case")], help: "Letter case")
  private let link = Field(icon: "link", numeric: false, help: "Link to a web address"), cut = Toggle("Truncate text", help: "End long text with dots"), most = Field(icon: "line.3.horizontal", range: 0...999, help: "Max lines; 0 is until the box is full")
  private var out: Button!, deeper: Button!, open: Button!, shapes: Button!, look: TextStyle?
  private let trim = Toggle("Vertical trim", help: "Leave out the room above the capitals and below the last line")
  /// `styles` leaves out what a shared style can't hold.
  init(_ e: Editor, on: Bool, styles: Bool, _ f: @escaping (TextChange) -> Void) {
    editor = e; send = f; super.init(frame: .zero); orientation = .vertical; alignment = .leading; spacing = 0
    out = Button("", icon: "decrease.indent", .ghost, help: "One level up (Shift-Tab)") { f(.indent(-1)) }; deeper = Button("", icon: "increase.indent", .ghost, help: "One level deeper (Tab)") { f(.indent(1)) }
    open = Button("", icon: "arrow.up.right", .ghost, help: "Open the link") { [weak self] in guard let t = self?.link.value, let u = URL(string: t.contains(":") ? t : "https://" + t), ["http", "https", "mailto"].contains(u.scheme?.lowercased() ?? "") else { NSSound.beep(); return }; NSWorkspace.shared.open(u) }
    func bar(_ v: NSView, _ l: [NSView]) -> NSStackView { v.setContentHuggingPriority(.init(1), for: .horizontal); let s = NSStackView(views: [v] + l); s.distribution = .fill; s.spacing = 4; return s }
    shapes = Button("OpenType features", icon: "textformat.alt", .secondary, help: "Ligatures, stylistic sets and other letters this font has") { [weak self] in self?.shapeMenu() }
    let rows: [NSView] = styles ? [letters, lines, shapes] : [Captioned("List style", row: bar(list, [out, deeper])), Captioned("Case", row: letters), Captioned("Decoration", row: lines), Captioned("Link", row: Group.row(link, open)), Captioned("Max lines", row: most), justify, cut, trim, shapes]
    let g = Group("Type settings", rows); addArrangedSubview(g); g.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
    list.pick = { f(.list([0, 2, 1][$0])) }; lines.pick = { f(.decoration($0)) }; letters.pick = { f(.textCase($0)) }; cut.changed = { f(.truncate($0)) }; most.commit = { if let v = Double($0) { f(.maxLines(Int(v))) } }; most.scrubbed = { f(.maxLines(Int($0))) }; trim.changed = { f(.trim($0)) }; justify.changed = { f(.alignH($0 ? 3 : 0)) }
    link.placeholder = "Add a link"; link.commit = { let t = $0.trimmingCharacters(in: .whitespaces); f(.link(t.isEmpty ? nil : t.contains(":") || t.hasPrefix("#") || t.hasPrefix("/") ? t : "https://" + t)) }
    for v in [list, lines, letters, link, cut, most, trim, justify, shapes!, out!, deeper!] as [Control] { v.isEnabled = on }
  }
  required init?(coder: NSCoder) { nil }
  /// What the font offers is only read when someone asks.
  private func shapeMenu() {
    guard let s = look else { return }; let l = Fonts.letterings(s); guard !l.isEmpty else { editor?.say(Refusal("\(s.family) has no other letter shapes")); return }
    MenuList.show(l.map { t in let on = s.features[t.tag].map { $0 > 0 } ?? t.isUsual; return MenuEntry(t.name, shortcut: t.tag, checked: on) { [weak self] in self?.send(.feature(t.tag, !on)) } }, from: shapes.bounds, in: shapes, search: l.count > 14) }
  func show(_ m: TextModel, _ r: Range<Int>?, caret: Range<Int>?) {
    guard let g = editor?.engine else { return }; let all = m.looks(r), s = all[0]; look = s; trim.isOn = m.trimmed; justify.isOn = m.alignH == 3; func one<T: Equatable>(_ f: (TextStyle) -> T) -> Bool { all.allSatisfy { f($0) == f(s) } }
    let k = m.list(r ?? caret); list.index = k.map { [0: 0, 1: 2, 2: 1][$0] ?? 0 }; out.isEnabled = k != 0 && list.isEnabled; deeper.isEnabled = out.isEnabled
    lines.index = one(\.decoration) ? min(s.decoration, 2) : nil; letters.index = one(\.textCase) ? min(s.textCase, 3) : nil
    let to = Set(all.map { g.scene.address($0) }); if to.count > 1 { link.isMixed = true } else { let t = to.first! ?? ""; link.value = t; link.placeholder = to.first! == "" ? "Goes to a layer" : "Add a link" }; open.isEnabled = !link.value.isEmpty
    cut.isOn = m.truncates; most.isEnabled = cut.isEnabled && m.truncates; most.value = String(m.maxLines)
  }
}
