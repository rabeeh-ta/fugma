import Foundation

/// Finds a node by id. Open addressing over one array: a dictionary costs several times the memory at 500,000 nodes.
struct GUIDMap {
  private var slots: [Int32], mask: Int, guids: [GUID], added: [GUID: Int] = [:]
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
    get { find(g) ?? (added.isEmpty ? nil : added[g]) }
    set { added[g] = newValue }     // only for ids that are not in the file
  }
  private func find(_ g: GUID) -> Int? {
    var k = Self.mix(g) & mask
    while slots[k] >= 0 { if guids[Int(slots[k])] == g { return Int(slots[k]) }; k = (k + 1) & mask }
    return nil
  }
}

/// Children of every node in layer order, as one list with a start offset per parent.
struct Children {
  private var start: [Int32], list: [Int32]
  private let map: GUIDMap, doc: FigDocument
  private var changed: [GUID: [Int]] = [:]      // lists edited since opening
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
    get { if !changed.isEmpty, let c = changed[g] { return c.isEmpty ? nil : c }; return original(g) }
    set { changed[g] = newValue ?? [] }
  }
  private func original(_ g: GUID) -> [Int]? {
    guard let i = map[g] else { return nil }
    let r = Int(start[i])..<Int(start[i + 1]); return r.isEmpty ? nil : list[r].map(Int.init)
  }
}

/// A path of layer ids, folded into 64 bits. The seed is random, so a file cannot be built to make two paths meet.
struct PathKey {
  private static let seed = UInt64.random(in: .min ... .max)
  private(set) var bits = seed
  init() {}
  init(_ g: GUID) { append(g) }
  @inline(__always) mutating func append(_ g: GUID) {
    let m = (bits ^ g).multipliedFullWidth(by: 0x9E3779B97F4A7C15); let k = (m.high ^ m.low ^ g) &+ 0xD1B54A32D192ED03
    let q = k.multipliedFullWidth(by: 0xBF58476D1CE4E5B9 ^ Self.seed | 1); bits = q.high ^ q.low
  }
}
/// Overrides or derived values left undecoded: most belong to layers that are never drawn.
public struct RawList {
  let source: Data?                          // nil means the document's message
  let entries: [(path: UInt64, at: UInt32)], end: Int
}

/// Values for the layers inside one instance, by path, decoded only when a layer asks.
final class Table {
  private unowned let scene: Scene
  private let raw: RawList?
  private var sorted: [(path: UInt64, at: UInt32)]?, ready: [UInt64: Props] = [:]
  init(_ s: Scene, _ r: RawList?) { scene = s; raw = r }
  subscript(path: PathKey) -> Props? {
    guard let raw, !raw.entries.isEmpty else { return nil }
    if sorted == nil { sorted = raw.entries.sorted { $0.path != $1.path ? $0.path < $1.path : $0.at < $1.at } }
    let k = path.bits, l = sorted!; var lo = 0, hi = l.count
    while lo < hi { let m = (lo + hi) / 2; if l[m].path < k { lo = m + 1 } else { hi = m } }
    guard lo < l.count, l[lo].path == k else { return nil }
    if let p = ready[k] { return p }
    var out: Props?
    while lo < l.count, l[lo].path == k {
      if let p = try? scene.entry(raw, Int(l[lo].at)) { if out == nil { out = p } else { out!.merge(p) } }
      lo += 1
    }
    if let out { ready[k] = out }
    return out
  }
}
extension Scene {
  func entry(_ l: RawList, _ at: Int) throws -> Props {
    try (l.source ?? doc.message).withUnsafeBytes { raw in
      guard l.end <= raw.count, let b = raw.bindMemory(to: UInt8.self).baseAddress else { throw FigError.truncated }
      var r = Reader(b, count: l.end, pos: at); return try props(&r, l.source) }
  }
  /// Steps over a list of node changes, noting only the path and place of each. Entries without a path apply to nothing.
  func raw(_ r: inout Reader, _ src: Data?) throws -> RawList {
    let n = try r.varuint(); var out: [(path: UInt64, at: UInt32)] = []; out.reserveCapacity(min(n, r.count - r.pos, 4096))
    for _ in 0..<n {
      let at = r.pos; var path: PathKey?
      try each(.NodeChange, &r) { f, r in if f == .guidPath { try self.each(.GUIDPath, &r) { f, r in if f == .guids {
        var k = PathKey(); for _ in 0..<(try r.varuint()) { k.append(try r.guid()) }; path = k } } } }
      if let path { out.append((path.bits, UInt32(at))) }
    }
    return RawList(source: src, entries: out, end: r.pos)
  }
}
