import AppKit
import FigCodec

/// Variables in Inspect: what is known about one, and which one could stand in for a value.
extension Handover {
  /// A row that names a variable. A press opens its details.
  func token(_ name: String, _ t: Specs.Token) -> ValueRow {
    let r = ValueRow(name, t.name); r.opens = true; r.toolTip = t.name + "\nVariable details"; r.setAccessibilityLabel("\(name) \(t.name), details"); r.then = { [weak self, weak r] in if let self, let r { self.tell(variable: t.id, from: r) } }; return r }
  /// A raw value: pressing it copies it, and says which variables are worth the same.
  func raw(_ r: ValueRow, _ v: Modes.Value, _ use: String?) -> ValueRow { r.then = { [weak self, weak r] in if let self, let r { self.suggest(v, use, from: r) } }; return r }

  // MARK: Details
  /// Opens "Variable details" beside the panel. `spot`: the name inside `v` it is about.
  func tell(variable g: GUID, from v: NSView, spot: NSRect? = nil) { guard editor.engine != nil else { return }; asked += 1; told = nil; var a = details(g, from: v); a.spot = spot; SideWindow.open(a, editor) }
  private func details(_ g: GUID, from v: NSView) -> Aside { Aside("variable", "Variable details", from: v) { [weak self, weak v] in self?.facts(g, from: v) ?? [] } }
  /// The same window with another variable, or with other modes.
  private func again(_ g: GUID, from v: NSView?) { guard let v, SideWindow.current?.aside.key == "variable" else { return }; DispatchQueue.main.async { [weak self, weak v] in if let self, let v { SideWindow.current?.renew(["variable": self.details(g, from: v)]) } } }
  private func facts(_ g: GUID, from v: NSView?) -> [NSView] {
    guard let e = editor.engine, let s = e.sync({ e.scene.modes.story(g, mode: told?.id == g ? told?.mode : nil, at: editor.canvas.selected) }) else { return [text("This variable isn’t in the file any more.")] }
    var out: [NSView] = [VariableRow(s.name, kind: s.kind, value: s.value, more: "Copy name") { Share.copy(s.name); return true }]; if !s.note.isEmpty { out.append(text(s.note)) }
    out += [ValueRow("Collection", s.collection.isEmpty ? "None" : s.collection), ValueRow("File", s.library ? "From a library" : editor.url?.deletingPathExtension().lastPathComponent ?? "This file")]
    if s.modes.count > 1 { let d = Dropdown(help: "Mode"); d.items = s.modes.map(\.name); d.index = s.modes.firstIndex { $0.id == s.mode } ?? 0; d.pick = { [weak self] i in self?.told = (g, s.modes[i].id); self?.again(g, from: v) }; out.append(Setting("Mode", d, wide: 128)) }
    out += [SideLine(), Setting.head("Value")]
    for h in s.chain { let there = e.sync { e.scene.modes.story(h.id) != nil }; out.append(VariableRow(h.name, kind: s.kind, value: there ? s.value : nil, detail: h.mode, more: there ? "Show its details" : "It isn’t in this file", on: there) { [weak self] in self?.told = nil; self?.again(h.id, from: v); return false }) }
    out.append(worth(s)); out += [SideLine(), Setting.head("Scope"), text(s.scopes.joined(separator: ", ")), SideLine(), Setting.head("Code")]
    for c in s.code { let b = CodeBox(c.title, c.text); b.setFrameSize(NSSize(width: SideWindow.wide - 32, height: 10)); out.append(b) }; return out }
  /// The value at the end of the chain, to copy.
  private func worth(_ s: VariableStory) -> NSView {
    switch s.value {
    case .color(let c)?: let h = Specs.hex(c), a = c.count > 3 ? c[3] : 1; return ValueRow("Color", h + (a < 0.995 ? "  \(Specs.num(a * 100))%" : ""), tint: NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: a), copy: h)
    case nil: return text(s.chain.last?.name == "Missing variable" ? "It follows a variable that isn’t in this file." : "Its value can’t be worked out here.")
    default: return ValueRow(["Color", "Number", "String", "Boolean"][s.kind == .color ? 0 : s.kind == .number ? 1 : s.kind == .text ? 2 : 3], s.text) } }
  private func text(_ s: String) -> NSTextField { let t = label(s, 11); t.lineBreakMode = .byWordWrapping; t.maximumNumberOfLines = 0; t.preferredMaxLayoutWidth = SideWindow.wide - 32; return t }

  // MARK: Suggestions
  /// Looks for variables with exactly this value that can be used there. It can take a moment in a large file, so not on the main thread.
  private func suggest(_ v: Modes.Value, _ use: String?, from r: ValueRow) {
    guard let e = editor.engine, let n = editor.canvas.selected else { return }; asked += 1; let turn = asked; if let w = SideWindow.current, ["suggest", "variable"].contains(w.aside.key) { w.close() }
    let t = Thread { let l = e.shared { pause in e.scene.modes.suggestions(for: v, use: use, at: n) { _ = pause() } }
      DispatchQueue.main.async { [weak self, weak r] in
        guard let self, let r, asked == turn, r.window != nil, editor.engine === e, !l.isEmpty else { return }
        SideWindow.open(Aside("suggest", "Suggested variables", from: r) { l.prefix(40).map { c in VariableRow(c.about.name, kind: c.about.kind, value: c.about.value, detail: c.about.setName, more: "Copy name") { Share.copy(c.about.name); return true } } }, editor) } }
    t.stackSize = 4 << 20; t.qualityOfService = .userInitiated; t.start() }

  // MARK: With nothing selected
  func variablesGroup() -> Group { let b = Button("Open variables table", .secondary, help: "See every variable of the file") { [weak self] in self?.editor.modes.variables() }; return Group("Variables", [b]) }
}

/// A variable in a side window: its color or kind, its name, and where it is from. `run` says whether something was copied.
final class VariableRow: Control {
  private let name: String, detail: String, kind: Modes.Kind, color: NSColor?, run: () -> Bool, on: Bool; private var copied = false
  init(_ n: String, kind k: Modes.Kind, value v: Modes.Value?, detail d: String? = nil, more: String, on: Bool = true, run: @escaping () -> Bool) {
    name = n; kind = k; detail = d ?? ""; self.run = run; self.on = on; if case .color(let c)? = v { color = NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: c.count > 3 ? c[3] : 1) } else { color = nil }
    super.init(frame: .zero); toolTip = [n, more].joined(separator: "\n"); setAccessibilityElement(true); setAccessibilityRole(on ? .button : .staticText); setAccessibilityLabel([n, detail, on ? more : ""].filter { !$0.isEmpty }.joined(separator: ", ")) }
  required init?(coder: NSCoder) { nil }
  override var clipsToBounds: Bool { get { false } set {} }
  override var acceptsFirstResponder: Bool { takesFocus && on }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: detail.isEmpty ? 24 : 40) }
  override func draw(_ r: NSRect) {
    if on, hovering || pressed || focused { let q = NSBezierPath(roundedRect: bounds.insetBy(dx: -4, dy: 0).insetBy(dx: 0.5, dy: 0.5), xRadius: UI.radius, yRadius: UI.radius); (pressed ? UI.fieldDown : UI.field).setFill(); if hovering || pressed { q.fill() }; if focused { UI.brand.setStroke(); q.stroke() } }
    if let color { let p = NSBezierPath(roundedRect: NSRect(x: 0.5, y: 4.5, width: 15, height: 15), xRadius: 4, yRadius: 4); color.setFill(); p.fill(); UI.lineHover.setStroke(); p.stroke() } else { symbol(VariableList.kinds.first { $0.kind == kind }?.icon ?? "number", 12, UI.dim)?.paint(in: NSRect(x: -4, y: 0, width: 24, height: 24)) }
    write(copied ? "Copied" : name, UI.font(), copied ? UI.accent : on ? UI.ink : UI.dim, in: NSRect(x: 24, y: 0, width: bounds.width - 24, height: 24)); if !detail.isEmpty { write(detail, UI.font(), UI.dim, in: NSRect(x: 24, y: 20, width: bounds.width - 24, height: 16)) } }
  private func go() { guard on, run() else { return }; copied = true; needsDisplay = true; DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in self?.copied = false; self?.needsDisplay = true } }
  override func mouseDown(with e: NSEvent) { guard on else { return }; settle(); if press(in: bounds, { pressed = $0 }) { go() } }
  override func keyDown(with e: NSEvent) { if [36, 49, 76].contains(e.keyCode) { go() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { guard on else { return false }; go(); return true }
}

/// Names of variables inside a box of code. Pressing one opens its details.
extension CodeBox: NSTextViewDelegate {
  static let named = "variable:"
  /// Marks every name that stands alone, not as a part of a longer one.
  static func mark(_ s: NSMutableAttributedString, _ l: [(text: String, id: GUID)]) {
    let all = s.string as NSString; func part(_ i: Int) -> Bool { guard i >= 0, i < all.length, let u = Unicode.Scalar(all.character(at: i)) else { return false }; return CharacterSet.alphanumerics.contains(u) || u == "-" || u == "_" }
    for x in l where !x.text.isEmpty { var from = 0; while from < all.length { let r = all.range(of: x.text, options: [], range: NSRange(location: from, length: all.length - from)); guard r.location != NSNotFound else { break }; from = NSMaxRange(r)
      if !part(r.location - 1), !part(from), s.attribute(.link, at: r.location, effectiveRange: nil) == nil { s.addAttribute(.link, value: named + String(x.id), range: r) } } } }
  func textView(_ v: NSTextView, clickedOnLink link: Any, at i: Int) -> Bool {
    guard let s = link as? String, s.hasPrefix(Self.named), let g = GUID(s.dropFirst(Self.named.count)), let m = v.layoutManager, let c = v.textContainer else { return true }
    let r = m.boundingRect(forGlyphRange: m.glyphRange(forCharacterRange: NSRange(location: min(i, max(v.string.utf16.count - 1, 0)), length: 1), actualCharacterRange: nil), in: c); opened?(g, convert(r, from: v)); return true }
}
