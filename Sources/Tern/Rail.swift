import AppKit
import FigCodec

/// One place in the bar at the far left: its picture on a tile, and its name below.
final class RailItem: Control {
  let title: String, icon: String, named: Bool; private let run: (RailItem) -> Void
  var chosen = false { didSet { if chosen != oldValue { needsDisplay = true; setAccessibilityValue(chosen ? 1 : 0) } } }
  init(_ title: String, icon: String, help: String, named: Bool = true, run: @escaping (RailItem) -> Void) { self.title = title; self.named = named; self.icon = icon; self.run = run; super.init(frame: .zero); toolTip = help; setAccessibilityElement(true); setAccessibilityRole(named ? .radioButton : .button); setAccessibilityLabel(title) }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: Rail.wide - 1, height: 48) }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) {
    let t = NSRect(x: (bounds.width - 32) / 2, y: 0, width: 32, height: 32), p = NSBezierPath(roundedRect: t, xRadius: UI.radius, yRadius: UI.radius)
    if chosen { (pressed || hovering ? UI.tintDown : UI.tint).setFill(); p.fill() } else if pressed || hovering { (pressed ? UI.raisedDown : UI.raisedHover).setFill(); p.fill() }
    if focused { let o = NSBezierPath(roundedRect: t.insetBy(dx: 0.5, dy: 0.5), xRadius: UI.radius, yRadius: UI.radius); UI.brand.setStroke(); o.stroke() }
    symbol(icon, 13, chosen ? UI.accent : UI.ink)?.paint(in: t); if Prefs.labels, named { write(title, UI.font(9), UI.ink, in: NSRect(x: 0, y: 34, width: bounds.width, height: 13), .center) } }
  override func mouseDown(with e: NSEvent) { guard isEnabled else { return }; settle(); if press(in: bounds, { pressed = $0 }) { run(self) } }
  override func keyDown(with e: NSEvent) { if [36, 49, 76].contains(e.keyCode), isEnabled { run(self) } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { guard isEnabled else { return false }; run(self); return true }
}

/// Fugma's own mark at the top of the bar. It opens the main menu.
final class MarkButton: Control {
  private static let face: NSImage? = Bundle.main.url(forResource: "face", withExtension: "svg").flatMap(NSImage.init(contentsOf:)); var open: (MarkButton) -> Void = { _ in }
  init() { super.init(frame: .zero); toolTip = "Main menu"; setAccessibilityElement(true); setAccessibilityRole(.popUpButton); setAccessibilityLabel("Main menu") }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: 32, height: 32) }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) {
    if hovering || pressed || focused { box(pressed ? UI.tint : hovering ? UI.raisedHover : .clear, nil, focus: focused) }
    let q = NSRect(x: bounds.midX - 11, y: bounds.midY - 12, width: 22, height: 24); (Self.face ?? NSApp.applicationIconImage)?.draw(in: q, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue]) }
  override func mouseDown(with e: NSEvent) { settle(); open(self) }
  override func keyDown(with e: NSEvent) { if [36, 49, 76, 125].contains(e.keyCode) { open(self) } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { open(self); return true }
}

/// The bar at the far left: the main menu, then what the panel beside it shows, and the variables.
final class Rail: NSView {
  static let wide: CGFloat = 57
  private unowned let editor: Editor; private let mark = MarkButton(); private(set) var items: [RailItem] = []; private var cut: NSView!; private let agents: RailItem, fonts: RailItem
  override var isFlipped: Bool { true }
  init(_ e: Editor) {
    editor = e; weak var me: Rail?
    agents = RailItem("Agents", icon: "tern.agent", help: "Agents in this file") { [weak e] v in guard let e else { return }; v.openMenu = MenuList.show(e.agents.entries(), from: NSRect(x: v.bounds.width, y: 0, width: 1, height: 0), in: v) }
    fonts = RailItem("Missing fonts", icon: "tern.missing", help: "Missing fonts", named: false) { [weak e] _ in e?.missingFonts() }
    super.init(frame: .zero); me = self; fill(UI.panel)
    let file = RailItem("File", icon: "doc", help: "Pages and layers (⌥1)") { [weak e] _ in e?.browser.look(0) }, assets = RailItem("Assets", icon: "tern.assets", help: "Components (⌥2)") { [weak e] _ in e?.browser.look(1) }
    let variables = RailItem("Variables", icon: "tern.variable", help: "Variables") { [weak e] _ in e?.modes.variables() }
    items = [file, agents, assets, variables]; for v in [mark] + items + [fonts] as [NSView] { addSubview(v) }; fonts.isHidden = true; mark.open = { [weak e] in e?.openMain($0) }
    setAccessibilityElement(true); setAccessibilityRole(.toolbar); setAccessibilityLabel("Navigation"); _ = me; update() }
  required init?(coder: NSCoder) { nil }
  /// Which place is shown. The agents only have one while they are let in.
  func update() {
    let list = editor.modes.list != nil, at = editor.browser.mode.index ?? 0; items[0].chosen = !list && at == 0; items[2].chosen = !list && at != 0; items[3].chosen = list
    let lacks = editor.engine != nil && editor.browser.session?.lacks == true; if fonts.isHidden == lacks { fonts.isHidden = !lacks }
    let off = Access.current == .off; if agents.isHidden != off { agents.isHidden = off; needsLayout = true; needsDisplay = true } }
  private var line: CGFloat = 0
  override func layout() {
    super.layout(); let w = bounds.width - 1; mark.frame = NSRect(x: (w - 32) / 2, y: 8, width: 32, height: 32); var y: CGFloat = 60
    for (i, v) in items.enumerated() where !v.isHidden { if i == 3 { line = y; y += 13 }; v.frame = NSRect(x: 0, y: y, width: w, height: Prefs.labels ? 48 : 32); y += Prefs.labels ? 56 : 40 }; fonts.frame = NSRect(x: 0, y: max(bounds.height - 44, y), width: w, height: 32); needsDisplay = true }
  override func draw(_ r: NSRect) { UI.line.setFill(); NSRect(x: bounds.width - 1, y: 0, width: 1, height: bounds.height).fill(); for y in [48, line] { NSRect(x: (bounds.width - 1 - 24) / 2, y: y, width: 24, height: 1).fill() } }
}

extension Editor {
  func openMain(_ v: MarkButton) { v.pressed = true; v.openMenu = MenuList.show(mainEntries(), from: v.bounds, in: v) { [weak v] in v?.pressed = false; v?.hovering = false } }
  /// Everything in the menu bar, in one menu, as people know it from Figma.
  func mainEntries() -> [MenuEntry] {
    guard let bar = NSApp.mainMenu else { return [] }
    func more(_ t: String, _ m: NSMenu, _ extra: [MenuEntry] = []) -> MenuEntry { if let d = m.delegate, d.responds(to: #selector(NSMenuDelegate.menuNeedsUpdate(_:))) { d.menuNeedsUpdate?(m) }; func fresh(_ m: NSMenu) { m.update(); m.items.forEach { $0.submenu.map(fresh) } }; fresh(m); var e = MenuEntry(t); e.more = m.entries() + extra; return e }
    let tops = bar.items.dropFirst().compactMap(\.submenu), help = tops.first { $0.title == "Help" }
    var settings = MenuEntry("Preferences"); settings.more = Theme.allCases.map { t in MenuEntry(t == .light ? "Light theme" : t == .dark ? "Dark theme" : "System theme", checked: Theme.current == t) { Theme.current = t } } + [.separator] + preferences() + [.separator, MenuEntry("Settings…", shortcut: "⌘,") { [weak self] in self?.browser.openSettings() }]
    return [MenuEntry("Back to files") { [weak self] in self?.browser.goHome() }, .separator, MenuEntry("Actions…", icon: "magnifyingglass", shortcut: "⌘K") { [weak self] in self?.commandPanel() }, .separator]
      + tops.filter { $0 !== help && $0.title != "Window" && $0.numberOfItems > 0 }.map { more($0.title, $0) } + [.separator, settings] + (help.map { [more("Help", $0, [.separator, MenuEntry("Check for Updates…") { [weak self] in self?.lookForUpdates() }])] } ?? []) }
}

/// The line above a list in the panel at the left: a small arrow that folds it, its name, and what can be done.
final class ListHead: NSView {
  let title: NSTextField; private(set) var arrow: Button!; var folded = false { didSet { arrow.icon = folded ? "chevron.right" : "chevron.down"; arrow.toolTip = (folded ? "Show " : "Fold ") + name } }; private let name: String
  init(_ t: String, _ ends: [NSView], fold: @escaping () -> Void) {
    title = label(t, 11, UI.ink, .semibold); name = t.lowercased(); super.init(frame: .zero); arrow = Button("", icon: "chevron.down", .ghost, size: .compact, help: "Fold " + t.lowercased(), run: fold); arrow.isOn = false
    let s = NSStackView(views: ends); s.spacing = 4; title.setContentCompressionResistancePriority(.init(1), for: .horizontal)
    for v in [arrow, title, s] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v); v.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true }
    NSLayoutConstraint.activate([heightAnchor.constraint(equalToConstant: 40), arrow.leadingAnchor.constraint(equalTo: leadingAnchor), arrow.widthAnchor.constraint(equalToConstant: 16), title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), title.trailingAnchor.constraint(lessThanOrEqualTo: s.leadingAnchor, constant: -8), s.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4)]) }
  required init?(coder: NSCoder) { nil }
}
