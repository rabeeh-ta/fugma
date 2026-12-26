import AppKit
import FigCodec

/// The stroke the pen, the pencil and the brush draw with. Each of them keeps its own, in the settings. What someone changes about the last line they drew counts for the next one too.
enum PenStroke {
  enum Kind: String, CaseIterable { case pen = "penStroke", pencil = "pencilStroke", brush = "brushStroke"
    var first: PenLook { switch self { case .pen: .pen; case .pencil: .pencil; case .brush: .brush } } }
  private struct Last { weak var node: Node?; weak var engine: Engine?; let start: [CGFloat]
    /// The widths the line would have without the pressure of the pen, when it was drawn with one.
    var stops: [[CGFloat]]? }
  private static var last: [Kind: Last] = [:]
  private static func kept(_ k: Kind) -> PenLook { Share.store.data(forKey: k.rawValue).flatMap { try? JSONDecoder().decode(PenLook.self, from: $0) } ?? k.first }
  static func look(_ k: Kind) -> PenLook { if let l = last[k], let n = l.node, let g = l.engine { var q = g.sync { g.scene.penLook(n, start: l.start) }; if let s = l.stops { q.stops = s }; save(q, k) }; return kept(k) }
  /// The same for a line in this file. A brush it doesn't have, made in another one, gives way to the first of our own.
  static func look(_ k: Kind, in g: Engine) -> PenLook { let l = look(k); return k == .brush && g.sync({ g.scene.brush(for: l) }) == nil ? l.painted(as: .brush) : l }
  /// Chosen in the panel, or taken from another line. The line drawn before no longer has a say.
  static func set(_ l: PenLook, _ k: Kind) { last[k] = nil; save(l, k) }
  /// The Brush tool always has a brush: a line without one gives it only its color and weight.
  private static func save(_ l: PenLook, _ k: Kind) { let l = k == .brush && l.brush == nil ? l.painted(as: kept(k)) : l; if let d = try? JSONEncoder().encode(l) { Share.store.set(d, forKey: k.rawValue) } }
  static func drew(_ n: Node, _ g: Engine, ink: [CGFloat], _ k: Kind, stops: [[CGFloat]]? = nil) { last[k] = Last(node: n, engine: g, start: ink, stops: stops) }
  /// Before the last line is let go of, so that what was changed about it is not lost.
  static func keep() { for k in Kind.allCases where last[k] != nil { _ = look(k) } }
  /// The paint of the next line, for the color window.
  static let paint = PenPaint()
}
/// What the next line is painted with, while the color window changes it.
final class PenPaint: LoosePaint {
  private(set) var fill: LooseFill?; let plain = true; private weak var editor: Editor?
  /// The row in the panel that shows it.
  weak var row: NSView?
  func ready(_ e: Editor, _ g: Engine, _ l: PenLook, _ ink: [CGFloat]) { editor = e; fill = try? g.sync { try g.scene.looseFill(of: l, ink: ink) } }
  func change(_ c: PaintChange) {
    guard let e = editor, let g = e.engine, let f = fill else { return }
    do { let new = try g.sync { try g.scene.change(f, c) }; fill = new; e.penPainted(new.paint) } catch { if let r = error as? Refusal { e.say(r) } } }
  func change(picture c: PictureChange) {}
}

extension PointEditor {
  /// Command with the pencil or the brush takes the look of another line instead of drawing.
  var samples: Bool { tool.free && keys.contains(.command) }
  static let dropper: NSCursor = {
    let z: CGFloat = 20, mark = Icons.image("eyedropper", z, .black), halo = Icons.image("eyedropper", z, .white)
    let im = NSImage(size: NSSize(width: z + 2, height: z + 2), flipped: true) { _ in
      for (dx, dy) in [(0, 1), (2, 1), (1, 0), (1, 2)] { halo?.draw(at: NSPoint(x: CGFloat(dx), y: CGFloat(dy)), from: .zero, operation: .sourceOver, fraction: 1) }; mark?.draw(at: NSPoint(x: 1, y: 1), from: .zero, operation: .sourceOver, fraction: 1); return true }
    return NSCursor(image: im, hotSpot: NSPoint(x: 1 + z * 6.5 / 24, y: 1 + z * 17.5 / 24)) }()
  /// The ink a new line gets when no color was chosen.
  func ink(_ g: Engine) -> [CGFloat] { let h = home; return tool.free ? g.sync { g.scene.ink(on: h) } : [0, 0, 0, 1] }
  /// The layer whose stroke shows under a place, however deep it lies. Whatever is filled lies in the way of what is below it.
  func stroked(at p: CGPoint, wait: Bool) -> Node? {
    guard let g = editor.engine, let top = canvas.page else { return nil }; let reach = 5 / canvas.zoom; enum Hit { case line(Node), wall }
    func go(_ n: Node, _ p: CGPoint) -> Hit? {
      guard n.p.visible != false, n.p.pinned != true, let t = n.p.transform, abs(t.a * t.d - t.b * t.c) > 1e-9 else { return nil }; let q = p.applying(t.inverted()), u = n.toPage, near = reach / max(sqrt(abs(u.a * u.d - u.b * u.c)), 1e-9), box = CGRect(origin: .zero, size: n.p.size ?? .zero).contains(q)
      if n.hasChildren, !n.isCombined, !n.clips || box { for k in n.stacked(n.children).reversed() { if let h = go(k, q) { return h } } }
      if g.scene.strokes(n, at: q, within: near) { return .line(n) }; return box && (n.p.fills ?? []).contains(where: \.visible) && g.scene.touches(n, at: q, within: 0) ? .wall : nil }
    func look() -> Node? { for k in top.children.reversed() { if let h = go(k, p) { if case .line(let n) = h { return n }; return nil } }; return nil }
    return wait ? g.sync(look) : g.brief(0.003, look) ?? nil }
  /// The next lines look like the one that was pressed.
  func sample(at p: CGPoint) {
    guard let g = editor.engine, let n = stroked(at: p, wait: true) else { return }; let l = g.sync { g.scene.penLook(n) }; PenStroke.set(l, tool.kind)
    // The line drawn before is no longer what the panel is about.
    canvas.select([]); editor.fill(nil); retarget() }
}

/// The rows for that stroke, in the panel while nothing is drawn yet.
extension Editor {
  /// The tool whose next line would start a new layer.
  var drawsNew: PenStroke.Kind? { guard let p = points, p.node == nil, p.tool.draws else { return nil }; return p.tool.kind }
  /// The rows show again what is kept.
  func penChanged() { pagePanel?.show(); settle() }
  private func penSet(_ f: (inout PenLook) -> Void) { guard let k = drawsNew, let g = engine else { return }; var l = PenStroke.look(k, in: g); f(&l); PenStroke.set(l, k); penChanged() }
  /// The color window has changed the paint of the next line.
  func penPainted(_ p: Paint) {
    guard let k = drawsNew, let g = engine, let e = points else { return }; var l = PenStroke.look(k, in: g); let was = l.shade != nil; l.take(p, ink: e.ink(g)); PenStroke.set(l, k)
    if was == p.isGradient { PenStroke.paint.row?.needsDisplay = true } else { penChanged() } }
  private func penNumber(_ v: CGFloat, _ r: ClosedRange<Double>, _ help: String, _ suffix: String = "", icon: String? = nil, _ f: @escaping (inout PenLook, CGFloat) -> Void) -> Field {
    let x = Field("", icon: icon, suffix: suffix, range: r, help: help); x.value = Field.text(Double(v)); let set = { [weak self] (v: Double) in self?.penSet { f(&$0, CGFloat(v)) } }; x.commit = { if let v = Double($0) { set(v) } }; x.scrubbed = { set($0) }; return x }

  func penRows() -> [NSView] {
    guard let kind = drawsNew, let g = engine, let p = points else { return [] }; let l = PenStroke.look(kind, in: g), ink = p.ink(g)
    let paint = PenStroke.paint; paint.ready(self, g, l, ink); var spot = PickSpot(role: "pen stroke"); spot.node = canvas.page; spot.paint = (.strokes, 0); spot.loose = paint; let c: NSView
    if let p = paint.fill?.paint, p.isGradient {
      let head = SampleRow(Self.kinds[p.type], "", open: false, folds: false, sample: { r in if let p = PenStroke.paint.fill?.paint { Self.paintSample(p, r) } }) {}; head.spot = spot; head.run = { [weak head] in if let head { PaintWindow.open(head) } }; head.setContentHuggingPriority(.init(1), for: .horizontal)
      let fade = penNumber(l.opacity * 100, 0...100, "Opacity", "%") { $0.opacity = $1 / 100 }; fade.widthAnchor.constraint(equalToConstant: 54).isActive = true; let line = NSStackView(views: [head, fade]); line.distribution = .fill; line.spacing = 1; paint.row = head; c = line
    } else {
      let f = ColorField(); f.spot = spot; f.set(NSColor(l.color ?? ink).withAlphaComponent(1), enabled: true); f.alpha.value = Field.text(Double(l.opacity) * 100); paint.row = f; c = f
      // The color a line would get anyway is not a choice: it goes on changing with what lies behind.
      func tint(_ x: NSColor) -> [CGFloat]? { ColorField.hex(x) == ColorField.hex(NSColor(ink)) ? nil : Array(x.parts.prefix(3)) + [1] }
      f.pick = { [weak self] x in self?.penSet { $0.color = tint(x) } }; f.commit = { [weak self] x in self?.penSet { $0.color = tint(x); $0.opacity = x.alphaComponent } }; f.preview = { _ in }
      f.alpha.commit = { [weak self] t in if let v = Double(t) { self?.penSet { $0.opacity = CGFloat(v) / 100 } } } }
    let w = penNumber(l.weight, 0...1000, "Stroke weight", icon: "lineweight") { $0.weight = $1 }, more = opener("slider.horizontal.3", "Advanced stroke settings", "pen stroke", "Stroke settings") { [weak self] in self?.penSettings() ?? [] }
    more.widthAnchor.constraint(equalToConstant: 24).isActive = true; more.setContentHuggingPriority(.required, for: .horizontal); let two = Group.pair(w, NSView()); two.setContentHuggingPriority(.init(1), for: .horizontal); let row = NSStackView(views: [two, more]); row.distribution = .fill; row.spacing = 8
    // Whatever its ends would be, a brush has those of its own shape.
    if kind == .brush { return [c, Captioned("Brush", row: penBrushes(l, g)), Captioned("Weight", row: row)] }
    let ends = Dropdown(help: "End points"), all = LineCap.allCases; ends.items = all.map(\.title); ends.index = all.firstIndex { $0.rawValue == l.cap } ?? 0; ends.pick = { [weak self] k in self?.penSet { $0.cap = all[k].rawValue } }
    return [c, Captioned("Weight", row: row), Captioned("End points", row: Group.pair(ends, NSView()))] }

  /// The brushes with a picture of each, for the next line.
  private func penBrushes(_ l: PenLook, _ g: Engine) -> Dropdown {
    let (all, now) = g.sync { (g.scene.brushChoices(), g.scene.brush(for: l)) }, at = now.flatMap { x in all.firstIndex { x.id != nil ? $0.id == x.id : $0.own != nil && $0.own == x.own } }
    return brushList(all, at: at) { [weak self] k in self?.penSet { $0.take(all[k]) } } }
  /// The window beside the panel: plain, with a brush or drawn by hand, as for a line that is there already.
  private func penSettings() -> [NSView] {
    guard let tool = drawsNew, let g = engine else { return [] }; let l = PenStroke.look(tool, in: g), brushes = g.sync { g.scene.brushChoices() }, kind = l.brush != nil ? 1 : l.drawn != nil ? 2 : 0
    let way = Segmented([.init("Basic", help: "A plain line"), .init("Brush", help: "A line made with a brush"), .init("Dynamic", help: "A line drawn by hand")], index: kind, help: "Look of the line")
    way.pick = { [weak self] k in guard k != kind else { return }; self?.penSet { l in switch k { case 1: l.take(brushes.first); case 2: l.take(nil); l.drawn = [1.5, 0.2, 1]; default: l.take(nil) } } }; var out: [NSView] = tool == .brush ? [] : [way]
    switch kind {
    case 2: let d = l.drawn!; out += [Setting("Frequency", penNumber(d[0], 0.01...20, "How far apart the bends are, in widths of the line") { $0.drawn?[0] = $1 }), Setting("Wiggle", penNumber(d[1] * 100, 0...2000, "How far the line strays", "%") { $0.drawn?[1] = $1 / 100 }), Setting("Smoothen", penNumber(d[2] * 100, 0...100, "How round the bends are", "%") { $0.drawn?[2] = $1 / 100 })]
    case 1: out.append(Setting("Brush", penBrushes(l, g), wide: 136))
      if l.marks == nil { let way = Segmented([.init(icon: "arrow.right", help: "From start to end"), .init(icon: "arrow.left", help: "From end to start")], index: l.backward ? 1 : 0, help: "Which way the brush goes"); way.pick = { [weak self] k in self?.penSet { $0.backward = k == 1 } }; out.append(Setting("Direction", way, wide: 88)) }
      if let m = l.marks, m.count == 5 { for (i, x) in [("Gap", "Distance between marks", 25.0...2000, "%", 0, 100.0), ("Wiggle", "How far marks stray", 0...2000, "%", 1, 100), ("Size jitter", "How differently large marks are", 0...300, "%", 4, 100), ("Rotation", "Turn of every mark", -180...180, "°", 3, 1), ("Angular jitter", "How differently marks are turned", -180...180, "°", 2, 1)].enumerated() { _ = i; out.append(Setting(x.0, penNumber(m[x.4] * x.5, x.2, x.1, x.3) { $0.marks?[x.4] = $1 / x.5 })) } }
    default:
      let solid = l.dash.isEmpty, style = Dropdown(help: "Stroke style"); style.items = ["Solid", "Dashed"] + (l.dash.count > 2 ? ["Custom"] : []); style.index = solid ? 0 : l.dash.count > 2 ? 2 : 1; style.pick = { [weak self] k in if k < 2 { self?.penSet { l in l.dash = k == 0 ? [] : [l.dash.first ?? 10, l.dash.count > 1 ? l.dash[1] : 10] } } }; out.append(Setting("Stroke style", style, wide: 128))
      if (1...2).contains(l.dash.count) { let a = l.dash[0], b = l.dash.count > 1 ? l.dash[1] : a; out += [Setting("Dash", penNumber(a, 0...1000, "Length of a dash. 0 is a solid line") { $0.dash = $1 > 0 ? [$1, b > 0 ? b : $1] : [] }, wide: 128), Setting("Gap", penNumber(b, 0...1000, "Gap between dashes") { $0.dash = $1 > 0 ? [a > 0 ? a : $1, $1] : [] }, wide: 128)] }
      let p = Dropdown(help: "How the width changes along the line"), s = Rough.shapes, flat = s.map { $0.stops.map { [$0.at, $0.up, $0.down] } }, at = flat.firstIndex(of: l.stops); p.items = s.map(\.name) + (at == nil ? ["Custom"] : []); p.index = at ?? s.count; p.pick = { [weak self] k in if flat.indices.contains(k) { self?.penSet { $0.stops = flat[k] } } }; out.append(Setting("Width profile", p, wide: 128)) }
    let join = Segmented([.init(icon: "tern.join.miter", help: "Miter"), .init(icon: "tern.join.bevel", help: "Bevel"), .init(icon: "tern.join.round", help: "Round")], index: (0...2).contains(l.join) ? l.join : nil, help: "Join"); join.pick = { [weak self] v in self?.penSet { $0.join = v } }
    return out + [SideLine(), Setting("Join", join, wide: 88)] }
}
