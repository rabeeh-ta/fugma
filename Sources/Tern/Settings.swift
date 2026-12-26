import AppKit
import FigCodec
import UniformTypeIdentifiers

/// What the person chose. Read where it is used, so a change counts at once.
enum Prefs {
  private static func on(_ k: String) -> Bool { Share.store.object(forKey: k) as? Bool ?? true }
  /// How far an arrow key goes.
  static var small: Double { get { let v = Share.store.double(forKey: "smallStep"); return v > 0 ? v : 1 } set { Share.store.set(newValue, forKey: "smallStep") } }
  /// Points line up with other points, and layers with other layers.
  static var snapsPoints: Bool { get { on("snapsPoints") } set { Share.store.set(newValue, forKey: "snapsPoints") } }
  static var snapsLayers: Bool { get { on("snapsLayers") } set { Share.store.set(newValue, forKey: "snapsLayers") } }
  /// Lines between the pixels, close up.
  static var pixelGrid: Bool { get { on("pixelGrid") } set { Share.store.set(newValue, forKey: "pixelGrid") } }
  /// Green lines around masks.
  static var maskLines: Bool { get { Share.store.bool(forKey: "maskLines") } set { Share.store.set(newValue, forKey: "maskLines"); Painter.showsRims = newValue } }
  /// A layer under the pointer gets an outline.
  static var highlights: Bool { get { on("highlights") } set { Share.store.set(newValue, forKey: "highlights") } }
  static var labels: Bool { get { on("labels") } set { Share.store.set(newValue, forKey: "labels") } }
  /// Control and a click open the menu, as everywhere on the Mac.
  static var controlClicks: Bool { get { on("controlClicks") } set { Share.store.set(newValue, forKey: "controlClicks") } }
  /// A light tap from the trackpad when a connection lands.
  static var taps: Bool { get { on("taps") } set { Share.store.set(newValue, forKey: "taps") } }
  /// Arrows, signs and curly quotation marks from the letters typed.
  /// Red lines under words the Mac's spell checker doesn't know, while typing. On until someone turns it off.
  static var spelling: Bool { get { !Share.store.bool(forKey: "spellingOff") } set { Share.store.set(!newValue, forKey: "spellingOff") } }
  /// One language for all texts, or nil to find out by itself.
  static var spellLanguage: String? { get { Share.store.string(forKey: "spellLanguage") } set { Share.store.set(newValue, forKey: "spellLanguage") } }
  static var smart: Bool { get { Share.store.bool(forKey: "smartSigns") } set { Share.store.set(newValue, forKey: "smartSigns") } }
  /// ⇧O for outlines and ⇧⌘O for outlining a stroke, as it was before.
  static var oldOutlines: Bool { get { Share.store.bool(forKey: "oldOutlines") } set { Share.store.set(newValue, forKey: "oldOutlines") } }
  /// What outlines show besides what can be seen.
  /// The size of pixels ⌃P goes back to.
  static var pixelLook: Int { get { max(Share.store.integer(forKey: "pixelLook"), 1) } set { Share.store.set(newValue, forKey: "pixelLook") } }
  static var wiresHidden: Bool { get { Share.store.bool(forKey: "wiresHidden") } set { Share.store.set(newValue, forKey: "wiresHidden") } }
  static var wiresBoxes: Bool { get { Share.store.bool(forKey: "wiresBoxes") } set { Share.store.set(newValue, forKey: "wiresBoxes") } }
  /// When inspecting, a small drawing is one thing, not the shapes it is made of.
  static var icons: Bool { get { on("icons") } set { Share.store.set(newValue, forKey: "icons") } }
  /// How far an arrow key goes with Shift held.
  static var step: Double { get { let v = Share.store.double(forKey: "bigStep"); return v > 0 ? v : 10 } set { Share.store.set(newValue, forKey: "bigStep") } }
  /// Dragging lands on whole points.
  static var whole: Bool { get { !Share.store.bool(forKey: "betweenPoints") } set { Share.store.set(!newValue, forKey: "betweenPoints") } }
  /// A mouse wheel zooms instead of moving the view.
  static var profile: ColorProfile { get { Share.store.string(forKey: "colorProfile").flatMap(ColorProfile.init) ?? .srgb } set { Share.store.set(newValue.rawValue, forKey: "colorProfile"); ColorProfile.preferred = newValue } }
  static var wheelZooms: Bool { get { Share.store.bool(forKey: "wheelZooms") } set { Share.store.set(newValue, forKey: "wheelZooms") } }
  /// Dragging with the right button moves the view.
  static var rightPans: Bool { get { Share.store.bool(forKey: "rightPans") } set { Share.store.set(newValue, forKey: "rightPans") } }
  /// The tabs stay in full screen while something is presented.
  static var tabsPresenting: Bool { get { Share.store.bool(forKey: "tabsPresenting") } set { Share.store.set(newValue, forKey: "tabsPresenting") } }
  /// Open the designs of last time at the start.
  static var reopens: Bool { get { Share.store.bool(forKey: "reopens") } set { Share.store.set(newValue, forKey: "reopens") } }
  /// The open files, in order, and which one was in front.
  static var tabs: (files: [URL], at: Int) {
    get { ((Share.store.stringArray(forKey: "tabs") ?? []).map { URL(fileURLWithPath: $0) }, Share.store.integer(forKey: "tabAt")) }
    set { Share.store.set(newValue.files.map(\.path), forKey: "tabs"); Share.store.set(newValue.at, forKey: "tabAt") } }
  /// The pinned ones among the open files, and the files closed last, newest at the end.
  static var pins: [String] { get { Share.store.stringArray(forKey: "tabPins") ?? [] } set { Share.store.set(newValue, forKey: "tabPins") } }
  static var closed: [URL] { get { (Share.store.stringArray(forKey: "closedTabs") ?? []).map { URL(fileURLWithPath: $0) } } set { Share.store.set(newValue.suffix(20).map(\.path), forKey: "closedTabs") } }
  /// The groups of tabs, each with the files in it.
  struct KeptGroup: Codable { var group: TabGroup, files: [String] }
  static var groups: [KeptGroup] { get { (Share.store.data(forKey: "tabGroups")).flatMap { try? JSONDecoder().decode([KeptGroup].self, from: $0) } ?? [] } set { Share.store.set(newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue), forKey: "tabGroups") } }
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
    rule()
    let agents = Segmented(Access.allCases.map { .init($0.title) }, index: Access.allCases.firstIndex(of: Access.current), help: "What Claude and Codex may do"); agents.pick = { [weak e] in e?.agents.set(Access.allCases[$0]) }
    row("Claude and Codex", agents, note: "They can join the design that is open on this Mac.")
    rule()
    let type = UTType(filenameExtension: "fig"), mine = Bundle.main.bundleURL.standardizedFileURL
    if let type, NSWorkspace.shared.urlForApplication(toOpen: type)?.standardizedFileURL == mine { row("Double-clicked .fig files", NSTextField(labelWithString: "Open in \(appName)")) }
    else {
      var b: Button!; b = Button("Open in \(appName)", .secondary, help: "Open .fig files with \(appName) when they are double-clicked") { [weak e] in guard let type else { return }
        NSWorkspace.shared.setDefaultApplication(at: mine, toOpen: type) { err in DispatchQueue.main.async { if err == nil { b.title = "Done"; b.isEnabled = false } else if let v = e?.window.stage { Popup.current?.close(); Toast.show("macOS didn’t allow that. In Finder, choose Get Info on a .fig file and set Open with.", .problem, in: v) } } } }
      row("Double-clicked .fig files", b) }
    row("Keyboard shortcuts", Button("Show all", .secondary, help: "Every shortcut (⌃⇧?)") { [weak e] in Popup.current?.close(); e?.browser.shortcuts() })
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
    let l = NSTextField(labelWithString: t); l.font = UI.font(11); l.textColor = UI.ink; l.sizeToFit(); l.frame.origin = NSPoint(x: 16, y: y + (28 - l.frame.height) / 2); addSubview(l)
    if let s = c as? NSTextField { s.font = UI.font(11); s.textColor = UI.dim; s.sizeToFit(); s.frame.origin = NSPoint(x: Self.wide - 16 - s.frame.width, y: y + (28 - s.frame.height) / 2) }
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
  override func mouseDragged(with e: NSEvent) { if let f = from { moved(((across ? e.locationInWindow.x : -e.locationInWindow.y) - f) / UI.scale) } }
  override func mouseUp(with e: NSEvent) { from = nil; over = bounds.contains(convert(e.locationInWindow, from: nil)) }
  override func draw(_ r: NSRect) {
    let on = over || from != nil
    if across { if on { UI.accent.setFill(); NSRect(x: bounds.midX - 1, y: 0, width: 2, height: bounds.height).fill() } }
    else { (on ? UI.accent : UI.line).setFill(); NSRect(x: 0, y: (on ? bounds.midY - 1 : bounds.midY.rounded(.down)), width: bounds.width, height: on ? 2 : 1).fill() } }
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

extension Editor {
  /// The switches of the Preferences menu, also found in Actions.
  func preferences() -> [MenuEntry] {
    func flip(_ t: String, _ on: Bool, _ k: String = "", _ f: @escaping () -> Void) -> MenuEntry { MenuEntry(t, shortcut: k, checked: on, run: f) }
    var theme = MenuEntry("Theme"); let look = Theme.current; theme.more = [MenuEntry("Light", checked: look == .light) { [weak self] in self?.light() }, MenuEntry("Dark", checked: look == .dark) { [weak self] in self?.dark() }, MenuEntry("System theme", checked: look == .system) { [weak self] in self?.system() }]
    return [theme, .separator, flip("Snap to geometry", Prefs.snapsPoints) { Prefs.snapsPoints.toggle() }, flip("Snap to objects", Prefs.snapsLayers) { Prefs.snapsLayers.toggle() }, flip("Snap to pixel grid", Prefs.whole, "⇧⌘'") { [weak self] in self?.flipWhole() }, .separator,
      flip("Highlight layers on hover", Prefs.highlights) { [weak self] in Prefs.highlights.toggle(); self?.canvas.hover(nil) }, flip("Ctrl+click opens right click menus", Prefs.controlClicks) { Prefs.controlClicks.toggle() },
      flip("Use scroll wheel zoom", Prefs.wheelZooms) { Prefs.wheelZooms.toggle() }, flip("Right-click and drag to pan", Prefs.rightPans) { Prefs.rightPans.toggle() }, flip("Trackpad haptic feedback", Prefs.taps) { Prefs.taps.toggle() },
      flip("Use smart quotes/symbols", Prefs.smart) { Prefs.smart.toggle() }, flip("Use old shortcuts for outlines", Prefs.oldOutlines) { Prefs.oldOutlines.toggle() }, .separator, MenuEntry("Keyboard layout…") { [weak self] in self?.browser.keysPanel("Layout") }, MenuEntry("Accessibility settings…") { [weak self] in self?.accessWindow() }, MenuEntry("Color profile…") { [weak self] in self?.profileSettings() }, MenuEntry("Nudge amount…") { [weak self] in self?.nudgeWindow() }] }
  /// The small words over the fields and under the buttons at the left.
  @objc func flipLabels() { Prefs.labels.toggle(); showLabels() }
  func showLabels() { func go(_ v: NSView) { if let c = v as? Captioned { c.showWords() } else { (v as? Rail)?.needsLayout = true; (v as? RailItem)?.needsDisplay = true }; v.subviews.forEach(go) }; if let r = window.stage { go(r) } }
  @objc func fitFrames() { act { g in (try g.scene.fit(g.scene.tops(picked)), nil) } }
  func nudgeWindow() {
    guard let r = window.stage else { return }; Popup.current?.close(); let s = NudgeSheet(), v = TitledPanel("Nudge amount", s), h = v.frame.height, b = r.bounds, y = b.midY + h / 2
    Popup.show(v, from: NSRect(x: b.midX - v.frame.width / 2, y: r.isFlipped ? b.height - y : y, width: v.frame.width, height: 0), in: r, focus: s.small) }
}

/// How far the arrow keys go, in points.
private final class NudgeSheet: NSView {
  let small = Field(range: 0.01...1000, help: "Small nudge"), big = Field(range: 0.01...1000, help: "Big nudge")
  override var isFlipped: Bool { true }
  init() {
    super.init(frame: NSRect(x: 0, y: 0, width: 240, height: 88)); setAccessibilityRole(.group); setAccessibilityLabel("Nudge amount"); var y: CGFloat = 12
    for (t, f, v, put) in [("Small nudge", small, Prefs.small, { Prefs.small = $0 }), ("Big nudge", big, Prefs.step, { Prefs.step = $0 })] as [(String, Field, Double, (Double) -> Void)] {
      let l = NSTextField(labelWithString: t); l.font = UI.font(11); l.textColor = UI.ink; l.sizeToFit(); l.frame.origin = NSPoint(x: 14, y: y + (24 - l.frame.height) / 2); addSubview(l)
      f.translatesAutoresizingMaskIntoConstraints = true; f.frame = NSRect(x: 128, y: y, width: 98, height: 24); f.value = Field.text(v); f.commit = { if let d = Double($0), d > 0 { put(d) } }; f.scrubbed = { if $0 > 0 { put($0) } }; addSubview(f); y += 34 } }
  required init?(coder: NSCoder) { nil }
}
