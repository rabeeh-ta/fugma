import Foundation
import CoreGraphics

/// Boxes that stand in a row, in a column, or in rows and columns, and the gaps between them.
/// A row is a grid with one line, so everything here works the same for all three.
public struct Spacing: Equatable {
  /// One gap: where it is on the page, and between which two lines of boxes.
  public struct Gap: Equatable { public let across: Bool, after: Int, size: CGFloat, area: CGRect }
  public let boxes: [CGRect]
  /// Which column and which row each box stands in, and how far those reach.
  public private(set) var column: [Int] = [], row: [Int] = [], columns: [ClosedRange<CGFloat>] = [], rows: [ClosedRange<CGFloat>] = []
  public var across: Bool { columns.count > 1 }
  public var down: Bool { rows.count > 1 }
  public var isGrid: Bool { across && down }

  /// Boxes count as one line when they share more than half of the smaller one's length there, so faces that lie over each other a little are still a row.
  private static func lanes(_ l: [ClosedRange<CGFloat>]) -> (at: [Int], lanes: [ClosedRange<CGFloat>]) {
    var at = [Int](repeating: 0, count: l.count), out: [ClosedRange<CGFloat>] = []
    for i in l.indices.sorted(by: { l[$0].mid < l[$1].mid }) {
      let r = l[i]
      if let o = out.last, min(o.upperBound, r.upperBound) - max(o.lowerBound, r.lowerBound) > min(o.long, r.long) / 2 { out[out.count - 1] = min(o.lowerBound, r.lowerBound)...max(o.upperBound, r.upperBound) } else { out.append(r) }
      at[i] = out.count - 1 }
    return (at, out) }

  /// nil when they don't stand in lines: two in the same place, or stairs.
  public init?(_ b: [CGRect]) {
    guard b.count > 1, b.count <= 2000, b.allSatisfy({ $0.minX.isFinite && $0.minY.isFinite && $0.width.isFinite && $0.height.isFinite && !$0.isNull }) else { return nil }
    boxes = b; (column, columns) = Self.lanes(b.map { $0.minX...$0.maxX }); (row, rows) = Self.lanes(b.map { $0.minY...$0.maxY })
    var seen = Set<Int>(); for i in b.indices where !seen.insert(row[i] * 10_000 + column[i]).inserted { return nil }
    // Every line has to hold two boxes in one of the directions. Otherwise they only happen to lie apart both ways.
    if isGrid, !isLists { for r in rows.indices where row.filter({ $0 == r }).count < 2 && r < rows.count - 1 { return nil }; for c in columns.indices where c == 0 && column.filter({ $0 == c }).count < 2 { return nil } } }

  /// Columns that all start at the top or rows that all start at the left, of any length and without holes. Layers can be moved, added and deleted "without leaving the selection",
  /// and it works "more like lists within lists, versus a perfect grid layout": https://help.figma.com/hc/en-us/articles/360040450233
  private var isLists: Bool {
    func full(_ line: [Int], _ place: [Int]) -> Bool { var top: [Int: Int] = [:], n: [Int: Int] = [:]; for i in line.indices { top[line[i]] = max(top[line[i]] ?? 0, place[i]); n[line[i], default: 0] += 1 }; return top.allSatisfy { n[$0.key] == $0.value + 1 } }
    return full(column, row) || full(row, column) }

  public var gaps: [Gap] {
    let all = boxes.reduce(CGRect.null) { $0.union($1) }
    func between(_ l: [ClosedRange<CGFloat>], _ across: Bool) -> [Gap] { l.indices.dropLast().map { i in let a = l[i].upperBound, b = l[i + 1].lowerBound, lo = min(a, b), n = abs(b - a)
      // Beside a gap in a single line, only as high as both neighbours are.
      var side = across ? all.minY...all.maxY : all.minX...all.maxX
      if !isGrid { let u = boxes[(across ? column : row).firstIndex(of: i)!], v = boxes[(across ? column : row).firstIndex(of: i + 1)!], p = across ? max(u.minY, v.minY) : max(u.minX, v.minX), q = across ? min(u.maxY, v.maxY) : min(u.maxX, v.maxX); if q > p { side = p...q } }
      return Gap(across: across, after: i, size: b - a, area: across ? CGRect(x: lo, y: side.lowerBound, width: n, height: side.long) : CGRect(x: side.lowerBound, y: lo, width: side.long, height: n)) } }
    return between(columns, true) + between(rows, false) }
  /// The gap in one direction, or nil when the gaps differ.
  public func gap(across: Bool) -> CGFloat? {
    let l = across ? columns : rows, g = zip(l, l.dropFirst()).map { $1.lowerBound - $0.upperBound }; guard let a = g.first else { return nil }
    if g.allSatisfy({ abs($0 - a) < 0.05 }) { return (a * 100).rounded() / 100 }
    // On whole points not every gap can be the same. Up to one point apart they count as equal, and the most frequent one is said: https://help.figma.com/hc/en-us/articles/360039956914
    guard let lo = g.min(), let hi = g.max(), hi - lo < 1.005 else { return nil }; return Self.most(g.map { ($0 * 100).rounded() / 100 })?.value }
  /// The value there is most of, the smallest of those when several are as frequent.
  private static func most(_ l: [CGFloat]) -> (value: CGFloat, count: Int)? { var n: [CGFloat: Int] = [:]; for v in l { n[v, default: 0] += 1 }; return n.max { ($0.value, -$0.key) < ($1.value, -$1.key) }.map { ($0.key, $0.value) } }

  private func laid(_ l: [ClosedRange<CGFloat>], _ gap: CGFloat?) -> [CGFloat] {
    guard let gap else { return l.map { _ in 0 } }; var at = l[0].lowerBound, out: [CGFloat] = []
    for r in l { out.append(at - r.lowerBound); at += r.long + gap }; return out }
  /// The boxes with other gaps. The first line stays where it is; nil leaves a direction alone.
  public func spaced(across x: CGFloat?, down y: CGFloat?) -> [CGRect] {
    let dx = laid(columns, x), dy = laid(rows, y); return boxes.indices.map { boxes[$0].offsetBy(dx: dx[column[$0]], dy: dy[row[$0]]) } }

  /// The gap most of them have already, or their average where all differ, in whole points.
  private static func usual(_ l: [ClosedRange<CGFloat>]) -> CGFloat {
    let g = zip(l, l.dropFirst()).map { $1.lowerBound - $0.upperBound }; guard !g.isEmpty else { return 0 }
    if let m = most(g.map { $0.rounded() }), m.count > 1 { return m.value }
    return (g.reduce(0, +) / CGFloat(g.count)).rounded() }
  /// Whether tidying up would change nothing.
  public var isTidy: Bool { zip(tidied(), boxes).allSatisfy { abs($0.minX - $1.minX) < 0.05 && abs($0.minY - $1.minY) < 0.05 } }
  /// Equal gaps. In rows and columns the lines get straight too, along the side the boxes already share best. A single row or column keeps its boxes as high or as far left as they stand.
  /// "When you use tidy up on a one-dimensional selection, Figma won't automatically align the objects along both axes": https://help.figma.com/hc/en-us/articles/360039956914
  public func tidied() -> [CGRect] { Self.tidy(boxes, self) }
  private static func tidy(_ b: [CGRect], _ s: Spacing) -> [CGRect] {
    var out = b
    /// 0 start, 0.5 middle, 1 end: the one with the least left to do.
    func best(_ l: [ClosedRange<CGFloat>]) -> CGFloat { [0, 0.5, 1].min { off(l, $0) < off(l, $1) }! }
    func off(_ l: [ClosedRange<CGFloat>], _ k: CGFloat) -> CGFloat { let v = l.map { $0.lowerBound + $0.long * k }; return (v.max() ?? 0) - (v.min() ?? 0) }
    if s.isGrid { for r in s.rows.indices { let i = b.indices.filter { s.row[$0] == r }, k = best(i.map { out[$0].minY...out[$0].maxY }), lo = i.map { out[$0].minY }.min()!, hi = i.map { out[$0].maxY }.max()!
      for j in i { out[j].origin.y = lo + (hi - lo - out[j].height) * k } } }
    if s.isGrid { for c in s.columns.indices { let i = b.indices.filter { s.column[$0] == c }, k = best(i.map { out[$0].minX...out[$0].maxX }), lo = i.map { out[$0].minX }.min()!, hi = i.map { out[$0].maxX }.max()!
      for j in i { out[j].origin.x = lo + (hi - lo - out[j].width) * k } } }
    // Lines come first: a column that was crooked reaches further than one that is straight.
    let q = Spacing(out) ?? s; return q.spaced(across: q.across ? max(usual(q.columns), 0) : nil, down: q.down ? max(usual(q.rows), 0) : nil) }
  /// For boxes that stand in no lines at all: rows are read from top to bottom, then everything gets the same gap.
  public static func tidied(_ b: [CGRect]) -> [CGRect] {
    if let s = Spacing(b) { return tidy(b, s) }; guard b.count > 1 else { return b }
    var rows: [[Int]] = [], reach: [ClosedRange<CGFloat>] = []
    for i in b.indices.sorted(by: { b[$0].midY < b[$1].midY }) { let r = b[i].minY...b[i].maxY
      if let o = reach.last, min(o.upperBound, r.upperBound) - max(o.lowerBound, r.lowerBound) > min(o.long, r.long) / 2 { rows[rows.count - 1].append(i); reach[reach.count - 1] = min(o.lowerBound, r.lowerBound)...max(o.upperBound, r.upperBound) } else { rows.append([i]); reach.append(r) } }
    rows = rows.map { $0.sorted { b[$0].minX < b[$1].minX } }; var gaps: [CGFloat] = []
    for r in rows { for (i, j) in zip(r, r.dropFirst()) { gaps.append(b[j].minX - b[i].maxX) } }; for (u, v) in zip(reach, reach.dropFirst()) { gaps.append(v.lowerBound - u.upperBound) }
    let fair = gaps.filter { $0 > 0 }.sorted(), gap = fair.isEmpty ? 10 : fair[fair.count / 2].rounded(), n = rows.map(\.count).max()!
    let wide = (0..<n).map { c in rows.compactMap { $0.indices.contains(c) ? b[$0[c]].width : nil }.max() ?? 0 }; var out = b, y = b.map(\.minY).min()!; let left = b.map(\.minX).min()!
    for r in rows { var x = left; for (c, i) in r.enumerated() { out[i].origin = CGPoint(x: x, y: y); x += wide[c] + gap }; y += r.map { b[$0].height }.max()! + gap }
    return out }

  /// The boxes after one of them took the place of another. In a row the others move up; in a grid the two change places.
  public func moved(_ i: Int, to j: Int) -> [CGRect] {
    guard i != j, boxes.indices.contains(i), boxes.indices.contains(j) else { return boxes }; var out = boxes
    if isGrid { let a = boxes[i], b = boxes[j]; out[i].origin = b.origin; out[j].origin = a.origin; return out }
    let across = self.across, lane = across ? column : row, l = across ? columns : rows; var order = boxes.indices.sorted { lane[$0] < lane[$1] }
    let from = lane[i], to = lane[j]; order.remove(at: from); order.insert(i, at: to)
    // The gaps stay in their order; only the boxes between them change.
    let gaps = zip(l, l.dropFirst()).map { $1.lowerBound - $0.upperBound }; var at = l[0].lowerBound
    for (k, n) in order.enumerated() { if across { out[n].origin.x = at; at += boxes[n].width } else { out[n].origin.y = at; at += boxes[n].height }; if k < gaps.count { at += gaps[k] } }
    return out }
}
private extension ClosedRange where Bound == CGFloat { var long: CGFloat { upperBound - lowerBound }; var mid: CGFloat { (lowerBound + upperBound) / 2 } }

/// Equal gaps between boxes in one direction. The outer two stay where they are. `whole`: on whole points, so gaps can differ by one, as with Snap to pixel grid.
extension Spacing {
  public static func distributed(_ b: [CGRect], across: Bool, whole: Bool) -> [CGRect] {
    guard b.count > 2 else { return b }; func lo(_ r: CGRect) -> CGFloat { across ? r.minX : r.minY }; func long(_ r: CGRect) -> CGFloat { across ? r.width : r.height }
    let order = b.indices.sorted { across ? b[$0].midX < b[$1].midX : b[$0].midY < b[$1].midY }, from = b.map(lo).min()!, to = b.map { lo($0) + long($0) }.max()!, gap = (to - from - b.reduce(0) { $0 + long($1) }) / CGFloat(b.count - 1); var at = from, out = b
    for (k, i) in order.enumerated() { var v = at; if whole, k > 0, k < b.count - 1 { v = from + (at - from).rounded() }; if across { out[i].origin.x = v } else { out[i].origin.y = v }; at += long(b[i]) + gap }
    return out }
}

extension Scene {
  /// The same move on the page for a layer, whatever its parent's own angle.
  public func shifted(_ n: Node, _ d: CGPoint) -> Edit {
    var up = n.parent?.toPage ?? .identity; up.tx = 0; up.ty = 0; let v = abs(up.a * up.d - up.b * up.c) > 1e-9 ? d.applying(up.inverted()) : d, t = n.p.transform ?? .identity
    return .move(CGPoint(x: t.tx + v.x, y: t.ty + v.y)) }
  /// Moves layers so that their boxes come where the new ones are. Those that stay aren't touched.
  public func settle(_ l: [Node], from a: [CGRect], to b: [CGRect]) throws -> Step {
    try change(l.indices.compactMap { i in let d = CGPoint(x: b[i].minX - a[i].minX, y: b[i].minY - a[i].minY); return abs(d.x) < 0.005 && abs(d.y) < 0.005 ? nil : (l[i], [shifted(l[i], d)]) }) }
  /// Layers that can be spaced by hand, with how they stand. Layers a frame lines up have their gap from it.
  public func spacing(_ nodes: [Node]) -> (layers: [Node], spacing: Spacing)? {
    let l = tops(nodes); guard l.count > 1, l.count <= 2000, l.allSatisfy({ obstacle($0) == nil && !seated($0) }), let s = Spacing(l.map(\.pageFrame)) else { return nil }; return (l, s) }

  /// "Rectangle 3": one more than the highest number a layer of that name has on the page.
  public func numbered(_ base: String, near parent: Node) -> String {
    var top = parent; while let q = top.parent { top = q }
    let want = Array(base.utf8) + [32], n = doc.columns.guid.count; var best = 0, todo = [guid(of: top.index)]
    doc.message.withUnsafeBytes { raw in let b = raw.bindMemory(to: UInt8.self)
      while let g = todo.popLast() { for i in kids[g] ?? [] {
        if i < n, doc.edits[i] == nil { let at = Int(doc.columns.name[i])
          if at >= 0, at + want.count < b.count, b[at] == want[0], want.indices.allSatisfy({ b[at + $0] == want[$0] }) { var k = at + want.count, v = 0, some = false; while k < b.count, b[k] > 47, b[k] < 58, v < 1_000_000 { v = v * 10 + Int(b[k] - 48); k += 1; some = true }; if some, k < b.count, b[k] == 0 { best = max(best, v) } }
        } else if doc.edits[i]?.isEmpty != true { let t = title(i); if t.hasPrefix(base + " "), let v = Int(t.dropFirst(base.count + 1)), v < 1_000_000 { best = max(best, v) } }
        todo.append(guid(of: i)) } } }
    return "\(base) \(best + 1)" }
}

/// What a second ⌘D repeats: how far the last copy was moved from what it was made of.
public struct CopyTrail {
  /// Where a layer stood, turned or not.
  public struct Place { let at: CGAffineTransform, size: CGSize; public init(_ n: Node) { at = n.toPage; size = n.p.size ?? .zero }
    var middle: CGPoint { CGPoint(x: size.width / 2, y: size.height / 2).applying(at) }; var angle: CGFloat { atan2(at.b, at.a) }; var mirrored: Bool { at.a * at.d - at.b * at.c < 0 } }
  private var from = CGPoint.zero, copies: Set<Int> = [], given: CGPoint?, was: [Place] = []
  public init() {}
  /// `chosen`: whether somebody decided how far, by dragging or by repeating. Otherwise only a copy that is moved or turned afterwards counts. `was`: the layers the copies were made of.
  public mutating func made(from f: CGRect, _ l: [Node], by d: CGPoint, chosen: Bool, was: [Place] = []) { from = f.origin; copies = Set(l.map(\.index)); given = chosen ? nil : d; self.was = was }
  private func mine(_ l: [Node]) -> Bool { !copies.isEmpty && l.count == copies.count && copies.isSuperset(of: l.map(\.index)) }
  /// How far the next copy goes. nil when these layers are not the last copy, or when it still stands where it was put.
  public func next(_ l: [Node], at f: CGRect) -> CGPoint? {
    guard mine(l) else { return nil }
    let d = turn(l) == nil ? CGPoint(x: f.minX - from.x, y: f.minY - from.y) : way(l); if turn(l) == nil, let g = given, abs(d.x - g.x) < 0.005, abs(d.y - g.y) < 0.005 { return nil }; return d }
  private static func middle(_ l: [Place]) -> CGPoint { let n = CGFloat(max(l.count, 1)); return l.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.middle.x / n, y: $0.y + $1.middle.y / n) } }
  /// From middle to middle: the box around a turned layer has another size, so its corner says nothing.
  private func way(_ l: [Node]) -> CGPoint { let a = Self.middle(was), b = Self.middle(l.map(Place.init)); return CGPoint(x: b.x - a.x, y: b.y - a.y) }
  /// How much further the next copy is turned, in radians, and about which point before it goes on its way. nil when the last one wasn't turned.
  public func turn(_ l: [Node]) -> (angle: CGFloat, about: CGPoint)? {
    guard mine(l), was.count == l.count else { return nil }; let now = l.map(Place.init); var a: CGFloat?
    for (p, q) in zip(was, now) { guard p.mirrored == q.mirrored else { return nil }; let d = remainder(q.angle - p.angle, 2 * .pi); if let a, abs(remainder(a - d, 2 * .pi)) > 1e-4 { return nil }; a = d }
    return a.flatMap { abs($0) > 1e-4 ? ($0, Self.middle(now)) : nil } }
}

/// Digits typed for a value in percent: 5 is 50, 0 is 100, and two in quick succession are one number.
public struct DigitTyping {
  private var last: (digit: Int, at: Double)?; public static let quick = 0.6
  public init() {}
  /// The value, and whether it takes the place of the one before.
  public mutating func type(_ d: Int, at t: Double) -> (value: Int, again: Bool) {
    if let l = last, t - l.at < Self.quick { last = nil; return (l.digit * 10 + d, true) }
    last = (d, t); return (d == 0 ? 100 : d * 10, false) }
}
