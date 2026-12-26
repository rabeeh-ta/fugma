import AppKit
import FigCodec

/// Settings of texture, noise, glass and blurs that grow, for the effects of a layer and for effect styles.
enum EffectKnobs {
  typealias Number = (_ which: EffectNumber, _ caption: String, _ value: CGFloat, _ range: ClosedRange<Double>, _ help: String, _ suffix: String, _ change: @escaping (CGFloat) -> EffectChange) -> Field
  static func icon(_ type: Int) -> String { [0: "tern.shadow.inner", 1: "tern.shadow", 2: "drop", 3: "square.on.square.dashed", 6: "circle.grid.3x3", 7: "circle.dotted", 8: "circle.lefthalf.filled"][type] ?? "sparkles" }
  /// What the closed row says about an effect.
  static func brief(_ e: Effect) -> String { let x = e.extra ?? EffectExtra()
    switch e.type { case 7: return ["Multi", "Mono", "Duotone"][min(max(x.noise, 0), 2)]; case 8: return Field.text(Double(x.depth)); default: return Field.text(Double(e.radius)) } }
  /// Tells effects apart by the settings only these kinds have.
  static func mark(_ e: Effect) -> String { guard let x = e.extra else { return "" }; return "|\(x.progressive)\(x.from)\(x.to)\(x.startRadius)|\(x.noise)\(x.grain)\(x.density)\(x.opacity)\(x.second)\(x.clip)|\(x.depth)\(x.bend)\(x.parting)\(x.angle)\(x.light)" }
  static func rows(_ i: Int, _ e: Effect, number: Number, send: @escaping (EffectChange) -> Void, preview: @escaping (EffectChange) -> Void) -> [NSView] {
    let x = e.extra ?? EffectExtra()
    func part(_ q: EffectNumber, _ v: CGFloat, _ help: String, _ s: @escaping (CGFloat) -> EffectSetting) -> Field { number(q, "", v * 100, 0...100, help, "%") { .set(i, s($0 / 100)) } }
    func colour(_ c: [CGFloat], _ help: String, _ set: @escaping ([CGFloat]) -> EffectChange) -> ColorField {
      let f = ColorField(); f.set(NSColor(c).withAlphaComponent(1), enabled: true); f.alpha.value = Field.text(Double(c[3]) * 100); f.alpha.toolTip = "Opacity"; f.toolTip = help
      f.pick = { send(set(Array($0.parts.prefix(3)) + [c[3]])) }; f.preview = { preview(set($0.parts)) }; f.commit = { send(set($0.parts)) }; f.alpha.commit = { if let v = Double($0) { send(set(Array(c.prefix(3)) + [min(max(CGFloat(v) / 100, 0), 1)])) } }; return f }
    func row(_ t: String, _ v: NSView) -> Setting { Setting(t, v, wide: v is ColorField ? 144 : 128) }
    /// Grains can be wider than high, so each side has a field.
    func sides(_ title: String) -> [NSView] {
      [row(title, number(.wide, "X", x.grain.x, 0.1...100, "How wide the grains are", "") { .set(i, .grain(x: $0, y: nil)) }),
       row("", number(.high, "Y", x.grain.y, 0.1...100, "How high the grains are", "") { .set(i, .grain(x: nil, y: $0)) })] }
    switch e.type {
    case 2, 3:
      let t = Segmented([.init("Uniform", help: "The same blur everywhere"), .init("Progressive", help: "Blur more and more from one point to another")], index: x.progressive ? 1 : 0, help: "Kind of blur"); t.pick = { send(.set(i, .progressive($0 == 1))) }
      guard x.progressive else { return [t, row("Blur", number(.blur, "", e.radius, 0...1000, "Blur", "") { .radius(i, $0) })] }
      let ways: [(String, CGPoint, CGPoint)] = [("Downwards", CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1)), ("Upwards", CGPoint(x: 0.5, y: 1), CGPoint(x: 0.5, y: 0)), ("To the right", CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5)), ("To the left", CGPoint(x: 1, y: 0.5), CGPoint(x: 0, y: 0.5))]
      let d = Dropdown(help: "Which way the blur grows. Drag its two ends on the layer for any other"), at = ways.firstIndex { $0.1 == x.from && $0.2 == x.to }; d.items = ways.map(\.0) + (at == nil ? ["Own direction"] : []); d.index = at ?? ways.count
      d.pick = { k in if ways.indices.contains(k) { send(.set(i, .line(ways[k].1, ways[k].2))) } }
      return [t, row("Start", number(.start, "", x.startRadius, 0...1000, "Blur at the start", "") { .set(i, .start($0)) }), row("End", number(.blur, "", e.radius, 0...1000, "Blur at the end", "") { .radius(i, $0) }), row("Direction", d)]
    case 6:
      return sides("Size") + [row("Radius", number(.blur, "", e.radius, 0...1000, "How far grains move", "") { .radius(i, $0) }), Setting.onOff("Clip to shape", x.clip, "Keep grains from leaving the outline") { send(.set(i, .clip($0))) }]
    case 7:
      let kind = Segmented([.init("Mono", help: "Grains of one color"), .init("Duo", help: "Grains of two colors"), .init("Multi", help: "Grains of all colors")], index: [2, 0, 1][min(max(x.noise, 0), 2)], help: "Colors of the noise"); kind.pick = { send(.set(i, .noise([1, 2, 0][$0]))) }
      var out: [NSView] = [kind] + sides("Noise size") + [row("Density", part(.density, x.density, "How much of the surface they cover") { .density($0) })]
      if x.noise == 0 { out.append(row("Opacity", part(.strength, x.opacity, "Opacity") { .strength($0) })) } else { out.append(row("Color", colour(e.color, "Color of the grains") { .color(i, $0) })) }
      if x.noise == 2 { out.append(row("Second color", colour(x.second, "Second color") { .set(i, .second($0)) })) }
      return out
    default:
      return [row("Light angle", number(.angle, "", x.angle, -180...180, "Where the light comes from. 0 is the right, 90 is above", "°") { .set(i, .angle($0)) }), row("Light intensity", part(.light, x.light, "Strength of the light") { .light($0) }),
        row("Refraction", part(.bend, x.bend, "How much the edge bends what is behind") { .bend($0) }), row("Depth", number(.depth, "", x.depth, 0...1000, "How wide the edge of the glass is", "") { .set(i, .depth($0)) }),
        row("Dispersion", part(.parting, x.parting, "How far colors part at the edge") { .parting($0) }), row("Frost", number(.blur, "", e.radius, 0...1000, "Blur of what is behind", "") { .radius(i, $0) })] }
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
