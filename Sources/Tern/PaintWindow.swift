import AppKit
import FigCodec

/// The window colours, gradients, patterns and pictures are chosen in. It floats over the app window, can be moved by its top, and stays while other layers are selected:
/// it then shows the same place of those.
final class PaintWindow: NSPanel {
  static private(set) var current: PaintWindow?
  /// Where it was put by hand, kept for the next one.
  private static var moved: NSPoint?
  private(set) var from: any Pickable; let picker: PaintPicker; private(set) weak var host: NSWindow?
  /// Which place it changes. Kept here, as a row that was made anew can't be asked any more.
  private(set) var seat = PickSpot()
  /// Where one color of a gradient is mixed, beside this window.
  private var stop: StopWindow?
  private var anchor = NSRect.zero, resized: NSObjectProtocol?, watch: NSObjectProtocol?, drag: NSPoint?
  override var canBecomeKey: Bool { true }
  override func selectNextKeyView(_ s: Any?) { walk(1) }
  override func selectPreviousKeyView(_ s: Any?) { walk(-1) }

  static func open(_ v: any Pickable, library: Bool = false) {
    if let c = current { let same = c.from === v; if same, library, c.picker.mode == .custom, c.picker.hasLibrary { c.picker.mode = .library; return }; c.close(); if same { return } }
    guard let w = v.window else { return }; Popup.closeAll(); Tooltip.hide(); if !(w is SideWindow) { SideWindow.current?.close() }; let p = PaintWindow(v, w, library: library); current = p; p.show() }
  private init(_ v: any Pickable, _ w: NSWindow, library: Bool) {
    from = v; host = w; picker = PaintPicker(v, (NSApp.delegate as? App)?.editor, library: library)
    super.init(contentRect: NSRect(origin: .zero, size: picker.frame.size.big), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    isReleasedWhenClosed = false; isOpaque = false; backgroundColor = .clear; hasShadow = true; level = w.level; hidesOnDeactivate = false
    let s = Surface(frame: picker.frame); picker.autoresizingMask = [.width, .height]; s.addSubview(picker); contentView = Magnifier(s); setAccessibilityLabel("Color"); setAccessibilityRole(.window); setAccessibilitySubrole(.floatingWindow)
    picker.sized = { [weak self] in self?.fit() }; picker.beside = { [weak self] v, h in self?.mix(v, h) }; note(v) }
  /// Shows `v` in the small window beside this one, or takes that away.
  private func mix(_ v: NSView?, _ h: CGFloat) {
    guard let v else { let s = stop; stop = nil; s?.leave(); return }
    let s = stop ?? StopWindow(self); s.show(v, h); if stop == nil { stop = s; s.gone = { [weak self] in self?.stop = nil; self?.picker.stopped() }; s.stand() } }
  /// The window beside, for whoever needs a picture of both.
  var side: NSPanel? { stop }
  private func note(_ v: any Pickable) { seat = v.spot; if let w = v.window { anchor = v.convert(v.bounds, to: nil).offsetBy(dx: w.frame.minX, dy: w.frame.minY) } }
  private func show() {
    guard let w = host else { return }; from.glows = true; let z = picker.wanted.big, r = Popup.room(w, anchor)
    var o = NSPoint(x: anchor.minX - 32 - z.width, y: anchor.maxY + 8 - z.height); if w is SideWindow { o.x = w.frame.minX - 8 - z.width } else if let e = from.enclosingScrollView.map({ w.convertToScreen($0.convert($0.bounds, to: nil)).minX }), e < anchor.minX, anchor.minX - e < 80 { o.x = e - 16 - z.width }; if o.x < r.minX { o.x = w is SideWindow ? w.frame.maxX + 8 : anchor.maxX + 12 }
    // Beside where it was left, as long as that is over this window.
    if let m = Self.moved, !(w is SideWindow) { o = NSPoint(x: w.frame.minX + m.x, y: w.frame.minY + m.y - z.height) }
    place(o, z); if !Popup.silent { w.addChildWindow(self, ordered: .above); makeKeyAndOrderFront(nil) }; makeFirstResponder(picker.first); invalidateShadow()
    resized = NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: w, queue: .main) { [weak self] _ in self?.fit() }
    // The start page, the player and other files take the place of the design, and the picker goes with it.
    watch = NotificationCenter.default.addObserver(forName: NSWindow.didUpdateNotification, object: w, queue: .main) { [weak self] _ in if let self, picker.isStale { DispatchQueue.main.async { [weak self] in if PaintWindow.current === self { self?.close() } } } }
    NSAccessibility.post(element: self, notification: .created) }
  private func inside(_ o: NSPoint, _ z: NSSize) -> NSPoint { let r = Popup.room(host, anchor); return NSPoint(x: max(r.minX, min(o.x, r.maxX - z.width)), y: min(r.maxY - z.height, max(o.y, r.minY))) }
  private func place(_ o: NSPoint, _ z: NSSize) { let h = min(z.height, Popup.room(host, anchor).height), s = NSSize(width: z.width, height: h); setFrame(NSRect(origin: inside(NSPoint(x: o.x, y: o.y + z.height - h), s), size: s), display: true) }
  /// Another height keeps the top where it is.
  private func fit() { let z = picker.wanted.big; place(NSPoint(x: frame.minX, y: frame.maxY - z.height), z); invalidateShadow() }

  /// The row it belongs to was made anew. Looks for the same place, a moment longer when that is one of a layer, as the panel follows the selection a little later.
  func lost(_ v: any Pickable) { guard v === from else { return }; seek(seat.seat.patience) }
  private func seek(_ tries: Int) {
    DispatchQueue.main.async { [weak self] in
      guard let self, PaintWindow.current === self, let w = host, from.window == nil else { return }; if picker.isStale { close(); return }; w.contentView?.layoutSubtreeIfNeeded()
      if let n = find(w) { take(n) } else if PickSeat.waits(tries, due: picker.awaits) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in self?.seek(tries - 1) } } else { close() } } }
  /// Every place in view a picker can open from.
  static func places(_ v: NSView) -> [any Pickable] { if v.isHidden { return [] }; return ((v as? any Pickable).map { [$0] } ?? []) + v.subviews.flatMap(places) }
  /// The colour of a row that stays, such as the page's, was set from elsewhere, for example by undo.
  static func follow(_ v: any Pickable) { guard current?.from === v else { return }; DispatchQueue.main.async { if let c = current, c.from === v { c.picker.follow() } } }
  private func find(_ w: NSWindow) -> (any Pickable)? {
    let all = w.contentView.map(Self.places) ?? []
    if seat.role.isEmpty { return all.first { p in guard p.spot.role.isEmpty, (p as? NSControl)?.isEnabled != false else { return false }; let q = w.convertToScreen(p.convert(p.bounds, to: nil)); return hypot(q.midX - anchor.midX, q.midY - anchor.midY) < 8 } }
    return seat.seat.find(all.map(\.spot.seat)).map { all[$0] } }
  private func take(_ v: any Pickable) { from = v; note(v); v.glows = true; picker.take(v) }
  /// Nothing is selected any more, or the panel shows something else.
  func check() { DispatchQueue.main.async { [weak self] in guard let self, PaintWindow.current === self, from.window != nil, from.isHiddenOrHasHiddenAncestor else { return }; close() } }

  override func close() {
    guard PaintWindow.current === self else { super.close(); return }
    makeFirstResponder(nil); PaintWindow.current = nil; mix(nil, 0); if let r = resized { NotificationCenter.default.removeObserver(r) }; resized = nil; if let o = watch { NotificationCenter.default.removeObserver(o) }; watch = nil
    from.glows = false; let h = host; h?.removeChildWindow(self); super.close(); if NSApp.isActive { h?.makeKey() }; picker.closed() }
  override func cancelOperation(_ s: Any?) { close() }
  override func keyDown(with e: NSEvent) { if e.keyCode == 53 { close() } else if e.keyCode == 34, e.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty, picker.mode == .custom, picker.picker.superview != nil { picker.picker.sample() } else { super.keyDown(with: e) } }

  /// A change was refused, so everything here goes back to what the layer has.
  func refused() { DispatchQueue.main.async { [weak self] in if let self, PaintWindow.current === self { picker.back() } } }
  func hold(_ p: NSPoint?) { drag = p }
  func pull(_ p: NSPoint) { guard let d = drag, let w = host else { return }; setFrameOrigin(inside(NSPoint(x: frame.minX + p.x - d.x, y: frame.minY + p.y - d.y), frame.size)); if !(w is SideWindow) { Self.moved = NSPoint(x: frame.minX - w.frame.minX, y: frame.maxY - w.frame.minY) } }
}

/// How well a colour stands out from what lies behind it. Pressing the mark moves a colour that fails to the nearest one that passes.
final class ContrastLine: Control {
  var ratio: Double?, passes = false, level = "AA", kind = ""
  var why = "" { didSet { needsDisplay = true; toolTip = why; setAccessibilityLabel("Contrast"); setAccessibilityValue(ratio == nil ? "Not known" : "\(text), \(level) \(passes ? "passes" : "fails")") } }
  var fix: () -> Void = {}
  init() { super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.button) }
  required init?(coder: NSCoder) { nil }
  /// The color itself, and what lies behind it.
  var both: (NSColor, NSColor)? { didSet { needsDisplay = true } }
  private var text: String { ratio.map { String(format: "%.2f", $0) } ?? "Looking…" }
  private var mark: NSRect { let w = 36 + width(level, UI.font(11, .medium)); return NSRect(x: bounds.width - w, y: 0, width: ratio == nil ? 0 : w, height: bounds.height) }
  override var acceptsFirstResponder: Bool { takesFocus && ratio != nil && !passes }
  override func draw(_ r: NSRect) {
    let d = NSRect(x: 0, y: (bounds.height - 14) / 2, width: 14, height: 14), o = NSBezierPath(ovalIn: d)
    if let (a, b) = both { b.setFill(); o.fill(); let h = NSBezierPath(); h.appendArc(withCenter: NSPoint(x: d.midX, y: d.midY), radius: 7, startAngle: 135, endAngle: 315); h.close(); a.setFill(); h.fill(); UI.popoverEdge.setStroke(); o.stroke() } else { UI.raised.setFill(); o.fill() }
    let f = UI.font(11, .medium), w = width(text, f); write(text, f, ratio == nil ? UI.dim : UI.ink, in: NSRect(x: 20, y: 0, width: w + 1, height: bounds.height)); guard ratio != nil else { return }; write(": 1", f, UI.dim, in: NSRect(x: 23 + w, y: 0, width: 24, height: bounds.height))
    if focused || !passes && (hovering || pressed) { let p = NSBezierPath(roundedRect: mark.insetBy(dx: 0.5, dy: 0.5), xRadius: UI.radius, yRadius: UI.radius); if !passes, hovering || pressed { (pressed ? UI.raisedDown : UI.raised).setFill(); p.fill() }; if focused { UI.brand.setStroke(); p.stroke() } }
    symbol(passes ? "checkmark" : "nosign", 12, UI.ink)?.paint(in: NSRect(x: mark.minX + 4, y: 0, width: 24, height: bounds.height)); write(level, f, UI.ink, in: NSRect(x: mark.minX + 28, y: 0, width: 36, height: bounds.height)) }
  override func mouseMoved(with e: NSEvent) { let on = mark.contains(convert(e.locationInWindow, from: nil)) && !passes; (on ? NSCursor.pointingHand : .arrow).set() }
  override func mouseExited(with e: NSEvent) { NSCursor.arrow.set(); super.mouseExited(with: e) }
  override func mouseDown(with e: NSEvent) { settle(); if !passes, ratio != nil, mark.contains(convert(e.locationInWindow, from: nil)), press(in: mark, { pressed = $0 }) { fix() } }
  override func keyDown(with e: NSEvent) { if [36, 49].contains(e.keyCode) { fix() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { guard ratio != nil, !passes else { return false }; fix(); return true }
}

/// What is in the window.
final class PaintPicker: NSView {
  enum Mode { case custom, library, make }
  var mode: Mode { didSet { if mode != oldValue { build(); sized() } } }
  var sized: () -> Void = {}; private(set) var wanted = NSSize.zero
  /// Where one color of a gradient is mixed: the view, and how tall it is. nil takes it away.
  var beside: (NSView?, CGFloat) -> Void = { _, _ in }; private var mixing = false
  private var from: any Pickable, spot: PickSpot; private let editor: Editor?; let picker: ColorPicker; private weak var engine: Engine?
  /// The layer it changes.
  var about: Node? { spot.node }
  /// The design it was opened for is not the one on screen.
  var isStale: Bool { editor.map { $0.engine !== engine || $0.browser.showing != nil || $0.browser.player != nil } ?? false }
  private var top = NSView(), rows: NSView?, strip: StopBar?, stops: [([CGFloat], CGFloat)] = [], places: [(place: Field, colour: ColorField, row: StopRow)] = [], line: ContrastLine?, ground: Backdrop?, asked = false, library: LibraryTab?, name: NSTextField?, makes = 0, entries: [LibraryEntry] = []
  private let scroll = PanelScroll(), body = Flipped(); private static let head: CGFloat = 40, wide: CGFloat = 240
  private final class Flipped: NSView { override var isFlipped: Bool { true } }
  override var isFlipped: Bool { true }
  var hasLibrary: Bool { editor?.engine != nil && (spot.follow != nil || spot.wear != nil) }
  /// Where the keyboard goes when it opens.
  var first: NSView { mode == .library ? library?.input ?? self : isGradient ? strip ?? self : picker.superview == nil ? self : picker.area }

  init(_ v: any Pickable, _ e: Editor?, library: Bool) {
    from = v; spot = v.spot; editor = e; engine = e?.engine; mode = .custom; picker = ColorPicker(v.chosen, alpha: v.sees || v.spot.paint != nil); super.init(frame: NSRect(x: 0, y: 0, width: Self.wide, height: 100))
    if library, hasLibrary { mode = .library }
    scroll.drawsBackground = false; scroll.verticalScroller = SlimScroller(); scroll.scrollerStyle = .overlay; scroll.automaticallyAdjustsContentInsets = false; scroll.documentView = body; addSubview(scroll)
    picker.preview = { [weak self] c in self?.tried(c) }; picker.commit = { [weak self] c, old in self?.done(c, old) }; picker.moved = { [weak self] in self?.weigh() }
    // A colour from a set is followed, not copied.
    picker.follow = { [weak self] id in if let self, let x = entries.first(where: { $0.id == id }) { use(x) } }
    picker.take = { [weak self] o in self?.wears(o) ?? false }; picker.make = { [weak self] in if let self, hasLibrary { mode = .make } }
    enter(); build(); setAccessibilityElement(false)
    if let e, hasLibrary { LibraryEntry.read(e, spot.node, styles: spot.wear != nil) { [weak self] l in guard let self else { return }; entries = l; arrived = true; offer(true) } } }
  /// What goes in the place that is open now. Only looked through again when that is another place.
  private func offer(_ fresh: Bool = false) {
    let use = spot.use, now = follows; guard fresh || offered.map({ $0.use != use || $0.now != now }) ?? true else { return }; offered = (use, now); let l = entries.filter { $0.fits(use, now) }; library?.show(l, others: l.count < entries.count, read: arrived)
    var by: [(String, [Chip])] = []; for x in l where !x.isStyle { if let c = x.color { if by.last?.0 != x.set { by.append((x.set, [])) }; by[by.count - 1].1.append(Chip(color: c, name: x.name, id: x.id)) } }; picker.more = by.map { Palette(name: $0.0, chips: $0.1) } }
  private var offered: (use: String?, now: GUID?)?, arrived = false
  required init?(coder: NSCoder) { nil }
  override func layout() { super.layout(); place() }
  private func place() { let f = NSRect(x: 1, y: Self.head, width: bounds.width - 2, height: max(bounds.height - Self.head - 1, 0)); if scroll.frame != f { scroll.frame = f }; scroll.hasVerticalScroller = body.frame.height > f.height + 1 }

  // MARK: The paint

  /// The paint as it is now, also in the middle of a drag.
  private var paint: Paint? { if let w = spot.loose { return w.fill?.paint }; guard let p = spot.paint, let n = spot.node, let l = editor?.paints(n, p.list), l.indices.contains(p.at) else { return nil }; return l[p.at] }
  private var isGradient: Bool { paint?.part == .gradient }
  private var colour: NSColor { if isGradient, let e = editor, let s = paint?.stops { return NSColor(s[min(max(e.work.stop, 0), s.count - 1)].0) }; return from.chosen }
  /// The style or variable that decides the colour now.
  private var follows: GUID? { isGradient && from.source == nil ? paint?.link(stop: editor?.work.stop ?? 0) : from.source?.id }
  private func edit(_ c: PaintChange) -> Edit? { spot.paint.map { .paint($0.list, c) } }
  private func apply(_ c: PaintChange) { if let w = spot.loose { w.change(c); back(); return }; if let n = spot.node, let e = edit(c) { editor?.apply(n, e) } }
  private func attempt(_ c: PaintChange) { if let w = spot.loose { w.attempt(c); return }; if let n = spot.node, let e = edit(c) { editor?.tryOut(n, [e]); editor?.work.knobs?.needsDisplay = true } }
  /// The canvas shows the handles of what is open here.
  private func enter(again: Bool = false) {
    if spot.loose != nil { editor?.work.stop = again ? min(max(editor?.work.stop ?? 0, 0), max((paint?.stops.count ?? 1) - 1, 0)) : 0; picker.sync(colour); return }
    guard let e = editor, spot.paint != nil else { return }; if e.work.open.map({ $0.list == spot.paint!.list && $0.at == spot.paint!.at }) != true { e.work.stop = 0 }; e.work.open = spot.paint
    if let p = paint, p.isGradient { e.work.stop = min(max(e.work.stop, 0), p.stops.count - 1) }; picker.sync(colour); e.showKnobs() }
  func take(_ v: any Pickable) {
    let was = spot.node, again = spot.role == v.spot.role; if !again || was !== v.spot.node || paint?.type == 8 { seeks = false }; from = v; spot = v.spot; enter(again: again); asked = false; if was !== spot.node { ground = nil }
    if mode == .custom { let at = focus(); build(); refocus(at) } else { library?.now = follows }; if !entries.isEmpty { offer() }; picker.sync(colour); weigh(); sized() }
  /// What a new color style is for. The words stay while the page for a variable takes the place.
  private var note: NoteField?, reason = ""
  func back() { guard mode == .custom else { return }; let at = focus(); build(); refocus(at); picker.sync(colour); weigh(); sized() }
  /// The selected layer has a paint of this kind, so its row is only late.
  var awaits: Bool { guard let e = editor, let n = e.canvas.selected, let l = spot.paint?.list else { return false }; return !e.paints(n, l).isEmpty }
  /// Colours of sets are other ones now, as in another mode.
  func reread() { guard let e = editor, hasLibrary else { return }; LibraryEntry.read(e, spot.node, styles: spot.wear != nil) { [weak self] l in guard let self else { return }; entries = l; arrived = true; offer(true) } }
  func follow() { if !isGradient { picker.sync(from.chosen) } }
  func closed() { guard let e = editor, spot.paint != nil, spot.loose == nil else { return }; e.work.open = nil; e.work.stop = 0; e.showKnobs() }

  private func with(_ c: NSColor) -> [([CGFloat], CGFloat)] { Stops.colouring(paint?.stops ?? stops, editor?.work.stop ?? 0, c.parts) }
  private func tried(_ c: NSColor) { if isGradient { let s = with(c); strip?.stops = s; tell(s); attempt(.stops(spot.paint!.at, s)) } else { from.show(picked: c) } }
  private func done(_ c: NSColor, _ old: NSColor) { if isGradient, let p = spot.paint, let n = spot.node { editor?.setStops(n, p.list, p.at, with(c)) } else { from.finish(picked: c, from: old) } }

  // MARK: Laying it out

  private func build() {
    top.removeFromSuperview(); top = Flipped(frame: NSRect(x: 0, y: 0, width: Self.wide, height: Self.head)); addSubview(top)
    func put(_ v: NSView, _ x: CGFloat, _ w: CGFloat, _ h: CGFloat = 24) { v.frame = NSRect(x: x, y: (Self.head - h) / 2, width: w, height: h); top.addSubview(v) }
    if mode == .make { put(Button("", icon: "chevron.left", .ghost, help: "Back") { [weak self] in self?.mode = .custom }, 8, 24); put(title(makes == 0 ? "New color style" : "New color variable"), 36, 150, 16) }
    else if hasLibrary { let t = Segmented([.init("Custom"), .init("Libraries")], index: mode == .custom ? 0 : 1, help: "Where the color comes from"); t.tabs = true; t.pick = { [weak self] i in self?.mode = i == 0 ? .custom : .library }; put(t, 8, t.intrinsicContentSize.width) } else { put(title("Color"), 16, 150, 16) }
    if mode != .make, hasLibrary, spot.loose?.onLayers != false { put(Button("", icon: "plus", .ghost, help: "Create style or variable") { [weak self] in guard let self else { return }; makes = spot.wear != nil && (isGradient || paint?.type != 0) ? 0 : makes == 0 && spot.wear == nil ? 1 : makes; mode = .make }, Self.wide - 60, 24) }
    put(Button("", icon: "xmark", .ghost, help: "Close (Esc)") { [weak self] in self?.window?.close() }, Self.wide - 32, 24)
    if mode != .custom || !isGradient { unmix() }
    if picker.superview === body, mode != .custom || isGradient { picker.removeFromSuperview() }; body.subviews.filter { $0 !== picker }.forEach { $0.removeFromSuperview() }; rows = nil; strip = nil; places = []; line = nil; library = nil; name = nil; note = nil; if mode != .make { reason = "" }
    var y: CGFloat = 0
    switch mode {
    case .library: let l = LibraryTab(editor!, now: follows, spot) { [weak self] in self?.use($0) }; library = l; offer(true); l.frame = NSRect(x: 0, y: 0, width: Self.wide - 2, height: 430); body.addSubview(l); y = 430
      DispatchQueue.main.async { [weak self, weak l] in if let i = l?.input, self?.window?.isKeyWindow == true { self?.window?.makeFirstResponder(i) } }
    case .make: y = maker()
    case .custom:
      let l = custom(); if !l.isEmpty { let s = NSStackView(views: l); s.orientation = .vertical; s.alignment = .leading; s.spacing = 0; for x in l { x.widthAnchor.constraint(equalTo: s.widthAnchor).isActive = true }; body.addSubview(s); s.translatesAutoresizingMaskIntoConstraints = false; NSLayoutConstraint.activate([s.leadingAnchor.constraint(equalTo: body.leadingAnchor, constant: -1), s.topAnchor.constraint(equalTo: body.topAnchor), s.widthAnchor.constraint(equalToConstant: Self.wide)]); rows = s; y = s.fittingSize.height }
      if !seeks, [nil, .colour].contains(paint?.part) { if picker.superview !== body { body.addSubview(picker) }; picker.setFrameOrigin(NSPoint(x: -1, y: y - (line == nil ? 0 : 4))); y = picker.frame.maxY } else { if isGradient, !seeks { if mixing { blend() } } else { picker.removeFromSuperview() }; y += 12 } }
    body.frame = NSRect(x: 0, y: 0, width: Self.wide - 2, height: y); wanted = NSSize(width: Self.wide, height: Self.head + y + 1); if window == nil { setFrameSize(wanted) }; place(); body.scroll(.zero); needsDisplay = true; weigh() }
  /// Opens the window for the color that is chosen in the gradient.
  private func mix(_ typing: Bool = false) { mixing = true; blend(); if typing { DispatchQueue.main.async { [weak self] in self?.picker.type() } } }
  private func blend() {
    let v = Flipped(frame: .zero); var y: CGFloat = 0; line = nil; if isOnSight { let l = contrast(); body(l, in: v, &y) }
    picker.removeFromSuperview(); v.addSubview(picker); picker.setFrameOrigin(NSPoint(x: 0, y: y - (line == nil ? 0 : 4))); v.frame = NSRect(x: 0, y: 0, width: Self.wide, height: picker.frame.maxY); beside(v, v.frame.height); weigh() }
  private func body(_ l: NSView, in v: NSView, _ y: inout CGFloat) { l.translatesAutoresizingMaskIntoConstraints = false; v.addSubview(l); NSLayoutConstraint.activate([l.leadingAnchor.constraint(equalTo: v.leadingAnchor), l.topAnchor.constraint(equalTo: v.topAnchor), l.widthAnchor.constraint(equalToConstant: Self.wide)]); y = l.fittingSize.height }
  private func unmix() { if mixing { mixing = false; line = nil; beside(nil, 0) } }
  /// That window was closed.
  func stopped() { mixing = false; if isGradient { line = nil; picker.removeFromSuperview() } }
  /// The button at its top, for the contrast of that color.
  func sightButton() -> Button? { spot.seen ? sight() : nil }
  private func title(_ s: String) -> NSTextField { let t = NSTextField(labelWithString: s); t.font = UI.font(11, .semibold); t.textColor = UI.ink; return t }
  /// A row with room at its sides.
  static func inset(_ v: NSView, top: CGFloat = 0, _ left: CGFloat = 16, _ right: CGFloat = 16, bottom: CGFloat = 0) -> NSView {
    let b = NSView(); v.translatesAutoresizingMaskIntoConstraints = false; b.addSubview(v); NSLayoutConstraint.activate([v.leadingAnchor.constraint(equalTo: b.leadingAnchor, constant: left), v.trailingAnchor.constraint(equalTo: b.trailingAnchor, constant: -right), v.topAnchor.constraint(equalTo: b.topAnchor, constant: top), v.bottomAnchor.constraint(equalTo: b.bottomAnchor, constant: -bottom)]); return b }
  static func thin() -> NSView { let v = NSView(); v.fill(UI.line); v.heightAnchor.constraint(equalToConstant: 1).isActive = true; return v }
  static func column(_ v: [NSView], _ gap: CGFloat = 8) -> NSStackView { let s = NSStackView(views: v); s.orientation = .vertical; s.alignment = .leading; s.spacing = gap; for x in v { x.widthAnchor.constraint(equalTo: s.widthAnchor).isActive = true }; return s }
  static func bar(_ v: [NSView], wide: NSView? = nil, _ gap: CGFloat = 2) -> NSStackView { wide?.setContentHuggingPriority(.init(1), for: .horizontal); let s = NSStackView(views: v); s.distribution = .fill; s.spacing = gap; return s }
  override func draw(_ r: NSRect) { UI.line.setFill(); NSRect(x: 1, y: Self.head - 1, width: bounds.width - 2, height: 1).fill() }
  // The top moves the window, wherever nothing else is.
  override func hitTest(_ p: NSPoint) -> NSView? { let v = super.hitTest(p); return v === top || v is NSTextField && v?.superview === top ? self : v }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  override func mouseDown(with e: NSEvent) { let p = convert(e.locationInWindow, from: nil); (window as? PaintWindow)?.hold(p.y < Self.head ? e.locationInWindow : nil) }
  override func mouseDragged(with e: NSEvent) { (window as? PaintWindow)?.pull(e.locationInWindow) }
  override func mouseUp(with e: NSEvent) { (window as? PaintWindow)?.hold(nil) }
  /// The place of the field that has the keyboard among the rows, to give it back once they were made anew.
  private func focus() -> [Int]? {
    var v = window?.firstResponder as? NSView; if let t = v as? NSTextView, t.isFieldEditor { v = t.delegate as? NSView }; guard let rows, let f = v, f.isDescendant(of: rows) else { return nil }
    var way: [Int] = []; while let k = v, k !== rows { guard let p = k.superview, let i = p.subviews.firstIndex(of: k) else { return nil }; way.append(i); v = p }; return way.reversed() }
  private func refocus(_ way: [Int]?) { guard let way, var v = rows else { return }; for i in way { guard v.subviews.indices.contains(i) else { break }; v = v.subviews[i] }; window?.makeFirstResponder(v !== rows && v.acceptsFirstResponder ? v : picker.superview === body ? picker.area : strip) }

  private func custom() -> [NSView] {
    var out: [NSView] = []
    if let p = paint, let at = spot.paint?.at, let n = spot.node, let e = editor, let list = spot.paint?.list {
      let kinds: [(String, String, Bool, () -> Void)] = [("square.fill", "Solid", p.type == 0, { [weak self] in self?.apply(.kind(at, 0)) }), ("tern.gradient", "Gradient", p.isGradient, { [weak self] in self?.apply(.kind(at, 1)) }),
        ("square.grid.3x3.fill", "Pattern", p.type == 8, {}), ("photo", "Image", p.type == 5, { [weak self, weak e] in guard let w = self?.spot.loose else { e?.plainPicture(n, list, at); return }; if !w.onLayers, let q = PlainPicture.photo { w.change(picture: .use(q)); self?.back() } else { e?.choosePicture(for: w) } })]
      var l: [NSView] = []; for (icon, help, on, run) in kinds.prefix(spot.loose?.plain == true ? 2 : 4) { var b: Button!; let on = seeks ? icon.hasPrefix("square.grid") : on; b = Button("", icon: icon, .ghost, help: help) { [weak self] in guard let self, !on else { return }; if icon.hasPrefix("square.grid") { seeks = true; back(); return }; let was = seeks; seeks = false; if was, (icon == "square.fill") == (p.type == 0), (icon == "tern.gradient") == p.isGradient, (icon == "photo") == (p.type == 5) { back() } else { run() } }; b.lies = on; b.setAccessibilityValue(on ? "Selected" : nil); l.append(b) }
      let gap = NSView(); var mix: Button!; mix = Button("", icon: "drop", .ghost, help: "Blend mode: \(Blend.name(p.blend))") { [weak self] in
        MenuList.show(BlendMenu.entries([max(p.blend, 1)], tries: { [weak self] i in if let w = self?.spot.loose { if w.onLayers { w.attempt(.blend(at, i)) }; return }; let l = e.meant(n); e.hands.attempt(l) { g in try g.scene.change(l.map { ($0, [.paint(list, .blend(at, i))]) }) } }, pick: { self?.apply(.blend(at, $0)) }), from: mix.bounds, in: mix) { [weak e] in e?.hands.stop() } }; mix.chosen = p.blend > 1
      l += [gap, mix]; if spot.seen, p.type == 0 { l.append(sight()) }; out += [Self.inset(Self.bar(l, wide: gap, 4), top: 8, 8, 8, bottom: 7), Self.thin()] }
    else if spot.seen, spot.node != nil { let t = title("Contrast"); out += [Self.inset(Self.bar([t, sight()], wide: t), top: 8, 16, 8, bottom: 7), Self.thin()] }
    if seeks { out.append(Self.inset(Self.column(source(nil)), top: 12, bottom: 4)); return out }
    if isOnSight, !isGradient { out.append(contrast()) }
    guard let p = paint, let n = spot.node, let list = spot.paint?.list, let at = spot.paint?.at, let e = editor else { return out }
    func rows(_ l: [NSView]) { out.append(Self.inset(Self.column(l), top: 12, bottom: 4)) }
    switch p.part { case .colour: break; case .gradient: out += gradient(p, n, list, at, e); case .picture: rows(e.pictureSettings(n, list, at, p, for: spot.loose)); case .pattern: rows(pattern(p, at))
    case .kept: let t = NSTextField(wrappingLabelWithString: p.type == 7 ? "Fugma shows the first picture of a video, but can't play or change it." : p.type == 10 ? "This is a shader. Fugma keeps it as it is, but can't show or change it." : "Fugma keeps this kind of paint as it is, but can't change it."); t.font = UI.font(11); t.textColor = UI.dim; t.preferredMaxLayoutWidth = 208; rows([t]) }
    return out }
  /// How well the color stands out, over the area.
  private func contrast() -> NSView {
    let l = ContrastLine(); line = l; l.fix = { [weak self] in self?.correct() }; var set: Button!; set = Button("", icon: "slider.horizontal.3", .ghost, help: "What the contrast has to reach") { [weak self] in guard let self else { return }; MenuList.show(levels(), from: set.bounds, in: set) }; return Self.inset(Self.bar([l, set], wide: l, 4), top: 12, 16, 8) }

  // MARK: Gradients

  private func gradient(_ p: Paint, _ n: Node, _ list: PaintList, _ i: Int, _ e: Editor) -> [NSView] {
    let kind = Dropdown(help: "Kind of gradient"); kind.items = Array(Editor.kinds.dropFirst()); kind.index = p.type - 1; kind.pick = { [weak self] k in self?.apply(.kind(i, k + 1)) }
    let flip = Button("", icon: "arrow.left.arrow.right", .ghost, help: "Flip gradient") { [weak self, weak e] in guard let e, let s = self?.paint?.stops else { return }; let f = Stops.flipped(s, e.work.stop); e.work.stop = f.at; e.setStops(n, list, i, f.stops) }
    let turn = Button("", icon: "rotate.right", .ghost, help: "Rotate gradient") { [weak self] in if let t = self?.paint?.transform { self?.apply(.transform(i, Stops.turned(t))) } }
    let b = StopBar(p.stops, at: e.work.stop); strip = b; stops = p.stops; e.work.bar = b; e.work.showStop = { [weak self] in guard let self, let e = editor else { return }; choose(e.work.stop) }
    b.chosen = { [weak self] k in self?.choose(k) }; b.preview = { [weak self] s in self?.attempt(.stops(i, s)); self?.tell(s) }; b.commit = { [weak e] s in e?.setStops(n, list, i, s) }; b.remove = { [weak self] in self?.remove(self?.editor?.work.stop ?? 0) }; b.twice = { [weak self, weak e] in guard let e, let s = self?.paint?.stops, s.count > 1 else { return }; e.setStops(n, list, i, Stops.even(s)) }
    let words = title("Stops"), add = Button("", icon: "plus", .ghost, help: "Add a color in the widest gap") { [weak self, weak e] in guard let e, let s = self?.paint?.stops else { return }; let a = Stops.adding(s); e.work.stop = a.at; e.setStops(n, list, i, a.stops) }
    var l: [NSView] = []; for (k, s) in p.stops.enumerated() { l.append(row(k, s, p, n, list, i, e)) }
    let col = Self.column(l, 0); var all: NSView = col; let most = 6
    if l.count > most { let f = Flipped(), box = PanelScroll(); box.drawsBackground = false; box.hasVerticalScroller = true; box.verticalScroller = SlimScroller(); box.scrollerStyle = .overlay; col.translatesAutoresizingMaskIntoConstraints = false; f.translatesAutoresizingMaskIntoConstraints = false; f.addSubview(col); box.documentView = f
      NSLayoutConstraint.activate([col.leadingAnchor.constraint(equalTo: f.leadingAnchor), col.topAnchor.constraint(equalTo: f.topAnchor), col.widthAnchor.constraint(equalToConstant: Self.wide), f.widthAnchor.constraint(equalToConstant: Self.wide), f.bottomAnchor.constraint(equalTo: col.bottomAnchor), f.topAnchor.constraint(equalTo: box.contentView.topAnchor), f.leadingAnchor.constraint(equalTo: box.contentView.leadingAnchor), box.heightAnchor.constraint(equalToConstant: 32 * CGFloat(most) + 14)]); all = box }
    let gap = NSView(); kind.widthAnchor.constraint(equalToConstant: 96).isActive = true
    return [Self.inset(Self.bar([kind, gap, flip, turn], wide: gap, 4), top: 12, 16, 8), Self.inset(b, top: 8, 4, 4), Self.inset(Self.bar([words, add], wide: words), top: 12, 16, 8, bottom: 8), all] }
  private func row(_ k: Int, _ s: ([CGFloat], CGFloat), _ p: Paint, _ n: Node, _ list: PaintList, _ i: Int, _ e: Editor) -> NSView {
    let at = Field("", suffix: "%", range: 0...100, help: "Place along the gradient"), f = ColorField(); at.value = Field.text((Double(s.1) * 100).rounded()); at.widthAnchor.constraint(equalToConstant: 48).isActive = true; let line = StopRow()
    let send = { [weak self, weak e] (x: CGFloat) in guard let e, let now = self?.paint?.stops, now.indices.contains(k) else { return }; e.work.stop = k; let m = Stops.moving(now, k, to: x); e.work.stop = m.at; e.setStops(n, list, i, m.stops) }
    at.commit = { if let v = Double($0) { send(CGFloat(v) / 100) } }
    f.room.constant = 44; f.swatch.widthAnchor.constraint(equalToConstant: 24).isActive = true; f.set(NSColor(s.0).withAlphaComponent(1), enabled: true); f.alpha.value = Field.text((Double(s.0[3]) * 100).rounded())
    let put = { [weak self, weak e] (c: [CGFloat]) in guard let e, let now = self?.paint?.stops, now.indices.contains(k) else { return }; e.work.stop = k; e.setStops(n, list, i, Stops.colouring(now, k, c)) }
    f.commit = { put($0.parts) }; f.pick = { put(Array($0.parts.prefix(3))) }; f.alpha.commit = { [weak self] t in if let v = Double(t), let c = self?.paint?.stops, c.indices.contains(k) { put(Array(c[k].0.prefix(3)) + [CGFloat(v) / 100]) } }
    f.source = e.tag(p.link(stop: k), s.0) { [weak self] in self?.apply(.followStop(i, k, nil)) }
    f.swatch.tapped = { [weak self] clicks in self?.choose(k); self?.mix(clicks > 1) }; f.name.open = { [weak self] in self?.choose(k); self?.mode = .library }; line.chosen = k == e.work.stop; line.press = { [weak self] in self?.choose(k) }
    let less = Button("", icon: "minus", .ghost, help: "Remove color") { [weak self] in self?.remove(k) }; less.isEnabled = p.stops.count > 2; places.append((at, f, line))
    line.hold(Self.bar([at, f, less], wide: f, 8)); return line }
  private func choose(_ k: Int) { guard let e = editor, let s = strip?.stops ?? paint?.stops, s.indices.contains(k) else { return }; e.work.stop = k; strip?.at = k; picker.sync(NSColor(s[k].0)); for (i, p) in places.enumerated() { p.row.chosen = i == k }; e.work.knobs?.needsDisplay = true }
  private func remove(_ k: Int) { guard let e = editor, let p = spot.paint, let n = spot.node, let r = Stops.removing(paint?.stops ?? [], k) else { NSSound.beep(); return }; e.work.stop = r.at; e.setStops(n, p.list, p.at, r.stops) }
  /// The rows follow while something is dragged.
  private func tell(_ s: [([CGFloat], CGFloat)]) { guard s.count == places.count else { return }; for (r, x) in zip(places, s) { r.place.value = Field.text((Double(x.1) * 100).rounded()); if r.colour.source == nil { r.colour.show(NSColor(x.0)) } } }

  // MARK: Patterns

  /// Pattern was chosen, but not yet what it repeats. The paint stays what it was until then.
  private var seeks = false
  /// The row that says which layer a pattern repeats. A press lets one click it on the canvas.
  private func source(_ now: String?) -> [NSView] {
    let b = Button(now ?? "Select source", icon: now == nil ? "scope" : "square.on.square", now == nil ? .primary : .secondary, help: now == nil ? "Then click the layer to repeat on the canvas" : "The repeated layer. Click to select another") { [weak self] in self?.seek() }; b.setContentCompressionResistancePriority(.init(1), for: .horizontal); if now != nil { return [Setting("Source", b, wide: 120)] }
    let t = NSTextField(wrappingLabelWithString: "A pattern repeats another layer of this page. Select its source, then click that layer on the canvas."); t.font = UI.font(11); t.textColor = UI.dim; t.preferredMaxLayoutWidth = 208; return [t, b] }
  private func seek() {
    guard let e = editor, let g = e.engine, let n = spot.node, let at = spot.paint?.at else { return }
    LayerPick(e, "Click the layer to repeat", can: { k in g.sync { ["CANVAS", "SECTION"].contains(k.p.type ?? "") || (k.p.size?.width ?? 0) <= 0 || (k.p.size?.height ?? 0) <= 0 ? Refusal("This layer can't be repeated") : g.scene.obstacle(pattern: g.scene.guid(of: k.index), in: n) } }, over: { [weak self] in self?.window?.makeKey() }) { [weak self] k in guard let self else { return }; seeks = false; apply(.pattern(at, .source(g.sync { g.scene.guid(of: k.index) }))) }.begin() }
  private func pattern(_ p: Paint, _ i: Int) -> [NSView] {
    guard let w = p.pattern, let e = editor, let g = e.engine else { return [] }; let what = g.sync { g.scene.position(w.source).map(g.scene.title) }
    let how = Segmented([.init(icon: "square.grid.3x3", help: "Rows and columns"), .init(icon: "rectangle.split.3x1", help: "Every other row moved half a step"), .init(icon: "rectangle.split.1x2", help: "Every other column moved half a step")], index: w.kind, help: "How the copies lie"); how.pick = { [weak self] k in self?.apply(.pattern(i, .kind(k))) }
    func number(_ c: String, _ v: CGFloat, _ r: ClosedRange<Double>, _ help: String, _ f: @escaping (CGFloat) -> PatternChange) -> Field { let q = Field(c, suffix: "%", range: r, help: help); q.value = Field.text(Double(v) * 100); q.commit = { [weak self] in if let v = Double($0) { self?.apply(.pattern(i, f(CGFloat(v) / 100))) } }; q.scrubbing = { [weak self] in self?.attempt(.pattern(i, f(CGFloat($0) / 100))) }; q.scrubbed = { [weak self] in self?.apply(.pattern(i, f(CGFloat($0) / 100))) }; return q }
    func side(_ icons: [String], _ names: [String], _ at: Int, _ help: String, _ f: @escaping (Int) -> PatternChange) -> Segmented { let s = Segmented(zip(icons, names).map { .init(icon: $0, help: $1) }, index: at, help: help); s.pick = { [weak self] k in self?.apply(.pattern(i, f(k))) }; return s }
    return source(what ?? "Missing layer") + [Setting("Tile type", how, wide: 120), Setting("Scale", number("", p.scale, 1...10_000, "Size of the copies") { .scale($0) }, wide: 120), Setting("Spacing", number("X", w.gap.x, -95...1000, "Space across, as a part of one copy") { .gap(x: $0, y: nil) }, wide: 120), Setting("", number("Y", w.gap.y, -95...1000, "Space down, as a part of one copy") { .gap(x: nil, y: $0) }, wide: 120),
      Setting("Alignment", side(["align.horizontal.left", "align.horizontal.center", "align.horizontal.right"], ["From the left", "Around the middle", "Up to the right"], w.across, "Where the copies start across") { .across($0) }, wide: 120), Setting("", side(["align.vertical.top", "align.vertical.center", "align.vertical.bottom"], ["From the top", "Around the middle", "Up to the bottom"], w.down, "Where the copies start down") { .down($0) }, wide: 120)] }

  // MARK: Contrast

  private static var on: Bool { get { Share.store.bool(forKey: "contrastOn") } set { Share.store.set(newValue, forKey: "contrastOn") } }
  private static var rule: ContrastRule { get { ContrastRule(strict: Share.store.bool(forKey: "contrastStrict"), kind: ContrastRule.Kind(rawValue: Share.store.integer(forKey: "contrastKind")) ?? .auto) } set { Share.store.set(newValue.strict, forKey: "contrastStrict"); Share.store.set(newValue.kind.rawValue, forKey: "contrastKind") } }
  private var isOnSight: Bool { Self.on && spot.seen && spot.node != nil && (paint == nil || paint!.type == 0 || isGradient) }
  private func sight() -> Button { let b = Button("", icon: "circle.lefthalf.filled", .ghost, help: "Check the contrast") { [weak self] in guard let self else { return }; Self.on.toggle(); if isGradient { if mixing { blend() } } else { build(); sized() } }; b.chosen = Self.on; return b }
  private func levels() -> [MenuEntry] {
    let r = Self.rule, k = r.settled(spot.node); func put(_ n: ContrastRule) -> () -> Void { { [weak self] in Self.rule = n; self?.weigh() } }
    func need(_ strict: Bool) -> String { Field.text(ContrastRule(strict: strict, kind: r.kind).least(k)) + " : 1" }
    return [.header("Category")] + ContrastRule.Kind.allCases.map { c in MenuEntry(c == .auto ? "\(c.title) (\(k.title))" : c.title, checked: r.kind == c, run: put(.init(strict: r.strict, kind: c))) }
      + [.separator, .header("Level"), MenuEntry("AA · Essential (\(need(false)))", checked: !r.strict, run: put(.init(strict: false, kind: r.kind))), MenuEntry("AAA · Highest (\(need(true)))", checked: r.strict, enabled: k != .graphics, run: put(.init(strict: true, kind: r.kind)))] }
  /// Compares the colour with what lies behind the layer, and shows it.
  private func weigh() {
    guard mode == .custom, isOnSight, let n = spot.node, let line else { picker.area.field = nil; return }; let r = Self.rule, kind = r.settled(n)
    if !asked { asked = true; editor?.helpers.beside("backdrop", { g, pause in Painter(g.scene, g.archive).backdrop(n, pause) }) { [weak self] b in guard let self, spot.node === n else { return }; ground = b; weigh() } }
    guard let g = ground else { line.ratio = nil; line.kind = ""; line.why = "Looking at what lies behind"; picker.area.field = nil; return }
    let c = picker.value, f = ContrastField(hue: c.h, alpha: c.a * (n.p.opacity ?? 1), ground: g.rgb, least: r.least(kind)), own = ColourCode.rgb(c.h, c.s, c.b), rounded = own.map { ($0 * 255).rounded() / 255 }, v = Contrast(ContrastField.ratio(rounded, f.alpha, on: g.rgb), large: false)
    picker.area.field = f; line.ratio = v.shown; line.passes = f.passes(rounded); line.level = r.level(kind); line.kind = kind.title; line.both = (picker.value.color.withAlphaComponent(1), NSColor(srgbRed: g.rgb[0], green: g.rgb[1], blue: g.rgb[2], alpha: 1))
    line.why = "#\(ColourCode.hex(own)) on #\(ColourCode.hex(g.rgb))\(g.varies ? ", the most common color behind it" : "")\n" + (line.passes ? "Enough" : "Press the mark for the nearest color that is enough") + ": \(line.level) for \(kind.title.lowercased()) asks for \(Field.text(f.least)) : 1" }
  private func correct() {
    guard let f = picker.area.field else { return }; let c = picker.value
    guard let q = f.nearest(c.s, c.b) else { editor?.say(Refusal(c.a < 0.999 ? "No shade of this hue stands out enough while it is this see-through" : "No shade of this hue stands out enough here")); return }
    picker.change { $0.s = q.s; $0.b = q.b }; picker.finish() }

  // MARK: Styles and variables

  private func use(_ x: LibraryEntry) { if let s = x.style { spot.wear?(s) } else if isGradient, let at = spot.paint?.at { apply(.followStop(at, editor?.work.stop ?? 0, x.id)) } else if let w = spot.loose { if w.fill?.paint.type != 0 { w.change(.kind(0, 0)) }; w.change(.follow(0, x.id)); back() } else if let p = paint, p.type != 0, let n = spot.node, let l = spot.paint { editor?.apply(n, [.paint(l.list, .kind(l.at, 0)), .paint(l.list, .follow(l.at, x.id))]) } else { spot.follow?(x.id) } }
  /// Takes over the style or variable a picked color comes from. False where neither can be used.
  private func wears(_ o: ColorOrigin) -> Bool {
    switch o.kind {
    case .style(let t): guard let f = spot.wear else { return false }; f(t)
    case .variable(let g): if isGradient, let at = spot.paint?.at { apply(.followStop(at, editor?.work.stop ?? 0, g)) } else if let f = spot.follow { f(g) } else { return false } }
    return true }
  private func maker() -> CGFloat {
    let both = spot.wear != nil && spot.follow != nil && (paint == nil || paint!.type == 0 || isGradient); var l: [NSView] = []; if !both { makes = spot.wear == nil ? 1 : 0 }
    if both { let t = Segmented([.init("Style"), .init("Variable")], index: makes, help: "What to make"); t.pick = { [weak self] i in guard let self, let old = name?.stringValue else { return }; reason = note?.written ?? reason; makes = i; build(); name?.stringValue = old; sized() }; l.append(t) }
    let f = Field("", numeric: false, help: "Name, or Folder / Name"); f.placeholder = "Folder / Name"; name = f.subviews.compactMap { $0 as? NSTextField }.first(where: \.isEditable); l.append(Setting("Name", f, wide: 144))
    if makes == 0 { let n = NoteField(reason, blank: "What’s it for?"); n.setAccessibilityLabel("What this style is for"); note = n; l.append(Setting("Description", n, wide: 144)) }
    let c = colour, p = paint, whole = makes == 0, source = NameTag(); source.isEnabled = false; source.alphaValue = 1; source.source = ColourTag(id: 0, name: whole && isGradient ? "Gradient" : whole && p?.type == 5 ? "Image" : whole && p?.type == 8 ? "Pattern" : ColourCode.text(c.parts, c.alphaComponent, .hex))
    source.toolTip = "Its value"; source.sample = { r in if whole, let p, p.isGradient { Editor.paintSample(p, r) } else { let o = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4); Checker.split(c, o, r); UI.lineHover.setStroke(); o.stroke() } }; l.append(Setting(whole ? "Color" : "Value", source, wide: 144))
    let go = Button(whole ? "Create style" : "Create variable", .primary) { [weak self] in self?.create() }, gap = NSView(); l.append(Self.bar([gap, go], wide: gap, 8))
    if whole, spot.loose == nil, let e = editor, let at = spot.paint, e.paints(spot.node!, at.list).count > 1 { let t = NSTextField(wrappingLabelWithString: "The style takes all \(e.paints(spot.node!, at.list).count) \(at.list == .fills ? "fills" : "strokes") of this layer."); t.font = UI.font(11); t.textColor = UI.dim; t.preferredMaxLayoutWidth = 208; l.insert(t, at: l.count - 1) }
    let s = Self.column(l, 8); body.addSubview(s); s.translatesAutoresizingMaskIntoConstraints = false; NSLayoutConstraint.activate([s.leadingAnchor.constraint(equalTo: body.leadingAnchor, constant: 15), s.topAnchor.constraint(equalTo: body.topAnchor, constant: 12), s.widthAnchor.constraint(equalToConstant: 208)])
    note?.grew = { [weak self, weak s] in guard let self, let s else { return }; let y = s.fittingSize.height + 28; body.frame.size.height = y; wanted.height = Self.head + y + 1; sized() }
    DispatchQueue.main.async { [weak self] in if let n = self?.name { self?.window?.makeFirstResponder(n) } }
    return s.fittingSize.height + 28 }
  private func create() {
    let t = (name?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty else { NSSound.beep(); if let n = name { window?.makeFirstResponder(n) }; return }; guard let e = editor else { return }
    if let h = spot.loose as? SelectionPaint { let words = note?.written ?? "", k = e.work.stop, at = isGradient ? k : nil, c = colour.parts; mode = .custom; if makes == 0 { h.style(t, words) } else { h.variable(t, c, stop: at) }; return }
    if makes == 0, let n = spot.node, let p = spot.paint { let words = note?.written ?? ""; mode = .custom; let rest = e.picked.filter { $0 !== n }, slot: StyleSlot = p.list == .fills ? .fill : .stroke; e.styled { g in var d = try g.scene.draft(slot, from: n); d.name = t; d.note = words; return (try g.scene.newStyle(d, for: [n] + rest, slot).0, nil) }; StyleDesk.of(e)?.read {} }
    else { let c = colour.parts, l = e.picked, at = spot.paint, k = e.work.stop, grad = isGradient, follow = spot.follow; mode = .custom
      if let at { e.makeVariable(t, c) { g in l.map { ($0, [.paint(at.list, grad ? .followStop(at.at, k, g) : .follow(at.at, g))]) } } } else { e.makeVariable(t, c, { _ in [] }) { follow?($0) } } } }
}

/// One color of a gradient in the list. The one that is chosen has a blue ground from side to side.
final class StopRow: NSView {
  var chosen = false { didSet { if chosen != oldValue { needsDisplay = true } } }; var press: () -> Void = {}
  func hold(_ v: NSView) { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v); NSLayoutConstraint.activate([v.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), v.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8), v.topAnchor.constraint(equalTo: topAnchor, constant: 4), v.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4)]) }
  override func draw(_ r: NSRect) { if chosen { UI.tint.setFill(); bounds.fill() } }
  override func mouseDown(with e: NSEvent) { press() }
}

/// The small window one color of a gradient is mixed in. It stands beside the window with the gradient and goes with it.
final class StopWindow: NSPanel {
  private weak var by: PaintWindow?; private let page: Page; private var drag: NSPoint?; var gone: () -> Void = {}; private static let head: CGFloat = 40, wide: CGFloat = 240
  override var canBecomeKey: Bool { true }
  override func selectNextKeyView(_ s: Any?) { walk(1) }
  override func selectPreviousKeyView(_ s: Any?) { walk(-1) }
  private final class Page: NSView {
    var body: NSView?; override var isFlipped: Bool { true }
    override func draw(_ r: NSRect) { UI.line.setFill(); NSRect(x: 1, y: StopWindow.head - 1, width: bounds.width - 2, height: 1).fill() }
    override func hitTest(_ p: NSPoint) -> NSView? { let v = super.hitTest(p); return v is NSTextField && v?.superview === self ? self : v }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    private var home: StopWindow? { window as? StopWindow }
    override func mouseDown(with e: NSEvent) { home?.drag = convert(e.locationInWindow, from: nil).y < StopWindow.head ? e.locationInWindow : nil }
    override func mouseDragged(with e: NSEvent) { guard let w = home, let d = w.drag else { return }; let p = e.locationInWindow, r = Popup.room(w.by, w.frame), o = NSPoint(x: w.frame.minX + p.x - d.x, y: w.frame.minY + p.y - d.y); w.setFrameOrigin(NSPoint(x: max(r.minX, min(o.x, r.maxX - w.frame.width)), y: max(r.minY, min(o.y, r.maxY - w.frame.height)))) }
    override func mouseUp(with e: NSEvent) { home?.drag = nil }
  }
  init(_ w: PaintWindow) {
    by = w; page = Page(frame: NSRect(x: 0, y: 0, width: Self.wide, height: 100)); super.init(contentRect: NSRect(origin: .zero, size: page.frame.size.big), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    isReleasedWhenClosed = false; isOpaque = false; backgroundColor = .clear; hasShadow = true; level = w.level; hidesOnDeactivate = false; let s = Surface(frame: page.frame); page.autoresizingMask = [.width, .height]; s.addSubview(page); contentView = Magnifier(s)
    setAccessibilityLabel("Color of the stop"); setAccessibilityRole(.window); setAccessibilitySubrole(.floatingWindow)
    let t = NSTextField(labelWithString: "Color"); t.font = UI.font(11, .semibold); t.textColor = UI.ink; t.frame = NSRect(x: 16, y: 12, width: 120, height: 16); page.addSubview(t)
    let x = Button("", icon: "xmark", .ghost, help: "Close (Esc)") { [weak self] in self?.close() }; x.frame = NSRect(x: Self.wide - 32, y: 8, width: 24, height: 24); page.addSubview(x)
    if let b = w.picker.sightButton() { b.frame = NSRect(x: Self.wide - 60, y: 8, width: 24, height: 24); page.addSubview(b); sight = b } }
  private var sight: Button?
  func show(_ v: NSView, _ h: CGFloat) {
    page.body?.removeFromSuperview(); page.body = v; v.setFrameOrigin(NSPoint(x: 0, y: Self.head)); page.addSubview(v); let top = frame.maxY; let z = NSSize(width: Self.wide, height: Self.head + h).big; setFrame(NSRect(x: frame.minX, y: top - z.height, width: z.width, height: z.height), display: true); invalidateShadow()
    if let old = sight, let b = by?.picker.sightButton() { b.frame = old.frame; page.replaceSubview(old, with: b); sight = b } }
  /// Beside the other window, at its left when there is room.
  func stand() {
    guard let w = by else { return }; let r = Popup.room(w.host, w.frame), z = frame.size; var x = w.frame.minX - 8 - z.width; if x < r.minX { x = min(w.frame.maxX + 8, r.maxX - z.width) }
    setFrameOrigin(NSPoint(x: x, y: max(r.minY, min(w.frame.maxY - z.height, r.maxY - z.height)))); if !Popup.silent { w.addChildWindow(self, ordered: .above); makeKeyAndOrderFront(nil) } }
  /// Taken away by the other window.
  func leave() { gone = {}; close() }
  override func close() { makeFirstResponder(nil); let w = by, key = isKeyWindow; w?.removeChildWindow(self); super.close(); let g = gone; gone = {}; g(); if key, NSApp.isActive { w?.makeKey() } }
  override func cancelOperation(_ s: Any?) { close() }
  override func keyDown(with e: NSEvent) { if e.keyCode == 53 { close() } else { super.keyDown(with: e) } }
}
