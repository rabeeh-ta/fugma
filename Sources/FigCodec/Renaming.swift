import Foundation

/// New names for many layers at once. Works them out without touching anything, so they can be shown while they are typed.
public struct Renaming: Equatable, Sendable {
  public enum Way: Sendable { case fresh, replace }
  public var way = Way.fresh
  /// For new names. An empty one keeps the names, so that numbers can be added to them.
  public var base = "", numbered = true, down = false
  /// The first number as it is typed. "01" keeps two digits.
  public var first = "1"
  public var find = "", with = "", matchCase = false
  public init() {}
  /// The names of layers called `l`, in that order. A layer whose new name would be empty keeps its own.
  public func names(_ l: [String]) -> [String] {
    switch way {
    case .fresh:
      let t = first.trimmingCharacters(in: .whitespaces), start = Int(t) ?? 1, wide = t.hasPrefix("0") ? t.count : 0
      return l.enumerated().map { i, old in
        let b = base.trimmingCharacters(in: .whitespaces).isEmpty ? old : base; guard numbered else { return b }
        let n = down ? start + l.count - 1 - i : start + i, d = String(abs(n)), s = (n < 0 ? "-" : "") + String(repeating: "0", count: max(wide - d.count, 0)) + d
        // "#" says where the number goes.
        if !base.isEmpty, base.contains("#") { return base.replacingOccurrences(of: "#", with: s) }
        return b.last.map { $0 == " " || $0 == "-" || $0 == "_" || $0 == "/" } == true ? b + s : b + " " + s }
    case .replace:
      guard !find.isEmpty else { return l }
      return l.map { let s = $0.replacingOccurrences(of: find, with: with, options: matchCase ? .literal : [.literal, .caseInsensitive]); return s.trimmingCharacters(in: .whitespaces).isEmpty ? $0 : s } }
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
  /// Gives layers new names, as one step. Layers in component copies keep the component's names.
  public func rename(_ l: [(node: Node, name: String)]) throws -> Step {
    let l = l.filter { !$0.node.insideInstance && $0.name != $0.node.p.name && !$0.name.isEmpty }
    return try recorded {
      _ = try step { s in for (n, name) in l where n.p.type != "SYMBOL" {
        note(n, s); try edit(n, .rename(name))
        // A text named by hand no longer takes its words as its name.
        if n.p.type == "TEXT", try own(n.index)["autoRename"] == Data([1]) { try patch(n.index, ["autoRename": Data([0])]) } } }
      for (n, name) in l where n.p.type == "SYMBOL" { if try renameVariant(n, name) == nil { _ = try change([(n, [.rename(name)])]) } } }
  }
}
