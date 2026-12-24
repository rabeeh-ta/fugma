import AppKit
import FigCodec

/// Links as arrows over the canvas, and the round handle that a new one is dragged from. Lets every press through that is on neither.
final class LinkArrows: NSView {
  struct Arrow { let node: Node, id: Data, from: CGRect, to: CGRect?, icon: String, strong: Bool, a, b, c, d: CGPoint }
  weak var mode: LinkMode?; private unowned let canvas: Canvas
  private let light = CAShapeLayer(), firm = CAShapeLayer(), heads = CAShapeLayer(), firmHeads = CAShapeLayer(), frames = CAShapeLayer(), knob = CAShapeLayer(), plus = CAShapeLayer(), goal = CAShapeLayer(), pull = CAShapeLayer(), marks = CALayer()
  private(set) var shown: [Arrow] = [], placed: [Double] = []; private var spots: [CALayer] = [], drag: (node: Node, at: CGPoint, moved: Bool)?, images: [String: CGImage] = [:]
  init(_ c: Canvas) {
    canvas = c; super.init(frame: c.bounds); autoresizingMask = [.width, .height]; wantsLayer = true; layer?.masksToBounds = true
    for l in [light, heads, frames, firm, firmHeads, goal, pull, marks, knob, plus] as [CALayer] { l.actions = ["path": NSNull(), "position": NSNull(), "hidden": NSNull(), "strokeColor": NSNull(), "fillColor": NSNull(), "sublayers": NSNull()]; layer!.addSublayer(l) }
    for l in [light, firm, frames, goal, pull] { l.fillColor = nil }; light.lineWidth = 1.5; firm.lineWidth = 2; pull.lineWidth = 2; goal.lineWidth = 2; frames.lineWidth = 1; for l in [light, firm, pull] { l.lineCap = .round }; plus.lineWidth = 1.5; plus.lineCap = .round; tone() }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); tone(); images = [:]; place() }
  /// Pages keep their own colours in both themes, so the arrows go by the page.
  private var ground: NSAppearance { NSAppearance(named: canvas.names.darkPage ? .darkAqua : .aqua)! }
  private var toned = false
  private func tone() {
    let a = ground, c = a.resolve(UI.accent); toned = canvas.names.darkPage; CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    light.strokeColor = c.withAlphaComponent(0.4).cgColor; heads.fillColor = c.withAlphaComponent(0.55).cgColor; frames.strokeColor = c.withAlphaComponent(0.4).cgColor; firm.strokeColor = c.cgColor; firmHeads.fillColor = c.cgColor; pull.strokeColor = c.cgColor; goal.strokeColor = c.cgColor; goal.fillColor = c.withAlphaComponent(0.1).cgColor
    knob.fillColor = c.cgColor; knob.strokeColor = a.resolve(UI.onAccent).cgColor; knob.lineWidth = 1.5; plus.strokeColor = a.resolve(UI.onAccent).cgColor }

  // MARK: Placing
  /// Called whenever the canvas moves or the selection changes.
  func place() {
    guard let m = mode, m.on, canvas.page != nil else { return }; let t0 = CACurrentMediaTime(); if toned != canvas.names.darkPage { tone(); images = [:] }; let v = bounds.insetBy(dx: -20, dy: -20), zoom = canvas.zoom; m.look()
    let one = canvas.selection.count == 1 ? canvas.selected : nil, screen = one.map(m.top), whole = one != nil && one === screen, tops = Dictionary(m.tops().map { ($0.index, $0) }, uniquingKeysWith: { a, _ in a }); var out: [Arrow] = []
    var frames = Dictionary<ObjectIdentifier, CGRect>(); func frame(_ n: Node) -> CGRect { let i = ObjectIdentifier(n); if let f = frames[i] { return f }; let f = canvas.screen(n.pageFrame); frames[i] = f; return f }
    for r in m.rows { guard let n = r.node else { continue }; let f = frame(n); guard f.width >= 1 || n === one else { continue }
      for i in r.items { guard out.count < 700 else { break }
        let (to, aim): (CGRect?, Node?) = { guard case .does(let a)? = i.steps.first, let t = a.target, let k = r.aims[t] ?? { if case .state = a.kind { return nil }; return tops[t] }() else { return (nil, nil) }; return (frame(k), k) }()
        let strong = n === one && (m.chosen == nil || m.chosen == i.id) || whole && (m.top(n) === screen || aim === screen)
        if to == nil { if case .does(let a)? = i.steps.first { switch a.kind { case .back, .close, .url: break; default: if n !== one { continue } } } else if n !== one, !(i.link.lost == .gone && whole && m.top(n) === screen) { continue } }
        guard f.intersects(v) || to.map(v.intersects) == true else { continue }; out.append(Self.arrow(n, i.id, f, to, LinkMode.icon(i), strong)) } }
    shown = out
    let paths = (0..<5).map { _ in CGMutablePath() }; var icons: [(CGPoint, String, Bool)] = []
    for a in out { let k = a.strong ? 1 : 0
      if a.to != nil { paths[k].move(to: a.a); paths[k].addCurve(to: a.d, control1: a.b, control2: a.c); Self.head(paths[2 + k], a.d, a.c); paths[2 + k].addEllipse(in: CGRect(x: a.a.x - 3, y: a.a.y - 3, width: 6, height: 6)) } else { icons.append((a.a, a.icon, a.strong)) }
      if a.from.width > 8, a.from.height > 6 { paths[4].addRoundedRect(in: a.from, cornerWidth: min(3, a.from.width / 2), cornerHeight: min(3, a.from.height / 2)) } }
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit(); placed.append((CACurrentMediaTime() - t0) * 1000); if placed.count > 2000 { placed.removeFirst(1000) } }
    light.path = paths[0]; firm.path = paths[1]; heads.path = paths[2]; firmHeads.path = paths[3]; self.frames.path = zoom > 0.05 ? paths[4] : nil; badges(icons)
    let p = drag == nil ? handle : nil, on = p != nil; knob.isHidden = !on; plus.isHidden = !on
    if let p { knob.path = CGPath(ellipseIn: CGRect(x: p.x - 8, y: p.y - 8, width: 16, height: 16), transform: nil); let q = CGMutablePath(); q.move(to: CGPoint(x: p.x - 3.5, y: p.y)); q.addLine(to: CGPoint(x: p.x + 3.5, y: p.y)); q.move(to: CGPoint(x: p.x, y: p.y - 3.5)); q.addLine(to: CGPoint(x: p.x, y: p.y + 3.5)); plus.path = q }
    pulling() }
  /// The little signs of links that don't lead to a screen.
  private func badges(_ l: [(CGPoint, String, Bool)]) {
    while spots.count < l.count { let s = CALayer(); s.bounds = CGRect(x: 0, y: 0, width: 16, height: 16); s.actions = ["position": NSNull(), "contents": NSNull(), "hidden": NSNull()]; marks.addSublayer(s); spots.append(s) }
    for (i, s) in spots.enumerated() { guard i < l.count else { s.isHidden = true; continue }; s.isHidden = false; s.position = l[i].0; s.contents = image(l[i].1, l[i].2) } }
  private func image(_ name: String, _ strong: Bool) -> CGImage? {
    let k = name + (strong ? "!" : ""); if let i = images[k] { return i }; let z = 32, a = ground; guard let c = CGContext(data: nil, width: z, height: z, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    c.scaleBy(x: 2, y: 2); NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false); a.resolve(UI.accent).withAlphaComponent(strong ? 1 : 0.6).setFill(); NSBezierPath(ovalIn: NSRect(x: 0.5, y: 0.5, width: 15, height: 15)).fill(); UI.symbol(name, 8, a.resolve(UI.onAccent))?.paint(in: NSRect(x: 0, y: 0, width: 16, height: 16)); NSGraphicsContext.restoreGraphicsState(); let i = c.makeImage(); images[k] = i; return i }
  static func arrow(_ n: Node, _ id: Data, _ f: CGRect, _ to: CGRect?, _ icon: String, _ strong: Bool) -> Arrow {
    guard let t = to else { let p = CGPoint(x: f.maxX, y: f.minY); return Arrow(node: n, id: id, from: f, to: nil, icon: icon, strong: strong, a: p, b: p, c: p, d: p) }
    let a, d: CGPoint, out, into: CGPoint
    if t.contains(f) || t.intersects(f) && t.minX < f.maxX { a = CGPoint(x: f.maxX, y: f.midY); d = CGPoint(x: t.maxX, y: min(max(f.midY + 30, t.minY), t.maxY)); out = CGPoint(x: 1, y: 0); into = CGPoint(x: 1, y: 0) }
    else if t.minX >= f.maxX { a = CGPoint(x: f.maxX, y: f.midY); d = CGPoint(x: t.minX, y: t.midY); out = CGPoint(x: 1, y: 0); into = CGPoint(x: -1, y: 0) }
    else if t.maxX <= f.minX { a = CGPoint(x: f.minX, y: f.midY); d = CGPoint(x: t.maxX, y: t.midY); out = CGPoint(x: -1, y: 0); into = CGPoint(x: 1, y: 0) }
    else if t.minY >= f.maxY { a = CGPoint(x: f.midX, y: f.maxY); d = CGPoint(x: t.midX, y: t.minY); out = CGPoint(x: 0, y: 1); into = CGPoint(x: 0, y: -1) }
    else { a = CGPoint(x: f.midX, y: f.minY); d = CGPoint(x: t.midX, y: t.maxY); out = CGPoint(x: 0, y: -1); into = CGPoint(x: 0, y: 1) }
    let l = min(max(hypot(d.x - a.x, d.y - a.y) * 0.4, 24), 240); return Arrow(node: n, id: id, from: f, to: t, icon: icon, strong: strong, a: a, b: CGPoint(x: a.x + out.x * l, y: a.y + out.y * l), c: CGPoint(x: d.x + into.x * l, y: d.y + into.y * l), d: d) }
  private static func head(_ p: CGMutablePath, _ d: CGPoint, _ c: CGPoint) { let t = atan2(d.y - c.y, d.x - c.x), s: CGFloat = 9; p.move(to: d); for k in [-0.42, 0.42] as [CGFloat] { p.addLine(to: CGPoint(x: d.x - s * cos(t + k), y: d.y - s * sin(t + k))) }; p.closeSubpath() }
  /// Where the round handle is: beside the part of the selected layer that is in view.
  var handle: CGPoint? { guard mode?.on == true, canvas.selection.count == 1, let n = canvas.selected, canvas.only == nil, !canvas.texting, canvas.shape == nil, !canvas.hand, canvas.ghost == nil, n.p.type != "SECTION" else { return nil }; let f = canvas.screen(n.pageFrame), v = f.insetBy(dx: -1, dy: -1).intersection(bounds)
    if v.isNull { return CGPoint(x: f.maxX + 16, y: f.midY) }; return CGPoint(x: min(f.maxX + 16, bounds.maxX - 14), y: min(max(v.midY, 14), bounds.maxY - 14)) }

  // MARK: The pointer
  func arrow(at p: CGPoint) -> Arrow? {
    var best: (Arrow, CGFloat)?; for a in shown.reversed() {
      if a.to == nil { let d = hypot(a.a.x - p.x, a.a.y - p.y); if d < 9, d < best?.1 ?? 99 { best = (a, d) }; continue }
      let xs = [a.a.x, a.b.x, a.c.x, a.d.x], ys = [a.a.y, a.b.y, a.c.y, a.d.y]; guard CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!).insetBy(dx: -6, dy: -6).contains(p) else { continue }
      var q = a.a; for i in 1...32 { let s = CGFloat(i) / 32, u = 1 - s, r = CGPoint(x: u * u * u * a.a.x + 3 * u * u * s * a.b.x + 3 * u * s * s * a.c.x + s * s * s * a.d.x, y: u * u * u * a.a.y + 3 * u * u * s * a.b.y + 3 * u * s * s * a.c.y + s * s * s * a.d.y)
        let dx = r.x - q.x, dy = r.y - q.y, k = min(max(((p.x - q.x) * dx + (p.y - q.y) * dy) / max(dx * dx + dy * dy, 1e-6), 0), 1), d = hypot(q.x + dx * k - p.x, q.y + dy * k - p.y) - (a.strong ? 1 : 0); if d < 6, d < best?.1 ?? 99 { best = (a, d) }; q = r } }
    return best?.0 }
  private func usable() -> Bool { canvas.shape == nil && !canvas.hand && canvas.only == nil && !canvas.texting && canvas.ghost == nil }
  private func onHandle(_ p: CGPoint) -> Bool { handle.map { hypot($0.x - p.x, $0.y - p.y) < 12 } ?? false }
  override func hitTest(_ p: NSPoint) -> NSView? { let q = convert(p, from: superview); return usable() && (drag != nil || onHandle(q) || arrow(at: q) != nil) ? self : nil }
  override func resetCursorRects() { if let p = handle { addCursorRect(CGRect(x: p.x - 10, y: p.y - 10, width: 20, height: 20), cursor: .crosshair) } }
  private func at(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
  func page(_ p: CGPoint) -> CGPoint { CGPoint(x: canvas.origin.x + p.x / canvas.zoom, y: canvas.origin.y + p.y / canvas.zoom) }
  override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(canvas); down(at(e)) }
  override func mouseDragged(with e: NSEvent) { if drag != nil { pull(at(e)) } }
  override func mouseUp(with e: NSEvent) { up(at(e)) }
  func down(_ p: CGPoint) { if onHandle(p), let n = canvas.selected { drag = (n, page(p), false); place() } else if let a = arrow(at: p) { mode?.choose(a.node, a.id) } }
  func pull(_ p: CGPoint) { drag?.at = page(p); drag?.moved = true; place() }
  func up(_ p: CGPoint) { guard let d = drag else { return }; drag = nil; place(); if d.moved { mode?.connect(d.node, to: page(p)) } }
  /// Escape during a drag calls it off.
  func stop() -> Bool { guard drag != nil else { return false }; drag = nil; place(); return true }
  private func pulling() {
    guard let d = drag, d.moved, let m = mode else { pull.path = nil; goal.path = nil; return }
    let p = canvas.screen(CGRect(origin: d.at, size: .zero)).origin, f = canvas.screen(d.node.pageFrame), aim = m.aim(d.node, d.at), to = aim.map { canvas.screen($0.0.pageFrame) }, a = Self.arrow(d.node, Data(), f, to ?? CGRect(x: p.x, y: p.y, width: 1, height: 1), "", true), q = CGMutablePath()
    q.move(to: a.a); q.addCurve(to: a.d, control1: a.b, control2: a.c); Self.head(q, a.d, a.c); pull.path = q; goal.path = to.map { CGPath(rect: $0, transform: nil) } }
}
