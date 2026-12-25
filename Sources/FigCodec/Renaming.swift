import Foundation

/// New names for many layers at once. Works them out without touching anything, so they can be shown while they are typed.
public struct Renaming: Equatable, Sendable {
  /// What to look for in the names, a regular expression. Empty stands for the whole name.
  public var match = ""
  /// What comes in its place, with codes: $& what was found, $` and $' what is before and after it, $1 a part in brackets, $n a number going up, $N one going down. More letters give it more digits.
  public var to = ""
  /// Where numbers that go up begin, and ones that go down end.
  public var first = 1
  public init() {}
  /// The codes behind the buttons: the present name, a number going up, and one going down.
  public static let current = "$&", up = "$nn", down = "$NN"

  private enum Part: Equatable { case text(String), found, before, after, group(Int), number(digits: Int, down: Bool) }
  private static func parts(_ s: String, groups: Int) -> [Part] {
    let c = Array(s); var out: [Part] = [], text = "", i = 0; func put(_ p: Part, _ n: Int) { if !text.isEmpty { out.append(.text(text)); text = "" }; out.append(p); i += n }
    while i < c.count {
      guard c[i] == "$", i + 1 < c.count else { text.append(c[i]); i += 1; continue }; let k = c[i + 1]
      switch k {
      case "$": text.append("$"); i += 2
      case "&": put(.found, 2)
      case "`", "\u{2018}": put(.before, 2)
      case "'", "\u{2019}": put(.after, 2)
      case "n", "N": var n = 1; while i + 1 + n < c.count, c[i + 1 + n] == k { n += 1 }; put(.number(digits: n, down: k == "N"), 1 + n)
      default:
        guard k.isASCII, let d = k.wholeNumberValue else { text.append("$"); i += 1; continue }
        // Two digits when there are that many parts, as in "$12", or else one digit and a 2.
        if i + 2 < c.count, c[i + 2].isASCII, let e = c[i + 2].wholeNumberValue, d * 10 + e >= 1, d * 10 + e <= groups { put(.group(d * 10 + e), 3) } else if d >= 1, d <= groups { put(.group(d), 2) } else { text.append("$"); i += 1 } } }
    if !text.isEmpty { out.append(.text(text)) }; return out }
  private var pattern: NSRegularExpression? { try? NSRegularExpression(pattern: match) }
  /// Whether what is looked for can be read.
  public var isValid: Bool { match.isEmpty || pattern != nil }
  /// Which way its numbers go, if it has any.
  public var counts: (up: Bool, down: Bool) { let l = Self.parts(to, groups: 0); func has(_ d: Bool) -> Bool { l.contains { if case .number(_, d) = $0 { true } else { false } } }; return (has(false), has(true)) }
  /// The names of layers called `l`, in that order. A layer whose new name would be empty keeps its own.
  public func names(_ l: [String]) -> [String] {
    guard !(match.isEmpty && to.isEmpty) else { return l }; let find = match.isEmpty ? nil : pattern; guard match.isEmpty || find != nil else { return l }
    let plan = Self.parts(to, groups: find?.numberOfCaptureGroups ?? 0)
    return l.enumerated().map { i, old in
      let s = old as NSString, all = NSRange(location: 0, length: s.length); var out = "", end = 0, any = false
      func put(_ at: NSRange, _ groups: (Int) -> NSRange) {
        out += s.substring(with: NSRange(location: end, length: at.location - end)); end = at.location + at.length; any = true
        for p in plan { switch p {
          case .text(let t): out += t
          case .found: out += s.substring(with: at)
          case .before: out += s.substring(to: at.location)
          case .after: out += s.substring(from: at.location + at.length)
          case .group(let k): let r = groups(k); if r.location != NSNotFound { out += s.substring(with: r) }
          case .number(let digits, let down): let n = first + (down ? l.count - 1 - i : i), d = String(abs(n)); out += (n < 0 ? "-" : "") + String(repeating: "0", count: max(digits - d.count, 0)) + d } } }
      if let find {
        // An expression can take forever on some names. Such a name stays as it is.
        let t = Date(); var late = false, last = -1
        find.enumerateMatches(in: old, options: .reportProgress, range: all) { m, _, stop in
          if Date().timeIntervalSince(t) > 0.1 { late = true; stop.pointee = true; return }
          guard let m, !(m.range.length == 0 && m.range.location == last) else { return }; last = m.range.location + m.range.length; put(m.range) { m.range(at: $0) } }
        if late { return old }
      } else { put(all) { _ in NSRange(location: NSNotFound, length: 0) } }
      guard any else { return old }; out += s.substring(from: end); return out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? old : out }
  }
}

extension Scene {
  /// Layers as the list on the left shows them, from the top down.
  public func listed(_ l: [Node]) -> [Node] {
    if l.count < 2 { return l }; var at: [ObjectIdentifier: [ObjectIdentifier: Int]] = [:], ways: [(Node, [Int])] = []
    for n in l { var way: [Int] = [], c = n
      while let q = c.parent { let id = ObjectIdentifier(q); if at[id] == nil { at[id] = Dictionary(q.children.enumerated().map { (ObjectIdentifier($1), -$0) }, uniquingKeysWith: { a, _ in a }) }; way.append(at[id]![ObjectIdentifier(c)] ?? 0); c = q }
      ways.append((n, way.reversed())) }
    return ways.sorted { $0.1.lexicographicallyPrecedes($1.1) }.map(\.0)
  }
  /// Whether a layer can have another name. In a copy it becomes one of the copy's changes.
  public func canRename(_ n: Node) -> Bool { n.isLoose || (try? spot(n)) != nil }
  /// Gives layers new names, as one step.
  public func rename(_ l: [(node: Node, name: String)]) throws -> Step {
    let l = l.filter { canRename($0.node) && $0.name != $0.node.p.name && !$0.name.isEmpty }
    return try recorded {
      _ = try step { s in for (n, name) in l where n.p.type != "SYMBOL" {
        note(n, s); try edit(n, .rename(name))
        // A text named by hand no longer takes its words as its name.
        if n.p.type == "TEXT", !n.insideInstance, try own(n.index)["autoRename"] == Data([1]) { try patch(n.index, ["autoRename": Data([0])]) } } }
      for (n, name) in l where n.p.type == "SYMBOL" { if try renameVariant(n, name) == nil { _ = try change([(n, [.rename(name)])]) } } }
  }
}
