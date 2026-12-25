import Foundation
import CoreText

/// Quotation marks, bullets and numbers that stand outside the box of a text, so that the letters line up with its edge.
/// https://help.figma.com/hc/en-us/articles/360040449773 and 360039956634. Both belong to the whole layer or to a text style, never to some of the letters.
extension TextLayout {
  /// Marks that open something: quotation marks and brackets.
  static func opens(_ c: Unicode.Scalar) -> Bool {
    if c == "\"" || c == "'" { return true }
    switch c.properties.generalCategory { case .openPunctuation, .initialPunctuation: return true; default: return false } }
  /// How many marks at the start of a paragraph hang. Not in a list, where the bullet stands in that place, nor before nothing.
  static func hanging(_ m: TextModel, _ r: Range<Int>, _ p: TextParagraph) -> Int {
    guard m.hangsMarks, p.kind == 0 else { return 0 }; let n = m.chars[r].prefix(while: opens).count; return n < r.count ? n : 0 }
  /// How far the items of a list move out: by the room of the first level, so that their words start at the edge.
  static func out(_ m: TextModel, _ p: TextParagraph, _ size: CGFloat) -> CGFloat { m.hangsList && p.kind != 0 ? min(1.5 * size, inset(p, size)) : 0 }
}

extension Node {
  /// How far letters stand out on the left of the box. Only looked for where something hangs.
  var hangs: CGFloat { guard p.hangs == true, let g = p.glyphs else { return 0 }; return max(-(g.lazy.map(\.position.x).min() ?? 0), 0) }
}
