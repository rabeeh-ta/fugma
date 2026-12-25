import AppKit
import FigCodec

/// Two designs compared, over the window of the design: the layers that differ, both designs beside or over each other, and what differs in the layer that is picked.
/// It looks at a copy of the design, so nothing in it can change the design.
final class PairWindow: NSPanel {
  static private(set) var current: PairWindow?
  /// What to compare, and what each is called in the window.
  struct Ask { let old: DesignPair.Spot, new: DesignPair.Spot, title: String, names: (old: String, new: String) }
  static let head: CGFloat = 40, left: CGFloat = 208, right: CGFloat = 288
  private weak var editor: Editor?; private weak var host: NSWindow?; private weak var engine: Engine?; private let ask: Ask, bench = Bench(), page = Board(), twin: Twin, list = QuickScroll(), count = label("", 11), detail = PairDetail()
  private var beside: Engine?, pair: DesignPair?, changes: [DesignPair.Change] = [], picked: Int?, done = false, watch: [NSObjectProtocol] = [], scrim: Scrim?, seen = 0, turn = 0
  private let way = Segmented([.init("Side by side"), .init("Overlay")], index: 0, help: "How to compare"), slider = AmountSlider(1, help: "Transparency of the current design"); private var eye: Button!
  /// Milliseconds until both were drawn from, until the layers were listed, and what the main thread had to do for it. For tests.
  private(set) var times: [Double] = [], busy = 0.0; private var started = CACurrentMediaTime()
  override var canBecomeKey: Bool { true }
  override func selectNextKeyView(_ s: Any?) { walk(1) }
  override func selectPreviousKeyView(_ s: Any?) { walk(-1) }
  override func selectKeyView(following v: NSView) { walk(1, from: v) }
  override func selectKeyView(preceding v: NSView) { walk(-1, from: v) }

  static func open(_ a: Ask, _ e: Editor) {
    guard e.engine != nil else { return }; current?.close(); while e.closeFloat() {}; Popup.closeAll(); Tooltip.hide(); let w = PairWindow(a, e); current = w; w.show() }
  private init(_ a: Ask, _ e: Editor) {
    ask = a; editor = e; host = e.window; engine = e.engine; twin = Twin(a.names); let room = Popup.room(e.window, e.window.frame), size = NSSize(width: min(1240, room.width / UI.scale), height: min(800, room.height / UI.scale))
    super.init(contentRect: NSRect(origin: .zero, size: size.big), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    isReleasedWhenClosed = false; isOpaque = false; backgroundColor = .clear; hasShadow = true; level = e.window.level; hidesOnDeactivate = false; title = "Compare changes"; setAccessibilityRole(.window); setAccessibilitySubrole(.dialog); setAccessibilityLabel("Compare changes, " + a.title)
    let s = Surface(frame: NSRect(origin: .zero, size: size)); page.frame = s.bounds; s.addSubview(page); contentView = Magnifier(s); let w = size.width, h = size.height, top = Self.head
    let name = label(a.title, 11, UI.ink, .semibold); name.lineBreakMode = .byTruncatingTail; name.toolTip = a.title; name.frame = NSRect(x: 16, y: 12, width: w / 2 - 130, height: 16); way.frame = NSRect(x: (w / 2 - 100).rounded(), y: 6, width: 200, height: 28); way.pick = { [weak self] in self?.look($0 == 1) }
    let heading = label("Layers", 11, UI.ink, .semibold); heading.frame = NSRect(x: 16, y: top + 12, width: 80, height: 16); count.alignment = .right; count.frame = NSRect(x: 96, y: top + 12, width: Self.left - 112, height: 16); list.frame = NSRect(x: 1, y: top + 36, width: Self.left - 1, height: h - top - 44)
    twin.frame = NSRect(x: Self.left + 1, y: top, width: w - Self.left - Self.right - 2, height: h - top - 1); detail.frame = NSRect(x: w - Self.right, y: top, width: Self.right - 1, height: h - top - 8); page.parts = (Self.left, w - Self.right - 1)
    let x = Button("", icon: "xmark", .ghost, help: "Close (Esc)") { [weak self] in self?.close() }, fit = Button("", icon: "arrow.up.left.and.arrow.down.right", .ghost, help: "Zoom to fit (⇧1)") { [weak self] in self?.twin.fit() }, more = Button("", icon: "plus", .ghost, help: "Zoom in (+)") { [weak self] in self?.twin.step(1) }, less = Button("", icon: "minus", .ghost, help: "Zoom out (−)") { [weak self] in self?.twin.step(-1) }
    for (k, b) in [x, fit, more, less].enumerated() { b.frame = NSRect(x: w - 32 - CGFloat(k) * 28 - (k > 0 ? 8 : 0), y: 8, width: 24, height: 24) }
    eye = Button("", icon: "eye", .ghost, help: "Hide the current design") { [weak self] in self?.toggle() }; eye.frame = NSRect(x: less.frame.minX - 36, y: 8, width: 24, height: 24); slider.frame = NSRect(x: eye.frame.minX - 108, y: 8, width: 104, height: 24); slider.changed = { [weak self] v in guard let self else { return }; if !twin.shows { toggle() }; twin.amount = v }; eye.isHidden = true; slider.isHidden = true
    let l = list.list; l.name = "Layers"; l.rowHeight = 32; l.empty = "Comparing…"; l.make = { [weak self] in self?.row($0) ?? QuickRow() }; l.act = { [weak self] in self?.pick($0) }; l.help = { [weak self] i in self.flatMap { $0.changes.indices.contains(i) ? $0.changes[i].name : nil } }
    twin.pressed = { [weak self] q, old in self?.pick(at: q, old) }; detail.again = { [weak self] in guard let self else { return }; editor?.handover.retell(); tell() }; detail.show(nil, "Select a layer to see what changed in it.")
    for v in [name, way, slider, eye!, less, more, fit, x, heading, count, list, twin, detail] as [NSView] { page.addSubview(v) }; let c = NotificationCenter.default
    watch = [c.addObserver(forName: NSWindow.didResizeNotification, object: e.window, queue: .main) { [weak self] _ in self?.stand() },
      c.addObserver(forName: NSWindow.didUpdateNotification, object: e.window, queue: .main) { [weak self] _ in guard let self else { return }; if isStale { DispatchQueue.main.async { [weak self] in self?.close() } } else if let e = editor, e.revision != seen { seen = e.revision; load() } }] }
  /// Another file, the start page and the player take the place of the design, and this goes with it.
  private var isStale: Bool { guard let e = editor, let g = engine else { return true }; return e.engine !== g || e.browser.showing != nil || e.browser.player != nil || !e.handover.inspecting }
  private func stand() { guard let w = host else { return }; let r = Popup.room(w, w.frame); setFrameOrigin(NSPoint(x: min(max(w.frame.midX - frame.width / 2, r.minX), max(r.maxX - frame.width, r.minX)).rounded(), y: min(max(w.frame.midY - frame.height / 2, r.minY), max(r.maxY - frame.height, r.minY)).rounded())) }
  private func show() {
    guard let w = host, let e = editor else { return }; seen = e.revision; stand(); if let v = w.stage { let k = Scrim(frame: v.bounds); k.autoresizingMask = [.width, .height]; k.pressed = { [weak self] in self?.close() }; v.addSubview(k); scrim = k }
    if !Popup.silent { w.addChildWindow(self, ordered: .above); if UI.calm { makeKeyAndOrderFront(nil) } else { alphaValue = 0; makeKeyAndOrderFront(nil); NSAnimationContext.runAnimationGroup { c in c.duration = 0.12; c.timingFunction = CAMediaTimingFunction(name: .easeOut); animator().alphaValue = 1 } } }
    makeFirstResponder(list.list); load(); NSAccessibility.post(element: self, notification: .created) }
  override func close() {
    guard PairWindow.current === self else { super.close(); return }
    makeFirstResponder(nil); PairWindow.current = nil; watch.forEach(NotificationCenter.default.removeObserver); watch = []; scrim?.removeFromSuperview(); let x = beside; bench.stop(); twin.show(nil, nil); beside = nil; pair = nil; changes = []; x?.stop(); let h = host, key = isKeyWindow; h?.removeChildWindow(self); super.close(); if key, NSApp.isActive { h?.makeKey() } }
  override func cancelOperation(_ s: Any?) { close() }
  override func keyDown(with e: NSEvent) {
    switch (e.keyCode, e.charactersIgnoringModifiers) { case (53, _): close(); case (_, "+"), (_, "="): twin.step(1); case (_, "-"): twin.step(-1); case (18, _) where e.modifierFlags.contains(.shift): twin.fit(); default: super.keyDown(with: e) } }
  /// Keys for layers would change the design behind the window, which is not what is looked at.
  override func performKeyEquivalent(with e: NSEvent) -> Bool {
    if super.performKeyEquivalent(with: e) { return true }; guard let ed = editor else { return false }
    if e.modifierFlags.contains(.command) { switch e.charactersIgnoringModifiers { case "+", "=": twin.step(1); return true; case "-": twin.step(-1); return true; case "0": twin.step(0); return true; default: break } }
    return ed.isForLayers(e) || e.charactersIgnoringModifiers?.lowercased() == "z" }

  // MARK: Comparing
  /// Takes the design as it is now and compares away from the main thread. The view and the layer that is picked stay when it is done again.
  private func load() {
    guard let g = engine else { return }; let a = ask, b = bench, was = beside; turn += 1; let mine = turn; started = CACurrentMediaTime(); times = []; done = false
    b.add { [weak self] in
      let x = Engine(beside: g); var p: DesignPair?, wrong: String?; do { p = try x.shared { _ in try DesignPair(x, old: a.old, new: a.new) } } catch { wrong = (error as? Refusal)?.message ?? "These can’t be compared" }
      let made = p; DispatchQueue.main.async { guard let self, self.turn == mine, PairWindow.current === self else { x.stop(); return }; let t = CACurrentMediaTime(); self.took()
        guard let made else { x.stop(); self.changes = []; self.pair = nil; self.list.list.empty = wrong ?? ""; self.list.list.set([]); self.detail.show(nil, wrong ?? ""); return }
        let first = self.beside == nil; self.beside = x; self.pair = made; self.twin.show(x, made, fits: first); was?.stop(); self.busy = max(self.busy, (CACurrentMediaTime() - t) * 1000) }
      guard let made, !b.isOver else { return }; let whole = x.shared { pause in made.compare { pause() && !b.isOver } }; guard whole else { return }; let l = made.changes
      DispatchQueue.main.async { guard let self, self.turn == mine, PairWindow.current === self else { return }; let t = CACurrentMediaTime(); self.took(); self.fill(l); self.busy = max(self.busy, (CACurrentMediaTime() - t) * 1000) } } }
  private func took() { times.append((CACurrentMediaTime() - started) * 1000) }
  private func fill(_ l: [DesignPair.Change]) {
    let old = picked.flatMap { changes.indices.contains($0) ? changes[$0] : nil }; done = true; changes = l; picked = old.flatMap { o in l.firstIndex { $0.name == o.name && $0.type == o.type && $0.depth == o.depth } }; count.stringValue = l.isEmpty ? "" : "\(l.count.formatted()) changed"; list.list.empty = "Nothing is different."; list.list.set(l.map { _ in .item }); if !l.isEmpty { list.list.hot = picked ?? 0 }
    if picked == nil { detail.show(nil, l.isEmpty ? "Both are the same." : "Select a layer to see what changed in it."); twin.mark(nil, nil, .changed) } else { tell() } }
  private func row(_ i: Int) -> QuickRow { guard changes.indices.contains(i) else { return QuickRow() }; let c = changes[i]; var r = QuickRow(title: c.name.isEmpty ? "Layer" : c.name, detail: c.kind.label, icon: SearchPanel.icon(c.type), checked: i == picked); r.tone = c.kind.shade; return r }
  /// Shows a layer: goes to where it is, and says what differs.
  func pick(_ i: Int) { guard let p = pair, changes.indices.contains(i) else { return }; picked = i; list.list.hot = i; list.list.needsDisplay = true; let c = changes[i]
    if let g = beside { let (a, b) = g.sync { (p.frame(c, old: true), p.frame(c, old: false)) }; twin.mark(a, b, c.kind); if let r = [a, b].compactMap({ $0 }).reduce(nil, { $0?.union($1) ?? $1 }) { twin.go(to: r) } }; tell() }
  /// The smallest layer that differs under a press.
  private func pick(at q: CGPoint, _ old: Bool) {
    guard let p = pair, let g = beside, done else { return }; let l = g.sync { changes.enumerated().compactMap { i, c -> (Int, CGFloat)? in p.frame(c, old: old).flatMap { $0.contains(q) ? (i, $0.width * $0.height) : nil } } }; if let i = l.min(by: { $0.1 < $1.1 })?.0 { pick(i) } }
  /// The code and the values of the layer that is picked.
  private func tell() {
    guard let i = picked, changes.indices.contains(i), let p = pair, let g = beside else { return }; let c = changes[i], b = bench, l = Handover.language, u = Handover.unit(l); turned += 1; let mine = turned
    b.add { [weak self] in guard !b.isBehind else { return }; let (v, k) = g.shared { _ in (p.values(c), p.code(c, l, in: u)) }
      DispatchQueue.main.async { guard let self, self.turned == mine, PairWindow.current === self else { return }; let t = CACurrentMediaTime(); self.detail.show(.init(name: c.name, type: c.type, kind: c.kind, inside: c.inside, values: v, old: k.old, new: k.new)); self.busy = max(self.busy, (CACurrentMediaTime() - t) * 1000) } } }
  private var turned = 0

  // MARK: Looking
  private func look(_ over: Bool) { twin.over = over; eye.isHidden = !over; slider.isHidden = !over }
  private func toggle() { twin.shows.toggle(); eye.icon = twin.shows ? "eye" : "eye.slash"; eye.toolTip = twin.shows ? "Hide the current design" : "Show the current design" }

  /// The lines between the parts. Its upper edge moves nothing: the window stays over the design.
  private final class Board: NSView { var parts: (CGFloat, CGFloat) = (0, 0); override var isFlipped: Bool { true }
    override func draw(_ r: NSRect) { UI.line.setFill(); NSRect(x: 1, y: PairWindow.head - 1, width: bounds.width - 2, height: 1).fill(); for x in [parts.0, parts.1] { NSRect(x: x, y: PairWindow.head, width: 1, height: bounds.height - PairWindow.head - 1).fill() } }
    override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(nil) } }
  /// What is behind the window is out of reach. A press there closes it.
  private final class Scrim: NSView { var pressed: () -> Void = {}
    override init(frame f: NSRect) { super.init(frame: f); wantsLayer = true; layer!.backgroundColor = NSColor.black.withAlphaComponent(0.35).cgColor; setAccessibilityElement(false) }
    required init?(coder: NSCoder) { nil }
    override func mouseDown(with e: NSEvent) { pressed() }
    override func rightMouseDown(with e: NSEvent) {}
    override func scrollWheel(with e: NSEvent) {}
    override func magnify(with e: NSEvent) {} }

  /// For the test driver.
  var told: String { "\(ask.title) | \(ask.names.old) - \(ask.names.new) | " + (done ? "\(changes.count) layers: " + changes.prefix(12).map { "\($0.kind.label) \($0.name)" + ($0.inside > 0 ? "+\($0.inside)" : "") }.joined(separator: ", ") : "comparing") + " | \(twin.told) | \(detail.told)" }
  func press(_ w: [String]) -> Bool {
    switch w.first { case "pick": if let i = w.dropFirst().first.flatMap({ Int($0) }) { pick(i) }; case "overlay": way.index = 1; look(true); case "side": way.index = 0; look(false); case "slide": if let v = w.dropFirst().first.flatMap({ Double($0) }) { slider.set(v); slider.changed(slider.value) }
    case "eye": toggle(); case "in": twin.step(1); case "out": twin.step(-1); case "fit": twin.fit(); case "at": if w.count > 2, let x = Double(w[1]), let y = Double(w[2]) { pick(at: CGPoint(x: x, y: y), false) }; default: return false }; return true }
}

/// Two designs with one view on both: beside each other, or the new one over the old.
final class Twin: NSView {
  private let old = Canvas(frame: .zero), new = Canvas(frame: .zero), cover = Cover(), oldName: Tag, newName: Tag, bothName: Tag, line = NSView(); private var size = CGSize.zero, origin = CGPoint.zero, zoom: CGFloat = 1, fitted = true
  private var marks: (CGRect?, CGRect?, Differing.Kind) = (nil, nil, .changed), moving = false
  /// The new design lies over the old one. The middle of the view stays where it is.
  var over = false { didSet { guard over != oldValue else { return }; let c = middle; place(); center(c); if fitted { fit() } } }
  /// How much of the new one is seen while it lies over the old one, and whether it is there at all.
  var amount: CGFloat = 1 { didSet { fade() } }
  var shows = true { didSet { fade() } }
  /// A press that didn't move the view, on the page of the old or the new design.
  var pressed: (CGPoint, Bool) -> Void = { _, _ in }
  override var isFlipped: Bool { true }
  init(_ names: (old: String, new: String)) {
    oldName = Tag(names.old); newName = Tag(names.new); bothName = Tag("\(names.new) over \(names.old)"); super.init(frame: .zero); wantsLayer = true; layer!.masksToBounds = true
    for (c, n) in [(old, names.old), (new, names.new)] { c.budget = 48; c.names.hidden = true; addSubview(c); c.setAccessibilityElement(true); c.setAccessibilityRole(.image); c.setAccessibilityLabel(n) }
    line.fill(UI.line); for v in [line, cover, oldName, newName, bothName] as [NSView] { addSubview(v) }
    cover.move = { [weak self] d in guard let self else { return }; fitted = false; origin.x -= d.x / zoom; origin.y -= d.y / zoom; follow() }; cover.grow = { [weak self] k, q in self?.scale(k, at: q) }
    cover.press = { [weak self] q in guard let self else { return }; let first = !over && q.x < new.frame.minX, c = first ? old : new; pressed(CGPoint(x: origin.x + (q.x - c.frame.minX) / zoom, y: origin.y + q.y / zoom), first) } }
  required init?(coder: NSCoder) { nil }
  func show(_ g: Engine?, _ p: DesignPair?, fits: Bool = false) {
    for (c, s) in [(old, p?.old), (new, p?.new)] { c.reset(); c.page = nil; c.engine = g; c.page = s?.page }; guard g != nil, let p else { return }; let a = p.old.size, b = p.new.size; size = CGSize(width: max(a.width, b.width), height: max(a.height, b.height)); place(); if fits { fit() } else { follow() } }
  private func place() {
    let w = bounds.width, h = bounds.height, half = ((w - 1) / 2).rounded(); old.frame = NSRect(x: 0, y: 0, width: over ? w : half, height: h); new.frame = over ? old.frame : NSRect(x: half + 1, y: 0, width: w - half - 1, height: h); line.frame = NSRect(x: half, y: 0, width: 1, height: h); line.isHidden = over; cover.frame = bounds
    oldName.isHidden = over; newName.isHidden = over; bothName.isHidden = !over; oldName.fit(in: old.frame); newName.fit(in: new.frame); bothName.fit(in: old.frame); fade() }
  private func fade() { new.isHidden = over && !shows; new.alphaValue = over ? amount : 1; cover.needsDisplay = true; draw() }
  override func setFrameSize(_ z: NSSize) { let c = middle; super.setFrameSize(z); place(); center(c) }
  private var pane: CGSize { old.frame.size }
  private var middle: CGPoint { CGPoint(x: origin.x + pane.width / 2 / zoom, y: origin.y + pane.height / 2 / zoom) }
  private func center(_ c: CGPoint) { origin = CGPoint(x: c.x - pane.width / 2 / zoom, y: c.y - pane.height / 2 / zoom); follow() }
  private func follow() { for c in [old, new] where c.page != nil { c.zoom = zoom; c.origin = origin; c.arrange() }; draw() }

  func fit() { guard size.width > 0, size.height > 0, pane.width > 80 else { return }; zoom = min(max(min((pane.width - 48) / size.width, (pane.height - 96) / size.height), 0.003), 2); center(CGPoint(x: size.width / 2, y: size.height / 2)); fitted = true }
  /// So close that a layer can be seen well, with some of what is around it.
  func go(to r: CGRect) { guard pane.width > 80 else { return }; if r.width >= size.width * 0.9, r.height >= size.height * 0.9 { return fit() }; fitted = false; zoom = min(max(min(pane.width / max(r.width * 1.6, 40), pane.height / max(r.height * 1.6, 40)), 0.003), 3); center(CGPoint(x: r.midX, y: r.midY)) }
  /// One step closer or further away, or to 100% with 0.
  func step(_ d: Int) { let l: [CGFloat] = [0.02, 0.03, 0.06, 0.13, 0.25, 0.5, 1, 2, 4, 8, 16, 32, 64], c = middle; fitted = false; zoom = d == 0 ? 1 : d > 0 ? l.first { $0 > zoom * 1.01 } ?? 64 : l.last { $0 < zoom * 0.99 } ?? 0.02; center(c) }
  private func scale(_ k: CGFloat, at q: CGPoint) { fitted = false; let x = !over && q.x > new.frame.minX ? q.x - new.frame.minX : q.x, at = CGPoint(x: origin.x + x / zoom, y: origin.y + q.y / zoom); zoom = min(max(zoom * k, 0.003), 64); origin = CGPoint(x: at.x - x / zoom, y: at.y - q.y / zoom); follow() }
  func mark(_ a: CGRect?, _ b: CGRect?, _ k: Differing.Kind) { marks = (a, b, k); draw() }
  private func draw() {
    func on(_ r: CGRect?, _ c: Canvas) -> CGRect? { r.map { q in c.screen(q).offsetBy(dx: c.frame.minX, dy: 0) } }
    var l: [(CGRect, CGRect, Bool)] = []; if let q = on(marks.0, old), !over || marks.1 == nil || !shows { l.append((q, old.frame, marks.2 == .removed)) }; if let q = on(marks.1, new), !over || shows { l.append((q, new.frame, false)) }; cover.outline(l, marks.2.shade) }
  /// For the test driver.
  var told: String { (over ? "overlay \(Int((amount * 100).rounded()))%\(shows ? "" : " hidden")" : "side by side") + " \(Int((zoom * 100).rounded()))% drawn \(Int(old.coverage.any * 100)) and \(Int(new.coverage.any * 100))" }

  /// Takes everything the pointer does, so that no layer can be reached, and shows where the picked layer is.
  private final class Cover: NSView {
    var move: (CGPoint) -> Void = { _ in }, grow: (CGFloat, CGPoint) -> Void = { _, _ in }, press: (CGPoint) -> Void = { _ in }; private let shape = CAShapeLayer(); private var from: NSPoint?, moved = false; override var isFlipped: Bool { true }
    init() { super.init(frame: .zero); wantsLayer = true; shape.fillColor = nil; shape.lineWidth = 2; layer!.addSublayer(shape) }
    required init?(coder: NSCoder) { nil }
    func outline(_ l: [(at: CGRect, pane: CGRect, gone: Bool)], _ c: NSColor) { CATransaction.begin(); CATransaction.setDisableActions(true); let p = CGMutablePath(); for x in l { let q = x.at.insetBy(dx: -2, dy: -2).intersection(x.pane.insetBy(dx: -4, dy: -4)); if !q.isNull { p.addRect(q) } }; shape.path = p; shape.strokeColor = effectiveAppearance.resolve(c).cgColor; CATransaction.commit() }
    override func hitTest(_ p: NSPoint) -> NSView? { isHidden || !frame.contains(p) ? nil : self }
    override func scrollWheel(with e: NSEvent) { let q = convert(e.locationInWindow, from: nil); if e.modifierFlags.contains(.command) { return grow(exp(e.scrollingDeltaY * 0.01), q) }; if Prefs.wheelZooms, !e.hasPreciseScrollingDeltas, e.scrollingDeltaY != 0 { return grow(exp(max(-3, min(3, e.scrollingDeltaY)) * 0.1), q) }; let k: CGFloat = (e.hasPreciseScrollingDeltas ? 1 : 12) / UI.scale; move(CGPoint(x: e.scrollingDeltaX * k, y: e.scrollingDeltaY * k)) }
    override func magnify(with e: NSEvent) { grow(1 + e.magnification, convert(e.locationInWindow, from: nil)) }
    override func mouseDown(with e: NSEvent) { from = e.locationInWindow; moved = false }
    override func mouseDragged(with e: NSEvent) { guard let f = from else { return }; let q = e.locationInWindow; if !moved, hypot(q.x - f.x, q.y - f.y) < 3 { return }; if !moved { moved = true; NSCursor.closedHand.set() }; move(CGPoint(x: (q.x - f.x) / UI.scale, y: (f.y - q.y) / UI.scale)); from = q }
    override func mouseUp(with e: NSEvent) { defer { from = nil }; if from != nil, !moved { press(convert(e.locationInWindow, from: nil)) }; if moved { NSCursor.openHand.set() } }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) } }
  /// Says which design is which.
  private final class Tag: NSView { private let text: String; override var isFlipped: Bool { true }
    init(_ t: String) { text = t; super.init(frame: .zero); setAccessibilityElement(false) }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    func fit(in r: NSRect) { let w = ceil((text as NSString).size(withAttributes: [.font: UI.font(11, .medium)]).width) + 16; frame = NSRect(x: r.minX + 12, y: r.minY + 12, width: min(w, max(r.width - 24, 0)), height: 24); needsDisplay = true }
    override func draw(_ r: NSRect) { UI.panel.setFill(); NSBezierPath(roundedRect: bounds, xRadius: UI.radius, yRadius: UI.radius).fill(); let p = NSMutableParagraphStyle(); p.lineBreakMode = .byTruncatingTail; NSAttributedString(string: text, attributes: [.font: UI.font(11, .medium), .foregroundColor: UI.ink, .paragraphStyle: p]).draw(in: NSRect(x: 8, y: 5, width: bounds.width - 16, height: 15)) } }
}

extension Handover {
  /// Below what a copy is, and what a frame once was.
  func pairLine(_ n: Node) -> NSView? {
    guard let g = editor.engine, let o = g.sync({ g.scene.origin(of: n) }) else { return nil }; let e = editor
    let b = Button("Compare with main component", .secondary, help: o.detached ? "See what changed since it was detached" : "See what this instance changes") { [weak n] in if let n { e.comparePair(n) } }; var l: [NSView] = [b]
    if o.detached { weak var d: Button?; let m = Button("", icon: "ellipsis", .ghost, help: "More") { [weak n] in guard let d else { return }; MenuList.show([MenuEntry("Clear detachment history") { if let n { e.focusBoard.writes { e.act { g in (try g.scene.forgetOrigin(n), nil) } } } }], from: d.bounds, in: d) }; d = m; l.append(m) }
    b.setContentHuggingPriority(.init(1), for: .horizontal); return line(l) }
  /// With two of them selected.
  func pairLine(_ l: [Node]) -> NSView? {
    guard l.count == 2, l.allSatisfy(Editor.canPair) else { return nil }; let e = editor, b = Button("Compare changes", .secondary, help: "Compare the two with each other") { e.comparePair() }; b.setContentHuggingPriority(.init(1), for: .horizontal); return line([b]) }
  private func line(_ l: [NSView]) -> NSView { let r = NSStackView(views: l), s = NSStackView(views: [r]); r.spacing = 4; s.orientation = .vertical; s.alignment = .leading; s.edgeInsets = NSEdgeInsets(top: 0, left: 16, bottom: 16, right: 16); r.widthAnchor.constraint(equalTo: s.widthAnchor, constant: -32).isActive = true; return s }
}
extension Editor {
  static func canPair(_ n: Node) -> Bool { ["FRAME", "SYMBOL", "INSTANCE", "SECTION"].contains(n.p.type ?? "") && !n.isGroup }
  /// A copy, or a frame that was one, with its main component.
  func comparePair(_ n: Node) {
    guard let g = engine, let (o, name) = g.sync({ g.scene.origin(of: n).map { ($0, g.scene.componentName($0.main)) } }) else { return }
    PairWindow.open(.init(old: .init(o.main), new: .init(n), title: n.p.name ?? name, names: ("Main component", o.detached ? "Detached frame" : "Instance")), self) }
  /// The two that are selected: the first is the old one, the one selected after it the new one.
  func comparePair() {
    let l = canvas.selection; guard l.count == 2, l.allSatisfy(Self.canPair) else { return }; let a = l[0].p.name ?? "", b = l[1].p.name ?? ""
    PairWindow.open(.init(old: .init(l[0]), new: .init(l[1]), title: a == b ? a : "\(a) and \(b)", names: a == b ? ("First", "Second") : (a, b)), self) }
}
