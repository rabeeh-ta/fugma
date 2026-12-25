import AppKit
import FigCodec

/// Cropping a picture, over the design. The part that shows stands in a box with handles, the rest of the picture lies faded around it.
/// While it is open it takes every press on the canvas. The layer below shows each change as it will look; the file only gets it on release.
final class CropView: NSView {
  /// `box`: a side or corner of what shows. `edge`: one of the picture itself.
  enum Grab: Equatable { case box(CGPoint), edge(CGPoint), picture, turn }
  private unowned let editor: Editor; private var canvas: Canvas { editor.canvas }
  let node: Node, list: PaintList, at: Int; private(set) var bar: CropBar!
  /// As it shows now, and as the file has it.
  private(set) var crop: Crop, base: Crop; private var toPage = CGAffineTransform.identity
  private(set) var grab: Grab?; private var start = CGPoint.zero, pressed = CGPoint.zero, last = CGPoint.zero, keys: NSEvent.ModifierFlags = [], moved = false, forward = false, turnedBy: CGFloat = 0
  /// What the pointer is over: 0 nothing, 1 to 9 a side or corner, 20 turning, 30 the picture.
  private var over = 0 { didSet { if over != oldValue { window?.invalidateCursorRects(for: self) } } }
  private let rest = CALayer(), photo = CALayer(), hole = CAShapeLayer(), edge = CAShapeLayer(), dots = CAShapeLayer(), frameLine = CAShapeLayer(), under = CAShapeLayer(), handles = CAShapeLayer()
  private var asked: String?, watch: Any?, boxes = true
  /// For tests: how long the slowest step of a drag took on the main thread.
  static var slowest = 0.0

  init(_ e: Editor, _ n: Node, _ l: PaintList, _ i: Int, _ c: Crop) {
    editor = e; node = n; list = l; at = i; crop = c; base = c; super.init(frame: e.canvas.bounds); bar = CropBar(e, self); autoresizingMask = [.width, .height]; wantsLayer = true; layerContentsRedrawPolicy = .onSetNeedsDisplay
    for l in [rest, photo, hole, edge, dots, frameLine, under, handles] { l.actions = ["path": NSNull(), "hidden": NSNull(), "contents": NSNull(), "transform": NSNull(), "bounds": NSNull(), "position": NSNull()] }
    photo.anchorPoint = .zero; photo.bounds = CGRect(x: 0, y: 0, width: 1, height: 1); photo.contentsGravity = .resize; photo.opacity = 0.4; hole.fillRule = .evenOdd; rest.addSublayer(photo); rest.mask = hole
    for l in [edge, dots, frameLine, under, handles] { l.fillColor = nil }; for l in [rest, edge, dots, frameLine, under, handles] { layer!.addSublayer(l) }
    e.canvas.pointing = true; e.canvas.addSubview(self); setAccessibilityElement(true); setAccessibilityRole(.layoutArea); setAccessibilityLabel("Crop image")
    addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    // The canvas has the keyboard, so keys that are only held are looked at here.
    watch = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] e in if let self, e.window === self.window, pane === Desk.front, self.grab != nil { self.dragged(self.last, e.modifierFlags) }; return e }; load() }
  required init?(coder: NSCoder) { nil }
  deinit { if let w = watch { NSEvent.removeMonitor(w) } }
  func close() { if grab != nil { cancel() }; if let w = watch { NSEvent.removeMonitor(w) }; watch = nil; canvas.pointing = false; bar.close(); removeFromSuperview(); NSCursor.arrow.set() }
  override var isFlipped: Bool { true }
  override var wantsUpdateLayer: Bool { true }
  override func updateLayer() { show() }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  /// Keys with Command would go to the menus, where Undo or Delete would work on what is just being changed. They wait until the button is let go.
  override func performKeyEquivalent(with e: NSEvent) -> Bool { grab != nil || super.performKeyEquivalent(with: e) }
  override func resetCursorRects() { addCursorRect(bounds, cursor: canvas.hand || over == 30 ? .openHand : Arranger.cursor(over)) }

  // MARK: Reading

  /// Reads the picture's place again, after anything changed it. False when it is gone.
  @discardableResult func load() -> Bool {
    guard let g = editor.engine else { return false }; let l = editor.paints(node, list); guard l.indices.contains(at), l[at].type == 5, l[at].visible else { return false }
    guard let c = g.sync({ () -> Crop? in boxes = g.scene.canBox(node); return try? g.scene.crop(node, list, at) }) else { return false }
    crop = c; base = c; grab = nil; toPage = node.toPage; bar.follow(c, boxes); fetch(l[at], g); show(); return true }
  /// The selection changed, or an action was undone.
  func follow(_ n: Node?) -> Bool { if grab != nil { cancel() }; return n === node && editor.picked.count == 1 && editor.handover.mode == 0 && load() }
  /// The whole picture as it looks in the design, read beside the main thread.
  private func fetch(_ p: Paint, _ g: Engine) {
    guard let h = p.still else { return }; let k = "\(h) \(p.adjust ?? [])"; guard k != asked else { return }; asked = k; let painter = g.painter, a = p.adjust
    DispatchQueue.global(qos: .userInitiated).async { let im = painter.picture(h, adjust: a); DispatchQueue.main.async { [weak self] in guard let self, asked == k else { return }; photo.contents = im; show() } } }

  // MARK: Showing

  /// From the layer to the view, and how much larger a length is there.
  private var sight: CGAffineTransform { let z = canvas.zoom, o = canvas.origin; return toPage.concatenating(CGAffineTransform(a: z, b: 0, c: 0, d: z, tx: -o.x * z, ty: -o.y * z)) }
  private var large: CGFloat { max(sqrt(abs(toPage.a * toPage.d - toPage.b * toPage.c)) * canvas.zoom, 1e-6) }
  /// The corners of the box in the view, going around from its own top left.
  private var boxed: [CGPoint] { let b = crop.box, t = sight; return [CGPoint(x: b.minX, y: b.minY), CGPoint(x: b.maxX, y: b.minY), CGPoint(x: b.maxX, y: b.maxY), CGPoint(x: b.minX, y: b.maxY)].map { $0.applying(t) } }
  private var pictured: [CGPoint] { let t = sight; return crop.corners.map { $0.applying(t) } }
  private static let around = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)]
  private static func mix(_ a: CGPoint, _ b: CGPoint, _ k: CGFloat) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k) }
  private static func long(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(b.x - a.x, b.y - a.y) }

  func show() {
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }; layer?.isHidden = canvas.only != nil
    let b = boxed, q = pictured, blue = Look.mark.cgColor, white = NSColor.white.cgColor; photo.setAffineTransform(crop.place.concatenating(sight)); rest.frame = bounds
    let m = CGMutablePath(); m.addRect(bounds.insetBy(dx: -4, dy: -4)); m.addLines(between: b); m.closeSubpath(); hole.path = m
    let e = CGMutablePath(); e.addLines(between: q); e.closeSubpath(); edge.path = e; edge.strokeColor = Look.mark.withAlphaComponent(0.6).cgColor; edge.lineWidth = 1
    // Squares on the picture's own corners, where they aren't under those of the box.
    let d = CGMutablePath(); for p in q where !boxes || !b.contains(where: { Self.long(p, $0) < 9 }) { d.addRect(CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)) }; dots.path = d; dots.fillColor = white; dots.strokeColor = blue; dots.lineWidth = 1
    let f = CGMutablePath(); f.addLines(between: b); f.closeSubpath(); frameLine.path = f; frameLine.strokeColor = blue; frameLine.lineWidth = 1
    let k = CGMutablePath(); if boxes { for i in 0..<4 { let c = b[i], x = b[(i + 1) % 4], y = b[(i + 3) % 4], lx = Self.long(c, x), ly = Self.long(c, y); guard lx > 0.5, ly > 0.5 else { continue }
      k.move(to: Self.mix(c, y, min(12, ly / 3) / ly)); k.addLine(to: c); k.addLine(to: Self.mix(c, x, min(12, lx / 3) / lx)); if lx > 56 { k.move(to: Self.mix(c, x, 0.5 - 8 / lx)); k.addLine(to: Self.mix(c, x, 0.5 + 8 / lx)) } } }
    under.path = k; under.strokeColor = white; under.lineWidth = 6; under.lineCap = .square; handles.path = k; handles.strokeColor = blue; handles.lineWidth = 4; handles.lineCap = .butt; handles.lineJoin = .miter; under.lineJoin = .miter }

  // MARK: Pointer

  /// What a press at a place of the view takes hold of. nil is outside of everything.
  func grab(at p: CGPoint) -> Grab? {
    let b = boxed, q = pictured
    func side(_ l: [CGPoint], _ reach: CGFloat, corner: CGFloat) -> CGPoint? {
      if let i = (0..<4).filter({ Self.long(l[$0], p) <= corner }).min(by: { Self.long(l[$0], p) < Self.long(l[$1], p) }) { return Self.around[i] }
      for i in 0..<4 { let a = l[i], c = l[(i + 1) % 4], w = Self.long(a, c); guard w > 0 else { continue }; let u = ((p.x - a.x) * (c.x - a.x) + (p.y - a.y) * (c.y - a.y)) / w, v = abs((p.x - a.x) * (c.y - a.y) - (p.y - a.y) * (c.x - a.x)) / w
        if u >= 0, u <= w, v <= reach { return Self.mix(Self.around[i], Self.around[(i + 1) % 4], 0.5) } }
      return nil }
    // Something tiny can still be moved from its middle.
    let small = min(Self.long(b[0], b[1]), Self.long(b[1], b[2])); if boxes, let g = side(b, min(6, small / 4), corner: min(11, small / 3)) { return .box(g) }
    let i = sight, u = crop.place.concatenating(i), inside = abs(u.a * u.d - u.b * u.c) > 1e-12 && CGRect(x: 0, y: 0, width: 1, height: 1).contains(p.applying(u.inverted()))
    if let g = side(q, 5, corner: 8) { return .edge(g) }; if inside { return .picture }
    if q.contains(where: { Self.long($0, p) < 24 }) { return .turn }
    let own = p.applying(i.inverted()); return crop.box.contains(own) ? .picture : nil }
  private func kind(_ g: Grab?) -> Int {
    func way(_ l: [CGPoint], _ g: CGPoint) -> Int {
      let x = CGPoint(x: l[1].x - l[0].x, y: l[1].y - l[0].y), y = CGPoint(x: l[3].x - l[0].x, y: l[3].y - l[0].y), v = CGPoint(x: x.x * (g.x - 0.5) + y.x * (g.y - 0.5), y: x.y * (g.x - 0.5) + y.y * (g.y - 0.5)), k = Int((atan2(v.y, v.x) / (.pi / 4)).rounded()), w: [(Int, Int)] = [(2, 1), (2, 2), (1, 2), (0, 2), (0, 1), (0, 0), (1, 0), (2, 0)], q = w[((k % 8) + 8) % 8]; return 1 + q.0 + q.1 * 3 }
    switch g { case nil: return 0; case .picture: return 30; case .turn: return 20; case .box(let g): return way(boxed, g); case .edge(let g): return way(pictured, g) } }

  /// For tests: where to take hold of something in the view, and where the pointer was last.
  func hold(_ what: String, _ g: CGPoint) -> CGPoint {
    let l = what == "box" ? boxed : pictured, a = Self.mix(Self.mix(l[0], l[1], g.x), Self.mix(l[3], l[2], g.x), g.y); guard what == "turn" else { return a }
    let m = Self.mix(l[0], l[2], 0.5), d = Self.long(m, a); return Self.mix(m, a, (d + 14) / max(d, 1)) }
  var spot: CGPoint { last }

  private func inView(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
  override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(canvas); if canvas.hand || canvas.space { forward = true; canvas.mouseDown(with: e); return }; down(inView(e), e.modifierFlags) }
  override func mouseDragged(with e: NSEvent) { if forward { canvas.mouseDragged(with: e); return }; dragged(inView(e), e.modifierFlags) }
  override func mouseUp(with e: NSEvent) { if forward { forward = false; canvas.mouseUp(with: e); return }; up(inView(e), e.modifierFlags) }
  override func mouseMoved(with e: NSEvent) { if grab == nil { over = canvas.space ? 30 : kind(grab(at: inView(e))) } }
  override func mouseExited(with e: NSEvent) { if grab == nil { over = 0 } }
  override func rightMouseDown(with e: NSEvent) {}

  func down(_ p: CGPoint, _ f: NSEvent.ModifierFlags) {
    guard let g = grab(at: p) else { editor.leaveCrop(); return }; if grab != nil { cancel() }; if crop != base { cancel() }
    grab = g; pressed = p; last = p; keys = f; moved = false; turnedBy = 0; over = kind(g); start = p.applying(sight.inverted()) }
  func dragged(_ p: CGPoint, _ f: NSEvent.ModifierFlags) {
    guard let grab else { return }; last = p; keys = f; if !moved { guard Self.long(p, pressed) >= 2 else { return }; moved = true }
    let t0 = CACurrentMediaTime(); defer { Self.slowest = max(Self.slowest, (CACurrentMediaTime() - t0) * 1000) }
    let q = p.applying(sight.inverted()), d = CGPoint(x: q.x - start.x, y: q.y - start.y), both = f.contains(.option), free = f.contains(.control) || f.contains(.function), reach = 6 / large, b = base.box
    func from(_ c: CGPoint) -> CGPoint { CGPoint(x: c.x + d.x, y: c.y + d.y) }
    switch grab {
    case .box(let g): put(base.boxed(g, to: from(CGPoint(x: b.minX + b.width * g.x, y: b.minY + b.height * g.y)), free: free, both: both, reach: reach, whole: whole))
    case .edge(let g): put(base.resized(g, to: from(g.applying(base.place)), free: free, both: both))
    case .picture: put(base.moved(by: d, straight: f.contains(.shift), reach: reach))
    case .turn:
      let m = base.middle; var a = atan2(q.y - m.y, q.x - m.x) - atan2(start.y - m.y, start.x - m.x); if a > .pi { a -= 2 * .pi } else if a < -.pi { a += 2 * .pi }
      let one: CGFloat = f.contains(.shift) ? 15 : 1; a = (a * 180 / .pi / one).rounded() * one * .pi / 180; if a != turnedBy { turnedBy = a; put(a == 0 ? base : base.turned(by: a)) } } }
  func up(_ p: CGPoint, _ f: NSEvent.ModifierFlags) { guard grab != nil else { return }; if moved { dragged(p, f) }; grab = nil; moved = false; keep(); over = kind(grab(at: p)) }
  /// Whole lengths, as for resizing: by the setting, and always for frames.
  var whole: Bool { Prefs.whole || ["FRAME", "SYMBOL"].contains(node.p.type ?? "") && !node.isGroup }

  // MARK: Changing

  /// Shows another place for the picture or another box, without writing it.
  func put(_ c: Crop) {
    guard c != crop else { return }; crop = c; show(); bar.follow(c, boxes); let n = node, l = list, i = at
    if c == base { editor.hands.stop() } else { editor.hands.attempt([outer]) { g in try g.scene.recrop(n, l, i, to: c) } } }
  /// What moves along when the layer gets another size: everything it is lined up with.
  private var outer: Node { var k = node; while let p = k.parent, p.arranges || p.isGroup { k = p }; return k }
  /// Writes what shows, as one step.
  func keep() {
    let c = crop, n = node, l = list, i = at; guard c != base else { editor.hands.stop(); return }; editor.act { g in (try g.scene.recrop(n, l, i, to: c), nil) }
    // A change that was refused leaves everything as it was.
    if editor.cropping === self { load() } }
  func change(_ c: Crop) { put(c); keep() }
  /// Everything as it was before the press.
  func cancel() { grab = nil; moved = false; editor.hands.stop(); crop = base; bar.follow(crop, boxes); show() }

  /// Return and Escape finish. During a drag only Escape counts, which puts everything back. Arrows move the picture.
  func key(_ e: NSEvent) -> Bool {
    if grab != nil { if e.keyCode == 53 { cancel(); over = 0 }; return true }; let f = e.modifierFlags.intersection([.command, .option, .control, .shift])
    switch e.keyCode {
    case 53, 36, 76: guard f.isEmpty else { return false }; editor.leaveCrop(); return true
    case 123, 124, 125, 126: guard f.isEmpty || f == .shift else { return false }; let k: CGFloat = f == .shift ? 10 : 1, s = toPage; var t = s; t.tx = 0; t.ty = 0; let d = [123: CGPoint(x: -k, y: 0), 124: CGPoint(x: k, y: 0), 125: CGPoint(x: 0, y: k), 126: CGPoint(x: 0, y: -k)][Int(e.keyCode)]!
      change(base.moved(by: d.applying(t.inverted()))); return true
    default: return false } }
}

/// The small bar over the tools while a picture is cropped: how large the picture is in its box, the shape of the box, and leaving.
final class CropBar: FloatingCard {
  private unowned let editor: Editor; private weak var view: CropView?; private let size = AmountSlider(0, help: "Size of the picture"), shape = Dropdown(help: "Aspect ratio"); private var fit: Button!
  /// The slider goes from a picture that just fills the box to one five times as large.
  private static let most: CGFloat = 5
  static let shapes: [(name: String, ratio: CGFloat?)] = [("Custom", nil), ("Original", nil), ("1:1", 1), ("4:3", 4.0 / 3), ("3:2", 1.5), ("16:9", 16.0 / 9), ("3:4", 0.75), ("2:3", 2.0 / 3), ("9:16", 9.0 / 16)]
  init(_ e: Editor, _ v: CropView) {
    editor = e; view = v; super.init(); size.steps = 1000; shape.items = Self.shapes.map(\.name); shape.widthAnchor.constraint(equalToConstant: 96).isActive = true
    size.changed = { [weak self] k in guard let self, let v = view else { return }; v.put(v.base.zoomed(to: pow(Self.most, k))); if !size.dragging, NSApp.currentEvent?.type != .keyDown { v.keep() } }; size.ended = { [weak self] in self?.view?.keep() }
    shape.pick = { [weak self] i in guard let self, let v = view else { return }; guard let r = i == 1 ? v.crop.size.width / v.crop.size.height : Self.shapes[i].ratio else { follow(v.crop, true); return }; v.change(v.base.shaped(r, whole: v.whole)) }
    fit = Button("", icon: "tern.crop.fit", .ghost, help: "Resize to fit") { [weak self] in guard let v = self?.view else { return }; v.change(v.base.fitted(whole: v.whole)) }
    let done = Button("", icon: "checkmark", .ghost, help: "Done (⏎)") { [weak e] in e?.leaveCrop() }, line = e.edge(); line.heightAnchor.constraint(equalToConstant: 40).isActive = true
    let s = NSStackView(views: [size, shape, fit, line, done]); s.spacing = 8; s.translatesAutoresizingMaskIntoConstraints = false; addSubview(s)
    NSLayoutConstraint.activate([heightAnchor.constraint(equalToConstant: 40), s.centerYAnchor.constraint(equalTo: centerYAnchor), s.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12), s.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8)])
    setAccessibilityElement(true); setAccessibilityRole(.toolbar); setAccessibilityLabel("Crop image") }
  required init?(coder: NSCoder) { nil }
  func attach(_ root: NSView, over dock: NSView) {
    translatesAutoresizingMaskIntoConstraints = false; root.addSubview(self, positioned: .below, relativeTo: dock); NSLayoutConstraint.activate([centerXAnchor.constraint(equalTo: dock.centerXAnchor), bottomAnchor.constraint(equalTo: dock.topAnchor, constant: -8)])
    guard !UI.calm else { return }; alphaValue = 0; NSAnimationContext.runAnimationGroup { c in c.duration = 0.12; c.timingFunction = CAMediaTimingFunction(name: .easeOut); animator().alphaValue = 1 } }
  func follow(_ c: Crop, _ boxes: Bool) {
    if !size.dragging { size.set(log(max(c.zoom, 1)) / log(Self.most)) }; shape.isEnabled = boxes; fit.isEnabled = boxes
    let r = c.box.height > 0 ? c.box.width / c.box.height : 1, own = c.size.width / c.size.height; func near(_ v: CGFloat) -> Bool { abs(r / v - 1) < 0.006 }; let i = near(own) ? 1 : Self.shapes.firstIndex { $0.ratio.map(near) ?? false } ?? 0; if shape.index != i { shape.index = i } }
  /// For tests: what stands in it.
  var said: String { "\(size.accessibilityValue() ?? "") \(shape.items[shape.index])\(shape.isEnabled ? "" : ", fixed")" }
  /// The keyboard goes back to the canvas when it was in here.
  func close() { if let w = window, let v = w.firstResponder as? NSView, v.isDescendant(of: self) { w.makeFirstResponder(editor.canvas) }; Tooltip.hide(); removeFromSuperview() }
  /// The slider and the buttons pass on the keys they don't know.
  override func keyDown(with e: NSEvent) { if view?.key(e) != true { super.keyDown(with: e) } }
  override func scrollWheel(with e: NSEvent) { editor.canvas.scrollWheel(with: e) }
  override func magnify(with e: NSEvent) { editor.canvas.magnify(with: e) }
  func covers(_ p: NSPoint) -> Bool { superview != nil && bounds.contains(convert(p, from: nil)) }
}

extension Editor {
  /// Opens the crop mode for a picture: the given one, or the topmost that can be seen.
  func cropImage(_ n: Node, _ place: (list: PaintList, at: Int)? = nil) {
    leavePoints(); endTrial(); guard let g = engine, let root, handover.mode == 0 else { return }; guard let p = place ?? g.scene.cropped(n) else { say(Refusal("Select one layer with a picture")); return }
    if paints(n, p.list).indices.contains(p.at), paints(n, p.list)[p.at].scaleMode == 3 { act { g in (try g.scene.change([(n, [.look(.picture(p.list, p.at, .mode(0)))])]), nil) } }
    // Whether it can be cropped at all is known before anything opens.
    let c: Crop; do { c = try g.sync { let c = try g.scene.crop(n, p.list, p.at), s = try g.scene.recrop(n, p.list, p.at, to: c); _ = g.scene.revert(s, g.archive); return c } } catch let r as Refusal { say(r); return } catch { return }
    tool(); if picked.count != 1 || canvas.selected !== n { canvas.select([n]) }; let v = CropView(self, n, p.list, p.at, c); cropping = v; canvas.texting = true; v.bar.attach(root, over: dock); window.makeFirstResponder(canvas); fill(n) }
  func leaveCrop() { guard let v = cropping else { return }; cropping = nil; v.close(); canvas.texting = false; endTrial(); fill(canvas.selected) }
  /// Opens it for what is selected, or closes it.
  @objc func cropPicked() { if cropping != nil { leaveCrop(); return }; guard picked.count == 1, let n = canvas.selected else { say(Refusal("Select one layer with a picture")); return }; cropImage(n) }
  var canCropPicked: Bool { picked.count == 1 && canvas.selected.map { engine?.scene.cropped($0) != nil } == true }
  /// The section for the picture of a layer.
  func showImage(_ n: Node) {
    guard engine?.scene.cropped(n) != nil else { return }; let b = Button("Crop image", icon: "crop", .secondary, help: "Crop image") { [weak self] in self?.cropPicked() }; b.chosen = cropping?.node === n
    let g = Group("Image", [b]); extra.addArrangedSubview(g); g.widthAnchor.constraint(equalTo: extra.widthAnchor).isActive = true }
}
