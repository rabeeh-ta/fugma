import Foundation
import CoreGraphics
import CoreText

/// Sums as people type them into a number field. "You can use equations to resize layers by adding +, subtracting -, multiplying *, or dividing / the existing value":
/// https://help.figma.com/hc/en-us/articles/360039956914
public enum FieldSum {
  /// What people type or paste around a number: 1,440 or 24 px or 3 × 8.
  static func plain(_ s: String) -> String {
    var t = s.lowercased().filter { !$0.isWhitespace }
    if t.range(of: "^-?[1-9][0-9]{0,2}(,[0-9]{3})+(\\.[0-9]+)?$", options: .regularExpression) != nil { t = t.replacingOccurrences(of: ",", with: "") }
    for (a, b) in [("px", ""), ("pt", ""), ("ms", ""), ("%", ""), ("°", ""), ("×", "*"), ("÷", "/"), ("−", "-"), (",", ".")] { t = t.replacingOccurrences(of: a, with: b) }
    return t }
  /// + - * / ^ and brackets, parsed here so stray input can never crash the app. `x` is the number that stands there now; between two numbers it means times.
  public static func evaluate(_ s: String, x: Double? = nil) -> Double? {
    let c = Array(plain(s)); var i = 0, depth = 0
    func atom() -> Double? {
      depth += 1; defer { depth -= 1 }; guard i < c.count, depth < 50 else { return nil }
      if c[i] == "(" { i += 1; guard let v = sum(), i < c.count, c[i] == ")" else { return nil }; i += 1; return v }
      if c[i] == "x" { i += 1; return x }
      let s = i; while i < c.count, c[i].isNumber || c[i] == "." { i += 1 }; return Double(String(c[s..<i])) }
    func signed() -> Double? {
      depth += 1; defer { depth -= 1 }; guard i < c.count, depth < 50 else { return nil }
      if c[i] == "-" { i += 1; return signed().map { -$0 } }; if c[i] == "+" { i += 1; return signed() }
      guard let v = atom() else { return nil }; guard i < c.count, c[i] == "^" else { return v }; i += 1; return signed().map { pow(v, $0) } }
    func product() -> Double? {
      guard var v = signed() else { return nil }
      while i < c.count, "*/x".contains(c[i]) { let m = c[i]
        if m == "x", i + 1 == c.count || !(c[i + 1].isNumber || "(.x".contains(c[i + 1])) { guard let x else { return nil }; i += 1; v *= x; continue }     // 2x: twice what stands there
        i += 1; guard let r = signed() else { return nil }; v = m == "/" ? v / r : v * r }
      return v }
    func sum() -> Double? { guard var v = product() else { return nil }; while i < c.count, c[i] == "+" || c[i] == "-" { let p = c[i] == "+"; i += 1; guard let r = product() else { return nil }; v += p ? r : -r }; return v }
    guard let v = sum(), i == c.count, v.isFinite else { return nil }; return v }

  /// What was typed as a sum about the number that stands there: *2, /3 and ^2 begin with it, and so does +10 where layers differ. "Mixed" is each one's own.
  /// `share`: 50% is half of it, where the number isn't in per cent itself. nil for a plain number, and for what can't be read.
  public static func about(_ s: String, mixed: Bool, share: Bool = false) -> String? {
    var t = plain(s); if t.hasPrefix("mixed") { t = "x" + t.dropFirst(5) }; if let c = t.first, (mixed ? "+*/^" : "*/^").contains(c) { t = "x" + t }
    if mixed, share, s.trimmingCharacters(in: .whitespaces).hasSuffix("%"), let v = evaluate(t) { return "x*(\(v))/100" }
    return evaluate(t, x: 1.5) != nil && evaluate(t) == nil ? t : nil }
}

/// A number that a field in the panel shows for the selected layers, in the units it is shown in. Where layers differ, a sum goes for each of them, and for each part of one that differs in itself.
public enum LayerNumber: Hashable, Sendable {
  case opacity, radius, corner(Int), smoothing
  case stroke, side(Int), dash, gap, miter, frequency, wiggle, smoothen, brushGap, brushWiggle, sizeJitter, brushRotation, angularJitter, trimStart, trimEnd
  case fontSize, lineHeight, letterSpacing, textOpacity, underlineThickness, underlineOffset, underlineOpacity, axis(Int)
  case paragraphSpacing, paragraphIndent, listSpacing, maxLines
  case columnGap, rowGap

  /// About letters: one text can have several.
  var isLook: Bool { switch self { case .fontSize, .lineHeight, .letterSpacing, .textOpacity, .underlineThickness, .underlineOffset, .underlineOpacity, .axis: true; default: false } }
  var isText: Bool { switch self { case .paragraphSpacing, .paragraphIndent, .listSpacing, .maxLines: true; default: isLook } }
  /// All of them, for tests. The axis is the weight of a variable font.
  public static let all: [LayerNumber] = [.opacity, .radius] + (0..<4).map { .corner($0) } + [.smoothing, .stroke] + (0..<4).map { .side($0) } + [.dash, .gap, .miter, .frequency, .wiggle, .smoothen, .brushGap, .brushWiggle, .sizeJitter, .brushRotation, .angularJitter, .trimStart, .trimEnd,
    .fontSize, .lineHeight, .letterSpacing, .textOpacity, .underlineThickness, .underlineOffset, .underlineOpacity, .axis(0x77676874), .paragraphSpacing, .paragraphIndent, .listSpacing, .maxLines, .columnGap, .rowGap]
}

extension Scene {
  /// What a layer has for it: one number, or several where its corners, sides or letters differ. Empty where it has none, such as the dashes of a solid stroke.
  public func numbers(_ k: LayerNumber, _ n: Node) throws -> [Double] {
    if k.isText { guard n.p.type == "TEXT" else { return [] }; let m = try textModel(n).enlarged(by: n.grown); return k.isLook ? m.looks(nil).compactMap { number(k, $0, m) } : number(k, m).map { [$0] } ?? [] }
    var out: [Double] = []; _ = own(k, n) { out.append($0); return $0 }; return out.count > 1 && Set(out).count == 1 ? [out[0]] : out }

  /// The same sum for each of these layers, about the number it has. Layers that have none stay as they are.
  public func each(_ k: LayerNumber, _ l: [Node], _ f: (Double) -> Double) throws -> Step {
    guard k.isText else { return try change(l.compactMap { n in let e = own(k, n, f); return e.isEmpty ? nil : (n, e) }) }
    var seen = Set<ObjectIdentifier>(); let l = l.filter { $0.p.type == "TEXT" }, up = l.compactMap(\.parent).filter { seen.insert(ObjectIdentifier($0)).inserted }
    return try step { s in watch(up, s); for n in l { var m = try textModel(n); let was = m; try each(k, &m, nil, at: n.grown, f); if !m.same(as: was) { note(n, s); try write(n, m) } }; try refit(up, s) } }
  /// The same in a text that is being typed: for the letters in `r`, or for all of them.
  public func each(_ k: LayerNumber, _ m: inout TextModel, _ r: Range<Int>?, at grown: CGFloat = 1, _ f: (Double) -> Double) throws {
    guard k.isLook else { let big = m.enlarged(by: grown); if let v = number(k, big), let c = change(k, big, f(v)) { try restyle(&m, nil, c.written(at: grown)) }; return }
    let all = r.map { $0.isEmpty ? 0..<m.chars.count : $0 } ?? 0..<m.chars.count, base = m; func new(_ s: TextStyle) -> TextChange? { let s = s.enlarged(by: grown); return number(k, s, base).flatMap { change(k, s, base, f($0)) }?.written(at: grown) }
    // One look, or one number in all looks: a change of the whole, as if the number itself had been typed.
    let looks = m.looks(all == 0..<m.chars.count ? nil : all); if Set(looks.map { number(k, $0, base) }).count < 2 && Set(looks.map { units(k, $0) }).count < 2 { if let s = looks.first, let c = new(s) { try restyle(&m, r, c) }; return }
    var runs: [(Range<Int>, TextStyle)] = [], at = all.lowerBound
    while at < all.upperBound { let id = m.ids[at]; var end = at; while end < all.upperBound, m.ids[end] == id { end += 1 }; runs.append((at..<end, m.style(id))); at = end }
    for (q, s) in runs { if let c = new(s) { try restyle(&m, q, c) } } }

  // MARK: Numbers of letters

  /// The way a line height or a length is written there. Two that show the same number in other units are not the same.
  private func units(_ k: LayerNumber, _ s: TextStyle) -> Int { switch k { case .lineHeight: s.line.units == 2 && s.line.value == 100 ? 3 : s.line.units; case .letterSpacing: s.spacing.units; case .underlineThickness: s.under.thickness?.units ?? 3; case .underlineOffset: s.under.offset?.units ?? 3; default: 0 } }
  private func number(_ k: LayerNumber, _ s: TextStyle, _ m: TextModel) -> Double? {
    switch k {
    case .fontSize: return Double(s.size)
    case .lineHeight: return Double(s.line.units == 0 ? s.line.value * 100 : s.line.units == 2 && s.line.value == 100 ? Fonts.lineHeight(s).rounded() : s.line.value)
    case .letterSpacing: return Double(s.spacing.value)
    case .textOpacity: return Double(m.color(s)[3] * 100)
    case .underlineThickness: return s.decoration == 1 ? s.under.thickness.map { Double($0.value) } : nil
    case .underlineOffset: return s.decoration == 1 ? s.under.offset.map { Double($0.value) } : nil
    case .underlineOpacity: return s.decoration == 1 ? Double((s.under.color ?? m.color(s))[3] * 100) : nil
    case .axis(let t): return Fonts.axes(s).first { $0.tag == t }.map { Double($0.now) }
    default: return nil } }
  private func change(_ k: LayerNumber, _ s: TextStyle, _ m: TextModel, _ v: Double) -> TextChange? {
    let v = CGFloat(v); func faded(_ c: [CGFloat]) -> [CGFloat] { Array(c.prefix(3)) + [min(max(v / 100, 0), 1)] }
    switch k {
    case .fontSize: return .size(min(max(v, 1), 2000))
    case .lineHeight: return .line(s.line.units == 0 ? .init(max(v, 1) / 100, 0) : s.line.units == 2 && s.line.value != 100 ? .init(max(v, 1), 2) : .init(max(v, 1), 1))
    case .letterSpacing: return .spacing(.init(min(max(v, -1000), 1000), s.spacing.units))
    case .textOpacity: return .color(faded(m.color(s)))
    case .underlineThickness: return s.under.thickness.map { .lineThickness(.init(max(v, 0), $0.units)) }
    case .underlineOffset: return s.under.offset.map { .lineOffset(.init(v, $0.units)) }
    case .underlineOpacity: return .lineColor(faded(s.under.color ?? m.color(s)))
    case .axis(let t): return .axis(t, v)
    default: return nil } }
  private func number(_ k: LayerNumber, _ m: TextModel) -> Double? {
    switch k { case .paragraphSpacing: Double(m.paragraphGap); case .paragraphIndent: Double(m.indent); case .listSpacing: m.hasList ? Double(m.listRoom) : nil; case .maxLines: m.truncates && m.maxLines > 0 ? Double(m.maxLines) : nil; default: nil } }
  private func change(_ k: LayerNumber, _ m: TextModel, _ v: Double) -> TextChange? {
    let v = CGFloat(v); switch k { case .paragraphSpacing: return .paragraphGap(max(v, 0)); case .paragraphIndent: return .firstLine(max(v, 0)); case .listSpacing: return .listGap(max(v, 0)); case .maxLines: return .maxLines(max(Int(v.rounded()), 1)); default: return nil } }

  // MARK: Numbers of layers

  /// What has to be written so that every such number of a layer becomes what `f` makes of it. `f` is asked once for each of them.
  private func own(_ k: LayerNumber, _ n: Node, _ f: (Double) -> Double) -> [Edit] {
    func new(_ v: CGFloat, _ low: CGFloat = 0, _ high: CGFloat = 1e6) -> CGFloat { CGFloat(min(max(f(Double(v)), Double(low)), Double(high))) }
    let r = n.p.radii ?? [0, 0, 0, 0], w = n.strokeSides, d = n.p.dash ?? [], lined = n.p.strokes?.isEmpty == false
    func only(_ i: Int, _ v: CGFloat) -> [CGFloat?] { (0..<4).map { $0 == i ? v : nil } }
    /// Every other length of the dashes, from the first or from the second.
    func dashes(_ from: Int) -> [Edit] { guard lined, d.contains(where: { $0 > 0 }) else { return [] }; let all = d.count == 1 ? [d[0], d[0]] : d; return [.look(.dash(all.enumerated().map { $0.offset % 2 == from ? new($0.element, 0, 1000) : $0.element }))] }
    switch k {
    case .opacity: return [.opacity(new((n.p.opacity ?? 1) * 100, 0, 100) / 100)]
    case .radius: return n.isSquare && Set(r).count > 1 ? [.look(.corners(r.map { new($0) }))] : [.radius(new(r.max() ?? 0))]
    case .corner(let i): return n.isSquare && r.indices.contains(i) ? [.look(.corners(only(i, new(r[i]))))] : []
    case .smoothing: return [.look(.smoothing(new(CGFloat(n.p.smoothing ?? 0) * 100, 0, 100) / 100))]
    case .stroke: guard lined else { return [] }; return n.isSquare && Set(w).count > 1 ? [.look(.sides(w.map { new($0, 0, 1000) }))] : [.strokeWeight(new(w[0], 0, 1000))]
    case .side(let i): return lined && n.isSquare && w.indices.contains(i) ? [.look(.sides(only(i, new(w[i], 0, 1000))))] : []
    case .dash: return dashes(0)
    case .gap: return dashes(1)
    case .miter: guard lined else { return [] }; let l = look(n); return l.join == 0 ? [.shape(.miter(new(Miter.angle(l.miter), 1, 180)))] : []
    case .columnGap: return n.isGrid ? [.flow(.gridGap(row: nil, column: new(n.gridGaps.column)))] : []
    case .rowGap: return n.isGrid ? [.flow(.gridGap(row: new(n.gridGaps.row), column: nil))] : []
    case .frequency, .wiggle, .smoothen, .brushGap, .brushWiggle, .sizeJitter, .brushRotation, .angularJitter, .trimStart, .trimEnd: return lined ? rough(k, n) { new($0, $1, $2) }.map { [.shape(.rough($0))] } ?? [] : []
    default: return [] } }
  private func rough(_ k: LayerNumber, _ n: Node, _ new: (CGFloat, CGFloat, CGFloat) -> CGFloat) -> RoughChange? {
    let r = rough(n), t = r?.trim ?? CGPoint(x: 0, y: 1)
    switch k {
    case .trimStart: return .trim(new(t.x * 100, 0, 100) / 100, t.y)
    case .trimEnd: return .trim(t.x, new(t.y * 100, 0, 100) / 100)
    case .frequency, .wiggle, .smoothen:
      guard let r, r.isDrawn else { return nil }; let a = r.frequency ?? 1, b = r.wiggle ?? 0, c = r.smoothen ?? 0
      return .drawn(k == .frequency ? (new(a, 0.01, 20), b, c) : k == .wiggle ? (a, new(b * 100, 0, 2000) / 100, c) : (a, b, new(c * 100, 0, 100) / 100))
    default:
      guard let r, r.hasBrush, r.art?.scatters == true else { return nil }; var s = r.scatter ?? .init()
      switch k { case .brushGap: s.gap = new(s.gap * 100, 25, 2000) / 100; case .brushWiggle: s.wiggle = new(s.wiggle * 100, 0, 2000) / 100; case .sizeJitter: s.sizes = new(s.sizes * 100, 0, 300) / 100; case .brushRotation: s.rotation = new(s.rotation, -180, 180); default: s.turn = new(s.turn, -180, 180) }; return .scatter(s) } }
}

extension Spacing {
  /// The boxes after the same sum was done with every gap there is in one direction. The first row or column stays.
  public func spaced(across: Bool, each f: (CGFloat) -> CGFloat) -> [CGRect] {
    let l = across ? columns : rows, lane = across ? column : row; var by: [CGFloat] = [0]
    for (a, b) in zip(l, l.dropFirst()) { let gap = b.lowerBound - a.upperBound; by.append(by.last! + f(gap) - gap) }
    return boxes.enumerated().map { i, b in across ? b.offsetBy(dx: by[lane[i]], dy: 0) : b.offsetBy(dx: 0, dy: by[lane[i]]) } }
}

extension Fonts {
  /// How thick the line under the letters is when the font decides.
  public static func underline(_ s: TextStyle) -> CGFloat { font(s).map { CTFontGetUnderlineThickness($0) } ?? 1 }
}
