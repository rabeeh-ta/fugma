import AppKit
import FigCodec

/// The zoom at the end of the row of tabs. A press opens the sizes and what the view shows.
final class ZoomButton: Control {
  var run: () -> Void = {}; private static let font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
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
  var entries: () -> [MenuEntry] = { [] }; private static let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
  var name = "" { didSet { guard name != oldValue else { return }; needsDisplay = true; invalidateIntrinsicContentSize(); setAccessibilityLabel(name); toolTip = name } }
  init() { super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.popUpButton); setContentCompressionResistancePriority(.init(1), for: .horizontal); setContentHuggingPriority(.defaultHigh, for: .horizontal) }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: width(name, Self.font) + 30, height: UI.height) }
  override var acceptsFirstResponder: Bool { takesFocus }
  override func draw(_ r: NSRect) {
    if hovering || pressed || focused { box(pressed ? UI.raisedDown : hovering ? UI.raisedHover : .clear, nil, focus: focused) }
    let w = min(width(name, Self.font), bounds.width - 28); write(name, Self.font, UI.ink, in: NSRect(x: 6, y: 0, width: w + 1, height: bounds.height)); symbol("chevron.down", 9, UI.dim)?.paint(in: NSRect(x: 6 + w + 5, y: 0, width: 12, height: bounds.height)) }
  private func open() { pressed = true; openMenu = MenuList.show(entries(), from: bounds, in: self) { [weak self] in self?.pressed = false; self?.hovering = false } }
  override func mouseDown(with e: NSEvent) { settle(); open() }
  override func keyDown(with e: NSEvent) { if [36, 49, 76, 125].contains(e.keyCode) { open() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { open(); return true }
}

/// The top of the panel on the left: the file, where it is, searching it, and the button that hides the panels.
final class FileHead: NSStackView {
  private unowned let editor: Editor; let name = FileName(); private let folder = label("", 11)
  init(_ e: Editor) {
    editor = e; super.init(frame: .zero); orientation = .vertical; alignment = .leading; spacing = 0; folder.lineBreakMode = .byTruncatingMiddle; folder.setContentCompressionResistancePriority(.init(1), for: .horizontal)
    let find = Button("", icon: "magnifyingglass", .ghost, help: "Search the whole file (⌘F)") { [weak e] in e?.browser.searchFile() }, hide = Button("", icon: "sidebar.squares.leading", .ghost, help: "Hide panels (⌘\\)") { [weak e] in e?.browser.togglePanels() }
    let top = NSStackView(views: [name, NSView(), find, hide]); top.spacing = 0
    let under = NSStackView(views: [folder, NSView()]); under.spacing = 6; under.edgeInsets = NSEdgeInsets(top: 0, left: 6, bottom: 0, right: 4); under.heightAnchor.constraint(equalToConstant: 22).isActive = true
    for v in [top, under] { addArrangedSubview(v); v.widthAnchor.constraint(equalTo: widthAnchor).isActive = true }; name.entries = { [weak self] in self?.menu() ?? [] } }
  required init?(coder: NSCoder) { nil }
  func show(_ s: Session?) { name.name = s?.title ?? ""; folder.stringValue = s.map { $0.draft ? "Not saved yet" : $0.url.deletingLastPathComponent().lastPathComponent } ?? "" }
  private func menu() -> [MenuEntry] {
    let e = editor, b = e.browser, s = b.session, here = s.map { !$0.draft && FileManager.default.fileExists(atPath: $0.url.path) } ?? false
    return (e.own ? [MenuEntry("Save", icon: "square.and.arrow.down", shortcut: "⌘S") { e.save() }] : []) + [MenuEntry("Export .fig…", icon: "square.and.arrow.up", shortcut: "⇧⌘E") { e.export() }, MenuEntry("Export…") { e.helpers.exportPage() }, .separator,
      MenuEntry("Show in Finder", icon: "folder", enabled: here) { if let u = s?.url { NSWorkspace.shared.activateFileViewerSelecting([u]) } }, MenuEntry("Variables…", icon: "list.bullet", shortcut: "⇧M") { e.modes.variables() }, .separator,
      MenuEntry("New design file", shortcut: "⌘N") { e.newDesign() }, MenuEntry("Open…", shortcut: "⌘O") { e.browse() }, MenuEntry("Close Tab", shortcut: "⌘W") { b.closeTab() }] }
}

extension Editor {
  /// The top of the panel on the right, which stays while the rest scrolls: who is here, Play, the main button, then the tabs and the zoom.
  func panelTop() -> NSStackView {
    let play = SplitButton("", icon: "play.fill", help: "Play the prototype (⇧Space)", entries: { [weak self] in [MenuEntry("Play Prototype", icon: "play.fill", shortcut: "⇧Space") { self?.browser.play() }, MenuEntry("Show Full Screen", icon: "rectangle.inset.filled", shortcut: "⌥⌘↩") { self?.browser.present() }] }) { [weak self] in self?.browser.play() }
    let keep = Button("Export .fig", icon: "square.and.arrow.up", .primary, help: "Export a new .fig file (⇧⌘E)") { [weak self] in guard let self else { return }; if own { save() } else { export() } }; keepButton = keep; showOwn()
    let top = NSStackView(views: [agents.chips, NSView(), play, keep]); top.spacing = 8; top.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 0, right: 12); top.heightAnchor.constraint(equalToConstant: 40).isActive = true
    let line = NSView(); line.fill(UI.line); line.heightAnchor.constraint(equalToConstant: 1).isActive = true
    let all = NSStackView(views: [top, handover.head, line]); all.orientation = .vertical; all.alignment = .leading; all.spacing = 0; for v in all.arrangedSubviews { v.widthAnchor.constraint(equalTo: all.widthAnchor).isActive = true }; return all }
}
