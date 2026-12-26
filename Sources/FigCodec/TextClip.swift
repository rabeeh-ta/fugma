import Foundation
import CoreGraphics

/// Letters copied while a text is typed, with how they look and what their paragraphs are.
/// "Retain formatting, including bullets and text styles, when pasting between text nodes": Little Big Updates, August 2022.
public final class CopiedWords {
  public let text: String
  /// How the letters look, each as if it was written out for a stretch of its own, and which of them each letter has.
  let looks: [[String: Data]], at: [Int]
  let paras: [TextParagraph]
  /// Whole paragraphs, whose lists come along, or only a part of one.
  let whole: Bool
  private weak var scene: Scene?; private var parcels: [Parcel]?
  /// The keys of the library styles in each look. Taken along when packing, as this file may be closed later.
  private var keys: [[String: String]] = []
  init(_ t: String, _ l: [[String: Data]], _ at: [Int], _ p: [TextParagraph], whole w: Bool, _ s: Scene) { text = t; looks = l; self.at = at; paras = p; whole = w; scene = s }
  public func isFrom(_ s: Scene) -> Bool { scene === s }
  /// Makes them ready for another file. Call with the file they are from to yourself.
  public func pack(_ a: Archive) throws {
    guard parcels == nil else { return }; guard let s = scene else { throw Refusal(message: "That file is closed. Open it and copy again") }
    keys = looks.map { f in var o: [String: String] = [:]; for k in ["styleIdForText", "styleIdForFill"] { if let l = f[k], let q = (try? s.libraryKey(l)) ?? nil { o[k] = q } }; return o }
    parcels = try looks.map { f in try s.parcel(Scene.Copied(records: [(index: 0, bytes: s.rewrite("NodeChange", Data([0]), f.mapValues { .some($0) }), head: Scene.Head(guid: 1 << 32 | 1, parent: 0, order: "", type: 0, name: ""))], roots: []), a) } }
  /// The looks as file `s` writes them. Styles and variables it doesn't have become plain values, and links to layers of the other file go.
  func moved(to s: Scene, _ a: Archive) throws -> [[String: Data]] {
    if scene === s { return looks }; guard let parcels else { throw Refusal(message: "That file is closed. Open it and copy again") }
    return try parcels.indices.map { i in let was = looks[i], p = parcels[i]
      var f = try s.fields("NodeChange", s.unpacked(p, a)).filter { was[$0.key] != nil && !Scene.wordLinks.contains($0.key) }
      if let h = f["hyperlink"], case .layer? = s.goal(h) { f["hyperlink"] = nil }
      // A style from a library that this file uses as well is the same one here.
      for (k, q) in keys[i] { if let t = s.styleNamed(key: q) { f[k] = try s.link(t); if k == "styleIdForText" { for n in Scene.styleMarks { f[n] = was[n] } } } }
      return f } }
}

extension Scene {
  /// Text fields that belong to paragraphs or to the whole layer, never to letters.
  private static let ofParagraphs: Set<String> = ["paragraphSpacing", "paragraphIndent", "listSpacing", "hangingPunctuation", "hangingList", "leadingTrim", "textWrapStyle"]
  private static let letters = Set(textFields).subtracting(ofParagraphs)
  static let styleMarks = ["isOverrideOverTextStyle", "semanticWeight", "semanticItalic"]
  /// What only means something in the file it is from.
  static let wordLinks: Set<String> = Set(["styleIdForText", "styleIdForFill", "variableConsumptionMap", "parameterConsumptionMap"] + styleMarks)
  /// Fields of letters that say one thing together.
  private static let groups: [([String], (TextStyle, TextStyle) -> Bool)] = [(["fontName", "fontVersion"], { $0.family == $1.family && $0.style == $1.style }), (["fontVariations"], { $0.variations == $1.variations }), (["fontSize"], { $0.size == $1.size }), (["lineHeight"], { $0.line == $1.line }),
    (["letterSpacing", "textTracking"], { $0.spacing == $1.spacing }), (["textDecoration"], { $0.decoration == $1.decoration }), (["fontVariantPosition"], { $0.position == $1.position }),
    (["textCase", "toggledOnOTFeatures", "toggledOffOTFeatures", "fontVariantCommonLigatures", "fontVariantContextualLigatures", "fontVariantDiscretionaryLigatures", "fontVariantHistoricalLigatures", "fontVariantOrdinal", "fontVariantSlashedZero", "fontVariantNumericFigure", "fontVariantNumericSpacing", "fontVariantNumericFraction", "fontVariantCaps"], { $0.features == $1.features && $0.textCase == $1.textCase })]
  /// What a field says when a text doesn't have it.
  private static func usually(_ k: String) -> Data { ["fontVariantCommonLigatures", "fontVariantContextualLigatures"].contains(k) ? Data([1]) : ["lineHeight", "letterSpacing", "textDecorationThickness", "textUnderlineOffset"].contains(k) ? Data([0, 0]) : Data([0]) }
  func libraryKey(_ l: Data) throws -> String? { guard let a = try fields("StyleId", l)["assetRef"], let k = try fields("AssetRef", a)["key"] else { return nil }; return try read(k) { try $0.string() } }
  func styleNamed(key: String) -> SharedStyle? { _ = findStyles(); return styles.byKey[key].flatMap { style(at: $0) } }

  /// The fields of the layer a text is in, with everything typed or changed so far. A new text has no layer yet.
  private func layer(_ n: Node?, _ m: TextModel) throws -> [String: Data] {
    var f: [String: Data] = [:]
    if let n { f = try worded(n) } else { let s = m.base; f = ["fontName": encoded(text: s.family) + encoded(text: s.style) + encoded(text: ""), "fontSize": encoded(s.size), "lineHeight": encoded(s.line.value) + encoded(s.line.units), "letterSpacing": encoded(s.spacing.value) + encoded(s.spacing.units), "textTracking": encoded(s.spacing.units == 1 ? s.spacing.value / s.size : s.spacing.value / 100), "textDecorationSkipInk": Data([1])]     // as `createText` writes it
      let c = s.color ?? [0.1, 0.1, 0.1, 1]; f["fillPaints"] = encoded(list: [try rewrite("Paint", Data([0]), ["type": encoded(0), "color": encoded(c[0], c[1], c[2], 1), "opacity": encoded(c[3]), "visible": Data([1]), "blendMode": encoded(1)])]) }
    for (k, v) in m.layer { f[k] = v }; return f }
  /// Everything about how letters of one look are, spelled out: the text fields in force, lines and links, the paint, and the styles these are from.
  private func spelled(_ id: Int, _ m: TextModel, _ f: [String: Data]) throws -> [String: Data] {
    let e = id == 0 ? [:] : try fields("NodeChange", m.raw[id] ?? Data([0])); var out = try settled(f); for (k, v) in try settled(e) { out[k] = v }; out = out.filter { Self.letters.contains($0.key) }
    out["textTracking"] = e["textTracking"] ?? (e["letterSpacing"] == nil ? f["textTracking"] : nil); for k in Self.ownWords { out[k] = e[k] ?? f[k] }
    let own = e["styleIdForText"] ?? (e.keys.contains { Self.letters.contains($0) } ? nil : f["styleIdForText"]); if let l = own, styleRecord(l) != nil { out["styleIdForText"] = l; for k in Self.styleMarks { out[k] = e[k] } }
    let paint = e["fillPaints"] != nil || e["styleIdForFill"] != nil ? e : f; out["fillPaints"] = paint["fillPaints"]
    if let l = paint["styleIdForFill"], let i = styleRecord(l) { out["styleIdForFill"] = l; out["fillPaints"] = try own2(i) ?? paint["fillPaints"] }
    for k in ["variableConsumptionMap", "parameterConsumptionMap"] { out[k] = e[k] }; return out }
  private func own2(_ i: Int) throws -> Data? { try own(i)["fillPaints"] }

  /// Takes letters out of a text, with their look. `n` is its layer, nil while it is new.
  public func copied(_ r: Range<Int>, of m: TextModel, in n: Node?) throws -> CopiedWords {
    let f = try layer(n, m), k = n?.grown ?? 1, ids = Array(m.ids[r]), used = Array(Set(ids)).sorted(), p = m.paragraphs(r.isEmpty ? r : r.lowerBound..<r.upperBound)
    let looks = try used.map { id in try grow(spelled(id, m, f), by: k) }; var s = String.UnicodeScalarView(); s.append(contentsOf: m.chars[r])
    let starts = r.lowerBound == 0 || m.chars[r.lowerBound - 1] == "\n", ends = r.upperBound == m.chars.count || m.chars[r.upperBound] == "\n" || !r.isEmpty && m.chars[r.upperBound - 1] == "\n"
    return CopiedWords(String(s), looks, ids.map { id in used.firstIndex(of: id)! }, p.map { m.para($0) }, whole: p.count > 1 || starts && ends, self) }

  /// Lets the change that is being made undo these as well.
  public func take(_ l: [Step]) { for s in l { making?.absorb(s); if let r = recorder, r !== making { r.absorb(s) } } }

  /// Puts copied letters in place of those in `r`. Gives back where the caret goes, and what came into the file with them, such as a picture.
  public func paste(_ c: CopiedWords, into m: inout TextModel, _ r: Range<Int>, in n: Node?, _ a: Archive) throws -> (end: Int, came: Step?) {
    var looks: [[String: Data]] = [], came: Step?; if c.isFrom(self) { looks = try c.moved(to: self, a) } else { came = try recorded(a) { looks = try c.moved(to: self, a) } }
    let k = n?.grown ?? 1; if abs(k - 1) > 1e-6 { looks = try looks.map { try grow($0, by: 1 / k) } }
    let first = m.paragraph(at: r.lowerBound), bare = { (m: TextModel) -> Bool in (r.lowerBound == 0 || m.chars[r.lowerBound - 1] == "\n") && (r.upperBound == m.chars.count || m.chars[r.upperBound] == "\n") }(m), old = m.chars.count, id = m.ids.isEmpty ? 0 : !r.isEmpty ? m.ids[r.lowerBound] : m.ids[max(0, r.lowerBound - 1)]
    m.replace(r, with: c.text, style: id); let end = r.upperBound + m.chars.count - old, f = try layer(n, m)
    var i = r.lowerBound; while i < end { let q = c.at[i - r.lowerBound]; var j = i; while j < end, c.at[j - r.lowerBound] == q { j += 1 }; try dress(&m, i..<j, looks[q], f); i = j }
    // Each paragraph that came whole keeps its list and level. The first one only where nothing stood before.
    for (q, p) in c.paras.enumerated() where c.whole && (q > 0 || bare) && m.paras.indices.contains(first + q) { var new = TextParagraph(); new.kind = p.kind; new.level = p.level; new.start = p.start; new.side = p.side; if m.paras[first + q] != new { m.paras[first + q] = new } }
    m.number(); return (end, came) }

  /// Whether two lists of paints show the same, however they are written.
  private func alike(_ a: Data?, _ b: Data?) throws -> Bool { guard let a, a != b else { return true }; guard let b else { return false }; func all(_ d: Data) throws -> [Paint] { try read(d) { r in try r.list { try self.paint(&$0) } } }; let x = try all(a), y = try all(b); return x.count == y.count && Swift.zip(x, y).allSatisfy { $0.looks(like: $1) } }
  /// Gives letters a look that is spelled out. Only what differs from the layer's own is written.
  private func dress(_ m: inout TextModel, _ r: Range<Int>, _ rec: [String: Data], _ f: [String: Data]) throws {
    guard !r.isEmpty else { return }
    var look = TextStyle(); try apply(rec, to: &look); let color = try color(rec), link = rec["styleIdForText"], shared = m.sharesStyle ? m.sharedID : nil, fill = f["styleIdForFill"].flatMap { styleRecord($0) == nil ? nil : $0 }
    let painted = try rec["styleIdForFill"] == fill && (fill != nil || alike(rec["fillPaints"], f["fillPaints"])); var ch: [String: Data] = [:]
    if link != nil || m.sharesStyle, link != shared || rec["isOverrideOverTextStyle"] != nil {
      for k in Self.letters { ch[k] = rec[k] ?? (f[k] == nil ? nil : Self.usually(k)) }; ch["textTracking"] = rec["textTracking"]; ch["styleIdForText"] = try link ?? nobody(); if link != nil { for k in Self.styleMarks { ch[k] = rec[k] } }
    } else if link == nil { for (g, same) in Self.groups where !same(look, m.base) { for k in g { ch[k] = rec[k] ?? (f[k] == nil ? nil : Self.usually(k)) } } }
    for k in Self.ownWords where rec[k] ?? Self.usually(k) != f[k] ?? Self.usually(k) { ch[k] = rec[k] ?? Self.usually(k) }
    if !painted { ch["fillPaints"] = rec["fillPaints"]; ch["styleIdForFill"] = try rec["styleIdForFill"] ?? (fill == nil ? nil : nobody()) }
    for k in ["variableConsumptionMap", "parameterConsumptionMap"] { ch[k] = rec[k] }
    var id = 0; if !ch.isEmpty {
      // A stretch that looks the same is there already, or there is a new one.
      id = try m.raw.keys.sorted().first { try fields("NodeChange", m.raw[$0]!).filter { $0.key != "styleID" } == ch } ?? 0
      if id == 0 { id = (m.raw.keys.max() ?? 0) + 1; var all: [String: Data?] = ch.mapValues { .some($0) }; all["styleID"] = encoded(id); m.raw[id] = try rewrite("NodeChange", Data([0]), all); m.fresh.insert(id); look.color = painted ? nil : color; m.styles[id] = look } }
    for i in r { m.ids[i] = id } }

  /// A look made ready for this file, and what came into it that way.
  public func ready(_ look: LayerLook, _ a: Archive) throws -> (look: LayerLook, came: Step?) {
    if look.isFrom(self) { return (look, nil) }; var k = look; let s = try recorded(a) { k = try look.moved(to: self, a) }; return (k, s) }
  /// Puts the look of a layer on some letters. The look has to be from this file, or made ready for it. "Place your cursor within a text string and paste. Figma will automatically apply the properties to the surrounding text that shares the same property as the cursor's location":
  /// https://help.figma.com/hc/en-us/articles/4412765442967. An empty range is such a place. Lines under words and links stay.
  public func wear(_ k: LayerLook, _ m: inout TextModel, _ r: Range<Int>, in n: Node?) throws {
    guard k.isFrom(self) else { throw Refusal(message: "Copy the look again") }
    let by = n?.grown ?? 1, r = r.isEmpty ? m.alike(at: r.lowerBound) : r, some = k.fields["fillPaints"].map { $0 != Data([0]) } ?? false; var words = k.words; if let w = words, abs(by - 1) > 1e-6 { words = try grow(w, by: 1 / by) }
    guard words != nil || some else { throw Refusal(message: "That layer has no fill or text settings to put on letters") }; guard !m.chars.isEmpty else { return }
    if r == 0..<m.chars.count {
      if let w = words { try clothe(&m, w.filter { Self.textFields.contains($0.key) }, k.links["styleIdForText"], track: w["textTracking"]) }
      if some { m.layer["fillPaints"] = k.fields["fillPaints"]; m.layer["styleIdForFill"] = .some(k.links["styleIdForFill"]); m.paints = k.fields["fillPaints"]; m.base.color = try color(k.fields.merging(k.links) { a, _ in a })
        for (i, raw) in m.raw { m.raw[i] = try rewrite("NodeChange", raw, ["fillPaints": nil as Data?, "styleIdForFill": nil as Data?]); m.styles[i]?.color = nil } }
      return }
    let f = try layer(n, m); var i = r.lowerBound
    while i < r.upperBound { let id = m.ids[i]; var j = i; while j < r.upperBound, m.ids[j] == id { j += 1 }; var rec = try spelled(id, m, f)
      if let w = words { for q in Self.letters where q != "textDecoration" || rec[q] == nil || rec[q] == Data([0]) { rec[q] = w[q] }; rec["textTracking"] = w["textTracking"]; for q in Self.wordLinks where q != "styleIdForFill" { rec[q] = nil }; rec["styleIdForText"] = k.links["styleIdForText"] }
      if some { rec["fillPaints"] = k.fields["fillPaints"]; rec["styleIdForFill"] = k.links["styleIdForFill"] }
      try dress(&m, i..<j, rec, f); i = j } }
}

extension TextModel {
  /// The letters around a place that look like the one before it.
  public func alike(at i: Int) -> Range<Int> {
    guard !ids.isEmpty else { return 0..<0 }; let k = min(max(i - 1, 0), ids.count - 1); var a = k, b = k + 1
    while a > 0, ids[a - 1] == ids[k] { a -= 1 }; while b < ids.count, ids[b] == ids[k] { b += 1 }; return a..<b }
}
