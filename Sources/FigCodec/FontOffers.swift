import Foundation
import CoreText

extension Fonts {
  nonisolated(unsafe) private static var offered: [String: Set<String>] = [:]
  /// Everything a font can do with its letters, by the tags of OpenType: other shapes, and room between them. Read from the font once.
  public static func offers(_ s: TextStyle) -> Set<String> {
    let key = s.family + "\u{0}" + s.style; if let l = offered[key] { return l }; var plain = s; plain.features = [:]; plain.size = 12; guard let f = font(plain) else { return [] }; var out = Set<String>()
    for t in [kCTFontTableGSUB, kCTFontTableGPOS] { guard let d = CTFontCopyTable(f, CTFontTableTag(t), []) as Data? else { continue }; let b = [UInt8](d); func at(_ i: Int) -> Int? { i >= 0 && i + 1 < b.count ? Int(b[i]) << 8 | Int(b[i + 1]) : nil }
      guard let list = at(6), let n = at(list) else { continue }; for i in 0..<min(n, 2000) { let r = list + 2 + i * 6; if r + 3 < b.count, let tag = String(bytes: b[r..<(r + 4)], encoding: .ascii) { out.insert(tag) } } }
    // Older fonts keep their kerning in a table of its own.
    if CTFontCopyTable(f, CTFontTableTag(kCTFontTableKern), []) != nil { out.insert("kern") }; offered[key] = out; return out }
  /// Figures that rule each other out: monospaced and proportional, lining and old-style, and two kinds of fractions.
  static let against = ["tnum": "pnum", "pnum": "tnum", "lnum": "onum", "onum": "lnum", "frac": "afrc", "afrc": "frac"]
}
