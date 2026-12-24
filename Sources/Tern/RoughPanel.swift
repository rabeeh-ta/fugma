import AppKit
import FigCodec

/// The look of a line in the stroke group: plain, hand-drawn, with a changing width or made with a brush, and which part of it shows.
extension Editor {
  private func sized(_ n: Node, _ c: String, _ v: CGFloat, _ r: ClosedRange<Double>, _ help: String, _ suffix: String = "", _ e: @escaping (CGFloat) -> RoughChange) -> Field {
    let f = Field(c, suffix: suffix, range: r, help: help), send = { (x: Double) in Edit.shape(.rough(e(CGFloat(x)))) }; f.value = Field.text(Double(v)); f.commit = { [weak self] in if let x = Double($0) { self?.apply(n, send(x)) } }
    f.scrubbing = { [weak self] in self?.tryOut(n, [send($0)]) }; f.scrubbed = { [weak self] in self?.apply(n, send($0)) }; return f }
  func roughRows(_ n: Node) -> [NSView] {
    guard !n.insideInstance, n.isShape && !n.isCombined || n.p.type == "LINE" || Painter.boxes.contains(n.p.type ?? "") && n.p.sided != true, n.p.strokes?.isEmpty == false, let g = engine else { return [] }
    let (now, brushes) = g.sync { (g.scene.rough(n), g.scene.allBrushes()) }, r = now ?? Rough(), kind = r.hasBrush ? 3 : r.isDrawn ? 1 : r.hasWidths ? 2 : 0; var out: [NSView] = []
    func send(_ l: [RoughChange]) { act { g in (try g.scene.change([(n, l.map { .shape(.rough($0)) })]), nil) } }
    func use(_ id: GUID?, _ own: Int? = nil) { act { g in (try g.scene.paint([n], brush: id, own: own), nil) } }
    let d = Dropdown(help: "Look of the line"); d.items = ["Plain line", "Hand-drawn", "Changing width", "Brush"]; d.index = kind
    d.pick = { k in guard k != kind else { return }; switch k { case 1: send([.drawn((frequency: 1.5, wiggle: 0.2, smoothen: 1))]); case 2: send([.widths(Rough.shapes[4].stops)]); case 3: brushes.isEmpty ? use(nil, 0) : use(brushes[0].id); default: send([.drawn(nil), .widths(nil), .brush(nil)]) } }; out.append(d)
    let again = Button("Shuffle", .secondary, help: "Draw it again, a little different") { send([.again]) }
    switch kind {
    case 1: let f = r.frequency ?? 1, w = r.wiggle ?? 0, s = r.smoothen ?? 0
      out += [Group.pair(sized(n, "F", f, 0.01...20, "How far apart the bends are, in widths of the line") { .drawn((frequency: $0, wiggle: w, smoothen: s)) }, sized(n, "W", w * 100, 0...2000, "How far the line strays", "%") { .drawn((frequency: f, wiggle: $0 / 100, smoothen: s)) }),
        Group.pair(sized(n, "S", s * 100, 0...100, "How round the bends are", "%") { .drawn((frequency: f, wiggle: w, smoothen: $0 / 100)) }, again)]
    case 2: let p = Dropdown(help: "How the width changes along the line"), l = Array(Rough.shapes.dropFirst()), at = l.firstIndex { $0.stops == r.stops }; p.items = l.map(\.name) + (at == nil ? ["Own shape"] : []); p.index = at ?? l.count
      p.pick = { if l.indices.contains($0) { send([.widths(l[$0].stops)]) } }
      out += [p, Button("Turn Round", .secondary, help: "Swap the start and the end") { send([.widths((r.stops ?? []).map { .init(at: 1 - $0.at, up: $0.up, down: $0.down) }.reversed())]) }]
    case 3: let b = Dropdown(help: "Brush"), names = Set(brushes.map(\.name)), own = Scene.ownBrushes.enumerated().filter { !names.contains($0.element) }, at = brushes.firstIndex { $0.id == r.brush }
      b.items = brushes.map(\.name) + own.map(\.element) + (at == nil ? ["Brush from another file"] : []); b.index = at ?? brushes.count + own.count; b.pick = { k in if k < brushes.count { use(brushes[k].id) } else if k < brushes.count + own.count { use(nil, own[k - brushes.count].offset) } }; out.append(b)
      if at.map({ brushes[$0].scatters }) == true { let s = r.scatter ?? .init(); func with(_ f: @escaping (inout Rough.Scatter, CGFloat) -> Void) -> (CGFloat) -> RoughChange { { v in var t = s; f(&t, v); return .scatter(t) } }
        out += [Group.pair(sized(n, "G", s.gap * 100, 25...2000, "Distance between marks", "%", with { $0.gap = $1 / 100 }), sized(n, "W", s.wiggle * 100, 0...2000, "How far marks stray", "%", with { $0.wiggle = $1 / 100 })), Group.pair(sized(n, "R", s.rotation, -180...180, "Turn of every mark", "°", with { $0.rotation = $1 }), sized(n, "T", s.turn, -180...180, "How differently marks are turned", "°", with { $0.turn = $1 })), Group.pair(sized(n, "S", s.sizes * 100, 0...300, "How differently large marks are", "%", with { $0.sizes = $1 / 100 }), again)]
      } else if at != nil { let t = Toggle("From end to start", isOn: r.backward == true, help: "Lay the brush the other way"); t.changed = { send([.backward($0)]) }; out.append(t) }
    default: break }
    if ["VECTOR", "LINE", "ELLIPSE"].contains(n.p.type ?? "") || r.isTrimmed { let t = r.trim ?? CGPoint(x: 0, y: 1)
      out.append(Group.pair(sized(n, "From", t.x * 100, 0...100, "Where the visible part of the line starts", "%") { .trim($0 / 100, t.y) }, sized(n, "To", t.y * 100, 0...100, "Where the visible part of the line ends", "%") { .trim(t.x, $0 / 100) })) }
    return out }
}
