import AppKit
import FigCodec

/// The look of a line in the stroke group: plain, hand-drawn, with a changing width or made with a brush, and which part of it shows.
extension Editor {
  private func sized(_ n: Node, _ c: String, _ v: CGFloat, _ r: ClosedRange<Double>, _ help: String, _ suffix: String = "", _ e: @escaping (CGFloat) -> RoughChange) -> Field {
    let f = Field(c, suffix: suffix, range: r, help: help), send = { (x: Double) in Edit.shape(.rough(e(CGFloat(x)))) }; f.value = Field.text(Double(v)); f.commit = { [weak self] in if let x = Double($0) { self?.apply(n, send(x)) } }
    f.scrubbing = { [weak self] in self?.tryOut(n, [send($0)]) }; f.scrubbed = { [weak self] in self?.apply(n, send($0)) }; return f }
  /// Whether the look of this line can be changed: hand-drawn, made with a brush, or with a changing width.
  private func canRough(_ n: Node) -> Bool { !n.insideInstance && (n.isShape && !n.isCombined || n.p.type == "LINE" || n.isWords || Painter.boxes.contains(n.p.type ?? "") && n.p.sided != true) && n.p.strokes?.isEmpty == false }
  /// Whether the button for the window belongs beside the weight.
  func hasStrokeSettings(_ l: [Node]) -> Bool { l.allSatisfy { $0.p.type != "SECTION" && ($0.isBox || $0.isWords || ($0.p.type == "LINE" || $0.isShape) && $0.isLoose) } }

  /// Everything about a stroke that isn't its color, position and weight, for the window beside the panel.
  func strokeSettings(_ l: [Node]) -> [NSView] {
    guard l.count == 1, let n = l.first, canRough(n), let g = engine else { return strokeRows(l) + (l.count == 1 ? joinRows(l[0]) + endSetting(l[0]) : []) }
    let (now, brushes) = g.sync { (g.scene.rough(n), g.scene.allBrushes()) }, r = now ?? Rough(), kind = r.hasBrush ? 1 : r.isDrawn ? 2 : 0
    func send(_ l: [RoughChange]) { act { g in (try g.scene.change([(n, l.map { .shape(.rough($0)) })]), nil) } }
    func use(_ id: GUID?, _ own: Int? = nil) { act { g in (try g.scene.paint([n], brush: id, own: own), nil) } }
    let way = Segmented([.init("Basic", help: "A plain line"), .init("Brush", help: "A line made with a brush"), .init("Dynamic", help: "A line drawn by hand")], index: kind, help: "Look of the line")
    way.pick = { k in guard k != kind else { return }; switch k { case 1: brushes.isEmpty ? use(nil, 0) : use(brushes[0].id); case 2: send([.drawn((frequency: 1.5, wiggle: 0.2, smoothen: 1))]); default: send([.drawn(nil), .widths(nil), .brush(nil)]) } }
    var out: [NSView] = n.isWords ? [] : [way]   // text takes a width profile, but no brush
    switch kind {
    case 2: let f = r.frequency ?? 1, w = r.wiggle ?? 0, s = r.smoothen ?? 0
      out += [Setting("Frequency", sized(n, "", f, 0.01...20, "How far apart the bends are, in widths of the line") { .drawn((frequency: $0, wiggle: w, smoothen: s)) }),
        Setting("Wiggle", sized(n, "", w * 100, 0...2000, "How far the line strays", "%") { .drawn((frequency: f, wiggle: $0 / 100, smoothen: s)) }),
        Setting("Smoothen", sized(n, "", s * 100, 0...100, "How round the bends are", "%") { .drawn((frequency: f, wiggle: w, smoothen: $0 / 100)) }),
        Setting("Drawing", Button("Shuffle", .secondary, help: "Draw it again, a little different") { send([.again]) })]
    case 1: let b = Dropdown(help: "Brush"), names = Set(brushes.map(\.name)), own = Scene.ownBrushes.enumerated().filter { !names.contains($0.element) }, at = brushes.firstIndex { $0.id == r.brush }
      b.items = brushes.map(\.name) + own.map(\.element) + (at == nil ? ["Brush from another file"] : []); b.index = at ?? brushes.count + own.count; b.pick = { k in if k < brushes.count { use(brushes[k].id) } else if k < brushes.count + own.count { use(nil, own[k - brushes.count].offset) } }
      tries(b, [n]) { g, k in k < brushes.count ? try g.scene.paint([n], brush: brushes[k].id, own: nil) : k < brushes.count + own.count ? try g.scene.paint([n], brush: nil, own: own[k - brushes.count].offset) : nil }; out.append(Setting("Brush", b, wide: 136))
      if at.map({ brushes[$0].scatters }) == true { let s = r.scatter ?? .init(); func with(_ f: @escaping (inout Rough.Scatter, CGFloat) -> Void) -> (CGFloat) -> RoughChange { { v in var t = s; f(&t, v); return .scatter(t) } }
        out += [Setting("Gap", sized(n, "", s.gap * 100, 25...2000, "Distance between marks", "%", with { $0.gap = $1 / 100 })), Setting("Wiggle", sized(n, "", s.wiggle * 100, 0...2000, "How far marks stray", "%", with { $0.wiggle = $1 / 100 })), Setting("Size jitter", sized(n, "", s.sizes * 100, 0...300, "How differently large marks are", "%", with { $0.sizes = $1 / 100 })),
          Setting("Rotation", sized(n, "", s.rotation, -180...180, "Turn of every mark", "°", with { $0.rotation = $1 })), Setting("Angular jitter", sized(n, "", s.turn, -180...180, "How differently marks are turned", "°", with { $0.turn = $1 })), Setting("Drawing", Button("Shuffle", .secondary, help: "Draw it again, a little different") { send([.again]) })]
      } else if at != nil { let way = Segmented([.init(icon: "arrow.right", help: "From start to end"), .init(icon: "arrow.left", help: "From end to start")], index: r.backward == true ? 1 : 0, help: "Which way the brush goes"); way.pick = { send([.backward($0 == 1)]) }; out.append(Setting("Direction", way, wide: 88)) }
    default: out += strokeRows(l)
      let p = Dropdown(help: "How the width changes along the line"), s = Rough.shapes, at = r.hasWidths ? s.firstIndex { !$0.stops.isEmpty && $0.stops == r.stops } : 0; p.items = s.map(\.name) + (at == nil ? ["Own shape"] : []); p.index = at ?? s.count
      p.pick = { if s.indices.contains($0) { send([.widths($0 == 0 ? nil : s[$0].stops)]) } }; tries(p, [n]) { s.indices.contains($0) ? [.shape(.rough(.widths($0 == 0 ? nil : s[$0].stops)))] : [] }
      let turn = Button("", icon: "arrow.left.arrow.right", .ghost, help: "Swap the start and the end") { send([.widths((r.stops ?? []).map { .init(at: 1 - $0.at, up: $0.up, down: $0.down) }.reversed())]) }
      out.append(Setting("Width profile", p, wide: r.hasWidths ? 100 : 128, end: r.hasWidths ? turn : nil)) }
    let join = joinRows(n) + endSetting(n); if !join.isEmpty { out += [SideLine()] + join }
    if ["VECTOR", "LINE", "ELLIPSE"].contains(n.p.type ?? "") || r.isTrimmed { let t = r.trim ?? CGPoint(x: 0, y: 1); out += [SideLine(),
      Setting("Visible from", sized(n, "", t.x * 100, 0...100, "Where the visible part of the line starts", "%") { .trim($0 / 100, t.y) }), Setting("Visible to", sized(n, "", t.y * 100, 0...100, "Where the visible part of the line ends", "%") { .trim(t.x, $0 / 100) })] }
    return out }
}
