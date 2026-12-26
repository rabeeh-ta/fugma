import AppKit
import FigCodec

/// Every shortcut, along the bottom of the window. The design can be worked on while it is open, and what was used already lights up.
/// https://help.figma.com/hc/en-us/articles/360040328653
final class ShortcutPanel: NSView {
  static let tall: CGFloat = 248, head: CGFloat = 40
  /// Written for a U.S. keyboard. Keys of one line are apart by two spaces.
  static let groups: [(String, [(String, String)])] = [
    ("Essential", [("Show/Hide UI", "⌘\\"), ("Pick color", "I  ⌃C"), ("Color model while picking", "⇥"), ("Pick with its style or variable", "⇧ click"), ("Make a style or variable from a color", "⇧⌘ click"), ("Actions", "⌘K  ⌘/"), ("Undo", "⌘Z"), ("Redo", "⇧⌘Z"), ("Find", "⌘F"), ("Keyboard shortcuts", "⌃⇧?")]),
    ("Tools", [("Move", "V"), ("Hand", "H"), ("Scale", "K"), ("Frame", "F  A"), ("Section", "⇧S"), ("Slice", "⌃⇧S"), ("Rectangle", "R"), ("Line", "L"), ("Arrow", "⇧L"), ("Ellipse", "O"), ("Pen", "P"), ("Pencil", "⇧P"), ("Text", "T"), ("Annotation", "⇧T"), ("Place image", "⇧⌘K")]),
    ("View", [("Rulers", "⇧R"), ("Show outlines", "⇧⌘O"), ("Pixel preview", "⇧⌘P  ⌃P"), ("Layout guides", "⇧G"), ("Pixel grid", "⇧'"), ("Snap to pixel grid", "⇧⌘'"), ("Annotations", "⌃N"), ("Minimize UI", "⇧⌘\\"), ("Larger interface", "⌥⇧⌘="), ("Smaller interface", "⌥⇧⌘−"), ("Usual size", "⌥⇧⌘0"), ("Collapse layers", "⌥L"), ("Layers", "⌥1"), ("Go to page or screen", "⌘P"), ("Design or Prototype", "⇧E"), ("Dev Mode", "⇧D  ⌥⌘I"), ("Preview", "⇧Space"), ("Present", "⌥⌘↩"), ("Change variable mode", "M"), ("Next control", "⌥⇥"), ("Next area", "F6")]),
    ("Zoom", [("Pan", "Space drag  Arrows"), ("Pan with a mouse", "Hold scroll wheel"), ("Zoom", "Pinch  ⌘ scroll"), ("Zoom in", "+  ⇧+  ⌘+"), ("Zoom out", "−  ⇧−  ⌘−"), ("Zoom to 100%", "⇧0  ⌘0"), ("Zoom to fit", "⇧1"), ("Zoom to selection", "⇧2"), ("Zoom to a part", "Z drag"), ("Next frame", "N"), ("Previous frame", "⇧N"), ("Next page", "Pg↓"), ("Previous page", "Pg↑"), ("Earlier view, later view", "⌃⌘←  ⌃⌘→")]),
    ("Text", [("Bold", "⌘B"), ("Italic", "⌘I"), ("Underline", "⌘U"), ("Strikethrough", "⇧⌘X"), ("Create link", "⇧⌘U"), ("Numbered list", "⇧⌘7"), ("Bulleted list", "⇧⌘8"), ("List level", "⌘]  ⌘["), ("Text align left", "⌥⌘L"), ("Text align center", "⌥⌘T"), ("Text align right", "⌥⌘R"), ("Text align justified", "⌥⌘J"), ("Adjust font size", "⇧⌘<  ⇧⌘>"), ("Adjust font weight", "⌥⌘<  ⌥⌘>"), ("Adjust line height", "⌥⇧<  ⌥⇧>"), ("Adjust letter spacing", "⌥<  ⌥>"), ("Edit text, several texts", "↩"), ("Emoji by name", ":heart:")]),
    ("Shape", [("Edit object", "↩"), ("Lasso", "Q"), ("Bend", "Hold ⌘"), ("Join, smooth join", "⌘J  ⇧⌘J"), ("Cut", "X"), ("Paint", "⇧B"), ("Eraser", "⇧E"), ("Distances between points", "Hold ⌥"), ("Straight pencil line", "⇧ drag"), ("Look of another line", "⌘ click"), ("Remove fill", "⌥/"), ("Remove stroke", "⇧/"), ("Swap fill and stroke", "⇧X"), ("Union", "⌥⇧U"), ("Subtract", "⌥⇧S"), ("Intersect", "⌥⇧I"), ("Exclude", "⌥⇧E"), ("Flatten", "⌥⇧F  ⌘E"), ("Outline stroke", "⌥⌘O"), ("Use as mask", "⌃⌘M")]),
    ("Selection", [("Select all", "⌘A"), ("Select inverse", "⇧⌘A"), ("Select matching layers", "⌥⌘A"), ("Select none", "Esc"), ("Select children", "↩"), ("Select parent", "\\"), ("Next layer", "⇥"), ("Previous layer", "⇧⇥"), ("Several pages", "⌘ click  ⇧ click"), ("Select with the keyboard", "⌥Space"), ("Group selection", "⌘G"), ("Ungroup", "⇧⌘G"), ("Frame selection", "⌥⌘G"), ("Show/Hide selection", "⇧⌘H"), ("Lock/Unlock selection", "⇧⌘L")]),
    ("Cursor", [("Select any layer", "⌘ click"), ("Add or remove", "⇧ click"), ("One level deeper", "Double-click"), ("Distances", "Hold ⌥"), ("Duplicate", "⌥ drag"), ("Resize from the middle", "⌥ drag a corner"), ("Resize, layers stay", "⌘ drag a side"), ("Crop a picture", "Double-click  ⌘ drag a corner"), ("Finish cropping", "↩"), ("Round one corner", "⌥ drag its handle"), ("Turn in steps", "⇧ drag outside a corner")]),
    ("Edit", [("Copy", "⌘C"), ("Cut", "⌘X"), ("Paste", "⌘V"), ("Paste over selection", "⇧⌘V"), ("Paste to replace", "⇧⌘R"), ("Duplicate", "⌘D"), ("Rename", "⌘R"), ("Export", "⇧⌘E"), ("Copy, cut and paste styles", "⌘C  ⌘X  ⌘V"), ("Copy properties", "⌥⌘C"), ("Paste properties", "⌥⌘V"), ("Copy as PNG", "⇧⌘C"), ("Copy link", "⌘L"), ("Find and replace", "⌥⌘F"), ("Delete", "⌫")]),
    ("Transform", [("Flip horizontal", "⇧H"), ("Flip vertical", "⇧V"), ("Opacity 10% to 90%, 100%", "1 – 9  0"), ("Small nudge", "Arrows"), ("Big nudge", "⇧ arrows"), ("Resize by 1", "⌘ arrows"), ("Resize by 10", "⇧⌘ arrows"), ("Rotate by 1°", "⌥⌘↑  ⌥⌘↓"), ("Move the rotation origin", "⌥R"), ("Resize to fit", "⌥⇧⌘R")]),
    ("Arrange", [("Suggest auto layout", "⌃⇧A"), ("Bring forward", "⌘]"), ("Send backward", "⌘["), ("Bring to front", "]  ⌥⌘]"), ("Send to back", "[  ⌥⌘["), ("Align left", "⌥A"), ("Align right", "⌥D"), ("Align top", "⌥W"), ("Align bottom", "⌥S"), ("Align horizontal centers", "⌥H"), ("Align vertical centers", "⌥V"), ("Distribute horizontal spacing", "⌃⌥H"), ("Distribute vertical spacing", "⌃⌥V"), ("Tidy up", "⌃⌥T"), ("Add auto layout", "⇧A"), ("Move an action", "⌥↑  ⌥↓")]),
    ("Components", [("Quick insert", "⇧I"), ("Multi-edit variants", "Q"), ("Show assets", "⌥2"), ("Create component", "⌥⌘K"), ("Detach instance", "⌥⌘B"), ("Go to main component", "⌃⌥⌘K")]),
    ("Prototype", [("Several connections", "⇧ click"), ("Copy, cut and paste connections", "⌘C  ⌘X  ⌘V"), ("Remove connections", "⌫"), ("Hide the interaction window", "Hold ⇧"), ("Next frame while playing", "→  Space  N"), ("Previous frame while playing", "←"), ("Next scaling option while playing", "Z"), ("Full screen while playing", "F")]),
    ("Files", [("New design", "⌘N"), ("Open", "⌘O"), ("Save", "⌘S"), ("Next tab", "⌃⇥"), ("Previous tab", "⌃⇧⇥"), ("Home", "⌘1"), ("Tab 1 to 7", "⌘2 – ⌘8"), ("Last tab", "⌘9"), ("Close tab", "⌘W"), ("Reopen closed tab", "⇧⌘T"), ("Minimize", "⌘M"), ("Settings", "⌘,")])]
  static func keys(_ s: String) -> [String] { s.components(separatedBy: "  ") }
  /// The tab that was open last, while the app runs.
  static var last = "Essential"

  private let tabs: Segmented, scroll = PanelScroll(), sheet = ShortcutList(), layout = LayoutPage(); private var close: Button!, watch: [NSObjectProtocol] = []
  override var isFlipped: Bool { true }
  var tab: String { didSet { Self.last = tab; tabs.index = tabs.items.firstIndex { $0.title == tab }; fill() } }

  init(close f: @escaping () -> Void) {
    tabs = Segmented((Self.groups.map(\.0) + ["Layout"]).map { .init($0) }, help: "Shortcuts by category"); tab = Self.last; super.init(frame: .zero); tabs.tabs = true; tabs.index = tabs.items.firstIndex { $0.title == tab }; tabs.pick = { [weak self] in guard let self else { return }; tab = tabs.items[$0].title }
    close = Button("", icon: "xmark", .ghost, help: "Close") { f() }; fill(UI.panel); setAccessibilityElement(false); setAccessibilityRole(.group); setAccessibilityLabel("Keyboard shortcuts")
    scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.verticalScroller = SlimScroller(); scroll.scrollerStyle = .overlay; scroll.automaticallyAdjustsContentInsets = false; for v in [tabs, close!, scroll] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = true; addSubview(v) }
    for n in [KeyUse.changed, KeyMap.changed] { watch.append(NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.fill() }) }; fill() }
  required init?(coder: NSCoder) { nil }
  deinit { watch.forEach(NotificationCenter.default.removeObserver) }

  private func fill() {
    if tab == "Layout" { layout.read(); if scroll.documentView !== layout { scroll.documentView = layout } }
    else { sheet.rows = Self.groups.first { $0.0 == tab }?.1.compactMap { t, k in let l = Self.keys(k).compactMap { q -> (String, Bool)? in let s = KeyMap.label(q == "⇧⌘O" ? Helpers.outlineKeys : q); return s.isEmpty ? nil : (s, KeyUse.used.contains(q)) }; return l.isEmpty ? nil : .init(name: t, keys: l) } ?? []; if scroll.documentView !== sheet { scroll.documentView = sheet } }
    lay() }
  override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); lay() }
  private func lay() {
    let w = tabs.intrinsicContentSize.width; tabs.frame = NSRect(x: 12, y: 8, width: min(w, bounds.width - 60), height: 24); close.frame = NSRect(x: bounds.width - 36, y: 8, width: 24, height: 24); scroll.frame = NSRect(x: 0, y: Self.head, width: bounds.width, height: max(bounds.height - Self.head, 0))
    guard let d = scroll.documentView else { return }; let h = tab == "Layout" ? LayoutPage.tall : sheet.tall(bounds.width); d.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(h, scroll.frame.height)) }
  override func draw(_ r: NSRect) { UI.line.setFill(); NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill(); NSRect(x: 0, y: Self.head - 1, width: bounds.width, height: 1).fill() }
}

/// The shortcuts of one tab, in as many columns as fit.
final class ShortcutList: NSView {
  struct Row { let name: String, keys: [(sign: String, used: Bool)] }
  var rows: [Row] = [] { didSet { needsDisplay = true; read() } }
  private static let high: CGFloat = 32, wide: CGFloat = 268, edge: CGFloat = 20
  override var isFlipped: Bool { true }
  private func columns(_ w: CGFloat) -> Int { max(Int((w - Self.edge) / Self.wide), 1) }
  /// Six rows show without scrolling, so a tab fills its columns that far first.
  private func deep(_ w: CGFloat) -> Int { max(6, (rows.count + columns(w) - 1) / columns(w)) }
  func tall(_ w: CGFloat) -> CGFloat { 8 + CGFloat(min(deep(w), max(rows.count, 1))) * Self.high + 8 }
  private func place(_ i: Int) -> NSRect { let d = deep(bounds.width); return NSRect(x: Self.edge + CGFloat(i / d) * Self.wide, y: 8 + CGFloat(i % d) * Self.high, width: Self.wide - 28, height: Self.high) }
  override func draw(_ r: NSRect) { for (i, q) in rows.enumerated() { Self.draw(q, in: place(i)) } }
  static func draw(_ q: Row, in b: NSRect) {
    var right = b.maxX
    for k in q.keys.reversed() {
      let a = NSAttributedString(string: k.sign, attributes: [.font: UI.font(11, .medium), .foregroundColor: k.used ? UI.accent : UI.ink]), w = ceil(a.size().width), c = NSRect(x: right - w - 10, y: b.midY - 10, width: w + 10, height: 20); (k.used ? UI.tint : UI.raised).setFill(); NSBezierPath(roundedRect: c, xRadius: 5, yRadius: 5).fill(); a.draw(at: NSPoint(x: c.minX + 5, y: c.midY - a.size().height / 2)); right = c.minX - 4 }
    let p = NSMutableParagraphStyle(); p.lineBreakMode = .byTruncatingTail; let t = NSAttributedString(string: q.name, attributes: [.font: UI.font(11), .foregroundColor: q.keys.contains(where: \.used) ? UI.ink : UI.dim, .paragraphStyle: p]), h = t.size().height; t.draw(in: NSRect(x: b.minX, y: b.midY - h / 2, width: max(right - b.minX - 6, 0), height: h)) }
  private func read() { setAccessibilityElement(true); setAccessibilityRole(.list); setAccessibilityChildren(rows.map { q in let e = NSAccessibilityElement(); e.setAccessibilityRole(.staticText); e.setAccessibilityParent(self); e.setAccessibilityLabel(q.name); e.setAccessibilityValue("\(q.name): \(q.keys.map(\.sign).joined(separator: " or "))\(q.keys.contains(where: \.used) ? ", used" : "")"); return e }) }
}

/// Which keyboard the shortcuts are for. Pointing at one in the list shows it before it is chosen.
final class LayoutPage: NSView {
  static let tall: CGFloat = 200
  private let list = Dropdown(help: "Keyboard layout"), note = NSTextField(wrappingLabelWithString: ""), auto = Button("Use Auto", .secondary, help: "Follow the keyboard of the Mac") { KeyMap.choice = nil }, board = BoardView(), moved = ShortcutList(); private var seen: KeyLayout?
  override var isFlipped: Bool { true }
  init() {
    super.init(frame: .zero); list.items = ["Auto"] + KeyLayout.allCases.map(\.name); list.searchAbove = 99; list.pick = { [weak self] i in self?.seen = nil; KeyMap.choice = i == 0 ? nil : KeyLayout.allCases[i - 1] }
    list.tries = { [weak self] i in self?.seen = i == 0 ? KeyMap.system : KeyLayout.allCases[i - 1]; self?.show() }; list.untry = { [weak self] in self?.seen = nil; self?.show() };
    note.font = UI.font(11); note.textColor = UI.dim; note.isSelectable = false; for v in [list, note, auto, board, moved] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = true; addSubview(v) }; read() }
  required init?(coder: NSCoder) { nil }
  func read() { list.index = KeyMap.choice.flatMap { KeyLayout.allCases.firstIndex(of: $0) }.map { $0 + 1 } ?? 0; auto.isHidden = !KeyMap.mismatch
    note.stringValue = KeyMap.mismatch ? "Your Mac uses the \(KeyMap.system.name) keyboard. The shortcuts are for \(KeyMap.turner.layout.name)." : KeyMap.choice == nil ? "Follows the keyboard of your Mac, now \(KeyMap.system.name)." : ""; show() }
  private func show() {
    let l = seen ?? KeyMap.turner.layout, b = l.board; board.keys = b; board.layout = l; let t = b.map { KeyTurner(l, $0) }
    moved.rows = [("Actions", "⌘/"), ("Show/Hide UI", "⌘\\"), ("Minimize UI", "⇧⌘\\"), ("Select parent", "\\"), ("Pixel grid", "⇧'"), ("Snap to pixel grid", "⇧⌘'"), ("Remove fill", "⌥/"), ("Remove stroke", "⇧/"), ("Bring to front", "]"), ("Send to back", "["), ("Bring forward", "⌘]"), ("Send backward", "⌘[")].map { n, k in let s = t?.label(k) ?? k; return .init(name: n, keys: [(s, s != k)]) }; lay() }
  override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); lay() }
  private func lay() { list.frame = NSRect(x: 20, y: 16, width: 208, height: 24); let h = note.stringValue.isEmpty ? 0 : ceil(note.sizeThatFits(NSSize(width: 208, height: 200)).height); note.frame = NSRect(x: 18, y: 50, width: 212, height: h); auto.frame = NSRect(x: 20, y: 58 + h, width: 80, height: 24)
    board.frame = NSRect(x: 260, y: 14, width: BoardView.size.width, height: BoardView.size.height); moved.frame = NSRect(x: board.frame.maxX + 16, y: 0, width: max(bounds.width - board.frame.maxX - 16, 0), height: Self.tall + 8) }
}

/// A keyboard with what its keys write. Keys whose shortcuts moved are lit up.
final class BoardView: NSView {
  var keys: KeyBoard? { didSet { needsDisplay = true } }
  var layout = KeyLayout.generic { didSet { needsDisplay = true; setAccessibilityLabel("Keyboard, " + layout.name) } }
  private static let key: CGFloat = 27, gap: CGFloat = 3
  static let size = NSSize(width: 15 * 30, height: 5 * 30 + 18)
  override var isFlipped: Bool { true }
  override init(frame f: NSRect) { super.init(frame: f); setAccessibilityElement(true); setAccessibilityRole(.image) }
  required init?(coder: NSCoder) { nil }
  /// Codes from left to right, with nil for a wide key without a letter, and how many keys wide that is.
  private var rows: [[(UInt16?, CGFloat)]] {
    func k(_ l: [UInt16]) -> [(UInt16?, CGFloat)] { l.map { ($0, 1) } }; let us = [.generic, .pinyin, .korean].contains(layout), jp = layout == .japanese, top: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24], one: [UInt16] = [12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 33, 30], two: [UInt16] = [0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39], three: [UInt16] = [6, 7, 8, 9, 11, 45, 46, 43, 47, 44]
    if us { return [k([50] + top) + [(nil, 2)], [(nil, 1.5)] + k(one) + [(42, 1.5)], [(nil, 1.75)] + k(two) + [(nil, 2.25)], [(nil, 2.25)] + k(three) + [(nil, 2.75)]] }
    if jp { return [[(nil, 1)] + k(top) + k([93]) + [(nil, 1)], [(nil, 1.5)] + k(one) + [(nil, 1.5)], [(nil, 1.75)] + k(two) + k([42]) + [(nil, 1.25)], [(nil, 2.25)] + k(three) + k([94]) + [(nil, 1.75)]] }
    return [k([10] + top) + [(nil, 2)], [(nil, 1.5)] + k(one) + [(nil, 1.5)], [(nil, 1.75)] + k(two) + k([42]) + [(nil, 1.25)], [(nil, 1.25)] + k([50]) + k(three) + [(nil, 2.75)]] }
  override func draw(_ r: NSRect) {
    guard let b = keys else { return }; let base = KeyLayout.generic, step = Self.key + Self.gap; var lit = Set<UInt16>(); for d in KeyLayout.Deed.allCases where d != .zoomIn && d != .zoomOut && d != .sheet { for s in layout.signs(d) where !base.signs(d).contains(where: { $0.mods == s.mods && $0.sign == s.sign }) { if let k = b.key(s.sign) { lit.insert(k.code) } } }
    func big(_ s: String) -> String { let u = s.uppercased(); return u.count == s.count ? u : s }     // ß has no capital here
    func write(_ s: String, _ size: CGFloat, _ c: NSColor, _ p: NSPoint) { let a = NSAttributedString(string: s, attributes: [.font: UI.font(size, .medium), .foregroundColor: c]), z = a.size(); a.draw(at: NSPoint(x: p.x - z.width / 2, y: p.y - z.height / 2)) }
    for (i, l) in (rows + [[(nil, 4), (nil, 6), (nil, 5)]]).enumerated() { var x: CGFloat = 0
      for (code, w) in l { let q = NSRect(x: x, y: CGFloat(i) * step, width: w * step - Self.gap, height: Self.key), on = code.map(lit.contains) ?? false; (on ? UI.tint : UI.raised).setFill(); NSBezierPath(roundedRect: q, xRadius: 5, yRadius: 5).fill(); x += w * step
        guard let code else { continue }; let p = b.plain[code] ?? "", s = b.shifted[code] ?? "", c = on ? UI.accent : UI.ink
        if p.first?.isLetter == true, s == p || s == p.uppercased() || s.isEmpty || s.lowercased() == p { write(big(p), 11, c, NSPoint(x: q.midX, y: q.midY)) } else { write(p.first?.isLetter == true ? big(p) : p, 10, c, NSPoint(x: q.midX, y: q.maxY - 8)); write(s, 9, on ? c : UI.dim, NSPoint(x: q.midX, y: q.minY + 7)) } } } }
}

extension Browser {
  /// Opens or closes the panel. The design keeps its place on the screen.
  @objc func shortcuts() { keysPanel(nil) }
  /// Opens it at a tab, or closes it when it is open and no tab is asked for.
  func keysPanel(_ tab: String?) {
    guard editor.ready, showing == nil, let r = editor.root, let base = editor.floorTall else { return }; Popup.current?.close(); if let p = editor.keysPanel, tab == nil { p.removeFromSuperview(); editor.keysPanel = nil; base.constant = 0; r.layoutSubtreeIfNeeded(); editor.canvas.arrange(); editor.window.makeFirstResponder(editor.canvas); return }
    if let tab { ShortcutPanel.last = tab }; if let p = editor.keysPanel { p.tab = ShortcutPanel.last; return }
    let p = ShortcutPanel { [weak self] in self?.keysPanel(nil) }; p.translatesAutoresizingMaskIntoConstraints = false; r.addSubview(p); editor.keysPanel = p; base.constant = ShortcutPanel.tall
    NSLayoutConstraint.activate([p.leadingAnchor.constraint(equalTo: r.leadingAnchor), p.trailingAnchor.constraint(equalTo: r.trailingAnchor), p.bottomAnchor.constraint(equalTo: r.bottomAnchor), p.heightAnchor.constraint(equalToConstant: ShortcutPanel.tall)]); r.layoutSubtreeIfNeeded(); editor.canvas.arrange()
    if !UI.calm, let l = p.layer { let a = CABasicAnimation(keyPath: "transform.translation.y"); a.fromValue = (r.isFlipped ? 1 : -1) * ShortcutPanel.tall; a.toValue = 0; a.duration = 0.15; a.timingFunction = CAMediaTimingFunction(name: .easeOut); l.add(a, forKey: "slide") } }
}
