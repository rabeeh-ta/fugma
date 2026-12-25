import Foundation
import CoreGraphics

/// What typed letters turn into: arrows, signs and curly quotation marks.
extension TextModel {
  private static let signs: [([Unicode.Scalar], String)] = [("->", "→"), ("<-", "←"), ("vv", "↓"), ("^^", "↑"), ("(c)", "©"), ("(r)", "®"), ("(tm)", "™"), ("[ ]", "▢")].map { (Array($0.0.unicodeScalars), $0.1) }
  /// The letters before a place that become a sign, and that sign. nil when they stay as they are.
  public func smart(before at: Int) -> (range: Range<Int>, sign: String)? {
    guard at > 0, at <= chars.count else { return nil }; let last = chars[at - 1]
    if last == "\"" || last == "'" {
      // Open at the start of a word, closed after one. Between letters it is an apostrophe, which looks the same as a closed one.
      let opens = at < 2 || chars[at - 2].properties.isWhitespace || "([{<“‘—–/".unicodeScalars.contains(chars[at - 2])
      return (at - 1..<at, last == "\"" ? opens ? "“" : "”" : opens ? "‘" : "’") }
    for (k, sign) in Self.signs where at >= k.count {
      let r = at - k.count..<at; guard Swift.zip(chars[r], k).allSatisfy({ $0 == $1 || $0.properties.lowercaseMapping == String($1) }) else { continue }
      // Two letters v inside a word belong to it.
      if k[0] == "v", r.lowerBound > 0, chars[r.lowerBound - 1].properties.isAlphabetic { continue }
      return (r, sign) }
    return nil }
  /// Pasted words that are nothing but one web address.
  public static func isAddress(_ s: String) -> Bool {
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines); guard t.lowercased().hasPrefix("http://") || t.lowercased().hasPrefix("https://"), !t.contains(where: \.isWhitespace), let u = URL(string: t), let h = u.host else { return false }; return !h.isEmpty }
  /// The letters around a place that share its link. nil where there is none.
  public func linked(at i: Int) -> Range<Int>? {
    func link(_ k: Int) -> Data? { chars.indices.contains(k) ? looks(k..<k + 1).first?.link : nil }
    guard let k = [i, i - 1].first(where: { link($0) != nil }), let d = link(k) else { return nil }; var a = k, b = k + 1
    while link(a - 1) == d { a -= 1 }; while link(b) == d { b += 1 }; return a..<b }
}

extension Scene {
  /// The color behind something new in a frame or on a page. nil where a picture or a gradient is behind it.
  public func backdrop(_ n: Node) -> [CGFloat]? {
    var up: Node? = n, over: [([CGFloat], CGFloat)] = []
    func mix(_ under: [CGFloat]) -> [CGFloat] { over.reversed().reduce(Array(under.prefix(3))) { c, o in (0..<3).map { c[$0] * (1 - o.1) + o.0[$0] * o.1 } } }
    while let q = up {
      if q.p.type == "CANVAS" { let c = pageColor(q); return mix(c.shown ? (0..<3).map { c.rgb[$0] * c.opacity + 1 - c.opacity } : [1, 1, 1]) }
      for f in (q.p.fills ?? []).reversed() where f.visible && f.opacity > 0 { guard f.type == 0 else { return nil }; let a = f.opacity * (f.color.count > 3 ? f.color[3] : 1); if a >= 0.999 { return mix(f.color) }; over.append((f.color, a)) }
      up = q.parent }
    return mix([1, 1, 1]) }
  /// Black, or white on something dark: what a new text and a line of the pencil start with.
  public func ink(on n: Node) -> [CGFloat] { let c = backdrop(n) ?? [1, 1, 1]; return 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2] < 0.5 ? [1, 1, 1, 1] : [0, 0, 0, 1] }
}

/// How the pen or the pencil draws: what its last line looks like now is what the next one starts with.
public struct PenLook: Equatable {
  public var weight: CGFloat, color: [CGFloat]?, opacity: CGFloat = 1
  public init(_ weight: CGFloat) { self.weight = weight }
  /// `start` is the color the line began with. As long as nobody changed it, the next line picks its own again.
  public init(of n: Node, start: [CGFloat]) {
    weight = n.p.strokeWeight ?? 1; guard let p = n.p.strokes?.last, p.type == 0 else { return }
    opacity = p.opacity; if Swift.zip(p.color.prefix(3), start.prefix(3)).contains(where: { abs($0 - $1) > 0.002 }) { color = p.color } }
}
