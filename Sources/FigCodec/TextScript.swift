import Foundation
import CoreText

/// Superscript or subscript made from ordinary letters: how large they are and how far up, both as parts of the font size.
/// Used when the font lacks a glyph of its own for one of the letters. Then all of them in the text are made this way, so that they look alike.
/// https://help.figma.com/hc/en-us/articles/360039956634
struct TextScript: Equatable {
  let scale: CGFloat, rise: CGFloat
  func font(_ s: TextStyle) -> CTFont? { var s = s; s.position = 0; return Fonts.font(s, size: s.size * scale) }
  static func needed(_ m: TextModel) -> [Int: TextScript] {
    let l = Set(m.ids.isEmpty ? [0] : m.ids).filter { m.style($0).position > 0 }; guard !l.isEmpty else { return [:] }
    var letters: [Int: Set<Unicode.Scalar>] = [:]; for (c, id) in zip(m.chars, m.ids) where l.contains(id) && !c.properties.isWhitespace { letters[id, default: []].insert(c) }
    guard l.contains(where: { lacks(m.style($0), letters[$0] ?? []) }) else { return [:] }
    return Dictionary(uniqueKeysWithValues: l.compactMap { id in made(m.style(id)).map { (id, $0) } }) }
  /// Whether the font has no raised or lowered form of some letter.
  private static func lacks(_ s: TextStyle, _ l: Set<Unicode.Scalar>) -> Bool {
    var plain = s; plain.position = 0; guard let a = Fonts.font(s), let b = Fonts.font(plain) else { return false }
    func shape(_ c: Unicode.Scalar, _ f: CTFont) -> [CGGlyph] { let t = CTLineCreateWithAttributedString(NSAttributedString(string: String(c), attributes: [NSAttributedString.Key(kCTFontAttributeName as String): f]))
      return (CTLineGetGlyphRuns(t) as? [CTRun] ?? []).flatMap { r -> [CGGlyph] in var g = [CGGlyph](repeating: 0, count: CTRunGetGlyphCount(r)); CTRunGetGlyphs(r, CFRange(), &g); return g } }
    return l.contains { shape($0, a) == shape($0, b) } }
  /// Fonts say themselves how large such letters should be and where they go.
  private static func made(_ s: TextStyle) -> TextScript? {
    var plain = s; plain.position = 0; guard let f = Fonts.font(plain) else { return nil }; let up = s.position == 2; var scale: CGFloat = 0.6, rise: CGFloat = up ? 0.35 : -0.15
    if let t = CTFontCopyTable(f, CTFontTableTag(kCTFontTableOS2), []) as Data?, t.count >= 30 {
      let em = CGFloat(max(CTFontGetUnitsPerEm(f), 1)); func at(_ i: Int) -> CGFloat { CGFloat(Int16(bitPattern: UInt16(t[t.startIndex + i]) << 8 | UInt16(t[t.startIndex + i + 1]))) / em }
      let z = at(up ? 20 : 12), y = at(up ? 24 : 16); if (0.3...0.9).contains(z) { scale = z }; if (0.02...0.8).contains(y) { rise = up ? y : -y } }
    return TextScript(scale: scale, rise: rise) }
}
