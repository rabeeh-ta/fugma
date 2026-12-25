import Foundation
import CoreGraphics

/// What a Sketch file has that a design made from it doesn't.
public enum SketchLoss: Int, CaseIterable, Sendable {
  case layers, symbols, overrides, pictures, borders, fills, blurs, tints, adjustments, ends, alignments, paths, combinations, layouts, links, fixed, guides, formats, styles, colors, deep
  /// "prototype link" and "prototype links".
  public func name(_ n: Int) -> String {
    let one: String, many: String?
    switch self {
    case .layers: (one, many) = ("unknown layer", nil); case .symbols: (one, many) = ("instance of a missing symbol", "instances of missing symbols"); case .overrides: (one, many) = ("override", nil)
    case .pictures: (one, many) = ("image that can't be read", "images that can't be read"); case .borders: (one, many) = ("extra border", nil); case .fills: (one, many) = ("fill", nil)
    case .blurs: (one, many) = ("motion or zoom blur", "motion and zoom blurs"); case .tints: (one, many) = ("tint", nil); case .adjustments: (one, many) = ("color adjustment", nil)
    case .ends: (one, many) = ("arrowhead", nil); case .alignments: (one, many) = ("paragraph alignment", nil); case .paths: (one, many) = ("text on a path", "texts on a path")
    case .combinations: (one, many) = ("empty group or shape", "empty groups and shapes"); case .layouts: (one, many) = ("smart layout", nil); case .links: (one, many) = ("prototype link", nil)
    case .fixed: (one, many) = ("fixed position", nil); case .guides: (one, many) = ("row guide", nil); case .formats: (one, many) = ("export format", nil)
    case .styles: (one, many) = ("shared style", nil); case .colors: (one, many) = ("color variable", nil); case .deep: (one, many) = ("deeply nested layer", nil) }
    return n == 1 ? one : many ?? one + "s" }
}

/// One paint of a Sketch layer: a color, a gradient or a picture.
struct SketchPaint { enum Kind { case color, line, round, swirl, picture }
  var kind = Kind.color, color: [CGFloat] = [0, 0, 0, 1], stops: [([CGFloat], CGFloat)] = [], from = CGPoint.zero, to = CGPoint.zero, ratio: CGFloat = 0
  /// The name of the picture in the file, and how it fills the layer: 0 stretched, 1 fit, 2 filled, 3 tiles of this size.
  var picture = "", mode = 2, tile: CGFloat = 1
  var opacity: CGFloat = 1, blend = 0
}
struct SketchLook {
  var fills: [SketchPaint] = [], borders: [SketchPaint] = [], weight: CGFloat = 1, side = 0, join = 0, cap = 0, dash: [CGFloat] = [], miter: CGFloat = 4, effects: [Effect] = [], opacity: CGFloat = 1, blend = 0, evenOdd = false
}
/// How a stretch of text looks.
struct SketchFace: Equatable {
  var font = "", size: CGFloat = 12, axes: [TextStyle.Axis] = [], color: [CGFloat]?, spacing: CGFloat = 0, line: CGFloat = 0, gap: CGFloat = 0, align = 0, letters = 0, decoration = 0
}
struct SketchWords {
  var text = "", runs: [(range: Range<Int>, face: SketchFace)] = [], alignV = 0
  /// 1: as wide as its words, 2: as high as its lines, 0: neither.
  var size = 1
}
struct SketchPoint { var at = CGPoint.zero, out: CGPoint?, into: CGPoint?, radius: CGFloat = 0, corner = 0 }
/// One thing that an instance has different from its symbol. The way leads through instances in it to a layer.
struct SketchChange { enum Kind { case words(String), symbol(String), picture(String), look(String), face(String) }
  let way: [String], kind: Kind }

/// A layer of a Sketch file, checked and turned into the numbers used here. Coordinates are those of the layer around it.
final class SketchLayer {
  enum Kind { case group, frame, main, shape, joined, words, picture, copy, slice }
  var kind = Kind.group, id = "", name = "", box = CGRect.zero, turn: CGFloat = 0, flipX = false, flipY = false, visible = true, locked = false
  /// Constraints across and down, as the design keeps them.
  var across = 0, down = 0
  /// How a combined shape takes this one in: -1 as another part of the same outline, 0 union, 1 subtract, 2 intersect, 3 exclude.
  var how = -1
  /// Hides what is above it: 0 by its outline, 1 by its opacity. A layer that ends the reach of the mask below it.
  var mask: Int?, ends = false
  var look = SketchLook(), kids: [SketchLayer] = []
  var points: [SketchPoint] = [], closed = true, smooth = false, oval = false
  var words = SketchWords(), autoName = false
  var symbol = "", changes: [SketchChange] = [], scale: CGFloat = 1
  /// The color behind a frame or a symbol.
  var ground: [CGFloat]?
  var exports: [ExportSpec] = [], grids: [LayoutGrid] = [], guides: [Guide] = []
}

/// A whole Sketch file as layers.
final class SketchDesign {
  var pages: [(name: String, layers: [SketchLayer])] = []
  /// Symbols from libraries, which are on no page.
  var foreign: [SketchLayer] = []
  /// Shared styles by their id, for instances that use another one.
  var looks: [String: SketchLook] = [:], faces: [String: SketchFace] = [:]
  /// Family names of fonts, by the name the file uses for them.
  var families: [String: String] = [:]
  var left: [SketchLoss: Int] = [:], count = 0
  func lose(_ k: SketchLoss, _ n: Int = 1) { if n > 0 { left[k, default: 0] += n } }
}

/// Reads a Sketch file into layers. `pause` is asked again and again, with how much is done, and stops the work when it answers false.
struct SketchReader {
  let parts: SketchParts, design = SketchDesign(), pause: (Double) -> Bool
  /// Display P3: its colors become the nearest ones in sRGB.
  private var wide = false
  /// More layers than this in one file is no design. Layers deeper than this are left out: a page shows 64 levels.
  static let most = 1_000_000, deepest = 58

  init(_ p: SketchParts, _ pause: @escaping (Double) -> Bool) { parts = p; self.pause = pause }

  mutating func read() throws -> SketchDesign {
    guard let doc = try parts.json("document.json"), doc.kind == "document" || doc["pages"].isThere else { throw SketchTrouble.damaged }
    wide = doc["colorSpace"].int == 2
    for f in doc["fontReferences"].list { if let n = f["fontFamilyName"].text, !n.isEmpty { for p in f["postscriptNames"].list { if let p = p.text { design.families[p] = n } } } }
    let own = [doc["layerStyles"]["objects"].list, doc["layerTextStyles"]["objects"].list].map { l in l.map { ($0, [$0["do_objectID"].text]) } }
    let other = ["foreignLayerStyles", "foreignTextStyles"].map { k in doc[k].list.map { f in (f["localSharedStyle"], [f["localSharedStyle"]["do_objectID"].text, f["remoteStyleID"].text, f["do_objectID"].text]) } }
    design.lose(.styles, own[0].count + own[1].count); design.lose(.colors, doc["sharedSwatches"]["objects"].list.count)
    for (style, ids) in own[0] + own[1] + other[0] + other[1] { let v = style["value"]; let l = look(v, quiet: true); for id in ids { if let id { design.looks[id] = l; if v["textStyle"].isThere { design.faces[id] = face(v["textStyle"]["encodedAttributes"]) } } } }
    for f in doc["foreignSymbols"].list { let m = f["symbolMaster"].isThere ? f["symbolMaster"] : f["originalMaster"]; if m.kind == "symbolMaster", let l = try layer(m, 0) { design.foreign.append(l) } }
    let pages = doc["pages"].list
    for (i, p) in pages.enumerated() {
      guard pause(Double(i) / Double(max(pages.count, 1))) else { throw SketchTrouble.stopped }
      try autoreleasepool {
        let v: SketchValue; if let ref = p["_ref"].text { guard let q = try parts.json(ref.hasSuffix(".json") ? ref : ref + ".json") else { throw SketchTrouble.damaged }; v = q } else { v = p }
        guard v.kind == "page" else { throw SketchTrouble.damaged }
        design.pages.append((v["name"].text ?? "", try layers(v, 0))) } }
    return design
  }

  private func layers(_ v: SketchValue, _ deep: Int) throws -> [SketchLayer] {
    guard let l = v["layers"].raw as? NSArray else { return [] }; if deep > Self.deepest { design.lose(.deep, l.count); return [] }
    var out: [SketchLayer] = []; out.reserveCapacity(min(l.count, 10_000)); for k in l { if let q = try layer(SketchValue(k), deep) { out.append(q) } }; return out }

  private static let kinds: [String: SketchLayer.Kind] = ["group": .group, "artboard": .frame, "symbolMaster": .main, "rectangle": .shape, "oval": .shape, "polygon": .shape, "star": .shape, "triangle": .shape, "shapePath": .shape, "shapeGroup": .joined, "text": .words, "bitmap": .picture, "symbolInstance": .copy, "slice": .slice]
  private func layer(_ v: SketchValue, _ deep: Int) throws -> SketchLayer? {
    design.count += 1; if design.count > Self.most { throw SketchTrouble.huge }; if design.count % 500 == 0, !pause(-1) { throw SketchTrouble.stopped }
    if v["flow"]["destinationArtboardID"].text?.isEmpty == false { design.lose(.links) }
    // A hotspot is nothing but a link.
    let name = v.kind; if name == "MSImmutableHotspotLayer" || name == "hotspot" { return nil }
    guard let kind = Self.kinds[name] else { design.lose(.layers); return nil }
    let l = SketchLayer(), box = v["frame"].box; l.kind = kind; l.id = v["do_objectID"].text ?? ""; l.name = Self.title(v["name"].text ?? ""); l.box = box
    l.turn = (v["rotation"].number ?? 0).truncatingRemainder(dividingBy: 360); l.flipX = v["isFlippedHorizontal"].on ?? false; l.flipY = v["isFlippedVertical"].on ?? false
    l.visible = v["isVisible"].on ?? true; l.locked = v["isLocked"].on ?? false; if let h = v["booleanOperation"].int, (0...3).contains(h) { l.how = h }
    let bits = v["resizingConstraint"].int ?? 63, flexible = kind == .words && (v["textBehaviour"].int ?? 0) == 0
    l.across = Self.held(first: bits & 4 == 0, size: bits & 2 == 0 || flexible, last: bits & 1 == 0); l.down = Self.held(first: bits & 32 == 0, size: bits & 16 == 0, last: bits & 8 == 0)
    if v["hasClippingMask"].on == true { l.mask = v["clippingMaskMode"].int == 1 ? 1 : 0 }; l.ends = v["shouldBreakMaskChain"].on ?? false
    if v["isFixedToViewport"].on == true { design.lose(.fixed) }; if v["groupLayout"].kind == "MSImmutableInferredGroupLayout" { design.lose(.layouts) }
    let style = v["style"]; l.look = look(style); l.exports = exports(v["exportOptions"])
    switch kind {
    case .group: l.kids = try layers(v, deep + 1); if !l.look.fills.isEmpty || !l.look.borders.isEmpty { design.lose(.tints); l.look.fills = []; l.look.borders = [] }
    case .frame, .main:
      l.kids = try layers(v, deep + 1); let ground = color(v["backgroundColor"]), shown = v["hasBackgroundColor"].on ?? false
      if kind == .frame { l.ground = shown ? ground : [1, 1, 1, 1] } else { l.symbol = v["symbolID"].text ?? ""; if shown, v["includeBackgroundColorInInstance"].on ?? true { l.ground = ground } }
      guides(v, l)
    case .shape: shape(v, l, name)
    case .joined: l.kids = try layers(v, deep + 1); if v["windingRule"].int == 1 { l.look.evenOdd = true }
    case .words: l.words = words(v); l.autoName = v["nameIsFixed"].on != true; if v["automaticallyDrawOnUnderlyingPath"].on == true { design.lose(.paths) }
    case .picture: var p = SketchPaint(); p.kind = .picture; p.picture = picture(v["image"]); p.mode = 0; if v["fillReplacesImage"].on != true { l.look.fills.insert(p, at: 0) }
    case .copy: l.symbol = v["symbolID"].text ?? ""; l.scale = v["scale"].number.flatMap { $0 > 0.001 ? $0 : nil } ?? 1; l.changes = v["overrideValues"].list.compactMap(change); if !l.look.fills.isEmpty { design.lose(.tints); l.look.fills = [] }; l.look.borders = []
    case .slice: break }
    return l
  }
  /// Names have no line breaks.
  static func title(_ s: String) -> String { String(s.prefix(1000)).replacingOccurrences(of: "\0", with: "").split(whereSeparator: \.isNewline).joined(separator: " ") }

  /// Sketch keeps the sides a layer is held to and whether its size stays, for each direction: here that is one of start, center, end, stretch and scale.
  static func held(first: Bool, size: Bool, last: Bool) -> Int { first && last ? 3 : first ? 0 : last ? 2 : size ? 1 : 4 }

  // MARK: Looks
  func color(_ v: SketchValue) -> [CGFloat] {
    func part(_ k: String, _ d: CGFloat) -> CGFloat { min(max(v[k].number ?? d, 0), 1) }; let c = [part("red", 0), part("green", 0), part("blue", 0)]
    return (wide ? ColourCode.p3(toSRGB: c.map(Double.init)) : c) + [part("alpha", 1)] }
  /// Numbered from normal to plus lighter there; here in the order of the blend menu, where 0 is passing through.
  static let blends = [1, 2, 3, 5, 6, 7, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 4, 8]
  private func blend(_ v: SketchValue) -> Int { let i = v["blendMode"].int ?? 0; return Self.blends.indices.contains(i) ? Self.blends[i] : 1 }
  private func share(_ v: SketchValue) -> CGFloat { min(max(v["opacity"].number ?? 1, 0), 1) }

  private func paint(_ v: SketchValue, _ quiet: Bool) -> SketchPaint? {
    guard v["isEnabled"].on ?? true else { return nil }; var p = SketchPaint(); let s = v["contextSettings"]; p.opacity = share(s); p.blend = blend(s)
    switch v["fillType"].int ?? 0 {
    // A plain color says itself how much shines through; the number beside it is for the other kinds.
    case 0: p.color = color(v["color"]); p.opacity = 1
    case 1: let g = v["gradient"]; p.kind = [SketchPaint.Kind.line, .round, .swirl][min(max(g["gradientType"].int ?? 0, 0), 2)]; p.from = g["from"].point ?? CGPoint(x: 0.5, y: 0); p.to = g["to"].point ?? CGPoint(x: 0.5, y: 1); p.ratio = max(g["elipseLength"].number ?? 0, 0)
      p.stops = g["stops"].list.prefix(200).map { (color($0["color"]), min(max($0["position"].number ?? 0, 0), 1)) }.sorted { $0.1 < $1.1 }
      if p.stops.isEmpty { return nil }
    case 4: p.kind = .picture; p.picture = picture(v["image"]); p.mode = [3, 2, 0, 1][min(max(v["patternFillType"].int ?? 1, 0), 3)]; p.tile = min(max(v["patternTileScale"].number ?? 1, 0.01), 100)
    default: if !quiet { design.lose(.fills) }; return nil }
    return p }
  /// Pictures are parts of the file, named with or without the ending.
  private func picture(_ v: SketchValue) -> String { guard let r = v["_ref"].text else { return "" }; return [r, r + ".png", r + ".jpg", r + ".pdf"].first(where: parts.has) ?? "" }

  func look(_ v: SketchValue, quiet: Bool = false) -> SketchLook {
    var l = SketchLook(); func lose(_ k: SketchLoss, _ n: Int = 1) { if !quiet { design.lose(k, n) } }
    l.fills = v["fills"].list.prefix(200).compactMap { paint($0, quiet) }; l.evenOdd = v["windingRule"].int == 1; let s = v["contextSettings"]; l.opacity = share(s); let b = blend(s); l.blend = b == 1 ? 0 : b
    // A layer here has one width of border on one side of its edge. The topmost border says which.
    let lines = v["borders"].list.prefix(200).filter { $0["isEnabled"].on ?? true && ($0["thickness"].number ?? 0) > 0 }
    if let top = lines.last { l.weight = min(top["thickness"].number!, 10_000); let place = top["position"].int ?? 0; l.side = (0...2).contains(place) ? place : 0
      let same = lines.filter { $0["thickness"].number == top["thickness"].number && $0["position"].int == top["position"].int }; lose(.borders, lines.count - same.count); l.borders = same.compactMap { paint($0, quiet) } }
    let o = v["borderOptions"]; l.cap = min(max(o["lineCapStyle"].int ?? 0, 0), 2); l.join = [0, 2, 1][min(max(o["lineJoinStyle"].int ?? 0, 0), 2)]; if o["isEnabled"].on ?? true { let d = o["dashPattern"].list.prefix(20).compactMap(\.number).map { max($0, 0) }; if d.contains(where: { $0 > 0 }) { l.dash = d } }
    l.miter = min(max(v["miterLimit"].number ?? 4, 1), 1000); if !l.borders.isEmpty { lose(.ends, [v["startMarkerType"], v["endMarkerType"]].filter { ($0.int ?? 0) > 0 }.count) }
    for (k, type) in [("innerShadows", 0), ("shadows", 1)] { for q in v[k].list.prefix(50) where q["isEnabled"].on ?? true { var e = Effect(); e.type = type; e.offset = CGPoint(x: q["offsetX"].number ?? 0, y: q["offsetY"].number ?? 0); e.radius = min(max(q["blurRadius"].number ?? 0, 0), 2000); e.spread = q["spread"].number ?? 0
      e.color = color(q["color"]); let s = q["contextSettings"]; e.color[3] *= share(s); e.blend = blend(s); l.effects.append(e) } }
    // The number there is how far each point spreads; here it is twice that.
    let q = v["blur"]; if q["isEnabled"].on == true, let r = q["radius"].number, r > 0 { switch q["type"].int ?? 0 { case 0, 3: var e = Effect(); e.type = q["type"].int == 3 ? 3 : 2; e.radius = min(r * 2, 2000); l.effects.append(e); default: lose(.blurs) } }
    // They are often switched on with every slider in the middle, which changes nothing.
    let c = v["colorControls"]; if c["isEnabled"].on == true, [("brightness", 0), ("contrast", 1), ("hue", 0), ("saturation", 1)].contains(where: { abs((c[$0.0].number ?? $0.1) - $0.1) > 1e-4 }) { lose(.adjustments) }
    return l }

  // MARK: Shapes
  private func shape(_ v: SketchValue, _ l: SketchLayer, _ name: String) {
    l.closed = v["isClosed"].on ?? true; let round = v["pointRadiusBehaviour"].int ?? 1; l.smooth = round == 2
    l.points = v["points"].list.prefix(200_000).map { p in var q = SketchPoint(); q.at = p["point"].point ?? .zero; if p["hasCurveFrom"].on == true { q.out = p["curveFrom"].point }; if p["hasCurveTo"].on == true { q.into = p["curveTo"].point }
      if round >= 0 { q.radius = max(p["cornerRadius"].number ?? 0, 0); let c = p["cornerStyle"].int ?? 0; q.corner = (0...3).contains(c) ? c : 0 }; return q }
    if l.points.isEmpty, name == "rectangle" { let r = max(v["fixedRadius"].number ?? 0, 0); l.points = [(0, 0), (1, 0), (1, 1), (0, 1)].map { var q = SketchPoint(); q.at = CGPoint(x: $0.0, y: $0.1); q.radius = r; return q } }
    l.oval = name == "oval" && l.closed && v["edited"].on != true && (l.points.isEmpty || l.points.count == 4) }

  // MARK: Words
  /// The size and settings of letters, as Sketch keeps them for text styles and for stretches of text.
  func face(_ v: SketchValue) -> SketchFace {
    var f = SketchFace(); let font = v["MSAttributedStringFontAttribute"]["attributes"], p = v["paragraphStyle"]
    f.font = String((font["name"].text ?? "Helvetica").prefix(200)); f.size = min(max(font["size"].number ?? 12, 0.5), 4000)
    f.axes = font["variation"].names.prefix(30).compactMap { k in guard let tag = Int(k), tag > 0, let v = font["variation"][k].number else { return nil }; return TextStyle.Axis(tag: tag, value: v) }
    if v["MSAttributedStringColorAttribute"].isThere { f.color = color(v["MSAttributedStringColorAttribute"]) }; f.spacing = min(max(v["kerning"].number ?? 0, -1000), 10_000)
    let low = p["minimumLineHeight"].number ?? 0, high = p["maximumLineHeight"].number ?? 0; f.line = min(max(high > 0 ? high : low, 0), 10_000); f.gap = min(max(p["paragraphSpacing"].number ?? 0, 0), 10_000)
    f.align = [0, 2, 1, 3, 0][min(max(p["alignment"].int ?? 0, 0), 4)]; f.letters = min(max(v["MSAttributedStringTextTransformAttribute"].int ?? 0, 0), 2)
    f.decoration = (v["underlineStyle"].int ?? 0) > 0 ? 1 : (v["strikethroughStyle"].int ?? 0) > 0 ? 2 : 0; return f }

  private func words(_ v: SketchValue) -> SketchWords {
    var w = SketchWords(); let a = v["attributedString"], raw = a["string"].text ?? "", base = v["style"]["textStyle"]; w.size = [1, 2, 0][min(max(v["textBehaviour"].int ?? 0, 0), 2)]; w.alignV = min(max(base["verticalAlignment"].int ?? 0, 0), 2)
    let (text, at) = Self.even(raw); w.text = text; let n = at.last ?? 0, own = a["attributes"].list
    // Stretches are counted in the units that text has on the Mac, where some signs count as two.
    for r in own.prefix(100_000) { let from = min(max(r["location"].int ?? 0, 0), at.count - 1), to = min(max(from + max(r["length"].int ?? 0, 0), from), at.count - 1); if at[to] > at[from] || own.count == 1 { w.runs.append((at[from]..<max(at[to], at[from]), face(r["attributes"]))) } }
    if w.runs.isEmpty { w.runs = [(0..<n, face(base["encodedAttributes"]))] }; let f = w.runs[0].face
    design.lose(.alignments, w.runs.filter { $0.face.align != f.align }.count); return w }
  /// Text with one kind of line break, and for every unit of the text before the number of signs in front of it.
  static func even(_ s: String) -> (String, [Int]) {
    var out = String.UnicodeScalarView(), at: [Int] = [], n = 0, was: Unicode.Scalar = " "
    for c in s.unicodeScalars { at.append(n); if c.value > 0xffff { at.append(n) }; defer { was = c }
      if c == "\0" || c == "\n" && was == "\r" { continue }; out.append(c.properties.generalCategory == .lineSeparator || c.properties.generalCategory == .paragraphSeparator || c == "\r" || c == "\u{b}" || c == "\u{c}" || c == "\u{85}" ? "\n" : c); n += 1 }
    at.append(n); return (String(out), at) }

  // MARK: Instances, files, guides
  private func change(_ v: SketchValue) -> SketchChange? {
    guard let name = v["overrideName"].text, name.count < 4000, let cut = name.lastIndex(of: "_") else { design.lose(.overrides); return nil }
    let way = name[..<cut].split(separator: "/").map(String.init), value = v["value"]; guard !way.isEmpty else { design.lose(.overrides); return nil }
    switch name[name.index(after: cut)...] {
    case "stringValue": guard let t = value.text else { break }; return SketchChange(way: way, kind: .words(Self.even(t).0))
    case "symbolID": guard let t = value.text else { break }; return SketchChange(way: way, kind: .symbol(t))
    case "image": let p = picture(value); if p.isEmpty { design.lose(.pictures); return nil }; return SketchChange(way: way, kind: .picture(p))
    case "layerStyle": guard let t = value.text else { break }; return SketchChange(way: way, kind: .look(t))
    case "textStyle": guard let t = value.text else { break }; return SketchChange(way: way, kind: .face(t))
    default: break }
    design.lose(.overrides); return nil }

  private func exports(_ v: SketchValue) -> [ExportSpec] {
    v["exportFormats"].list.prefix(100).compactMap { f in
      guard let kind = ["png": ExportSpec.Format.png, "jpg": .jpg, "svg": .svg, "pdf": .pdf][f["fileFormat"].text ?? ""] else { design.lose(.formats); return nil }
      let long = f["absoluteSize"].number ?? 0, scale = f["scale"].number ?? 1, size: ExportSpec.Size = f["visibleScaleType"].int == 1 && long > 0 ? .width(long) : f["visibleScaleType"].int == 2 && long > 0 ? .height(long) : .times(scale > 0 ? min(scale, 100) : 1)
      return ExportSpec(kind, size, suffix: String((f["name"].text ?? "").prefix(200))) } }

  private func guides(_ v: SketchValue, _ l: SketchLayer) {
    let g = v["layout"]; if g["isEnabled"].on == true {
      if g["drawVertical"].on ?? true, let n = g["numberOfColumns"].int, (1...1000).contains(n), let w = g["columnWidth"].number, w > 0 { var q = LayoutGrid(.columns); q.fit = .start; q.count = n; q.size = w; q.gutter = max(g["gutterWidth"].number ?? 0, 0); q.offset = (g["horizontalOffset"].number ?? 0) + (g["guttersOutside"].on == true ? q.gutter / 2 : 0); l.grids.append(q) }
      if g["drawHorizontal"].on == true { design.lose(.guides) } }
    let q = v["grid"]; if q["isEnabled"].on == true, let s = q["gridSize"].number, s >= 1 { var x = LayoutGrid(.squares); x.size = s; l.grids.append(x) }
    for (k, upright) in [("horizontalRulerData", true), ("verticalRulerData", false)] { for x in v[k]["guides"].list.prefix(500) { if let x = x.number { l.guides.append(Guide(upright: upright, at: x)) } } } }
}
