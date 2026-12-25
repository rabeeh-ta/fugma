import Foundation
import CoreGraphics

/// Layers with equal gaps can be changed one by one while the rest makes room: put elsewhere, copied, deleted, made larger.
extension Spacing {
  /// A place in the rows and columns, and which of the boxes stands in it. A copy names the box it was made of.
  public struct Cell: Equatable { public var from: Int, column: Int, row: Int; public init(from: Int, column: Int, row: Int) { self.from = from; self.column = column; self.row = row } }
  /// Where something is let go: between two boxes, or in the place of one.
  public enum Slot: Equatable { case line(Int), row(Int, before: Int), column(Int, before: Int), swap(Int) }

  /// The same gap everywhere, in each direction there is.
  public var isEven: Bool { (!across || gap(across: true) != nil) && (!down || gap(across: false) != nil) }
  public var cells: [Cell] { boxes.indices.map { Cell(from: $0, column: column[$0], row: row[$0]) } }
  /// The boxes of a row or column in their order.
  private func line(_ l: [Cell]) -> [Cell] { l.sorted { ($0.row, $0.column) < ($1.row, $1.column) } }

  // MARK: Where they stand

  /// Boxes laid out in other places, with the gaps there were. The first line starts where it did. Lines nothing changed in keep their size, and what stands in them stays put.
  public func placed(_ l: [Cell]) -> [CGRect] {
    let x = laid(l, true), y = laid(l, false); return l.indices.map { CGRect(origin: CGPoint(x: x[$0], y: y[$0]), size: boxes[l[$0].from].size) } }
  private func laid(_ l: [Cell], _ across: Bool) -> [CGFloat] {
    let lanes = across ? columns : rows, was = across ? column : row
    func low(_ i: Int) -> CGFloat { across ? boxes[i].minX : boxes[i].minY }
    func long(_ i: Int) -> CGFloat { across ? boxes[i].width : boxes[i].height }
    guard lanes.count > 1 else { return l.map { low($0.from) } }
    /// How a box stands in its line: 0 at the start, 0.5 in the middle, 1 at the end. One that fills it says nothing, so its neighbours are asked.
    func side(_ i: Int) -> CGFloat { func own(_ k: Int) -> CGFloat? { let r = lanes[was[k]], room = r.upperBound - r.lowerBound - long(k); return room > 0.5 ? (low(k) - r.lowerBound) / room : nil }
      return own(i) ?? boxes.indices.lazy.filter { was[$0] == was[i] }.compactMap(own).first ?? 0 }
    let gap = self.gap(across: across) ?? (lanes[1].lowerBound - lanes[0].upperBound); var out = [CGFloat](repeating: 0, count: l.count), at = lanes[0].lowerBound
    for n in Set(l.map { across ? $0.column : $0.row }).sorted() {
      let mine = l.indices.filter { (across ? l[$0].column : l[$0].row) == n }, those = mine.map { l[$0].from }.sorted(), old = was[those[0]]
      if those == boxes.indices.filter({ was[$0] == old }) { for k in mine { out[k] = at + low(l[k].from) - lanes[old].lowerBound }; at += lanes[old].upperBound - lanes[old].lowerBound }
      else { let wide = those.map(long).max()!; for k in mine { out[k] = at + (wide - long(l[k].from)) * side(l[k].from) }; at += wide }
      at += gap }
    return out }

  // MARK: Moving

  /// Takes boxes out of their places. In a row the others move left, in a column or a grid up.
  private func closed(_ l: [Cell], _ gone: Set<Int>, across way: Bool) -> [Cell] {
    let out = l.filter { gone.contains($0.from) }; return l.filter { !gone.contains($0.from) }.map { c in var c = c
      if way { c.column -= out.filter { $0.row == c.row && $0.column < c.column }.count } else { c.row -= out.filter { $0.column == c.column && $0.row < c.row }.count }; return c } }
  private var alone: Bool { across && !down }

  /// The boxes after some of them were put somewhere else, or nil when that changes nothing.
  /// In a row or column several can go together. In a grid it is one: it goes into a row or a column and the rest there makes room, or changes places with another.
  public func moved(_ some: Set<Int>, to s: Slot) -> [CGRect]? {
    guard let one = some.min(), some.allSatisfy(boxes.indices.contains) else { return nil }; var l = cells
    switch s {
    case .line(let k):
      guard !isGrid else { return nil }; let order = line(l).map(\.from), rest = order.filter { !some.contains($0) }; guard (0...rest.count).contains(k) else { return nil }
      let new = Array(rest[..<k]) + order.filter(some.contains) + Array(rest[k...]); if new == order { return nil }
      l = new.enumerated().map { Cell(from: $1, column: across ? $0 : 0, row: across ? 0 : $0) }
    case .swap(let j):
      guard isGrid, some.count == 1, j != one, boxes.indices.contains(j) else { return nil }; let a = l[one], b = l[j]; l[one].column = b.column; l[one].row = b.row; l[j].column = a.column; l[j].row = a.row
    case .row(let r, var c):
      guard isGrid, some.count == 1, rows.indices.contains(r) else { return nil }; let own = l[one]; if own.row == r, c == own.column || c == own.column + 1 { return nil }
      if own.row == r, c > own.column { c -= 1 }; l = closed(l, some, across: true); for i in l.indices where l[i].row == r && l[i].column >= c { l[i].column += 1 }; l.append(Cell(from: one, column: c, row: r))
    case .column(let c, var r):
      guard isGrid, some.count == 1, columns.indices.contains(c) else { return nil }; let own = l[one]; if own.column == c, r == own.row || r == own.row + 1 { return nil }
      if own.column == c, r > own.row { r -= 1 }; l = closed(l, some, across: false); for i in l.indices where l[i].column == c && l[i].row >= r { l[i].row += 1 }; l.append(Cell(from: one, column: c, row: r)) }
    let q = placed(l); var out = boxes; for (i, c) in l.enumerated() { out[c.from] = q[i] }; return out }

  /// What letting go at a point means, for boxes that are being dragged. `swaps`: with ⌘ a grid changes two places.
  public func slot(at p: CGPoint, for some: Set<Int>, swaps: Bool = false) -> Slot? {
    if !isGrid { let rest = line(cells).map(\.from).filter { !some.contains($0) }; return .line(rest.filter { across ? boxes[$0].midX < p.x : boxes[$0].midY < p.y }.count) }
    func far(_ r: CGRect) -> CGFloat { hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY)) }
    guard some.count == 1, let i = boxes.indices.min(by: { far(boxes[$0]) < far(boxes[$1]) }) else { return nil }; if some.contains(i) { return nil }; if swaps { return .swap(i) }
    let b = boxes[i], x = (p.x - b.midX) / max(b.width, 1), y = (p.y - b.midY) / max(b.height, 1)
    return abs(x) >= abs(y) ? .row(row[i], before: column[i] + (x < 0 ? 0 : 1)) : .column(column[i], before: row[i] + (y < 0 ? 0 : 1)) }
  /// Where the line is drawn that shows a slot, in the middle of the gap.
  public func mark(_ s: Slot, for some: Set<Int>) -> (from: CGPoint, to: CGPoint)? {
    func upright(_ before: CGRect?, _ after: CGRect?) -> (CGPoint, CGPoint)? { let g = (gap(across: true) ?? 0) / 2; guard let x = before.map({ $0.maxX + g }) ?? after.map({ $0.minX - g }) else { return nil }; let l = [before, after].compactMap { $0 }
      return (CGPoint(x: x, y: l.map(\.minY).min()!), CGPoint(x: x, y: l.map(\.maxY).max()!)) }
    func flat(_ before: CGRect?, _ after: CGRect?) -> (CGPoint, CGPoint)? { let g = (gap(across: false) ?? 0) / 2; guard let y = before.map({ $0.maxY + g }) ?? after.map({ $0.minY - g }) else { return nil }; let l = [before, after].compactMap { $0 }
      return (CGPoint(x: l.map(\.minX).min()!, y: y), CGPoint(x: l.map(\.maxX).max()!, y: y)) }
    switch s {
    case .line(let k): let l = line(cells).map(\.from).filter { !some.contains($0) }.map { boxes[$0] }; let a = k > 0 && k <= l.count ? l[k - 1] : nil, b = k < l.count ? l[k] : nil; return across ? upright(a, b) : flat(a, b)
    case .row(let r, let c): let l = boxes.indices.filter { row[$0] == r }; return upright(l.filter { column[$0] < c }.max { column[$0] < column[$1] }.map { boxes[$0] }, l.filter { column[$0] >= c }.min { column[$0] < column[$1] }.map { boxes[$0] })
    case .column(let c, let r): let l = boxes.indices.filter { column[$0] == c }; return flat(l.filter { row[$0] < r }.max { row[$0] < row[$1] }.map { boxes[$0] }, l.filter { row[$0] >= r }.min { row[$0] < row[$1] }.map { boxes[$0] })
    case .swap: return nil } }

  // MARK: Fewer, more, larger

  /// The boxes that are left when some are deleted: the rest closes up, to the left in a row, else upwards. Those that go keep their place.
  public func without(_ some: Set<Int>) -> [CGRect] { let l = closed(cells, some, across: alone), q = placed(l); var out = boxes; for (i, c) in l.enumerated() { out[c.from] = q[i] }; return out }
  /// Each of these once more: to the right of itself in a row, else below. Returns all boxes, and the copies in the order of their numbers.
  public func copied(_ some: Set<Int>) -> (boxes: [CGRect], copies: [CGRect]) {
    var l = cells, new: [Cell] = []
    for i in some.sorted() { var c = l[i]
      if alone { c.column += 1; for k in l.indices where l[k].column >= c.column { l[k].column += 1 }; for k in new.indices where new[k].column >= c.column { new[k].column += 1 } }
      else { c.row += 1; for k in l.indices where l[k].column == c.column && l[k].row >= c.row { l[k].row += 1 }; for k in new.indices where new[k].column == c.column && new[k].row >= c.row { new[k].row += 1 } }
      new.append(c) }
    let q = placed(l + new); return (Array(q[..<l.count]), Array(q[l.count...])) }

  /// The boxes after the frame around some of them went from `a` to `b`. Those before and after give way, so the gaps stay.
  /// In a row or column several grow together; what stands between them keeps its size. In a grid it is one, and its whole row and column go along.
  public func resized(_ some: Set<Int>, from a: CGRect, to b: CGRect) -> [CGRect]? {
    guard !some.isEmpty, some.allSatisfy(boxes.indices.contains), !isGrid || some.count == 1, a.width > 0, a.height > 0 else { return nil }; var out = boxes
    for i in some { let r = boxes[i], kx = b.width / a.width, ky = b.height / a.height; out[i] = CGRect(x: b.minX + (r.minX - a.minX) * kx, y: b.minY + (r.minY - a.minY) * ky, width: r.width * kx, height: r.height * ky) }
    if !isGrid, some.count > 1 {
      let order = line(cells).map(\.from), lo = order.firstIndex(where: some.contains)!, hi = order.lastIndex(where: some.contains)!, l = order[lo...hi], mine = l.filter(some.contains)
      func long(_ i: Int) -> CGFloat { across ? boxes[i].width : boxes[i].height }
      let sum = mine.reduce(0) { $0 + long($1) }, all = across ? a.width : a.height, still = all - sum, k = max((across ? b.width : b.height) - still, CGFloat(mine.count)) / max(sum, 0.01), g = gap(across: across) ?? 0; var at = across ? b.minX : b.minY
      for i in l { let n = some.contains(i) ? long(i) * k : long(i); if across { out[i].origin.x = at; out[i].size.width = n } else { out[i].origin.y = at; out[i].size.height = n }; at += n + g } }
    /// Before the first line that changed everything goes with its near edge, after the last with its far one.
    func follow(_ lanes: [ClosedRange<CGFloat>], _ at: [Int], _ low: (CGRect) -> CGFloat, _ high: (CGRect) -> CGFloat, _ by: (Int, CGFloat) -> Void) {
      guard lanes.count > 1 else { return }; let mine = some.map { at[$0] }, lo = mine.min()!, hi = mine.max()!
      let near = out.indices.filter { at[$0] == lo }.map { low(out[$0]) }.min()! - lanes[lo].lowerBound, far = out.indices.filter { at[$0] == hi }.map { high(out[$0]) }.max()! - lanes[hi].upperBound
      for i in out.indices { if at[i] < lo { by(i, near) } else if at[i] > hi { by(i, far) } } }
    follow(columns, column, { $0.minX }, { $0.maxX }) { out[$0].origin.x += $1 }; follow(rows, row, { $0.minY }, { $0.maxY }) { out[$0].origin.y += $1 }
    return out }

  // MARK: Marking

  /// What a second click marks: the whole row or column; in a grid the row, and with all of that marked already, everything.
  public func more(_ i: Int, _ marked: Set<Int>) -> Set<Int> {
    let all = Set(boxes.indices); guard isGrid else { return all }; let mine = all.filter { row[$0] == row[i] }; return marked.isSuperset(of: mine) ? all : marked.union(mine) }
}

extension Scene {
  /// Copies layers of an evenly spaced selection beside themselves. The others make room.
  public func duplicate(_ some: Set<Int>, of l: [Node], _ s: Spacing) throws -> (step: Step, made: [Node]) {
    let q = s.copied(some); var made: [Node] = []
    let step = try recorded {
      for i in some.sorted() { let r = try duplicate([l[i]], by: .zero).1; guard r.count == 1 else { throw Refusal(message: "This layer can't be copied inside the selection") }; made += r }
      _ = try settle(l, from: s.boxes, to: q.boxes); _ = try settle(made, from: some.sorted().map { s.boxes[$0] }, to: q.copies) }
    return (step, made) }
  public func delete(_ some: Set<Int>, of l: [Node], _ s: Spacing) throws -> Step {
    let q = s.without(some), rest = l.indices.filter { !some.contains($0) }
    return try recorded { _ = try delete(some.sorted().map { l[$0] }); _ = try settle(rest.map { l[$0] }, from: rest.map { s.boxes[$0] }, to: rest.map { q[$0] }) } }
}
