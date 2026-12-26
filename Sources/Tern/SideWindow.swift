import AppKit
import FigCodec

/// What a button in the right panel opens beside it: a title, or words to switch between, and the rows under them.
struct Aside {
  /// Which place it belongs to, such as "stroke" or "effect 0". The window finds the same place again after the panel was made anew.
  let key: String, title: String
  let tabs: [(name: String, rows: () -> [NSView])]
  weak var from: NSView?
  /// The part of `from` it belongs to, such as one row of a list.
  var spot: NSRect?
  /// A button before the one that closes it, such as a plus.
  var more: (() -> Button)?
  var closed: () -> Void = {}
  /// Wider than usual, and at the right of this panel. It doesn't belong to a layer then, so it stays when others are selected.
  var wide = SideWindow.wide; weak var beside: NSView?; var stays: Bool { beside != nil }
  /// Holding Shift hides it, as long as nothing in it was used.
  var shy = false
  init(_ key: String, _ title: String, from: NSView?, tabs: [(name: String, rows: () -> [NSView])]) { self.key = key; self.title = title; self.from = from; self.tabs = tabs }
  init(_ key: String, _ title: String, from: NSView?, rows: @escaping () -> [NSView]) { self.init(key, title, from: from, tabs: [(title, rows)]) }
}

/// The small window for the settings a section of the right panel keeps out of the way. It stands beside the panel, can be moved by its top,
/// and stays while layers are changed or other layers with the same section are selected.
final class SideWindow: NSPanel {
  static private(set) var current: SideWindow?
  static let wide: CGFloat = 240
  /// Which words were chosen last in each window with several.
  private static var at: [String: String] = [:]
  private(set) weak var host: NSWindow?; private weak var editor: Editor?; private(set) var aside: Aside; let page: SidePage
  private var watch: [NSObjectProtocol] = [], drag: NSPoint?, engine: ObjectIdentifier?
  /// See `hush`.
  private var keys: Any?, used = false
  /// Where its upper left corner belongs. A tall page may push it up, the next one comes back here.
  private var home = NSPoint.zero
  override var canBecomeKey: Bool { true }
  override func selectNextKeyView(_ s: Any?) { walk(1) }
  override func selectPreviousKeyView(_ s: Any?) { walk(-1) }

  /// Opens the window, or closes it when it is the one that is open.
  static func toggle(_ a: Aside, _ e: Editor) { if let c = current { let same = c.aside.key == a.key; c.close(); if same { return } }; open(a, e) }
  static func open(_ a: Aside, _ e: Editor) {
    guard let w = a.from?.window else { return }; current?.close(); Popup.closeAll(); PaintWindow.current?.close(); Tooltip.hide(); let s = SideWindow(a, e, w); current = s; s.show() }
  private init(_ a: Aside, _ e: Editor, _ w: NSWindow) {
    aside = a; editor = e; host = w; engine = e.engine.map(ObjectIdentifier.init); page = SidePage(a.wide); super.init(contentRect: NSRect(origin: .zero, size: NSSize(width: a.wide, height: 100).big), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    isReleasedWhenClosed = false; isOpaque = false; backgroundColor = .clear; hasShadow = true; level = w.level; hidesOnDeactivate = false; becomesKeyOnlyIfNeeded = true
    let s = Surface(frame: NSRect(x: 0, y: 0, width: a.wide, height: 100)); page.frame = s.bounds; page.autoresizingMask = [.width, .height]; s.addSubview(page); contentView = Magnifier(s); setAccessibilityRole(.window); setAccessibilitySubrole(.floatingWindow)
    page.close = { [weak self] in self?.close() }; page.turn = { [weak self] n in guard let self else { return }; Self.at[aside.key] = n; fill(); fit() }; fill() }
  private func fill() {
    setAccessibilityLabel(aside.title); let i = aside.tabs.firstIndex { $0.name == Self.at[aside.key] } ?? 0
    page.fill(aside.title, aside.tabs.map(\.name), i, aside.more?(), aside.tabs[i].rows()) }
  private func show() {
    guard let w = host, let v = aside.from else { return }; mark(v, true); let r = w.convertToScreen(v.convert(aside.spot ?? v.bounds, to: nil)), z = page.wanted.big
    // Beside the panel the button is in, with the top where the button is.
    let edge = v.enclosingScrollView.map { w.convertToScreen($0.convert($0.bounds, to: nil)).minX } ?? r.minX
    home = NSPoint(x: aside.beside.map { w.convertToScreen($0.convert($0.bounds, to: nil)).maxX + 8 } ?? edge - 16 - z.width, y: r.maxY + 8); place(home, z); if !Popup.silent { w.addChildWindow(self, ordered: .above); orderFront(nil) }
    // Opened from the keyboard, the keyboard goes on in here.
    if NSApp.currentEvent?.type == .keyDown { makeKey(); if let f = stops().first(where: { !($0 is Button) }) ?? stops().first { makeFirstResponder(f) } }
    let c = NotificationCenter.default
    watch = [c.addObserver(forName: NSWindow.didResizeNotification, object: w, queue: .main) { [weak self] _ in self?.fit() },
      // The start page, the player and other files take the place of the design, and this goes with it.
      c.addObserver(forName: NSWindow.didUpdateNotification, object: w, queue: .main) { [weak self] _ in guard let self, isStale else { return }; DispatchQueue.main.async { [weak self] in self?.close() } }]
    if aside.shy { keys = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel]) { [weak self] e in self?.heard(e); return e }; hush(NSEvent.modifierFlags.contains(.shift))
      watch.append(c.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.hush(false) }) }
    NSAccessibility.post(element: self, notification: .created); handles(); light() }
  /// The row it belongs to takes the keys for copying, duplicating and deleting.
  func light() { editor?.highlight(aside.key) }
  /// Out of the way while Shift is held, also for the pointer.
  private func hush(_ on: Bool) { let on = on && aside.shy && !used; guard ignoresMouseEvents != on else { return }; alphaValue = on ? 0 : 1; ignoresMouseEvents = on; if on { Tooltip.hide() } }
  /// What the keyboard and the mouse do anywhere in the app. A press or a key in here means it is used from now on.
  func heard(_ e: NSEvent) {
    switch e.type { case .flagsChanged: hush(e.modifierFlags.contains(.shift)); case .leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel: if e.window === self { used = true; hush(false) }; default: break } }
  /// It is about something else now, so nothing in it was used yet.
  func unused() { used = false }
  /// The button or row it was opened from shows it.
  private func mark(_ v: NSView?, _ on: Bool) { (v as? Button)?.chosen = on; (v as? SampleRow)?.glows = on; (v as? LinkRow)?.glows = on }
  /// Some effects have handles on the canvas while their settings are open.
  private func handles() { if aside.key.hasPrefix("effect ") { editor?.showKnobs() } }
  private var isStale: Bool { guard let e = editor else { return true }; if aside.stays, aside.beside?.isHiddenOrHasHiddenAncestor != false || aside.beside?.window == nil { return true }; return e.engine.map(ObjectIdentifier.init) != engine || e.browser.showing != nil || e.browser.player != nil }
  /// `top` is the left end of the upper edge.
  private func place(_ top: NSPoint, _ z: NSSize) { let r = Popup.room(host, frame), h = min(z.height, r.height), x = max(r.minX, min(top.x, r.maxX - z.width)), y = min(r.maxY - h, max(top.y - h, r.minY)); setFrame(NSRect(x: x, y: y, width: z.width, height: h), display: true); invalidateShadow() }
  private func fit() { place(home, page.wanted.big) }
  /// Something in it has another height now, without new rows.
  func grow() { page.measure(); if abs(page.wanted.big.height - frame.height) > 0.6 { fit() } }

  /// Its rows are made anew.
  func again() { page.keep { fill() }; if abs(page.wanted.big.height - frame.height) > 0.6 { fit() } }
  /// The panel was made anew: the same place gets its new rows, and without one the window goes.
  func renew(_ l: [String: Aside]) {
    guard !aside.stays else { return }; guard let a = l[aside.key], a.from != nil else { close(); return }; mark(aside.from, false); aside = a; mark(a.from, true)
    page.keep { fill() }; if abs(page.wanted.big.height - frame.height) > 0.6 { fit() } }

  override func close() {
    guard SideWindow.current === self else { super.close(); return }
    if let k = keys { NSEvent.removeMonitor(k); keys = nil }; editor?.hands.stop(); makeFirstResponder(nil); SideWindow.current = nil; watch.forEach(NotificationCenter.default.removeObserver); watch = []; if PaintWindow.current?.host === self { PaintWindow.current?.close() }
    mark(aside.from, false); let h = host, key = isKeyWindow; h?.removeChildWindow(self); super.close(); if key, NSApp.isActive { h?.makeKey() }; handles(); aside.closed() }
  override func cancelOperation(_ s: Any?) { close(); light() }
  override func keyDown(with e: NSEvent) { if e.keyCode == 53 { cancelOperation(nil) } else { super.keyDown(with: e) } }
  func hold(_ p: NSPoint?) { drag = p }
  func pull(_ p: NSPoint) { guard let d = drag else { return }; place(NSPoint(x: frame.minX + p.x - d.x, y: frame.maxY + p.y - d.y), frame.size); home = NSPoint(x: frame.minX, y: frame.maxY) }
}

/// What is in the window.
final class SidePage: NSView {
  var close: () -> Void = {}, turn: (String) -> Void = { _ in }; private(set) var wanted = NSSize(width: SideWindow.wide, height: 100); private let wide: CGFloat
  private var top = NSView(), rows: NSStackView?; private let scroll = PanelScroll(), body = Flipped()
  static let head: CGFloat = 40, edge: CGFloat = 16
  private final class Flipped: NSView { override var isFlipped: Bool { true } }
  override var isFlipped: Bool { true }
  init(_ w: CGFloat = SideWindow.wide) { wide = w; super.init(frame: .zero); scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.verticalScroller = SlimScroller(); scroll.scrollerStyle = .overlay; scroll.automaticallyAdjustsContentInsets = false; scroll.documentView = body; addSubview(scroll); setAccessibilityElement(false) }
  required init?(coder: NSCoder) { nil }

  func fill(_ title: String, _ tabs: [String], _ at: Int, _ more: Button?, _ l: [NSView]) {
    top.removeFromSuperview(); top = Flipped(frame: NSRect(x: 0, y: 0, width: wide, height: Self.head)); addSubview(top); var right = wide - 32
    func put(_ v: NSView, _ x: CGFloat, _ w: CGFloat, _ h: CGFloat) { v.frame = NSRect(x: x, y: ((Self.head - h) / 2).rounded(), width: w, height: h); top.addSubview(v) }
    put(Button("", icon: "xmark", .ghost, help: "Close (Esc)") { [weak self] in self?.close() }, right, 24, 24); if let m = more { right -= 26; put(m, right, 24, 24) }
    if tabs.count > 1 { let t = Segmented(tabs.map { .init($0) }, index: at, help: title); t.tabs = true; t.pick = { [weak self] in self?.turn(tabs[$0]) }; put(t, 8, t.intrinsicContentSize.width, 24) }
    else { let t = NSTextField(labelWithString: title); t.font = UI.font(11, .semibold); t.textColor = UI.ink; t.lineBreakMode = .byTruncatingTail; put(t, Self.edge, right - Self.edge - 8, 16) }
    rows?.removeFromSuperview(); let s = NSStackView(views: l), inner = wide - Self.edge * 2; s.orientation = .vertical; s.alignment = .centerX; s.spacing = 8; body.addSubview(s); s.translatesAutoresizingMaskIntoConstraints = false
    for v in l { v.fix(v is SideLine || v is TextPanel || v is ActionHead || v is PartPane ? wide - 2 : inner) }
    NSLayoutConstraint.activate([s.leadingAnchor.constraint(equalTo: body.leadingAnchor), s.topAnchor.constraint(equalTo: body.topAnchor, constant: 12), s.widthAnchor.constraint(equalToConstant: wide - 2)]); rows = s; measure(); needsDisplay = true }
  func measure() {
    guard let s = rows else { return }; let h = 12 + s.fittingSize.height + 16; body.frame = NSRect(x: 0, y: 0, width: wide - 2, height: h); wanted = NSSize(width: wide, height: Self.head + h + 1); lay() }
  /// Keeps the place that was scrolled to and the field that has the keyboard while the rows are made anew.
  func keep(_ f: () -> Void) {
    let y = scroll.contentView.bounds.minY, way = focus(); f(); body.scroll(NSPoint(x: 0, y: min(y, max(body.frame.height - scroll.frame.height, 0))))
    guard let way, var v: NSView = rows else { return }; for i in way { guard v.subviews.indices.contains(i) else { break }; v = v.subviews[i] }; if v !== rows, v.acceptsFirstResponder { window?.makeFirstResponder(v) } }
  private func focus() -> [Int]? {
    var v = window?.firstResponder as? NSView; if let t = v as? NSTextView, t.isFieldEditor { v = t.delegate as? NSView }; guard let rows, let f = v, f.isDescendant(of: rows) else { return nil }
    var way: [Int] = []; while let k = v, k !== rows { guard let p = k.superview, let i = p.subviews.firstIndex(of: k) else { return nil }; way.append(i); v = p }; return way.reversed() }
  override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); lay() }
  private func lay() { scroll.frame = NSRect(x: 1, y: Self.head, width: bounds.width - 2, height: max(bounds.height - Self.head - 1, 0)) }
  override func draw(_ r: NSRect) { UI.line.setFill(); NSRect(x: 1, y: Self.head - 1, width: bounds.width - 2, height: 1).fill() }
  // The top moves the window, wherever nothing else is.
  override func hitTest(_ p: NSPoint) -> NSView? { let v = super.hitTest(p); return v === top || v is NSTextField && v?.superview === top ? self : v }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  override func mouseDown(with e: NSEvent) { let p = convert(e.locationInWindow, from: nil); (window as? SideWindow)?.hold(p.y < Self.head ? e.locationInWindow : nil) }
  override func mouseDragged(with e: NSEvent) { (window as? SideWindow)?.pull(e.locationInWindow) }
  override func mouseUp(with e: NSEvent) { (window as? SideWindow)?.hold(nil) }
}

/// A line across the window between two groups of rows.
final class SideLine: NSView {
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 9) }
  override func draw(_ r: NSRect) { UI.line.setFill(); NSRect(x: 0, y: 4, width: bounds.width, height: 1).fill() }
}

/// A row of a settings window: what it is at the left, its control at the right.
final class Setting: NSStackView {
  let words: NSTextField
  /// The pointer came to this row, or left.
  var pointed: ((Bool) -> Void)? { didSet { updateTrackingAreas() } }
  override func updateTrackingAreas() { super.updateTrackingAreas(); trackingAreas.filter { $0.owner === self }.forEach(removeTrackingArea); if pointed != nil { addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeInActiveApp, .inVisibleRect], owner: self)) } }
  override func mouseEntered(with e: NSEvent) { pointed?(true) }
  override func mouseMoved(with e: NSEvent) { pointed?(true) }
  override func mouseExited(with e: NSEvent) { pointed?(false) }
  /// `wide` nil lets the control keep its own width.
  init(_ name: String, _ v: NSView, wide: CGFloat? = 104, end: NSView? = nil) {
    words = label(name, 11); super.init(frame: .zero); spacing = 4; distribution = .fill; words.lineBreakMode = .byTruncatingTail; words.setAccessibilityElement(false); words.setContentCompressionResistancePriority(.init(240), for: .horizontal); words.setContentHuggingPriority(.init(1), for: .horizontal)
    for x in [words, v] + (end.map { [$0] } ?? []) { addArrangedSubview(x) }; if let wide { v.fix(wide) } else { v.setContentHuggingPriority(.required, for: .horizontal); v.setContentCompressionResistancePriority(.required, for: .horizontal) } }
  required init?(coder: NSCoder) { nil }
  /// On or off, as two parts of which one is chosen.
  static func onOff(_ name: String, _ on: Bool?, _ help: String? = nil, wide: CGFloat = 88, _ f: @escaping (Bool) -> Void) -> Setting {
    let s = Segmented([.init(icon: "minus", help: "Off"), .init(icon: "checkmark", help: "On")], index: on.map { $0 ? 1 : 0 }, help: help ?? name); s.pick = { f($0 == 1) }; return Setting(name, s, wide: wide) }
  /// Words over the rows that follow.
  static func head(_ s: String) -> NSTextField { let t = label(s, 11, UI.ink, .semibold); t.heightAnchor.constraint(equalToConstant: 20).isActive = true; return t }
}

private extension NSView {
  /// One width of its own, also when a row that stays is put into a new window page.
  func fix(_ w: CGFloat) { if let c = constraints.first(where: { $0.firstAttribute == .width && $0.firstItem === self && $0.secondItem == nil && $0.relation == .equal && type(of: $0) == NSLayoutConstraint.self }) { c.constant = w } else { widthAnchor.constraint(equalToConstant: w).isActive = true } }
}

extension Editor {
  /// Says what `v` opens beside the panel. Asked again each time the panel is made.
  /// Escape puts away the window that opened last before it lets go of what is selected.
  func closeFloat() -> Bool {
    if let p = PairWindow.current { p.close(); return true }
    if let p = PaintWindow.current { (p.side ?? p).close(); return true }
    if let s = SideWindow.current { s.close(); return true }; if let p = Playground.current { p.close(); return true }; return false }
  func offer(_ a: Aside) { asides[a.key] = a; if wantsAside == a.key { wantsAside = nil; DispatchQueue.main.async { [weak self] in guard let self, let a = asides[a.key], a.from?.window != nil, SideWindow.current?.aside.key != a.key else { return }; SideWindow.open(a, self) } } }
  /// The panel is complete: the open window follows it.
  func settle() { SideWindow.current?.renew(asides) }
  /// A button that opens a window beside the panel.
  func opener(_ icon: String, _ help: String, _ key: String, _ title: String, more: (() -> Button)? = nil, tabs: [(name: String, rows: () -> [NSView])]) -> Button {
    var b: Button!; b = Button("", icon: icon, .ghost, help: help) { [weak self] in guard let self, let a = asides[key] else { return }; SideWindow.toggle(a, self) }; b.chosen = SideWindow.current?.aside.key == key
    var a = Aside(key, title, from: b, tabs: tabs); a.more = more; offer(a); return b }
  func opener(_ icon: String, _ help: String, _ key: String, _ title: String, more: (() -> Button)? = nil, rows: @escaping () -> [NSView]) -> Button { opener(icon, help, key, title, more: more, tabs: [(title, rows)]) }
}
