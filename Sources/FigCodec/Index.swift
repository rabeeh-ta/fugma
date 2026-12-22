import Foundation

/// Finds a node by id. Open addressing over one array: a dictionary costs several times the memory at 500,000 nodes.
struct GUIDMap {
  private var slots: [Int32], mask: Int, guids: [GUID]
  private static let seed = UInt64.random(in: .min ... .max) | 1   // ids come from the file, so collisions must not be predictable
  @inline(__always) private static func mix(_ g: GUID) -> Int {
    let m = (g ^ seed).multipliedFullWidth(by: 0x9E3779B97F4A7C15 ^ (seed << 1)); return Int(truncatingIfNeeded: m.high ^ m.low)
  }
  init(_ g: [GUID]) {
    guids = g; var size = 16; while size < g.count * 2 { size *= 2 }
    var s = [Int32](repeating: -1, count: size); let m = size - 1
    g.withUnsafeBufferPointer { g in s.withUnsafeMutableBufferPointer { s in
      for i in g.indices {
        var k = Self.mix(g[i]) & m
        while s[k] >= 0, g[Int(s[k])] != g[i] { k = (k + 1) & m }
        s[k] = Int32(i)       // the last node with an id wins
      } } }
    slots = s; mask = m
  }
  subscript(g: GUID) -> Int? {
    var k = Self.mix(g) & mask
    while slots[k] >= 0 { if guids[Int(slots[k])] == g { return Int(slots[k]) }; k = (k + 1) & mask }
    return nil
  }
}

/// Children of every node in layer order, as one list with a start offset per parent.
struct Children {
  private var start: [Int32], list: [Int32]
  private let map: GUIDMap, doc: FigDocument
  init(_ d: FigDocument, _ m: GUIDMap) {
    map = m; doc = d
    let n = d.columns.parent.count, c = d.columns
    var up = [Int32](repeating: -1, count: n), at = [Int32](repeating: 0, count: n + 1)
    var last: GUID?, lastUp: Int32 = -1       // siblings are often written together
    for i in 0..<n {
      let g = c.parent[i]; if g != last { last = g; lastUp = Int32(m[g] ?? -1) }
      up[i] = lastUp; if lastUp >= 0 { at[Int(lastUp) + 1] += 1 }
    }
    for i in 0..<n { at[i + 1] += at[i] }
    var next = at, out = [Int32](repeating: 0, count: Int(at[n]))
    for i in 0..<n where up[i] >= 0 { let p = Int(up[i]); out[Int(next[p])] = Int32(i); next[p] += 1 }
    start = at; list = out
    d.message.withUnsafeBytes { raw in
      let b = raw.bindMemory(to: CChar.self).baseAddress!
      list.withUnsafeMutableBufferPointer { l in
        for i in 0..<n where at[i + 1] - at[i] > 1 { l[Int(at[i])..<Int(at[i + 1])].sort { Self.before(b, c.order[Int($0)], c.order[Int($1)], $0 < $1) } }
      }
    }
  }
  /// Position strings compare byte by byte. The first pass has checked that each one ends inside the message.
  @inline(__always) private static func before(_ b: UnsafePointer<CChar>, _ x: UInt32, _ y: UInt32, _ tie: Bool) -> Bool {
    if x == Columns.missing || y == Columns.missing { return x == y ? tie : x == Columns.missing }
    let r = strcmp(b + Int(x), b + Int(y)); return r == 0 ? tie : r < 0
  }
  func ordered(_ l: [Int]) -> [Int] {
    doc.message.withUnsafeBytes { raw in let b = raw.bindMemory(to: CChar.self).baseAddress!
      return l.sorted { Self.before(b, doc.columns.order[$0], doc.columns.order[$1], $0 < $1) } }
  }
  subscript(g: GUID) -> [Int]? {
    guard let i = map[g] else { return nil }
    let r = Int(start[i])..<Int(start[i + 1]); return r.isEmpty ? nil : list[r].map(Int.init)
  }
}

/// Values for the layers inside one instance, by path. Entries are found on first use and decoded only when a layer asks.
final class Table {
  private unowned let scene: Scene
  private var raw: RawList?, found: [[GUID]: [Int]] = [:], ready: [[GUID]: Props] = [:]
  init(_ s: Scene, _ r: RawList?) { scene = s; raw = r; pending = r != nil }
  private var pending: Bool
  subscript(path: [GUID]) -> Props? {
    guard let raw else { return nil }
    if pending { pending = false; found = (try? scene.paths(raw)) ?? [:] }
    if let p = ready[path] { return p }
    guard let at = found[path] else { return nil }
    var out: Props?
    for o in at { if let p = try? scene.entry(raw, o) { if out == nil { out = p } else { out!.merge(p) } } }
    if let out { ready[path] = out }
    return out
  }
}
extension Scene {
  func bytes<T>(_ l: RawList, _ at: Int, _ f: (inout Reader) throws -> T) throws -> T {
    try (l.source ?? doc.message).withUnsafeBytes { raw in
      guard l.end <= raw.count, let b = raw.bindMemory(to: UInt8.self).baseAddress else { throw FigError.truncated }
      var r = Reader(b, count: l.end, pos: at); return try f(&r) }
  }
  func entry(_ l: RawList, _ at: Int) throws -> Props { try bytes(l, at) { try self.props(&$0, l.source) } }
  /// Reads only the path of each entry. Entries without one apply to nothing.
  func paths(_ l: RawList) throws -> [[GUID]: [Int]] {
    try bytes(l, l.start) { r in
      let n = try r.varuint(); var out: [[GUID]: [Int]] = [:]; out.reserveCapacity(min(n, 1 << 12))
      for _ in 0..<n {
        let at = r.pos; var path: [GUID]?
        try self.each(.NodeChange, &r) { f, r in if f == .guidPath { try self.each(.GUIDPath, &r) { f, r in if f == .guids { path = try r.list { try $0.guid() } } } } }
        if let path { out[path, default: []].append(at) }
      }
      return out
    }
  }
}
