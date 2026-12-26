import Foundation
import CoreGraphics

/// One value of a layer as a list shows it.
public struct SpecRow: Equatable, Sendable {
  /// The heading it stands under, what it is called, and the value in words. Lengths come as numbers too, for lists that count in another unit.
  public let section: String, name: String, value: String, lengths: [CGFloat], color: [CGFloat]?
  /// What else has to be the same for two of them to be the same, such as which picture it is.
  let key: String
  init(_ s: String, _ n: String, _ v: String, lengths: [CGFloat] = [], color: [CGFloat]? = nil, key: String = "") { section = s; name = n; value = v; self.lengths = lengths; self.color = color; self.key = key }
}
/// The same value of two layers. nil where one has nothing to say about it.
public struct ValuePair: Equatable, Sendable { public let old: SpecRow?, new: SpecRow?
  public var section: String { (new ?? old)?.section ?? "" }
  public var name: String { (new ?? old)?.name ?? "" }
}

extension SpecRow {
  /// What a layer has of something that is only listed when it is set.
  private static let usual: [String: SpecRow] = {
    let l = [SpecRow("Layout", "Opacity", "100%"), SpecRow("Layout", "Blend", "Normal"), SpecRow("Layout", "Rotation", "0°"), SpecRow("Layout", "Corner radius", "0", lengths: [0]), SpecRow("Layout", "Clip content", "No"), SpecRow("Layer", "Mask", "No"), SpecRow("Layer", "Corner smoothing", "0%"),
      SpecRow("Typography", "Letter spacing", "0", lengths: [0]), SpecRow("Typography", "Case", "Original")]
    return Dictionary(uniqueKeysWithValues: l.map { ($0.section + "\u{0}" + $0.name, $0) }) }()
  static let sections = ["Layer", "Component", "Variable", "Layout", "Auto layout", "Typography", "Fill", "Stroke", "Effects"]
  /// Every value of two layers side by side, in the order people know, or only those that differ.
  public static func pairs(_ old: [SpecRow], _ new: [SpecRow], all: Bool = false) -> [ValuePair] {
    // Several rows can have one name, such as three fills: the first goes with the first.
    func numbered(_ l: [SpecRow]) -> [(key: String, row: SpecRow)] { var n: [String: Int] = [:]; return l.map { r in let k = r.section + "\u{0}" + r.name; n[k, default: 0] += 1; return ("\(k)\u{0}\(n[k]!)", r) } }
    let a = numbered(old), b = numbered(new), was = Dictionary(a.map { ($0.key, $0.row) }, uniquingKeysWith: { x, _ in x }), now = Set(b.map(\.key)); var out: [ValuePair] = []
    let named = sections + Set((old + new).map(\.section)).subtracting(sections).sorted()
    for s in named { out += b.filter { $0.row.section == s }.map { ValuePair(old: was[$0.key], new: $0.row) } + a.filter { $0.row.section == s && !now.contains($0.key) }.map { ValuePair(old: $0.row, new: nil) } }
    if all || old.isEmpty || new.isEmpty { return all ? out : out.filter { $0.old != $0.new } }
    return out.filter { $0.old != $0.new }.map { v in guard v.old == nil || v.new == nil, let u = usual[v.section + "\u{0}" + v.name] else { return v }; return ValuePair(old: v.old ?? u, new: v.new ?? u) } }
}

extension Specs {
  static let kinds = ["FRAME": "Frame", "TEXT": "Text", "TEXT_PATH": "Text", "INSTANCE": "Instance", "SYMBOL": "Main component", "SECTION": "Section", "ROUNDED_RECTANGLE": "Rectangle", "RECTANGLE": "Rectangle", "ELLIPSE": "Ellipse", "VECTOR": "Vector", "LINE": "Line", "STAR": "Star", "REGULAR_POLYGON": "Polygon", "BOOLEAN_OPERATION": "Boolean group", "SLICE": "Slice"]
  /// What people call this kind of layer.
  public var kind: String { isGroup ? "Group" : Self.kinds[type] ?? "Layer" }
  /// The values of a layer in words, one after another. `placed`: with its place in the frame around it.
  func rows(placed: Bool) -> [SpecRow] {
    var o: [SpecRow] = []; let num = Self.num
    func add(_ s: String, _ n: String, _ v: String, _ c: [CGFloat]? = nil, key: String = "") { o.append(SpecRow(s, n, v, color: c, key: key)) }
    func long(_ s: String, _ n: String, _ v: [CGFloat], _ fields: String...) { o.append(SpecRow(s, n, v.map(num).joined(separator: ", "), lengths: v)); if let t = fields.lazy.compactMap({ bound[$0] }).first { add(s, n + " variable", t.name, key: "\(t.id)") } }
    func part(_ v: CGFloat) -> String { num(v * 100) + "%" }
    func shade(_ c: [CGFloat], _ a: CGFloat) -> String { Self.hex(c) + (a < 0.995 ? "  " + part(a) : "") }
    func tints(_ s: String, _ l: [Tint], _ style: Token?) {
      if let style { add(s, "Style", style.name, key: "\(style.id)") }
      for t in l.reversed() {
        if t.kind == 0 { add(s, "Color", shade(t.color, t.opacity), Array(t.color.prefix(3)) + [t.opacity]); if let k = t.token { add(s, "Variable", k.name, key: "\(k.id)") }; continue }
        let more = t.opacity < 0.995 ? "  " + part(t.opacity) : ""; guard !t.stops.isEmpty else { add(s, "Fill", (t.kind == 5 ? "Image" : t.kind == 7 ? "Video" : t.kind == 8 ? "Pattern" : "Other") + more); if t.kind == 5 { add(s, "Image fit", [0: "Crop", 1: "Fit", 2: "Fill", 3: "Tile"][t.scaleMode] ?? "Fill") }; continue }
        add(s, "Fill", ([1: "Linear gradient", 2: "Radial gradient", 3: "Angular gradient", 4: "Diamond gradient"][t.kind] ?? "Gradient") + more, key: [t.from.x, t.from.y, t.to.x, t.to.y].map(num).joined(separator: " "))
        for (i, q) in t.stops.enumerated() { add(s, "Stop \(i + 1)", shade(q.0, q.0[3]) + "  at " + part(q.1), q.0) } } }

    long("Layout", "Width", [size.width], "WIDTH"); long("Layout", "Height", [size.height], "HEIGHT")
    if placed, parentStack == 0 { long("Layout", "X", [place.x]); long("Layout", "Y", [place.y]) }
    if turn != 0 { add("Layout", "Rotation", num(CGFloat(turn)) + "°") }
    if radii.contains(where: { $0 > 0 }) {
      let f = ["RECTANGLE_TOP_LEFT_CORNER_RADIUS", "RECTANGLE_TOP_RIGHT_CORNER_RADIUS", "RECTANGLE_BOTTOM_RIGHT_CORNER_RADIUS", "RECTANGLE_BOTTOM_LEFT_CORNER_RADIUS"]
      if Set(radii.map(num)).count == 1 { long("Layout", "Corner radius", [radii[0]], "CORNER_RADIUS", f[0]) } else { long("Layout", "Corner radius", radii); for (k, n) in ["Top left", "Top right", "Bottom right", "Bottom left"].enumerated() { if let t = bound[f[k]] { add("Layout", n + " variable", t.name, key: "\(t.id)") } } } }
    if clips { add("Layout", "Clip content", "Yes") }; if grow || stretch { add("Layout", "Fills", grow && stretch ? "Both ways" : (parentStack == 1) == grow ? "Width" : "Height") }
    if opacity < 0.995 { add("Layout", "Opacity", part(opacity)) }; if let t = bound["OPACITY"] { add("Layout", "Opacity variable", t.name, key: "\(t.id)") }
    if blend != "NORMAL" { add("Layout", "Blend", blend.replacingOccurrences(of: "_", with: " ").capitalized) }

    if let k = stack {
      let ends = ["MIN": "Start", "CENTER": "Center", "MAX": "End", "BASELINE": "Baseline", "SPACE_BETWEEN": "Space between", "SPACE_EVENLY": "Space between", "SPACE_AROUND": "Space around", "SPACE_EVENLY_CSS": "Space evenly"], grid = k.axis == 3
      add("Auto layout", "Flow", ["", "Horizontal", "Vertical", "Grid"][k.axis] + (k.wraps ? ", wraps" : ""))
      if k.main.hasPrefix("SPACE") { add("Auto layout", "Gap", "Auto") } else { long("Auto layout", grid ? "Column gap" : "Gap", [k.gap], "STACK_SPACING", "GRID_COLUMN_GAP") }
      if k.wraps || grid { long("Auto layout", grid ? "Row gap" : "Gap between rows", [k.crossGap], "STACK_COUNTER_SPACING", "GRID_ROW_GAP") }
      if !grid { add("Auto layout", "Align", "\(ends[k.main] ?? k.main), \((ends[k.cross] ?? k.cross).lowercased())"); if k.hugsMain || k.hugsCross { add("Auto layout", "Hugs", k.hugsMain && k.hugsCross ? "Both ways" : (k.axis == 1) == k.hugsMain ? "Width" : "Height") } }
      let names = ["Padding top", "Padding right", "Padding bottom", "Padding left"], f = ["STACK_PADDING_TOP", "STACK_PADDING_RIGHT", "STACK_PADDING_BOTTOM", "STACK_PADDING_LEFT"]
      if Set(k.padding.map(num)).count == 1, Set(f.map { bound[$0]?.id }).count == 1 { if k.padding[0] != 0 || bound[f[0]] != nil { long("Auto layout", "Padding", [k.padding[0]], f[0]) } } else { for i in 0..<4 { long("Auto layout", names[i], [k.padding[i]], f[i]) } } }

    if let w = words {
      if let s = w.style { add("Typography", "Style", s.name, key: "\(s.id)") }; add("Typography", "Font", w.family); add("Typography", "Weight", "\(w.face)  \(w.weight)"); long("Typography", "Size", [w.size], "FONT_SIZE")
      if let l = w.lineHeight { long("Typography", "Line height", [l], "LINE_HEIGHT") } else { add("Typography", "Line height", "Auto") }; if abs(w.tracking) > 0.004 { long("Typography", "Letter spacing", [w.tracking], "LETTER_SPACING") }
      add("Typography", "Align", w.align.capitalized); if w.casing != "ORIGINAL" { add("Typography", "Case", w.casing.replacingOccurrences(of: "_", with: " ").capitalized) }; if w.decoration != "NONE" { add("Typography", "Decoration", w.decoration.capitalized) }; if w.maxLines > 0 { add("Typography", "Most lines", "\(w.maxLines)") }
      add("Typography", "Content", w.text.split(whereSeparator: \.isNewline).joined(separator: " "), key: w.text) }

    tints("Fill", fills, fillStyle)
    if !strokes.isEmpty { tints("Stroke", strokes, strokeStyle); long("Stroke", "Weight", Set(strokeWidths.map(num)).count == 1 ? [strokeWidths[0]] : strokeWidths, "STROKE_WEIGHT", "BORDER_TOP_WEIGHT"); add("Stroke", "Position", ["INSIDE": "Inside", "OUTSIDE": "Outside", "CENTER": "Center"][strokeAlign] ?? "Inside"); if !dash.isEmpty { long("Stroke", "Dashes", dash) } }
    if let s = effectStyle { add("Effects", "Style", s.name, key: "\(s.id)") }
    for e in shades.reversed() { let n = [0: "Inner shadow", 1: "Drop shadow", 2: "Layer blur", 3: "Background blur"][e.type] ?? "Effect"; guard e.type < 2 else { long("Effects", n, [e.radius]); continue }
      add("Effects", n, shade(e.color, e.color[3]), e.color); if let t = e.token { add("Effects", "Variable", t.name, key: "\(t.id)") }; long("Effects", "X, Y", [e.offset.x, e.offset.y]); long("Effects", "Blur, spread", [e.radius, e.spread]) }
    return o }
}

extension Scene {
  /// The values of a layer, with what code says nothing about: whether it is shown, which picture it has, its shape, and what is chosen for a component.
  /// `whole`: it is looked at for itself, so its name, its kind and where it stands on the page don't count.
  func rows(_ n: Node, _ s: Specs, whole: Bool, _ look: Painter? = nil) -> [SpecRow] {
    let p = n.p; var o: [SpecRow] = []; func add(_ n: String, _ v: String, _ key: String = "") { o.append(SpecRow("Layer", n, v, key: key)) }
    if !whole { add("Name", s.name); add("Type", s.kind); add("Visibility", p.visible == false ? "Hidden" : "Visible") }
    if p.mask == true { add("Mask", [0: "Alpha", 1: "Vector", 2: "Luminance"][Int(p.maskType ?? 0)] ?? "Alpha", p.maskOutline == true ? "outline" : "") }
    if let k = p.arc, p.type == "ELLIPSE", k != [0, 2 * .pi, 0] { add("Arc", k.map(Specs.num).joined(separator: ", ")) }
    if let k = p.smoothing, k > 0.004 { add("Corner smoothing", Specs.num(CGFloat(k) * 100) + "%") }
    // Outlines count only for shapes that are more than a box with a size.
    if let look, let t = p.type, ["VECTOR", "STAR", "REGULAR_POLYGON", "BOOLEAN_OPERATION"].contains(t) { let c = CGMutablePath(); for g in (p.fillGeo ?? []) + (p.fillGeo?.isEmpty == false ? [] : p.strokeGeo ?? []) { if let q = look.path(n, g) { c.addPath(q) } }; let (points, sum) = c.fingerprint; if points > 0 { add("Shape", "\(points) points", sum) } }
    o += traits(n)
    var pictures = ["Fill": p.fills, "Stroke": p.strokes].mapValues { l in (l ?? []).filter { $0.visible && $0.type == 5 }.compactMap(\.image) }
    o += s.rows(placed: !whole).map { r in r.name == "Fill" && r.value.hasPrefix("Image") ? SpecRow(r.section, r.name, r.value, key: pictures[r.section]?.popLast() ?? "") : r }
    // Words can look different from one place to another, which the values of the whole say nothing about.
    if let w = s.words, w.mixed, let c = p.charStyles { let used = Set(c).union([0]).sorted(); o.append(SpecRow("Typography", "Styles in the text", "\(used.count)", key: "\(c) " + used.map { k in (p.styleTable?[k] ?? []).map { "\($0.color)" }.joined() }.joined(separator: "|"))) }
    return o }

  /// What a component shows: the variant and the properties of a copy, or what a main component starts with.
  private func traits(_ n: Node) -> [SpecRow] {
    let main = n.p.type == "SYMBOL"; guard main || n.p.type == "INSTANCE" else { return [] }; func row(_ n: String, _ v: String, _ key: String = "") -> SpecRow { SpecRow("Component", n, v, key: key) }
    func said(_ v: Value?) -> (String, String)? { switch v { case .text(let t): (t, ""); case .bool(let b): (b ? "On" : "Off", ""); case .component(let i): (componentName(i), guid(of: i).description); case nil: nil } }
    if main { return (setOf(n.index) == nil ? [] : Self.variant(title(n.index)).map { row($0.0, $0.1) }) + allDefs(n.index).compactMap { d in d.type == "SLOT" ? nil : said(d.initial).map { row(d.name, $0.0, $0.1) } } }
    guard let c = component(of: n) else { return [] }
    return [row("Main component", componentName(c), guid(of: setOf(c) ?? c).description)] + variantAxes(n).map { row($0.name, $0.now) } + properties(n).compactMap { d in d.kind == .slot ? nil : said(d.value).map { row(d.name, $0.0, $0.1) } } }
}

extension CGPath {
  /// How many points an outline has, and something that only the same outline has too. Rounded, as a file stores less than a drawing knows.
  var fingerprint: (points: Int, sum: String) {
    var n = 0, h: UInt64 = 14_695_981_039_346_656_037; func put(_ v: UInt64) { h = (h ^ v) &* 1_099_511_628_211 }
    applyWithBlock { e in let t = e.pointee.type, c = t == .addCurveToPoint ? 3 : t == .addQuadCurveToPoint ? 2 : t == .closeSubpath ? 0 : 1; put(UInt64(t.rawValue)); if c > 0 { n += 1 }
      for k in 0..<c { let p = e.pointee.points[k]; for v in [p.x, p.y] { put(UInt64(bitPattern: Int64(v.isFinite ? (min(max(v, -1e9), 1e9) * 20).rounded() : 0))) } } }
    return (n, String(h, radix: 16)) }
}
