import AppKit
import FigCodec

extension NoteCategory {
  private static let shades: [NSColor] = [UI.pair(UI.c(118, 122, 26), UI.c(206, 210, 110)), UI.pair(UI.c(178, 84, 24), UI.c(244, 160, 104)), UI.pair(UI.c(172, 45, 40), UI.c(255, 145, 135)), UI.pair(UI.c(170, 48, 110), UI.c(244, 150, 200)),
    UI.pair(UI.c(108, 72, 186), UI.c(186, 164, 250)), UI.pair(UI.c(36, 98, 180), UI.c(130, 180, 250)), UI.pair(UI.c(18, 116, 124), UI.c(110, 206, 212)), UI.pair(UI.c(40, 122, 62), UI.c(136, 212, 152))]
  /// One of the eight colors a category can have.
  static func shade(_ i: Int) -> NSColor { shades.indices.contains(i) ? shades[i] : UI.accent }
  var shade: NSColor { color.map { NSColor($0) } ?? tint.flatMap { Self.shades.indices.contains($0) ? Self.shades[$0] : nil } ?? UI.accent }
}

/// Several lines of text to write in. What was typed counts once the keyboard goes elsewhere, or with ⌘ Return or Escape. Undo takes it back.
/// Until someone writes, the words are only drawn: a text view takes far longer to make than the rest of the panel.
final class NoteField: NSView, NSTextViewDelegate {
  private(set) var text: NSTextView?; private let old: String, blank: String; private var over = false, tall: NSLayoutConstraint!
  private static let font = UI.font(11)
  var commit: (String) -> Void = { _ in }
  /// For a field in a small window of its own: what Escape and ⌘Return do. What was typed goes out at once then, and again when it is changed once more.
  var left: (() -> Void)?; private var sent: String?
  /// Return closes it too, as in the card of an annotation. With Shift it begins a new line.
  var ends = false
  /// It got another height while someone writes.
  var grew: (() -> Void)?
  override var isFlipped: Bool { true }
  init(_ s: String, blank b: String = "Add annotation") {
    old = s; blank = b; super.init(frame: NSRect(x: 0, y: 0, width: 236, height: 40)); wantsLayer = true; layer?.cornerRadius = UI.radius; layer?.borderWidth = 1; fill(UI.field); themed { v in v.layer?.borderColor = UI.line.cgColor; v.needsDisplay = true }
    tall = heightAnchor.constraint(equalToConstant: 40); tall.isActive = true; fit(); toolTip = "Click to write"; setAccessibilityElement(true); setAccessibilityRole(.textArea); setAccessibilityLabel("Annotation"); setAccessibilityValue(s) }
  required init?(coder: NSCoder) { nil }
  private var words: String { text?.string ?? old }
  /// What it says now, also while it is being written.
  var written: String { words }
  private func look(_ s: String, _ c: NSColor) -> NSAttributedString { NSAttributedString(string: s, attributes: [.font: Self.font, .foregroundColor: c]) }
  private func fit() {
    guard bounds.width > 30 else { return }; var h: CGFloat = 0
    if let t = text, let l = t.layoutManager, let c = t.textContainer { l.ensureLayout(for: c); h = l.usedRect(for: c).height } else if !old.isEmpty { h = look(old, UI.ink).boundingRect(with: NSSize(width: bounds.width - 18, height: 100_000), options: .usesLineFragmentOrigin).height }
    h = max(40, ceil(h) + 13); if tall.constant != h { tall.constant = h } }
  override func draw(_ r: NSRect) {
    if text != nil, !words.isEmpty { return }; let s = words.isEmpty ? look(blank, UI.dim) : look(old, UI.ink)
    s.draw(with: NSRect(x: 9, y: 6, width: bounds.width - 18, height: bounds.height - 6), options: .usesLineFragmentOrigin) }
  override func setFrameSize(_ s: NSSize) { let w = frame.width; super.setFrameSize(s); if s.width != w { fit() } }
  override func viewWillMove(toWindow w: NSWindow?) { super.viewWillMove(toWindow: w); if w == nil { over = true } }     // the panel is being made anew
  override func resetCursorRects() { addCursorRect(bounds, cursor: .iBeam) }
  override func mouseDown(with e: NSEvent) { edit(); text?.mouseDown(with: e) }
  override var acceptsFirstResponder: Bool { text == nil }
  override func becomeFirstResponder() -> Bool { DispatchQueue.main.async { [weak self] in self?.edit() }; return true }
  /// Puts the keyboard into the words.
  func edit() {
    if text == nil {
      let t = NSTextView(usingTextLayoutManager: false); t.string = old; t.font = Self.font; t.textColor = UI.ink; t.insertionPointColor = UI.ink; t.drawsBackground = false; t.isRichText = false; t.allowsUndo = true; t.delegate = self; t.isVerticallyResizable = false
      t.textContainerInset = NSSize(width: 4, height: 6); t.textContainer?.widthTracksTextView = true; t.isAutomaticQuoteSubstitutionEnabled = false; t.isAutomaticDashSubstitutionEnabled = false; t.isContinuousSpellCheckingEnabled = false; t.isAutomaticSpellingCorrectionEnabled = false; t.isAutomaticTextReplacementEnabled = false; t.isAutomaticTextCompletionEnabled = false; t.setAccessibilityLabel(accessibilityLabel() ?? "Annotation"); t.frame = bounds; t.autoresizingMask = [.width, .height]; text = t; addSubview(t); setAccessibilityElement(false); needsDisplay = true }
    window?.makeFirstResponder(text) }
  func textDidChange(_ n: Notification) { let h = tall.constant; fit(); needsDisplay = true; if tall.constant != h { if let grew { grew() } else { (window as? SideWindow)?.grow() } } }
  func textDidBeginEditing(_ n: Notification) { edge(true) }
  func textDidEndEditing(_ n: Notification) { edge(false); let s = words; if left != nil { if s != sent ?? old { sent = s; commit(s) }; return }; guard !over, s != old else { return }; over = true; DispatchQueue.main.async { self.commit(s) } }
  private func edge(_ on: Bool) { layer?.borderWidth = on ? 1.5 : 1; layer?.borderColor = effectiveAppearance.resolve(on ? UI.accent : UI.line).cgColor }
  func textView(_ t: NSTextView, doCommandBy s: Selector) -> Bool {
    if s == #selector(NSResponder.cancelOperation(_:)) { leave(); return true }
    if s == #selector(NSResponder.insertTab(_:)) { window?.selectNextKeyView(nil); return true }
    if s == #selector(NSResponder.insertNewline(_:)), NSApp.currentEvent?.modifierFlags.contains(.command) == true || ends && NSApp.currentEvent?.modifierFlags.contains(.shift) != true { leave(); return true }
    return false }
  private func leave() { if let left { left() } else if let c = Field.returnFocus, c.window === window { window?.makeFirstResponder(c) } else { window?.makeFirstResponder(nil) } }
}

/// What is written beside a layer, to read. The values are the ones the layer has now.
final class NoteCard: NSView {
  private let extras: Extras, node: Node, can: Bool; private var blocks: [NSStackView] = []
  /// The one Delete and Return are about, when there are several. Tab goes to the next, a click chooses one.
  private(set) var at = 0 { didSet { light(); Spoken.say("Annotation \(at + 1) of \(blocks.count)", self) } }
  override var isFlipped: Bool { true }
  init(_ x: Extras, _ n: Node, _ l: [LayerNote], _ kinds: [NoteCategory], _ s: Scene) {
    extras = x; node = n; can = s.noteRefusal(n) == nil; super.init(frame: NSRect(x: 0, y: 0, width: 280, height: 10)); var rows: [NSView] = []
    func buttons(_ i: Int) -> NSView { let r = Button("Remove", .ghost, help: "Remove annotation (⌫)") { [weak self] in self?.remove(i) }, e = Button("Edit", .secondary, help: "Edit annotation (↩)") { [weak self] in self?.change(i) }, h = NSStackView(views: [e, r, NSView()]); h.spacing = 4; return h }
    if l.count == 1 { rows = x.reading(l[0], kinds, s, n, width: 252) + (can ? [buttons(0)] : []) } else {
      // With several, each one is a part of its own that can be chosen, changed and removed alone.
      for (i, v) in l.enumerated() { let b = NSStackView(views: x.reading(v, kinds, s, n, width: 236) + (can ? [buttons(i)] : [])); b.orientation = .vertical; b.alignment = .leading; b.spacing = 8; b.edgeInsets = NSEdgeInsets(top: 8, left: 8, bottom: 8, right: 8); b.wantsLayer = true; b.layer?.cornerRadius = 6
        for r in b.arrangedSubviews { r.widthAnchor.constraint(equalToConstant: 236).isActive = true }; blocks.append(b) }; rows = blocks; light()
      if can { let h = NSStackView(views: [Button("Remove All", .ghost, help: "Remove all annotations of this layer") { [weak self] in self?.removeAll() }, NSView()]); rows.append(h) } }
    let st = NSStackView(views: rows); st.orientation = .vertical; st.alignment = .leading; st.spacing = 8; st.edgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14); st.translatesAutoresizingMaskIntoConstraints = false
    let w = PanelScroll(), doc = TopView(); doc.addSubview(st); st.widthAnchor.constraint(equalToConstant: 280).isActive = true; for r in rows { r.widthAnchor.constraint(equalToConstant: 252).isActive = true }
    let h = ceil(st.fittingSize.height); doc.frame = NSRect(x: 0, y: 0, width: 280, height: h); st.topAnchor.constraint(equalTo: doc.topAnchor).isActive = true; st.leadingAnchor.constraint(equalTo: doc.leadingAnchor).isActive = true
    frame.size.height = min(h, 420); w.frame = NSRect(x: 1, y: 0, width: 278, height: frame.height - 1); w.documentView = doc; w.drawsBackground = false; w.hasVerticalScroller = h > 420; w.verticalScroller = SlimScroller(); w.scrollerStyle = .overlay; w.automaticallyAdjustsContentInsets = false; w.wantsLayer = true; w.layer?.cornerRadius = 9; w.layer?.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]; w.layer?.masksToBounds = true; addSubview(w)
  }
  required init?(coder: NSCoder) { nil }
  private func light() { for (i, b) in blocks.enumerated() { b.layer?.backgroundColor = i == at ? effectiveAppearance.resolve(UI.tint).cgColor : nil } }
  override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); light() }
  override func mouseDown(with e: NSEvent) { if let i = blocks.firstIndex(where: { $0.bounds.contains($0.convert(e.locationInWindow, from: nil)) }) { if i != at { at = i }; window?.makeFirstResponder(self) } else { super.mouseDown(with: e) } }
  /// The same card opens again to write in, in the same place.
  private func change(_ i: Int) { let x = extras, n = node; Popup.current?.close(); x.write(n, at: i) }
  private func remove(_ i: Int) { let x = extras, n = node; Popup.current?.close(); x.remove(note: i, n) }
  private func removeAll() { let x = extras, n = node; Popup.current?.close(); x.removeAll(n) }
  func open(_ title: String, from r: NSRect, in v: NSView) { Popup.show(TitledPanel(title, self), from: r, in: v, focus: self) }
  /// Delete removes the annotation, Return changes it. https://help.figma.com/hc/en-us/articles/35063862380311
  override var acceptsFirstResponder: Bool { true }
  override func keyDown(with e: NSEvent) {
    let to = at + (e.modifierFlags.contains(.shift) ? -1 : 1)
    if can, [51, 117].contains(e.keyCode) { remove(at) } else if can, e.keyCode == 36 || e.keyCode == 76 { change(at) } else if e.keyCode == 48, blocks.indices.contains(to) { at = to } else { super.keyDown(with: e) } }
}

extension Extras {
  /// One note as rows to read: what it is filed under, the words, and the pinned values.
  func reading(_ v: LayerNote, _ kinds: [NoteCategory], _ s: Scene, _ n: Node, width: CGFloat) -> [NSView] {
    var out: [NSView] = []
    if let c = kinds.first(where: { $0.id != nil && $0.id == v.category }) { out.append(Named(c.name, c.shade)) }
    if !v.text.isEmpty { let t = label(v.text, 12, UI.ink); t.isSelectable = true; t.lineBreakMode = .byWordWrapping; t.maximumNumberOfLines = 0; t.preferredMaxLayoutWidth = width; out.append(t) }
    return out + zip(v.pins, s.pinned(n, v.pins)).map { ValueRow(Scene.pinName($0), $1 ?? "None") } }
  /// For Inspect: the notes and grids of a layer, only to read.
  func inspect(_ n: Node, _ add: (Group) -> Void) {
    guard let g = editor.engine else { return }; let (notes, l, kinds) = g.sync { () -> ([LayerNote], [LayoutGrid], [NoteCategory]) in let a = n.insideInstance ? [] : g.scene.notes(n.index); return (a, ["FRAME", "SYMBOL", "INSTANCE"].contains(n.p.type ?? "") ? g.scene.grids(n).list : [], a.isEmpty ? [] : g.scene.noteCategories()) }
    if !notes.isEmpty { add(Group("Annotations", g.sync { notes.flatMap { reading($0, kinds, g.scene, n, width: 230) } })) }
    if !l.isEmpty { add(Group("Layout guide", l.map { ValueRow(Self.names[$0.shape.rawValue], Self.words($0)) })) } }

  /// The lower part of the panel: the notes on a layer first, its grids last.
  func panel(_ n: Node) {
    guard let g = editor.engine else { return }; let box = editor.extra
    func put(_ v: NSView) { box.addArrangedSubview(v); v.widthAnchor.constraint(equalTo: box.widthAnchor).isActive = true }
    let (refused, l, kinds) = g.sync { () -> (String?, [LayerNote], [NoteCategory]) in let r = g.scene.noteRefusal(n), a = r == nil ? g.scene.notes(n.index) : []; return (r, a, r == nil ? g.scene.noteCategories() : []) }
    if g.sync({ g.scene.gridRefusal(n) }) == nil { put(gridGroup(n, g)) } else if n.p.type == "INSTANCE" || n.insideInstance && n.p.type == "FRAME", case let l = g.sync({ g.scene.grids(n).list }), !l.isEmpty { put(Group("Layout guide", l.map { ValueRow(Self.names[$0.shape.rawValue], Self.words($0)) })) }
    guard refused == nil else { return }
    let plus = Button("", icon: "plus", .ghost, help: "Add annotation") { [weak self] in self?.write(n, new: true) }
    var rows: [NSView] = []; for (i, v) in l.enumerated() { rows.append(noteRow(n, i, v, kinds, g)) }
    // Annotations begin with the tool in the bar, or with ⇧T. The section is there once a layer has one.
    guard !rows.isEmpty else { return }
    let group = Group("Annotations", rows, accessory: plus); group.spacing = 12; put(group) }
  private func column(_ v: [NSView]) -> NSStackView { let s = NSStackView(views: v); s.orientation = .vertical; s.alignment = .leading; s.spacing = 6; for x in v { x.widthAnchor.constraint(equalTo: s.widthAnchor).isActive = true }; return s }
  private func tools(_ main: NSView, _ l: [NSView]) -> NSStackView { main.setContentHuggingPriority(.init(1), for: .horizontal); let s = NSStackView(views: [main] + l); s.distribution = .fill; s.spacing = 4; return s }

  // MARK: Notes
  /// Opens the card for an annotation of a layer, or for a new one.
  func write(_ n: Node, new: Bool = false, at i: Int = 0) {
    if let v = editor.focusBoard.view { if new { v.annotate() } else { card(n, i, from: v.annotating.bounds, in: v.annotating) }; return }
    guard let g = editor.engine else { return }; if let r = g.sync({ g.scene.noteRefusal(n) }) { editor.say(Refusal(r)); return }; card(n, new ? nil : i) }
  /// By a name of its own: `change(n, .remove(i))` would be the layout guide with that number.
  func remove(note i: Int, _ n: Node) { change(n, NoteChange.remove(i)) }
  func removeAll(_ n: Node) { guard let g = editor.engine else { return }; editor.focusBoard.writes { editor.act { _ in (try g.scene.recorded { for _ in g.scene.notes(n.index) { _ = try g.scene.change(notes: n, .remove(0)) } }, nil) } } }
  /// An annotation in the panel. Every change is written down at once.
  private func noteRow(_ n: Node, _ i: Int, _ v: LayerNote, _ kinds: [NoteCategory], _ g: Engine) -> NSView {
    func save(_ w: LayerNote, file: String? = nil) { change(n, w.isEmpty ? .remove(i) : .set(i, w), file: w.isEmpty ? nil : file) }
    let text = NoteField(v.text); text.commit = { s in var w = v; w.text = s; save(w) }; let bin = Button("", icon: "minus", .ghost, help: "Remove annotation") { [weak self] in self?.remove(note: i, n) }; weak var kind: NSView?
    let l = form(n, v, kinds, kinds.firstIndex { $0.id != nil && $0.id == v.category }, g, text, bin, pick: { c in var w = v; w.category = c?.id; save(w, file: c?.id == nil ? c?.preset : nil) }, pins: { p in var w = v; w.pins = p; save(w) }, edits: { [weak self] in if let self, let kind { SideWindow.open(Self.categories(from: kind, self), editor) } })
    kind = (l[0] as? NSStackView)?.arrangedSubviews.first; if let kind { editor.offer(Self.categories(from: kind, self)) }; return column(l) }
  /// What an annotation is written with: its category, its words, the properties pinned to it, and "+ Property" for more. The same in the card and in the panel.
  func form(_ n: Node, _ v: LayerNote, _ kinds: [NoteCategory], _ now: Int?, _ g: Engine, _ text: NoteField, _ bin: Button, pick: @escaping (NoteCategory?) -> Void, pins: @escaping ([String]) -> Void, edits: @escaping () -> Void) -> [NSView] {
    let kind = Dropdown(help: "Category"), at = now.map { $0 + 1 } ?? 0; kind.items = ["No category"] + kinds.map(\.name) + ["", "Edit categories…"]; kind.dividers = [kinds.count + 1]; kind.index = at; kind.icon = "tag"
    kind.pick = { [weak kind] k in if k == kinds.count + 2 { kind?.index = at; edits() } else { pick(k == 0 ? nil : kinds[k - 1]) } }
    let values = g.sync { g.scene.pinned(n, v.pins) }
    let rows: [NSView] = [tools(kind, [bin]), text] + zip(v.pins, values).enumerated().map { k, p in tools(ValueRow(Scene.pinName(p.0), p.1 ?? "None"), [Button("", icon: "minus", .ghost, size: .compact, help: "Remove property") { var l = v.pins; l.remove(at: k); pins(l) }]) }
    var more: Button!; more = Button("Property", icon: "plus", .ghost, size: .compact, help: "Add a property of the layer") { [weak self] in
      guard let self, self.editor.engine === g else { return }; let left = Scene.pins.filter { !v.pins.contains($0.kind) }, now = g.sync { g.scene.pinned(n, left.map(\.kind)) }     // only what the layer has
      MenuList.show(zip(left, now).compactMap { p, x in x.map { MenuEntry(p.name, shortcut: String($0.prefix(18))) { pins(v.pins + [p.kind]) } } }, from: more.bounds, in: more) }
    return rows + [NSStackView(views: [more, NSView()])] }

  // MARK: Layout grids
  static let names = ["Grid", "Columns", "Rows"]
  static func words(_ g: LayoutGrid) -> String {
    let n = { (v: CGFloat) in Field.text(Double(v)) }; if g.shape == .squares { return n(g.size) }
    let many = g.isAuto ? "Auto" : "\(g.count)", side = g.shape == .columns ? ["left", "center", "", "right"] : ["top", "center", "", "bottom"]
    return g.fit == .stretch ? "\(many), gap \(n(g.gutter))" + (g.offset == 0 ? "" : ", margin \(n(g.offset))") : "\(many) × \(n(g.size)), \(side[g.fit.rawValue])" }
  private func gridGroup(_ n: Node, _ g: Engine) -> NSView {
    let l = g.sync { g.scene.grids(n).list }
    let plus = Button("", icon: "plus", .ghost, help: "Add layout guide") { [weak self] in self?.change(n, .add(LayoutGrid(.squares))) }
    return Group("Layout guide", editor.stylePanel?.rows(.grid) ?? l.enumerated().map { gridRow(n, $0, $1) }, accessory: editor.styling(.grid, plus)) }
  private func gridRow(_ n: Node, _ i: Int, _ g: LayoutGrid) -> NSView {
    let c = NSColor(g.color), key = "guide \(i)"
    let head = SampleRow(Self.names[g.shape.rawValue], g.shape == .squares ? Self.words(g) + " px" : g.isAuto ? "Auto" : "\(g.count)", open: false, dim: !g.shown, folds: false, sample: { r in
      UI.panel.setFill(); let q = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3); q.fill(); c.withAlphaComponent(max(c.alphaComponent, 0.45)).setFill()
      switch g.shape { case .columns: for k in 0..<3 { NSRect(x: r.minX + 3 + CGFloat(k) * 4, y: r.minY + 2, width: 2, height: 12).fill() }; case .rows: for k in 0..<3 { NSRect(x: r.minX + 2, y: r.minY + 3 + CGFloat(k) * 4, width: 12, height: 2).fill() }
      case .squares: for k in 0..<3 { let v = 3.5 + CGFloat(k) * 4; NSRect(x: r.minX + v, y: r.minY + 1, width: 1, height: 14).fill(); NSRect(x: r.minX + 1, y: r.minY + v, width: 14, height: 1).fill() } }
      UI.lineHover.setStroke(); q.stroke() }) {}
    head.toolTip = "Layout guide settings"; head.glows = SideWindow.current?.aside.key == key; head.run = { [weak self] in guard let e = self?.editor, let a = e.asides[key] else { return }; SideWindow.toggle(a, e) }
    editor.offer(Aside(key, "Layout guide", from: head) { [weak self] in self?.gridSettings(n, i, g) ?? [] })
    let row = PanelRow(views: [head, Button("", icon: g.shown ? "eye" : "eye.slash", .ghost, help: g.shown ? "Hide" : "Show") { [weak self] in var w = g; w.shown.toggle(); self?.change(n, .set(i, w)) }, Button("", icon: "minus", .ghost, help: "Remove") { [weak self] in self?.change(n, .remove(i)) }])
    head.setContentHuggingPriority(.init(1), for: .horizontal); for b in row.arrangedSubviews.dropFirst() { b.widthAnchor.constraint(equalToConstant: 24).isActive = true }; row.distribution = .fill; row.spacing = 4; return row.seat(.guide, i, editor) }
  /// The variable behind a number of a guide: its name, another one in its place, or none.
  private static func tie(_ id: GUID, _ n: Node, _ e: Editor, _ to: @escaping (GUID?) -> Void) -> FieldVariable {
    let about = e.engine.flatMap { g in g.sync { g.scene.modes.about(id, at: n) } }
    return FieldVariable(name: about?.name ?? "Missing variable", about: about, choose: { [weak e] v in if let e { VariablePicker.show(e, colors: false, at: n, now: id, from: v) { to($0) } } }, drop: { to(nil) }) }
  /// The settings of one guide, for the window beside the panel.
  private func gridSettings(_ n: Node, _ i: Int, _ g: LayoutGrid) -> [NSView] { Self.gridRows(g, editor, n) { [weak self] in self?.change(n, .set(i, $0)) } }
  /// The same for a guide wherever it is kept. `beside` stands behind the type. `n`: where its variables are looked at.
  static func gridRows(_ g: LayoutGrid, _ e: Editor, _ n: Node?, beside: [NSView] = [], _ send: @escaping (LayoutGrid) -> Void) -> [NSView] {
    let c = NSColor(g.color); func set(_ f: @escaping (inout LayoutGrid) -> Void) { var w = g; f(&w); send(w) }
    func row(_ t: String, _ v: NSView) -> Setting { Setting(t, v, wide: v is ColorField ? 144 : 128) }
    // A number typed over takes the variable away.
    func number(_ k: GuideNumber, _ range: ClosedRange<Double>, _ help: String) -> Field {
      func to(_ v: Double) { set { $0.links[k] = nil; $0[k] = CGFloat(v) } }
      let x = Field("", range: range, help: help); x.value = Field.text(Double(g[k])); x.commit = { s in if let v = Double(s) { to(v) } }; x.scrubbed = to; x.variable = g.links[k].flatMap { id in n.map { tie(id, $0, e) { to in set { $0.links[k] = to } } } }; return x }
    let shape = Dropdown(help: "Guide type"); shape.items = Self.names; shape.index = g.shape.rawValue; shape.pick = { k in set { let was = $0.shape; $0.shape = LayoutGrid.Shape(rawValue: k)!; if k == 0 { $0.fit = .start } else if was == .squares { $0.fit = .stretch }; if k > 0, $0.isAuto { $0.count = 5 } } }
    let first: NSView = beside.isEmpty ? row("Type", shape) : { let s = NSStackView(views: [shape] + beside); shape.setContentHuggingPriority(.init(1), for: .horizontal); s.distribution = .fill; s.spacing = 4; return s }()
    let f = ColorField(); f.set(c.withAlphaComponent(1), enabled: true); f.alpha.value = Field.text(Double(g.color[3] * 100)); f.alpha.toolTip = "Opacity"
    f.pick = { x in set { $0.color = Array(x.parts.prefix(3)) + [g.color[3]] } }; f.commit = { x in set { $0.color = x.parts } }; f.preview = { _ in }; f.alpha.commit = { s in if let v = Double(s) { set { $0.color[3] = CGFloat(v) / 100 } } }
    if g.shape == .squares { return [first, row("Size", number(.size, 1...10_000, "Size of a square")), row("Color", f)] }
    let across = g.shape == .columns, count = number(.count, 1...1000, "How many"); if g.isAuto { count.value = ""; count.placeholder = "Auto" }
    let fit = Dropdown(help: across ? "Where the columns are" : "Where the rows are"), order: [LayoutGrid.Fit] = [.stretch, .start, .center, .end]; fit.items = across ? ["Stretch", "Left", "Center", "Right"] : ["Stretch", "Top", "Center", "Bottom"]; fit.index = order.firstIndex(of: g.fit) ?? 0; fit.pick = { k in set { $0.fit = order[k] } }
    let gap = row("Gutter", number(.gutter, 0...10_000, across ? "Space between columns" : "Space between rows")), size = row(across ? "Width" : "Height", number(.size, 1...10_000, across ? "Width of a column" : "Height of a row"))
    let edge = row(g.fit == .stretch ? "Margin" : "Offset", number(.offset, -10_000...10_000, g.fit == .stretch ? "Space at both ends" : "Distance from the side"))
    return [first, row("Count", count), row("Color", f), row("Position", fit)] + (g.fit == .stretch ? [edge, gap] : g.fit == .center ? [size, gap] : [size, edge, gap]) }
}

/// A name with its colour.
private final class Named: NSView {
  private let name: String, tint: NSColor
  init(_ n: String, _ c: NSColor) { name = n; tint = c; super.init(frame: .zero); heightAnchor.constraint(equalToConstant: 16).isActive = true; setAccessibilityElement(true); setAccessibilityRole(.staticText); setAccessibilityLabel(n) }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  override func draw(_ r: NSRect) { tint.setFill(); NSBezierPath(roundedRect: NSRect(x: 0, y: 4, width: 8, height: 8), xRadius: 3, yRadius: 3).fill()
    let st = NSMutableParagraphStyle(); st.lineBreakMode = .byTruncatingTail; NSAttributedString(string: name, attributes: [.font: UI.font(11, .semibold), .foregroundColor: UI.dim, .paragraphStyle: st]).draw(in: NSRect(x: 14, y: 1, width: bounds.width - 14, height: 15)) }
}

/// Every note in the file, page by page, where the pages and layers usually are.
final class NotesPanel: NSView {
  private enum Line { case head(String, Int), item(NotedLayer, LayerNote) }
  var close: () -> Void = {}, go: (NotedLayer) -> Void = { _ in }
  private let title = label("Annotations", 13, UI.ink, .semibold), total = label("", 11), box = QuickScroll(); private var shut: Button!, lines: [Line] = [], colours: [GUID: NSColor] = [:], picked: Int?
  override var isFlipped: Bool { true }
  init() {
    super.init(frame: .zero); fill(UI.panel); shut = Button("", icon: "xmark", .ghost, size: .compact, help: "Close the list") { [weak self] in self?.close() }
    for v in [title, total, box, shut] as [NSView] { addSubview(v) }; let l = box.list; l.name = "Annotations"; l.empty = "Looking for annotations…"; l.rowHeight = 42; l.below = { _ in true }
    l.make = { [weak self] i in guard let self, self.lines.indices.contains(i) else { return QuickRow() }
      switch self.lines[i] { case .head(let t, let n): return QuickRow(title: t, detail: n.formatted())
      case .item(let y, let v): return QuickRow(title: v.text.split(whereSeparator: \.isNewline).first.map(String.init) ?? v.pins.map(Scene.pinName).joined(separator: ", "), detail: y.title, swatch: v.category.flatMap { self.colours[$0] } ?? UI.accent, checked: i == self.picked) } }
    l.help = { [weak self] i in guard let self, self.lines.indices.contains(i), case .item(let y, let v) = self.lines[i] else { return nil }; return String(v.text.prefix(400)) + "\nOn “\(y.title.prefix(80))”" }
    l.act = { [weak self] i in guard let self, self.lines.indices.contains(i), case .item(let y, _) = self.lines[i] else { return }; self.picked = i; self.box.list.needsDisplay = true; self.go(y) }
    setAccessibilityElement(false) }
  required init?(coder: NSCoder) { nil }
  override func layout() { super.layout(); let w = bounds.width; title.frame = NSRect(x: 12, y: 14, width: w - 54, height: 17); shut.frame = NSRect(x: w - 34, y: 11, width: 22, height: 22); total.frame = NSRect(x: 12, y: 34, width: w - 24, height: 15); box.frame = NSRect(x: 0, y: 60, width: w, height: max(0, bounds.height - 60)) }
  override func mouseDown(with e: NSEvent) {}
  func show(_ l: [NotedLayer], _ kinds: [NoteCategory], _ pages: [String], only: String? = nil) {
    lines = []; colours = [:]; for k in kinds { if let i = k.id { colours[i] = k.shade } }; var k: [QuickRow.Kind] = [], n = 0
    for p in Set(l.map(\.page)).sorted() { let here = l.filter { $0.page == p }, all = here.flatMap { y in y.notes.map { (y, $0) } }; n += all.count; lines.append(.head(pages.indices.contains(p) ? pages[p] : "", all.count)); k.append(.header); for (y, v) in all { lines.append(.item(y, v)); k.append(.item) } }
    if picked.map({ $0 >= lines.count }) == true { picked = nil }
    total.stringValue = n == 0 ? "" : "\(n.formatted()) \(n == 1 ? "note" : "notes") on \(Set(l.map(\.page)).count == 1 ? "one page" : "\(Set(l.map(\.page)).count) pages")"; if let only { total.stringValue = n == 0 ? only : only + " · " + total.stringValue }; box.list.empty = only.map { "There are no annotations in “\($0)”." } ?? "There are no annotations in this file."; box.list.set(k) }
  /// For tests: how much is listed, no words.
  var report: String { "\(total.stringValue) | rows \(lines.count)" }
  func item(_ n: Int) { let r = lines.indices.filter { if case .item = lines[$0] { return true }; return false }; if r.indices.contains(n) { box.list.act(r[n]) } }
}
