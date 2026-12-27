import AppKit
import FigCodec

/// Links as arrows over the canvas, and the round handle that a new one is dragged from. Lets every press through that is on neither.
final class LinkArrows: NSView {
  struct Arrow { let node: Node, id: Data, goal: Int?, from: CGRect, to: CGRect?, icon: String, strong: Bool, a, b, c, d: CGPoint; var several = false }
  weak var mode: LinkMode?; unowned let canvas: Canvas
  let disc = CAShapeLayer(), plus = CAShapeLayer()
  /// See `LinkOverlays.swift`: the signs of overlays, one that is placed by hand, and the layers that match the one under the pointer.
  var signTiles: [(layer: CALayer, screen: Int)] = [], placing: Placing?, pictured: (frame: Int, turn: Int)?, kin: [WeakNode] = [], kinTurn = 0; let ghost = CALayer(), kinLine = CAShapeLayer()
  /// Behind the start of a connection with several actions.
  private let stack = CAShapeLayer()
  private let light = CAShapeLayer(), firm = CAShapeLayer(), heads = CAShapeLayer(), firmHeads = CAShapeLayer(), frames = CAShapeLayer(), goal = CAShapeLayer(), pull = CAShapeLayer(), marks = CALayer()
  private(set) var shown: [Arrow] = [], placed: [Double] = []; private var spots: [CALayer] = [], images: [String: CGImage] = [:]
  /// What is being dragged: a new connection from these layers, or the ends of ones that are there.
  /// Or the name of a flow, from the frame it starts at.
  enum Pull { case new([Node]), ends([LinkMode.End]), flow(Int), place }
  /// `from` is on this view, `at` on the page.
  /// The circles that connections are dragged from, see `LinkKnobs.swift`.
  var knobs: [Knob] = [], pointer: CGPoint?; weak var pointed: Node?; private var side: (of: Node, Side)?
  private(set) var drag: (what: Pull, from: CGPoint, at: CGPoint, moved: Bool)?, pressed: (arrow: Arrow, shift: Bool)?
  /// What a selection box is over at the moment.
  private var boxed: [LinkPick] = []
  init(_ c: Canvas) {
    canvas = c; super.init(frame: c.bounds); autoresizingMask = [.width, .height]; wantsLayer = true; layer?.masksToBounds = true
    for l in [kinLine, ghost, stack, light, heads, frames, firm, firmHeads, goal, pull, marks, disc, plus] as [CALayer] { l.actions = ["path": NSNull(), "position": NSNull(), "hidden": NSNull(), "strokeColor": NSNull(), "fillColor": NSNull(), "sublayers": NSNull()]; layer!.addSublayer(l) }
    for l in [light, firm, frames, goal, pull, kinLine] { l.fillColor = nil }; kinLine.lineWidth = 1; ghost.isHidden = true; ghost.contentsGravity = .resize; light.lineWidth = 1.5; firm.lineWidth = 2; pull.lineWidth = 2; goal.lineWidth = 2; frames.lineWidth = 1; for l in [light, firm, pull] { l.lineCap = .round }; plus.lineWidth = 1.5; plus.lineCap = .round; tone() }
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
    stack.fillColor = c.withAlphaComponent(0.35).cgColor; disc.fillColor = c.cgColor; disc.strokeColor = a.resolve(UI.onAccent).cgColor; disc.lineWidth = 1.5; plus.strokeColor = a.resolve(UI.onAccent).cgColor }

  // MARK: Placing
  /// Called whenever the canvas moves or the selection changes.
  func place() {
    guard let m = mode, m.on, canvas.page != nil else { return }; let t0 = CACurrentMediaTime(); if toned != canvas.names.darkPage { tone(); images = [:] }; let v = bounds.insetBy(dx: -20, dy: -20), zoom = canvas.zoom; m.look()
    let mine = Set(canvas.selection.map(ObjectIdentifier.init)), one = canvas.selection.count == 1 ? canvas.selected : nil, screen = one.map(m.top), whole = one != nil && one === screen, tops = Dictionary((m.tops() + m.sections()).map { ($0.index, $0) }, uniquingKeysWith: { a, _ in a }); var out: [Arrow] = []
    var frames = Dictionary<ObjectIdentifier, CGRect>(); func frame(_ n: Node) -> CGRect { let i = ObjectIdentifier(n); if let f = frames[i] { return f }; let f = canvas.screen(n.pageFrame); frames[i] = f; return f }
    // With connections chosen only those stand out, otherwise all of the selected layers.
    let picks = m.picks + boxed, moving: [LinkMode.End] = { if let d = drag, d.moved, case .ends(let l) = d.what { return l }; return [] }()
    // Of those that match, only the first in view is there, until it or its layer is chosen.
    let rows = m.rows; var first: [Int: ObjectIdentifier] = [:], at: [Int: CGFloat] = [:], loud = Set<Int>()     // two lists: an optional that holds both comes out wrong in quick builds
    // What an instance has from its component is there once it is selected, or something in it. https://help.figma.com/hc/en-us/articles/4404380377367
    func isNear(_ n: Node) -> Bool { canvas.selection.contains { s in s === n || s.p.type == "INSTANCE" && n.isInside(s) || n.p.type == "INSTANCE" && s.isInside(n) } }
    // A deleted layer has nothing around it any more. Its frame is read again a moment later.
    for r in rows { guard let n = r.node, n.parent != nil, r.alike.contains(where: { $0 != nil }) else { continue }; let f = frame(n), id = ObjectIdentifier(n), far = f.minX + f.minY + (f.intersects(v) ? 0 : 1e7)
      for (i, k) in zip(r.items, r.alike) { guard let k else { continue }; if far < at[k] ?? .infinity { at[k] = far; first[k] = id }; if picks.isEmpty ? mine.contains(id) || r.below.contains(i.id) && isNear(n) : picks.contains(where: { $0.id == i.id && $0.node === n }) { loud.insert(k) } } }
    for r in rows { guard let n = r.node, n.parent != nil else { continue }; let f = frame(n), own = mine.contains(ObjectIdentifier(n)), near = r.below.isEmpty || isNear(n); guard f.width >= 1 || own else { continue }
      for (i, k) in zip(r.items, r.alike) { guard out.count < 700 else { break }; if !near, r.below.contains(i.id), !picks.contains(where: { $0.id == i.id && $0.node === n }) { continue }; if let k, !loud.contains(k), first[k] != ObjectIdentifier(n) { continue }
        // One arrow to every place that its actions lead to, whichever comes first.
        var ends: [(CGRect?, Node?, Int?)] = i.goals.compactMap { a in guard let t = a.target, let k = r.aims[t] ?? { if case .state = a.kind { return nil }; return tops[t] }() else { return nil }; return (frame(k), k, t) }; if ends.isEmpty { ends = [(nil, nil, nil)] }
        for (to, aim, goal) in ends {
        let strong = picks.isEmpty ? own || whole && (m.top(n) === screen || aim === screen) : picks.contains { $0.id == i.id && $0.node === n }
        if to == nil { if case .does(let a)? = i.lead { switch a.kind { case .back, .close, .url: break; default: if !own { continue } } } else if !own, !(i.link.lost == .gone && whole && m.top(n) === screen) { continue } }
        guard f.intersects(v) || to.map(v.intersects) == true, !moving.contains(where: { $0.node === n && $0.id == i.id && $0.to == goal }) else { continue }; var one = Self.arrow(n, i.id, goal, f, to, LinkMode.icon(i), strong); one.several = i.steps.count > 1; out.append(one) } } }
    shown = out
    let paths = (0..<5).map { _ in CGMutablePath() }, stacks = CGMutablePath(); var icons: [(CGPoint, String, Bool)] = []
    for a in out { let k = a.strong ? 1 : 0; if a.several { let r: CGFloat = a.to == nil ? 8 : 4; stacks.addEllipse(in: CGRect(x: a.a.x + 4 - r, y: a.a.y + 4 - r, width: r * 2, height: r * 2)) }
      if a.to != nil { paths[k].move(to: a.a); paths[k].addCurve(to: a.d, control1: a.b, control2: a.c); Self.head(paths[2 + k], a.d, a.c); paths[2 + k].addEllipse(in: CGRect(x: a.a.x - 3, y: a.a.y - 3, width: 6, height: 6)) } else { icons.append((a.a, a.icon, a.strong)) }
      if a.from.width > 8, a.from.height > 6 { paths[4].addRoundedRect(in: a.from, cornerWidth: min(3, a.from.width / 2), cornerHeight: min(3, a.from.height / 2)) } }
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit(); placed.append((CACurrentMediaTime() - t0) * 1000); if placed.count > 2000 { placed.removeFirst(1000) } }
    light.path = paths[0]; firm.path = paths[1]; heads.path = paths[2]; firmHeads.path = paths[3]; self.frames.path = zoom > 0.05 ? paths[4] : nil; stack.path = stacks; badges(icons); labels(m.flows.compactMap { s in tops[s.screen].map { (s, frame($0)) } }.filter { $0.1.insetBy(dx: -240, dy: -20).intersects(v) })
    let flown = Set(m.flows.map(\.screen)); signs(m.overlays.keys.sorted().compactMap { i in tops[i].map { (screen: i, frame: frame($0), below: flown.contains(i)) } }.filter { $0.frame.insetBy(dx: -40, dy: -20).intersects(v) })
    m.seekOverlays(); showPlacing(); showKin(); showKnobs(); pulling() }
  /// The little signs of links that don't lead to a screen.
  private func badges(_ l: [(CGPoint, String, Bool)]) {
    while spots.count < l.count { let s = CALayer(); s.bounds = CGRect(x: 0, y: 0, width: 16, height: 16); s.actions = ["position": NSNull(), "contents": NSNull(), "hidden": NSNull()]; marks.addSublayer(s); spots.append(s) }
    for (i, s) in spots.enumerated() { guard i < l.count else { s.isHidden = true; continue }; s.isHidden = false; s.position = l[i].0; s.contents = image(l[i].1, l[i].2) } }
  // MARK: Flows
  /// The name of a flow beside the frame it starts at. A press plays it from there.
  private var tiles: [(layer: CALayer, screen: Int)] = [], tileImages: [String: CGImage] = [:]
  /// The name follows the pointer while it is carried to another frame.
  private let carried = CALayer(), play = CALayer()
  private func carry(_ s: Int?, _ p: CGPoint) {
    guard let s, let t = tiles.first(where: { $0.screen == s })?.layer else { carried.isHidden = true; tiles.forEach { $0.layer.opacity = 1 }; return }
    if carried.superlayer == nil { layer!.addSublayer(carried) }; CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    carried.contents = t.contents; carried.contentsScale = UI.sharp; carried.bounds.size = t.bounds.size; carried.position = CGPoint(x: p.x + 4 + t.bounds.width / 2, y: p.y + 4 + t.bounds.height / 2); carried.isHidden = false; t.opacity = 0.4 }
  /// Where the name of the flow of a frame is, for typing another one.
  func label(of s: Int) -> CGRect? { tiles.first { $0.screen == s && !$0.layer.isHidden }?.layer.frame }
  private func labels(_ l: [(Start, CGRect)]) {
    while tiles.count < l.count { let s = CALayer(); s.contentsScale = UI.sharp; s.actions = ["position": NSNull(), "contents": NSNull(), "hidden": NSNull(), "bounds": NSNull()]; marks.addSublayer(s); tiles.append((s, -1)) }
    for i in tiles.indices { guard i < l.count, let m = tile(l[i].0.name) else { tiles[i].layer.isHidden = true; tiles[i].screen = -1; continue }
      let s = tiles[i].layer, z = CGSize(width: CGFloat(m.width) / 2, height: CGFloat(m.height) / 2), f = l[i].1; tiles[i].screen = l[i].0.screen; s.isHidden = false; s.contents = m; s.frame = CGRect(x: (f.minX - 8 - z.width).rounded(), y: f.minY.rounded(), width: z.width, height: z.height) } }
  private func tile(_ name: String) -> CGImage? {
    let k = (canvas.names.darkPage ? "d " : "l ") + name; if let i = tileImages[k] { return i }; if tileImages.count > 100 { tileImages = [:] }; let f = UI.font(11, .medium), st = NSMutableParagraphStyle(); st.lineBreakMode = .byTruncatingTail
    let t = NSAttributedString(string: name, attributes: [.font: f, .foregroundColor: UI.onAccent, .paragraphStyle: st]), w = min(ceil(t.size().width), 140), size = CGSize(width: w + 8 + 24, height: 24), a = ground
    guard let c = CGContext(data: nil, width: Int(size.width) * 2, height: 48, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    c.translateBy(x: 0, y: 48); c.scaleBy(x: 2, y: -2); NSGraphicsContext.saveGraphicsState(); defer { NSGraphicsContext.restoreGraphicsState() }; NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
    a.performAsCurrentDrawingAppearance { UI.brand.setFill(); NSBezierPath(roundedRect: CGRect(origin: .zero, size: size), xRadius: UI.radius, yRadius: UI.radius).fill(); t.draw(in: NSRect(x: 8, y: 5, width: w + 1, height: 15)); UI.symbol("play", 9, UI.onAccent)?.paint(in: NSRect(x: w + 8, y: 0, width: 24, height: 24)) }
    let i = c.makeImage(); tileImages[k] = i; return i }
  override func updateTrackingAreas() { super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)) }
  override func mouseMoved(with e: NSEvent) { let p = at(e); hover(p); point(canvas.covered(e.locationInWindow) ? nil : p) }
  override func mouseEntered(with e: NSEvent) {}
  override func mouseExited(with e: NSEvent) { hover(nil); point(nil) }
  /// The part under the pointer is lit: all of the name, or only the sign that plays it.
  private func hover(_ p: CGPoint?) {
    guard drag == nil else { return }; let f = p.flatMap(flow), box = f.flatMap { label(of: $0.screen) }; for t in tiles { let o: Float = f.map { $0.screen == t.screen && !$0.plays } == true ? 0.85 : 1; if t.layer.opacity != o { t.layer.opacity = o } }
    if play.superlayer == nil { play.backgroundColor = NSColor.white.withAlphaComponent(0.2).cgColor; play.cornerRadius = UI.radius - 1; play.actions = ["position": NSNull(), "bounds": NSNull()]; layer!.addSublayer(play) }
    let on = f?.plays == true; if on, let b = box { play.frame = CGRect(x: b.maxX - 22, y: b.minY + 2, width: 20, height: 20) }; play.isHidden = !on }
  /// The label of a flow there, and whether that is its sign for playing.
  private func flow(at p: CGPoint) -> (screen: Int, plays: Bool)? { tiles.first { $0.screen >= 0 && !$0.layer.isHidden && $0.layer.frame.contains(p) }.map { ($0.screen, p.x >= $0.layer.frame.maxX - 24) } }
  func image(_ name: String, _ strong: Bool) -> CGImage? {
    let k = name + (strong ? "!" : ""); if let i = images[k] { return i }; let z = 32, a = ground; guard let c = CGContext(data: nil, width: z, height: z, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    c.scaleBy(x: 2, y: 2); NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false); a.resolve(UI.accent).withAlphaComponent(strong ? 1 : 0.6).setFill(); NSBezierPath(ovalIn: NSRect(x: 0.5, y: 0.5, width: 15, height: 15)).fill(); UI.symbol(name, 8, a.resolve(UI.onAccent))?.paint(in: NSRect(x: 0, y: 0, width: 16, height: 16)); NSGraphicsContext.restoreGraphicsState(); let i = c.makeImage(); images[k] = i; return i }
  static func arrow(_ n: Node, _ id: Data, _ goal: Int?, _ f: CGRect, _ to: CGRect?, _ icon: String, _ strong: Bool, side: Side? = nil) -> Arrow {
    guard let t = to else { let p = CGPoint(x: f.maxX, y: f.minY); return Arrow(node: n, id: id, goal: nil, from: f, to: nil, icon: icon, strong: strong, a: p, b: p, c: p, d: p) }
    var a, d: CGPoint, out, into: CGPoint
    if t.contains(f) || t.intersects(f) && t.minX < f.maxX { a = CGPoint(x: f.maxX, y: f.midY); d = CGPoint(x: t.maxX, y: min(max(f.midY + 30, t.minY), t.maxY)); out = CGPoint(x: 1, y: 0); into = CGPoint(x: 1, y: 0) }
    else if t.minX >= f.maxX { a = CGPoint(x: f.maxX, y: f.midY); d = CGPoint(x: t.minX, y: t.midY); out = CGPoint(x: 1, y: 0); into = CGPoint(x: -1, y: 0) }
    else if t.maxX <= f.minX { a = CGPoint(x: f.minX, y: f.midY); d = CGPoint(x: t.maxX, y: t.midY); out = CGPoint(x: -1, y: 0); into = CGPoint(x: 1, y: 0) }
    else if t.minY >= f.maxY { a = CGPoint(x: f.midX, y: f.maxY); d = CGPoint(x: t.midX, y: t.minY); out = CGPoint(x: 0, y: 1); into = CGPoint(x: 0, y: -1) }
    else { a = CGPoint(x: f.midX, y: f.minY); d = CGPoint(x: t.midX, y: t.maxY); out = CGPoint(x: 0, y: -1); into = CGPoint(x: 0, y: 1) }
    // While it is pulled it starts where it was taken.
    if let side { a = side.middle(f); out = side.out }
    let l = min(max(hypot(d.x - a.x, d.y - a.y) * 0.4, 24), 240); return Arrow(node: n, id: id, goal: goal, from: f, to: t, icon: icon, strong: strong, a: a, b: CGPoint(x: a.x + out.x * l, y: a.y + out.y * l), c: CGPoint(x: d.x + into.x * l, y: d.y + into.y * l), d: d) }
  private static func head(_ p: CGMutablePath, _ d: CGPoint, _ c: CGPoint) { let t = atan2(d.y - c.y, d.x - c.x), s: CGFloat = 9; p.move(to: d); for k in [-0.42, 0.42] as [CGFloat] { p.addLine(to: CGPoint(x: d.x - s * cos(t + k), y: d.y - s * sin(t + k))) }; p.closeSubpath() }
  // MARK: The pointer
  func arrow(at p: CGPoint) -> Arrow? {
    var best: (Arrow, CGFloat)?; for a in shown.reversed() {
      if a.to == nil { let d = hypot(a.a.x - p.x, a.a.y - p.y); if d < 9, d < best?.1 ?? 99 { best = (a, d) }; continue }
      let xs = [a.a.x, a.b.x, a.c.x, a.d.x], ys = [a.a.y, a.b.y, a.c.y, a.d.y]; guard CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!).insetBy(dx: -6, dy: -6).contains(p) else { continue }
      var q = a.a; for i in 1...32 { let s = CGFloat(i) / 32, u = 1 - s, r = CGPoint(x: u * u * u * a.a.x + 3 * u * u * s * a.b.x + 3 * u * s * s * a.c.x + s * s * s * a.d.x, y: u * u * u * a.a.y + 3 * u * u * s * a.b.y + 3 * u * s * s * a.c.y + s * s * s * a.d.y)
        let dx = r.x - q.x, dy = r.y - q.y, k = min(max(((p.x - q.x) * dx + (p.y - q.y) * dy) / max(dx * dx + dy * dy, 1e-6), 0), 1), d = hypot(q.x + dx * k - p.x, q.y + dy * k - p.y) - (a.strong ? 1 : 0); if d < 6, d < best?.1 ?? 99 { best = (a, d) }; q = r } }
    return best?.0 }
  func usable() -> Bool { canvas.shape == nil && !canvas.hand && canvas.only == nil && !canvas.texting && canvas.ghost == nil }
  private func onHandle(_ p: CGPoint) -> Bool { knob(at: p) != nil }
  override func hitTest(_ p: NSPoint) -> NSView? { let q = convert(p, from: superview); return usable() && (drag != nil || onHandle(q) || flow(at: q) != nil || sign(at: q) != nil || arrow(at: q) != nil || onOverlay(q)) ? self : nil }
  override func resetCursorRects() { for k in knobs { addCursorRect(CGRect(x: k.at.x - 10, y: k.at.y - 10, width: 20, height: 20), cursor: .crosshair) }; for t in tiles where t.screen >= 0 && !t.layer.isHidden { let f = t.layer.frame; addCursorRect(CGRect(x: f.maxX - 24, y: f.minY, width: 24, height: f.height), cursor: .pointingHand); addCursorRect(CGRect(x: f.minX, y: f.minY, width: f.width - 24, height: f.height), cursor: .arrow) } }
  private func at(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
  func page(_ p: CGPoint) -> CGPoint { CGPoint(x: canvas.origin.x + p.x / canvas.zoom, y: canvas.origin.y + p.y / canvas.zoom) }
  override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(canvas); if e.modifierFlags.contains(.control), Prefs.controlClicks, offer(e) { return }; down(at(e), shift: e.modifierFlags.contains(.shift), twice: e.clickCount == 2) }
  /// The right button went down on a connection, while it can also move the view.
  var rightAt: NSEvent?
  /// Whether a press there is on a connection.
  func on(_ p: CGPoint) -> Bool { usable() && !onHandle(p) && flow(at: p) == nil && arrow(at: p) != nil }
  override func mouseDragged(with e: NSEvent) { if drag != nil { pull(at(e)) } }
  override func mouseUp(with e: NSEvent) { up(at(e)) }
  func down(_ p: CGPoint, shift: Bool = false, twice: Bool = false) {
    guard let m = mode else { return }; hover(nil); toPlay = nil
    if !onHandle(p), let f = flow(at: p) {
      if f.plays { toPlay = f.screen } else if twice { m.renameFlow(f.screen) } else { m.selectFlow(f.screen); drag = (.flow(f.screen), p, page(p), false) }; return }
    if !onHandle(p), let s = sign(at: p) { m.choose(overlay: s); return }
    if let k = knob(at: p) { side = (k.node, k.side); drag = (.new(pulled(k)), p, page(p), false); place() } else if onOverlay(p) { drag = (.place, p, page(p), false) } else if let a = arrow(at: p) {
      // A press on one of several keeps them all, so they can be dragged together. Its settings open once it is let go.
      let one = LinkPick(node: a.node, id: a.id); pressed = (a, shift)
      if shift, !m.picks.isEmpty { m.toggle(one) } else if !m.picks.contains(one) { m.choose([one], open: false) }
      if m.picks.contains(one) { drag = (.ends(m.ends(a)), p, page(p), false) } } }
  func pull(_ p: CGPoint) { guard let d = drag, d.moved || hypot(p.x - d.from.x, p.y - d.from.y) >= 3 else { return }; drag?.at = page(p); drag?.moved = true; place() }
  /// The frame whose sign for playing went down.
  private var toPlay: Int? {
    didSet { if let s = toPlay, let b = label(of: s) { hover(CGPoint(x: b.maxX - 12, y: b.midY)) } } }
  func up(_ p: CGPoint) {
    if let s = toPlay { toPlay = nil; hover(p); if let f = flow(at: p), f.screen == s, f.plays { mode?.play(from: s) }; return }
    if let d = drag, case .place = d.what { if d.moved { putDown() }; drag = nil; place(); return }
    let was = pressed; pressed = nil; let d = drag; drag = nil
    if let d, d.moved { place(); guard bounds.contains(p), !canvas.covered(convert(p, to: nil)) else { return }; switch d.what { case .new(let l): mode?.connect(l, to: page(p)); case .ends(let l): mode?.redirect(l, to: page(p)); case .flow(let s): mode?.carryFlow(s, to: page(p)); case .place: break }; return }
    if let (a, shift) = was, !shift { mode?.choose(a.node, a.id) } else { place() } }
  // MARK: Several at once
  /// A selection box is drawn over the page, and touches no layer. `nil` once it does, or is over. With Shift they come to the ones that are chosen.
  func box(_ r: CGRect?) { let was = boxed; boxed = r.map(canvas.screen).map { q in var l: [LinkPick] = []; for a in shown where a.meets(q) { let p = LinkPick(node: a.node, id: a.id); if !l.contains(p) { l.append(p) } }; return l } ?? []; if boxed != was { place() } }
  /// The box was let go: what it touched is chosen.
  func boxDone() { let l = boxed; boxed = []; guard !l.isEmpty, let m = mode else { return }; m.choose(m.picks + l.filter { !m.picks.contains($0) }) }
  /// A light tap from the trackpad, once a connection is made.
  static func tap() { if Prefs.taps { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) } }
  /// Escape during a drag calls it off.
  func stop() -> Bool { guard drag != nil else { return false }; drag = nil; pressed = nil; place(); return true }
  private func pulling() {
    if let d = drag, case .place = d.what { return }
    guard let d = drag, d.moved, let m = mode else { pull.path = nil; goal.path = nil; carry(nil, .zero); return }
    if case .flow(let s) = d.what { let at = canvas.screen(CGRect(origin: d.at, size: .zero)).origin; pull.path = nil; goal.path = m.flowGoal(s, d.at).map { CGPath(rect: canvas.screen($0.pageFrame), transform: nil) }; carry(s, at); return }
    let p = canvas.screen(CGRect(origin: d.at, size: .zero)).origin, q = CGMutablePath(), boxes = CGMutablePath(), l: [Node]; switch d.what { case .new(let n): l = n; case .ends(let e): l = e.map(\.node); case .flow, .place: l = [] }; var seen = Set<ObjectIdentifier>()
    // Each layer has its own goal: what is another frame for one can be a layer to scroll to for the next.
    for n in l.prefix(200) { let to = m.aim(n, d.at).map { canvas.screen($0.0.pageFrame) }, a = Self.arrow(n, Data(), nil, canvas.screen(n.pageFrame), to ?? CGRect(x: p.x, y: p.y, width: 1, height: 1), "", true, side: { if case .new = d.what, let s = side, s.of === n { return s.1 }; return nil }())
      q.move(to: a.a); q.addCurve(to: a.d, control1: a.b, control2: a.c); Self.head(q, a.d, a.c); if let to, let k = m.aim(n, d.at)?.0, seen.insert(ObjectIdentifier(k)).inserted { boxes.addRect(to) } }
    pull.path = q; goal.path = boxes.isEmpty ? nil : boxes }
}
extension LinkArrows.Arrow {
  /// The points along the curve.
  var points: [CGPoint] { (0...32).map { (i: Int) -> CGPoint in
    let s = CGFloat(i) / 32, u = 1 - s, k0: CGFloat = u * u * u, k1: CGFloat = 3 * u * u * s, k2: CGFloat = 3 * u * s * s, k3: CGFloat = s * s * s
    let x0: CGFloat = k0 * a.x + k1 * b.x, x1: CGFloat = k2 * c.x + k3 * d.x, y0: CGFloat = k0 * a.y + k1 * b.y, y1: CGFloat = k2 * c.y + k3 * d.y
    return CGPoint(x: x0 + x1, y: y0 + y1) } }
  /// Whether any of it lies in a box.
  func meets(_ r: CGRect) -> Bool {
    guard to != nil else { return r.insetBy(dx: -8, dy: -8).contains(a) }; let l = points
    return zip(l, l.dropFirst()).contains { p, q in
      // The part of the line between two points that is inside, side by side.
      var t0: CGFloat = 0, t1: CGFloat = 1; for (o, d, lo, hi) in [(p.x, q.x - p.x, r.minX, r.maxX), (p.y, q.y - p.y, r.minY, r.maxY)] { if abs(d) < 1e-9 { if o < lo || o > hi { return false } } else { let a = (lo - o) / d, b = (hi - o) / d; t0 = max(t0, min(a, b)); t1 = min(t1, max(a, b)) } }
      return t0 <= t1 } }
}
