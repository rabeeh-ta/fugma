import Foundation
import CoreText

extension Fonts {
  nonisolated(unsafe) private static var samples: [String: String] = [:]
  private static let pairs = ["fi", "fl", "ff", "ffi", "ffl", "tt", "ft", "fj", "fb", "fh", "fk", "Th", "ct", "st", "sp", "ch", "ck", "->", "=>", "<-", "<->", "==", "!=", "===", ">=", "<=", "::", "www", "//", "**", "++", "--", "|>", "3x4", "(A)", "A-B", "10:30"]
  /// Letters, signs or numbers that look different with one of the font's features on, for showing what it does. Found by trying them out.
  public static func sample(of tag: String, _ s: TextStyle) -> String {
    let key = [s.family, s.style, tag].joined(separator: "\u{0}"); if let k = samples[key] { return k }; var t = s; t.size = 12; t.variations = []
    t.features = [tag: 1]; let on = font(t); t.features = [tag: 0]; let off = font(t); guard let on, let off else { return "Preview" }
    /// The shapes for some letters and how wide each is. nil when the font doesn't have them all.
    func shapes(_ w: String, _ f: CTFont) -> ([CGGlyph], [CGFloat])? {
      let line = CTLineCreateWithAttributedString(NSAttributedString(string: w, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): f])), name = CTFontCopyPostScriptName(f); var g: [CGGlyph] = [], x: [CGFloat] = []
      for r in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] { let a = CTRunGetAttributes(r) as NSDictionary; if let k = a[kCTFontAttributeName as String] { guard CTFontCopyPostScriptName(k as! CTFont) == name else { return nil } }
        let n = CTRunGetGlyphCount(r); var part = [CGGlyph](repeating: 0, count: n), wide = [CGSize](repeating: .zero, count: n); CTRunGetGlyphs(r, CFRange(), &part); CTRunGetAdvances(r, CFRange(), &wide); g += part; x += wide.map(\.width) }
      return g.contains(0) ? nil : (g, x) }
    func differs(_ w: String, moved: Bool = false) -> Bool { guard let a = shapes(w, on), let b = shapes(w, off) else { return false }; return a.0 != b.0 || moved && zip(a.1, b.1).contains { abs($0 - $1) > 0.01 } }
    let words = ["frac": ["1/2 3/4", "12/25"], "afrc": ["1/2 3/4"], "ordn": ["1st 2nd 3rd", "2a 2o"], "kern": ["AVATAR To"], "cpsp": ["CAPITALS"]][tag] ?? []; var out = words.first { differs($0, moved: true) } ?? ""
    if out.isEmpty { let digits = "0123456789".map(String.init).filter { differs($0) }; if digits.count > 4 { out = "0123456789" }
      else { let l = digits + (Array("agyltrkqeijfuABCDEGHIJKLMNOPQRSTUVWXYZbcdhmnopsvwxz") + Array("&@?!()[]{}-–—:;.,*/#€$£•·+=<>")).map(String.init).filter { differs($0) }; out = l.prefix(8).joined(separator: " ") } }
    if out.isEmpty { var got: [String] = []; for w in pairs where differs(w) { if !got.contains(where: { w.contains($0) }) || got.count < 3 { got.append(w) }; if got.count == 6 { break } }; out = got.joined(separator: " ") }
    if out.isEmpty { out = "Preview" }; if samples.count > 2000 { samples = [:] }; samples[key] = out; return out }
}
