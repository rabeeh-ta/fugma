import Foundation
import CoreGraphics

/// Scaling: a layer and everything in it grows by one factor, with its text, strokes, corners, effects and gaps.
/// Lengths are multiplied where the records have them, so text keeps its lines and nothing has to be laid out again.
extension Scene {
  /// Why a layer can't be scaled, or nil.
  public func unscalable(_ n: Node) -> Refusal? {
    if let o = obstacle(n) { return o }
    if ["SECTION", "CANVAS"].contains(n.p.type ?? "") { return Refusal(message: "Sections can't be scaled") }
    return nil }
  /// How many records a layer and everything in it have.
  public func family(size i: Int) -> Int { family(i).count }
  /// Scales layers about a point of the page. The layers are read anew, so the ones to select afterwards come back.
  public func scale(_ nodes: [Node], by k: CGFloat, about c: CGPoint) throws -> (Step, [Node]) {
    let l = tops(nodes); guard !l.isEmpty else { throw Refusal(message: "Select the layers to scale") }
    guard k.isFinite, k > 0.0001, k < 10_000 else { throw Refusal(message: "That is too small or too large") }
    for n in l { if let o = unscalable(n) { throw o }; if holdsMain(n.index) { throw Refusal(message: "Main components can't be scaled yet. Scale a copy instead") } }
    var made: [Node] = []
    let s = try step { s in
      var parents: [Node] = []; for n in l { if let p = n.parent, !parents.contains(where: { $0 === p }) { parents.append(p) } }
      watch(parents, s); var g = Growth(self, k, s)
      for n in l {
        for d in 0...1 where n.fills(d) { try flowEdit(n, .size(d, .fixed), s, reflow(s)) }     // it has a size of its own from now on
        let at = c.applying((n.parent?.toPage ?? .identity).inverted()); var t = n.p.transform ?? .identity; t.tx = at.x + (t.tx - at.x) * k; t.ty = at.y + (t.ty - at.y) * k
        for i in family(n.index) {
          if try load(i).stack == 3 { throw Refusal(message: "Frames that arrange their layers in a grid can't be scaled yet") }
          note(i, s); var ch = try g.lengths(fields("NodeChange", doc.bytes(i))); if i == n.index { ch["transform"] = matrix(t) }
          doc.edits[i] = try rewrite("NodeChange", doc.bytes(i), ch); cache[i] = nil; tables[i] = nil; reshaped[i] = nil }
      }
      for p in parents { note(list: p, s); let new = try l.filter { $0.parent === p }.map { try layer($0.index) }; arrange(p, adding: new); made += new; p.dirty() }
      try refit(parents, s)
    }
    return (s, made)
  }

  /// Multiplies the lengths in records. Outlines used more than once are made only once.
  private struct Growth {
    let s: Scene, k: CGFloat, step: Step; var outlines: [Int: Int] = [:]; private let drops: Set<Int>
    init(_ s: Scene, _ k: CGFloat, _ p: Step) { self.s = s; self.k = k; step = p
      let e = s.doc.schema.index["VariableField"].map { s.doc.schema.defs[$0].fields } ?? []
      drops = Set(e.filter { f in ["CORNER_RADIUS", "PARAGRAPH_SPACING", "PARAGRAPH_INDENT", "STROKE_WEIGHT", "WIDTH", "HEIGHT", "FONT_SIZE", "LETTER_SPACING", "LINE_HEIGHT"].contains(f.name) || f.name.hasSuffix("_CORNER_RADIUS") || ["STACK_", "BORDER_", "MIN_", "MAX_"].contains { f.name.hasPrefix($0) } }.map(\.id)) }
    static let plain: Set<String> = ["fontSize", "paragraphIndent", "paragraphSpacing", "listSpacing", "strokeWeight", "cornerRadius", "rectangleTopLeftCornerRadius", "rectangleTopRightCornerRadius", "rectangleBottomLeftCornerRadius", "rectangleBottomRightCornerRadius",
      "borderTopWeight", "borderBottomWeight", "borderLeftWeight", "borderRightWeight", "stackSpacing", "stackPadding", "stackHorizontalPadding", "stackVerticalPadding", "stackPaddingRight", "stackPaddingBottom", "stackCounterSpacing",
      "stackChildMarginTop", "stackChildMarginRight", "stackChildMarginBottom", "stackChildMarginLeft"]
    /// Values with a unit. Only pixels grow; the others are parts of the font size.
    static let measured: Set<String> = ["lineHeight", "letterSpacing", "strokeCapSize", "textUnderlineOffset", "textDecorationThickness"]

    private func float(_ d: Data) throws -> Data { encoded(try s.read(d) { try $0.float() } * k) }
    private func point(_ d: Data) throws -> Data { let p = try s.read(d) { try $0.point() }; return encoded(p.x * k, p.y * k) }
    private func floats(_ d: Data) throws -> Data { encoded(list: try s.read(d) { try $0.list { try $0.float() } }.map { encoded($0 * k) }) }
    private func rect(_ d: Data) throws -> Data { try s.read(d) { r in encoded(try r.float() * k, try r.float() * k, try r.float() * k, try r.float() * k) } }
    /// Every message of a list with the named fields changed.
    private func each(_ type: String, _ list: Data, _ f: (String, Data) throws -> Data?) throws -> Data {
      encoded(list: try s.items(type, list).map { d in var ch: [String: Data?] = [:]; for (n, v) in try s.fields(type, d) { if let x = try f(n, v) { ch[n] = x } }; return ch.isEmpty ? d : try s.rewrite(type, d, ch) }) }

    /// What changes in a layer, or in an entry about one.
    mutating func lengths(_ f: [String: Data]) throws -> [String: Data?] {
      var f = f, ch: [String: Data?] = [:]
      // Shared styles hold sizes of their own, so the layer takes over what it had from them.
      if f["styleIdForText"] != nil { let own = try s.settled(f); for (n, v) in own where f[n] != v { f[n] = v; ch[n] = v }; ch["styleIdForText"] = .some(nil) }
      for (n, v) in f { switch n {
        case _ where Self.plain.contains(n): ch[n] = try float(v)
        case _ where Self.measured.contains(n): let (x, u) = try s.read(v) { (try $0.float(), try $0.varuint()) }; if u == 1 { ch[n] = encoded(x * k) + encoded(u) }
        case "size": ch[n] = try point(v)
        case "minSize", "maxSize": if let x = try s.fields("OptionalVector", v)["value"] { ch[n] = try s.rewrite("OptionalVector", v, ["value": try point(x)]) }
        case "transform": var t = try s.read(v) { try $0.matrix() }; t.tx *= k; t.ty *= k; ch[n] = s.matrix(t)
        case "dashPattern": ch[n] = try floats(v)
        case "effects": ch["styleIdForEffect"] = .some(nil)
          ch[n] = encoded(list: try s.items("Effect", v).map { d in var c: [String: Data?] = [:]
            for (n, v) in try s.fields("Effect", d) { switch n { case "offset": c[n] = try point(v); case "radius", "spread", "startRadius", "bevelSize": c[n] = try float(v); case "radiusVar", "spreadVar", "xVar", "yVar", "startRadiusVar": c[n] = .some(nil); default: break } }
            return try s.rewrite("Effect", d, c) })
        case "layoutGrids": ch["styleIdForGrid"] = .some(nil)
          ch[n] = encoded(list: try s.items("LayoutGrid", v).map { d in var c: [String: Data?] = [:]
            for (n, v) in try s.fields("LayoutGrid", d) { switch n { case "offset", "sectionSize", "gutterSize": c[n] = try float(v); case "offsetVar", "sectionSizeVar", "gutterSizeVar": c[n] = .some(nil); default: break } }
            return try s.rewrite("LayoutGrid", d, c) })
        case "guides": ch[n] = try each("Guide", v) { $0 == "offset" ? try float($1) : nil }
        // Tiles and patterns have a size of their own; other pictures follow the layer.
        case "fillPaints", "strokePaints": let l = try s.items("Paint", v), new = try l.map { d in let p = try s.read(d) { try s.paint(&$0) }; return p.type == 5 && p.scaleMode == 3 || p.type == 8 ? try s.rewrite("Paint", d, ["scale": encoded(p.scale * k)]) : d }
          if new != l { ch[n] = encoded(list: new); ch[n == "fillPaints" ? "styleIdForFill" : "styleIdForStrokeFill"] = .some(nil) }
        case "fillGeometry", "strokeGeometry": ch[n] = try outlines(v)
        case "textData": let t = try s.fields("TextData", v); var c: [String: Data?] = [:]
          if let o = t["styleOverrideTable"] { c["styleOverrideTable"] = try table(o) }; if let h = t["minContentHeight"] { c["minContentHeight"] = try float(h) }; if !c.isEmpty { ch[n] = try s.rewrite("TextData", v, c) }
        case "derivedTextData": ch[n] = try s.rewrite("DerivedTextData", v, letters(s.fields("DerivedTextData", v)))
        case "vectorData": if let o = try s.fields("VectorData", v)["styleOverrideTable"] { ch[n] = try s.rewrite("VectorData", v, ["styleOverrideTable": try table(o)]) }
        case "variableConsumptionMap", "parameterConsumptionMap": let all = try s.items("VariableDataMapEntry", s.fields("VariableDataMap", v)["entries"])
          let stay = try all.filter { try s.fields("VariableDataMapEntry", $0)["variableField"].map { !drops.contains(try s.read($0) { try $0.varuint() }) } ?? true }
          if stay.count != all.count { ch[n] = .some(stay.isEmpty ? nil : try s.rewrite("VariableDataMap", v, ["entries": encoded(list: stay)])) }
        // A copy keeps its changes in the component's measure, and what was worked out from them in its own.
        case "symbolData": let old = try s.fields("SymbolData", v)["uniformScaleFactor"].map { try s.read($0) { try $0.float() } } ?? 1; ch[n] = try s.rewrite("SymbolData", v, ["uniformScaleFactor": encoded(old * k)])
        case "derivedSymbolData": ch[n] = try table(v)
        default: break } }
      return ch.filter { $0.value == nil ? f[$0.key] != nil : true }
    }
    private mutating func table(_ d: Data) throws -> Data { var out: [Data] = []; for e in try s.items("NodeChange", d) { let ch = try lengths(s.fields("NodeChange", e)); out.append(ch.isEmpty ? e : try s.rewrite("NodeChange", e, ch)) }; return encoded(list: out) }
    private mutating func outlines(_ d: Data) throws -> Data {
      var out: [Data] = []
      for p in try s.items("Path", d) { guard let b = try s.fields("Path", p)["commandsBlob"].map({ try s.read($0) { try $0.varuint() } }) else { out.append(p); continue }
        if outlines[b] == nil { guard let g = s.outline(b, k, k) else { out.append(p); continue }; outlines[b] = s.addBlob(g, step) }
        out.append(try s.rewrite("Path", p, ["commandsBlob": encoded(outlines[b]!)])) }
      return encoded(list: out) }
    private func letters(_ f: [String: Data]) throws -> [String: Data?] {
      var ch: [String: Data?] = [:]
      for (n, v) in f { switch n {
        case "layoutSize": ch[n] = try point(v)
        case "truncatedHeight", "minContentHeight": ch[n] = try float(v)
        case "baselines": ch[n] = try each("Baseline", v) { n, v in n == "position" ? try point(v) : ["width", "lineY", "lineHeight", "lineAscent", "ignoreLeadingTrim"].contains(n) ? try float(v) : nil }
        case "glyphs": ch[n] = try each("Glyph", v) { n, v in n == "position" ? try point(v) : n == "fontSize" ? try float(v) : nil }      // how far a letter reaches is a part of the font size
        case "decorations": ch[n] = try each("Decoration", v) { n, v in n == "rects" ? encoded(list: try s.read(v) { r in try r.list { r in encoded(try r.float() * k, try r.float() * k, try r.float() * k, try r.float() * k) } }) : nil }
        case "blockquotes": ch[n] = try each("Blockquote", v) { n, v in n == "verticalBar" || n == "quoteMarkBounds" ? try rect(v) : nil }
        case "hyperlinkBoxes": ch[n] = try each("HyperlinkBox", v) { n, v in n == "bounds" ? try rect(v) : nil }
        case "mentionBoxes": ch[n] = try each("MentionBox", v) { n, v in n == "bounds" ? try rect(v) : nil }
        case "checklistMarkers": ch[n] = try each("ChecklistMarker", v) { n, v in n == "bounds" ? try rect(v) : nil }
        case "logicalIndexToCharacterOffsetMap": ch[n] = try floats(v)
        default: break } }
      return ch }
  }
}
