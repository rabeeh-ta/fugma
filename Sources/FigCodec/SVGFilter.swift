import Foundation
import CoreGraphics

/// Reads a filter of an SVG as blurs and shadows. It follows step by step what each part of the filter makes, so it doesn't matter how the steps are written down.
/// A filter that does anything else is not guessed at: the answer is nil.
struct SVGFilter {
  /// The outline of the layer in one colour, moved and softened.
  private struct Cast { enum Kind { case shape, around, inside }
    var kind = Kind.shape, color: [CGFloat] = [0, 0, 0, 1], move = CGSize.zero, blur: CGFloat = 0, grow: CGFloat = 0
    /// Not drawn under the layer itself.
    var open = false
    var isPlain: Bool { kind == .shape && move == .zero && blur == 0 && grow == 0 && !open && color[3] == 1 } }
  private enum Part { case layer, flood([CGFloat]), cast(Cast) }
  /// What a step makes, lowest first. `blur` softens all of it.
  private struct Made { var parts: [Part] = [], blur: CGFloat = 0; static let layer = Made(parts: [.layer]), outline = Made(parts: [.cast(Cast())])
    var cast: Cast? { if parts.count == 1, blur == 0, case .cast(let c) = parts[0] { return c }; return nil }; var flood: [CGFloat]? { if parts.count == 1, blur == 0, case .flood(let c) = parts[0] { return c }; return nil }
    var isLayer: Bool { if parts.count == 1, blur == 0, case .layer = parts[0] { return true }; return false }
    /// The plain outline of the layer, whatever its colour.
    var covers: Bool { isLayer || cast?.isPlain == true } }
  private let tree: SVGTree
  init(_ t: SVGTree) { tree = t }

  /// `at` leads from the layer into the drawing, and `turn` says how the layer itself will be turned.
  func effects(_ s: String, _ at: CGAffineTransform, _ turn: CGAffineTransform) -> [Effect]? {
    var now: Made? = .layer; for f in Self.parts(s) { guard let m = now else { return nil }; now = step(f.name, f.inside, m) }; guard let made = now else { return nil }
    var low: [Cast] = [], high: [Cast] = [], seen = 0
    for p in made.parts { switch p { case .layer: seen += 1; case .flood(let c): if c[3] > 0 { return nil }; case .cast(let c): if c.color[3] <= 0 { continue }; switch c.kind { case .shape where seen == 0: low.append(c); case .inside where seen == 1: high.append(c); default: return nil } } }
    guard seen == 1 else { return nil }; let k = sqrt(abs(at.a * at.d - at.b * at.c)), line = at.concatenating(turn.inverted()); guard k > 0, k.isFinite else { return nil }
    func effect(_ c: Cast, _ type: Int) -> Effect { var e = Effect(); e.type = type; e.color = c.color; e.radius = c.blur * 2 * k; e.spread = (type == 0 ? -c.grow : c.grow) * k; e.behind = type == 1 && !c.open; e.offset = CGPoint(x: line.a * c.move.width + line.c * c.move.height, y: line.b * c.move.width + line.d * c.move.height); return e }
    var out = low.map { effect($0, 1) } + high.map { effect($0, 0) }; if made.blur > 0 { var b = Effect(); b.type = 2; b.radius = made.blur * 2 * k; b.color = [0, 0, 0, 0]; b.behind = false; out.append(b) }
    guard out.allSatisfy({ $0.radius < 10_000 && abs($0.offset.x) < 100_000 && abs($0.offset.y) < 100_000 && abs($0.spread) < 10_000 }) else { return nil }
    for t in 0...2 where out.filter({ $0.type == t }).count > EffectChange.most[t] ?? 1 { return nil }; return out }

  /// "blur(2px) url(#a)" in parts. Colours have brackets of their own.
  private static func parts(_ s: String) -> [(name: String, inside: String)] {
    var out: [(String, String)] = [], name = "", inside = "", deep = 0
    for c in s { if c == "(" { deep += 1; if deep == 1 { continue } }; if c == ")" { deep -= 1; if deep == 0 { out.append((name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), inside)); name = ""; inside = ""; continue } }; if deep > 0 { inside.append(c) } else { name.append(c) } }
    return name.contains { !$0.isWhitespace } ? out + [(name, "")] : out }
  private func step(_ name: String, _ inside: String, _ m: Made) -> Made? {
    switch name {
    case "url": guard let e = tree.find(inside.trimmingCharacters(in: CharacterSet(charactersIn: "'\" "))), e.tag == "filter" else { return m }; return run(e, m)
    case "blur": guard let r = inside.isEmpty ? 0 : SVGValue.length(inside) else { return nil }; return soft(m, r)
    case "drop-shadow": var color: [CGFloat] = [0, 0, 0, 1], n: [CGFloat] = [], word = "", deep = 0
      func end() { if word.isEmpty { return }; if let v = SVGValue.length(word) { n.append(v) } else { color = SVGValue.color(word, color) ?? color }; word = "" }
      for c in inside { if c == "(" { deep += 1 } else if c == ")" { deep -= 1 }; if c.isWhitespace, deep == 0 { end() } else { word.append(c) } }; end()
      guard n.count >= 2, let c = shadow(of: m, CGSize(width: n[0], height: n[1]), n.count > 2 ? n[2] : 0, color) else { return nil }; return over(m, c)
    default: return nil } }

  private func soft(_ m: Made, _ r: CGFloat) -> Made? {
    guard r >= 0 else { return nil }; if r == 0 || m.parts.isEmpty { return m }; if var c = m.cast { guard c.kind != .inside, !c.open else { return nil }; c.blur = hypot(c.blur, r); return Made(parts: [.cast(c)]) }; if m.flood != nil { return m }
    var m = m; m.blur = hypot(m.blur, r); return m }
  /// A shadow of the layer. One of a layer that has a shadow already falls from the layer alone, as effects do in a design.
  private func shadow(of m: Made, _ d: CGSize, _ r: CGFloat, _ color: [CGFloat]) -> Made? { guard m.blur == 0, m.parts.contains(where: { if case .layer = $0 { return true }; return false }) || m.covers else { return nil }; var c = Cast(); c.move = d; c.blur = r; c.color = color; return Made(parts: [.cast(c)]) }
  private func over(_ top: Made, _ low: Made) -> Made? { if top.parts.isEmpty { return low }; if low.parts.isEmpty { return top }; guard top.blur == low.blur || top.blur == 0 && low.blur == 0 else { return nil }; return Made(parts: low.parts + top.parts, blur: top.blur) }

  private func run(_ f: SVGElement, _ from: Made) -> Made? {
    let steps = f.kids.filter { $0.tag != "#text" }; guard f.a["primitiveUnits"] != "objectBoundingBox", steps.count <= 100, !steps.isEmpty else { return nil }
    var named: [String: Made?] = [:], last: Made?? = nil
    for raw in steps { let e = tree.look(raw); if ["title", "desc", "animate", "set"].contains(e.tag) { continue }
      func take(_ e: SVGElement, _ k: String) -> Made? {
        guard let n = e.a[k], !n.isEmpty else { return last ?? from }
        switch n { case "SourceGraphic": return from; case "SourceAlpha": return from.isLayer ? .outline : from.parts.contains { if case .layer = $0 { return true }; return false } ? .outline : nil; case "BackgroundImage", "BackgroundAlpha": return Made(); default: return named[n] ?? from } }
      func num(_ k: String, _ d: CGFloat = 0) -> CGFloat { e.a[k].flatMap { SVGValue.numbers($0, 1).first } ?? d }
      func soften() -> CGFloat? { let v = SVGValue.numbers(e.a["stdDeviation"] ?? "0", 3); guard let a = v.first else { return 0 }; let b = v.count > 1 ? v[1] : a; return abs(a - b) <= max(a, b) * 0.1 ? (a + b) / 2 : nil }
      /// Colours are worked out in light, not in the numbers people write, unless the filter says otherwise.
      let light = (e["color-interpolation-filters"] ?? tree.look(f)["color-interpolation-filters"] ?? "linearRGB") != "sRGB"; func shown(_ v: CGFloat) -> CGFloat { let v = min(max(v, 0), 1); return !light ? v : v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055 }
      let flood: () -> [CGFloat] = { var c = SVGValue.color(e["flood-color"] ?? "black", e["color"].flatMap { SVGValue.color($0, [0, 0, 0, 1]) } ?? [0, 0, 0, 1]) ?? [0, 0, 0, 1]; c[3] *= SVGValue.part(e["flood-opacity"]) ?? 1; return c }
      var made: Made?
      switch e.tag {
      case "feFlood": let c = flood(); made = c[3] > 0 ? Made(parts: [.flood(c)]) : Made()
      case "feOffset": if let m = take(e, "in") { let d = CGSize(width: num("dx"), height: num("dy")); if d == .zero || m.parts.isEmpty || m.flood != nil { made = m } else if var c = m.cast, c.kind != .inside, !c.open { c.move.width += d.width; c.move.height += d.height; made = Made(parts: [.cast(c)]) } }
      case "feGaussianBlur": if let m = take(e, "in"), let r = soften() { made = soft(m, r) }
      case "feMorphology": let v = SVGValue.numbers(e.a["radius"] ?? "0", 2), r = v.first ?? 0
        if let m = take(e, "in") { if r <= 0 { made = m } else if var c = m.cast, c.kind == .shape, c.blur == 0, !c.open, v.count < 2 || v[1] == r { c.grow += e.a["operator"] == "dilate" ? r : -r; made = Made(parts: [.cast(c)]) } }
      case "feDropShadow": if let m = take(e, "in"), let r = soften(), let c = shadow(of: m, CGSize(width: num("dx", 2), height: num("dy", 2)), e.a["stdDeviation"] == nil ? 2 : r, flood()) { made = over(m, c) }
      case "feMerge": var all: Made? = Made(); for k in e.kids where k.tag == "feMergeNode" { all = take(k, "in").flatMap { t in all.flatMap { over(t, $0) } } }; made = all
      case "feBlend": if let a = take(e, "in"), let b = take(e, "in2") { if a.parts.isEmpty || b.parts.isEmpty || ["normal", nil].contains(e.a["mode"] ?? e["mix-blend-mode"]) { made = over(a, b) } }
      case "feComposite": if let a = take(e, "in"), let b = take(e, "in2") { made = mix(a, b, e.a["operator"] ?? "over", (1...4).map { num("k\($0)") }) }
      case "feColorMatrix": if let m = take(e, "in") {
        let v = SVGValue.numbers(e.a["values"] ?? "", 20); if m.parts.isEmpty { made = m; break }; guard (e.a["type"] ?? "matrix") == "matrix" else { if e.a["type"] == "saturate", v.first ?? 1 == 1 { made = m }; break }; guard v.count == 20 else { if v.isEmpty { made = m }; break }
        if (0..<20).allSatisfy({ v[$0] == ($0 % 6 == 0 ? 1 : 0) }) { made = m; break }
        // Colours that come from the last column alone make an outline of one colour out of anything.
        guard v[19] == 0, v[15] == 0, v[16] == 0, v[17] == 0, v[18] >= 0 else { break }; var c: Cast; if m.isLayer { guard [0, 1, 2, 3, 5, 6, 7, 8, 10, 11, 12, 13].allSatisfy({ v[$0] == 0 }) else { break }; c = Cast() } else if let k = m.cast, k.color[0...2].allSatisfy({ $0 == 0 }) || [0, 1, 2, 5, 6, 7, 10, 11, 12].allSatisfy({ v[$0] == 0 }), [3, 8, 13].allSatisfy({ v[$0] == 0 }) { c = k } else { break }
        c.color = [shown(v[4]), shown(v[9]), shown(v[14]), min(c.color[3] * v[18], 1)]; made = Made(parts: [.cast(c)]) }
      case "feComponentTransfer": if let m = take(e, "in") { made = transfer(m, e, shown) }
      default: break }
      last = .some(made); if let r = e.a["result"], !r.isEmpty { named[r] = .some(made) } }
    return last ?? from }

  private func transfer(_ m: Made, _ e: SVGElement, _ shown: (CGFloat) -> CGFloat) -> Made? {
    guard var c = m.cast else { return m.parts.isEmpty ? m : nil }
    for f in e.kids { let v = SVGValue.numbers(f.a["tableValues"] ?? "", 3), type = f.a["type"] ?? "identity"; func num(_ k: String, _ d: CGFloat) -> CGFloat { f.a[k].flatMap { SVGValue.numbers($0, 1).first } ?? d }; var slope: CGFloat = 1, start: CGFloat = 0
      switch type { case "identity": continue; case "linear": slope = num("slope", 1); start = num("intercept", 0); case "table" where v.count == 2: slope = v[1] - v[0]; start = v[0]; default: return nil }
      switch f.tag {
      case "feFuncA": if start == 0, slope >= 0 { c.color[3] = min(c.color[3] * slope, 1) } else if start > 0, abs(slope + start) < 1e-6, c.kind == .shape, c.color[3] == 1, !c.open { c.kind = .around; c.color[3] = min(start, 1) } else { return nil }
      case "feFuncR", "feFuncG", "feFuncB": let i = ["feFuncR": 0, "feFuncG": 1, "feFuncB": 2][f.tag]!; guard c.color[i] == 0 || slope == 0 else { return nil }; c.color[i] = shown(start)
      default: continue } }
    return Made(parts: [.cast(c)]) }

  private func mix(_ a: Made, _ b: Made, _ how: String, _ k: [CGFloat]) -> Made? {
    /// A colour in the place of a cast's own. How strong the cast is counts as well.
    func tint(_ c: Cast, _ f: [CGFloat]) -> Made { var c = c; c.color = [f[0], f[1], f[2], f[3] * c.color[3]]; return Made(parts: [.cast(c)]) }
    switch how {
    case "over": return over(a, b)
    case "in": if a.parts.isEmpty || b.parts.isEmpty { return Made() }; if let f = a.flood { if let c = b.cast { return tint(c, f) }; return b.isLayer ? tint(Cast(), f) : nil }
      if var c = a.cast, b.covers { if c.kind == .around { c.kind = .inside }; return c.kind == .inside || c.isPlain ? Made(parts: [.cast(c)]) : nil }; return a.isLayer && b.covers ? a : nil
    case "out": if a.parts.isEmpty || b.parts.isEmpty { return a }
      if var c = a.cast, b.covers { guard c.kind == .shape else { return nil }; c.open = true; return Made(parts: [.cast(c)]) }
      guard var c = b.cast, c.kind == .shape, c.color[3] == 1, !c.open else { return nil }; if let f = a.flood { c.kind = .around; c.color = f; return Made(parts: [.cast(c)]) }
      if let o = a.cast, o.isPlain { c.kind = .inside; c.color = o.color; return Made(parts: [.cast(c)]) }; return nil
    case "atop": guard let t = mix(a, b, "in", k) else { return nil }; return over(t, b)
    case "arithmetic":
      // What the outline covers without the moved one: the shadow falls inwards.
      if k == [0, -1, 1, 0], b.covers, var c = a.cast, c.kind == .shape, c.color[3] == 1, !c.open { c.kind = .inside; c.color = [0, 0, 0, 1]; return Made(parts: [.cast(c)]) }
      if k == [0, 1, -1, 0] { return mix(b, a, how, [0, -1, 1, 0]) }; if k == [0, 1, 0, 0] { return a }; if k == [0, 0, 1, 0] { return b }; return nil
    default: return nil } }
}
