import AppKit
import FigCodec
import IOSurface

/// A color taken from the design, with the style or variable it comes from.
struct Picked { var color: NSColor, origin: ColorOrigin?, at: NSPoint
  /// A plain press takes the color. With Shift it also takes what the color comes from, and with ⌘Shift a new style or variable is made of it.
  enum Way { case color, origin, make }
  var way = Way.color }

/// Picking a color from the design. While it is on it lies over the canvas, and a loupe goes with the pointer: the dots under it, the color in the middle, its value and its name.
/// Outside the app's window the Mac's own loupe takes over.
final class Dropper: NSView {
  static private(set) var current: Dropper?
  /// When a press beside the canvas called it off. The button it was started with then only ends it.
  private static var left = Date.distantPast
  /// How values are written, for all files and kept.
  static var format: ColourCode.Format { get { ColourCode.Format(rawValue: Share.store.integer(forKey: "pickedColorModel")) ?? .hex } set { Share.store.set(newValue.rawValue, forKey: "pickedColorModel") } }
  private static let formats: [ColourCode.Format] = [.hex, .rgb, .hsl, .hsb]
  private unowned let editor: Editor; private var canvas: Canvas { editor.canvas }; private let done: (Picked?) -> Void; let loupe = Loupe()
  private var watch: Any?, spot: NSPoint?, was: (color: [CGFloat], node: ObjectIdentifier?)?, forward = false, pointed: Bool, outside = false, edge: NSTrackingArea?; private(set) var picked: Picked?

  /// Starts picking. `done` comes once: with a color, or nil when it was called off.
  static func start(_ e: Editor, _ done: @escaping (Picked?) -> Void) {
    if let c = current { c.stop(nil); return }; guard Date().timeIntervalSince(left) > 0.5 else { return }; let d = Dropper(e, done); current = d; e.canvas.addSubview(d); if let w = d.window { d.look(d.convert(w.mouseLocationOutsideOfEventStream, from: nil)) } }
  private init(_ e: Editor, _ f: @escaping (Picked?) -> Void) {
    editor = e; done = f; pointed = e.canvas.pointing; super.init(frame: e.canvas.bounds); autoresizingMask = [.width, .height]; wantsLayer = true; layerContentsRedrawPolicy = .onSetNeedsDisplay; e.canvas.pointing = true; loupe.isHidden = true; addSubview(loupe)
    Popup.current?.holding = true; Tooltip.hide(); setAccessibilityElement(true); setAccessibilityRole(.layoutArea); setAccessibilityLabel("Pick a color")
    addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect, .cursorUpdate], owner: self))
    // The keyboard may be in the color window or in a text, so keys are taken wherever they go. A press beside the canvas calls it off and still does what it does.
    watch = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .mouseMoved]) { [weak self] e in guard let self else { return e }; return seen(e) } }
  /// Looks at what happens anywhere in the app. nil when it was for the eyedropper.
  func seen(_ e: NSEvent) -> NSEvent? {
    switch e.type {
    case .keyDown: return key(e) ? nil : e
    case .mouseMoved: beyond(); return e
    default: if e.window !== window || !bounds.contains(convert(e.locationInWindow, from: nil)) || editor.dock.covers(e.locationInWindow) { Self.left = Date(); stop(nil) }; return e } }
  required init?(coder: NSCoder) { nil }
  /// What the card says now, for tests.
  var said: String { loupe.isHidden ? "hidden" : loupe.said }
  deinit { if let w = watch { NSEvent.removeMonitor(w) } }
  /// Ends it. The rest of the app is as it was before.
  func stop(_ p: Picked?) {
    guard Dropper.current === self else { return }; Dropper.current = nil; if let w = watch { NSEvent.removeMonitor(w) }; watch = nil; if let a = edge { window?.contentView?.removeTrackingArea(a) }
    canvas.pointing = pointed; Popup.current?.holding = false; let w = window; removeFromSuperview(); NSCursor.arrow.set(); w?.invalidateCursorRects(for: canvas); done(p) }
  override var isFlipped: Bool { true }
  override var wantsUpdateLayer: Bool { true }
  /// The view moved below it.
  override func updateLayer() { if let s = spot { look(s); DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in if let self, let s = spot { look(s) } } } }
  override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); guard let v = window?.contentView else { return }; let a = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self); v.addTrackingArea(a); edge = a }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  override func resetCursorRects() { addCursorRect(bounds, cursor: canvas.space ? .openHand : PointEditor.dropper) }
  override func cursorUpdate(with e: NSEvent) { PointEditor.dropper.set() }

  // MARK: Pointer

  override func mouseMoved(with e: NSEvent) { look(convert(e.locationInWindow, from: nil)) }
  override func mouseExited(with e: NSEvent) { if e.trackingArea !== edge { spot = nil; loupe.isHidden = true }; beyond() }
  override func mouseDown(with e: NSEvent) { if canvas.hand || canvas.space { forward = true; canvas.mouseDown(with: e); return }; look(convert(e.locationInWindow, from: nil)); take(e.modifierFlags) }
  override func mouseDragged(with e: NSEvent) { if forward { canvas.mouseDragged(with: e) } }
  override func mouseUp(with e: NSEvent) { if forward { forward = false; canvas.mouseUp(with: e) } }
  override func rightMouseDown(with e: NSEvent) { stop(nil) }
  private func take(_ f: NSEvent.ModifierFlags) { guard var p = picked else { NSSound.beep(); return }; p.way = f.contains(.shift) ? f.contains(.command) ? .make : .origin : .color; stop(p) }

  /// Shows what lies under a place of the view. Only what is drawn already counts, so the pointer never waits.
  func look(_ p: NSPoint) {
    guard bounds.contains(p), !editor.dock.covers(convert(p, to: nil)), let k = canvas.keep() else { spot = nil; loupe.isHidden = true; return }; spot = p
    let l = k.dots(around: p, Loupe.across), c = l[l.count / 2], n = under(p), id = n.map { ObjectIdentifier($0) }
    if was == nil || was!.color != c || was!.node != id {
      let color = NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: 1); var path: [Node] = [], k = n; while let q = k, q.p.type != "CANVAS" { path.append(q); k = q.parent }
      // While the design is busy the name comes with the next move.
      if let e = editor.engine, let o = e.now({ e.scene.origin(of: c, in: path) }) { picked = Picked(color: color, origin: o, at: p); was = (c, id) } else { picked = Picked(color: color, origin: nil, at: p); was = nil } }
    picked?.at = p; loupe.show(l, picked!, bounds, p) }
  private func under(_ p: NSPoint) -> Node? { let q = CGPoint(x: canvas.origin.x + p.x / canvas.zoom, y: canvas.origin.y + p.y / canvas.zoom); return canvas.spotted(q) }

  // MARK: Outside the window

  /// The pointer may have left the window. A moment later the Mac's own loupe picks from the rest of the screen.
  private func beyond() {
    guard !outside, isBeyond else { return }; outside = true; DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in guard let self, Dropper.current === self else { return }; guard isBeyond else { outside = false; return }
      loupe.isHidden = true; if let w = watch { NSEvent.removeMonitor(w) }; watch = nil
      NSColorSampler().show { [weak self] c in guard let self else { return }; stop(c?.numbers(in: self.editor.profile).map { Picked(color: $0, origin: nil, at: NSPoint(x: self.bounds.midX, y: self.bounds.midY)) }) } } }
  private var isBeyond: Bool { guard !Driver.hidden, NSApp.isActive, let w = window else { return false }; let p = NSEvent.mouseLocation; return !w.frame.contains(p) && !(w.childWindows ?? []).contains { $0.isVisible && $0.frame.contains(p) } }

  // MARK: Keys

  /// Tab goes to the next way to write a color, Return takes it, Escape calls it off. The space bar and zooming go on working; with any other key it ends first.
  func key(_ e: NSEvent) -> Bool {
    let f = e.modifierFlags.intersection([.command, .option, .control, .shift])
    switch e.keyCode {
    case 53: stop(nil); return true
    case 48: let l = Self.formats, i = l.firstIndex(of: Self.format) ?? 0; Self.format = l[(i + (f.contains(.shift) ? l.count - 1 : 1)) % l.count]; if let s = spot { look(s) }; return true
    case 36, 76: take(f); return true
    case 49, 24, 27, 69, 78: return false
    case 34 where f.isEmpty, 8 where f == .control: stop(nil); return true
    default: if f.contains(.command), e.keyCode == 29 { return false }; stop(nil); return false } }
}

/// The dots around the pointer, much larger, and what the one in the middle is.
final class Loupe: NSView {
  static let across = 11; private static let dot: CGFloat = 9, side = CGFloat(across) * dot, gap: CGFloat = 20
  private var dots: [[CGFloat]] = [], picked: Picked?; private(set) var words = ""
  private let card = NSView()
  init() { super.init(frame: .zero); wantsLayer = true; let s = NSShadow(); s.shadowBlurRadius = 8; s.shadowOffset = NSSize(width: 0, height: -2); s.shadowColor = NSColor.black.withAlphaComponent(0.25); shadow = s }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  override func hitTest(_ p: NSPoint) -> NSView? { nil }
  private var name: String? { picked?.origin?.name }
  var said: String { words + (name.map { " / " + $0 } ?? "") }
  func show(_ d: [[CGFloat]], _ p: Picked, _ room: NSRect, _ at: NSPoint) {
    dots = d; picked = p; words = ColourCode.text(p.color.parts, 1, Dropper.format); let w = min(max(Self.side + 12, width(words, UI.font(11, .medium)) + 44, name.map { width($0, UI.font(11)) + 44 } ?? 0), 240), h = Self.side + 12 + 24 + (name == nil ? 0 : 20) + 8
    // Right below the pointer, or on its other side where there is no room.
    let x = at.x + Self.gap + w > room.maxX ? at.x - Self.gap - w : at.x + Self.gap, y = at.y + Self.gap + h > room.maxY ? at.y - Self.gap - h : at.y + Self.gap; frame = NSRect(x: x.rounded(), y: y.rounded(), width: w.rounded(.up), height: h); isHidden = false; needsDisplay = true
    superview?.setAccessibilityValue(words + (name.map { ", " + $0 } ?? "")) }
  override func draw(_ r: NSRect) {
    guard let picked, dots.count == Self.across * Self.across else { return }; let o = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8); UI.popover.setFill(); o.fill(); UI.popoverEdge.setStroke(); o.stroke()
    let a = NSRect(x: ((bounds.width - Self.side) / 2).rounded(), y: 6, width: Self.side, height: Self.side); NSGraphicsContext.saveGraphicsState(); NSBezierPath(roundedRect: a, xRadius: 5, yRadius: 5).addClip()
    for (i, c) in dots.enumerated() { NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: 1).seen.setFill(); NSRect(x: a.minX + CGFloat(i % Self.across) * Self.dot, y: a.minY + CGFloat(i / Self.across) * Self.dot, width: Self.dot, height: Self.dot).fill() }
    NSColor.gray.withAlphaComponent(0.18).setFill(); for i in 1..<Self.across { let k = CGFloat(i) * Self.dot; NSRect(x: a.minX + k, y: a.minY, width: 0.5, height: Self.side).fill(); NSRect(x: a.minX, y: a.minY + k, width: Self.side, height: 0.5).fill() }
    NSGraphicsContext.restoreGraphicsState(); let edge = NSBezierPath(roundedRect: a.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5); UI.popoverEdge.setStroke(); edge.stroke()
    // The dot that is taken stands out on every color.
    let m = NSRect(x: a.minX + CGFloat(Self.across / 2) * Self.dot, y: a.minY + CGFloat(Self.across / 2) * Self.dot, width: Self.dot, height: Self.dot); for (k, c) in [(CGFloat(-1.5), NSColor.black), (-0.5, .white)] { let p = NSBezierPath(rect: m.insetBy(dx: k, dy: k)); p.lineWidth = 1; c.setStroke(); p.stroke() }
    let y = a.maxY + 4, s = NSBezierPath(roundedRect: NSRect(x: 12.5, y: y + 5.5, width: 13, height: 13), xRadius: 3, yRadius: 3); picked.color.seen.setFill(); s.fill(); UI.popoverEdge.setStroke(); s.stroke(); write(words, UI.font(11, .medium), UI.ink, in: NSRect(x: 32, y: y, width: bounds.width - 40, height: 24))
    if let name { Icons.image(picked.origin?.isStyle == true ? "circle.grid.2x2" : "hexagon", 11, UI.dim)?.paint(in: NSRect(x: 8, y: y + 22, width: 22, height: 20)); write(name, UI.font(11), UI.dim, in: NSRect(x: 32, y: y + 22, width: bounds.width - 40, height: 20)) } }
  private func write(_ t: String, _ f: NSFont, _ c: NSColor, in r: NSRect) { let p = NSMutableParagraphStyle(); p.lineBreakMode = .byTruncatingMiddle; let s = NSAttributedString(string: t, attributes: [.font: f, .foregroundColor: c, .paragraphStyle: p]), h = s.size().height; s.draw(in: NSRect(x: r.minX, y: r.midY - h / 2, width: r.width, height: h)) }
  private func width(_ t: String, _ f: NSFont) -> CGFloat { (t as NSString).size(withAttributes: [.font: f]).width.rounded(.up) }
}

extension Canvas.Kept {
  /// The colors of the dots around a place of the view, row by row, `n` in each. One dot is a dot of the screen, or of the drawing where that is coarser.
  func dots(around v: CGPoint, _ n: Int) -> [[CGFloat]] {
    let step = 1 / scale, levels = Set(tiles.keys.map(\.level)).sorted(by: >); var out: [[CGFloat]] = [], held: [Canvas.Key: IOSurface] = [:]; defer { held.values.forEach { $0.unlock(options: .readOnly, seed: nil) } }
    let g = (ground.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil) ?? ground).components ?? [1, 1, 1], base: [CGFloat] = g.count > 2 ? [g[0], g[1], g[2]] : [g[0], g[0], g[0]], c = CGPoint(x: (floor(v.x * scale) + 0.5) / scale, y: (floor(v.y * scale) + 0.5) / scale)
    func read(_ k: Canvas.Key, _ p: CGPoint) -> [CGFloat]? {
      guard let t = tiles[k] else { return nil }; if held[k] == nil { guard let s = (t as? IOSurface) ?? (CFGetTypeID(t as CFTypeRef) == CGImage.typeID ? TileSurface.make(t as! CGImage) : nil) else { return nil }; s.lock(options: .readOnly, seed: nil); held[k] = s }
      let s = held[k]!, q = CanvasLevel.size(k.level), o = q / tile, x = min(max(Int((p.x - CGFloat(k.x) * q + o) / (q + 2 * o) * CGFloat(s.width)), 0), s.width - 1), y = min(max(Int((p.y - CGFloat(k.y) * q + o) / (q + 2 * o) * CGFloat(s.height)), 0), s.height - 1)
      let b = s.baseAddress.advanced(by: y * s.bytesPerRow + x * 4).assumingMemoryBound(to: UInt8.self); return [CGFloat(b[2]) / 255, CGFloat(b[1]) / 255, CGFloat(b[0]) / 255, CGFloat(b[3]) / 255] }
    for j in 0..<n { for i in 0..<n {
      let p = CGPoint(x: origin.x + (c.x + CGFloat(i - n / 2) * step) / zoom, y: origin.y + (c.y + CGFloat(j - n / 2) * step) / zoom); var sum: [CGFloat] = [0, 0, 0], left: CGFloat = 1
      for l in levels where left > 0.002 { let q = CanvasLevel.size(l); if let d = read(Canvas.Key(level: l, x: Int(floor(p.x / q)), y: Int(floor(p.y / q))), p) { for k in 0..<3 { sum[k] += d[k] * left }; left *= 1 - d[3] } }
      out.append((0..<3).map { min(sum[$0] + base[$0] * left, 1) }) } }
    return out }
}

/// A new style or variable of a picked color, for the layers that are selected.
final class PickedMaker: NSView {
  private unowned let editor: Editor; private let color: NSColor, nodes: [Node], rows = NSStackView(), name = Field("", numeric: false, help: "Name, or Folder / Name"), note = NoteField("", blank: "What’s it for?"); private var words: Setting!, go: Button!, tabs: Segmented!
  /// What was made last, for as long as the app runs.
  private static var last = 0
  static func show(_ e: Editor, _ p: Picked, _ l: [Node]) { let v = PickedMaker(e, p.color, l); Popup.show(TitledPanel("Create from color", v), from: NSRect(x: p.at.x, y: p.at.y, width: 1, height: 1), in: e.canvas, focus: v.field) }
  private init(_ e: Editor, _ c: NSColor, _ l: [Node]) {
    editor = e; color = c; nodes = l; super.init(frame: NSRect(x: 0, y: 0, width: 240, height: 100)); let mine = Segmented([.init("Style"), .init("Variable")], index: Self.last, help: "What to make"); tabs = mine
    name.placeholder = "Folder / Name"; note.setAccessibilityLabel("What this style is for"); let shown = NameTag(); shown.isEnabled = false; shown.alphaValue = 1; shown.source = ColourTag(id: 0, name: ColourCode.text(c.parts, 1, .hex)); shown.toolTip = "Its value"
    shown.sample = { r in let o = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4); c.setFill(); o.fill(); UI.lineHover.setStroke(); o.stroke() }
    words = Setting("Description", note, wide: 144); go = Button("Create style", .primary) { [weak self] in self?.create() }; let gap = NSView(); gap.setContentHuggingPriority(.init(1), for: .horizontal); let last = NSStackView(views: [gap, go]); last.distribution = .fill
    rows.orientation = .vertical; rows.alignment = .leading; rows.spacing = 8; for v in [mine, Setting("Name", name, wide: 144), words!, Setting("Color", shown, wide: 144), last] as [NSView] { rows.addArrangedSubview(v); v.widthAnchor.constraint(equalToConstant: 208).isActive = true }
    rows.translatesAutoresizingMaskIntoConstraints = false; addSubview(rows); NSLayoutConstraint.activate([rows.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), rows.topAnchor.constraint(equalTo: topAnchor, constant: 12)])
    mine.pick = { [weak self] i in Self.last = i; self?.turn() }; name.entered = { [weak self] in self?.create() }; note.grew = { [weak self] in self?.turn() }; turn(); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Create from color") }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  private var field: NSView? { name.subviews.compactMap { $0 as? NSTextField }.first(where: \.isEditable) }
  private func turn() {
    let style = Self.last == 0; words.isHidden = !style; go.title = style ? "Create style" : "Create variable"; let h = rows.fittingSize.height + 28, more = h - frame.height; setFrameSize(NSSize(width: 240, height: h))
    if let p = window as? Popup, more != 0 { p.resize(NSSize(width: p.frame.width, height: p.frame.height + more)) } }
  /// For tests: the page and the name, as if typed.
  func fill(_ page: Int, _ t: String) { tabs.index = page; tabs.pick(page); (field as? NSTextField)?.stringValue = t }
  private func create() {
    let t = (field as? NSTextField)?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) ?? "", c = Array(color.parts.prefix(3)), l = nodes, e = editor, about = note.written; guard !t.isEmpty else { NSSound.beep(); window?.makeFirstResponder(field); return }
    let style = Self.last == 0; (window as? Popup)?.close()
    if style { e.styled { g in (try g.scene.newStyle(t, about, color: c, for: l).0, nil) }; StyleDesk.of(e)?.read {} }
    else { e.makeVariable(t, c, { g in l.map { n in let q = n.p.fills ?? []; return (n, [.fill(c), .paint(.fills, .follow(q.firstIndex { $0.type == 0 } ?? q.count, g))]) } }) } }
}

extension Editor {
  /// Picks a color: for the place the open color window is about, for what is selected, for the letters being typed, or to copy when there is nothing it could go to.
  func pickColor() {
    if Dropper.current == nil, let w = PaintWindow.current, w.picker.mode == .custom, w.picker.picker.superview != nil { w.picker.picker.sample(); return }
    guard engine != nil, canvas.page != nil, canvas.window != nil, !canvas.isHiddenOrHasHiddenAncestor else { return }; Dropper.start(self) { [weak self] p in if let self, let p { took(p) } } }
  private func took(_ p: Picked) {
    let c = Array(p.color.parts.prefix(3)), l = handover.mode == 1 ? [] : picked, o = p.way == .origin ? p.origin : nil
    if p.way == .make { if handover.mode != 1 { PickedMaker.show(self, p, texting == nil ? l : []) }; return }
    if let t = texting { t.change(.color(c + [1])); return }
    guard l.isEmpty else { act { g in (try g.scene.fill(l, picked: c, from: o), nil) }; RecentColours.add(p.color); return }
    let value = ColourCode.text(c, 1, Dropper.format), t = o.map { $0.name + " " + value } ?? value; Share.copy(t); if let r = root { Toast.show("Copied \(t)", .done, in: r) } }
}
