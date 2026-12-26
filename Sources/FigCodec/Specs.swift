import Foundation
import CoreGraphics

/// Everything a developer needs to rebuild one layer, already worked out: styles and variables have names, and layers inside
/// component copies include what the copy changes. Plain values, so it can be read on any thread.
public struct Specs {
  public struct Token { public let name: String, id: GUID
    /// What it is called in code, by platform, and what kind of variable it is. Styles have neither.
    public var code: [String: String] = [:], kind: Modes.Kind? }
  public struct Tint { public var kind = 0, color: [CGFloat] = [0, 0, 0, 1], opacity: CGFloat = 1, token: Token?, stops: [([CGFloat], CGFloat)] = [], scaleMode = 2
    /// The variables the colors of a gradient follow, one place for each stop.
    public var marks: [Token?] = []
    /// Where a gradient starts and ends, as parts of the layer's width and height.
    public var from = CGPoint(x: 0.5, y: 0), to = CGPoint(x: 0.5, y: 1) }
  public struct Shade { public let type: Int, offset: CGPoint, radius: CGFloat, spread: CGFloat, color: [CGFloat], token: Token? }
  public struct Beside { public let side: String, name: String, gap: CGFloat }
  public struct Length { public let value: CGFloat, unit: Int }                       // 0 times the size, 1 pixels, 2 percent
  /// What CSS says about the ends of lines and the line under letters.
  public struct Lines { public var wrap = "AUTO", kind = "SOLID", thickness: Length?, offset: Length?, skips = true, color: [CGFloat]? }
  public struct Words { public var lines = Lines(), text = "", family = "", face = "", size: CGFloat = 12, line: Length?, spacing: Length?, align = "LEFT", casing = "ORIGINAL", decoration = "NONE", maxLines = 0, fixed = true, style: Token?, mixed = false
    /// 100 to 900, from the name of the face.
    public var weight: Int { Specs.weight(face) }
    public var italic: Bool { let f = face.lowercased(); return f.contains("italic") || f.contains("oblique") }
    /// Line height in pixels. nil when the font decides.
    public var lineHeight: CGFloat? { line.flatMap { $0.unit == 1 ? $0.value : $0.unit == 2 ? ($0.value == 100 ? nil : $0.value * size / 100) : $0.value * size } }
    public var tracking: CGFloat { spacing.map { $0.unit == 1 ? $0.value : $0.unit == 2 ? $0.value * size / 100 : $0.value * size } ?? 0 }
  }
  public struct Stack { public var axis = 1, gap: CGFloat = 0, crossGap: CGFloat = 0, padding: [CGFloat] = [0, 0, 0, 0], main = "MIN", cross = "MIN", wraps = false, hugsMain = false, hugsCross = false }   // padding: top, right, bottom, left
  public var id = "", name = "", type = "", isGroup = false, size = CGSize.zero, place = CGPoint.zero, onPage = CGRect.zero, turn = 0.0, opacity: CGFloat = 1, blend = "NORMAL", inside = false, clips = false
  public var parent: String?, insets: [CGFloat]?, beside: [Beside] = []                // insets: top, right, bottom, left
  public var fills: [Tint] = [], strokes: [Tint] = [], fillStyle: Token?, strokeStyle: Token?, strokeWidths: [CGFloat] = [1, 1, 1, 1], strokeAlign = "INSIDE", dash: [CGFloat] = []
  public var radii: [CGFloat] = [0, 0, 0, 0], shades: [Shade] = [], effectStyle: Token?, words: Words?, stack: Stack?, component: String?, children = 0
  /// Variables used for sizes, spacing and corners: field name to variable.
  public var bound: [String: Token] = [:]
  public var grow = false, stretch = false, parentStack = 0
  /// What the code counts in. nil: what the language usually does.
  var unit: Unit?

  /// What the box model shows, each from the top round to the left. `margin` is the space to the frame around it, nil on the page itself.
  public struct Box: Equatable { public let margin: [CGFloat]?, border: [CGFloat], padding: [CGFloat]; public init(margin: [CGFloat]?, border: [CGFloat], padding: [CGFloat]) { self.margin = margin; self.border = border; self.padding = padding } }
  public var box: Box { Box(margin: insets, border: strokes.isEmpty ? [0, 0, 0, 0] : strokeWidths, padding: stack?.padding ?? [0, 0, 0, 0]) }

  public static func weight(_ face: String) -> Int {
    let f = face.lowercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "-", with: "")
    if let n = Int(f.prefix { $0.isNumber }), (1...1000).contains(n) { return n }
    for (k, v) in [("thin", 100), ("hairline", 100), ("extralight", 200), ("ultralight", 200), ("semibold", 600), ("demibold", 600), ("extrabold", 800), ("ultrabold", 800), ("light", 300), ("medium", 500), ("bold", 700), ("black", 900), ("heavy", 900)] where f.contains(k) { return v }
    return 400 }
}

extension Scene {
  private static let specFields: Set<String> = ["textWrapStyle", "textDecorationStyle", "textDecorationThickness", "textUnderlineOffset", "textDecorationSkipInk", "textDecorationFillPaints", "strokeAlign", "textAlignHorizontal", "textCase", "textDecoration", "lineHeight", "letterSpacing", "maxLines", "textAutoResize", "fontName", "fontSize", "styleIdForText", "styleIdForEffect", "blendMode", "effects",
    "stackHorizontalPadding", "stackVerticalPadding", "stackPaddingRight", "stackPaddingBottom", "stackPrimaryAlignItems", "stackCounterAlignItems", "stackPrimarySizing", "stackCounterSizing", "stackWrap", "stackCounterSpacing", "gridRowGap", "gridColumnGap", "stackChildPrimaryGrow", "stackChildAlignSelf"]

  /// The named fields of a layer as it is shown, including what every component copy around it changes.
  func shown(_ n: Node, _ some: Set<String>) throws -> [String: Any] {
    // Links are told in the older of the two lists, whichever the file has them in.
    let m = Self.maps, ties = some.contains(m[0]), wanted = ties ? some.union(m) : some
    func fields(_ i: Int, _ w: Set<String>) throws -> [String: Any] { together(try self.fields(i, w)) }
    func overridden(_ l: RawList?, _ p: PathKey, _ w: Set<String>) -> [String: Any] { together(self.overridden(l, p, w)) }
    func together(_ d: [String: Any]) -> [String: Any] {
      func list(_ k: String) -> [[String: Any]] { (d[k] as? [String: Any])?["entries"] as? [[String: Any]] ?? [] }; guard ties, d[m[1]] != nil else { return d }
      let new = list(m[1]).filter { (($0["variableData"] as? [String: Any])?["value"] as? [String: Any])?["propRefValue"] == nil }, names = Set(new.compactMap { $0["variableField"] as? String }), all = list(m[0]).filter { !names.contains($0["variableField"] as? String ?? "") } + new
      var out = d; out[m[1]] = nil; out[m[0]] = all.isEmpty ? nil : ["entries": all]; return out }
    // What belongs to one layer adds up; bound variables are merged one by one.
    func over(_ a: inout [String: Any], _ b: [String: Any]) {
      for (k, v) in b {
        if k == "variableConsumptionMap", let old = (a[k] as? [String: Any])?["entries"] as? [[String: Any]], let new = (v as? [String: Any])?["entries"] as? [[String: Any]] {
          let names = Set(new.compactMap { $0["variableField"] as? String }); a[k] = ["entries": old.filter { !names.contains($0["variableField"] as? String ?? "") } + new]
        } else { a[k] = v } } }
    let own = try load(n.index); var out: [String: Any] = [:]
    if n.p.type == "INSTANCE", let s = n.p.swapped ?? n.p.symbol, let si = byGUID[s] {
      out = try fields(si, wanted); for k in ["stackChildPrimaryGrow", "stackChildAlignSelf"] { out[k] = nil }
      over(&out, try fields(n.index, wanted))
      let sym = try load(si); for k in [PathKey(), PathKey(s), PathKey(sym.overrideKey ?? s)] { over(&out, overridden(own.overrides, k, wanted)) }
    } else { out = try fields(n.index, wanted) }
    // Inner copies first, because the outermost wins. Layers put into a slot are not touched by the copy that shows them.
    var keys = [own.overrideKey ?? guid(of: n.index)], k = n, slot = false
    while k.insideInstance, let q = k.parent {
      if q.p.type == "INSTANCE" {
        let o = try load(q.index); var path = PathKey(); for g in keys.reversed() { path.append(g) }
        if !slot { over(&out, overridden(o.overrides, path, wanted)) }; slot = false; keys.append(o.overrideKey ?? guid(of: q.index))
      } else if parent(k.index) != q.index { slot = true }
      k = q }
    return out
  }
  private func overridden(_ l: RawList?, _ path: PathKey, _ wanted: Set<String>) -> [String: Any] {
    guard let l else { return [:] }; let def = doc.schema.index["NodeChange"]!; var out: [String: Any] = [:]
    for e in l.entries where e.path == path.bits {
      try? (l.source ?? doc.message).withUnsafeBytes { raw in
        guard l.end <= raw.count, let b = raw.bindMemory(to: UInt8.self).baseAddress else { return }
        var r = Reader(b, count: l.end, pos: Int(e.at))
        while true { let id = try r.varuint(); if id == 0 { return }; let f = try doc.schema.field(def, id); if wanted.contains(f.name) { out[f.name] = try value(f, &r) } else { try doc.schema.skip(f, &r) } } } }
    return out
  }

  public func token(_ g: GUID?) -> Specs.Token? { g.flatMap { g in position(g).map { i in var t = Specs.Token(name: title(i), id: g); if modes.isVariable(g), let v = modes.variable(g) { t.kind = v.kind; t.code = modes.details(g)?.code ?? [:] }; return t } } }
  /// A style or a variable, named by its id or by its key in a library.
  private func token(link v: Any?) -> Specs.Token? {
    let o = v as? [String: Any]; if let s = o?["guid"] as? String { return token(Self.guid(s)) }
    return token(keyed(o?["assetRef"])) }
  private func number(_ v: Any?) -> CGFloat? { (v as? Double).map { CGFloat($0) } }
  private func length(_ v: Any?) -> Specs.Length? { guard let o = v as? [String: Any], let n = number(o["value"]) else { return nil }; return Specs.Length(value: n, unit: ["RAW": 0, "PIXELS": 1, "PERCENT": 2][o["units"] as? String ?? ""] ?? 0) }

  /// `around`: also what stands next to it, which takes longer the more layers there are beside it.
  public func specs(_ n: Node, around: Bool = true) throws -> Specs {
    let p = n.p, raw = try shown(n, Self.specFields); var o = Specs()
    o.id = id(n); o.name = p.name ?? ""; o.type = p.type ?? ""; o.isGroup = p.type == "FRAME" && p.resizeToFit == true; o.inside = n.insideInstance; o.clips = n.clips && !o.isGroup
    let t = p.transform ?? .identity, at = n.framed; o.size = p.size ?? .zero; o.place = CGPoint(x: at.tx, y: at.ty); o.onPage = n.pageFrame; let turn = -atan2(Double(t.b), Double(t.a)) * 180 / .pi; o.turn = abs(turn) < 0.005 ? 0 : turn
    o.opacity = p.opacity ?? 1; if let b = raw["blendMode"] as? String, b != "PASS_THROUGH" { o.blend = b }
    if p.type == "INSTANCE", let c = (p.swapped ?? p.symbol).flatMap(position) { o.component = title(parent(c).flatMap { ((try? fields($0, ["isStateGroup"])) ?? [:])["isStateGroup"] as? Bool == true ? $0 : nil } ?? c) }
    o.children = n.children.count
    // A copy can show its component enlarged; the stored lengths are from before that.
    var k: CGFloat = p.type == "INSTANCE" ? p.factor ?? 1 : 1, up = n.insideInstance ? n.parent : nil; while let q = up { if q.p.type == "INSTANCE" { k *= q.p.factor ?? 1; if !q.insideInstance { break } }; up = q.parent }
    func long(_ v: Any?) -> CGFloat? { number(v).map { $0 * k } }

    let box = CGRect(origin: .zero, size: o.size).applying(t)
    if let q = n.parent, q.p.type != "CANVAS", let s = q.p.size {
      o.parent = q.p.name ?? ""; o.insets = [box.minY, s.width - box.maxX, s.height - box.maxY, box.minX]; o.parentStack = q.p.absolute == true ? 0 : q.p.stack ?? 0 }
    if around, let q = n.parent {
      var near: [String: (Node, CGFloat)] = [:]
      for k in q.children where k !== n && k.p.visible != false {
        guard let s = k.p.size else { continue }; let b = CGRect(origin: .zero, size: s).applying(k.p.transform ?? .identity)
        let across = min(b.maxY, box.maxY) - max(b.minY, box.minY) > 0.01, down = min(b.maxX, box.maxX) - max(b.minX, box.minX) > 0.01
        func see(_ side: String, _ gap: CGFloat) { if gap > -0.01, gap < near[side]?.1 ?? .infinity { near[side] = (k, max(gap, 0)) } }
        if across { see("Left", box.minX - b.maxX); see("Right", b.minX - box.maxX) }; if down { see("Above", box.minY - b.maxY); see("Below", b.minY - box.maxY) } }
      o.beside = ["Above", "Right", "Below", "Left"].compactMap { s in near[s].map { Specs.Beside(side: s, name: $0.0.p.name ?? "", gap: $0.1) } } }

    func tint(_ q: Paint) -> Specs.Tint {
      var c = Specs.Tint(); c.kind = q.type; c.color = q.color; c.opacity = q.opacity * (q.type == 0 ? q.color[3] : 1); c.token = token(q.colorVar); c.stops = q.stops; if let v = q.stopVars { c.marks = q.stops.indices.map { i in v.first { $0.0 == i }.flatMap { token($0.1) } } }; c.scaleMode = q.scaleMode
      if !q.stops.isEmpty, abs(q.transform.a * q.transform.d - q.transform.b * q.transform.c) > 1e-9 {
        let m = q.transform.inverted(), round = q.type != 1
        c.from = CGPoint(x: round ? 0.5 : 0, y: 0.5).applying(m); c.to = CGPoint(x: 1, y: 0.5).applying(m) }
      return c }
    o.fills = (p.fills ?? []).filter(\.visible).map(tint); o.strokes = (p.strokes ?? []).filter(\.visible).map(tint); o.fillStyle = token(p.fillStyle); o.strokeStyle = token(p.strokeStyle)
    let w = p.strokeWeight ?? 1; o.strokeWidths = p.sided == true ? (p.sides ?? []).map { $0.isNaN ? w : $0 } : [w, w, w, w]; if o.strokeWidths.count != 4 { o.strokeWidths = [w, w, w, w] }
    o.strokeAlign = p.centred ? "CENTER" : raw["strokeAlign"] as? String ?? "INSIDE"; o.dash = p.dash ?? []
    if let r = p.radii, r.count == 4 { o.radii = r }
    let kept = raw["effects"] as? [[String: Any]] ?? [], own = p.effects ?? []
    for (i, e) in own.enumerated() where e.visible && e.type < 4 {
      let v = kept.count == own.count ? ((((kept[i]["colorVar"] as? [String: Any])?["value"] as? [String: Any])?["alias"]) as Any?) : nil
      o.shades.append(Specs.Shade(type: e.type, offset: e.offset, radius: e.radius, spread: e.spread, color: e.color, token: token(link: v))) }
    o.effectStyle = token(link: raw["styleIdForEffect"])
    // Asked of what the panel shows too: the file writes them down in two ways, and a copy may have let go of one.
    let names = fieldNames("VariableField"); for (k, g) in bindings(n) { if let f = names[k], let v = token(g) { o.bound[f] = v } }

    if p.type == "TEXT" {
      var s = Specs.Words(); s.text = p.text ?? ""; s.style = token(link: raw["styleIdForText"])
      // A style chosen by a copy may come without the values it stands for.
      var v = raw; if let g = s.style?.id, let i = position(g) { for (k, x) in try fields(i, ["fontName", "fontSize", "lineHeight", "letterSpacing", "textCase", "textDecoration", "textWrapStyle"]) { v[k] = x } }
      let f = v["fontName"] as? [String: Any]; s.family = f?["family"] as? String ?? p.font?.first ?? ""; s.face = f?["style"] as? String ?? p.font?.dropFirst().first ?? ""; s.size = long(v["fontSize"]) ?? p.fontSize ?? 12
      func grown(_ l: Specs.Length?) -> Specs.Length? { l.map { $0.unit == 1 ? Specs.Length(value: $0.value * k, unit: 1) : $0 } }; s.line = grown(length(v["lineHeight"])); s.spacing = grown(length(v["letterSpacing"])); s.align = raw["textAlignHorizontal"] as? String ?? "LEFT"; s.casing = v["textCase"] as? String ?? "ORIGINAL"; s.decoration = v["textDecoration"] as? String ?? "NONE"
      s.lines.wrap = v["textWrapStyle"] as? String ?? "AUTO"; s.lines.kind = raw["textDecorationStyle"] as? String ?? "SOLID"; s.lines.thickness = grown(length(raw["textDecorationThickness"])).flatMap { $0.unit == 0 ? nil : $0 }; s.lines.offset = grown(length(raw["textUnderlineOffset"])).flatMap { $0.unit == 0 ? nil : $0 }
      if s.decoration == "UNDERLINE" { s.lines.skips = raw["textDecorationSkipInk"] as? Bool ?? false; s.lines.color = p.lineLook?.paints?.first { $0.visible && $0.type == 0 }.map { [$0.color[0], $0.color[1], $0.color[2], $0.color[3] * $0.opacity] } }
      s.maxLines = raw["maxLines"] as? Int ?? 0; s.fixed = (raw["textAutoResize"] as? String ?? "NONE") != "WIDTH_AND_HEIGHT"; s.mixed = Set(p.charStyles ?? []).union([0]).count > 1; o.words = s }
    if let m = p.stack, m > 0 {
      var s = Specs.Stack(); s.axis = min(m, 3); s.gap = p.gap ?? 0; let l = long(raw["stackHorizontalPadding"]) ?? 0, u = long(raw["stackVerticalPadding"]) ?? 0
      s.padding = [u, long(raw["stackPaddingRight"]) ?? 0, long(raw["stackPaddingBottom"]) ?? 0, l]
      s.main = raw["stackPrimaryAlignItems"] as? String ?? "MIN"; s.cross = raw["stackCounterAlignItems"] as? String ?? "MIN"; s.wraps = raw["stackWrap"] as? String == "WRAP"; s.crossGap = n.p.flow?.crossGap == nil ? s.gap : n.rowGap
      if m == 3 { s.gap = long(raw["gridColumnGap"]) ?? 0; s.crossGap = long(raw["gridRowGap"]) ?? 0 }
      s.hugsMain = m < 3 && n.hugs(m - 1); s.hugsCross = m < 3 && n.hugs(2 - m); o.stack = s }
    o.grow = (number(raw["stackChildPrimaryGrow"]) ?? 0) > 0; o.stretch = raw["stackChildAlignSelf"] as? String == "STRETCH"
    if p.absolute == true { o.parentStack = 0 }
    return o
  }
}
