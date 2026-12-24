import AppKit
import UniformTypeIdentifiers

/// What the person chose. Read where it is used, so a change counts at once.
enum Prefs {
  /// How far an arrow key goes with Shift held.
  static var step: Double { get { let v = Share.store.double(forKey: "bigStep"); return v >= 1 ? v : 10 } set { Share.store.set(newValue, forKey: "bigStep") } }
  /// Dragging lands on whole points.
  static var whole: Bool { get { !Share.store.bool(forKey: "betweenPoints") } set { Share.store.set(!newValue, forKey: "betweenPoints") } }
  /// Open the designs of last time at the start.
  static var reopens: Bool { get { Share.store.bool(forKey: "reopens") } set { Share.store.set(newValue, forKey: "reopens") } }
  /// The open files, in order, and which one was in front.
  static var tabs: (files: [URL], at: Int) {
    get { ((Share.store.stringArray(forKey: "tabs") ?? []).map { URL(fileURLWithPath: $0) }, Share.store.integer(forKey: "tabAt")) }
    set { Share.store.set(newValue.files.map(\.path), forKey: "tabs"); Share.store.set(newValue.at, forKey: "tabAt") } }
  /// A size the person dragged to, or nil for the usual one.
  static func size(_ k: String) -> CGFloat? { let v = Share.store.double(forKey: k); return v > 0 ? v : nil }
  static func keep(_ k: String, _ v: CGFloat?) { if let v { Share.store.set(Double(v), forKey: k) } else { Share.store.removeObject(forKey: k) } }
}

/// The settings, opened from the button at the end of the tab strip or with ⌘,
final class SettingsSheet: NSView {
  private static let wide: CGFloat = 472
  private var y: CGFloat = 14, lines: [CGFloat] = []
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  init(_ e: Editor) {
    super.init(frame: NSRect(x: 0, y: 0, width: Self.wide, height: 10)); setAccessibilityRole(.group); setAccessibilityLabel("Settings")
    let look = Segmented([.init("Match Mac"), .init("Light"), .init("Dark")], index: [.system, .light, .dark].firstIndex(of: Theme.current), help: "Look")
    look.pick = { [weak self] in Theme.current = [.system, .light, .dark][$0]; self?.window?.appearance = NSApp.effectiveAppearance; self?.window?.invalidateShadow() }
    row("Look", look)
    let start = Segmented([.init("All designs"), .init("Last open ones")], index: Prefs.reopens ? 1 : 0, help: "What shows when \(appName) starts"); start.pick = { Prefs.reopens = $0 == 1 }
    row("When \(appName) starts", start)
    let step = Field(numeric: true, range: 1...1000, help: "How far an arrow key goes with Shift held"); step.value = Field.text(Prefs.step)
    step.commit = { [weak step] in if let v = Double($0), v >= 1 { Prefs.step = v }; step?.value = Field.text(Prefs.step) }; step.scrubbed = { Prefs.step = max(1, $0) }
    row("Shift and an arrow key move by", step, width: 72)
    rule()
    let agents = Segmented(Access.allCases.map { .init($0.title) }, index: Access.allCases.firstIndex(of: Access.current), help: "What Claude and Codex may do"); agents.pick = { [weak e] in e?.agents.set(Access.allCases[$0]) }
    row("Claude and Codex", agents, note: "They can join the design that is open on this Mac.")
    rule()
    let type = UTType(filenameExtension: "fig"), mine = Bundle.main.bundleURL.standardizedFileURL
    if let type, NSWorkspace.shared.urlForApplication(toOpen: type)?.standardizedFileURL == mine { row("Double-clicked .fig files", NSTextField(labelWithString: "Open in \(appName)")) }
    else {
      var b: Button!; b = Button("Open in \(appName)", .secondary, help: "Open .fig files with \(appName) when they are double-clicked") { [weak e] in guard let type else { return }
        NSWorkspace.shared.setDefaultApplication(at: mine, toOpen: type) { err in DispatchQueue.main.async { if err == nil { b.title = "Done"; b.isEnabled = false } else if let v = e?.window.contentView { Popup.current?.close(); Toast.show("macOS didn’t allow that. In Finder, choose Get Info on a .fig file and set Open with.", .problem, in: v) } } } }
      row("Double-clicked .fig files", b) }
    row("Shortcuts", Button("Show all", .secondary, help: "Every shortcut (⌃⇧?)") { [weak e] in Popup.current?.close(); e?.browser.shortcuts() })
    rule()
    let auto = Segmented([.init("Every day"), .init("Only when I ask")], index: Updates.automatic ? 0 : 1, help: "How often \(appName) looks for a newer version"); auto.pick = { Updates.automatic = $0 == 0 }
    row("Look for updates", auto)
    let u = e.updates, ask = Button("Check now", .secondary, help: "Look for a newer version") { [weak u] in u?.press() }, v = NSTextField(labelWithString: ""); v.font = UI.font(11); v.textColor = UI.dim; v.lineBreakMode = .byTruncatingTail
    addSubview(v); addSubview(ask); let top = y
    let show = { [weak u, weak v, weak ask] in guard let u, let v, let ask else { return }; let b = u.button
      v.stringValue = u.line; ask.title = b?.title ?? "Check now"; ask.toolTip = b?.help ?? "Look for a newer version"; ask.isEnabled = b?.on ?? (u.state != .looking)
      let w = ask.intrinsicContentSize.width; ask.frame = NSRect(x: Self.wide - 16 - w, y: top, width: w, height: 28); v.sizeToFit(); v.frame = NSRect(x: 16, y: top + (28 - v.frame.height) / 2, width: Self.wide - 48 - w, height: v.frame.height) }
    show(); u.changed = show
    frame.size.height = y + 42
  }
  required init?(coder: NSCoder) { nil }
  private func rule() { lines.append(y + 2); y += 14 }
  private func row(_ t: String, _ c: NSView, width: CGFloat? = nil, note: String? = nil) {
    let l = NSTextField(labelWithString: t); l.font = .systemFont(ofSize: 12); l.textColor = UI.ink; l.sizeToFit(); l.frame.origin = NSPoint(x: 16, y: y + (28 - l.frame.height) / 2); addSubview(l)
    if let s = c as? NSTextField { s.font = .systemFont(ofSize: 12); s.textColor = UI.dim; s.sizeToFit(); s.frame.origin = NSPoint(x: Self.wide - 16 - s.frame.width, y: y + (28 - s.frame.height) / 2) }
    else { let w = width ?? c.intrinsicContentSize.width; c.frame = NSRect(x: Self.wide - 16 - w, y: y, width: w, height: 28) }
    addSubview(c); y += 28
    if let note { let n = NSTextField(labelWithString: note); n.font = UI.font(11); n.textColor = UI.dim; n.sizeToFit(); n.frame.origin = NSPoint(x: 16, y: y + 1); addSubview(n); y += 18 }
    y += 8
  }
  override func draw(_ r: NSRect) { UI.line.setFill(); for l in lines { NSRect(x: 16, y: l, width: bounds.width - 32, height: 1).fill() } }
}

/// An edge that can be dragged. Double-click brings the usual size back.
final class Grip: NSView {
  private let across: Bool, label: String, moved: (CGFloat) -> Void, reset: () -> Void
  private var from: CGFloat?; private var over = false { didSet { needsDisplay = true } }
  /// `across`: moves left and right. `moved` gets the way since the drag began.
  init(across: Bool, _ label: String, moved: @escaping (CGFloat) -> Void, reset: @escaping () -> Void) {
    self.across = across; self.label = label; self.moved = moved; self.reset = reset; super.init(frame: .zero)
    setAccessibilityElement(true); setAccessibilityRole(.splitter); setAccessibilityLabel(label)
    addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)) }
  required init?(coder: NSCoder) { nil }
  var began: () -> Void = {}
  override func resetCursorRects() { addCursorRect(bounds, cursor: across ? .resizeLeftRight : .resizeUpDown) }
  override func mouseEntered(with e: NSEvent) { over = true }
  override func mouseExited(with e: NSEvent) { if from == nil { over = false } }
  override func mouseDown(with e: NSEvent) { if e.clickCount == 2 { reset(); return }; from = across ? e.locationInWindow.x : -e.locationInWindow.y; over = true; began() }
  override func mouseDragged(with e: NSEvent) { if let f = from { moved((across ? e.locationInWindow.x : -e.locationInWindow.y) - f) } }
  override func mouseUp(with e: NSEvent) { from = nil; over = bounds.contains(convert(e.locationInWindow, from: nil)) }
  override func draw(_ r: NSRect) {
    let on = over || from != nil
    if across { if on { UI.accent.setFill(); NSRect(x: bounds.midX - 1, y: 0, width: 2, height: bounds.height).fill() } }
    else { (on ? UI.accent : UI.line).setFill(); NSRect(x: 0, y: bounds.midY - (on ? 1 : 0.5), width: bounds.width, height: on ? 2 : 1).fill() } }
}

extension Editor {
  static let usual: CGFloat = 241
  /// Edges of the side panels, and the one under the page list.
  func grips(_ root: NSView, _ left: NSView, _ right: NSView) -> [NSView] {
    var at: CGFloat = 0
    func side(_ v: NSView, _ c: NSLayoutConstraint, _ key: String, _ least: CGFloat, _ way: CGFloat) -> Grip {
      let g = Grip(across: true, "Panel width", moved: { [weak self] d in self?.widen(c, key, max(least, at + d * way)) }, reset: { [weak self] in self?.widen(c, key, nil) }); g.began = { at = c.constant }
      g.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(g)
      NSLayoutConstraint.activate([g.widthAnchor.constraint(equalToConstant: 7), g.topAnchor.constraint(equalTo: v.topAnchor), g.bottomAnchor.constraint(equalTo: v.bottomAnchor), g.centerXAnchor.constraint(equalTo: way > 0 ? v.trailingAnchor : v.leadingAnchor)]); return g }
    return [side(left, leftWide, "leftWidth", 230, 1), side(right, rightWide, "rightWidth", 241, -1)] }
  /// The design stays where it is on screen while a panel gets wider or narrower.
  func widen(_ c: NSLayoutConstraint, _ key: String, _ to: CGFloat?) {
    let other: NSLayoutConstraint = c === leftWide ? rightWide : leftWide, most = min(520, max(Self.usual, (root?.bounds.width ?? 1200) - other.constant - 300)), w = min(max(to ?? Self.usual, c === leftWide ? 230 : Self.usual), most).rounded(); Prefs.keep(key, to == nil ? nil : w); guard w != c.constant else { return }
    let was = canvas.convert(NSPoint.zero, to: nil); c.constant = w; root?.layoutSubtreeIfNeeded(); let now = canvas.convert(NSPoint.zero, to: nil)
    canvas.origin.x += (now.x - was.x) / canvas.zoom; canvas.origin.y -= (now.y - was.y) / canvas.zoom; canvas.arrange() }
}

extension Driver {
  /// settings, setting <name> <n>, widen left|right|pages <points>, library components|styles
  func settings(_ w: [String]) -> Double? {
    switch w[0] {
    case "settings": editor.browser.openSettings()
    case "widen":
      let c = editor.canvas, t = Date(); func spot() -> CGFloat { c.convert(NSPoint.zero, to: nil).x - c.origin.x * c.zoom }; let a = spot(), v = CGFloat(Double(w[2])!)
      if w[1] == "pages" { editor.pages.size(v) } else { editor.widen(w[1] == "left" ? editor.leftWide : editor.rightWide, w[1] + "Width", v) }
      log += String(format: "   %@ now %.0f, design moved %.2f, in %.1f ms\n", w[1], w[1] == "pages" ? editor.pages.rowsTall : (w[1] == "left" ? editor.leftWide! : editor.rightWide!).constant, spot() - a, Date().timeIntervalSince(t) * 1000)
    case "library":
      let b = editor.browser, t = Date(), i = w[1] == "styles" ? 2 : 1; b.mode.index = i; b.mode.pick(i)
      func check(_ n: Int) { let d = b.library.data; if i == 1 ? d?.named == true : d?.ready == true { log += String(format: "   list of %@ after %.0f ms, %d components\n", w[1], Date().timeIntervalSince(t) * 1000, d?.components.count ?? 0); held = false } else if n < 2000 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.005) { check(n + 1) } } else { log += "   list never came\n"; held = false } }
      held = true; check(0)
    default: return nil }
    return 0.3 }
}
