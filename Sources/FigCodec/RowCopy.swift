import Foundation
import CoreGraphics

/// The lists of a layer whose entries stand in rows in the panel.
public enum RowKind: String, Sendable, CaseIterable { case fill, stroke, effect, guide
  var field: String { switch self { case .fill: "fillPaints"; case .stroke: "strokePaints"; case .effect: "effects"; case .guide: "layoutGrids" } }
  var paints: PaintList? { self == .fill ? .fills : self == .stroke ? .strokes : nil }
  public var title: String { self == .guide ? "layout guide" : rawValue }
}

/// Single fills, strokes, effects or layout guides on their way to other layers, with everything that belongs to them.
public final class CopiedRows {
  public let kind: RowKind; let raw: [Data]; private weak var scene: Scene?; private var parcel: Parcel?
  init(_ k: RowKind, _ r: [Data], _ s: Scene) { kind = k; raw = r; scene = s }
  public var count: Int { raw.count }
  public func isFrom(_ s: Scene) -> Bool { scene === s }
  /// Makes them ready for another file, where variables become plain values and pictures come along. Call with the file they are from to yourself.
  public func pack(_ a: Archive) throws {
    guard parcel == nil else { return }; guard let s = scene else { throw Refusal(message: "That file is closed. Open it and copy again") }
    let id: GUID = 1 << 32 | 1, record = try s.rewrite("NodeChange", Data([0]), [kind.field: encoded(list: raw)])
    parcel = try s.parcel(Scene.Copied(records: [(index: 0, bytes: record, head: Scene.Head(guid: id, parent: 0, order: "", type: 0, name: ""))], roots: []), a) }
  func moved(to s: Scene, _ a: Archive) throws -> [Data] {
    if scene === s { return raw }; guard let p = parcel else { throw Refusal(message: "That file is closed. Open it and copy again") }
    return try s.items(kind == .effect ? "Effect" : kind == .guide ? "LayoutGrid" : "Paint", s.fields("NodeChange", s.unpacked(p, a))[kind.field]) }
}

extension EffectChange {
  /// How many of a kind one layer can have.
  public static let most = [1: 8, 0: 8, 2: 1, 3: 1, 6: 1, 7: 2, 8: 1]
  public static func fits(_ t: Int, _ l: [Effect]) -> Bool { most[t].map { m in l.filter { $0.type == t }.count < m } ?? true }
}

extension Scene {
  /// Why a layer can't have an entry of this kind, or nil.
  public func refusal(_ k: RowKind, _ n: Node) -> Refusal? {
    let t = n.p.type ?? ""; if t == "CANVAS" { return Refusal(message: "Select a layer to paste the \(k.title) on") }
    switch k {
    case .fill: return t == "LINE" ? Refusal(message: "Lines have a stroke, not a fill") : n.isGroup ? Refusal(message: "Groups have no fill. Select the layers inside") : nil
    case .stroke: return n.isGroup ? Refusal(message: "Groups have no stroke. Select the layers inside") : nil
    case .effect: return t == "SECTION" ? Refusal(message: "Sections have no effects") : nil
    case .guide: return gridRefusal(n).map { Refusal(message: $0) } } }
  private func rows(_ k: RowKind, _ n: Node) throws -> [Data] {
    if let l = k.paints { return try rawPaints(n, l) }; return k == .effect ? try rawEffects(n) : try items("LayoutGrid", own(n.index)["layoutGrids"]) }
  private func insert(_ l: [Data], _ k: RowKind, at i: Int, in n: Node) throws {
    if let p = k.paints { _ = try change([(n, [.paint(p, .insert(i, l))])]) } else if k == .effect { _ = try change([(n, [.effect(.insert(i, l))])]) } else { _ = try change(grids: n, .insert(i, l)) } }
  private func drop(_ k: RowKind, _ i: Int, of n: Node) throws {
    if let p = k.paints { _ = try change([(n, [.paint(p, .remove(i))])]) } else if k == .effect { _ = try change([(n, [.effect(.remove(i))])]) } else { _ = try change(grids: n, .remove(i)) } }

  public func copied(_ k: RowKind, _ at: [Int], of n: Node) throws -> CopiedRows {
    let l = try rows(k, n); guard !at.isEmpty, at.allSatisfy(l.indices.contains) else { throw Refusal(message: "That \(k.title) isn't there any more") }; return CopiedRows(k, at.sorted().map { l[$0] }, self) }
  /// Adds what was copied to each layer, on top of what it has, or right after the entry `after`. Layers that can't take it stay as they were.
  public func paste(_ c: CopiedRows, on l: [Node], after: Int? = nil, _ a: Archive) throws -> (step: Step, refused: [Refusal]) {
    var no: [Refusal] = []
    let s = try recorded(a) { let raw = try c.moved(to: self, a)
      for n in l { do { if let r = refusal(c.kind, n) { throw r }; let many = try rows(c.kind, n).count; try insert(raw, c.kind, at: after.map { min($0 + 1, many) } ?? many, in: n) } catch let r as Refusal { no.append(r) } }
      if no.count == l.count { throw no.first ?? Refusal(message: "Select a layer to paste the \(c.kind.title) on") } }
    return (s, no) }
  /// Each entry once more, next to itself. The places of the new ones come back.
  public func duplicate(_ k: RowKind, _ at: [Int], of l: [Node]) throws -> (step: Step, new: [Int]) {
    let order = at.sorted(); return (try recorded { for n in l { let all = try rows(k, n); for i in order.reversed() { guard all.indices.contains(i) else { throw Refusal(message: "That \(k.title) isn't there any more") }; try insert([all[i]], k, at: i + 1, in: n) } } }, order.enumerated().map { $1 + $0 + 1 }) }
  public func remove(_ k: RowKind, _ at: [Int], of l: [Node]) throws -> Step { try recorded { for n in l { for i in at.sorted(by: >) { try drop(k, i, of: n) } } } }
  /// Puts entries before the one at `to`, counted as the list is now. They keep their order.
  public func move(_ k: RowKind, _ at: [Int], to: Int, of l: [Node]) throws -> (step: Step, now: [Int]) {
    let order = at.sorted(), start = to - order.filter { $0 < to }.count
    return (try recorded { for n in l { let all = try rows(k, n); guard order.allSatisfy(all.indices.contains) else { throw Refusal(message: "That \(k.title) isn't there any more") }
      if let p = k.paints { _ = try change([(n, [.paint(p, .move(order, to))])]) } else if k == .effect { _ = try change([(n, [.effect(.move(order, to))])]) } else { _ = try change(grids: n, .move(order, to)) } } }, order.indices.map { start + $0 }) }
}
extension Array {
  /// The entries at `at` stand together before the one that was at `to`.
  mutating func shift(_ at: [Int], to: Int) { let s = Set(at.filter(indices.contains)), l = indices.filter(s.contains).map { self[$0] }, before = indices.filter { $0 < to && !s.contains($0) }.map { self[$0] }, rest = indices.filter { $0 >= to && !s.contains($0) }.map { self[$0] }; self = before + l + rest }
}
