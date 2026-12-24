import Foundation

/// Two sets beside each other: which names both have, and what each is worth in the modes of the same name.
public struct SetComparison: Sendable {
  /// One mode of both. `first`: where nobody chose a mode, which is said only when the first modes have different names.
  public struct Column: Sendable { public let name: String, first: Bool; let a: GUID?, b: GUID? }
  public struct Cell: Sendable { public let a: Modes.Value?, b: Modes.Value?, same: Bool
    /// In words, and what each takes its value from.
    public let left: String, right: String, leftFrom: String?, rightFrom: String? }
  public struct Row: Sendable { public let name: String, kind: Modes.Kind, a: GUID?, b: GUID?; /// One for each column.
    public let cells: [Cell]; public var both: Bool { a != nil && b != nil }; public var same: Bool { both && cells.allSatisfy(\.same) } }
  public let columns: [Column], rows: [Row]
  /// Counted by name: a name that a set has twice counts once, so both sets add up. `twice`: names that stand more than once at the left and at the right.
  public let shared: Int, changed: Int, onlyLeft: Int, onlyRight: Int, twice: (left: Int, right: Int)
  /// The order is that of the first set, then what only the second one has.
  public var different: [Row] { rows.filter { $0.both && !$0.same } }; public var alone: [Row] { rows.filter { !$0.both } }
}
extension Modes {
  static func near(_ x: Value?, _ y: Value?) -> Bool { if case .color(let c)? = x, case .color(let d)? = y { return zip(c, d).allSatisfy { abs($0 - $1) < 0.002 } }; if case .number(let c)? = x, case .number(let d)? = y { return abs(c - d) < 0.0001 }; return x == y }
  public func compare(_ a: GUID, _ b: GUID, _ pause: () -> Void = {}) -> SetComparison {
    let m = match(a, b), l = modes(of: a), r = modes(of: b); var cols = l.compactMap { x in r.first { Scene.alike($0.name, x.name) }.map { SetComparison.Column(name: x.name, first: false, a: x.id, b: $0.id) } }
    if !(l.first.map { x in r.first.map { Scene.alike($0.name, x.name) } ?? false } ?? false) { cols.insert(.init(name: "No mode chosen", first: true, a: nil, b: nil), at: 0) }
    func side(_ g: GUID?, _ set: GUID, _ mode: GUID?) -> (Value?, String, String?) { guard let g else { return (nil, "", nil) }; let v = follow(g, mode.map { [set: $0] } ?? [:]), s = about(g, mode.map { [set: $0] } ?? [:])?.source; return (v, v.map(say) ?? "", s) }
    func row(_ name: String, _ k: Kind, _ x: GUID?, _ y: GUID?) -> SetComparison.Row { .init(name: name, kind: k, a: x, b: y, cells: cols.map { c in let p = side(x, a, c.a), q = side(y, b, c.b); return .init(a: p.0, b: q.0, same: Self.near(p.0, q.0), left: p.1, right: q.1, leftFrom: p.2, rightFrom: q.2) }) }
    var out: [SetComparison.Row] = [], n = 0; func step() { n += 1; if n % 16 == 0 { pause() } }; let taken = Set(m.pairs.values)
    // A name can stand twice in a set. Each of them is compared with the first of that name on the other side.
    let left = members(a), right = members(b), first = Dictionary(left.map { (Self.key($0.v), $0.id) }, uniquingKeysWith: { a, _ in a }); var lk: [String: Int] = [:], rk: [String: Int] = [:], other = Set<String>()
    func put(_ r: SetComparison.Row, _ k: String) { out.append(r); if r.both, !r.same { other.insert(k) } }
    for v in left { step(); let k = Self.key(v.v); lk[k, default: 0] += 1; put(row(v.v.name, v.v.kind, v.id, m.pairs[v.id]), k) }
    for v in right { let k = Self.key(v.v); rk[k, default: 0] += 1; if !taken.contains(v.id) { step(); put(row(v.v.name, v.v.kind, first[k], v.id), k) } }
    let both = lk.keys.filter { rk[$0] != nil }.count
    return .init(columns: cols, rows: out, shared: both, changed: other.count, onlyLeft: lk.count - both, onlyRight: rk.count - both, twice: (lk.values.filter { $0 > 1 }.count, rk.values.filter { $0 > 1 }.count)) }
  /// Sets to compare with, those of the same name first, then by how many names they share.
  public func rivals(of set: GUID) -> [(set: GUID, match: VariableSwap.Match)] { let n = name(set) ?? "", l = partners(of: set); func same(_ g: GUID) -> Bool { name(g).map { Scene.alike($0, n) } ?? false }; return l.filter { same($0.set) } + l.filter { !same($0.set) } }
}
