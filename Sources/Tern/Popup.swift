import AppKit

/// Floating surface for menus and pickers. One is open at a time, and a menu opened from inside it lies above it. Closes on an outside click, Escape or leaving the app.
final class Popup: NSPanel {
  /// `point`: beside the pointer, moved up or to the left as far as it takes to be seen whole.
  enum Side { case below, left, right, point }
  static private(set) var current: Popup?
  /// Keeps popups off the screen while the gallery runs its checks.
  static var silent = Driver.hidden     // windows of their own, which would show although the app's is hidden
  /// The control it opened from, on screen. A click there only closes the popup.
  var anchor: NSRect { let o = host?.frame.origin ?? .zero; return local.offsetBy(dx: o.x, dy: o.y) }
  private var local = NSRect.zero   // relative to the app window, so it stays right when that window moves
  /// Set while the screen eyedropper is active, so picking does not close the popup.
  var holding = false
  /// What a double-click on the control it was opened from does. The first click has opened it by then.
  var twice: (() -> Void)?
  /// Opened from a row of another menu.
  private(set) var isBeside = false
  private var monitor: Any?, away: NSObjectProtocol?, resized: NSObjectProtocol?, onClose: () -> Void = {}
  private(set) weak var host: NSWindow?
  /// The popup this one was opened from. It stays open, and is the current one again afterwards.
  private var under: Popup?
  override var canBecomeKey: Bool { true }
  override func selectNextKeyView(_ s: Any?) { walk(1) }
  override func selectPreviousKeyView(_ s: Any?) { walk(-1) }
  override func selectKeyView(following v: NSView) { walk(1, from: v) }
  override func selectKeyView(preceding v: NSView) { walk(-1, from: v) }

  @discardableResult static func show(_ content: NSView, from rect: NSRect, in view: NSView, side: Side = .below, focus: NSView? = nil, onClose: @escaping () -> Void = {}) -> Popup? {
    guard let w = view.window else { return nil }
    let base = current.flatMap { $0 === w ? $0 : nil }; if base == nil { closeAll() }; Tooltip.hide()
    let size = content.frame.size, p = Popup(contentRect: NSRect(origin: .zero, size: size.big), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.isReleasedWhenClosed = false; p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true; p.level = w.level; p.appearance = content.appearance ?? view.effectiveAppearance; p.host = w; p.under = base; p.onClose = onClose; p.isBeside = side == .right
    let s = Surface(frame: NSRect(origin: .zero, size: size)); content.frame.origin = .zero; content.autoresizingMask = [.width, .height]; s.addSubview(content); p.contentView = Magnifier(s); p.setAccessibilityRole(.window); p.setAccessibilitySubrole(.floatingWindow)
    p.local = view.convert(rect, to: nil); p.place(size, side)
    if !silent { w.addChildWindow(p, ordered: .above); p.makeKeyAndOrderFront(nil) }; p.makeFirstResponder(focus ?? content); p.invalidateShadow()
    p.monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak p] e in
      guard let p, !p.holding, current === p else { return e }
      if e.type == .keyDown { guard e.keyCode == 53, e.window === p, !(p.firstResponder is NSTextView) else { return e }; p.close(); return nil }
      if e.window === p { return e }
      let hit = p.anchor.contains(NSEvent.mouseLocation) && e.type == .leftMouseDown; if hit, side == .right { return nil }; p.close(); if hit, e.clickCount == 2, let t = p.twice { t(); return nil }; if !hit { while let c = current, c !== e.window { c.close() } }; return hit ? nil : e }
    p.away = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak p] _ in if p?.holding == false { p?.close() } }
    p.resized = NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: w, queue: .main) { [weak p] _ in p?.close() }
    current = p; NSAccessibility.post(element: p, notification: .created); return p
  }
  /// Closes a popup and everything opened from it, down to the last one.
  static func closeAll() { while let p = current { p.close() } }
  /// Where popups may be: inside the app window, below its top bar, and on the screen.
  private var room: NSRect { Popup.room(host, anchor) }
  static func room(_ host: NSWindow?, _ anchor: NSRect) -> NSRect {
    let screen = (NSScreen.screens.first { $0.frame.intersects(anchor) } ?? NSScreen.main)?.visibleFrame ?? anchor
    // A menu of a floating window belongs to the app window that one floats over.
    guard var h = host else { return screen }; while let up = h.parent ?? (silent && h is NSPanel ? Desk.front?.window : nil), up !== h { h = up }     // in hidden test runs no window is attached to another
    var r = h.frame.insetBy(dx: 8, dy: 8); r.size.height -= 48 * UI.scale; let q = r.intersection(screen); return q.isEmpty ? r : q
  }
  /// Another size with the upper left corner where it is.
  func resize(_ small: NSSize) { let z = small.big; setFrame(NSRect(origin: NSPoint(x: frame.minX, y: frame.maxY - z.height), size: z), display: false); setFrame(NSRect(origin: inside(frame.origin), size: z), display: true); invalidateShadow() }
  func inside(_ o: NSPoint) -> NSPoint { let r = room; return NSPoint(x: max(r.minX, min(o.x, r.maxX - frame.width)), y: min(r.maxY - frame.height, max(o.y, r.minY))) }
  private func place(_ whole: NSSize, _ side: Side) {
    let r = room, k = UI.scale; var o: NSPoint, size = whole.big; let menu = stage?.subviews.first as? MenuList
    switch side {
    case .below:
      // A list too long for either side takes the roomier one and scrolls, so it never covers its control or leaves the window.
      let under = anchor.minY - 4 - r.minY, over = r.maxY - anchor.maxY - 4
      if let menu, size.height > max(under, over) { size.height = menu.cut(max(under, over, 120) / k) * k }
      o = NSPoint(x: anchor.minX, y: anchor.minY - 4 - size.height); if o.y < r.minY, anchor.maxY + 4 + size.height <= r.maxY { o.y = anchor.maxY + 4 }
    case .point: if let menu, size.height > r.height { size.height = menu.cut(r.height / k) * k }; o = NSPoint(x: anchor.maxX + size.width > r.maxX ? anchor.minX - size.width : anchor.maxX, y: anchor.minY - size.height)
    case .left: o = NSPoint(x: anchor.minX - 20 - size.width, y: anchor.maxY - size.height); if o.x < r.minX { o.x = anchor.maxX + 12 }
    case .right: if let menu, size.height > r.height { size.height = menu.cut(r.height / k) * k }; o = NSPoint(x: anchor.maxX + 2, y: anchor.maxY + 5 - size.height); if o.x + size.width > r.maxX { o.x = anchor.minX - 2 - size.width } }
    setFrame(NSRect(origin: o, size: size), display: false); setFrame(NSRect(origin: inside(o), size: size), display: true); if size != whole.big { menu?.showHot() }
  }
  private func lies(on p: Popup) -> Bool { under === p || under?.lies(on: p) == true }
  override func close() {
    if let c = Popup.current, c !== self, c.lies(on: self) { c.close(); close(); return }
    guard Popup.current === self else { super.close(); return }
    makeFirstResponder(nil); Popup.current = under; under = nil   // commits any text still being typed
    if let m = monitor { NSEvent.removeMonitor(m) }; monitor = nil; if let a = away { NotificationCenter.default.removeObserver(a) }; away = nil; if let r = resized { NotificationCenter.default.removeObserver(r) }; resized = nil
    let h = host; h?.removeChildWindow(self); super.close(); if NSApp.isActive { h?.makeKey() }
    let done = onClose; onClose = {}; done()
  }
}

/// A picker with a title. Drag the title to move it; it always stays inside the app window.
final class TitledPanel: NSView {
  private var from: NSPoint?
  override func isAccessibilityElement() -> Bool { true }
  override func accessibilityRole() -> NSAccessibility.Role? { .group }
  override var isFlipped: Bool { true }
  init(_ title: String, _ body: NSView) {
    let top: CGFloat = 40; super.init(frame: NSRect(x: 0, y: 0, width: body.frame.width, height: body.frame.height + top)); setAccessibilityLabel(title)
    let t = NSTextField(labelWithString: title); t.font = UI.font(11, .semibold); t.textColor = UI.ink; t.frame = NSRect(x: 14, y: 12, width: frame.width - 60, height: 16); addSubview(t)
    let x = Button("", icon: "xmark", .ghost, size: .compact, help: "Close (Esc)") { Popup.current?.close() }; x.frame = NSRect(x: frame.width - 32, y: 8, width: 24, height: 24); addSubview(x)
    body.frame.origin = NSPoint(x: 0, y: top); addSubview(body)
  }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) { UI.line.setFill(); NSRect(x: 1, y: 39, width: bounds.width - 2, height: 1).fill() }
  override func hitTest(_ p: NSPoint) -> NSView? { let v = super.hitTest(p); return v is NSTextField && (v?.superview === self) ? self : v }
  override func mouseDown(with e: NSEvent) { let p = convert(e.locationInWindow, from: nil); from = p.y < 40 ? e.locationInWindow : nil }
  override func mouseDragged(with e: NSEvent) {
    guard let f = from, let w = window as? Popup else { return }
    w.setFrameOrigin(w.inside(NSPoint(x: w.frame.minX + e.locationInWindow.x - f.x, y: w.frame.minY + e.locationInWindow.y - f.y)))
  }
  override func mouseUp(with e: NSEvent) { from = nil }
}

/// The ground of everything that floats: dark under a menu, the color of the panels under anything else.
final class Surface: NSView {
  override var isFlipped: Bool { true }
  /// Fills its place to the edges, without corners and a line around it.
  var flat = false { didSet { if flat != oldValue { needsDisplay = true } } }
  override func draw(_ r: NSRect) {
    if flat { UI.popover.setFill(); bounds.fill(); return }
    let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: UI.big, yRadius: UI.big), menu = subviews.contains { ($0 as? MenuList)?.isDark == true }
    (menu ? UI.menu : UI.popover).setFill(); p.fill(); (menu ? UI.menuEdge : UI.popoverEdge).setStroke(); p.stroke()
  }
}

/// One line of a dropdown, split button or context menu.
struct MenuEntry {
  enum Kind { case item, separator, header }
  var kind = Kind.item, title = "", icon: String?, shortcut = "", checked = false, enabled = true, destructive = false, swatch: NSColor?, face: String?, star = false, starred: ((Bool) -> Void)?, help: String?, more: [MenuEntry] = [], run: () -> Void = {}
  /// Shows a cross at the end. Pressing it takes the entry away and hands over what is left, or nil when the list should stay as it is.
  var closes: (() -> [MenuEntry]?)?
  /// Shows on the canvas what choosing it would do, when the pointer or the arrow keys rest on it. `MenuRows.untry` takes it back.
  var tries: (() -> Void)?
  /// A drawing at the end of the row, such as the stroke of a brush. The row is a little higher then. `Self.artSize` is the room it has.
  var mark: String?     // a sign at the end of the row
  var art: CGPath?; static let artSize = CGSize(width: 104, height: 24)
  /// Looks up `more` when the list beside it opens, for a list that takes a while to find.
  var later: (() -> [MenuEntry])?
  /// Runs on Delete while the list is open: it takes something away from where the list was opened.
  var erases = false
  init(_ title: String, icon: String? = nil, shortcut: String = "", checked: Bool = false, enabled: Bool = true, destructive: Bool = false, run: @escaping () -> Void = {}) {
    self.title = title; self.icon = icon; self.shortcut = KeyMap.label(shortcut); self.checked = checked; self.enabled = enabled; self.destructive = destructive; self.run = run }
  private init(kind: Kind, _ title: String) { self.kind = kind; self.title = title }
  static let separator = MenuEntry(kind: .separator, "")
  static func header(_ t: String) -> MenuEntry { MenuEntry(kind: .header, t) }
  var usable: Bool { kind == .item && enabled }
  var height: CGFloat { kind == .separator ? 17 : art == nil ? 24 : 32 }
}

/// Filters over a long list: their names, what each lets through (nil is everything, in its groups), and who hears about a choice.
struct MenuSieve { let names: [String]; var now: Int; let lets: [((String) -> Bool)?], pick: (Int) -> Void }

/// The list inside every menu. Arrows, Home, End, Return, Escape and type to select, or a search box for long lists.
final class MenuList: NSView, NSTextFieldDelegate {
  let rows = MenuRows(), input: NSTextField?; private var all: [MenuEntry]
  /// Other entries in the open list. What was typed goes on counting.
  func renew(_ l: [MenuEntry]) { all = l; if let f = input { filter(f.stringValue) } else { rows.entries = l } }
  /// Menus are dark. A list to search in is a small window of its own and looks like the panels.
  var isDark: Bool { input == nil }
  private let scroll = PanelScroll()
  override var isFlipped: Bool { true }
  private var sieve: MenuSieve?
  init(_ entries: [MenuEntry], search: Bool = false, minWidth: CGFloat = 160, maxHeight: CGFloat? = nil, sieve: MenuSieve? = nil) {
    self.sieve = search ? sieve : nil; all = entries; input = search ? NSTextField() : nil; super.init(frame: .zero); let maxHeight = maxHeight ?? (search ? 440 : 720)
    if !search { appearance = NSAppearance(named: .darkAqua) }; rows.dark = !search
    rows.entries = entries; rows.hot = entries.firstIndex { $0.checked && $0.usable }
    let w = min(max(minWidth, rows.wanted), 340), h = cut(maxHeight)
    frame = NSRect(x: 0, y: 0, width: w, height: h)
    scroll.frame = NSRect(x: 1, y: top, width: w - 2, height: h - top - 1); scroll.autoresizingMask = [.width, .height]; scroll.drawsBackground = false; scroll.hasVerticalScroller = h < top + rows.total; scroll.verticalScroller = SlimScroller(); scroll.scrollerStyle = .overlay; scroll.automaticallyAdjustsContentInsets = false
    rows.frame = NSRect(x: 0, y: 0, width: w - 2, height: rows.total); rows.autoresizingMask = [.width]; scroll.documentView = rows; addSubview(scroll)
    if let f = input {
      f.isBordered = false; f.drawsBackground = false; f.focusRingType = .none; f.font = UI.font(11); f.textColor = UI.ink; f.delegate = self; f.cell?.isScrollable = true; f.cell?.wraps = false
      f.placeholderAttributedString = NSAttributedString(string: "Search", attributes: [.font: UI.font(11), .foregroundColor: UI.dim]); f.setAccessibilityLabel("Search"); f.cell?.setAccessibilityLabel("Search")
      f.frame = NSRect(x: 34, y: 12, width: w - 46, height: 16); f.autoresizingMask = [.width]; addSubview(f)
    }
    if let s = self.sieve { let d = Dropdown(help: "Filter fonts"); d.items = s.names; d.index = s.now; d.translatesAutoresizingMaskIntoConstraints = true; d.frame = NSRect(x: 8, y: 48, width: w - 16, height: UI.height); d.autoresizingMask = [.width]; addSubview(d)
      d.pick = { [weak self] k in guard let self else { return }; self.sieve?.now = k; s.pick(k); filter(input?.stringValue ?? "") }; if s.now != 0 { filter("") } }
    showHot()
  }
  required init?(coder: NSCoder) { nil }
  private var top: CGFloat { input == nil ? 0 : sieve == nil ? 41 : 81 }
  /// The height for so much room. A longer list ends halfway through a row, which shows that it goes on.
  func cut(_ most: CGFloat) -> CGFloat { top + rows.total <= most ? top + rows.total : top + rows.half(most - top) }
  override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); if s.height < top + rows.total { scroll.hasVerticalScroller = true } }
  func showHot() { if let h = rows.hot { rows.scrollToVisible(rows.rect(h).insetBy(dx: 0, dy: -6)) } }
  override func draw(_ r: NSRect) {
    guard input != nil else { return }
    if let m = UI.symbol("magnifyingglass", 11, UI.dim) { m.paint(in: NSRect(x: 12, y: 8, width: 24, height: 24)) }
    UI.line.setFill(); for y in stride(from: CGFloat(40), to: top, by: 40) { NSRect(x: 1, y: y, width: bounds.width - 2, height: 1).fill() }
  }
  func filter(_ q: String) {
    let t = q.trimmingCharacters(in: .whitespaces)
    var once = Set<String>(), lets = sieve.flatMap { $0.lets[$0.now] }; rows.entries = t.isEmpty && lets == nil ? all : all.filter { $0.kind == .item && (t.isEmpty || $0.title.localizedStandardContains(t)) && lets?($0.title) != false && ($0.face == nil || once.insert($0.title).inserted) }
    rows.hot = t.isEmpty ? rows.entries.firstIndex { $0.checked && $0.usable } : rows.entries.firstIndex { $0.usable }
    rows.frame.size.height = max(rows.total, scroll.contentSize.height); rows.scroll(.zero); showHot()
  }
  func controlTextDidChange(_ n: Notification) { filter(input?.stringValue ?? "") }
  func control(_ c: NSControl, textView t: NSTextView, doCommandBy s: Selector) -> Bool {
    switch s {
    case #selector(moveUp(_:)): rows.step(-1)
    case #selector(moveDown(_:)): rows.step(1)
    case #selector(insertNewline(_:)): rows.choose(rows.hot)
    case #selector(cancelOperation(_:)): Popup.current?.close()
    default: return false }
    return true
  }
  /// Press, drag and release in one movement.
  func track(_ p: NSPoint, release: Bool) {
    guard let w = window else { return }
    let q = rows.convert(w.convertPoint(fromScreen: p), from: nil), i = scroll.frame.contains(convert(w.convertPoint(fromScreen: p), from: nil)) ? rows.row(at: q) : nil
    if rows.hot != i { rows.hot = i; rows.rest() }; if release, let i { rows.choose(i) }
  }
  @discardableResult static func show(_ entries: [MenuEntry], from rect: NSRect, in view: NSView, search: Bool = false, sieve: MenuSieve? = nil, side: Popup.Side = .below, onClose: @escaping () -> Void = {}) -> MenuList? {
    let m = MenuList(entries, search: search, minWidth: max(160, rect.width), sieve: sieve); return Popup.show(m, from: rect, in: view, side: side, focus: m.input ?? m.rows, onClose: onClose) == nil ? nil : m }
}

final class MenuRows: NSView {
  var entries: [MenuEntry] = [] { didSet { measure(); needsDisplay = true } }
  var hot: Int? { didSet { if hot != oldValue { needsDisplay = true } } }
  var dark = true
  /// Takes back what a row showed on the canvas. Whoever opened the list also calls it when the list closes.
  var untry: (() -> Void)?; private var tried = false, turn = 0
  /// A moment on a row, so that moving over a long list doesn't redraw the canvas for each.
  func rest() {
    guard untry != nil else { return }; turn += 1; let t = turn
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in guard let self, turn == t, let w = window, Popup.current === w else { return }
      if let i = hot, entries.indices.contains(i), let f = entries[i].tries { tried = true; f() } else if tried { tried = false; untry?() } } }
  /// The row whose own menu is open beside it.
  private weak var beside: Popup?; private var opened: Int?
  private var tops: [CGFloat] = [], typed = "", typedAt = Date.distantPast, iconed = false, marked = false
  private(set) var total: CGFloat = 0, wanted: CGFloat = 0
  override var isFlipped: Bool { true }
  /// Off for a list beside something that is being typed in, which keeps the keyboard.
  var grabs = true
  override var acceptsFirstResponder: Bool { grabs }
  private func measure() {
    var y: CGFloat = 8; tops = entries.map { let t = y; y += $0.height; return t }; total = (entries.isEmpty ? 32 : y) + 8
    iconed = entries.contains { $0.icon != nil || $0.swatch != nil }; marked = entries.contains { $0.checked }
    // Width from character counts first, so a very long list only measures its longest titles.
    let long = entries.sorted { $0.title.count + $0.shortcut.count > $1.title.count + $1.shortcut.count }.prefix(12)
    func wide(_ t: String) -> CGFloat { NSAttributedString(string: t, attributes: [.font: UI.font(11)]).size().width }
    func room(_ e: MenuEntry) -> CGFloat {
      var w = wide(e.title); if !e.more.isEmpty { w += 24 }; if e.closes != nil { w += 24 }; if e.art != nil { w += MenuEntry.artSize.width + 12 }; if e.mark != nil { w += 28 }
      if !e.shortcut.isEmpty { w += 24 + wide(e.shortcut) }; return w }
    wanted = ceil(long.map(room).max() ?? 0) + lead + 18
  }
  private var lead: CGFloat { 16 + (marked ? 16 : 0) + (iconed ? 24 : 0) }
  func rect(_ i: Int) -> NSRect { NSRect(x: 7, y: tops[i], width: bounds.width - 14, height: entries[i].height) }
  func half(_ h: CGFloat) -> CGFloat { entries.indices.last { entries[$0].kind == .item && tops[$0] + 12 <= h }.map { tops[$0] + 12 } ?? h }
  func row(at p: NSPoint) -> Int? { guard p.x >= 0, p.x <= bounds.width else { return nil }; return entries.indices.first { p.y >= tops[$0] && p.y < tops[$0] + entries[$0].height && entries[$0].usable } }
  override func draw(_ r: NSRect) {
    let cut = NSMutableParagraphStyle(); cut.lineBreakMode = .byTruncatingTail
    if entries.isEmpty { NSAttributedString(string: "No matches", attributes: [.font: UI.font(11), .foregroundColor: UI.dim]).draw(at: NSPoint(x: 15, y: 13)); return }
    for (i, e) in entries.enumerated() {
      let q = rect(i); guard q.intersects(r) else { continue }
      if e.kind == .separator { (dark ? UI.menuLine : UI.line).setFill(); NSRect(x: dark ? 7 : 0, y: q.midY.rounded(.down), width: bounds.width - (dark ? 14 : 0), height: 1).fill(); continue }
      if e.kind == .header { NSAttributedString(string: e.title, attributes: [.font: UI.font(11), .foregroundColor: UI.dim, .paragraphStyle: cut]).draw(in: NSRect(x: 15, y: q.minY + 5, width: bounds.width - 30, height: 15)); continue }
      if i == hot { (dark ? UI.menuHot : UI.raised).setFill(); NSBezierPath(roundedRect: q, xRadius: 5, yRadius: 5).fill() }
      // On the blue row everything is white.
      let lit = dark && i == hot, ink = !e.enabled ? UI.faint : lit ? UI.onAccent : UI.ink, quiet = !e.enabled ? UI.faint : lit ? UI.onAccent : UI.dim; var x: CGFloat = 15
      if marked { if e.checked { UI.symbol("checkmark", 10, ink)?.paint(in: NSRect(x: 7, y: q.minY, width: 24, height: q.height)) }; x += 16 }
      if iconed { if let n = e.icon { UI.symbol(n, 12, ink)?.paint(in: NSRect(x: x - 4, y: q.minY, width: 24, height: q.height)) } else if let c = e.swatch { let b = NSRect(x: x, y: q.midY - 7, width: 14, height: 14), o = NSBezierPath(roundedRect: b.insetBy(dx: 0.5, dy: 0.5), xRadius: 3.5, yRadius: 3.5); Checker.draw(under: c, o, b); c.setFill(); o.fill(); UI.lineHover.setStroke(); o.stroke() }; x += 24 }
      var right = bounds.width - 15
      if e.starred != nil { if e.star || i == hot { UI.symbol(e.star ? "star.fill" : "star", 10, e.star ? UI.accent : UI.dim)?.paint(in: starred(i)) }; right -= 20 }
      if e.closes != nil { if i == hot { UI.symbol("xmark", 9, ink)?.paint(in: starred(i)) }; right -= 20 }
      if !e.more.isEmpty { UI.symbol("chevron.right", 9, ink)?.paint(in: NSRect(x: bounds.width - 31, y: q.minY, width: 24, height: q.height)); right -= 20 }
      if let m = e.mark { UI.symbol(m, 11, quiet)?.paint(in: NSRect(x: right - 16, y: q.minY, width: 20, height: q.height)); right -= 28 }
      if !e.shortcut.isEmpty { let s = NSAttributedString(string: e.shortcut, attributes: [.font: UI.font(11), .foregroundColor: quiet]), z = s.size(); right -= z.width; s.draw(at: NSPoint(x: right, y: q.minY + (q.height - z.height) / 2)); right -= 16 }
      if let a = e.art, let c = NSGraphicsContext.current?.cgContext { let z = MenuEntry.artSize; right -= z.width - 4; c.saveGState(); c.translateBy(x: right, y: q.midY - z.height / 2); c.addPath(a); c.setFillColor(ink.cgColor); c.fillPath(); c.restoreGState(); right -= 16 }
      let font = e.face.map { FontList.face($0, e.checked) } ?? UI.font(11)
      if e.face != nil { let s = NSAttributedString(string: e.title, attributes: [.font: font, .foregroundColor: ink]), l = CTLineCreateWithAttributedString(s), c = NSGraphicsContext.current!.cgContext; c.saveGState(); c.clip(to: CGRect(x: x, y: q.minY, width: max(0, right - x), height: q.height)); c.textMatrix = CGAffineTransform(scaleX: 1, y: -1); c.textPosition = CGPoint(x: x, y: q.midY + 4.5); CTLineDraw(l, c); c.restoreGState(); continue }
      NSAttributedString(string: e.title, attributes: [.font: font, .foregroundColor: ink, .paragraphStyle: cut]).draw(in: NSRect(x: x, y: q.minY + (q.height - 14) / 2, width: max(0, right - x), height: 15))
    }
  }
  override func updateTrackingAreas() { trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)); super.updateTrackingAreas() }
  override func mouseMoved(with e: NSEvent) { let was = hot; hot = row(at: convert(e.locationInWindow, from: nil)); if hot != was { rest(); follow(); if let i = hot, let h = entries[i].help { helped = true; Tooltip.schedule(h, for: rect(i), in: self) } else if helped { helped = false; Tooltip.hide() } } }
  override func mouseExited(with e: NSEvent) { if beside == nil { if hot != nil { hot = nil; rest() } }; if helped { helped = false; Tooltip.hide() } }
  private var helped = false
  // Only a click that began in the menu picks a row, never the end of the click that opened it.
  private var pressed = false
  override func mouseDown(with e: NSEvent) { pressed = true }
  override func mouseUp(with e: NSEvent) {
    guard pressed else { return }; pressed = false
    let p = convert(e.locationInWindow, from: nil), i = row(at: p); if let i, let f = entries[i].starred, starred(i).insetBy(dx: -3, dy: 0).contains(p) { entries[i].star.toggle(); f(entries[i].star); return }
    if let i, let f = entries[i].closes, starred(i).insetBy(dx: -3, dy: 0).contains(p) { shut(f); return }; choose(i) }
  func shut(_ f: () -> [MenuEntry]?) { let list = enclosingScrollView?.superview as? MenuList; if let l = f(), window != nil { list?.renew(l) } }
  /// Where the star of a row is.
  private func starred(_ i: Int) -> NSRect { let q = rect(i); return NSRect(x: q.maxX - 24, y: q.minY, width: 18, height: q.height) }
  func choose(_ i: Int?) { guard let i, entries.indices.contains(i), entries[i].usable else { return }; if !entries[i].more.isEmpty { show(i, first: true); return }
    let run = entries[i].run, inner = (window as? Popup)?.isBeside == true; if helped { Tooltip.hide() }; if let p = Popup.current, p === window { p.close() }
    // The menus this one was opened from go with it.
    if inner { while let p = Popup.current { let more = p.isBeside; p.close(); if !more { break } } }; run() }
  /// Rests on a row for a moment: its own menu opens, and one of another row closes.
  private func follow() {
    let i = hot; if i == opened, i != nil { return }; guard opened != nil || i.map({ entries.indices.contains($0) && !entries[$0].more.isEmpty }) == true else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in guard let self, self.hot == i, self.window?.isVisible == true else { return }; self.shut(); if let i, self.entries.indices.contains(i), !self.entries[i].more.isEmpty { self.show(i, first: false) } } }
  private func shut() { opened = nil; if let p = beside { beside = nil; p.close() } }
  private func show(_ i: Int, first: Bool) {
    if opened == i, beside != nil { return }; shut(); guard entries.indices.contains(i), entries[i].enabled, Popup.current === window || window == nil else { return }; hot = i; let m = MenuList(entries[i].later?() ?? entries[i].more, minWidth: 160)
    if first { m.rows.hot = nil; m.rows.step(1) }; opened = i; beside = Popup.show(m, from: rect(i), in: self, side: .right, focus: m.rows) { [weak self] in self?.opened = nil }; if beside == nil { opened = nil } }
  func step(_ d: Int) {
    let ok = entries.indices.filter { entries[$0].usable }; guard !ok.isEmpty else { return }
    let at = hot.flatMap { h in ok.firstIndex(of: h) }
    hot = at.map { ok[($0 + d + ok.count) % ok.count] } ?? (d > 0 ? ok.first : ok.last); rest(); if let h = hot { scrollToVisible(rect(h).insetBy(dx: 0, dy: -6)); Spoken.say(entries[h].title, self) }
  }
  override func keyDown(with e: NSEvent) {
    switch e.keyCode {
    case 125: step(1)
    case 126: step(-1)
    case 115: hot = nil; step(1)
    case 119: hot = nil; step(-1)
    case 36, 49, 76: choose(hot)
    case 124 where hot.map { !entries[$0].more.isEmpty } == true: choose(hot)
    case 123 where (window as? Popup)?.isBeside == true: Popup.current?.close()
    case 53, 48: Popup.current?.close()
    case 51 where entries.contains(where: { $0.erases && $0.usable }), 117 where entries.contains(where: { $0.erases && $0.usable }): choose(entries.firstIndex { $0.erases && $0.usable })
    default:
      guard let t = e.characters, let u = t.unicodeScalars.first, u.value > 32, u.value < 0xF700, !e.modifierFlags.contains(.command) else { super.keyDown(with: e); return }
      typed = Date().timeIntervalSince(typedAt) < 0.8 ? typed + t : t; typedAt = Date()
      if let i = entries.indices.first(where: { entries[$0].usable && entries[$0].title.range(of: typed, options: [.caseInsensitive, .anchored, .diacriticInsensitive]) != nil }) { hot = i; rest(); scrollToVisible(rect(i).insetBy(dx: 0, dy: -6)) }
    }
  }
  override func isAccessibilityElement() -> Bool { true }
  override func accessibilityRole() -> NSAccessibility.Role? { .menu }
  override func accessibilityChildren() -> [Any]? {
    kept(entries.indices.filter { entries[$0].kind == .item }.map { i in let e = entries[i]; return Part(self, .menuItem, e.title, value: e.checked ? "Selected" : nil, on: e.enabled, { [weak self] in self.map { $0.entries.indices.contains(i) ? $0.rect(i) : .zero } ?? .zero }) { [weak self] in self?.choose(i) } }) }
  override func accessibilityLabel() -> String? { "Menu" }
  override func accessibilityHitTest(_ p: NSPoint) -> Any? { part(at: p) }
}

/// Right-click menus in the same style. Call from `rightMouseDown` or `menu(for:)`.
enum ContextMenu {
  @discardableResult static func show(_ entries: [MenuEntry], at e: NSEvent, in v: NSView) -> MenuList? { let p = v.convert(e.locationInWindow, from: nil); return MenuList.show(entries, from: NSRect(x: p.x, y: p.y, width: 1, height: 1), in: v, side: .point) }
}

private var partsKey: UInt8 = 0
extension NSView {
  /// Holds the parts it tells about. Nobody else does, and one that is gone when a screen reader comes back to it is left out. The same thing stays the same part.
  func kept(_ l: [Part]) -> [Part] {
    var old: [Part: Part] = [:]; for p in objc_getAssociatedObject(self, &partsKey) as? [Part] ?? [] { old[p] = p }
    let out = l.map { n -> Part in guard let p = old.removeValue(forKey: n) else { return n }; p.take(n); return p }; objc_setAssociatedObject(self, &partsKey, out, .OBJC_ASSOCIATION_RETAIN); return out }
  /// The part under a point of the screen, or the view itself. `accessibilityHitTest` of a view with parts.
  func part(at p: NSPoint) -> Any? { accessibilityChildren()?.first { ($0 as? Part)?.accessibilityFrame().contains(p) == true } ?? self }
}

/// Accessibility element for one part of a control that draws several.
final class Part: NSAccessibilityElement {
  // Made anew each time they are asked for, so two for the same thing have to count as one.
  override func isEqual(_ o: Any?) -> Bool { guard let p = o as? Part, let v = view, v === p.view else { return false }; return accessibilityLabel() == p.accessibilityLabel() && accessibilityRole() == p.accessibilityRole() && rect() == p.rect() }
  override var hash: Int { (accessibilityLabel() ?? "").hashValue }
  private weak var view: NSView?; private var rect: () -> NSRect, press: () -> Void, menu: (() -> Void)?, on: Bool
  init(_ v: NSView, _ role: NSAccessibility.Role, _ label: String, value: Any? = nil, on: Bool = true, _ rect: @escaping () -> NSRect, menu: (() -> Void)? = nil, press: @escaping () -> Void) {
    view = v; self.rect = rect; self.press = press; self.menu = menu; self.on = on; super.init(); setAccessibilityRole(role); setAccessibilityLabel(label); setAccessibilityTitle(label); setAccessibilityParent(v); setAccessibilityValue(value); setAccessibilityEnabled(on) }
  /// Another one for the same thing: what it says and does now.
  fileprivate func take(_ p: Part) { rect = p.rect; press = p.press; menu = p.menu; on = p.on; setAccessibilityValue(p.accessibilityValue()); setAccessibilityEnabled(p.on) }
  override func accessibilityFrame() -> NSRect { guard let v = view, let w = v.window else { return .zero }; return w.convertToScreen(v.convert(rect(), to: nil)) }
  override func accessibilityPerformPress() -> Bool { guard on, accessibilityRole() != .staticText else { return false }; press(); return true }
  override func accessibilityPerformShowMenu() -> Bool { guard let menu else { return false }; menu(); return true }
  override func isAccessibilitySelectorAllowed(_ s: Selector) -> Bool { s == #selector(accessibilityPerformShowMenu) ? menu != nil : s == #selector(accessibilityPerformPress) ? on && accessibilityRole() != .staticText : super.isAccessibilitySelectorAllowed(s) }
  override func accessibilityWindow() -> Any? { view?.window }
  override func accessibilityTopLevelUIElement() -> Any? { view?.window }
}

extension NSImage {
  /// Draws centred in `r` at its own size, on whole points.
  func paint(in r: NSRect, alpha: CGFloat = 1) { draw(in: NSRect(x: (r.midX - size.width / 2).rounded(), y: ((r.midY - size.height / 2) * 2).rounded() / 2, width: size.width, height: size.height), from: .zero, operation: .sourceOver, fraction: alpha, respectFlipped: true, hints: nil) }
}
