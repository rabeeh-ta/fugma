import AppKit
import FigCodec

/// The stroke settings of several layers at once: the same rows as for one, with Mixed where they differ. What is changed goes to all of them, and the rest of each stays.
/// https://help.figma.com/hc/en-us/articles/360049283914
extension Editor {
  func strokeSettings(many l: [Node]) -> [NSView] {
    guard let g = engine else { return [] }; let (now, brushes) = g.sync { (l.map { g.scene.rough($0) ?? Rough() }, g.scene.brushChoices()) }
    func one<T: Equatable>(_ f: (Rough) -> T) -> T? { let v = f(now[0]); return now.allSatisfy { f($0) == v } ? v : nil }
    func send(_ f: @escaping (Int) -> [RoughChange]) { act { g in (try g.scene.change(l.indices.map { i in (l[i], f(i).map { .shape(.rough($0)) }) }), nil) } }
    func number(_ name: String, _ k: LayerNumber, _ r: ClosedRange<Double>, _ help: String, _ suffix: String = "", wide: CGFloat? = nil) -> Setting { let f = shared(k, l, r, help, suffix: suffix); return wide.map { Setting(name, f, wide: $0) } ?? Setting(name, f) }
    let kinds = one { $0.hasBrush ? 1 : $0.isDrawn ? 2 : 0 }, way = Segmented([.init("Basic", help: "A plain line"), .init("Brush", help: "A line made with a brush"), .init("Dynamic", help: "A line drawn by hand")], index: kinds, help: "Look of the line")
    func use(_ i: Int) { guard brushes.indices.contains(i) else { return }; let b = brushes[i]; act { g in (try g.scene.paint(l, brush: b.id, own: b.own), nil) } }
    way.pick = { k in guard k != kinds else { return }; switch k { case 1: use(0); case 2: send { _ in [.drawn((frequency: 1.5, wiggle: 0.2, smoothen: 1))] }; default: send { _ in [.drawn(nil), .widths(nil), .brush(nil)] } } }
    var out: [NSView] = l.contains(where: \.isWords) ? [] : [way]; let shuffle = { Setting("Drawing", Button("Shuffle", .secondary, help: "Draw them again, a little different") { send { _ in [.again] } }) }
    switch kinds {
    case 2: out += [number("Frequency", .frequency, 0.01...20, "How far apart the bends are, in widths of the line"), number("Wiggle", .wiggle, 0...2000, "How far the line strays", "%"), number("Smoothen", .smoothen, 0...100, "How round the bends are", "%"), shuffle()]
    case 1: let of = now.map { r in brushes.firstIndex { $0.id != nil && $0.id == r.brush } }, same = Set(of).count == 1, b = brushList(brushes, at: same ? of[0] : 0, use); if !same { b.isMixed = true }
      tries(b, l) { g, k in brushes.indices.contains(k) ? try g.scene.paint(l, brush: brushes[k].id, own: brushes[k].own) : nil }; out.append(Setting("Brush", b, wide: 136)); let scatter = of.map { $0.map { brushes[$0].scatters } }
      if scatter.allSatisfy({ $0 == true }) { out += [number("Gap", .brushGap, 25...2000, "Distance between marks", "%"), number("Wiggle", .brushWiggle, 0...2000, "How far marks stray", "%"), number("Size jitter", .sizeJitter, 0...300, "How differently large marks are", "%"), number("Rotation", .brushRotation, -180...180, "Turn of every mark", "°"), number("Angular jitter", .angularJitter, -180...180, "How differently marks are turned", "°"), shuffle()] }
      else if scatter.allSatisfy({ $0 == false }) { let way = Segmented([.init(icon: "arrow.right", help: "From start to end"), .init(icon: "arrow.left", help: "From end to start")], index: one { $0.backward == true ? 1 : 0 }, help: "Which way the brush goes"); way.pick = { v in send { _ in [.backward(v == 1)] } }; out.append(Setting("Direction", way, wide: 88)) }
    case 0?: out += strokeRows(l); let s = Rough.shapes, of = now.map { r in r.hasWidths ? s.firstIndex { !$0.stops.isEmpty && $0.stops == r.stops } : 0 }, at = Set(of), some = now.contains(where: \.hasWidths)
      let p = Dropdown(help: "How the width changes along the line"); p.items = s.map(\.name) + (at == [nil] ? ["Custom"] : []); if at.count == 1 { p.index = of[0] ?? s.count } else { p.isMixed = true }
      p.pick = { k in if s.indices.contains(k) { send { _ in [.widths(k == 0 ? nil : s[k].stops)] } } }; tries(p, l) { s.indices.contains($0) ? [.shape(.rough(.widths($0 == 0 ? nil : s[$0].stops)))] : [] }
      let turn = Button("", icon: "arrow.left.arrow.right", .ghost, help: "Swap the start and the end") { send { i in now[i].hasWidths ? [.widths((now[i].stops ?? []).map { .init(at: 1 - $0.at, up: $0.up, down: $0.down) }.reversed())] : [] } }
      out.append(Setting("Width profile", p, wide: some ? 100 : 128, end: some ? turn : nil))
    default: break }     // they differ in kind, so only what all of them have
    let join = strokeCorners(l) + strokeEnds(l); if !join.isEmpty { out += [SideLine()] + join }
    if l.indices.allSatisfy({ ["VECTOR", "LINE", "ELLIPSE"].contains(l[$0].p.type ?? "") || now[$0].isTrimmed }) { out += [SideLine(), number("Visible from", .trimStart, 0...100, "Where the visible part of the line starts", "%"), number("Visible to", .trimEnd, 0...100, "Where the visible part of the line ends", "%")] }
    return out }

  /// How lines meet at a corner, and from which angle on a pointed one is cut off.
  func strokeCorners(_ l: [Node]) -> [NSView] {
    guard let g = engine, l.allSatisfy({ $0.isShape || $0.isWords || Painter.boxes.contains($0.p.type ?? "") }) else { return [] }; let now = Set(g.sync { l.map { g.scene.look($0).join } })
    let join = Segmented([.init(icon: "tern.join.miter", help: "Miter"), .init(icon: "tern.join.bevel", help: "Bevel"), .init(icon: "tern.join.round", help: "Round")], index: now.count == 1 && (0...2).contains(now.first!) ? now.first : nil, help: "Join")
    join.pick = { [weak self] v in self?.act { g in (try g.scene.change(l.map { ($0, [.shape(.join(v))]) }), nil) } }; tries(join, l) { [.shape(.join($0))] }
    return [Setting("Join", join, wide: 88)] + (now == [0] ? [Setting("Miter angle", shared(.miter, l, 1...180, "Corners sharper than this are cut off", suffix: "°"), wide: 88)] : []) }

  /// The ends of open lines: a start and an end where each has just these two, or one list for all ends.
  func strokeEnds(_ l: [Node]) -> [NSView] {
    guard let g = engine else { return [] }; enum Way { case line(Int, Int), points([(point: Int, cap: Int)]), copy(Int) }
    let now: [Way] = g.sync { l.compactMap { n in
      if n.insideInstance { return g.scene.endsTogether(n) ? .copy(Int(n.p.strokeCap ?? 0)) : nil }; if n.p.type == "LINE" { let c = g.scene.caps(n.index); return .line(c.start, c.end) }
      guard n.p.type == "VECTOR", n.isLoose else { return nil }; let e = g.scene.openEnds(n); return e.isEmpty ? nil : .points(e) } }; guard now.count == l.count else { return [] }
    let two = now.allSatisfy { switch $0 { case .line: true; case .points(let e): e.count == 2; case .copy: false } }
    /// `side`: 0 the start, 1 the end, nil all of them.
    func caps(_ w: Way, _ side: Int?) -> [Int] { switch w { case .line(let a, let b): side == 0 ? [a] : side == 1 ? [b] : [a, b]; case .points(let e): side.map { [e[$0].cap] } ?? e.map(\.cap); case .copy(let c): [c] } }
    func edit(_ w: Way, _ side: Int?, _ v: Int) -> Edit { switch w { case .line: .line(.caps(start: side == 1 ? nil : v, end: side == 0 ? nil : v)); case .copy: .shape(.cap(v))
      case .points(let e): .shape(.ends(Dictionary(uniqueKeysWithValues: e.enumerated().map { ($1.point, side == nil || side == $0 ? v : $1.cap) }))) } }
    func menu(_ name: String, _ side: Int?) -> Setting { let v = Set(now.flatMap { caps($0, side) }), d = Dropdown(help: name), all = LineCap.allCases, k = v.count == 1 ? all.firstIndex { $0.rawValue == v.first! } : nil; d.items = all.map(\.title) + (v.count == 1 && k == nil ? ["Other"] : []); if v.count == 1 { d.index = k ?? all.count } else { d.isMixed = true }
      let list = { (i: Int) in l.indices.map { (l[$0], [edit(now[$0], side, all[i].rawValue)]) } }; d.pick = { [weak self] i in if all.indices.contains(i) { self?.act { g in (try g.scene.change(list(i)), nil) } } }; tries(d, l) { g, i in all.indices.contains(i) ? try g.scene.change(list(i)) : nil }; return Setting(name, d, wide: 128) }
    return two ? [menu("Start point", 0), menu("End point", 1)] : [menu("End points", nil)] }
}
