import AppKit
import FigCodec

/// Settings of texture, noise, glass and blurs that grow, for the effects of a layer and for effect styles.
enum EffectKnobs {
  typealias Number = (_ caption: String, _ value: CGFloat, _ range: ClosedRange<Double>, _ help: String, _ suffix: String, _ change: @escaping (CGFloat) -> EffectChange) -> Field
  static func icon(_ type: Int) -> String { [2: "drop", 3: "square.on.square.dashed", 6: "circle.grid.3x3", 7: "circle.dotted", 8: "circle.lefthalf.filled"][type] ?? "sparkles" }
  /// What the closed row says about an effect.
  static func brief(_ e: Effect) -> String { let x = e.extra ?? EffectExtra()
    switch e.type { case 7: return ["Many colours", "One colour", "Two colours"][min(max(x.noise, 0), 2)]; case 8: return Field.text(Double(x.depth)); default: return Field.text(Double(e.radius)) } }
  /// Tells effects apart by the settings only these kinds have.
  static func mark(_ e: Effect) -> String { guard let x = e.extra else { return "" }; return "|\(x.progressive)\(x.from)\(x.to)\(x.startRadius)|\(x.noise)\(x.grain)\(x.density)\(x.opacity)\(x.second)\(x.clip)|\(x.depth)\(x.bend)\(x.parting)\(x.angle)\(x.light)" }
  static func rows(_ i: Int, _ e: Effect, number: Number, send: @escaping (EffectChange) -> Void, preview: @escaping (EffectChange) -> Void) -> [NSView] {
    let x = e.extra ?? EffectExtra()
    func part(_ c: String, _ v: CGFloat, _ help: String, _ s: @escaping (CGFloat) -> EffectSetting) -> Field { number(c, v * 100, 0...100, help, "%") { .set(i, s($0 / 100)) } }
    func again() -> Button { Button("Shuffle", .secondary, help: "Another pattern of the same kind") { send(.set(i, .again)) } }
    func colour(_ c: [CGFloat], _ help: String, _ set: @escaping ([CGFloat]) -> EffectChange) -> ColorField {
      let f = ColorField(); f.set(NSColor(c).withAlphaComponent(1), enabled: true); f.alpha.value = Field.text(Double(c[3]) * 100); f.alpha.toolTip = "Opacity"; f.toolTip = help
      f.pick = { send(set(Array($0.parts.prefix(3)) + [c[3]])) }; f.preview = { preview(set($0.parts)) }; f.commit = { send(set($0.parts)) }; f.alpha.commit = { if let v = Double($0) { send(set(Array(c.prefix(3)) + [min(max(CGFloat(v) / 100, 0), 1)])) } }; return f }
    switch e.type {
    case 2, 3:
      let t = Toggle("Gradual", isOn: x.progressive, help: "Blur more and more from one point to another"); t.changed = { send(.set(i, .progressive($0))) }
      guard x.progressive else { return [number("B", e.radius, 0...1000, "Blur", "") { .radius(i, $0) }, t] }
      let ways: [(String, CGPoint, CGPoint)] = [("Downwards", CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1)), ("Upwards", CGPoint(x: 0.5, y: 1), CGPoint(x: 0.5, y: 0)), ("To the right", CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5)), ("To the left", CGPoint(x: 1, y: 0.5), CGPoint(x: 0, y: 0.5))]
      let d = Dropdown(help: "Which way the blur grows. Drag its two ends on the layer for any other"), at = ways.firstIndex { $0.1 == x.from && $0.2 == x.to }; d.items = ways.map(\.0) + (at == nil ? ["Own direction"] : []); d.index = at ?? ways.count
      d.pick = { k in if ways.indices.contains(k) { send(.set(i, .line(ways[k].1, ways[k].2))) } }
      return [t, Group.pair(number("S", x.startRadius, 0...1000, "Blur at the start", "") { .set(i, .start($0)) }, number("E", e.radius, 0...1000, "Blur at the end", "") { .radius(i, $0) }), d]
    case 6:
      let t = Toggle("Stay inside the shape", isOn: x.clip, help: "Keep grains from leaving the outline"); t.changed = { send(.set(i, .clip($0))) }
      return [Group.pair(number("G", max(x.grain.x, x.grain.y), 0.1...100, "Size of the grains", "") { .set(i, .grain($0)) }, number("R", e.radius, 0...1000, "How far grains move", "") { .radius(i, $0) }), t, again()]
    case 7:
      let kind = Segmented([.init("One", help: "Grains of one colour"), .init("Two", help: "Grains of two colours"), .init("Many", help: "Grains of all colours")], index: [2, 0, 1][min(max(x.noise, 0), 2)], help: "Colours of the noise"); kind.pick = { send(.set(i, .noise([1, 2, 0][$0]))) }
      let size = Group.pair(number("G", max(x.grain.x, x.grain.y), 0.1...100, "Size of the grains", "") { .set(i, .grain($0)) }, part("D", x.density, "How much of the surface they cover") { .density($0) })
      var out: [NSView] = [kind]
      if x.noise == 0 { out.append(part("O", x.opacity, "Opacity") { .strength($0) }) } else { out.append(colour(e.color, "Colour of the grains") { .color(i, $0) }) }
      if x.noise == 2 { out.append(colour(x.second, "Second colour") { .set(i, .second($0)) }) }
      return out + [size, again()]
    default:
      let light = Group.pair(number("L", x.angle, -180...180, "Where the light comes from. 0 is above", "°") { .set(i, .angle($0)) }, part("I", x.light, "Strength of the light") { .light($0) })
      let edge = Group.pair(number("D", x.depth, 0...1000, "Depth: how wide the edge of the glass is", "") { .set(i, .depth($0)) }, part("R", x.bend, "Refraction: how much the edge bends what is behind") { .bend($0) })
      let rest = Group.pair(part("C", x.parting, "Dispersion: how far colours part at the edge") { .parting($0) }, number("F", e.radius, 0...1000, "Frost: blur of what is behind", "") { .radius(i, $0) })
      return [light, edge, rest] }
  }
}

extension Editor {
  /// Two points on the canvas between which a blur grows. Returns false when no such effect is open.
  func blurKnobs(_ k: Knobs, _ n: Node) -> Bool {
    guard let i = work.effect, let l = n.p.effects, l.indices.contains(i), l[i].type == 2 || l[i].type == 3, l[i].extra?.progressive == true else { return false }
    let z = n.p.size ?? .zero, w = max(z.width, 0.001), h = max(z.height, 0.001)
    func now() -> EffectExtra? { (n.p.effects ?? []).indices.contains(i) ? n.p.effects![i].extra : nil }
    func page(_ u: CGPoint) -> CGPoint { CGPoint(x: u.x * w, y: u.y * h).applying(n.toPage) }
    k.lines = { now().map { [(page($0.from), page($0.to))] } ?? [] }
    k.dots = { now().map { [.init(at: page($0.from), shape: .end, help: "Start of the blur"), .init(at: page($0.to), shape: .end, help: "End of the blur")] } ?? [] }
    k.cancel = { [unowned self] in endTrial(); showKnobs() }
    var hold = CGPoint.zero
    k.drag = { [unowned self] d, at, keys, done in if keys.contains(.function) { let l = k.dots(); if l.indices.contains(d) { hold = CGPoint(x: l[d].at.x - at.x, y: l[d].at.y - at.y) }; return }
      let p = CGPoint(x: at.x + hold.x, y: at.y + hold.y), q = p.applying(n.toPage.inverted()), u = CGPoint(x: q.x / w, y: q.y / h), e = Edit.effect(.set(i, d == 0 ? .from(u) : .to(u))); if done { apply(n, e) } else { tryOut(n, [e]) } }
    return true }
}
