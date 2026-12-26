import Foundation
import CoreGraphics

/// How one stretch of text looks.
public struct TextStyle: Equatable {
  public struct Axis: Hashable { public var tag: Int, value: CGFloat; public init(tag: Int, value: CGFloat) { self.tag = tag; self.value = value } }
  /// 0: times the font size. 1: pixels. 2: per cent, of the font's own line height or of the font size.
  public struct Measure: Equatable { public var value: CGFloat, units: Int; public init(_ v: CGFloat, _ u: Int) { value = v; units = u } }
  public var family = "Inter", style = "Regular", postscript = "", size: CGFloat = 12
  public var line = Measure(100, 2), spacing = Measure(0, 2), textCase = 0, decoration = 0
  /// 0: on the line, 1: subscript, 2: superscript.
  public var position = 0
  public var features: [String: Int] = [:], variations: [Axis] = []
  /// Red, green, blue and opacity, for text with a colour of its own. nil means the layer's.
  public var color: [CGFloat]?
  /// The line under the letters, when it isn't the usual one.
  public var under = Underline()
  /// Where the lines of a paragraph end. 0: where a word no longer fits, 1: so that all are about as long, 2: no word alone on the last one.
  public var wrap = 0
  /// A link, as it is written in the file.
  var link: Data?
  public init() {}
  public var fontName: String { family + " " + style }
  public var missing: Bool { !Fonts.has(family, style) }
}

/// The text of one layer. Positions count Unicode scalars, as the format does.
public struct TextModel {
  public var chars: [Unicode.Scalar] = [], ids: [Int] = []
  public var base = TextStyle(), styles: [Int: TextStyle] = [:]
  /// Style 0 is the layer's own. The others are kept as written, so fields Tern does not know survive.
  public internal(set) var raw: [Int: Data] = [:]
  /// Layer fields to write along with the text, and variables that no longer decide a field.
  var layer: [String: Data?] = [:], unlinked = Set<String>(), fresh = Set<Int>()
  /// The layer follows a shared text style, with these values. Its paints, as written in the file.
  var sharesStyle = false, shared: [String: Data] = [:], sharedID: Data?, paints: Data?
  public init() {}
  public var alignH = 0, alignV = 0, autoSize = 0, box = CGSize.zero, paragraphGap: CGFloat = 0, indent: CGFloat = 0, maxLines = 0, truncates = false
  /// Opening quotation marks, and bullets and numbers, stand outside the box.
  public internal(set) var hangsMarks = false, hangsList = false
  /// One for every paragraph.
  public internal(set) var paras = [TextParagraph()]
  func para(_ i: Int) -> TextParagraph { paras.indices.contains(i) ? paras[i] : TextParagraph() }
  /// Quoted lines and checklists, and ways of trimming the line height, which can't be laid out here yet.
  public var hasLists = false, trims = false
  /// Why this text can only be viewed, or nil.
  public var untouchable: String? { hasLists ? "Text with quotes or checklists can't be edited yet" : trims ? "Text with trimmed line spacing can't be edited yet" : nil }
  /// The box starts at the top of the capitals and ends at the last baseline. Distance between list items, if it differs from other paragraphs.
  var snug = false, listGap: CGFloat?
  public var text: String { get { var s = String.UnicodeScalarView(); s.append(contentsOf: chars); return String(s) } }
  public func style(_ id: Int) -> TextStyle { styles[id] ?? base }
  public func style(at i: Int) -> TextStyle { ids.indices.contains(i) ? style(ids[i]) : ids.last.map { style($0) } ?? base }
  /// Styles used by at least one character, or the layer's own when there is no text.
  public var used: [TextStyle] { var out: [TextStyle] = []; for id in Set(ids).sorted() { let s = style(id); if !out.contains(s) { out.append(s) } }; return out.isEmpty ? [base] : out }
  public var missingFonts: [String] { var out: [String] = []; for s in used where s.missing && !out.contains(s.fontName) { out.append(s.fontName) }; return out }

  public mutating func replace(_ r: Range<Int>, with t: String, style id: Int) {
    let new = t.unicodeScalars.filter { $0 != "\0" && $0 != "\r" }
    let a = paragraph(at: r.lowerBound), b = paragraph(at: r.upperBound), breaks = new.reduce(0) { $0 + ($1 == "\n" ? 1 : 0) }
    if breaks > 0 || b > a { let p = paras[a]; paras.replaceSubrange(a...b, with: [p] + Array(repeating: p.next, count: breaks)); number() }
    chars.replaceSubrange(r, with: new); ids.replaceSubrange(r, with: repeatElement(id, count: new.count))
  }
  /// Other words for all of it. Letters at the start and at the end that stay the same keep their look and their paragraphs. What comes between them looks like the letters it replaces, or like the one before it.
  public mutating func say(_ t: String) {
    let new = t.unicodeScalars.filter { $0 != "\0" && $0 != "\r" }.map { $0 }, most = min(new.count, chars.count); var a = 0, b = 0
    while a < most, new[a] == chars[a] { a += 1 }; while b < most - a, new[new.count - 1 - b] == chars[chars.count - 1 - b] { b += 1 }
    var s = String.UnicodeScalarView(); s.append(contentsOf: new[a..<(new.count - b)]); let end = chars.count - b
    replace(a..<end, with: String(s), style: ids.indices.contains(a) && end > a ? ids[a] : a > 0 ? ids[a - 1] : ids.first ?? 0) }
}

extension Scene {
  /// Text fields that a shared text style decides for the layers using it.
  static let textFields = ["fontName", "fontSize", "lineHeight", "letterSpacing", "textCase", "textDecoration", "toggledOnOTFeatures", "toggledOffOTFeatures", "fontVariations", "paragraphSpacing", "paragraphIndent", "listSpacing", "hangingPunctuation", "hangingList", "leadingTrim", "fontVersion",
    "fontVariantCommonLigatures", "fontVariantContextualLigatures", "fontVariantDiscretionaryLigatures", "fontVariantHistoricalLigatures", "fontVariantOrdinal", "fontVariantSlashedZero", "fontVariantNumericFigure", "fontVariantNumericSpacing", "fontVariantNumericFraction", "fontVariantCaps", "fontVariantPosition", "textWrapStyle"]
  /// Fields of a text or a stretch of it that a shared text style never decides.
  static let ownWords: Set<String> = ["hyperlink", "textDecorationStyle", "textDecorationThickness", "textUnderlineOffset", "textDecorationSkipInk", "textDecorationFillPaints"]
  /// Fields that a style leaves out when they are as usual. What a layer still has stored for them is from before it wore the style, and doesn't count.
  static let usual: Set<String> = ["leadingTrim", "textCase", "textDecoration"]
  /// The text fields in force for a layer or an override: those of its shared style when it has one, else its own.
  func settled(_ f: [String: Data]) throws -> [String: Data] {
    var own = f.filter { Self.textFields.contains($0.key) }
    if let s = f["styleIdForText"], let g = try read(s, { try self.style(&$0) }), let i = byGUID[g], !isGone(i) {
      for k in Self.usual { own[k] = nil }
      for (k, v) in try shelf?.look(i, self) ?? fields("NodeChange", doc.bytes(i)) where Self.textFields.contains(k) { own[k] = v }
      // Some entries go over their style: what they say themselves counts.
      if f["isOverrideOverTextStyle"] == Data([1]) { for (k, v) in f where Self.textFields.contains(k) { own[k] = v }
        // Bold or slanted letters that don't name their face get the one that goes with the style.
        let e = emphasis(f); if !e.isPlain, f["fontName"] == nil, let n = try emphasized(e, over: own)["fontName"], let n { own["fontName"] = n; own["fontVariations"] = nil } } }
    return own
  }
  func apply(_ f: [String: Data], to s: inout TextStyle) throws {
    func number(_ k: String) throws -> TextStyle.Measure? { try f[k].map { try read($0) { r in TextStyle.Measure(try r.float(), try r.varuint()) } } }
    func code(_ k: String) throws -> Int? { try f[k].map { try read($0) { try $0.varuint() } } }
    if let d = f["fontName"] { (s.family, s.style, s.postscript) = try read(d) { r in (try r.string(), try r.string(), try r.string()) } }
    if let d = f["fontSize"] { s.size = try read(d) { try $0.float() } }
    if let m = try number("lineHeight") { s.line = m }; if let m = try number("letterSpacing") { s.spacing = m }
    if let v = try code("textCase") { s.textCase = v; s.features["smcp"] = v == 4 || v == 5 ? 1 : nil; s.features["c2sc"] = v == 5 ? 1 : nil }
    if let v = try code("textDecoration") { s.decoration = v }
    if let d = f["hyperlink"] { s.link = d == Data([0]) ? nil : d }
    if let v = try code("textWrapStyle") { s.wrap = min(v, 2) }; if let v = try code("textDecorationStyle") { s.under.kind = min(v, 2) }; if let d = f["textDecorationSkipInk"] { s.under.skips = d == Data([1]) }
    if let m = try number("textDecorationThickness") { s.under.thickness = m.units == 0 ? nil : m }; if let m = try number("textUnderlineOffset") { s.under.offset = m.units == 0 ? nil : m }
    if let d = f["textDecorationFillPaints"] { s.under.color = try color(["fillPaints": d]).flatMap { $0 == [0, 0, 0, 0] ? nil : $0 } }
    if let d = f["fontVariations"], let def = doc.schema.index["FontVariation"], doc.schema.defs[def].kind == .message {
      s.variations = try items("FontVariation", d).compactMap { let v = try fields("FontVariation", $0); guard let t = v["axisTag"], let x = v["value"] else { return nil }; return .init(tag: try read(t) { try $0.varuint() }, value: try read(x) { try $0.float() }) } }
    for (k, tag, off) in [("fontVariantCommonLigatures", "liga", 1), ("fontVariantContextualLigatures", "calt", 1), ("fontVariantDiscretionaryLigatures", "dlig", 0), ("fontVariantHistoricalLigatures", "hlig", 0), ("fontVariantOrdinal", "ordn", 0), ("fontVariantSlashedZero", "zero", 0)] {
      if let v = try code(k) { s.features[tag] = v == off ? nil : v } }
    for (k, tags) in [("fontVariantNumericFigure", ["", "lnum", "onum"]), ("fontVariantNumericSpacing", ["", "pnum", "tnum"]), ("fontVariantNumericFraction", ["", "frac", "afrc"])] {
      if let v = try code(k) { for t in tags.dropFirst() { s.features[t] = nil }; if v > 0, v < tags.count { s.features[tags[v]] = 1 } } }
    if let v = try code("fontVariantPosition") { s.position = min(v, 2) }
    if let v = try code("fontVariantCaps"), v > 0 { for t in [[], ["smcp"], ["smcp", "c2sc"], ["pcap"], ["pcap", "c2pc"], ["unic"], ["titl"]][min(v, 6)] { s.features[t] = 1 } }
    if let e = doc.schema.index["OpenTypeFeature"] { let names = Dictionary(doc.schema.defs[e].fields.map { ($0.id, $0.name.lowercased()) }, uniquingKeysWith: { a, _ in a })
      for (k, on) in [("toggledOnOTFeatures", 1), ("toggledOffOTFeatures", 0)] { if let d = f[k] {
        for (t, v) in s.features where v == on && !["liga", "calt", "smcp", "c2sc", "pnum", "tnum", "lnum", "onum", "frac"].contains(t) { s.features[t] = nil }     // figures have fields of their own, which this list says nothing about
        for id in try read(d, { try $0.list { try $0.varuint() } }) { if let n = names[id] { s.features[n] = on } } } } }
  }
  /// One colour to show for a list of paints: the first visible one.
  func color(_ f: [String: Data]) throws -> [CGFloat]? {
    let shared = try f["styleIdForFill"].flatMap { styled(try read($0) { try self.style(&$0) }) }
    guard let all = try shared ?? f["fillPaints"].map({ try read($0) { try $0.list { try self.paint(&$0) } } }) else { return nil }
    guard let p = all.first(where: \.visible) else { return [0, 0, 0, 0] }
    let c = p.type == 0 ? p.color : p.stops.first?.0 ?? [0.5, 0.5, 0.5, 1]; return [c[0], c[1], c[2], c[3] * p.opacity]
  }
  /// Everything needed to lay out and edit a text layer.
  public func textModel(_ i: Int) throws -> TextModel { try textModel(fields("NodeChange", doc.bytes(i))) }
  /// Without `colours` it can run on any thread while nothing changes, because looking up shared colours remembers them.
  func textModel(_ f: [String: Data], colours: Bool = true) throws -> TextModel {
    var m = TextModel(); let own = try settled(f)
    func code(_ k: String, _ d: [String: Data]) throws -> Int? { try d[k].map { try read($0) { try $0.varuint() } } }
    func float(_ k: String) throws -> CGFloat { try own[k].map { try read($0) { try $0.float() } } ?? 0 }
    try apply(own.merging(f.filter { Self.ownWords.contains($0.key) }) { a, _ in a }, to: &m.base)
    if let s = f["styleIdForText"], let g = try read(s, { try self.style(&$0) }), byGUID[g] != nil { m.sharesStyle = true; m.shared = own; m.sharedID = s }
    m.paints = f["fillPaints"]; m.base.color = colours ? try color(f) ?? [0, 0, 0, 1] : [0, 0, 0, 1]
    m.alignH = try code("textAlignHorizontal", f) ?? 0; m.alignV = try code("textAlignVertical", f) ?? 0; m.autoSize = try code("textAutoResize", f) ?? 0
    m.paragraphGap = try float("paragraphSpacing"); m.indent = try float("paragraphIndent"); let trim = try code("leadingTrim", own) ?? 0; m.snug = trim == 1; m.trims = trim > 1; m.hangsMarks = own["hangingPunctuation"] == Data([1]); m.hangsList = own["hangingList"] == Data([1]); if own["listSpacing"] != nil { m.listGap = try float("listSpacing") }
    m.truncates = (try code("textTruncation", f) ?? 0) == 1; m.maxLines = m.truncates ? try f["maxLines"].map { try read($0) { try $0.varint() } } ?? 0 : 0
    if let s = f["size"] { let p = try read(s) { try $0.point() }; m.box = CGSize(width: p.x, height: p.y) }
    let t = try fields("TextData", f["textData"] ?? Data([0]))
    m.chars = Array(try t["characters"].map { try read($0) { try $0.string() } }?.unicodeScalars ?? "".unicodeScalars)
    var ids = try t["characterStyleIDs"].map { try read($0) { try $0.list { try $0.varuint() } } } ?? []
    if ids.count > m.chars.count { ids.removeLast(ids.count - m.chars.count) }
    m.ids = ids + Array(repeating: 0, count: m.chars.count - ids.count)
    for d in try items("NodeChange", t["styleOverrideTable"]) {
      let o = try fields("NodeChange", d); guard let id = try code("styleID", o), id != 0 else { continue }
      var s = m.base; try apply(try settled(o).merging(o.filter { Self.ownWords.contains($0.key) }) { a, _ in a }, to: &s); s.color = colours ? try color(o) : nil; m.styles[id] = s; m.raw[id] = d }
    m.paras = try paragraphs(t["lines"], m.chars.reduce(1) { $0 + ($1 == "\n" ? 1 : 0) })
    m.hasLists = m.paras.contains { $0.kind > 2 }
    return m
  }
}
