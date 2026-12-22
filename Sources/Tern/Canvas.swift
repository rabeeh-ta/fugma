import AppKit
import FigCodec
import IOSurface

enum Look { static let ground = UI.ground, mark = UI.c(22, 120, 94), panel = UI.panel, accent = UI.accent, ink = UI.ink, dim = UI.dim }

final class Canvas: NSView {
  struct Key: Hashable { let level, x, y: Int }
  var engine: Engine?, page: Node?
  var origin = CGPoint.zero, zoom: CGFloat = 1      // page point at top-left, view points per page unit
  var selected: Node? { didSet { drawSelection(); measure(false) } }
  var onSelect: (Node?) -> Void = { _ in }, onEdit: (Node, Edit) -> Void = { _, _ in }, onView: () -> Void = {}, onSharp: () -> Void = {}, onTool: (Bool) -> Void = { _ in }
  private(set) lazy var names = ScreenNames(self)
  /// Set while one screen is being shown: everything outside it is covered.
  var only: CGRect? { didSet { curtain.isHidden = only == nil; hover(nil) } }
  var keepInside: () -> Void = {}, onAdvance: () -> Void = {}
  private let curtain = CAShapeLayer()
  private var tiles: [Key: CALayer] = [:], pending: [Key: Int] = [:], ticket = 0, stale = Set<Key>(), generation = 0
  // Requests still worth drawing. Read by the drawing thread, which must never wait for the main thread.
  private let liveLock = NSLock(); private var live = Set<Int>()
  private func isLive(_ t: Int) -> Bool { liveLock.lock(); defer { liveLock.unlock() }; return live.contains(t) }
  private let world = CALayer(), outline = CAShapeLayer(), handle = CAShapeLayer(), preview = CALayer()
  private let hoverLine = CAShapeLayer(), badge = CATextLayer()
  private(set) var hovered: Node?
  private let gaps = CAShapeLayer(), gapText = [CATextLayer(), CATextLayer()]
  private(set) var distances: [Int] = []
  var menuFor: (Node) -> NSMenu? = { _ in nil }, onOverlay: () -> Void = {}
  var hand = false { didSet { window?.invalidateCursorRects(for: self) } }
  /// "FRAME", "ROUNDED_RECTANGLE" or "ELLIPSE" while a drawing tool is active.
  var shape: String? { didSet { window?.invalidateCursorRects(for: self) } }
  var onDraw: (String, CGRect, Node) -> Void = { _, _, _ in }, onCopy: (Node, CGPoint) -> Void = { _, _ in }, onKey: (NSEvent) -> Bool = { _ in false }, onShape: (String?) -> Void = { _ in }
  private var drawing: (start: CGPoint, parent: Node)?, grip = CGPoint(x: 1, y: 1)
  private var drag: (start: CGPoint, frame: CGRect, resize: Bool)?, panning = false, space = false, ghost: CGRect?
  var idle: Bool { pending.isEmpty }
  var waitingFor: String { "tiles waited for \(pending.count), here \(tiles.count), size \(Int(bounds.width))x\(Int(bounds.height)), zoom \(zoom)" }
  let tile: CGFloat = 512, budget = 100

  override init(frame: NSRect) {
    super.init(frame: frame); fill(Look.ground); layer!.masksToBounds = true
    for l in [preview, world, names.root, curtain, hoverLine, outline, handle, badge, gaps] + gapText as [CALayer] { l.actions = ["position": NSNull(), "transform": NSNull(), "sublayers": NSNull(), "path": NSNull(), "bounds": NSNull(), "contents": NSNull(), "hidden": NSNull()]; layer!.addSublayer(l) }
    curtain.fillRule = .evenOdd; curtain.fillColor = NSColor(white: 0.08, alpha: 1).cgColor; curtain.isHidden = true
    outline.fillColor = nil; outline.strokeColor = Look.mark.cgColor; outline.lineWidth = 1.5
    handle.fillColor = NSColor.white.cgColor; handle.strokeColor = Look.mark.cgColor
    hoverLine.fillColor = nil; hoverLine.strokeColor = Look.mark.withAlphaComponent(0.65).cgColor; hoverLine.lineWidth = 1
    badge.font = NSFont.systemFont(ofSize: 11, weight: .semibold); badge.fontSize = 11; badge.alignmentMode = .center; badge.cornerRadius = 4; badge.backgroundColor = Look.mark.cgColor; badge.foregroundColor = NSColor.white.cgColor; badge.contentsScale = 2; badge.isHidden = true
  }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  // The click that brings Tern forward also does its job.
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); refresh() }
  var visiblePage: CGRect { CGRect(x: origin.x, y: origin.y, width: bounds.width / zoom, height: bounds.height / zoom) }

  func show(preview im: CGImage?) { preview.contents = im; preview.frame = bounds; preview.isHidden = im == nil }
  func reset() { generation += 1; hovered = nil; hoverLine.path = nil; tiles.values.forEach { $0.removeFromSuperlayer() }; tiles = [:]; pending = [:]; stale = []; selected = nil; names.clear(); liveLock.lock(); live = []; liveLock.unlock() }
  func invalidate(_ r: CGRect) {
    for k in Set(tiles.keys).union(pending.keys) where rect(k).intersects(r) { stale.insert(k); pending[k] = nil }
    names.changed(); refresh()
  }
  private func size(_ level: Int) -> CGFloat { tile / pow(2, CGFloat(level)) }
  private func rect(_ k: Key) -> CGRect { let s = size(k.level); return CGRect(x: CGFloat(k.x) * s, y: CGFloat(k.y) * s, width: s, height: s) }

  func refresh() {
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit(); drawSelection() }
    let back = window?.backingScaleFactor ?? 2, level = Int(ceil(log2(zoom * back) - 0.01)), s = size(level), v = visiblePage
    world.anchorPoint = .zero; world.position = CGPoint(x: -origin.x * zoom, y: -origin.y * zoom)
    world.setAffineTransform(CGAffineTransform(scaleX: zoom, y: zoom)); names.update()
    if let o = only { let p = CGMutablePath(); p.addRect(bounds); p.addRect(screen(o)); curtain.path = p }
    guard page != nil, bounds.width > 1, let engine else { return }
    var wanted: [Key] = []
    for y in Int(floor(v.minY / s))...Int(floor(v.maxY / s)) { for x in Int(floor(v.minX / s))...Int(floor(v.maxX / s)) { wanted.append(Key(level: level, x: x, y: y)) } }
    let mid = CGPoint(x: v.midX, y: v.midY)
    wanted.sort { hypot(rect($0).midX - mid.x, rect($0).midY - mid.y) < hypot(rect($1).midX - mid.x, rect($1).midY - mid.y) }
    let need = Set(wanted), gen = generation
    for k in wanted where (tiles[k] == nil || stale.contains(k)) && pending[k] == nil {
      ticket += 1; let t = ticket
      pending[k] = t; stale.remove(k); liveLock.lock(); live.insert(t); liveLock.unlock()
      let r = rect(k), page = self.page!
      // Drop work the user has already scrolled past, and results replaced by a newer edit.
      engine.tile(page, r.insetBy(dx: -r.width / tile, dy: -r.width / tile), scale: tile / r.width, live: { [weak self] in self?.isLive(t) ?? false }) { [weak self] out in
        let shown: Any? = { switch out { case .draft(let im), .final(let im): return TileSurface.make(im) ?? im; case .cancelled: return nil } }()
        DispatchQueue.main.async {
          guard let self, self.generation == gen, self.pending[k] == t else { return }
          switch out {
          case .draft: if self.tiles[k] == nil, let im = shown { self.place(k, im) }
          case .final: self.pending[k] = nil; if let im = shown { self.place(k, im) }
          case .cancelled: self.pending[k] = nil; if self.rect(k).intersects(self.visiblePage) { self.refresh() }    // it came back into view
          }
        }
      }
    }
    let wantedNow = Set(pending.filter { need.contains($0.key) }.values)
    liveLock.lock(); live = wantedNow; liveLock.unlock()
    // Other zoom levels stay underneath until the sharp tiles have arrived.
    if tiles.count > budget || need.allSatisfy({ tiles[$0] != nil && !stale.contains($0) }) {
      for (k, l) in tiles where !need.contains(k) && (k.level != level || tiles.count > budget) { l.removeFromSuperlayer(); tiles[k] = nil; stale.remove(k) }
    }
  }
  private func place(_ k: Key, _ im: Any, tidy: Bool = true) {
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    let l = tiles[k] ?? CALayer()
    if tiles[k] == nil { l.anchorPoint = .zero; let q = rect(k), o = q.width / tile; l.frame = q.insetBy(dx: -o, dy: -o); l.edgeAntialiasingMask = [];   // one shared pixel hides seams
      l.zPosition = CGFloat(k.level); l.magnificationFilter = .linear; l.minificationFilter = .linear; world.addSublayer(l); tiles[k] = l }
    l.contents = im
    if tidy, pending.isEmpty { preview.isHidden = true; refresh(); names.changed(); onSharp() }
  }
  func keep() -> Kept? {
    var out: [Key: Any] = [:]; for (k, l) in tiles where rect(k).intersects(visiblePage) && !stale.contains(k) { if let c = l.contents { out[k] = c } }
    return out.isEmpty ? nil : Kept(out, self) }
  func restore(_ k: Kept) { for (key, im) in k.tiles { place(key, im, tidy: false) } }
  var previewShown: Bool { !preview.isHidden && preview.contents != nil }
  func setZoom(_ z: CGFloat, at p: CGPoint) {
    let q = CGPoint(x: origin.x + p.x / zoom, y: origin.y + p.y / zoom)
    zoom = min(max(z, 0.003), 64); origin = CGPoint(x: q.x - p.x / zoom, y: q.y - p.y / zoom); moved()
  }
  func fit(_ r: CGRect) {
    guard !r.isNull, r.width > 0, r.height > 0, bounds.width > 100 else { return }
    zoom = min(max(min((bounds.width - 80) / r.width, (bounds.height - 80) / r.height), 0.003), 4)
    origin = CGPoint(x: r.midX - bounds.width / 2 / zoom, y: r.midY - bounds.height / 2 / zoom); moved()
  }
  func arrange() { refresh(); onView() }
  private func moved() { if only != nil { keepInside() }; if !preview.isHidden { preview.isHidden = true }; refresh(); onView() }

  override func updateTrackingAreas() {
    trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)); super.updateTrackingAreas()
  }
  override func resetCursorRects() { if hand { addCursorRect(bounds, cursor: .openHand) } else if shape != nil { addCursorRect(bounds, cursor: .crosshair) } }
  private func screen(_ f: CGRect) -> CGRect { CGRect(x: (f.minX - origin.x) * zoom, y: (f.minY - origin.y) * zoom, width: f.width * zoom, height: f.height * zoom) }
  private func hover(_ n: Node?) {
    hovered = n; CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    hoverLine.path = n.flatMap { $0 === selected ? nil : CGPath(rect: screen($0.pageFrame), transform: nil) }
  }
  override func mouseMoved(with e: NSEvent) {
    // Never wait for a drawing in progress just to show a hover outline.
    guard !hand, !space, shape == nil, only == nil, let g = engine, g.access.try() else { return }
    let n = names.hit(convert(e.locationInWindow, from: nil)) ?? find(pagePoint(e), deep: e.modifierFlags.contains(.command)); g.access.unlock()
    if n !== hovered { hover(n) }
    measure(e.modifierFlags.contains(.option))
  }
  override func mouseExited(with e: NSEvent) { hover(nil); measure(false) }
  override func flagsChanged(with e: NSEvent) { measure(e.modifierFlags.contains(.option)); super.flagsChanged(with: e) }
  /// Horizontal and vertical distance between the selected layer and the one under the pointer.
  func measure(_ on: Bool) {
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    distances = []; gapText.forEach { $0.isHidden = true }; gaps.path = nil
    guard on, ghost == nil, let a = selected?.pageFrame, let n = hovered, n !== selected else { return }
    let b = n.pageFrame, p = CGMutablePath(), tint = NSColor(srgbRed: 0.78, green: 0.2, blue: 0.36, alpha: 1).cgColor
    p.addRect(screen(b)); var k = 0
    func line(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) {
      let d = Int((abs(x1 - x0) + abs(y1 - y0)).rounded()); guard d > 0, k < 2 else { return }
      let s = screen(CGRect(x: x0, y: y0, width: 0, height: 0)).origin, e = screen(CGRect(x: x1, y: y1, width: 0, height: 0)).origin; p.move(to: s); p.addLine(to: e); distances.append(d)
      let t = gapText[k], w = CGFloat("\(d)".count) * 7 + 10; k += 1
      t.string = "\(d)"; t.font = NSFont.systemFont(ofSize: 11, weight: .semibold); t.fontSize = 11; t.alignmentMode = .center; t.contentsScale = 2; t.cornerRadius = 4; t.backgroundColor = tint; t.foregroundColor = NSColor.white.cgColor; t.isHidden = false
      t.frame = CGRect(x: (s.x + e.x) / 2 - w / 2, y: (s.y + e.y) / 2 - 8, width: w, height: 16)
    }
    let inside = b.contains(a) || a.contains(b), midY = inside ? a.intersection(b).midY : max(a.minY, b.minY) < min(a.maxY, b.maxY) ? (max(a.minY, b.minY) + min(a.maxY, b.maxY)) / 2 : a.midY
    let midX = inside ? a.intersection(b).midX : max(a.minX, b.minX) < min(a.maxX, b.maxX) ? (max(a.minX, b.minX) + min(a.maxX, b.maxX)) / 2 : a.midX
    if inside { line(min(a.minX, b.minX), midY, max(a.minX, b.minX), midY); line(midX, min(a.minY, b.minY), midX, max(a.minY, b.minY)) }
    else {
      if a.maxX <= b.minX { line(a.maxX, midY, b.minX, midY) } else if b.maxX <= a.minX { line(b.maxX, midY, a.minX, midY) }
      if a.maxY <= b.minY { line(midX, a.maxY, midX, b.minY) } else if b.maxY <= a.minY { line(midX, b.maxY, midX, a.minY) }
    }
    gaps.path = p; gaps.fillColor = nil; gaps.strokeColor = tint; gaps.lineWidth = 1
  }
  override func menu(for e: NSEvent) -> NSMenu? {
    guard shape == nil, !hand, only == nil else { return nil }
    let p = pagePoint(e); if let n = names.hit(convert(e.locationInWindow, from: nil)) { selected = n; onSelect(n) } else if selected.map({ !$0.pageFrame.contains(p) }) ?? true { selected = hit(p, deep: e.modifierFlags.contains(.command)); onSelect(selected) }
    return selected.flatMap(menuFor)
  }
  func drawSelection() {
    defer { onOverlay() }
    if hovered != nil { hover(hovered) }
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    if drawing != nil, let g = ghost { outline.path = CGPath(rect: screen(g), transform: nil); handle.path = nil; badge.isHidden = true; return }
    guard let n = selected else { outline.path = nil; handle.path = nil; badge.isHidden = true; return }
    let f = ghost ?? n.pageFrame
    let r = CGRect(x: (f.minX - origin.x) * zoom, y: (f.minY - origin.y) * zoom, width: f.width * zoom, height: f.height * zoom)
    outline.path = CGPath(rect: r, transform: nil)
    let size = "\(Field.text(Double(f.width))) × \(Field.text(Double(f.height)))", bw = CGFloat(size.count) * 6.6 + 12
    badge.string = size; badge.isHidden = false; badge.frame = CGRect(x: r.midX - bw / 2, y: r.maxY + 7, width: bw, height: 17)
let knobs = CGMutablePath()
    if canResize(n) { for k in Self.grips where (k.x != 0.5 || r.width > 30) && (k.y != 0.5 || r.height > 30) { knobs.addRect(CGRect(x: r.minX + r.width * k.x - 3.5, y: r.minY + r.height * k.y - 3.5, width: 7, height: 7)) } }
    handle.path = knobs
  }
static let grips = [(0, 0), (0.5, 0), (1, 0), (0, 0.5), (1, 0.5), (0, 1), (0.5, 1), (1, 1)].map { CGPoint(x: $0.0, y: $0.1) }
  /// Resizing keeps contents where they are, so frames that lay out their own children are excluded.
  func canResize(_ n: Node) -> Bool { !n.insideInstance && ["ROUNDED_RECTANGLE", "RECTANGLE", "FRAME", "ELLIPSE"].contains(n.p.type ?? "") && n.p.resizeToFit != true && (n.p.stack ?? 0) == 0 && abs(n.p.transform?.b ?? 0) < 1e-6 && (n.p.transform?.a ?? 1) > 0 && (n.p.transform?.d ?? 1) > 0 }
  /// The innermost frame under a point, where a new shape should go.
  private func container(_ p: CGPoint) -> Node? {
    engine?.sync { var best = page; func go(_ n: Node, _ p: CGPoint) { for k in n.children.reversed() where k.p.visible != false && ["FRAME", "SECTION"].contains(k.p.type ?? "") && (k.p.stack ?? 0) == 0 && k.p.resizeToFit != true {
      guard let t = k.p.transform, abs(t.a * t.d - t.b * t.c) > 1e-9 else { continue }; let q = p.applying(t.inverted()); if CGRect(origin: .zero, size: k.p.size ?? .zero).contains(q) { best = k; go(k, q); return } } }
      if let r = page { go(r, p) }; return best } ?? page
  }
  func hit(_ p: CGPoint, deep: Bool) -> Node? { engine?.sync { find(p, deep: deep) } }
  private func find(_ p: CGPoint, deep: Bool) -> Node? {
    func go(_ n: Node, _ p: CGPoint) -> Node? {
      guard n.p.visible != false, let t = n.p.transform, abs(t.a * t.d - t.b * t.c) > 1e-9 else { return nil }
      let q = p.applying(t.inverted()), inside = CGRect(origin: .zero, size: n.p.size ?? .zero).contains(q)
      if n.clips && !inside { return nil }
      if deep || n.p.type == "SECTION" || (n.parent?.p.type == "CANVAS" && n.p.type == "FRAME") || n.parent?.p.type == "SECTION" {
        for k in n.children.reversed() { if let h = go(k, q) { return h } } }
      return inside ? n : nil
    }
    for k in (page?.children ?? []).reversed() { if let h = go(k, p) { return h } }
    return nil
  }
  func pagePoint(_ e: NSEvent) -> CGPoint { let p = convert(e.locationInWindow, from: nil); return CGPoint(x: origin.x + p.x / zoom, y: origin.y + p.y / zoom) }
  override func mouseDown(with e: NSEvent) {
    window?.makeFirstResponder(self); if only != nil { onAdvance(); return }
    if space || hand { panning = true; NSCursor.closedHand.push(); return }
    let p = pagePoint(e)
    if shape != nil { if let c = container(p) { selected = nil; drawing = (CGPoint(x: p.x.rounded(), y: p.y.rounded()), c) }; return }
    if let n = selected, canResize(n) { let f = n.pageFrame
      if let g = Self.grips.first(where: { hypot(p.x - f.minX - f.width * $0.x, p.y - f.minY - f.height * $0.y) * zoom < 8 }) { grip = g; drag = (p, f, true); return } }
    let title = names.hit(convert(e.locationInWindow, from: nil)); if let title, e.clickCount > 1 { selected = title; onSelect(title); fit(title.pageFrame); return }     // twice on a name goes there
    let n = title ?? hit(p, deep: e.modifierFlags.contains(.command) || e.clickCount > 1)
    selected = n; onSelect(n); if let n, !n.insideInstance, n.p.type != "SECTION" { drag = (p, n.pageFrame, false) }
  }
  override func mouseDragged(with e: NSEvent) {
    if panning { origin.x -= e.deltaX / zoom; origin.y -= e.deltaY / zoom; moved(); return }
    if let w = drawing {
      let p = pagePoint(e); var x = (p.x - w.start.x).rounded(), y = (p.y - w.start.y).rounded()
      if e.modifierFlags.contains(.shift) { let m = max(abs(x), abs(y)); x = x < 0 ? -m : m; y = y < 0 ? -m : m }
      ghost = CGRect(x: min(w.start.x, w.start.x + x), y: min(w.start.y, w.start.y + y), width: abs(x), height: abs(y)); drawSelection(); return
    }
    guard let d = drag else { return }
    let p = pagePoint(e), shift = e.modifierFlags.contains(.shift); var dx = (p.x - d.start.x).rounded(), dy = (p.y - d.start.y).rounded()
    if ghost == nil, hypot(dx, dy) * zoom < 3 { return }
    if d.resize {
      let f = d.frame; var r = f
      if grip.x == 0 { let m = min(dx, f.width - 1); r.origin.x += m; r.size.width -= m } else if grip.x == 1 { r.size.width = max(1, f.width + dx) }
      if grip.y == 0 { let m = min(dy, f.height - 1); r.origin.y += m; r.size.height -= m } else if grip.y == 1 { r.size.height = max(1, f.height + dy) }
      if shift, grip.x != 0.5, grip.y != 0.5 { let k = max(r.width / max(f.width, 1), r.height / max(f.height, 1)), w = f.width * k, h = f.height * k; r = CGRect(x: grip.x == 0 ? f.maxX - w : f.minX, y: grip.y == 0 ? f.maxY - h : f.minY, width: w, height: h) }
      ghost = r
    } else { if shift { if abs(dx) >= abs(dy) { dy = 0 } else { dx = 0 } }; ghost = d.frame.offsetBy(dx: dx, dy: dy) }
    drawSelection()
  }
  override func mouseUp(with e: NSEvent) {
    if panning { panning = false; NSCursor.pop(); return }
    if let w = drawing, let type = shape {
      var g = ghost ?? CGRect(origin: w.start, size: .zero); drawing = nil; ghost = nil
      if g.width < 1 || g.height < 1 { g = CGRect(origin: w.start, size: CGSize(width: max(g.width, 100), height: max(g.height, 100))) }   // a click places a default size
      onDraw(type, g, w.parent); return
    }
    if let d = drag, let g = ghost, let n = selected {
      ghost = nil
      if d.resize { undoGroup(true); if g.origin != d.frame.origin { nudge(n, g.minX - d.frame.minX, g.minY - d.frame.minY) }; onEdit(n, .resize(g.size)); undoGroup(false) }
      else if e.modifierFlags.contains(.option) { onCopy(n, CGPoint(x: g.minX - d.frame.minX, y: g.minY - d.frame.minY)) } else { nudge(n, g.minX - d.frame.minX, g.minY - d.frame.minY) }
    }
    drag = nil; ghost = nil; drawSelection()
  }
  var undoGroup: (Bool) -> Void = { _ in }
  func nudge(_ n: Node, _ dx: CGFloat, _ dy: CGFloat) {
    var up = n.parent?.toPage ?? .identity; up.tx = 0; up.ty = 0
    let v = CGPoint(x: dx, y: dy).applying(up.inverted()), t = n.p.transform ?? .identity
    onEdit(n, .move(CGPoint(x: t.tx + v.x, y: t.ty + v.y)))
  }
  override func scrollWheel(with e: NSEvent) {
    if e.modifierFlags.contains(.command) { setZoom(zoom * exp(e.scrollingDeltaY * 0.01), at: convert(e.locationInWindow, from: nil)); return }
    let k: CGFloat = e.hasPreciseScrollingDeltas ? 1 : 12
    origin.x -= e.scrollingDeltaX * k / zoom; origin.y -= e.scrollingDeltaY * k / zoom; moved()
  }
  override func magnify(with e: NSEvent) { setZoom(zoom * (1 + e.magnification), at: convert(e.locationInWindow, from: nil)) }
  override func keyDown(with e: NSEvent) {
    let step: CGFloat = e.modifierFlags.contains(.shift) ? 10 : 1
    if onKey(e) { return }
    switch e.keyCode {
    case 49: if !space { space = true; NSCursor.openHand.set() }
    case 9 where !e.modifierFlags.contains(.command): onTool(false)
    case 4 where !e.modifierFlags.contains(.command): onTool(true)
    case 53: if shape != nil { onShape(nil) } else { selected = nil; onSelect(nil) }
    case 123, 124, 125, 126:
      guard let n = selected, !n.insideInstance else { return }
      nudge(n, e.keyCode == 123 ? -step : e.keyCode == 124 ? step : 0, e.keyCode == 126 ? -step : e.keyCode == 125 ? step : 0)
    case 18 where e.modifierFlags.contains(.shift): if let p = page { fit(Painter.bounds(p)) }
    case 19 where e.modifierFlags.contains(.shift): if let n = selected { fit(n.pageFrame) }
    default: super.keyDown(with: e) }
  }
  override func keyUp(with e: NSEvent) { if e.keyCode == 49 { space = false; NSCursor.arrow.set() } else { super.keyUp(with: e) } }
}

extension Canvas {
  /// What the canvas shows, without the layers that show it. Pictures never change, so this can be read on any thread.
  final class Kept: @unchecked Sendable { let tiles: [Key: Any], origin: CGPoint, zoom: CGFloat, size: CGSize, scale: CGFloat, ground: CGColor, tile: CGFloat
    init(_ t: [Key: Any], _ c: Canvas) { tiles = t; origin = c.origin; zoom = c.zoom; size = c.bounds.size; scale = c.window?.backingScaleFactor ?? 2; ground = c.effectiveAppearance.resolve(Look.ground).cgColor; tile = c.tile }
    func picture() -> CGImage? {
      guard let g = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
      g.setFillColor(ground); g.fill(CGRect(x: 0, y: 0, width: g.width, height: g.height)); g.scaleBy(x: scale, y: scale); g.interpolationQuality = .medium
      for (k, x) in tiles.sorted(by: { $0.key.level < $1.key.level }) {
        guard let im = (x as? IOSurface).flatMap(TileSurface.image) ?? (CFGetTypeID(x as CFTypeRef) == CGImage.typeID ? (x as! CGImage) : nil) else { continue }
        let s = tile / pow(2, CGFloat(k.level)), o = s / tile, r = CGRect(x: CGFloat(k.x) * s - o, y: CGFloat(k.y) * s - o, width: s + 2 * o, height: s + 2 * o)
        g.draw(im, in: CGRect(x: (r.minX - origin.x) * zoom, y: size.height - (r.maxY - origin.y) * zoom, width: r.width * zoom, height: r.height * zoom)) }
      return g.makeImage()
    } }
}
