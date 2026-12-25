import AppKit
import FigCodec

/// One piece of work after another beside the main thread, with a stack that is deep enough for any design.
final class Bench {
  private let wait = NSCondition(); private var jobs: [() -> Void] = [], over = false
  init() { let t = Thread { [self] in while let f = next() { autoreleasepool { f() } } }; t.stackSize = 16 << 20; t.qualityOfService = .userInitiated; t.start() }
  private func next() -> (() -> Void)? { wait.lock(); defer { wait.unlock() }; while jobs.isEmpty, !over { wait.wait() }; return over ? nil : jobs.removeFirst() }
  func add(_ f: @escaping () -> Void) { wait.lock(); jobs.append(f); wait.signal(); wait.unlock() }
  /// Whether something newer waits.
  var isBehind: Bool { wait.lock(); defer { wait.unlock() }; return over || !jobs.isEmpty }
  var isOver: Bool { wait.lock(); defer { wait.unlock() }; return over }
  func stop() { wait.lock(); over = true; jobs = []; wait.broadcast(); wait.unlock() }
}

/// The window in which a component is tried out: how it looks at the left, everything that can be chosen at the right. Nothing in it changes the design.
final class Playground: NSPanel {
  static private(set) var current: Playground?
  static let title = "Explore component behavior", side: CGFloat = 240, head: CGFloat = 40
  /// Everything the window shows, read in one go.
  private struct Look { var parts: [Tryout.Part] = [], choices: [Tryout.Choice] = [], names: [Int: String] = [:], homes: [Int: Int] = [:], changes: [Tryout.Change] = [], wrong: String? }
  private weak var editor: Editor?; private weak var host: NSWindow?; private let engine: ObjectIdentifier, inspects: Bool, trial: Tryout, bench = Bench(), page = Board(), photo = Photo(), scroll = PanelScroll(), body = Flipped(); private var look = Look(), rows: NSStackView?, watch: [NSObjectProtocol] = [], drag: NSPoint?
  /// What the last turn took, for the test driver.
  private(set) var slowest = 0.0, turns = 0, filling = 0.0
  override var canBecomeKey: Bool { true }
  override func selectNextKeyView(_ s: Any?) { walk(1) }
  override func selectPreviousKeyView(_ s: Any?) { walk(-1) }
  override func selectKeyView(following v: NSView) { walk(1, from: v) }
  override func selectKeyView(preceding v: NSView) { walk(-1, from: v) }

  /// Whether a layer can be tried out: an instance whose component is here, a component or a set.
  static func fits(_ n: Node, _ g: Engine) -> Bool { switch n.p.type { case "INSTANCE": return g.sync { g.scene.component(of: n) } != nil; case "SYMBOL": return true; case "FRAME": return g.sync { g.scene.isVariantSet(n) }; default: return false } }
  /// `inserts`: with a button that puts what was tried on the page.
  static func open(_ n: Node, _ e: Editor, inserts: Bool = false) {
    guard let g = e.engine else { return }; current?.close(); SideWindow.current?.close(); PaintWindow.current?.close(); Popup.closeAll(); Tooltip.hide()
    do { let t = try g.sync { try Tryout(g.scene, g.archive, n) }, w = Playground(t, e, g, inserts); current = w; w.show() } catch { e.say(error as? Refusal ?? Refusal("This component can’t be opened here")) } }

  private init(_ t: Tryout, _ e: Editor, _ g: Engine, _ inserts: Bool) {
    trial = t; editor = e; host = e.window; engine = ObjectIdentifier(g); inspects = !inserts; let room = Popup.room(e.window, e.window.frame), size = NSSize(width: min(760, room.width / UI.scale), height: min(480, room.height / UI.scale))
    super.init(contentRect: NSRect(origin: .zero, size: size.big), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    isReleasedWhenClosed = false; isOpaque = false; backgroundColor = .clear; hasShadow = true; level = e.window.level; hidesOnDeactivate = false; title = t.name; setAccessibilityRole(.window); setAccessibilitySubrole(.floatingWindow); setAccessibilityLabel(t.name + ", " + Self.title)
    let s = Surface(frame: NSRect(origin: .zero, size: size)); page.frame = s.bounds; s.addSubview(page); contentView = Magnifier(s); let foot: CGFloat = inserts ? 56 : 0, wide = size.width - Self.side
    let name = NSTextField(labelWithString: t.name); name.font = UI.font(11, .semibold); name.textColor = UI.ink; name.lineBreakMode = .byTruncatingTail; name.toolTip = t.name; name.frame = NSRect(x: 16, y: 12, width: size.width - 72, height: 16); page.addSubview(name)
    let x = Button("", icon: "xmark", .ghost, help: "Close (Esc)") { [weak self] in self?.close() }; x.frame = NSRect(x: size.width - 32, y: 8, width: 24, height: 24)
    photo.frame = NSRect(x: 1, y: Self.head, width: wide - 1, height: size.height - Self.head - 1); photo.back = t.background.map { NSColor(srgbRed: $0[0], green: $0[1], blue: $0[2], alpha: 1) }; photo.setAccessibilityLabel("Preview of " + t.name); page.addSubview(photo); page.at = wide
    scroll.frame = NSRect(x: wide + 1, y: Self.head, width: Self.side - 2, height: size.height - Self.head - foot - 1); scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.verticalScroller = SlimScroller(); scroll.scrollerStyle = .overlay; scroll.automaticallyAdjustsContentInsets = false; scroll.documentView = body; page.addSubview(scroll)
    if inserts { let b = Button("Insert instance", .primary, help: "Put it on the page as it is here") { [weak self] in self?.insert() }; b.frame = NSRect(x: wide + 16, y: size.height - 44, width: Self.side - 32, height: 28); page.addSubview(b); page.foot = size.height - foot }
    page.addSubview(x); let c = NotificationCenter.default
    watch = [c.addObserver(forName: NSWindow.didResizeNotification, object: e.window, queue: .main) { [weak self] _ in if let self { place(frame.origin) } },
      // Another file, the start page and the player take the place of the design, and this goes with it.
      c.addObserver(forName: NSWindow.didUpdateNotification, object: e.window, queue: .main) { [weak self] _ in guard let self, isStale else { return }; DispatchQueue.main.async { [weak self] in self?.close() } }] }
  private var isStale: Bool { guard let e = editor else { return true }; return e.engine.map(ObjectIdentifier.init) != engine || e.browser.showing != nil || e.browser.player != nil || inspects && !e.handover.inspecting }
  private func show() {
    guard let w = host else { return }; let r = (editor?.canvas).map { w.convertToScreen($0.convert($0.visibleRect, to: nil)) } ?? w.frame; place(NSPoint(x: r.midX - frame.width / 2, y: r.midY - frame.height / 2)); if !Popup.silent { w.addChildWindow(self, ordered: .above); makeKeyAndOrderFront(nil) }; byKey = NSApp.currentEvent?.type == .keyDown
    photo.scale = w.backingScaleFactor * UI.scale; run { try $0.open() }; NSAccessibility.post(element: self, notification: .created) }
  private func place(_ p: NSPoint) { let r = Popup.room(host, frame); setFrameOrigin(NSPoint(x: max(r.minX, min(p.x, r.maxX - frame.width)).rounded(), y: max(r.minY, min(p.y, r.maxY - frame.height)).rounded())) }
  override func close() {
    guard Playground.current === self else { super.close(); return }
    makeFirstResponder(nil); Playground.current = nil; watch.forEach(NotificationCenter.default.removeObserver); watch = []; bench.stop(); let h = host, key = isKeyWindow; h?.removeChildWindow(self); super.close(); if key, NSApp.isActive { h?.makeKey() } }
  override func cancelOperation(_ s: Any?) { close() }
  override func keyDown(with e: NSEvent) { if e.keyCode == 53 { close() } else { super.keyDown(with: e) } }
  /// Keys for layers would change the design behind the window, which is not what is looked at.
  override func performKeyEquivalent(with e: NSEvent) -> Bool {
    if super.performKeyEquivalent(with: e) { return true }; guard !(firstResponder is NSText), let ed = editor else { return false }; return ed.isForLayers(e) || e.charactersIgnoringModifiers?.lowercased() == "z" }

  // MARK: Trying
  /// Does something to the component away from the main thread, and shows what it is then.
  private func run(_ f: @escaping (Tryout) throws -> Void) {
    let t = trial, b = bench, k = photo.scale, room = photo.bounds.insetBy(dx: 24, dy: 24).size, from = CACurrentMediaTime()
    b.add { [weak self] in
      var l = Look(); do { try f(t) } catch { l.wrong = (error as? Refusal)?.message ?? "This component can’t be drawn" }
      l.parts = t.parts(); l.choices = t.choices(); l.changes = t.changes; for p in l.parts.flatMap(\.properties) { if case .component(let i) = p.value { l.names[i] = t.scene.componentName(i); l.homes[i] = t.scene.parent(i) } }
      // Only the newest is drawn when several wait.
      let im = b.isBehind ? nil : t.picture(in: room, k) { !b.isBehind }, old = b.isBehind, took = (CACurrentMediaTime() - from) * 1000, now = l
      DispatchQueue.main.async { guard let self, Playground.current === self else { return }; self.turns += 1; self.slowest = max(self.slowest, took); if !old { self.photo.image = im }; if let w = now.wrong { Toast.show(w, .info, in: self.page) }; let t = CACurrentMediaTime(); self.fill(now); self.filling = max(self.filling, (CACurrentMediaTime() - t) * 1000) } } }
  private func change(_ c: Tryout.Change) { run { try $0.apply(c) } }
  private func insert() { guard let e = editor else { return }; let m = trial.main, c = look.changes; close(); e.place(tried: m, c) }

  // MARK: What can be chosen
  private func fill(_ l: Look) {
    // Rows made anew would take away the field somebody is typing in, so they come when that is done.
    guard !(firstResponder is NSText) else { late = l; DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in guard let self, Playground.current === self, let l = late else { return }; fill(l) }; return }
    late = nil; look = l; var out: [NSView] = l.parts.isEmpty ? [] : [heading("Properties")]
    for p in l.parts { if !p.path.isEmpty { let t = label(p.name, 11, UI.part, .medium); t.lineBreakMode = .byTruncatingTail; out.append(t) }; out += p.axes.map { axis($0, p) } + p.properties.compactMap { property($0, p) } }
    if !l.choices.isEmpty { if !out.isEmpty { out.append(SideLine()) }; out.append(heading("Variable modes")); out += l.choices.map(mode) }
    if out.isEmpty { let t = label("There is nothing to choose for this component.", 11); t.lineBreakMode = .byWordWrapping; t.maximumNumberOfLines = 0; t.preferredMaxLayoutWidth = Self.side - 32; out.append(t) }
    let y = scroll.contentView.bounds.minY, at = (firstResponder as? NSView).flatMap { v in rows.map { v.isDescendant(of: $0) } == true ? v.accessibilityLabel() : nil }, had = rows != nil
    rows?.removeFromSuperview(); let s = NSStackView(views: out); s.orientation = .vertical; s.alignment = .centerX; s.spacing = 8; s.translatesAutoresizingMaskIntoConstraints = false; body.addSubview(s); let w = Self.side - 2
    for v in out { v.widthAnchor.constraint(equalToConstant: v is SideLine ? w : Self.side - 32).isActive = true }
    NSLayoutConstraint.activate([s.leadingAnchor.constraint(equalTo: body.leadingAnchor), s.topAnchor.constraint(equalTo: body.topAnchor, constant: 12), s.widthAnchor.constraint(equalToConstant: w)]); rows = s
    body.frame = NSRect(x: 0, y: 0, width: w, height: max(12 + s.fittingSize.height + 16, scroll.frame.height)); body.layoutSubtreeIfNeeded(); body.scroll(NSPoint(x: 0, y: min(y, max(body.frame.height - scroll.frame.height, 0))))
    // The keyboard stays with the control that was used. Opened with the keyboard, it begins at the first one.
    let l = stops().filter { $0.isDescendant(of: s) }; if let at { makeFirstResponder(l.first { $0.accessibilityLabel() == at } ?? l.first) } else if !had, byKey, let f = l.first { makeFirstResponder(f) } }
  private var late: Look?, byKey = false
  private func heading(_ s: String) -> NSView { let t = label(s, 11, UI.ink, .semibold); t.setAccessibilityRole(.staticText); return t }
  private func row(_ name: String, _ v: NSView) -> NSView {
    let t = label(name, 11); t.lineBreakMode = .byTruncatingTail; t.toolTip = name; t.setContentCompressionResistancePriority(.init(1), for: .horizontal); t.widthAnchor.constraint(equalToConstant: 84).isActive = true
    let r = NSStackView(views: [t, v]); r.spacing = 6; return r }
  private func axis(_ a: VariantAxis, _ p: Tryout.Part) -> NSView {
    let yes = Set(a.values.map { $0.lowercased() }), set: (String) -> Void = { [weak self] v in self?.change(.variant(p.path, a.name, v)) }
    if a.values.count == 2, let on = ["true", "yes", "on"].first(where: yes.contains), yes.contains(["true": "false", "yes": "no", "on": "off"][on]!) {
      let t = Toggle(a.name, isOn: a.now.lowercased() == on, help: a.name); t.changed = { x in set(a.values.first { ($0.lowercased() == on) == x } ?? "") }; return t }
    let d = Dropdown(help: a.name); d.items = a.values; d.index = a.values.firstIndex(of: a.now) ?? 0; d.pick = { set(a.values[$0]) }; return row(a.name, d) }
  private func property(_ q: ComponentProperty, _ p: Tryout.Part) -> NSView? {
    let set: (Scene.Value) -> Void = { [weak self] v in self?.change(.property(p.path, q.id, v)) }
    switch q.value {
    case .bool(let b): let t = Toggle(q.name, isOn: b, help: q.name); t.changed = { set(.bool($0)) }; return t
    case .text(let s): let f = Field(numeric: false, help: q.name); f.value = s; f.commit = { if $0 != s { set(.text($0)) } }; return row(q.name, f)
    case .component(let i): return row(q.name, chooser(i, q, p, set))
    case nil: return q.kind == .component ? row(q.name, chooser(nil, q, p, set)) : nil } }
  /// A button with a component's name that opens a list of all of them, the ones its maker chose first.
  private func chooser(_ now: Int?, _ q: ComponentProperty, _ p: Tryout.Part, _ set: @escaping (Scene.Value) -> Void) -> NSView {
    let home = now.flatMap { look.homes[$0] }; var b: Button!
    b = Button(now.flatMap { look.names[$0] } ?? "None", icon: "square.on.square.dashed", .secondary, help: q.name) { [weak self] in guard let self, let e = editor, let g = e.engine else { return }
      e.browser.parts(for: p.component.map { ($0, q.id) }) { [weak self, weak b] l, first in guard let self, Playground.current === self, let b, b.window != nil else { return }
        func one(_ c: Library.Component) -> MenuEntry { MenuEntry(c.name, checked: c.node == now || c.node == home) { let i = c.variants > 0 ? g.sync { g.scene.counterpart(now, in: c.node) } : c.node; if c.node != now, i != now { set(.component(i)) } } }
        let few = first.map { i -> MenuEntry in l.first { $0.node == i }.map(one) ?? MenuEntry(g.sync { g.scene.title(i) }, checked: i == now) { if i != now { set(.component(i)) } } }
        MenuList.show(few.isEmpty ? l.map(one) : [.header("Preferred")] + few + [.header("All components")] + l.map(one), from: b.bounds, in: b, search: true) } }
    b.setContentCompressionResistancePriority(.init(1), for: .horizontal); b.setContentHuggingPriority(.init(1), for: .horizontal); return b }
  private func mode(_ c: Tryout.Choice) -> NSView {
    let d = Dropdown(help: c.name); d.items = c.modes.map(\.name); d.index = c.modes.firstIndex { $0.id == c.now } ?? 0; d.pick = { [weak self] in self?.change(.mode(c.set, c.modes[$0].id)) }; return row(c.name, d) }

  // MARK: Parts of the window
  private final class Flipped: NSView { override var isFlipped: Bool { true } }
  /// The lines between the parts. Its upper edge moves the window.
  private final class Board: NSView {
    var at: CGFloat = 0, foot: CGFloat?; override var isFlipped: Bool { true }
    override func draw(_ r: NSRect) { UI.line.setFill(); NSRect(x: 1, y: Playground.head - 1, width: bounds.width - 2, height: 1).fill(); NSRect(x: at, y: Playground.head, width: 1, height: bounds.height - Playground.head - 1).fill(); if let foot { NSRect(x: at, y: foot, width: bounds.width - at - 1, height: 1).fill() } }
    private var from: NSPoint?
    override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(nil); from = convert(e.locationInWindow, from: nil).y < Playground.head ? e.locationInWindow : nil }
    override func mouseDragged(with e: NSEvent) { if let f = from, let w = window as? Playground { w.place(NSPoint(x: w.frame.minX + e.locationInWindow.x - f.x, y: w.frame.minY + e.locationInWindow.y - f.y)) } }
    override func mouseUp(with e: NSEvent) { from = nil } }
  /// How the component looks now, on the color of the page it is on.
  private final class Photo: NSView {
    var image: CGImage? { didSet { needsDisplay = true } }; var back: NSColor?, scale: CGFloat = 2; override var isFlipped: Bool { true }
    init() { super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.image) }
    required init?(coder: NSCoder) { nil }
    override func draw(_ r: NSRect) {
      // The corner at the lower left follows the window's.
      let p = NSBezierPath(), q = bounds, c = UI.big - 1; p.move(to: NSPoint(x: q.minX, y: q.minY)); p.line(to: NSPoint(x: q.maxX, y: q.minY)); p.line(to: NSPoint(x: q.maxX, y: q.maxY)); p.line(to: NSPoint(x: q.minX + c, y: q.maxY)); p.appendArc(from: NSPoint(x: q.minX, y: q.maxY), to: NSPoint(x: q.minX, y: q.maxY - c), radius: c); p.close(); (back ?? UI.field).setFill(); p.fill()
      guard let image, let g = NSGraphicsContext.current?.cgContext else { return }; let w = CGFloat(image.width) / scale, h = CGFloat(image.height) / scale, at = CGRect(x: ((q.width - w) / 2).rounded(), y: ((q.height - h) / 2).rounded(), width: w, height: h)
      g.saveGState(); g.translateBy(x: 0, y: at.midY * 2); g.scaleBy(x: 1, y: -1); g.draw(image, in: at); g.restoreGState() } }

  /// For the test driver: what stands in the window.
  var told: String {
    func one(_ k: NSView) -> String {
      switch k { case let t as NSTextField: return t.stringValue; case let f as Field: return "[" + f.value + "]"; case let d as Dropdown: return "<" + (d.items.indices.contains(d.index) ? d.items[d.index] : "") + ">"
      case let t as Toggle: return (t.accessibilityLabel() ?? "") + (t.isOn == true ? "=yes" : "=no"); case let b as Button: return "(" + b.title + ")"; default: return "--" } }
    let l: [String] = (rows?.arrangedSubviews ?? []).map { v in let k: [NSView] = (v as? NSStackView)?.arrangedSubviews ?? [v]; return k.map(one).joined(separator: " ") }; let size = photo.image.map { "\($0.width)x\($0.height)" } ?? "none"
    return title + ": " + l.joined(separator: "; ") + " | picture " + size }
}

extension Handover {
  /// Below what the component is. Not for one whose component isn't in the file.
  func playLine(_ n: Node) -> NSView? {
    guard let g = editor.engine, Playground.fits(n, g) else { return nil }; let e = editor, b = Button(Playground.title, .secondary, help: "Try its properties and variable modes without changing the design") { [weak n] in if let n { Playground.open(n, e) } }
    let s = NSStackView(views: [b]); s.orientation = .vertical; s.alignment = .leading; s.edgeInsets = NSEdgeInsets(top: 0, left: 16, bottom: 16, right: 16); b.widthAnchor.constraint(equalTo: s.widthAnchor, constant: -32).isActive = true; return s }
}
extension Editor {
  /// Puts an instance with everything that was tried in the middle of the view.
  func place(tried c: Int, _ l: [Tryout.Change]) {
    guard let page = canvas.page, engine != nil else { return }; let v = canvas.visiblePage, q = CGPoint(x: v.midX.rounded(), y: v.midY.rounded()); land(in: page, at: q) { g in let (s, n) = try g.scene.place(c, tried: l, in: page, at: q); return (s, [n]) }; window.makeFirstResponder(canvas) }
}
