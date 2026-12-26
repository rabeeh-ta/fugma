import AppKit
import FigCodec
import IOSurface

enum Look { static let ground = UI.ground, panel = UI.panel, accent = UI.accent, ink = UI.ink, dim = UI.dim
  static var mark: NSColor { Enhanced.on ? UI.c(0, 104, 196) : UI.c(13, 153, 255) } }

final class Canvas: NSView {
  struct Key: Hashable { let level, x, y: Int }
  var engine: Engine?, page: Node?
  var origin = CGPoint.zero, zoom: CGFloat = 1      // page point at top-left, view points per page unit
  /// The layer picked last. Setting it selects that layer alone; `select` picks several.
  var selected: Node? { didSet { if !choosing { selection = selected.map { [$0] } ?? [] }; names.update(); drawSelection(); measure(false) } }
  /// Every selected layer. `selected` is the last one.
  private(set) var selection: [Node] = []; private var choosing = false
  func select(_ l: [Node]) { choosing = true; selection = l; selected = l.last; choosing = false }
  lazy var arranger = Arranger(self)
  var onSelect: (Node?) -> Void = { _ in }, onView: () -> Void = {}, onSharp: () -> Void = {}, onTool: (Bool) -> Void = { _ in }
  private(set) lazy var names = ScreenNames(self)
  /// Set while one screen is being shown: everything outside it is covered.
  var only: CGRect? { didSet { curtain.isHidden = only == nil; hover(nil) } }
  var keepInside: () -> Void = {}, onAdvance: () -> Void = {}
  private let curtain = CAShapeLayer()
  /// The color around the part that is shown.
  private var aside: NSColor?
  func surround(_ c: NSColor) { aside = c; CATransaction.begin(); CATransaction.setDisableActions(true); curtain.fillColor = c.cgColor; layer?.backgroundColor = c.cgColor; CATransaction.commit() }
  private var tiles: [Key: CALayer] = [:], pending: [Key: Int] = [:], ranks: [Key: Int] = [:], needed = Set<Key>(), ticket = 0, stale = Set<Key>(), generation = 0
  // Requests still worth drawing. Read by the drawing thread, which must never wait for the main thread.
  private let liveLock = NSLock(); private var live = Set<Int>()
  private func isLive(_ t: Int) -> Bool { liveLock.lock(); defer { liveLock.unlock() }; return live.contains(t) }
  private let world = CALayer(), outline = CAShapeLayer(), handle = CAShapeLayer(), preview = CALayer()
  private let pixels = CAShapeLayer(), hoverLine = CAShapeLayer(), twinLine = CAShapeLayer(), parentLine = CAShapeLayer(), badge = CATextLayer()
  private(set) var hovered: Node?; private var glowing: [Node] = []
  private let gaps = CAShapeLayer(), gapText = [CATextLayer(), CATextLayer()]
  private(set) var distances: [Int] = []
  var menuFor: (Node) -> NSMenu? = { _ in nil }, emptyMenu: () -> NSMenu? = { nil }, onOverlay: () -> Void = {}
  var hand = false { didSet { window?.invalidateCursorRects(for: self) } }
  /// "FRAME", "ROUNDED_RECTANGLE" or "ELLIPSE" while a drawing tool is active.
  var shape: String? { didSet { window?.invalidateCursorRects(for: self); if shape != oldValue { onToolAt(nil) } } }
  var onDraw: (String, CGRect, Node) -> Void = { _, _, _ in }, onKey: (NSEvent) -> Bool = { _ in false }, onEscape: () -> Bool = { false }, onPress: () -> Void = {}, onShape: (String?) -> Void = { _ in }
  private(set) var drawing: (start: CGPoint, parent: Node)?
  /// Points that can be dragged, over everything else. A line being drawn runs from the first point to the second.
  weak var tracks: NSView?
  weak var handles: NSView?, knobs: NSView?, arrows: LinkArrows?; private var rule: (CGPoint, CGPoint)?; var onLine: (Bool, CGPoint, CGPoint, Node) -> Void = { _, _, _, _ in }
  private var ruling: Bool { shape == "LINE" || shape == "ARROW" }
  private var panning = false; private(set) var space = false; var ghost: CGRect?; private(set) lazy var ties = HoldTies(self)
  /// Everything in view is sharp. Work on what lies around it does not count.
  var idle: Bool { !pending.keys.contains(where: needed.contains) }
  var waitingFor: String { "tiles waited for \(pending.count), here \(tiles.count), size \(Int(bounds.width))x\(Int(bounds.height)), zoom \(zoom)" }
  /// Text: double-click hands a layer over, `textBox` is a text layer that can be resized, `texting` hides the selection frame.
  /// The links of the text the pointer was over last. What is told about linked words under the pointer, or about the pointer while typing, and what follows a link.
  var linkKnown: (layer: ObjectIdentifier, stamp: Int, spots: [LinkSpot])?, onLink: (Linked?) -> Void = { _ in }, onTypedAt: (NSPoint) -> Void = { _ in }, onFollow: (LinkGoal) -> Void = { _ in }; private var linkDown: (LinkGoal, NSPoint)?
  var onText: (Node, CGPoint) -> Bool = { _, _ in false }, textBox: Node?
  /// The text being typed in, which draws its own frame.
  weak var typed: Node?
  var texting = false { didSet { hover(nil); drawSelection() } }
  /// While the points of a shape are edited, their editor looks at what is under the pointer. Tracking goes on beneath it.
  var pointing = false { willSet { hover(nil); measure(false) } didSet { drawSelection() } }
  /// Guides in view, for lining layers up with.
  var guideEdges: () -> (x: [CGFloat], y: [CGFloat])? = { nil }
  /// Distances show without holding Option while the panel is for reading.
  var inspecting = false
  /// Only the outlines of layers. What was drawn the other way stays until its square is drawn again.
  var wires = false { didSet { if wires != oldValue { invalidate(.infinite) } } }
  /// Pixel preview: 1 or 2 pixels for each point of the design, 0 for as sharp as the screen allows.
  var dots = 0 { didSet { if dots != oldValue { invalidate(.infinite) } } }
  var wireLook: Wires { var w: Wires = wires ? [.on, Prefs.wiresHidden ? .hidden : [], Prefs.wiresBoxes ? .boxes : []] : []; if dots == 1 { w.insert(.once) }; if dots == 2 { w.insert(.twice) }; if Prefs.maskLines, !wires { w.insert(.masks); if density >= 2 { w.insert(.fine) } }; return w }
  let tile = CanvasLevel.tile; var budget = 120

  override init(frame: NSRect) {
    super.init(frame: frame); wantsLayer = true; themed { v in v.layer?.backgroundColor = ((v as? Canvas)?.aside ?? Look.ground).cgColor }; layer!.masksToBounds = true
    for l in [preview, world, pixels, names.root, curtain, parentLine, hoverLine, twinLine, outline, handle, badge, gaps] + gapText as [CALayer] { l.actions = ["position": NSNull(), "transform": NSNull(), "sublayers": NSNull(), "path": NSNull(), "bounds": NSNull(), "contents": NSNull(), "hidden": NSNull()]; layer!.addSublayer(l) }
    curtain.fillRule = .evenOdd; curtain.fillColor = NSColor(white: 0.08, alpha: 1).cgColor; curtain.isHidden = true
    outline.fillColor = nil; outline.strokeColor = Look.mark.cgColor; outline.lineWidth = 1.5
    handle.fillColor = NSColor.white.cgColor; handle.strokeColor = Look.mark.cgColor
    pixels.fillColor = nil; pixels.strokeColor = NSColor(white: 0.5, alpha: 0.28).cgColor
    parentLine.fillColor = nil; parentLine.lineWidth = 1; parentLine.lineDashPattern = [1, 2]; hoverLine.fillColor = nil; hoverLine.strokeColor = Look.mark.withAlphaComponent(0.65).cgColor; hoverLine.lineWidth = 1; twinLine.fillColor = nil; twinLine.strokeColor = Look.mark.withAlphaComponent(0.5).cgColor; twinLine.lineWidth = 1.5
    badge.font = UI.font(11, .semibold); badge.fontSize = 11; badge.alignmentMode = .center; badge.cornerRadius = 4; badge.backgroundColor = Look.mark.cgColor; badge.foregroundColor = NSColor.white.cgColor; badge.contentsScale = 2; badge.isHidden = true
  }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  override func becomeFirstResponder() -> Bool { outline(true); return super.becomeFirstResponder() }
  override func resignFirstResponder() -> Bool { arranger.zooming = false; outline(false); return super.resignFirstResponder() }
  override func isAccessibilityElement() -> Bool { true }
  override func accessibilityRole() -> NSAccessibility.Role? { .layoutArea }
  override func accessibilityLabel() -> String? { "Design" }
  private(set) lazy var readable = ReaderContent(self)
  override func accessibilityChildren() -> [Any]? { readable.children ?? super.accessibilityChildren() }
  override var accessibilityFocusedUIElement: Any? { readable.focused ?? self }
  override func accessibilityValue() -> Any? {
    guard let n = selected else { return "Nothing selected" }; if selection.count > 1 { return "\(selection.count) layers selected" }
    let f = n.pageFrame; return "\(n.p.name ?? "Layer") selected, \(Field.text(Double(f.width))) by \(Field.text(Double(f.height)))" }
  // The click that brings Tern forward also does its job.
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); refresh() }
  var visiblePage: CGRect { CGRect(x: origin.x, y: origin.y, width: bounds.width / zoom, height: bounds.height / zoom) }

  var blank: Bool { tiles.isEmpty }
  func show(preview im: Any?) { preview.contents = im; preview.frame = bounds; preview.isHidden = im == nil; previewAt = nil }
  /// The view that the picture of last time belongs to, known once the page is there. It moves along until the page is drawn, so scrolling at once does not show grey.
  private var previewAt: (origin: CGPoint, zoom: CGFloat, size: CGSize)?
  private func movePreview() {
    guard !preview.isHidden else { return }; guard let a = previewAt else { preview.isHidden = true; return }; let k = zoom / a.zoom
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    preview.frame = CGRect(x: (a.origin.x - origin.x) * zoom, y: (a.origin.y - origin.y) * zoom, width: a.size.width * k, height: a.size.height * k) }
  func reset() { generation += 1; hovered = nil; glowing = []; hoverLine.path = nil; twins = []; twinsOf = []; twinLine.path = nil; parentLine.path = nil; tiles.values.forEach { $0.removeFromSuperlayer() }; tiles = [:]; pending = [:]; ranks = [:]; needed = []; stale = []; selected = nil; names.clear(); liveLock.lock(); live = []; liveLock.unlock() }
  func invalidate(_ r: CGRect) { invalidate([r]) }
  func invalidate(_ list: [CGRect]) {
    let list = Prefs.maskLines ? list.map { $0.isInfinite ? $0 : $0.insetBy(dx: -2 / zoom, dy: -2 / zoom) } : list     // half of the line around a mask is outside it
    for k in Set(tiles.keys).union(pending.keys) where list.contains(where: rect(k).intersects) { stale.insert(k); pending[k] = nil }
    names.changed(); refresh()
  }
  /// Layers in the units of the page that lie over the design while something moves.
  private(set) var covers: [CALayer] = []
  private func follow(_ l: CALayer) { l.position = world.position; l.setAffineTransform(world.affineTransform()) }
  func lay(_ l: CALayer) { l.anchorPoint = .zero; follow(l); covers.append(l); layer!.insertSublayer(l, below: names.root) }
  func lift(_ l: CALayer) { covers.removeAll { $0 === l }; l.removeFromSuperlayer() }
  private func size(_ level: Int) -> CGFloat { CanvasLevel.size(level) }
  private func rect(_ k: Key) -> CGRect { let s = size(k.level); return CGRect(x: CGFloat(k.x) * s, y: CGFloat(k.y) * s, width: s, height: s) }

  /// The lines between the pixels, from 400% on.
  static let pixelsFrom: CGFloat = 4
  func drawPixels(_ back: CGFloat) {
    guard Prefs.pixelGrid, zoom >= Self.pixelsFrom - 0.001, only == nil, page != nil else { if pixels.path != nil { pixels.path = nil }; return }
    let v = visiblePage, p = CGMutablePath(); func at(_ d: CGFloat) -> CGFloat { ((d * zoom) * back).rounded(.down) / back + 0.5 / back }
    for x in Int(floor(v.minX))...Int(ceil(v.maxX)) { let q = at(CGFloat(x) - origin.x); p.move(to: CGPoint(x: q, y: 0)); p.addLine(to: CGPoint(x: q, y: bounds.height)) }
    for y in Int(floor(v.minY))...Int(ceil(v.maxY)) { let q = at(CGFloat(y) - origin.y); p.move(to: CGPoint(x: 0, y: q)); p.addLine(to: CGPoint(x: bounds.width, y: q)) }
    pixels.lineWidth = 1 / back; pixels.path = p }
  var pixelLines: Int { var n = 0; pixels.path?.applyWithBlock { if $0.pointee.type == .moveToPoint { n += 1 } }; return n }

  /// The view or something in it changed.
  var onMove: () -> Void = {}
  func refresh() {
    onMove(); CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit(); drawSelection() }
    let back = density, level = CanvasLevel.level(zoom * back), s = size(level), v = visiblePage
    world.anchorPoint = .zero; world.position = CGPoint(x: -origin.x * zoom, y: -origin.y * zoom)
    world.setAffineTransform(CGAffineTransform(scaleX: zoom, y: zoom)); names.update(); covers.forEach(follow); drawPixels(back)
    if let o = only { let p = CGMutablePath(); p.addRect(bounds.insetBy(dx: -2, dy: -2)); p.addRect(screen(o)); curtain.path = p }
    guard page != nil, bounds.width > 1, let engine else { return }
    if previewAt == nil, !preview.isHidden { previewAt = (origin, zoom, preview.frame.size) }
    func keys(_ l: Int, _ v: CGRect) -> [Key] {
      let s = size(l); return (Int(floor(v.minY / s))...Int(floor(v.maxY / s))).flatMap { y in (Int(floor(v.minX / s))...Int(floor(v.maxX / s))).map { Key(level: l, x: $0, y: y) } } }
    let mid = CGPoint(x: v.midX, y: v.midY), rough = level - CanvasLevel.rough, wide = level - CanvasLevel.wide, near = CGSize(width: v.width * 0.75, height: v.height * 0.75)
    func away(_ k: Key) -> CGFloat { let r = rect(k); return hypot(r.midX - mid.x, r.midY - mid.y) }
    let sharp = keys(level, v), need = Set(sharp), gen = generation; needed = need
    // First a rough picture wherever there is nothing sharp, then the sharp one, then, with nothing else to do, what lies around it.
    let bare = sharp.filter { tiles[$0] == nil }.map(rect)
    var wanted: [(key: Key, rank: Int)] = keys(rough, v).map { k in (k, bare.contains(where: rect(k).intersects) && tiles[k] == nil ? 0 : Engine.ahead) } + sharp.map { ($0, 1) }
    let have = Set(wanted.map(\.key))
    wanted += (keys(rough, v.insetBy(dx: -near.width, dy: -near.height)) + keys(level, v.insetBy(dx: -s * 0.75, dy: -s * 0.75))).filter { !have.contains($0) }.map { ($0, Engine.ahead) }
    // A very light picture of a wide area comes before the rest of the preparations, for flicks faster than anything can be drawn.
    let base = keys(wide, v.insetBy(dx: -v.width * 2.5, dy: -v.height * 4)), empty = keys(rough, v).filter { tiles[$0] == nil }.map(rect)
    wanted = base.map { k in (k, tiles[k] == nil && rect(k).intersects(v) && empty.contains(where: rect(k).intersects) ? -1 : Engine.ahead) } + wanted
    let far = wanted.map { $0.key.level == wide ? 0 : away($0.key) }
    wanted = wanted.indices.sorted { (wanted[$0].rank, far[$0]) < (wanted[$1].rank, far[$1]) }.map { wanted[$0] }
    let hold = Set(wanted.map(\.key))
    engine.together { for (k, rank) in wanted where tiles[k] == nil || stale.contains(k) {
      // Something being prepared has come into view: ask again, ahead of the rest.
      if pending[k] != nil { if rank < (ranks[k] ?? 0) { pending[k] = nil } else { continue } }
      ticket += 1; let t = ticket
      pending[k] = t; ranks[k] = rank; stale.remove(k); liveLock.lock(); live.insert(t); liveLock.unlock()
      let r = rect(k), page = self.page!
      // Drop work the user has already scrolled past, and results replaced by a newer edit.
      engine.tile(page, r.insetBy(dx: -r.width / tile, dy: -r.width / tile), scale: tile / r.width, rank: rank, wires: wireLook, live: { [weak self] in self?.isLive(t) ?? false }) { [weak self] out in
        let shown: Any? = { switch out { case .draft(let im), .final(let im): return TileSurface.make(im) ?? im; case .cancelled: return nil } }()
        DispatchQueue.main.async {
          guard let self, self.generation == gen, self.pending[k] == t else { return }
          switch out {
          case .draft: if self.tiles[k] == nil, let im = shown { self.place(k, im) }
          case .final: self.pending[k] = nil; self.ranks[k] = nil; if let im = shown { self.place(k, im) }
          case .cancelled: self.pending[k] = nil; self.ranks[k] = nil; if self.rect(k).intersects(self.visiblePage) { self.refresh() }    // it came back into view
          }
        }
      }
    } }
    let wantedNow = Set(pending.filter { hold.contains($0.key) }.values)
    liveLock.lock(); live = wantedNow; liveLock.unlock()
    // Other zoom levels stay underneath until the sharp tiles have arrived.
    func drop(_ k: Key) { tiles[k]?.removeFromSuperlayer(); tiles[k] = nil; stale.remove(k) }
    if need.allSatisfy({ tiles[$0] != nil && !stale.contains($0) }) { for k in Array(tiles.keys) where !hold.contains(k) && k.level != level && k.level != rough && k.level != wide { drop(k) } }
    if tiles.count > budget { for k in tiles.keys.filter({ !hold.contains($0) }).map({ ($0, away($0)) }).sorted(by: { $0.1 > $1.1 }).prefix(tiles.count - budget).map(\.0) { drop(k) } }
  }
  /// Pictures made for tests draw layers in the order they were added, not by height as the screen does. Squares of one height share a pixel at
  /// their edges, so they are put in order too: otherwise the picture depends on which one was drawn first.
  func inOrder() { CATransaction.begin(); CATransaction.setDisableActions(true); world.sublayers = world.sublayers?.enumerated().sorted { ($0.element.zPosition, $0.element.position.y, $0.element.position.x, $0.offset) < ($1.element.zPosition, $1.element.position.y, $1.element.position.x, $1.offset) }.map(\.element); CATransaction.commit() }
  /// Every square that is held, for tests.
  var held: String { tiles.sorted { ($0.key.level, $0.key.y, $0.key.x) < ($1.key.level, $1.key.y, $1.key.x) }.map { k, l in "\(k.level):\(k.x),\(k.y) \((l.contents as? IOSurface).map { "\($0.width)" } ?? "?") z\(Int(l.zPosition))\(l.superlayer === world ? "" : " OUT")\(stale.contains(k) ? " old" : "")\(needed.contains(k) ? " in view" : "")" }.joined(separator: " | ") }
  /// Share of the view that shows the design at all, and share that is sharp. For tests.
  var coverage: (any: Double, sharp: Double) {
    let v = visiblePage; guard v.width > 0, !needed.isEmpty else { return (1, 1) }
    let have = tiles.keys.map { ($0.level, rect($0)) }, top = needed.first!.level; var any = 0, best = 0, n = 0
    for y in 0..<24 { for x in 0..<40 { n += 1; let p = CGPoint(x: v.minX + v.width * (CGFloat(x) + 0.5) / 40, y: v.minY + v.height * (CGFloat(y) + 0.5) / 24)
      let l = have.filter { $0.1.contains(p) }.map(\.0); if !l.isEmpty { any += 1 }; if l.contains(where: { $0 >= top }) { best += 1 } } }
    return (Double(any) / Double(n), Double(best) / Double(n))
  }
  private func place(_ k: Key, _ im: Any, tidy: Bool = true) {
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    let l = tiles[k] ?? CALayer()
    if tiles[k] == nil { l.anchorPoint = .zero; let q = rect(k), o = q.width / tile; l.frame = q.insetBy(dx: -o, dy: -o); l.edgeAntialiasingMask = [];   // one shared pixel hides seams
      l.zPosition = CGFloat(k.level); l.magnificationFilter = .linear; l.minificationFilter = .linear; world.addSublayer(l); tiles[k] = l }
    l.contents = im
    if tidy, needed.contains(k), pending[k] == nil, idle { preview.isHidden = true; refresh(); names.changed(); onSharp() }
  }
  /// Lets go of the squares that are not in view.
  func ease() { for k in Array(tiles.keys) where !needed.contains(k) { tiles[k]?.removeFromSuperlayer(); tiles[k] = nil; stale.remove(k) } }
  /// Only so many stay, the nearest to the view.
  func ease(leaving n: Int) { guard tiles.count > n else { return }; let v = visiblePage, c = CGPoint(x: v.midX, y: v.midY)
    for k in tiles.keys.filter({ !needed.contains($0) }).map({ k in (k, { let r = rect(k); return hypot(r.midX - c.x, r.midY - c.y) }()) }).sorted(by: { $0.1 > $1.1 }).prefix(tiles.count - n).map(\.0) { tiles[k]?.removeFromSuperlayer(); tiles[k] = nil; stale.remove(k) } }
  func keep() -> Kept? {
    var out: [Key: Any] = [:]; for (k, l) in tiles where rect(k).intersects(visiblePage) && !stale.contains(k) { if let c = l.contents { out[k] = c } }
    return out.isEmpty ? nil : Kept(out, self) }
  func restore(_ k: Kept) { if k.wires != wireLook { return }; for (key, im) in k.tiles { place(key, im, tidy: false) } }
  var previewShown: Bool { !preview.isHidden && preview.contents != nil }
  func setZoom(_ z: CGFloat, at p: CGPoint) {
    let q = CGPoint(x: origin.x + p.x / zoom, y: origin.y + p.y / zoom)
    zoom = min(max(z, 0.003), 64); origin = CGPoint(x: q.x - p.x / zoom, y: q.y - p.y / zoom); moved()
  }
  func fit(_ r: CGRect) {
    guard !r.isNull, r.width > 0, r.height > 0, max(abs(r.minX), abs(r.minY), abs(r.maxX), abs(r.maxY)) < 1e11, bounds.width > 100 else { return }
    onJump(); preview.isHidden = true     // another place: the picture is not of it
    zoom = min(max(min((bounds.width - 80) / r.width, (bounds.height - 80) / r.height), 0.003), 4)
    origin = CGPoint(x: r.midX - bounds.width / 2 / zoom, y: r.midY - bounds.height / 2 / zoom); moved()
  }
  /// Shows a picked layer. Nothing moves when it is in view, and the zoom only changes for one that doesn't fit. `taken` is covered on the right.
  func bring(_ r: CGRect, taken: CGFloat = 0) {
    guard let to = Sight.of(r, from: origin, zoom: zoom, room: CGSize(width: bounds.width - taken, height: bounds.height)) else { return }; onJump(); look(from: to.origin, to.zoom) }
  /// Called before the view jumps, and by the side buttons of a mouse.
  var onJump: () -> Void = {}, onSide: (Int) -> Void = { _ in }
  func look(from o: CGPoint, _ z: CGFloat) { preview.isHidden = true; zoom = min(max(z, 0.003), 64); origin = o; moved() }
  func arrange() { refresh(); onView() }
  /// Moves the view by this much of the page.
  func shiftView(_ x: CGFloat, _ y: CGFloat) { guard x != 0 || y != 0 else { return }; origin.x += x; origin.y += y; moved() }
  private func moved() { if only != nil { keepInside() }; movePreview(); refresh(); onView() }

  override func updateTrackingAreas() {
    trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)); super.updateTrackingAreas()
  }
  override func resetCursorRects() { if hand { addCursorRect(bounds, cursor: .openHand) } else if shape != nil { addCursorRect(bounds, cursor: .crosshair) } }
  /// The lines take their colors anew.
  func retone() { hoverLine.strokeColor = nil; twinLine.strokeColor = Look.mark.withAlphaComponent(0.5).cgColor; handle.strokeColor = Look.mark.cgColor; drawSelection() }
  /// Lines over the design are lighter on a dark page.
  func tone(dark: Bool) {
    let c = marking(selection, dark: dark).cgColor, h = marking(hovered.map { [$0] } ?? [], dark: dark).withAlphaComponent(dark ? 0.9 : 0.65).cgColor; guard outline.strokeColor != c || hoverLine.strokeColor != h else { return }
    CATransaction.begin(); CATransaction.setDisableActions(true); outline.strokeColor = c; handle.strokeColor = c; hoverLine.strokeColor = h; badge.backgroundColor = marking(selection, dark: false).cgColor; CATransaction.commit() }
  func screen(_ f: CGRect) -> CGRect { CGRect(x: (f.minX - origin.x) * zoom, y: (f.minY - origin.y) * zoom, width: f.width * zoom, height: f.height * zoom) }
  /// Outlines several layers at once, as when a list says which ones it means.
  func glow(_ l: [Node]) {
    let v = visiblePage; glowing = []; if hovered != nil { hover(nil) }; glowing = l; let p = CGMutablePath(); for n in l.prefix(5000) where n.pageFrame.intersects(v) { p.addPath(edge(n)) }
    CATransaction.begin(); CATransaction.setDisableActions(true); hoverLine.path = p.isEmpty ? nil : p; CATransaction.commit() }
  /// Another layer came under the pointer, or none.
  var onHover: () -> Void = {}
  func hover(_ n: Node?) {
    let new = n !== hovered; hovered = n; glowing = []; if new { names.update(); onHover() }; CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    tone(dark: names.darkPage); hoverLine.path = !Prefs.highlights ? nil : n.flatMap { n in selection.contains { $0 === n } ? nil : edge(n) }
  }
  /// Whether something that floats over the canvas is under a point of the window. Tracking goes on beneath it.
  var covered: (NSPoint) -> Bool = { _ in false }
  override func mouseMoved(with e: NSEvent) { byKey.mouse(); if covered(e.locationInWindow) { if hovered != nil { hover(nil) }; onLink(nil); NSCursor.arrow.set(); return }; aim(e.locationInWindow, e.modifierFlags) }
  /// Looks again at what is under a pointer that may not have moved, after layers changed.
  func aimAgain() {
    guard let w = window, w.isKeyWindow, NSEvent.pressedMouseButtons == 0 else { return }; let p = w.mouseLocationOutsideOfEventStream
    guard let top = w.contentView?.superview?.hitTest(p) ?? w.contentView?.hitTest(p), top === self || top.isDescendant(of: self) else { hover(nil); return }; hover(nil); aim(p, NSEvent.modifierFlags) }
  private func aim(_ at: NSPoint, _ keys: NSEvent.ModifierFlags) {
    if pointing { return }
    // Never wait for a drawing in progress just to show a hover outline.
    if shape != nil { onToolAt(convert(at, from: nil)) }
    guard !hand, !space, shape == nil, only == nil, let g = engine else { return }
    let p = pagePoint(at), deep = keys.contains(.command); if (knobs as? Knobs)?.point(p) == true { if hovered != nil { hover(nil) }; onLink(nil); measure(false); NSCursor.arrow.set(); return }; var n = names.hit(convert(at, from: nil))
    if n == nil { guard let found = g.glance({ aimed(p, deep: deep, $0) }) else { return }; n = found }
    if n !== hovered { hover(n) }; arranger.cursor(p, convert(at, from: nil)); onAim(convert(at, from: nil))
    if texting { onTypedAt(at) } else { let l = deep || arranger.isDragging || onHandle(p) ? nil : link(at: p); onLink(l); if l != nil { NSCursor.pointingHand.set() } }
    measure(keys.contains(.option))
  }
  /// The pointer moved while a drawing tool is in hand, or left.
  /// The pointer moved without a drawing tool, or left. What it is on is known by then.
  var onAim: (NSPoint?) -> Void = { _ in }
  var onToolAt: (NSPoint?) -> Void = { _ in }, onToolView: () -> Void = {}
  override func mouseExited(with e: NSEvent) { onToolAt(nil); onAim(nil); (knobs as? Knobs)?.point(nil); hover(nil); onLink(nil); measure(false) }
  /// Whether a press here takes hold of the selection's edge.
  private func onHandle(_ p: CGPoint) -> Bool { selection.count == 1 && canResize(selection[0]) && grip(at: p) != nil }
  override func flagsChanged(with e: NSEvent) { let on = e.modifierFlags.contains(.shift); if on != shifted { shifted = on; showTwins() }; if arranger.isDragging { arranger.again(e.modifierFlags) } else { measure(e.modifierFlags.contains(.option)) }; super.flagsChanged(with: e) }
  /// Layers in other frames that match the selected ones. They show while Shift is held.
  private(set) var twins: [Node] = [], twinsOf: [Node] = []; private var shifted = false
  func setTwins(_ l: [Node], of n: [Node]) { twins = l; twinsOf = n; showTwins() }
  private func showTwins() {
    guard shifted, !twins.isEmpty, drawing == nil, shape == nil, !texting else { if twinLine.path != nil { twinLine.path = nil }; return }
    let v = visiblePage, p = CGMutablePath(); for n in twins.prefix(2000) { let f = n.pageFrame; if f.intersects(v) || f.width == 0 || f.height == 0 { p.addRect(screen(f)) } }; CATransaction.begin(); CATransaction.setDisableActions(true); twinLine.path = p; CATransaction.commit() }
  /// Types a new name where the name stands.
  var onName: (Node) -> Void = { _ in }
  /// Outlines the frame that takes what is being dragged.
  func receive(_ n: Node?) { hoverLine.path = n.map { CGPath(rect: screen($0.pageFrame), transform: nil) } }
  /// Horizontal and vertical distance between the selected layer and the one under the pointer.
  func measure(_ held: Bool) {
    if pointing { return }
    let on = held || inspecting
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    distances = []; gapText.forEach { $0.isHidden = true }; gaps.path = nil
    hints.show(inspecting && ghost == nil && drawing == nil && only == nil && (selection.isEmpty || selection.count == 1 && hovered === selected) ? hovered : nil)
    guard on, ghost == nil, let a = selectionFrame, let n = hovered, !selection.contains(where: { $0 === n }) else { return }
    let b = n.pageFrame, p = CGMutablePath(), tint = NSColor(srgbRed: 0.78, green: 0.2, blue: 0.36, alpha: 1).cgColor
    p.addRect(screen(b)); var k = 0
    func line(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) {
      let d = Int((abs(x1 - x0) + abs(y1 - y0)).rounded()); guard d > 0, k < 2 else { return }
      let s = screen(CGRect(x: x0, y: y0, width: 0, height: 0)).origin, e = screen(CGRect(x: x1, y: y1, width: 0, height: 0)).origin; p.move(to: s); p.addLine(to: e); distances.append(d)
      let t = gapText[k], w = CGFloat("\(d)".count) * 7 + 10; k += 1
      t.string = "\(d)"; t.font = UI.font(11, .semibold); t.fontSize = 11; t.alignmentMode = .center; t.contentsScale = UI.sharp; t.cornerRadius = 4; t.backgroundColor = tint; t.foregroundColor = NSColor.white.cgColor; t.isHidden = false
      t.frame = CGRect(x: ((s.x + e.x) / 2 - w / 2).rounded(), y: ((s.y + e.y) / 2 - 8).rounded(), width: w, height: 16)
      if inspecting { let told = Handover.length(CGFloat(d)), wide = CGFloat(told.count) * 7 + 10; t.string = told; t.frame = CGRect(x: ((s.x + e.x) / 2 - wide / 2).rounded(), y: t.frame.minY, width: wide, height: 16) }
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
  /// With a frame selected: how far a guide on its way is from that frame, and inside it from what stands to both sides of it.
  func measure(guide v: CGFloat?, upright: Bool, at p: CGPoint) {
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }; distances = []; gapText.forEach { $0.isHidden = true }; gaps.path = nil
    guard let v, selection.count == 1, let n = selected, n.isOpen || n.p.type == "SYMBOL" && n.parent?.p.type == "CANVAS", let g = engine else { return }
    func lo(_ r: CGRect) -> CGFloat { upright ? r.minX : r.minY }; func hi(_ r: CGRect) -> CGFloat { upright ? r.maxX : r.maxY }; let f = n.pageFrame, cross = upright ? p.y : p.x
    func between(_ r: CGRect) -> Bool { upright ? r.minY <= cross && r.maxY >= cross : r.minX <= cross && r.maxX >= cross }
    var ends: [CGFloat] = []
    if v < lo(f) { ends = [lo(f)] } else if v > hi(f) { ends = [hi(f)] }
    else { let l = (g.peek { $0(n) } ?? []).filter { $0.p.visible != false }.map(\.pageFrame).filter(between), e = [lo(f), hi(f)] + l.flatMap { [lo($0), hi($0)] }; ends = [e.filter { $0 <= v }.max(), e.filter { $0 >= v }.min()].compactMap { $0 } }
    let path = CGMutablePath(), mid = between(f) ? cross : upright ? f.midY : f.midX; var k = 0
    for e in ends where abs(e - v) >= 0.5 {
      let a = screen(CGRect(x: upright ? v : mid, y: upright ? mid : v, width: 0, height: 0)).origin, b = screen(CGRect(x: upright ? e : mid, y: upright ? mid : e, width: 0, height: 0)).origin, d = Int(abs(e - v).rounded()); path.move(to: a); path.addLine(to: b); distances.append(d); label(k, "\(d)", at: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)); k += 1 }
    gaps.path = path; gaps.fillColor = nil; gaps.strokeColor = Arranger.tint; gaps.lineWidth = 1 }
  private func label(_ k: Int, _ s: String, at p: CGPoint) {
    guard gapText.indices.contains(k) else { return }; let t = gapText[k], w = CGFloat(s.count) * 7 + 10
    t.string = s; t.font = UI.font(11, .semibold); t.fontSize = 11; t.alignmentMode = .center; t.contentsScale = UI.sharp; t.cornerRadius = 4; t.backgroundColor = Arranger.tint; t.foregroundColor = NSColor.white.cgColor; t.isHidden = false
    t.frame = CGRect(x: (p.x - w / 2).rounded(), y: (p.y - 8).rounded(), width: w, height: 16) }
  override func menu(for e: NSEvent) -> NSMenu? {
    if e.type == .leftMouseDown, !Prefs.controlClicks { return nil }
    guard shape == nil, !hand, only == nil else { return nil }
    let p = pagePoint(e); if let n = names.hit(convert(e.locationInWindow, from: nil)) { if !selection.contains(where: { $0 === n }) { selected = n; onSelect(n) } } else if !selection.contains(where: { $0.pageFrame.contains(p) }) { selected = hit(p, deep: e.modifierFlags.contains(.command)); onSelect(selected) }
    if let m = selected.map(menuFor) ?? emptyMenu() { ContextMenu.show(m.entries(), at: e, in: self) }; return nil
  }
  /// Choosing and placing with the keyboard.
  private(set) lazy var byKey = KeyCursor(self)
  private(set) lazy var hints = LookHints(self)
  /// "Parent components are now highlighted on the canvas with a dotted line when selected": the frame around what is selected.
  private func showParent() {
    var f: Node?; if !texting, drawing == nil, shape == nil, !arranger.isDragging, let p = selection.first?.parent, ["FRAME", "SYMBOL", "INSTANCE"].contains(p.p.type ?? ""), !p.isGroup, selection.prefix(2000).allSatisfy({ $0.parent === p }) { f = p }
    guard let f, let z = f.p.size else { if parentLine.path != nil { parentLine.path = nil }; return }
    let t = f.toPage, l = CGMutablePath(); l.addLines(between: [CGPoint.zero, CGPoint(x: z.width, y: 0), CGPoint(x: z.width, y: z.height), CGPoint(x: 0, y: z.height)].map { let q = $0.applying(t); return CGPoint(x: (q.x - origin.x) * zoom, y: (q.y - origin.y) * zoom) }); l.closeSubpath()
    CATransaction.begin(); CATransaction.setDisableActions(true); parentLine.strokeColor = marking([f], dark: names.darkPage).cgColor; parentLine.path = l; CATransaction.commit() }
  func drawSelection() {
    defer { byKey.place(); showParent(); hints.follow() }
    defer { if let t = tracks, !t.isHidden { t.needsDisplay = true } }
    defer { arranger.pivot.place(); onOverlay(); if shape != nil { onToolView() }; ties.place(); knobs?.needsDisplay = true; if let h = handles, !h.isHidden { h.needsDisplay = true }; arrows?.place() }
    if hovered != nil { hover(hovered) } else if !glowing.isEmpty { glow(glowing) }; if shifted || twinLine.path != nil { showTwins() }
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    if drawing != nil, let l = rule { let p = CGMutablePath(); p.move(to: screen(CGRect(origin: l.0, size: .zero)).origin); p.addLine(to: screen(CGRect(origin: l.1, size: .zero)).origin); outline.path = p; handle.path = nil; badge.isHidden = true; return }
    if drawing != nil, let g = ghost { outline.path = CGPath(rect: screen(g), transform: nil); handle.path = nil; badge.isHidden = true; return }
    if texting, !pointing, selection.count > 1 { let l = CGMutablePath(); for n in selection where n !== typed { l.addRect(screen(n.pageFrame)) }; tone(dark: names.darkPage); outline.path = l; handle.path = nil; badge.isHidden = true; return }
    guard !texting, let whole = gripFrame else { outline.path = nil; handle.path = nil; badge.isHidden = true; return }
    if let s = slant { let l = CGMutablePath(), k = CGMutablePath(); tone(dark: names.darkPage); draw(s, l, gripped.allSatisfy(canPull) ? k : nil); outline.path = l; handle.path = k; label(s.box.size.width, s.box.size.height, l.boundingBoxOfPath); return }
    let f = arranger.pulled(whole) ?? whole
    let r = CGRect(x: (f.minX - origin.x) * zoom, y: (f.minY - origin.y) * zoom, width: f.width * zoom, height: f.height * zoom)
    tone(dark: names.darkPage); let lines = CGMutablePath(); lines.addRect(r)
    if selection.count > 1 { let some = marked; for n in selection { if !Scene.straight(n.toPage) { lines.addPath(edge(n)); continue }; lines.addRect(screen(some.isEmpty || some.contains { $0 === n } ? Arranger.fit(n.pageFrame, from: whole, to: f) : along(n, whole, f))) }; if !some.isEmpty, ghost == nil, let all = selectionFrame { lines.addRect(screen(all)) } }
    outline.path = lines
    label(f.width, f.height, r)
    let knobs = CGMutablePath()
    if gripped.allSatisfy(canPull) { for k in grips(r) { knobs.addRect(CGRect(x: r.minX + r.width * k.x - 3.5, y: r.minY + r.height * k.y - 3.5, width: 7, height: 7)) } }
    handle.path = knobs
  }
  /// What stands under the selection, for tests.
  var badgeText: String { badge.string as? String ?? "" }
  private func label(_ w: CGFloat, _ h: CGFloat, _ r: CGRect) {
    let size = "\(Field.text(Double(w)))\(arranger.full.word(0)) × \(Field.text(Double(h)))\(arranger.full.word(1))" + (selection.count == 1 && selection.first.map(Editor.moves) == true ? "  GIF" : ""), bw = CGFloat(size.count) * 6.6 + 12
    badge.string = size; badge.isHidden = arranger.moving; badge.frame = badgePlace(r, bw) }
  /// The size stands below the selection, or at the bottom of the view when the selection goes on below that, always under the part in view.
  private func badgePlace(_ r: CGRect, _ w: CGFloat) -> CGRect {
    let v = r.insetBy(dx: -1, dy: -1).intersection(bounds), low = bounds.maxY - 24
    guard !v.isNull else { return CGRect(x: (r.midX - w / 2).rounded(), y: (r.maxY + 7).rounded(), width: w.rounded(), height: 17) }
    return CGRect(x: min(max(v.midX - w / 2, 24), max(24, bounds.maxX - w - 4)).rounded(), y: (r.minY < low ? min(r.maxY + 7, low) : r.maxY + 7).rounded(), width: w.rounded(), height: 17)
  }
  /// The squares there is room for around a box on screen. On something tiny one is left, so the rest of it can be taken hold of.
  func grips(_ r: CGRect) -> [CGPoint] {
    if isRule { return arranger.scaling ? [CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5)] : [] }     // the ends of a line are dragged on their own, see `lineKnobs`
    let flat = r.height < 14, thin = r.width < 14
    if flat, thin { return [CGPoint(x: 1, y: 1)] }
    if flat { return [CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5)] + (r.width > 30 ? [CGPoint(x: 0.5, y: 1)] : []) }
    if thin { return [CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1)] + (r.height > 30 ? [CGPoint(x: 1, y: 0.5)] : []) }
    return Self.grips.filter { ($0.x != 0.5 || r.width > 30) && ($0.y != 0.5 || r.height > 30) }
  }
  /// The square under a point of the page. Inside something small only a press right on it counts, or it could never be moved.
  func grip(at p: CGPoint, squares: Bool = false) -> CGPoint? {
    guard let f = gripFrame else { return nil }; var r = screen(f), q = screen(CGRect(origin: p, size: .zero)).origin; if let s = slant { (r, q) = laid(s, p) }
    let reach: CGFloat = min(r.width, r.height) < 24 && r.contains(q) ? 3.5 : 8
    return grips(r).map { ($0, hypot(q.x - r.minX - r.width * $0.x, q.y - r.minY - r.height * $0.y)) }.filter { $0.1 < reach }.min { $0.1 < $1.1 }?.0 ?? (squares || isRule ? nil : side(r, q))
  }
  /// The side of the box under a point: a little outside it, and less inside something small.
  func side(_ r: CGRect, _ q: CGPoint) -> CGPoint? {
    guard r.width > 10 || r.height > 10, r.insetBy(dx: -4, dy: -4).contains(q) else { return nil }
    func near(_ v: CGFloat, _ low: CGFloat, _ high: CGFloat) -> (CGFloat, CGFloat)? { let inner = min(4, (high - low) / 8), a = v - low, b = high - v; return [(0, a), (1, b)].filter { $0.1 >= -4 && $0.1 <= inner }.map { ($0.0, abs($0.1)) }.min { $0.1 < $1.1 } }
    let x = near(q.x, r.minX, r.maxX), y = near(q.y, r.minY, r.maxY); if let x, x.1 <= y?.1 ?? .infinity { return CGPoint(x: x.0, y: 0.5) }; return y.map { CGPoint(x: 0.5, y: $0.0) }
  }
  /// The side that was pressed while its layer was selected already. A second press on it sets how the layer takes its size.
  private var edged: (side: CGPoint, layer: Node)?
  var onEdge: (Node, Int, Bool) -> Void = { _, _, _ in }
  static let grips = [(0, 0), (0.5, 0), (1, 0), (0, 0.5), (1, 0.5), (0, 1), (0.5, 1), (1, 1)].map { CGPoint(x: $0.0, y: $0.1) }
  /// Frames in a grid that comes out differently here keep their size.
  func canResize(_ n: Node) -> Bool { n.isLoose && engine?.scene.hindrance(n) == nil && (n === textBox || n.p.type == "TEXT" && selection.count > 1 || ["ROUNDED_RECTANGLE", "RECTANGLE", "FRAME", "SYMBOL", "ELLIPSE", "INSTANCE", "SECTION", "SLICE", "LINE"].contains(n.p.type ?? "") || n.isShape) && (n.p.stack != 3 || n.p.type == "INSTANCE" || engine?.scene.arranges(n) == true) }
  /// Whether the squares around it can be dragged. The scale tool takes nearly everything.
  func canPull(_ n: Node) -> Bool { inspecting ? false : arranger.scaling ? n.isLoose && engine?.scene.hindrance(n) == nil && engine?.scene.unscalable(n) == nil : canResize(n) }
  /// The innermost frame under a point, where something new should go. Every tool and drop asks here.
  func container(_ p: CGPoint) -> Node? { guard let g = engine, let r = page else { return page }; landed = p; return g.sync { g.scene.landing(p, in: r) } }
  /// The same for what is about to be made. Says why when nothing can go there, instead of putting it somewhere else.
  func taker(_ p: CGPoint) -> Node? { guard let n = container(p) else { return nil }; if let g = engine, let o = g.sync({ g.scene.refusal(into: n) }) { arranger.onRefuse(o); return nil }; return n }
  /// What a press picks: a neighbour of what is selected inside a group, or else the layer that `hit` finds. `deeper` goes one level into it.
  private func aimed(_ p: CGPoint, deep: Bool, deeper: Bool = false, _ kids: (Node) -> [Node]) -> Node? {
    if deep || !deeper && !selection.contains(where: \.isNested) { return find(p, deep: deep, kids) }; return find(p, deep: true, kids)?.reach(selection, deeper: deeper) }
  func press(_ p: CGPoint, deep: Bool, deeper: Bool) -> Node? { engine?.peek { aimed(p, deep: deep, deeper: deeper, $0) } }
  func hit(_ p: CGPoint, deep: Bool) -> Node? { engine?.peek { find(p, deep: deep, $0) } }
  /// The deepest layer at a point of the page, from what is built already. nil too when that would mean waiting.
  func spotted(_ p: CGPoint) -> Node? { engine?.glance { find(p, deep: true, $0) } ?? nil }
  private func find(_ p: CGPoint, deep: Bool, _ kids: (Node) -> [Node]) -> Node? {
    func go(_ n: Node, _ p: CGPoint) -> Node? {
      guard n.p.visible != false, n.p.pinned != true, let t = n.p.transform, abs(t.a * t.d - t.b * t.c) > 1e-9 else { return nil }
      let q = p.applying(t.inverted()), box = CGRect(origin: .zero, size: n.p.size ?? .zero), near = max((n.p.strokeWeight ?? 1) / 2, 5 / zoom), inside = n.takes(q, near: near)
      // What lies under a slice stays within reach: only its edge takes a click.
      if n.isSlice { let r = 5 / zoom; return box.insetBy(dx: -r, dy: -r).contains(q) && !box.insetBy(dx: r, dy: r).contains(q) ? n : nil }
      if n.clips && !inside { return nil }
      if inspecting, Prefs.icons, Asset.isIcon(n, kids) { return inside ? n : nil }
      if deep || n.isOpen {
        for k in n.stacked(kids(n)).reversed() { if let h = go(k, q) { return h } } }
      return inside ? n : nil
    }
    for k in (page.map(kids) ?? []).reversed() { if let h = go(k, p) { return h } }
    return nil
  }
  func pagePoint(_ e: NSEvent) -> CGPoint { pagePoint(e.locationInWindow) }
  /// From a place in the window.
  func pagePoint(_ at: NSPoint) -> CGPoint { let p = convert(at, from: nil); return CGPoint(x: origin.x + p.x / zoom, y: origin.y + p.y / zoom) }
  override func mouseDown(with e: NSEvent) {
    byKey.stop()
    onPress(); window?.makeFirstResponder(self); if only != nil { onAdvance(); return }
    if space || hand { panning = true; NSCursor.closedHand.push(); return }
    if !e.modifierFlags.contains(.shift) { arrows?.mode?.letGo() }
    let p = pagePoint(e)
    if e.clickCount == 2, shape == nil { onTwice(p) }
    if shape == "TEXT", let n = hit(p, deep: true), n.p.type == "TEXT" { onShape(nil); selected = n; onSelect(n); _ = onText(n, p); return }
    if shape != nil { if let c = shape == "SECTION" ? container(p) : taker(p) { drawnOver = selection; selected = nil; drawing = (arranger.startDrawing(p, in: c, free: e.modifierFlags.contains(.control)), c) }; return }
    let title = names.hit(convert(e.locationInWindow, from: nil)); if let title, e.clickCount == 2 { selected = title; onSelect(title); onName(title); return }     // twice on a name changes it
    let side = title == nil && !inspecting && !arranger.scaling && selection.count == 1 && canResize(selection[0]) ? grip(at: p).flatMap { ($0.x == 0.5) != ($0.y == 0.5) ? $0 : nil } : nil
    if e.clickCount == 2, let side, let was = edged, was.side == side, was.layer === selection[0] { edged = nil; onEdge(was.layer, side.y == 0.5 ? 0 : 1, e.modifierFlags.contains(.option)); return }
    if e.clickCount == 1 { edged = side.map { ($0, selection[0]) } }
    linkDown = title == nil && e.clickCount == 1 && e.modifierFlags.intersection([.command, .shift, .option, .control]).isEmpty && !onHandle(p) ? link(at: p).map { ($0.spot.goal, e.locationInWindow) } : nil
    if title == nil, e.clickCount == 2, let n = press(p, deep: e.modifierFlags.contains(.command), deeper: true), n.isWords { selected = n; onSelect(n); if onText(n, p) { return } }
    if title == nil, e.clickCount == 2, selection.count == 1, let n = hit(p, deep: true), n === selected, onPoints(n) { return }
    arranger.down(e, p, on: title)
  }
  private func pan(_ e: NSEvent) { let k = zoom * UI.scale; origin.x -= e.deltaX / k; origin.y -= e.deltaY / k; moved() }
  // Holding the scroll wheel moves the view, whatever tool is chosen. Selection and typing stay as they are.
  private var wheeling = false
  override func otherMouseDown(with e: NSEvent) { if e.buttonNumber == 3 || e.buttonNumber == 4 { onSide(e.buttonNumber == 3 ? -1 : 1); return }; guard e.buttonNumber == 2, !panning, !wheeling else { super.otherMouseDown(with: e); return }; wheeling = true; wheelFrom = e.locationInWindow; hover(nil); NSCursor.closedHand.push() }
  override func otherMouseDragged(with e: NSEvent) { guard wheeling, e.buttonNumber == 2 else { super.otherMouseDragged(with: e); return }; NSCursor.closedHand.set(); pan(e) }
  override func otherMouseUp(with e: NSEvent) { guard wheeling, e.buttonNumber == 2 else { super.otherMouseUp(with: e); return }; wheeling = false; NSCursor.pop(); window?.invalidateCursorRects(for: self)
    // "Open selected links using middle-click": a press that doesn't move the view.
    if let q = wheelFrom, hypot(e.locationInWindow.x - q.x, e.locationInWindow.y - q.y) < 3, let l = link(at: pagePoint(e)) { onFollow(l.spot.goal) }; wheelFrom = nil }
  private var wheelFrom: NSPoint?
  // With that setting the right button moves the view, and opens the menu when it is let go in the same place.
  private var right: (at: NSPoint, moved: Bool)?
  override func rightMouseDown(with e: NSEvent) { guard Prefs.rightPans, only == nil else { super.rightMouseDown(with: e); return }; window?.makeFirstResponder(self); right = (e.locationInWindow, false) }
  override func rightMouseDragged(with e: NSEvent) {
    guard let r = right else { super.rightMouseDragged(with: e); return }; let p = e.locationInWindow
    if !r.moved { guard hypot(p.x - r.at.x, p.y - r.at.y) >= 4 else { return }; right?.moved = true; hover(nil); NSCursor.closedHand.push(); origin.x -= (p.x - r.at.x) / zoom / UI.scale; origin.y += (p.y - r.at.y) / zoom / UI.scale; moved(); return }
    NSCursor.closedHand.set(); pan(e) }
  override func rightMouseUp(with e: NSEvent) { guard let r = right else { super.rightMouseUp(with: e); return }; right = nil; if r.moved { NSCursor.pop(); window?.invalidateCursorRects(for: self) } else { _ = menu(for: e) } }
  override func mouseDragged(with e: NSEvent) {
    if panning { pan(e); return }
    if space, let w = drawing { drawing = (CGPoint(x: w.start.x + (e.deltaX / zoom / UI.scale).rounded(), y: w.start.y + (e.deltaY / zoom / UI.scale).rounded()), w.parent) }     // Space moves what is being drawn
    if let w = drawing {
      let p = arranger.corner(pagePoint(e), free: e.modifierFlags.contains(.control) || e.modifierFlags.contains(.shift))
      if ruling { rule = (w.start, e.modifierFlags.contains(.shift) ? Editor.straight(w.start, p) : p); drawSelection(); return }
      var x = p.x - w.start.x, y = p.y - w.start.y
      if e.modifierFlags.contains(.shift) { let m = max(abs(x), abs(y)); x = x < 0 ? -m : m; y = y < 0 ? -m : m }
      ghost = CGRect(x: min(w.start.x, w.start.x + x), y: min(w.start.y, w.start.y + y), width: abs(x), height: abs(y)); drawSelection(); return
    }
    arranger.dragged(e, pagePoint(e))
  }
  override func mouseUp(with e: NSEvent) {
    if panning { panning = false; NSCursor.pop(); return }
    if let w = drawing, ruling { let to = rule.map { hypot($0.1.x - $0.0.x, $0.1.y - $0.0.y) * zoom > 2 ? $0.1 : nil } ?? nil; drawing = nil; rule = nil; arranger.clear(); onLine(shape == "ARROW", w.start, to ?? CGPoint(x: w.start.x + 100, y: w.start.y), space ? page ?? w.parent : w.parent); return }
    if drawing != nil, shape != nil { finishDrawing(); return }
    arranger.up(e); if let (g, at) = linkDown { linkDown = nil; if hypot(e.locationInWindow.x - at.x, e.locationInWindow.y - at.y) < 3 { onFollow(g) } }
  }
  /// The tool in use makes one layer at once, not from two points or a path.
  var takesReturn: Bool { ["FRAME", "SECTION", "SLICE", "ROUNDED_RECTANGLE", "ELLIPSE", "REGULAR_POLYGON", "STAR", "TEXT"].contains(shape ?? "") && only == nil }
  /// What a click with the tool at this place does.
  func clickPlace(_ p: CGPoint) { guard takesReturn, let c = shape == "SECTION" ? container(p) : taker(p) else { return }; onPress(); drawnOver = selection; selected = nil; drawing = (arranger.startDrawing(p, in: c, free: true), c); finishDrawing() }
  /// What was selected when drawing began.
  private(set) var drawnOver: [Node] = []
  private func finishDrawing() {
    defer { drawnOver = [] }
    if let w = drawing, let type = shape {
      var g = ghost ?? CGRect(origin: w.start, size: .zero); drawing = nil; ghost = nil; arranger.clear()
      var top = type == "FRAME" && ["CANVAS", "SECTION"].contains(w.parent.p.type ?? "")
      // "The first frame on an empty page lands at 0, 0": a click with the Frame tool, not one that is drawn.
      if top, g.width < 1, g.height < 1, w.parent.p.type == "CANVAS", !w.parent.hasChildren { g.origin = .zero; let z = frameSize ?? CGSize(width: 100, height: 100); DispatchQueue.main.async { [weak self] in guard let self, let f = self.selectionFrame, !self.visiblePage.contains(f) else { return }; self.fit(CGRect(origin: .zero, size: z)) } }
      if top, g.width < 1, g.height < 1, let z = frameSize { g.size = z }     // a click makes a frame like the last one
      if type != "TEXT", g.width < 1 || g.height < 1 { g = CGRect(origin: g.origin, size: CGSize(width: max(g.width, 100), height: max(g.height, 100))) }   // a click places a default size
      let home = type == "SECTION" ? w.parent : taking(g, from: w.parent, words: type == "TEXT"); if type == "FRAME" { top = ["CANVAS", "SECTION"].contains(home.p.type ?? "") }
      if top { frameSize = g.size }; onDraw(type, g, home); return
    }
  }
  /// What a drawn layer goes into: the frame it was started in when that is larger, else what lies around it. With Space held it stays out of all frames.
  private func taking(_ g: CGRect, from n: Node, words: Bool) -> Node {
    if space, !n.insideInstance { return page ?? n }; var k = n
    while !words, !k.insideInstance, k.p.type != "CANVAS", k.isGroup || k.p.type != "SECTION" && (k.p.size.map { g.width >= $0.width && g.height >= $0.height } ?? false), let up = k.parent { k = up }
    return k }
  /// The size of the last frame made on this file's pages since it was opened.
  var frameSize: CGSize?
  /// The last place something was asked to go to.
  private(set) var landed: CGPoint?
  var onPoints: (Node) -> Bool = { _ in false }, onNudge: (CGFloat, CGFloat) -> Void = { _, _ in }
  /// The box around everything selected, on the page.
  /// Layers of an evenly spaced selection that are changed alone, see HandleView. The squares for resizing stand around them.
  var marks: [Node] = []
  var marked: [Node] { let l = lead; return !l.isEmpty ? l : arranger.scaling ? [] : marks }
  /// With Multi-edit variants, the selected layers of the variant that was clicked last, see MultiEdit. The squares stand around them, and the others do the same.
  var lead: [Node] { leading(selection) }; var leading: ([Node]) -> [Node] = { _ in [] }
  /// The box around everything selected in the other variants too, and where one of those layers goes while the lead is dragged.
  var wholeFrame: CGRect? { selection.isEmpty ? nil : selection.reduce(CGRect.null) { $0.union($1.pageFrame) } }
  var along: (Node, CGRect, CGRect) -> CGRect = { n, _, _ in n.pageFrame }
  /// Pressed twice, before anything else is done with it.
  var onTwice: (CGPoint) -> Void = { _ in }
  var gripFrame: CGRect? { marked.isEmpty ? selectionFrame : marked.reduce(CGRect.null) { $0.union($1.pageFrame) } }
  var gripped: [Node] { marked.isEmpty ? selection : marked }
  var selectionFrame: CGRect? { let l = lead; return l.isEmpty ? wholeFrame : l.reduce(CGRect.null) { $0.union($1.pageFrame) } }
  override func scrollWheel(with e: NSEvent) {
    if e.modifierFlags.contains(.command) { setZoom(zoom * exp(e.scrollingDeltaY * 0.01), at: convert(e.locationInWindow, from: nil)); return }
    // A wheel with steps can zoom. A trackpad always moves the view.
    if Prefs.wheelZooms, !e.hasPreciseScrollingDeltas, e.scrollingDeltaY != 0 { setZoom(zoom * exp(max(-3, min(3, e.scrollingDeltaY)) * 0.1), at: convert(e.locationInWindow, from: nil)); return }
    let k: CGFloat = e.hasPreciseScrollingDeltas ? 1 : 12
    origin.x -= e.scrollingDeltaX * k / zoom / UI.scale; origin.y -= e.scrollingDeltaY * k / zoom / UI.scale; moved()
  }
  /// "Double-tap with one finger" on a Magic Mouse, or with two on a trackpad: closer to the layer under the pointer, and back: https://help.figma.com/hc/en-us/articles/360041065034
  private var tapped: (origin: CGPoint, zoom: CGFloat, to: CGFloat)?
  override func smartMagnify(with e: NSEvent) {
    if let t = tapped, abs(t.to - zoom) < 0.001 { tapped = nil; onJump(); look(from: t.origin, t.zoom); return }
    let was = (origin, zoom), p = pagePoint(e); if let n = hit(p, deep: false), n.pageFrame.width > 0 { fit(n.pageFrame) } else { setZoom(zoom * 2, at: convert(e.locationInWindow, from: nil)) }; tapped = (was.0, was.1, zoom) }
  override func magnify(with e: NSEvent) { setZoom(zoom * (1 + e.magnification), at: convert(e.locationInWindow, from: nil)) }
  override func keyDown(with e: NSEvent) {
    let step: CGFloat = e.modifierFlags.contains(.shift) ? Prefs.step : Prefs.small
    if onKey(e) { return }
    switch e.keyCode {
    case 49: if !space { space = true; if arranger.isDragging { arranger.again(e.modifierFlags) } else { NSCursor.openHand.set() } }
    case 9 where !e.modifierFlags.contains(.command): onTool(false)
    case 4 where !e.modifierFlags.contains(.command): onTool(true)
    case 53: if (knobs as? Knobs)?.stop() == true || arrows?.stop() == true || arranger.cancel() || shape == nil && onEscape() { return }; if shape != nil { onShape(nil) } else { selected = nil; onSelect(nil) }
    case 123...126 where selection.isEmpty || shape != nil || hand:      // nothing to move, or a tool is on: the view goes that way
      let d: CGFloat = e.modifierFlags.contains(.shift) ? 200 : 50; origin.x += (e.keyCode == 123 ? -d : e.keyCode == 124 ? d : 0) / zoom; origin.y += (e.keyCode == 126 ? -d : e.keyCode == 125 ? d : 0) / zoom; moved()
    case 123, 124, 125, 126:
      onNudge(e.keyCode == 123 ? -step : e.keyCode == 124 ? step : 0, e.keyCode == 126 ? -step : e.keyCode == 125 ? step : 0)
    case 18 where e.modifierFlags.contains(.shift): if let p = page { fit(Painter.bounds(p)) }
    case 19 where e.modifierFlags.contains(.shift): if let f = wholeFrame { fit(f) }
    default: super.keyDown(with: e) }
  }
  /// The space bar was let go, for whoever takes the presses instead of the canvas.
  var onSpaceUp: () -> Void = {}
  override func keyUp(with e: NSEvent) { if e.keyCode == 49 { onSpaceUp() }; if KeyMap.turn(e).keyCode == 6 { arranger.zooming = false };  if e.keyCode == 49 { space = false; if arranger.isDragging { arranger.again(e.modifierFlags) } else { NSCursor.arrow.set() } } else { super.keyUp(with: e) } }
}

extension Canvas {
  /// What the canvas shows, without the layers that show it. Pictures never change, so this can be read on any thread.
  final class Kept: @unchecked Sendable { let tiles: [Key: Any], origin: CGPoint, zoom: CGFloat, size: CGSize, scale: CGFloat, ground: CGColor, tile: CGFloat, wires: Wires
    init(_ t: [Key: Any], _ c: Canvas) { tiles = t; origin = c.origin; zoom = c.zoom; size = c.bounds.size; scale = c.density; ground = c.effectiveAppearance.resolve(Look.ground).cgColor; tile = c.tile; wires = c.wireLook }
    func picture() -> CGImage? {
      let space = (tiles.values.contains { ($0 as? IOSurface).map(TileSurface.profile) == .p3 } ? ColorProfile.p3 : .srgb).space
      guard let g = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
      g.setFillColor(ground); g.fill(CGRect(x: 0, y: 0, width: g.width, height: g.height)); g.scaleBy(x: scale, y: scale); g.interpolationQuality = .medium
      for (k, x) in tiles.sorted(by: { $0.key.level < $1.key.level }) {
        guard let im = (x as? IOSurface).flatMap(TileSurface.image) ?? (CFGetTypeID(x as CFTypeRef) == CGImage.typeID ? (x as! CGImage) : nil) else { continue }
        let s = CanvasLevel.size(k.level), o = s / tile, r = CGRect(x: CGFloat(k.x) * s - o, y: CGFloat(k.y) * s - o, width: s + 2 * o, height: s + 2 * o)
        g.draw(im, in: CGRect(x: (r.minX - origin.x) * zoom, y: size.height - (r.maxY - origin.y) * zoom, width: r.width * zoom, height: r.height * zoom)) }
      return g.makeImage()
    } }
}
