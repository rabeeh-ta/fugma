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
    for n in l { if let o = unscalable(n) { throw o }; if holdsMain(n.index) { throw Refusal(message: "Main components can't be scaled yet. Scale an instance instead") } }
    var made: [Node] = []
    let s = try step { s in
      var parents: [Node] = []; for n in l { if let p = n.parent, !parents.contains(where: { $0 === p }) { parents.append(p) } }
      watch(parents, s); let g = Growth(self, k, s)
      for n in l {
        for d in 0...1 where n.fills(d) { try flowEdit(n, .size(d, .fixed), s, reflow(s)) }     // it has a size of its own from now on
        let at = c.applying((n.parent?.toPage ?? .identity).inverted()); var t = n.p.transform ?? .identity; t.tx = at.x + (t.tx - at.x) * k; t.ty = at.y + (t.ty - at.y) * k
        // Records don't depend on each other, so several cores work on them. What comes out is put in place here.
        let all = family(n.index), move = matrix(t); var out = [Result<Data, Error>?](repeating: nil, count: all.count); let part = all.count < 24 ? all.count : 8, stack = (try? fieldID("NodeChange", "stackMode")) ?? -1
        out.withUnsafeMutableBufferPointer { b in nonisolated(unsafe) let b = b
          func work(_ i: Int) { b[i] = Result { let d = doc.bytes(all[i]); if try number(stack, in: d) == 3 { throw Refusal(message: "Frames that arrange their layers in a grid can't be scaled yet") }
            var ch = try g.lengths(fields("NodeChange", d)); if i == 0 { ch["transform"] = move }; return try rewrite("NodeChange", d, ch) } }
          if part == all.count { for i in 0..<all.count { work(i) } } else { DispatchQueue.concurrentPerform(iterations: (all.count + part - 1) / part) { c in autoreleasepool { for i in c * part..<min(all.count, (c + 1) * part) { work(i) } } } } }
        for (i, d) in zip(all, out) { let d = try d!.get(); note(i, s); doc.edits[i] = d; cache[i] = nil; tables[i] = nil; reshaped[i] = nil }
      }
      for p in parents { note(list: p, s); let new = try l.filter { $0.parent === p }.map { try layer($0.index) }; arrange(p, adding: new); made += new; p.dirty() }
      try refit(parents, s)
    }
    return (s, made)
  }

  /// The value of a field that holds a whole number, or nil if it isn't there.
  private func number(_ id: Int, in d: Data) throws -> Int? {
    let plan = doc.schema.plan, def = doc.schema.index["NodeChange"]!
    return try read(d) { r in while true { let k = try r.varuint(); if k == 0 { return nil }; if k == id { return try r.varuint() }; try r.skip(plan, plan.op(def, k)) } } }

  /// Multiplies the lengths in records. Outlines used more than once are made only once. Used by several threads at a time.
  private final class Growth: @unchecked Sendable {
    let s: Scene, k: CGFloat, step: Step; private var outlines: [Int: Int] = [:]; private let lock = NSLock(), drops: Set<Int>, says: [Int: String]
    init(_ s: Scene, _ k: CGFloat, _ p: Step) { self.s = s; self.k = k; step = p
      let e = s.doc.schema.index["VariableField"].map { s.doc.schema.defs[$0].fields } ?? []
      drops = Set(e.filter { f in ["CORNER_RADIUS", "PARAGRAPH_SPACING", "PARAGRAPH_INDENT", "STROKE_WEIGHT", "WIDTH", "HEIGHT", "FONT_SIZE", "LETTER_SPACING", "LINE_HEIGHT"].contains(f.name) || f.name.hasSuffix("_CORNER_RADIUS") || ["STACK_", "BORDER_", "MIN_", "MAX_"].contains { f.name.hasPrefix($0) } }.map(\.id))
      says = Dictionary(e.filter { [drops] in drops.contains($0.id) }.map { ($0.id, Self.field($0.name)) }, uniquingKeysWith: { a, _ in a }) }
    /// The field of a layer that a variable decides: "STACK_SPACING" is stackSpacing.
    private static func field(_ v: String) -> String {
      if let f = ["WIDTH": "size", "HEIGHT": "size", "MIN_WIDTH": "minSize", "MIN_HEIGHT": "minSize", "MAX_WIDTH": "maxSize", "MAX_HEIGHT": "maxSize", "STACK_PADDING_LEFT": "stackHorizontalPadding", "STACK_PADDING_TOP": "stackVerticalPadding"][v] { return f }
      let w = v.split(separator: "_").map { $0.lowercased() }; return (w.first ?? "") + w.dropFirst().map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined() }
    static let plain: Set<String> = ["fontSize", "paragraphIndent", "paragraphSpacing", "listSpacing", "strokeWeight", "cornerRadius", "rectangleTopLeftCornerRadius", "rectangleTopRightCornerRadius", "rectangleBottomLeftCornerRadius", "rectangleBottomRightCornerRadius",
      "borderTopWeight", "borderBottomWeight", "borderLeftWeight", "borderRightWeight", "stackSpacing", "stackPadding", "stackHorizontalPadding", "stackVerticalPadding", "stackPaddingRight", "stackPaddingBottom", "stackCounterSpacing", "gridRowGap", "gridColumnGap",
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

    /// A plain length, or one with a unit, after scaling. nil for anything else, and for parts of the font size.
    private func length(_ n: String, _ v: Data) throws -> Data? {
      if Self.plain.contains(n) { return try float(v) }; guard Self.measured.contains(n) else { return nil }
      let (x, u) = try s.read(v) { (try $0.float(), try $0.varuint()) }; return u == 1 ? encoded(x * k) + encoded(u) : nil }
    private static let effect = ["offset": ["xVar", "yVar"], "radius": ["radiusVar"], "spread": ["spreadVar"], "startRadius": ["startRadiusVar"], "bevelSize": [], "noiseSize": [], "refractionRadius": []]
    private static let grid = ["offset": ["offsetVar"], "sectionSize": ["sectionSizeVar"], "gutterSize": ["gutterSizeVar"]]
    /// A list of effects or grids with its lengths scaled, each without the variable that decided it. nil when every length stays the same, as nothing does.
    private func scaled(_ type: String, _ list: Data, _ lengths: [String: [String]]) throws -> Data? {
      var hit = false
      let l = try s.items(type, list).map { d in var c: [String: Data?] = [:]
        for (n, v) in try s.fields(type, d) { guard let vars = lengths[n] else { continue }; let x = type == "Effect" && (n == "offset" || n == "noiseSize") ? try point(v) : try float(v); if x != v { c[n] = x; for q in vars { c[q] = .some(nil) } } }
        if c.isEmpty { return d }; hit = true; return try s.rewrite(type, d, c) }
      return hit ? encoded(list: l) : nil }
    /// The same for a list that a shared style may decide. The link stays when nothing in the style changes either.
    private func scaled(_ n: String, _ v: Data, _ style: String, _ type: String, _ lengths: [String: [String]], _ f: [String: Data], _ ch: inout [String: Data?]) throws {
      let new = try scaled(type, v, lengths); if let new { ch[n] = new }
      if new == nil, let g = try f[style].flatMap({ try s.read($0) { try self.s.style(&$0) } }), let i = s.byGUID[g], let own = try s.fields("NodeChange", s.doc.bytes(i))[n], try scaled(type, own, lengths) == nil { return }
      if new != nil || f[style] != nil { ch[style] = .some(nil) } }

    /// What changes in a layer, or in an entry about one. A link to a style or a variable goes only where the value it gave is another one now.
    func lengths(_ f: [String: Data]) throws -> [String: Data?] {
      guard k != 1 else { return [:] }
      var f = f, ch: [String: Data?] = [:]
      // Shared styles hold sizes of their own, so the layer takes over what it had from them.
      if f["styleIdForText"] != nil { let own = try s.settled(f); if try own.contains(where: { n, v in try length(n, v).map { $0 != v } ?? false }) { for (n, v) in own where f[n] != v { f[n] = v; ch[n] = v }; ch["styleIdForText"] = .some(nil) } }
      for (n, v) in f { switch n {
        case _ where Self.plain.contains(n) || Self.measured.contains(n): if let x = try length(n, v) { ch[n] = x }
        case "size": ch[n] = try point(v)
        case "minSize", "maxSize": if let x = try s.fields("OptionalVector", v)["value"] { ch[n] = try s.rewrite("OptionalVector", v, ["value": try point(x)]) }
        case "transform": var t = try s.read(v) { try $0.matrix() }; t.tx *= k; t.ty *= k; ch[n] = s.matrix(t)
        case "dashPattern": ch[n] = try floats(v)
        case "effects": try scaled(n, v, "styleIdForEffect", "Effect", Self.effect, f, &ch)
        case "layoutGrids": try scaled(n, v, "styleIdForGrid", "LayoutGrid", Self.grid, f, &ch)
        case "guides": ch[n] = try each("Guide", v) { $0 == "offset" ? try float($1) : nil }
        // Tiles and patterns have a size of their own; other pictures follow the layer.
        case "fillPaints", "strokePaints": let l = try s.items("Paint", v), new = try l.map { d in let p = try s.fields("Paint", d); func code(_ k: String) throws -> Int { try p[k].map { try s.read($0) { try $0.varuint() } } ?? 0 }; let type = try code("type")
            return try (type == 5 || type == 7) && code("imageScaleMode") == 3 || type == 8 ? try s.rewrite("Paint", d, ["scale": encoded((try p["scale"].map { try s.read($0) { try $0.float() } } ?? Paint().scale) * k)]) : d }
          if new != l { ch[n] = encoded(list: new); ch[n == "fillPaints" ? "styleIdForFill" : "styleIdForStrokeFill"] = .some(nil) }
        case "fillGeometry", "strokeGeometry": ch[n] = try outlines(v)
        case "textData": let t = try s.fields("TextData", v); var c: [String: Data?] = [:]
          if let o = t["styleOverrideTable"] { c["styleOverrideTable"] = try table(o) }; if let h = t["minContentHeight"] { c["minContentHeight"] = try float(h) }; if !c.isEmpty { ch[n] = try s.rewrite("TextData", v, c) }
        case "derivedTextData": ch[n] = try s.rewrite("DerivedTextData", v, letters(s.fields("DerivedTextData", v)))
        case "vectorData": if let o = try s.fields("VectorData", v)["styleOverrideTable"] { ch[n] = try s.rewrite("VectorData", v, ["styleOverrideTable": try table(o)]) }
        // A copy keeps its changes in the component's measure, and what was worked out from them in its own.
        case "symbolData": let old = try s.fields("SymbolData", v)["uniformScaleFactor"].map { try s.read($0) { try $0.float() } } ?? 1; ch[n] = try s.rewrite("SymbolData", v, ["uniformScaleFactor": encoded(old * k)])
        case "derivedSymbolData": ch[n] = try table(v)
        default: break } }
      for n in ["variableConsumptionMap", "parameterConsumptionMap"] { guard let v = f[n] else { continue }
        let all = try s.items("VariableDataMapEntry", s.fields("VariableDataMap", v)["entries"])
        // Where an entry doesn't say the value itself, it may have been a length, so the link goes.
        func stays(_ id: Int) -> Bool { guard drops.contains(id) else { return true }; guard let q = says[id], let was = f[q] else { return false }; guard let new = ch[q] else { return true }; return new == was }
        let stay = try all.filter { try s.fields("VariableDataMapEntry", $0)["variableField"].map { stays(try s.read($0) { try $0.varuint() }) } ?? true }
        if stay.count != all.count { ch[n] = .some(stay.isEmpty ? nil : try s.rewrite("VariableDataMap", v, ["entries": encoded(list: stay)])) } }
      return ch.filter { $0.value == nil ? f[$0.key] != nil : true }
    }
    private func table(_ d: Data) throws -> Data { var out: [Data] = []; for e in try s.items("NodeChange", d) { let ch = try lengths(s.fields("NodeChange", e)); out.append(ch.isEmpty ? e : try s.rewrite("NodeChange", e, ch)) }; return encoded(list: out) }
    private func outlines(_ d: Data) throws -> Data {
      var out: [Data] = []
      for p in try s.items("Path", d) { guard let b = try s.fields("Path", p)["commandsBlob"].map({ try s.read($0) { try $0.varuint() } }) else { out.append(p); continue }
        guard let new = outline(b) else { out.append(p); continue }; out.append(try s.rewrite("Path", p, ["commandsBlob": encoded(new)])) }
      return encoded(list: out) }
    private func outline(_ b: Int) -> Int? {
      lock.lock(); let known = outlines[b]; lock.unlock(); if let known { return known }; guard let g = s.outline(b, k, k) else { return nil }
      lock.lock(); defer { lock.unlock() }; if let n = outlines[b] { return n }; let n = s.addBlob(g, step); outlines[b] = n; return n }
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
