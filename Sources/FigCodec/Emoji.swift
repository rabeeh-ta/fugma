import Foundation

/// Emoji by name, for typing `:heart:`. https://help.figma.com/hc/en-us/articles/360039957174
public enum Emoji {
  public struct Entry: Sendable, Equatable {
    public let sign: String, codes: [String], words: [String], title: String
    /// How it is typed.
    public var code: String { ":" + codes[0] + ":" } }
  public static let all: [Entry] = table.split(separator: "\n").compactMap { l in
    let p = l.split(separator: "|", omittingEmptySubsequences: false).map(String.init); guard p.count == 4 else { return nil }
    func list(_ s: String) -> [String] { s.split(separator: " ").map(String.init) }; let c = list(p[1]); return c.isEmpty ? nil : Entry(sign: p[0], codes: c, words: list(p[2]), title: p[3]) }
  private static let named: [String: Entry] = Dictionary(all.flatMap { e in e.codes.map { ($0, e) } }) { a, _ in a }
  public static func named(_ s: String) -> Entry? { named[s.lowercased()] }

  /// The ones whose code, keywords or name begin with these letters. The closest come first.
  public static func search(_ s: String, most: Int = 40) -> [Entry] {
    let q = s.lowercased(); guard !q.isEmpty else { return [] }
    func rank(_ e: Entry) -> Int? {
      if e.codes.contains(q) { return 0 }; if e.codes.contains(where: { $0.hasPrefix(q) }) { return 1 }
      if e.codes.contains(where: { $0.contains("_" + q) }) { return 2 }; if e.words.contains(where: { $0.hasPrefix(q) }) { return 3 }
      if e.title.lowercased().split(separator: " ").contains(where: { $0.hasPrefix(q) }) { return 4 }; return q.count > 2 && e.codes.contains(where: { $0.contains(q) }) ? 5 : nil }
    var by: [[Entry]] = Array(repeating: [], count: 6); for e in all { if let r = rank(e) { by[r].append(e) } }
    // Of the codes that begin so, the shortest is the one meant most often: :heart: before :heart_eyes:.
    func length(_ e: Entry) -> Int { e.codes.filter { $0.hasPrefix(q) }.map(\.count).min() ?? 99 }
    by[1] = by[1].enumerated().sorted { let a = length($0.element), b = length($1.element); return a == b ? $0.offset < $1.offset : a < b }.map(\.element)
    return Array(by.joined().prefix(most)) }
}

extension TextModel {
  /// The code being typed before a place: `:hea`, or `:heart:` when it is closed. A colon in 10:30 or in an address begins none.
  public func emojiCode(before i: Int) -> (range: Range<Int>, word: String, closed: Bool)? {
    guard i > 1, i <= chars.count else { return nil }; let closed = chars[i - 1] == ":"; var k = closed ? i - 2 : i - 1, word: [Unicode.Scalar] = []
    func fits(_ c: Unicode.Scalar) -> Bool { c.isASCII && (("a"..."z").contains(c) || ("A"..."Z").contains(c) || ("0"..."9").contains(c)) || c == "_" || c == "+" || c == "-" }
    while k >= 0, fits(chars[k]), word.count < 40 { word.insert(chars[k], at: 0); k -= 1 }
    guard k >= 0, chars[k] == ":", let first = word.first else { return nil }
    if first == "+" || first == "-" { guard word.count > 1, word[1] == "1" else { return nil } } else if !first.properties.isAlphabetic { return nil }
    if k > 0 { let c = chars[k - 1]; guard c.properties.isWhitespace || "([{\"'\u{201C}\u{2018}\u{AB}".unicodeScalars.contains(c) else { return nil } }
    var s = String.UnicodeScalarView(); s.append(contentsOf: word); return (k..<i, String(s), closed) }
}
