import Foundation

/// Bold and italic, by ⌘B and ⌘I. On letters that have a text style they go over it: the style stays, and the letters say what differs.
/// https://help.figma.com/hc/en-us/articles/360039957034 and the names of the four things that can lie over a style in the plugin API (TextStyleOverrideType).
extension Fonts {
  /// Whether letters are slanted, or else whether they are bold.
  public static func has(_ s: TextStyle, italic: Bool) -> Bool {
    italic ? s.style.contains("Italic") || s.style.contains("Oblique") : styles(s.family).first { $0.name == s.style }.map { $0.weight >= 0.4 } ?? s.style.contains("Bold") }
  /// The style of the same family that is bold instead of not, or slanted instead of not, and otherwise alike. Nil if the family has none.
  public static func toggled(_ s: TextStyle, italic: Bool) -> String? {
    let slanted = has(s, italic: true), heavy = has(s, italic: false)
    let thick = italic ? heavy : !heavy, lean = italic ? !slanted : slanted, want: String
    if italic { let bare = s.style.replacingOccurrences(of: "Italic", with: "").replacingOccurrences(of: "Oblique", with: "").trimmingCharacters(in: .whitespaces); want = lean ? (bare.isEmpty || bare == "Regular" ? "Italic" : bare + " Italic") : (bare.isEmpty ? "Regular" : bare) }
    else { want = lean ? (thick ? "Bold Italic" : "Italic") : (thick ? "Bold" : "Regular") }
    let to = nearest(s.family, to: want, of: s.family); if let to, italic, (to.contains("Italic") || to.contains("Oblique")) != lean { return nil }; return to == s.style ? nil : to }
}

/// What letters say about their weight and slant on top of their text style. Nil where they follow it.
struct Emphasis: Equatable {
  var bold: Bool?, italic: Bool?
  var isPlain: Bool { bold == nil && italic == nil }
  /// The face these letters have when their style has this one. Nil when the family has no such face.
  func face(over s: TextStyle) -> String? {
    var t = s; t.variations = []
    if let bold, Fonts.has(t, italic: false) != bold { guard let f = Fonts.toggled(t, italic: false) else { return nil }; t.style = f }
    if let italic, Fonts.has(t, italic: true) != italic { guard let f = Fonts.toggled(t, italic: true) else { return nil }; t.style = f }
    return t.style }
}

extension Scene {
  private static let marks = [("semanticWeight", "SemanticWeight", "BOLD"), ("semanticItalic", "SemanticItalic", "ITALIC")]
  private func number(_ type: String, _ name: String) -> Int? { doc.schema.index[type].flatMap { doc.schema.defs[$0].id(name) } }
  func emphasis(_ f: [String: Data]) -> Emphasis {
    let v = Self.marks.map { k, type, on -> Bool? in guard let d = f[k], let n = try? read(d, { try $0.varuint() }), let yes = number(type, on) else { return nil }; return n == yes }
    return Emphasis(bold: v[0], italic: v[1]) }
  /// Fields for letters that lie over a style with these values, which are none at all once nothing differs any more.
  func emphasized(_ e: Emphasis, over v: [String: Data]) throws -> [String: Data?] {
    var out: [String: Data?] = ["semanticWeight": nil as Data?, "semanticItalic": nil as Data?, "fontName": nil as Data?, "fontVersion": nil as Data?, "fontVariations": nil as Data?]; guard !e.isPlain else { return out }
    for ((k, type, on), want) in zip(Self.marks, [e.bold, e.italic]) { if let want, let n = number(type, want ? on : "NORMAL"), knows("NodeChange", k) { out[k] = encoded(n) } }
    // A family without that face shows the style as it is. The marks stay, for the next family.
    var s = TextStyle(); try apply(v, to: &s); guard let face = e.face(over: s) else { return out }
    var w = Writer(); w.string(s.family); w.string(face); w.string(""); out["fontName"] = w.d; w = Writer(); w.string(""); out["fontVersion"] = w.d; return out }
  /// The values of the shared text style these letters have, if it is still there.
  func styleValues(_ id: Data, _ m: TextModel) throws -> [String: Data]? {
    if id == m.sharedID { return m.shared }; guard let g = try read(id, { try style(&$0) }), let i = byGUID[g], !isGone(i) else { return nil }; return try textValues(i) }
  /// Makes letters bold or slanted, or not. False if none of them has a text style: then their font changes like any other.
  func emphasize(_ m: inout TextModel, _ r: Range<Int>, italic: Bool, _ on: Bool) throws -> Bool {
    let ids = Set(m.ids[r]), named = try ids.contains { k in guard let id = try m.raw[k].flatMap({ try fields("NodeChange", $0)["styleIdForText"] }) ?? (m.sharesStyle ? m.sharedID : nil), let g = try read(id, { try style(&$0) }) else { return false }; return g != Self.noStyle }
    guard named, knows("NodeChange", "isOverrideOverTextStyle"), knows("NodeChange", "semanticWeight") else { return false }
    let was = m     // `m` itself is being changed below
    try cover(&m, r) { old, s, id in
      guard let id, let v = try styleValues(id, was) else {   // letters among them without a style
        guard Fonts.has(s, italic: italic) != on, let to = Fonts.toggled(s, italic: italic) else { return [:] }
        s.style = to; s.postscript = ""; s.variations = []; var w = Writer(); w.string(s.family); w.string(to); w.string(""); return ["fontName": w.d, "fontVariations": nil as Data?] }
      var under = TextStyle(), e = emphasis(old); try apply(v, to: &under); let same = Fonts.has(under, italic: italic) == on
      if italic { e.italic = same ? nil : on } else { e.bold = same ? nil : on }
      guard let to = e.face(over: under) else { return [:] }; s.family = under.family; s.style = to; s.postscript = e.isPlain ? under.postscript : ""; s.variations = e.isPlain ? under.variations : []; return try emphasized(e, over: v) }
    return true }
}
