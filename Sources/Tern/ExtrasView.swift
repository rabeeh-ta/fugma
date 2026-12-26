import AppKit
import FigCodec

/// Lies over the canvas: rulers, guides and the markers of notes. Presses on anything else go through to the design.
final class ExtrasView: NSView {
  static let thick: CGFloat = 20
  private unowned let extras: Extras; private var canvas: Canvas { extras.editor.canvas }
  private let lines = CAShapeLayer(), strong = CAShapeLayer(), number = CATextLayer(), pins = CALayer(), top: Ruler, side: Ruler
  /// A guide on its way: one that is there already, or a new one out of a ruler.
  private struct Held { let line: PageExtras.Line?, upright: Bool; var at: CGFloat, owner: Int?, frame: CGRect?, away = false, moved = false, waiting = false }
  private var held: Held?, start = NSPoint.zero
  private(set) var picked: (owner: Int, at: Int)?
  /// The guide a copy is taken from.
  private var source: PageExtras.Line?
  private var marks: [(rect: NSRect, mark: PageExtras.Mark)] = [], bubbles: [CALayer] = [], colours: [GUID: NSColor] = [:], coloursOf = -1, lit = false
  override var isFlipped: Bool { true }

  init(_ x: Extras) {
    extras = x; top = Ruler(flat: true, x); side = Ruler(flat: false, x); super.init(frame: x.editor.canvas.bounds); autoresizingMask = [.width, .height]; wantsLayer = true
    let still: [String: CAAction] = ["position": NSNull(), "bounds": NSNull(), "path": NSNull(), "hidden": NSNull(), "contents": NSNull(), "sublayers": NSNull(), "string": NSNull(), "onOrderIn": NSNull(), "onOrderOut": NSNull()]
    for l in [lines, strong, number, pins] as [CALayer] { l.actions = still; layer!.addSublayer(l) }
    lines.fillColor = nil; lines.strokeColor = Arranger.tint; lines.lineWidth = 1; strong.fillColor = nil; strong.lineWidth = 2; themed { [weak self] _ in self?.strong.strokeColor = UI.accent.cgColor }
    number.font = UI.font(11, .semibold); number.fontSize = 11; number.alignmentMode = .center; number.contentsScale = UI.sharp; number.cornerRadius = 4; number.backgroundColor = Arranger.tint; number.foregroundColor = NSColor.white.cgColor; number.isHidden = true
    for r in [top, side] { addSubview(r) }; setAccessibilityElement(false)
  }
  required init?(coder: NSCoder) { nil }
  override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); pictures = [:]; extras.redraw() }

  // MARK: Showing
  /// The page was read again: what was let go of is in it by now.
  func settle() { if held?.waiting == true { held = nil }; if let s = stepped, extras.found.lines.contains(where: { $0.owner == s.owner && $0.at == s.at && abs($0.guide.at - s.to) < 0.001 }) { stepped = nil } }
  /// Where the arrows have moved a guide to, until the page was read again: a held key is faster than that.
  private var stepped: (owner: Int, at: Int, to: CGFloat)?
  func drop() { held = nil; picked = nil; stepped = nil }
  func show() {
    let c = canvas, on = extras.rulers, t = Self.thick
    for r in [top, side] { r.isHidden = !on }
    if on { let a = NSRect(x: 0, y: 0, width: bounds.width, height: t), b = NSRect(x: 0, y: t, width: t, height: max(0, bounds.height - t)); if top.frame != a { top.frame = a }; if side.frame != b { side.frame = b }; top.follow(); side.follow(); if c.selected != nil { picked = nil } }
    drawGuides(on); drawMarks(on ? t : 0)
  }
  private func path(_ upright: Bool, _ v: CGFloat, _ f: CGRect?, _ p: CGMutablePath) {
    let c = canvas, r = f.map(c.screen) ?? bounds, s = c.screen(CGRect(x: upright ? v : 0, y: upright ? 0 : v, width: 0, height: 0)).origin, q = ((upright ? s.x : s.y) - 0.5).rounded() + 0.5
    guard r.intersects(bounds) || r.width == 0 || r.height == 0, q > -2, q < (upright ? bounds.width : bounds.height) + 2 else { return }
    if upright { p.move(to: CGPoint(x: q, y: max(r.minY, -2))); p.addLine(to: CGPoint(x: q, y: min(r.maxY, bounds.maxY + 2))) } else { p.move(to: CGPoint(x: max(r.minX, -2), y: q)); p.addLine(to: CGPoint(x: min(r.maxX, bounds.maxX + 2), y: q)) } }
  private func drawGuides(_ on: Bool) {
    guard on else { lines.path = nil; strong.path = nil; number.isHidden = true; return }
    let p = CGMutablePath(), s = CGMutablePath()
    for l in extras.found.lines { if let h = held?.line, h.owner == l.owner, h.at == l.at { continue }; path(l.guide.upright, l.place, l.frame, picked.map { $0.owner == l.owner && $0.at == l.at } == true ? s : p) }
    number.isHidden = true
    if let h = held, !h.away { path(h.upright, h.at, h.frame, s)
      if !h.waiting { let v = h.at - (h.frame.map { h.upright ? $0.minX : $0.minY } ?? 0), t = Field.text(Double(v)), w = CGFloat(t.count) * 7 + 10, o = canvas.screen(CGRect(x: h.at, y: h.at, width: 0, height: 0)).origin; number.string = t; number.isHidden = false
        number.frame = h.upright ? CGRect(x: o.x + 5, y: min(max(pointer.y - 8, Self.thick + 4), bounds.height - 20), width: w, height: 16) : CGRect(x: min(max(pointer.x - w / 2, Self.thick + 4), bounds.width - w - 4), y: o.y + 5, width: w, height: 16) } }
    lines.path = p; strong.path = s
  }

  // MARK: Notes
  private var pictures: [String: CGImage] = [:]
  private func colour(_ id: GUID?) -> NSColor {
    if coloursOf != extras.editor.revision, let g = extras.editor.engine, let l = g.brief(0.002, { g.scene.noteCategories() }) { coloursOf = extras.editor.revision; colours = [:]; for c in l { if let i = c.id { colours[i] = c.shade } } }
    return id.flatMap { colours[$0] } ?? UI.accent }
  private func picture(_ c: NSColor, _ n: Int, strong: Bool) -> CGImage? {
    let flat = effectiveAppearance.resolve(c), key = "\(flat.parts) \(n) \(strong)"; if let p = pictures[key] { return p }
    let edge = effectiveAppearance.resolve(UI.panel), dark = flat.parts[0] * 0.3 + flat.parts[1] * 0.59 + flat.parts[2] * 0.11 > 0.55, on: NSColor = dark ? .black : .white
    guard let g = CGContext(data: nil, width: 48, height: 48, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
    g.scaleBy(x: 2, y: 2); NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: false)
    edge.setFill(); NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: 24, height: 24), xRadius: 8, yRadius: 8).fill(); flat.setFill(); let i: CGFloat = strong ? 0.5 : 1.5; NSBezierPath(roundedRect: NSRect(x: i, y: i, width: 24 - 2 * i, height: 24 - 2 * i), xRadius: 7, yRadius: 7).fill()
    if n > 1 { let s = NSAttributedString(string: n > 9 ? "9+" : "\(n)", attributes: [.font: UI.font(11, .bold), .foregroundColor: on]), z = s.size(); s.draw(at: NSPoint(x: 12 - z.width / 2, y: 12 - z.height / 2)) }
    else if let m = UI.symbol("text.bubble", 12, on) { m.draw(in: NSRect(x: 12 - m.size.width / 2, y: 12 - m.size.height / 2, width: m.size.width, height: m.size.height)) }
    NSGraphicsContext.restoreGraphicsState(); let im = g.makeImage(); pictures[key] = im; return im }
  /// Where the marker of a layer goes that is at `r` in a view with this much room.
  static func spot(_ m: PageExtras.Mark, _ r: CGRect, _ room: NSRect) -> NSPoint {
    let z: CGFloat = 24; var o: NSPoint; switch m.notes.first?.side { case "LEFT": o = NSPoint(x: r.minX - z - 6, y: r.minY); case "TOP": o = NSPoint(x: r.midX - z / 2, y: r.minY - z - 6); case "BOTTOM": o = NSPoint(x: r.midX - z / 2, y: r.maxY + 6); default: o = NSPoint(x: r.maxX + 6, y: r.minY) }
    if r.intersects(room) { o.x = min(max(o.x, room.minX), room.maxX - z); o.y = min(max(o.y, room.minY), room.maxY - z) }; return o }
  /// Its picture, for the same marker in another view.
  func stamp(_ m: PageExtras.Mark, strong: Bool) -> CGImage? { picture(colour(m.notes.first?.category), m.notes.count, strong: strong) }
  /// A marker stands beside its layer, and stays in view as long as some of the layer is.
  private func drawMarks(_ inset: CGFloat) {
    let c = canvas, room = NSRect(x: inset + 4, y: inset + 4, width: bounds.width - inset - 8, height: bounds.height - inset - 8), z: CGFloat = 24; marks = []; pins.isHidden = !extras.notes
    guard extras.notes, room.width > 60, room.height > 60 else { bubbles.forEach { $0.isHidden = true }; return }
    for m in extras.found.marks where marks.count < 300 {
      let r = c.screen(m.box); guard r.insetBy(dx: -34, dy: -34).intersects(bounds) else { continue }; let o = Self.spot(m, r, room)
      marks.append((NSRect(x: o.x.rounded(), y: o.y.rounded(), width: z, height: z), m)) }
    while bubbles.count < marks.count { let l = CALayer(); l.actions = lines.actions; l.contentsScale = UI.sharp; pins.addSublayer(l); bubbles.append(l) }
    for (l, m) in zip(bubbles, marks) { let on = c.selection.count == 1 && c.selected?.index == m.mark.layer && c.selected?.insideInstance == false; l.contents = picture(colour(m.mark.notes.first?.category), m.mark.notes.count, strong: on); if l.frame != m.rect { l.frame = m.rect }; l.isHidden = false }
    for l in bubbles.dropFirst(marks.count) where !l.isHidden { l.isHidden = true }
  }
  /// Selects the layer and shows what is written there, beside the marker.
  func show(note i: Int) {
    guard marks.indices.contains(i), let n = extras.layer(marks[i].mark.layer) else { return }; if canvas.selected !== n || canvas.selection.count > 1 { extras.editor.browser.pickLayer(n) }
    // Selecting may have moved the marker.
    guard let r = marks.first(where: { $0.mark.layer == n.index })?.rect, let g = extras.editor.engine else { return }
    let card = g.sync { NoteCard(extras, n, g.scene.notes(n.index), g.scene.noteCategories(), g.scene) }; card.open(n.p.name ?? "Annotation", from: r, in: self) }
  /// The marker at a place on the canvas.
  func note(at p: NSPoint) -> Int? { extras.notes ? marks.firstIndex { $0.rect.contains(p) } : nil }
  func mark(_ i: Int) -> Int? { marks.indices.contains(i) ? marks[i].mark.layer : nil }
  var shown: (marks: [NSRect], pictures: Int) { (marks.map(\.rect), bubbles.filter { !$0.isHidden && $0.contents != nil }.count) }

  // MARK: Dragging guides
  private var pointer = NSPoint.zero
  private var usable: Bool { extras.rulers && !canvas.inspecting && canvas.only == nil && !canvas.texting }
  private func inTop(_ p: NSPoint) -> Bool { p.y < Self.thick }
  private func inSide(_ p: NSPoint) -> Bool { p.x < Self.thick }
  /// The guide under a point. The nearest one wins.
  func guide(at p: NSPoint) -> PageExtras.Line? {
    guard extras.rulers, p.x > Self.thick, p.y > Self.thick else { return nil }; let c = canvas
    return extras.found.lines.compactMap { l -> (PageExtras.Line, CGFloat)? in
      let v = l.place, s = c.screen(CGRect(x: v, y: v, width: 0, height: 0)).origin, d = abs(l.guide.upright ? s.x - p.x : s.y - p.y); guard d < 4 else { return nil }
      if let f = l.frame.map(c.screen), !f.insetBy(dx: -4, dy: -4).contains(p) { return nil }; return (l, d) }.min { $0.1 < $1.1 }?.0 }
  override func hitTest(_ p: NSPoint) -> NSView? {
    let q = convert(p, from: superview); guard !isHidden, bounds.contains(q) else { return nil }
    if extras.rulers, inTop(q) || inSide(q) { return self }; if extras.notes, marks.contains(where: { $0.rect.contains(q) }) { return self }
    if usable, canvas.shape == nil, !canvas.hand, held != nil || guide(at: q) != nil { return self }
    // A press anywhere else lets go of the guide.
    if picked != nil, NSApp.currentEvent?.type == .leftMouseDown { picked = nil; extras.redraw() }
    return nil }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(canvas); if e.modifierFlags.contains(.control), Prefs.controlClicks, choose(e) { return }; press(convert(e.locationInWindow, from: nil), copy: e.modifierFlags.contains(.option)) }
  override func mouseDragged(with e: NSEvent) { drag(convert(e.locationInWindow, from: nil), free: e.modifierFlags.contains(.command), measure: e.modifierFlags.contains(.option)) }
  override func mouseUp(with e: NSEvent) { release(convert(e.locationInWindow, from: nil)) }
  /// `copy`: a guide that is there stays, and a new one is taken from it.
  func press(_ p: NSPoint, copy: Bool = false) {
    start = p; pointer = p; held = nil; picked = nil; source = nil
    if extras.rulers, inTop(p) != inSide(p) { if usable { held = Held(line: nil, upright: inSide(p), at: 0, owner: nil, frame: nil, away: true) } }
    else if extras.notes, let i = marks.firstIndex(where: { $0.rect.contains(p) }) { show(note: i); return }
    else if usable, let l = guide(at: p) { held = Held(line: copy ? nil : l, upright: l.guide.upright, at: l.place, owner: l.owner, frame: l.frame); if copy { source = l } }
    extras.redraw() }
  /// A new guide belongs to the screen it is dropped on, or to the page where there is none or while ⌘ is held. One that is there stays with its owner.
  func drag(_ p: NSPoint, free: Bool = false, measure: Bool = false) {
    guard var h = held, !h.waiting else { return }; if !h.moved, hypot(p.x - start.x, p.y - start.y) < 3 { return }
    pointer = p; h.moved = true; h.away = !bounds.contains(p) || (h.upright ? inSide(p) : inTop(p)); let c = canvas, q = CGPoint(x: c.origin.x + p.x / c.zoom, y: c.origin.y + p.y / c.zoom)
    if h.line == nil { let s = free ? nil : screen(q); h.owner = s?.index ?? c.page?.index; h.frame = s?.pageFrame }
    let from = h.frame.map { h.upright ? $0.minX : $0.minY } ?? 0, long = h.frame.map { h.upright ? $0.width : $0.height }; var v = ((h.upright ? q.x : q.y) - from).rounded(); if let long { v = min(max(v, 0), long) }
    h.at = v + from; held = h; canvas.measure(guide: measure && !h.away ? h.at : nil, upright: h.upright, at: q); (h.upright ? NSCursor.resizeLeftRight : .resizeUpDown).set(); extras.redraw() }
  func release(_ p: NSPoint) {
    guard var h = held, !h.waiting else { return }; held = nil; NSCursor.arrow.set(); canvas.measure(guide: nil, upright: false, at: .zero); defer { extras.redraw() }; let c = canvas, v = h.at - (h.frame.map { h.upright ? $0.minX : $0.minY } ?? 0)
    if !h.moved { if let l = h.line ?? source { pick(l.owner, l.at) }; return }     // only pressed: now the arrows move it and Delete removes it
    if h.away { if let l = h.line { extras.change(l.owner, .remove(l.at)) }; return }
    guard let o = h.owner else { return }; let was = extras.editor.revision
    if let l = h.line { if v != l.guide.at { extras.change(o, .move(l.at, v)) }; pick(o, l.at) }
    else { let k = extras.guides(of: o); extras.change(o, .add(Guide(upright: h.upright, at: v))); if extras.editor.revision != was { pick(o, k) } }     // a new one is selected
    // It stays where it was let go until the page has been read again.
    if extras.editor.revision != was { h.waiting = true; held = h } }
  private func pick(_ owner: Int, _ at: Int) { if canvas.selected != nil { canvas.selected = nil; canvas.onSelect(nil) }; picked = (owner, at) }
  /// The arrows move the selected guide along its own direction. In a frame it stays inside.
  func nudge(_ dx: CGFloat, _ dy: CGFloat) -> Bool {
    guard let p = picked, usable else { return false }; guard let l = extras.found.lines.first(where: { $0.owner == p.owner && $0.at == p.at }) else { return true }
    let d = l.guide.upright ? dx : dy; guard d != 0 else { return true }; let now = stepped.flatMap { $0.owner == p.owner && $0.at == p.at ? $0.to : nil } ?? l.guide.at; var v = now + d; if let f = l.frame { v = min(max(v, 0), l.guide.upright ? f.width : f.height) }
    if v != now { stepped = (p.owner, p.at, v); extras.change(p.owner, .move(p.at, v)) }; return true }
  /// Not through `menu(for:)`: without an answer from here the canvas would open its own over it.
  override func rightMouseDown(with e: NSEvent) { if !choose(e) { super.rightMouseDown(with: e) } }
  private func choose(_ e: NSEvent) -> Bool {
    let p = convert(e.locationInWindow, from: nil)
    if extras.notes, marks.contains(where: { $0.rect.contains(p) }) { var by = MenuEntry("Filter by"); by.more = extras.sieveMenu(); ContextMenu.show([by], at: e, in: self); return true }
    guard usable else { return false }
    if inTop(p) != inSide(p) {
      let up = inSide(p), l = extras.found.lines.filter { $0.guide.upright == up }
      ContextMenu.show([MenuEntry("Hide rulers", shortcut: "⇧R") { [weak self] in self?.extras.flipRulers() }, MenuEntry(up ? "Remove all vertical guides" : "Remove all horizontal guides", enabled: !l.isEmpty) { [weak self] in self?.picked = nil; self?.extras.remove(l) }], at: e, in: self); return true }
    if let l = guide(at: p) { pick(l.owner, l.at); extras.redraw(); ContextMenu.show([MenuEntry("Remove guide", shortcut: "⌫") { [weak self] in _ = self?.deletePicked() }], at: e, in: self); return true }
    return false }
  /// Escape during a drag puts the guide back.
  func stop() -> Bool { canvas.measure(guide: nil, upright: false, at: .zero); guard let h = held, !h.waiting else { if picked != nil { picked = nil; extras.redraw(); return true }; return false }; held = nil; NSCursor.arrow.set(); extras.redraw(); return true }
  func deletePicked() -> Bool { guard let p = picked else { return false }; picked = nil; extras.change(p.owner, .remove(p.at)); return true }
  /// The screen under a point of the page: a frame that lies on the page or in a section.
  private func screen(_ q: CGPoint) -> Node? {
    canvas.engine?.peek { kids in
      func go(_ n: Node, _ deep: Int) -> Node? { for k in kids(n).reversed() where k.p.visible != false && k.pageFrame.contains(q) {
        if k.p.type == "SECTION", deep < 6 { if let s = go(k, deep + 1) { return s } } else if ["FRAME", "SYMBOL"].contains(k.p.type ?? ""), !k.isGroup, let t = k.p.transform, abs(t.b) < 1e-6, t.a > 0, t.d > 0 { return k } }; return nil }
      return self.canvas.page.flatMap { go($0, 0) } } }
  override func updateTrackingAreas() { trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self)); super.updateTrackingAreas() }
  override func mouseMoved(with e: NSEvent) {
    let p = convert(e.locationInWindow, from: nil), over = usable && canvas.shape == nil && !canvas.hand ? guide(at: p) : nil
    if let g = over { (g.guide.upright ? NSCursor.resizeLeftRight : .resizeUpDown).set(); lit = true } else if lit { lit = false; NSCursor.arrow.set() } }
  override func scrollWheel(with e: NSEvent) { canvas.scrollWheel(with: e) }
  override func magnify(with e: NSEvent) { canvas.magnify(with: e) }
}

/// Numbers along the top or the left side. They count from the screen the selection is in, or else from the page's own zero.
final class Ruler: NSView {
  private let flat: Bool; private unowned let extras: Extras; private var words: [Int: CTLine] = [:]
  private struct Look: Equatable { let from, zero, zoom, long: CGFloat, mark: [CGFloat] }
  private var look = Look(from: 0, zero: 0, zoom: 1, long: 0, mark: [])
  override var isFlipped: Bool { true }
  override func hitTest(_ p: NSPoint) -> NSView? { nil }
  init(flat f: Bool, _ x: Extras) { flat = f; extras = x; super.init(frame: .zero); wantsLayer = true; layerContentsRedrawPolicy = .onSetNeedsDisplay; themed { [weak self] _ in self?.needsDisplay = true } }
  required init?(coder: NSCoder) { nil }
  func follow() {
    let c = extras.editor.canvas, f = c.selectionFrame; var s = c.selected; while let n = s, let p = n.parent, !["CANVAS", "SECTION"].contains(p.p.type ?? "") { s = p }
    let zero = s.map { ["FRAME", "SYMBOL", "INSTANCE"].contains($0.p.type ?? "") ? $0.pageFrame : .zero } ?? .zero
    let now = Look(from: flat ? c.origin.x : c.origin.y + ExtrasView.thick / c.zoom, zero: flat ? zero.minX : zero.minY, zoom: c.zoom, long: flat ? bounds.width : bounds.height, mark: f.map { flat ? [$0.minX, $0.maxX] : [$0.minY, $0.maxY] } ?? [])
    if now != look { look = now; needsDisplay = true } }
  private func word(_ v: Int) -> CTLine { if let w = words[v] { return w }; if words.count > 400 { words = [:] }
    let l = CTLineCreateWithAttributedString(NSAttributedString(string: "\(v)", attributes: [.font: UI.font(9), NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true])); words[v] = l; return l }
  override func draw(_ r: NSRect) {
    let t0 = CACurrentMediaTime(), work = Extras.busy; guard let g = NSGraphicsContext.current?.cgContext else { return }; let z = look.zoom, w = ExtrasView.thick
    UI.panel.setFill(); bounds.fill(); func strip(_ a: CGFloat, _ b: CGFloat) -> NSRect { flat ? NSRect(x: a, y: 0, width: b - a, height: w) : NSRect(x: 0, y: a, width: w, height: b - a) }
    if look.mark.count == 2 { UI.tint.setFill(); strip((look.mark[0] - look.from) * z, (look.mark[1] - look.from) * z).fill() }
    var step = 1, ten = 1; while CGFloat(step) * z < 56, ten < 1_000_000_000 { if step == ten * 5 { ten *= 10; step = ten } else { step = step == ten ? ten * 2 : ten * 5 } }     // 1, 2, 5, 10, 20, 50…
    let small = step >= 5 ? CGFloat(step) / 5 : CGFloat(step), a = look.from - look.zero, first = Int(floor(a / small)), last = Int(ceil((a + look.long / z) / small)); UI.lineHover.setFill()
    guard last - first < 5000 else { return }; let whole = step >= 5 ? 5 : 1
    for i in first...last { let x = ((CGFloat(i) * small - a) * z).rounded(), h: CGFloat = i % whole == 0 ? 7 : 4; (flat ? NSRect(x: x, y: w - h, width: 1, height: h) : NSRect(x: w - h, y: x, width: h, height: 1)).fill() }
    UI.line.setFill(); (flat ? NSRect(x: 0, y: w - 1, width: bounds.width, height: 1) : NSRect(x: w - 1, y: 0, width: 1, height: bounds.height)).fill()
    effectiveAppearance.performAsCurrentDrawingAppearance { g.setFillColor(UI.dim.cgColor) }; g.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    for i in Int(floor(a / CGFloat(step)))...Int(ceil((a + look.long / z) / CGFloat(step))) { let v = i * step, x = ((CGFloat(v) - a) * z).rounded(), l = word(v)
      if flat { g.textPosition = CGPoint(x: x + 3, y: 11) } else { g.saveGState(); g.translateBy(x: 11, y: x - 3); g.rotate(by: -.pi / 2); g.textPosition = .zero }; CTLineDraw(l, g); if !flat { g.restoreGState() } }
    if flat { UI.panel.setFill(); NSRect(x: 0, y: 0, width: w, height: w).fill(); UI.line.setFill(); NSRect(x: 0, y: w - 1, width: w, height: 1).fill(); NSRect(x: w - 1, y: 0, width: 1, height: w).fill() }     // the corner
    extras.took(t0, work)
  }
}
