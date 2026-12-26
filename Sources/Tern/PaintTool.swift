import AppKit
import FigCodec
import simd

/// The fill the Paint tool has in hand. Opens the color window with colors and gradients.
final class FillWell: Control, Pickable, LoosePaint {
  let plain = false
  private(set) var fill: LooseFill?; private weak var engine: Engine?; weak var node: Node?
  var changed: () -> Void = {}
  init() { super.init(frame: .zero); toolTip = "Paint color"; setAccessibilityElement(true); setAccessibilityRole(.colorWell); setAccessibilityLabel("Paint color") }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: UI.height, height: UI.height) }
  override var acceptsFirstResponder: Bool { takesFocus }
  /// Starts with the fill of the layer, and keeps what was chosen for as long as the file is open.
  func ready(_ g: Engine, _ n: Node?) { node = n; if engine !== g || fill == nil { engine = g; hold(g.sync { n.flatMap { g.scene.looseFill(of: $0) }.flatMap { [0, 1, 2, 3, 4, 5, 8].contains($0.paint.type) ? $0 : nil } ?? (try? g.scene.looseFill(color: [0.85, 0.85, 0.85])) }) } }
  func hold(_ f: LooseFill?) { guard fill != f || fill?.data != f?.data else { return }; fill = f; needsDisplay = true; setAccessibilityValue(f.map(words)); toolTip = "Paint color" + (source.map { ": " + $0.name } ?? ""); changed() }
  private func make(_ f: (Engine, LooseFill) throws -> LooseFill) { guard let now = fill, let g = engine else { return }; do { hold(try g.sync { try f(g, now) }) } catch { if let r = error as? Refusal { (NSApp.delegate as? App)?.editor.say(r) } } }
  /// Changes it from the color window.
  func change(_ c: PaintChange) { make { g, f in try g.scene.change(f, c, on: node) } }
  func change(picture c: PictureChange) {
    guard let node else { return }
    // It shows before it is in the file.
    if case .use(let p) = c, let g = engine { g.archive.lend("images/" + p.hash, p.data) }; make { g, f in try g.scene.change(f, picture: c, on: node) } }
  func wear(_ s: SharedStyle) { make { g, _ in try g.scene.looseFill(style: s) } }
  /// What it shows, in words.
  private func words(_ f: LooseFill) -> String {
    if let t = source { return t.name }; let p = f.paint; return p.type == 0 ? "#" + ColorField.hex(NSColor(p.color)) : p.type == 5 ? "Image" : p.type == 8 ? "Pattern" : "Gradient" }
  override func draw(_ r: NSRect) {
    box(pressed || glows ? UI.raisedDown : hovering ? UI.raised : .clear, nil, focus: focused); let q = NSRect(x: ((bounds.width - 16) / 2).rounded(), y: ((bounds.height - 16) / 2).rounded(), width: 16, height: 16); guard let p = fill?.paint else { return }
    if p.type == 0 { let o = NSBezierPath(roundedRect: q, xRadius: 3.5, yRadius: 3.5); Checker.split(chosen, o, q); let e = NSBezierPath(roundedRect: q.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3); UI.popoverEdge.setStroke(); e.stroke() } else if p.isGradient { Editor.paintSample(p, q, radius: 3) } else { (NSApp.delegate as? App)?.editor.pictureSample(p, q) { [weak self] in self?.needsDisplay = true } } }
  private func open() { guard isEnabled else { return }; PaintWindow.open(self) }
  override func mouseDown(with e: NSEvent) { settle(); open() }
  override func keyDown(with e: NSEvent) { if [36, 49, 125].contains(e.keyCode) { open() } else { super.keyDown(with: e) } }
  override func accessibilityPerformPress() -> Bool { open(); return isEnabled }

  var spot: PickSpot { var s = PickSpot(role: "paint tool"); s.node = node; s.paint = (.fills, 0); s.loose = self; s.follow = { [weak self] g in self?.change(.follow(0, g)) }; s.wear = { [weak self] t in self?.wear(t); PaintWindow.current?.picker.back() }; return s }
  /// The style or variable it follows. Letting go of it keeps the color.
  var source: ColourTag? {
    guard let f = fill, let e = (NSApp.delegate as? App)?.editor else { return nil }; let p = f.paint, c = Array(p.color.prefix(3)) + [p.opacity]
    if let g = f.style { var t = e.tag(g, c) { [weak self] in self?.change(.opacity(0, p.opacity)) }; t?.isStyle = true; return t }; return e.tag(p.colorLink, c) { [weak self] in self?.change(.follow(0, nil)) } }
  var chosen: NSColor { guard let p = fill?.paint else { return .white }; return NSColor(p.type == 0 ? p.color : p.stops.first?.0 ?? [1, 1, 1]).withAlphaComponent(p.opacity) }
  var sees: Bool { true }
  var glows = false { didSet { needsDisplay = true } }
  func show(picked c: NSColor) { let v = c.parts; change(.color(0, Array(v.prefix(3)))); change(.opacity(0, v[3])) }
  func finish(picked c: NSColor, from old: NSColor) { show(picked: c) }
}

/// What the Paint tool is about to do, and what a drag with it did so far.
final class RegionPaint {
  /// Lines across the region under the pointer: blue where it gets the fill, red where it loses it.
  let stripes = CAShapeLayer(), hole = CAShapeLayer(), edge = CAShapeLayer()
  var over: (part: OpenShape, region: Region)?, gives = true, passed: [(ObjectIdentifier, Set<Int>)] = [], from: CGPoint?
  init() { for l in [stripes, hole, edge] { l.actions = ["path": NSNull(), "strokeColor": NSNull(), "hidden": NSNull(), "position": NSNull(), "bounds": NSNull()]; l.fillColor = nil }; hole.fillColor = NSColor.black.cgColor; stripes.lineWidth = 1.5; edge.lineWidth = 1.5; stripes.mask = hole }
  func clear() { over = nil; stripes.path = nil; hole.path = nil; edge.path = nil }
}

/// The Paint tool: a click gives the region under the pointer the fill in hand, or takes it away where it has that fill. A drag does the same to all it passes: https://help.figma.com/hc/en-us/articles/360039957634
extension PointEditor {
  private static func drop(_ mark: String) -> NSCursor {
    let black = Icons.image(mark, 20, .black), halo = Icons.image(mark, 20, .white), z = black?.size ?? NSSize(width: 20, height: 20)
    let im = NSImage(size: NSSize(width: z.width + 2, height: z.height + 2), flipped: true) { _ in
      for (dx, dy) in [(0, 1), (2, 1), (1, 0), (1, 2)] { halo?.draw(at: NSPoint(x: dx, y: dy), from: .zero, operation: .sourceOver, fraction: 1) }; black?.draw(at: NSPoint(x: 1, y: 1), from: .zero, operation: .sourceOver, fraction: 1); return true }
    return NSCursor(image: im, hotSpot: NSPoint(x: im.size.width * 0.44, y: im.size.height * 0.24)) }
  static let paints = drop("tern.point.paint"), paintsMore = drop("tern.point.paint.plus"), paintsLess = drop("tern.point.paint.minus")
  var painting: NSCursor { brush.over == nil ? Self.paints : brush.gives ? Self.paintsMore : Self.paintsLess }

  /// The smallest region under a place, of the shape that lies on top.
  private func region(at p: CGPoint) -> (OpenShape, Region)? {
    for q in parts.reversed() where q.node != nil { if q.regions == nil { let r = q.shape.net.regions(q.shape.look); q.regions = r }; let o = p.applying(q.toOwn); if let r = q.regions!.filter({ $0.contains(o) }).min(by: { $0.size < $1.size }) { return (q, r) } }; return nil }
  /// Shows what a press would do.
  func aimPaint(_ p: CGPoint?) {
    let was = brush.over; brush.over = p.flatMap(region)
    if grab == nil, let (q, r) = brush.over, let n = q.node, let g = editor.engine, let f = editor.vectorBar.well.fill { brush.gives = !g.sync { g.scene.wears(q.shape, r, f, on: n) } }
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    if let (q, r) = brush.over { var t = q.sight(on: canvas); let path = r.path.copy(using: &t); let b = (path?.boundingBoxOfPath ?? .null).intersection(bounds.insetBy(dx: -8, dy: -8)), l = CGMutablePath(), tint = (brush.gives ? Look.mark : UI.danger).cgColor
      if !b.isNull { var x = ((b.minX - b.maxY) / 8).rounded(.down) * 8; while x < b.maxX - b.minY { l.move(to: CGPoint(x: x + b.minY, y: b.minY)); l.addLine(to: CGPoint(x: x + b.maxY, y: b.maxY)); x += 8 } }
      brush.hole.path = path; brush.stripes.path = l; brush.stripes.strokeColor = tint; brush.edge.path = path; brush.edge.strokeColor = tint } else { brush.clear() }
    if (was == nil) != (brush.over == nil) || painted != brush.gives { painted = brush.gives; if !canvas.hand, !canvas.space { painting.set() } } }

  func beginPaint(_ p: CGPoint) { grab = .paint; brush.passed = []; brush.from = p; aimPaint(nil); grab = nil; aimPaint(p); grab = .paint; chooseNone(); dab(p) }
  /// Every region between here and the last place gets the same.
  func goPaint(_ p: CGPoint) { let a = brush.from ?? p, n = max(Int((hypot(p.x - a.x, p.y - a.y) * canvas.zoom / 3).rounded(.up)), 1); for i in 1...min(n, 400) { let t = CGFloat(i) / CGFloat(min(n, 400)); dab(CGPoint(x: a.x + (p.x - a.x) * t, y: a.y + (p.y - a.y) * t)) }; brush.from = p; aimPaint(p) }
  private func dab(_ p: CGPoint) {
    guard let (q, r) = region(at: p), let n = q.node, let g = editor.engine, let f = editor.vectorBar.well.fill, !brush.passed.contains(where: { $0.0 == ObjectIdentifier(q) && $0.1 == r.lines }) else { return }
    // The first one decides whether a drag paints or takes away.
    if brush.passed.isEmpty { brush.gives = !g.sync { g.scene.wears(q.shape, r, f, on: n) } }; brush.passed.append((ObjectIdentifier(q), r.lines)); let all = q.regions!
    do { if try g.sync({ try g.scene.fill(&q.shape, r, brush.gives ? f : nil, of: all, on: n) }) { preview() } } catch { if let r = error as? Refusal { editor.say(r) } }; q.regions = all }
  func endPaint() { brush.passed = []; brush.from = nil; if parts.contains(where: \.changed) { commit() } else { show(); tell() } }
}
extension OpenShape {
  /// From its own units to the view.
  func sight(on c: Canvas) -> CGAffineTransform { let z = c.zoom, o = c.origin; return toPage.concatenating(CGAffineTransform(a: z, b: 0, c: 0, d: z, tx: -o.x * z, ty: -o.y * z)) }
}
