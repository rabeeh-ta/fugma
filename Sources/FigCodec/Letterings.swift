import Foundation
import CoreText

/// The other shapes of letters a font brings along: stylistic sets, character variants, ligatures and figures.
public struct Lettering: Equatable, Sendable { public let tag: String, name: String
  /// Fonts use these unless they are told not to.
  public var isUsual: Bool { Self.usual(tag) }; public static func usual(_ t: String) -> Bool { ["liga", "calt", "clig", "kern"].contains(t) } }
extension Fonts {
  nonisolated(unsafe) private static var known: [String: [Lettering]] = [:]
  private static let names = ["liga": "Ligatures", "calt": "Contextual alternates", "dlig": "Rare ligatures", "hlig": "Historical ligatures", "case": "Case-sensitive forms", "cpsp": "Capital spacing", "zero": "Slashed zero", "tnum": "Monospaced numbers", "pnum": "Proportional numbers", "lnum": "Lining numbers", "onum": "Old-style numbers",
    "frac": "Fractions", "afrc": "Stacked fractions", "ordn": "Ordinals", "sups": "Superscript", "subs": "Subscript", "sinf": "Scientific inferiors", "numr": "Numerators", "dnom": "Denominators", "salt": "Stylistic alternates", "swsh": "Swashes", "cswh": "Contextual swashes", "titl": "Titling forms", "hist": "Historical forms", "unic": "Unicase", "pcap": "Petite caps", "c2pc": "Petite caps from capitals"]
  /// What a font offers, in a steady order. Read from the font once.
  public static func letterings(_ s: TextStyle) -> [Lettering] {
    let key = s.family + "\u{0}" + s.style; if let l = known[key] { return l }; var plain = s; plain.features = [:]; plain.size = 12
    guard let f = font(plain) else { return [] }; var out: [Lettering] = []
    if let d = CTFontCopyTable(f, CTFontTableTag(kCTFontTableGSUB), []) as Data? { let b = [UInt8](d); func at(_ i: Int) -> Int? { i >= 0 && i + 1 < b.count ? Int(b[i]) << 8 | Int(b[i + 1]) : nil }
      if let list = at(6), let count = at(list) { var seen = Set<String>(); let titles = CTFontCopyTable(f, CTFontTableTag(kCTFontTableName), []) as Data?
        for i in 0..<min(count, 2000) { let r = list + 2 + i * 6; guard r + 5 < b.count, let tag = String(bytes: b[r..<(r + 4)], encoding: .ascii), seen.insert(tag).inserted, let o = at(r + 4) else { continue }
          let set = tag.hasPrefix("ss") && Int(tag.dropFirst(2)) != nil, variant = tag.hasPrefix("cv") && Int(tag.dropFirst(2)) != nil
          if set || variant { let n = Int(tag.dropFirst(2))!, own = at(list + o).flatMap { $0 > 0 ? at(list + o + $0 + 2) : nil }.flatMap { title($0, titles) }; out.append(Lettering(tag: tag, name: own ?? (set ? "Stylistic set \(n)" : "Character variant \(n)"))) }
          else if let t = names[tag] { out.append(Lettering(tag: tag, name: t)) } } } }
    let order = ["liga", "calt", "dlig", "case", "zero", "tnum", "pnum", "lnum", "onum", "frac"]; func rank(_ t: String) -> (Int, String) { (t.hasPrefix("ss") ? 1 : t.hasPrefix("cv") ? 2 : 0, order.firstIndex(of: t).map { String(format: "%02d", $0) } ?? t) }
    out.sort { rank($0.tag) < rank($1.tag) }; known[key] = out; return out }
  /// One line of the font's own list of names, in English.
  private static func title(_ id: Int, _ d: Data?) -> String? {
    guard id > 255, let d else { return nil }; let b = [UInt8](d); func at(_ i: Int) -> Int { i + 1 < b.count ? Int(b[i]) << 8 | Int(b[i + 1]) : 0 }; let n = at(2), text = at(4)
    for i in 0..<n { let r = 6 + i * 12; guard at(r + 6) == id, at(r) == 3, at(r + 4) == 0x409 else { continue }; let from = text + at(r + 10), to = from + at(r + 8); guard to <= b.count, from < to else { return nil }; return String(bytes: b[from..<to], encoding: .utf16BigEndian) }
    return nil }
}
extension TextModel {
  /// Lines are measured from the top of the capitals to the foot of the last line.
  public var trimmed: Bool { snug }
}
