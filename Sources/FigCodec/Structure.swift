import Foundation
import CoreGraphics

/// Adding, removing, copying and reordering layers. An empty record means "not in the file".
extension Scene {
  /// A position key strictly between two others, using the format's printable-ASCII ordering. A space is the lowest
  /// character: real files use it inside a key but never at its end.
  static func between(_ a: String, _ b: String?) -> String {
    let lo = Array(a.utf8), hi = b.map { Array($0.utf8) }
    var out: [UInt8] = [], i = 0, bounded = hi != nil
    while true {
      let l = i < lo.count ? Int(lo[i]) : 32, h = bounded ? (i < hi!.count ? Int(hi![i]) : 127) : 127
      if h - l > 1 { out.append(UInt8((l + h) / 2)); return String(decoding: out, as: UTF8.self) }
      out.append(UInt8(l)); if h != l { bounded = false }; i += 1
    }
  }
  func parentField(_ parent: GUID, _ order: String) -> Data {
    var w = Writer(); w.uint(Int(parent >> 32)); w.uint(Int(parent & 0xffffffff)); w.string(order); return w.d
  }
  func fresh() -> GUID { if nextLocal == 0 { nextSession = (doc.columns.guid.lazy.map { $0 >> 32 }.max() ?? 0) + 1 }; nextLocal += 1; return nextSession << 32 | nextLocal }
  func enlist(_ i: Int) { let h = heads[i]; if byGUID[h.guid] == nil { byGUID[h.guid] = i }; var k = kids[h.parent] ?? []; let at = k.firstIndex { h.order.utf8.lexicographicallyPrecedes(heads[$0].order.utf8) } ?? k.count; k.insert(i, at: at); kids[h.parent] = k }
  private func delist(_ i: Int) { kids[heads[i].parent]?.removeAll { $0 == i } }

  /// Adds a record and returns its index.
  func append(_ bytes: Data, _ h: Head) -> Int { let i = doc.addSlot(); doc.edits[i] = Data(); appendHead(h); if let r = recorder { note(i, r) }; doc.edits[i] = bytes; enlist(i); return i }
  func typeID(_ n: String) throws -> Int { guard let v = doc.schema.defs[doc.schema.index["NodeType"]!].fields.first(where: { $0.name == n }) else { throw FigError.badSchema(n) }; return v.id }

  /// Draws a new frame, rectangle or ellipse on top of `parent`.
  public func create(_ type: String, name: String, in parent: Node, frame f: CGRect) throws -> Node {
    if parent.insideInstance { try fill(parent, itself: true) }; let pg = holder(parent), id = fresh(), order = Self.between((kids[pg] ?? []).last.map { heads[$0].order } ?? "", nil)
    var g = Writer(), ty = Writer(), nm = Writer(), sz = Writer(), tr = Writer(), one = Writer()
    g.uint(Int(id >> 32)); g.uint(Int(id & 0xffffffff)); ty.uint(try typeID(type)); nm.string(name); sz.float(f.width); sz.float(f.height); one.float(1)
    for v in [1, 0, f.minX, 0, 1, f.minY] as [CGFloat] { tr.float(v) }
    let bare = type == "SLICE"
    var color = Writer(); for v: CGFloat in type == "FRAME" ? [1, 1, 1, 1] : [0.85, 0.85, 0.85, 1] { color.float(v) }
    let paint = try rewrite("Paint", Data([0]), ["type": Data([0]), "color": color.d, "opacity": one.d, "visible": Data([1]), "blendMode": Data([1])])
    let bytes = try rewrite("NodeChange", Data([0]), ["guid": g.d, "phase": Data([0]), "parentIndex": parentField(pg, order), "type": ty.d, "name": nm.d, "visible": Data([1]), "opacity": one.d,
      "size": sz.d, "transform": tr.d, "strokeWeight": bare ? nil : one.d, "strokeAlign": bare ? nil : Data([1]), "strokeJoin": bare ? nil : Data([0]), "fillPaints": bare ? nil : Data([1]) + paint, "frameMaskDisabled": type == "FRAME" ? Data([0]) : nil as Data?])
    if let r = recorder { note(list: parent, r); if arranges(parent) { watch([parent], r); r.arriving.append(parent) } }
    let i = append(bytes, Head(guid: id, parent: pg, order: order, type: try typeID(type), name: name))
    let n = try layer(i); parent.children.append(n); followed(parent.index, parent); return n
  }
  func family(_ i: Int) -> [Int] {
    var out = [i], todo = Array((kids[guid(of: i)] ?? []).reversed())
    while out.count <= heads.count, let k = todo.popLast() { out.append(k); if let l = kids[guid(of: k)] { todo.append(contentsOf: l.reversed()) } }
    return out }
  public func canCopy(_ n: Node) -> Bool { !n.insideInstance && n.p.type != "CANVAS" && !family(n.index).contains { ["SYMBOL", "SECTION"].contains(kind($0)) } }

  /// Copies a layer and everything in it, placed directly above the original.
  public func duplicate(_ n: Node, offset: CGPoint) throws -> Node {
    guard canCopy(n), let parent = n.parent else { throw FigError.badSchema("copy") }
    let all = family(n.index), map = Dictionary(uniqueKeysWithValues: all.map { (heads[$0].guid, fresh()) }), root = heads[n.index]
    let sib = kids[root.parent] ?? [], at = sib.firstIndex(of: n.index)!, order = Self.between(root.order, at + 1 < sib.count ? heads[sib[at + 1]].order : nil)
    var first = -1; if let r = recorder { note(list: parent, r) }
    for i in all {
      var h = heads[i]; let top = i == n.index; h.guid = map[h.guid]!; h.parent = top ? h.parent : map[h.parent]!; if top { h.order = order }
      var g = Writer(); g.uint(Int(h.guid >> 32)); g.uint(Int(h.guid & 0xffffffff))
      let k = append(try rewrite("NodeChange", doc.bytes(i), ["guid": g.d, "parentIndex": parentField(h.parent, h.order)]), h); if top { first = k }
    }
    let c = try layer(first); parent.children.insert(c, at: (parent.children.firstIndex { $0 === n } ?? parent.children.count - 1) + 1)
    if offset != .zero, let t = c.p.transform { try edit(c, .move(CGPoint(x: t.tx + offset.x, y: t.ty + offset.y))) }
    return c
  }
  /// What is needed to put a removed layer back.
  public struct Removed { let bytes: [Int: Data?]; let parent: Node; let at: Int }
  public func remove(_ n: Node) throws -> Removed {
    guard !n.insideInstance, let parent = n.parent, let at = parent.children.firstIndex(where: { $0 === n }) else { throw FigError.badSchema("remove") }
    if let r = recorder { note(list: parent, r); for i in family(n.index) { note(i, r) } }
    var old: [Int: Data?] = [:]; for i in family(n.index) { old[i] = .some(doc.edits[i]) }
    for i in old.keys { doc.edits[i] = Data() }
    delist(n.index); parent.children.remove(at: at); followed(parent.index, parent); return Removed(bytes: old, parent: parent, at: at)
  }
  public func putBack(_ n: Node, _ r: Removed) { for (i, b) in r.bytes { doc.edits[i] = b }; enlist(n.index); r.parent.children.insert(n, at: min(r.at, r.parent.children.count)); followed(r.parent.index, r.parent) }

  /// Moves a layer one step or all the way. Returns a snapshot for undo, or nil when already there.
  public func reorder(_ n: Node, up: Bool, all: Bool) throws -> (order: String, bytes: Data?)? {
    guard !n.insideInstance, let parent = n.parent, let sib = kids[heads[n.index].parent], let at = sib.firstIndex(of: n.index) else { return nil }
    let to = up ? (all ? sib.count - 1 : at + 1) : (all ? 0 : at - 1)
    guard to != at, sib.indices.contains(to) else { return nil }
    var rest = sib; rest.remove(at: at)
    let order = Self.between(to > 0 ? heads[rest[to - 1]].order : "", to < rest.count ? heads[rest[to]].order : nil), old = (heads[n.index].order, doc.edits[n.index])
    if let r = recorder { note(n, r); note(list: parent, r) }
    try patch(n.index, ["parentIndex": parentField(heads[n.index].parent, order)]); place(n, parent, order); return old
  }
  public func setOrder(_ n: Node, _ s: (order: String, bytes: Data?)) -> (order: String, bytes: Data?) {
    let old = (heads[n.index].order, doc.edits[n.index]); doc.edits[n.index] = s.bytes; cache[n.index] = nil; if let p = n.parent { place(n, p, s.order) }; return old
  }
  private func place(_ n: Node, _ parent: Node, _ order: String) {
    delist(n.index); setHeadOrder(n.index, order); enlist(n.index)
    let rank = Dictionary(uniqueKeysWithValues: (kids[heads[n.index].parent] ?? []).enumerated().map { ($1, $0) }); parent.children = parent.children.sorted { (rank[$0.index] ?? 0) < (rank[$1.index] ?? 0) }
  }
}
