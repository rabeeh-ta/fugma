import AppKit
import FigCodec

/// The zoom at the end of the row of tabs. A press opens the sizes and what the view shows.
final class ZoomButton: Control {
  var run: () -> Void = {}; private static let font = UI.font(11, .medium)
  private var wide: CGFloat = 58
  /// Set with every step of a pinch, so the row is only laid out again when the words need more room.
  var words = "" { didSet { guard words != oldValue else { return }; needsDisplay = true; setAccessibilityValue(words); let w = max(58, width(words, Self.font) + 26); if w != wide { wide = w; invalidateIntrinsicContentSize() } } }
  init() { super.init(frame: .zero); toolTip = "Zoom and view options"; setAccessibilityElement(true); setAccessibilityRole(.popUpButton); setAccessibilityLabel("Zoom"); setContentCompressionResistancePriority(.required, for: .horizontal); setContentHuggingPriority(.required, for: .horizontal) }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: wide, height: UI.height) }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) {
    if hovering || pressed || focused { box(pressed ? UI.raisedDown : hovering ? UI.raisedHover : .clear, nil, focus: focused) }
    write(words, Self.font, UI.ink, in: NSRect(x: 6, y: 0, width: bounds.width - 24, height: bounds.height), .right); symbol("chevron.down", 8, UI.dim)?.paint(in: NSRect(x: bounds.width - 17, y: 0, width: 12, height: bounds.height)) }
  override func mouseDown(with e: NSEvent) { settle(); run() }
  override func keyDown(with e: NSEvent) { if [36, 49, 76, 125].contains(e.keyCode) { run() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { run(); return true }
}

/// The name of the design, large, with what can be done with the file behind it.
final class FileName: Control {
  var entries: () -> [MenuEntry] = { [] }, rename: () -> Void = {}; private static let font = UI.font(13, .semibold)
  var name = "" { didSet { guard name != oldValue else { return }; needsDisplay = true; invalidateIntrinsicContentSize(); setAccessibilityLabel(name); toolTip = name } }
  init() { super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.popUpButton); setContentCompressionResistancePriority(.init(1), for: .horizontal); setContentHuggingPriority(.defaultHigh, for: .horizontal) }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: width(name, Self.font) + 30, height: UI.height) }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) {
    if hovering || pressed || focused { box(pressed ? UI.raisedDown : hovering ? UI.raisedHover : .clear, nil, focus: focused) }
    let w = min(width(name, Self.font), bounds.width - 28); write(name, Self.font, UI.ink, in: NSRect(x: 6, y: 0, width: w + 1, height: bounds.height)); symbol("chevron.down", 9, UI.dim)?.paint(in: NSRect(x: 6 + w + 5, y: 0, width: 12, height: bounds.height)) }
  private func open() { pressed = true; openMenu = MenuList.show(entries(), from: bounds, in: self) { [weak self] in self?.pressed = false; self?.hovering = false }; Popup.current?.twice = { [weak self] in self?.rename() } }
  /// "Select Rename from the File menu or double-click on the file name": https://help.figma.com/hc/en-us/articles/360039831974
  override func mouseDown(with e: NSEvent) { settle(); if e.clickCount == 2 { Popup.closeAll(); rename() } else { open() } }
  override func keyDown(with e: NSEvent) { if [36, 49, 76, 125].contains(e.keyCode) { open() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { open(); return true }
}

/// The top of the panel on the left: the file, where it is, and the button that puts the panels away.
final class FileHead: NSView {
  private unowned let editor: Editor; private let typing = NameField(); let name = FileName(); private let folder = label("", 11)
  init(_ e: Editor) {
    editor = e; super.init(frame: .zero); folder.lineBreakMode = .byTruncatingMiddle; folder.setContentCompressionResistancePriority(.init(1), for: .horizontal); folder.textColor = UI.dim
    let hide = Button("", icon: "sidebar.squares.leading", .ghost, help: "Minimize UI (\(KeyMap.label("⇧⌘\\")))") { [weak e] in e?.browser.toggleSlim() }, line = NSView(); line.fill(UI.line)
    for v in [name, folder, hide, line] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
    NSLayoutConstraint.activate([heightAnchor.constraint(equalToConstant: 65), name.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10), name.centerYAnchor.constraint(equalTo: topAnchor, constant: 23), name.trailingAnchor.constraint(lessThanOrEqualTo: hide.leadingAnchor, constant: -4),
      hide.centerYAnchor.constraint(equalTo: name.centerYAnchor), hide.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12), folder.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), folder.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -16), folder.centerYAnchor.constraint(equalTo: topAnchor, constant: 44),
      line.leadingAnchor.constraint(equalTo: leadingAnchor), line.trailingAnchor.constraint(equalTo: trailingAnchor), line.bottomAnchor.constraint(equalTo: bottomAnchor), line.heightAnchor.constraint(equalToConstant: 1)]); name.entries = { [weak self] in self?.menu() ?? [] }; name.rename = { [weak self] in self?.renameSoon() } }
  /// Also from the menu, and while this panel is away.
  func renameSoon() { if window == nil || isHiddenOrHasHiddenAncestor { editor.browser.toggleSlim() }; DispatchQueue.main.async { self.rename() } }
  required init?(coder: NSCoder) { nil }
  func show(_ s: Session?) { name.name = s?.title ?? ""; editor.slimHead.name.name = name.name; folder.stringValue = s.map { $0.draft ? "Not saved yet" : $0.url.deletingLastPathComponent().lastPathComponent } ?? "" }
  /// Types another name for the file where its name stands.
  func rename() { guard let s = editor.browser.session else { return }; typing.begin(s.title, help: "File name", in: self, NSRect(x: 10, y: bounds.height - 35, width: max(bounds.width - 58, 80), height: 24)) { [weak self] in self?.editor.rename(file: $0) } }
  func menu() -> [MenuEntry] {
    let e = editor, b = e.browser, s = b.session, here = s.map { !$0.draft && FileManager.default.fileExists(atPath: $0.url.path) } ?? false
    var colors = MenuEntry("File color profile", icon: "circle.lefthalf.filled", enabled: e.engine != nil); colors.more = e.profileEntries()
    return (e.own ? [MenuEntry("Save", icon: "square.and.arrow.down", shortcut: "⌘S") { e.save() }] : []) + [MenuEntry("Export .fig…", icon: "square.and.arrow.up") { e.export() }, MenuEntry("Export…", shortcut: "⇧⌘E") { e.helpers.exportPage() }, .separator,
      MenuEntry("Rename", icon: "pencil", enabled: s != nil) { [weak self] in self?.renameSoon() }, MenuEntry("Duplicate", icon: "plus.square.on.square", enabled: s != nil && e.complete) { e.duplicateFile() }, .separator,
      MenuEntry("Show in Finder", icon: "folder", enabled: here) { if let u = s?.url { NSWorkspace.shared.activateFileViewerSelecting([u]) } }, MenuEntry("Variables…", icon: "list.bullet") { e.modes.variables() }, colors, .separator,
      MenuEntry("New design file", shortcut: "⌘N") { e.newDesign() },
      MenuEntry("New from Sketch file…") { e.newFromSketch() },
      MenuEntry("Open…", shortcut: "⌘O") { e.browse() }, MenuEntry("Close Tab", shortcut: "⌘W") { b.closeTab() }] }
}

extension Editor {
  /// The top of the panel on the right, which stays while the rest scrolls: who is here, Play, the main button, then the tabs and the zoom.
  func panelTop() -> NSStackView {
    let keep = Button("Export .fig", .primary, size: .large, help: "Export a new .fig file") { [weak self] in guard let self else { return }; if own { save() } else { export() } }; keepButton = keep; showOwn()
    let top = NSStackView(views: [agentChips, NSView(), playButton(), keep]); top.spacing = 8; top.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 0, right: 8); top.heightAnchor.constraint(equalToConstant: 40).isActive = true
    let line = NSView(); line.fill(UI.line); line.heightAnchor.constraint(equalToConstant: 1).isActive = true
    let all = NSStackView(views: [top, handover.head, line]); all.orientation = .vertical; all.alignment = .leading; all.spacing = 0; for v in all.arrangedSubviews { v.widthAnchor.constraint(equalTo: all.widthAnchor).isActive = true }; return all }
  func playButton() -> SplitButton {
    SplitButton("", icon: "play", help: "Present (⌥⌘↩)", more: "Prototype view", entries: { [weak self] in [MenuEntry("Present", shortcut: "⌥⌘↩") { self?.browser.play() }, MenuEntry("Preview", shortcut: "⇧Space", checked: self?.browser.preview != nil) { self?.browser.previewPrototype() }] }) { [weak self] in self?.browser.play() } }
}

/// What is left of the panels while the interface is minimized: the main menu, the name of the file and the way back, and at the right the zoom, Play and the main button.
final class SlimHead: NSObject {
  private unowned let editor: Editor; let name = FileName(), zoom = ZoomButton(); private(set) var left: NSView!, right: NSView!, keep: Button!
  init(_ e: Editor) { editor = e; super.init() }
  private func card(_ l: [NSView], _ pad: CGFloat) -> NSView {
    let v = FloatingCard(), s = NSStackView(views: l); s.spacing = 4; s.translatesAutoresizingMaskIntoConstraints = false; v.addSubview(s); v.translatesAutoresizingMaskIntoConstraints = false; v.isHidden = true
    NSLayoutConstraint.activate([v.heightAnchor.constraint(equalToConstant: 48), s.centerYAnchor.constraint(equalTo: v.centerYAnchor), s.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 8), s.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -pad)]); return v }
  /// Puts both over the corners of the canvas, beside it in the window like the tools.
  func attach(_ root: NSView, over c: NSView) {
    guard left == nil else { return }; let e = editor, mark = MarkButton(); mark.open = { [weak e] v in e?.openMain(v) }; name.entries = { [weak e] in e?.fileHead.menu() ?? [] }; name.rename = { [weak e] in e?.fileHead.renameSoon() }
    left = card([mark, name, Button("", icon: "sidebar.squares.leading", .ghost, help: "Expand UI (\(KeyMap.label("⇧⌘\\")))") { [weak e] in e?.browser.toggleSlim() }], 12)
    zoom.run = { [weak self, weak e] in if let self { e?.zoomMenu(from: zoom) } }; keep = Button("Export .fig", .primary, size: .large, help: "Export a new .fig file") { [weak e] in guard let e else { return }; if e.own { e.save() } else { e.export() } }
    right = card([zoom, e.playButton(), keep], 8); for v in [left!, right!] { root.addSubview(v); v.topAnchor.constraint(equalTo: c.topAnchor, constant: 12).isActive = true }
    name.widthAnchor.constraint(lessThanOrEqualToConstant: 280).isActive = true
    NSLayoutConstraint.activate([left.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 12), right.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -12)]); update() }
  func update() { guard left != nil else { return }; let b = editor.browser, on = b.slim && !b.panelsHidden && b.showing == nil && b.player == nil; left.isHidden = !on; right.isHidden = !on || editor.canvas.selected != nil; zoom.words = editor.status.words; keep.title = editor.own ? "Save" : "Export .fig"; keep.toolTip = editor.own ? "Save (⌘S)" : "Export a new .fig file" }
  func covers(_ p: NSPoint) -> Bool { [left, right].contains { $0.map { !$0.isHidden && $0.superview != nil && $0.bounds.contains($0.convert(p, from: nil)) } == true } }
}

/// A white card over the canvas, as the tools and the minimized interface lie on. Presses between its buttons stop there.
class FloatingCard: NSView {
  override var isFlipped: Bool { true }
  init() { super.init(frame: .zero); wantsLayer = true; let d = NSShadow(); d.shadowBlurRadius = 10; d.shadowOffset = NSSize(width: 0, height: -2); d.shadowColor = NSColor.black.withAlphaComponent(0.16); shadow = d }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) { let p = NSBezierPath(roundedRect: bounds, xRadius: 13, yRadius: 13); UI.popover.setFill(); p.fill(); if effectiveAppearance.isDark { UI.popoverEdge.setStroke(); NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 12.5, yRadius: 12.5).stroke() } }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
  override func mouseDown(with e: NSEvent) {}
  override func rightMouseDown(with e: NSEvent) {}
}
