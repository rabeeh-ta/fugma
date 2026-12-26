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

/// Who is inside whom, worked out from the first pass on several cores. Safe on any thread.
struct Tree { fileprivate(set) var start: [Int32], list: [Int32]
  private struct Ends: @unchecked Sendable { let up: UnsafeMutablePointer<Int32>, at: UnsafeMutablePointer<Int32>, list: UnsafeMutablePointer<Int32> }
  init(_ message: Data, parent: [GUID], order: [UInt32], _ m: GUIDMap) {
    let n = parent.count, step = 1 << 14, parts = (n + step - 1) / step
    var up = [Int32](repeating: -1, count: n), at = [Int32](repeating: 0, count: n + 1)
    up.withUnsafeMutableBufferPointer { u in
      guard let u = u.baseAddress else { return }; let o = Ends(up: u, at: u, list: u)
      DispatchQueue.concurrentPerform(iterations: parts) { c in
        var last: GUID?, lastUp: Int32 = -1       // siblings are often written together
        for i in c * step..<min(n, (c + 1) * step) { let g = parent[i]; if g != last { last = g; lastUp = Int32(m[g] ?? -1) }; o.up[i] = lastUp } } }
    for i in 0..<n where up[i] >= 0 { at[Int(up[i]) + 1] += 1 }
    for i in 0..<n { at[i + 1] += at[i] }
    var next = at, out = [Int32](repeating: 0, count: Int(at[n]))
    for i in 0..<n where up[i] >= 0 { let p = Int(up[i]); out[Int(next[p])] = Int32(i); next[p] += 1 }
    message.withUnsafeBytes { raw in
      let b = raw.bindMemory(to: CChar.self).baseAddress!, size = raw.count
      // The first eight letters as one number settle most comparisons.
      func rank(_ x: UInt32) -> UInt64 {
        guard x != Columns.missing else { return 0 }; let p = Int(x)
        guard p + 8 <= size else { var v: UInt64 = 0, k = p; while k < size, k < p + 8, b[k] != 0 { v |= UInt64(UInt8(bitPattern: b[k])) << UInt64(56 - 8 * (k - p)); k += 1 }; return v }
        let v = UInt64(bigEndian: raw.loadUnaligned(fromByteOffset: p, as: UInt64.self)), zero = (v &- 0x0101_0101_0101_0101) & ~v & 0x8080_8080_8080_8080
        guard zero != 0 else { return v }; var k: UInt64 = 0; while (v >> (56 - 8 * k)) & 255 != 0 { k += 1 }
        return k == 0 ? 0 : (v >> (64 - 8 * k)) << (64 - 8 * k) }
      at.withUnsafeMutableBufferPointer { a in out.withUnsafeMutableBufferPointer { l in
        guard let list = l.baseAddress else { return }; let o = Ends(up: list, at: a.baseAddress!, list: list)
        DispatchQueue.concurrentPerform(iterations: parts) { c in
          var keyed: [(rank: UInt64, i: Int32)] = []
          for i in c * step..<min(n, (c + 1) * step) { let from = Int(o.at[i]), count = Int(o.at[i + 1]) - from; guard count > 1 else { continue }
            keyed.removeAll(keepingCapacity: true); var sorted = true
            func before(_ x: (rank: UInt64, i: Int32), _ y: (rank: UInt64, i: Int32)) -> Bool { x.rank != y.rank ? x.rank < y.rank : Children.before(b, order[Int(x.i)], order[Int(y.i)], x.i < y.i) }
            for k in 0..<count { let q = o.list[from + k]; keyed.append((rank(order[Int(q)]), q)); if k > 0, sorted, !before(keyed[k - 1], keyed[k]) { sorted = false } }
            if sorted { continue }; keyed.sort(by: before); for k in 0..<count { o.list[from + k] = keyed[k].i } } } } }
    }
    start = at; list = out
  }
}
/// The same, worked out beside whatever else is going on.
final class TreeAhead: @unchecked Sendable {
  private let group = DispatchGroup(); private var made: (map: GUIDMap, tree: Tree)?
  init(_ message: Data, guid: [GUID], parent: [GUID], order: [UInt32]) {
    DispatchQueue.global(qos: .userInteractive).async(group: group) { [self] in let m = GUIDMap(guid); made = (m, Tree(message, parent: parent, order: order, m)) } }
  func take() -> (map: GUIDMap, tree: Tree) { group.wait(); return made! }
  func wait() { group.wait() }
}

/// Children of every node in layer order, as one list with a start offset per parent.
struct Children {
  private var start: [Int32], list: [Int32]
  private let map: GUIDMap, doc: FigDocument
  private var changed: [GUID: [Int]] = [:]      // lists edited since opening
  init(_ d: FigDocument, _ m: GUIDMap, _ t: Tree) { map = m; doc = d; start = t.start; list = t.list }
  /// Position strings compare byte by byte. The first pass has checked that each one ends inside the message.
  @inline(__always) static func before(_ b: UnsafePointer<CChar>, _ x: UInt32, _ y: UInt32, _ tie: Bool) -> Bool {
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
  /// Whether these are values that were worked out for the layers of a copy, see `forgetLengths`.
  private let worked: Bool
  /// For the survey that compares the two: takes the lengths from the file as they were worked out there.
  nonisolated(unsafe) static var keepsLengths = false
  /// For the survey of values that only stand behind a variable, see `Supplied.swift`.
  nonisolated(unsafe) static var supplies = true
  init(_ s: Scene, _ r: RawList?, worked: Bool = false) { scene = s; raw = r; self.worked = worked }
  subscript(path: PathKey) -> Props? {
    guard let raw, !raw.entries.isEmpty else { return nil }
    if sorted == nil { sorted = raw.entries.sorted { $0.path != $1.path ? $0.path < $1.path : $0.at < $1.at } }
    let k = path.bits, l = sorted!; var lo = 0, hi = l.count
    while lo < hi { let m = (lo + hi) / 2; if l[m].path < k { lo = m + 1 } else { hi = m } }
    guard lo < l.count, l[lo].path == k else { return nil }
    if let p = ready[k] { return p }
    var out: Props?
    while lo < l.count, l[lo].path == k {
      if let p = try? scene.entry(raw, Int(l[lo].at), supply: !worked && Table.supplies) { if out == nil { out = p } else { out!.merge(p) } }
      lo += 1
    }
    if worked, !Table.keepsLengths { out?.forgetLengths() }
    if let out { ready[k] = out }
    return out
  }
  /// The same without the fields that `off` names, for a layer that stands for the one the changes were made to.
  func left(_ path: PathKey, _ off: ([String: Data]) throws -> Set<String>) throws -> Props? {
    guard let raw, let whole = self[path], let l = sorted else { return self[path] }; var out: Props?, hit = false
    for e in l where e.path == path.bits { var d = try scene.entryData(raw, Int(e.at)); let gone = try off(scene.fields("NodeChange", d))
      if !gone.isEmpty { hit = true; d = try scene.rewrite("NodeChange", d, Dictionary(uniqueKeysWithValues: gone.map { ($0, nil as Data?) })) }
      let p = try scene.read(d) { try scene.props(&$0, d) }; if out == nil { out = p } else { out!.merge(p) } }
    if hit, worked, !Table.keepsLengths { out?.forgetLengths() }; return hit ? out : whole }
}
extension Scene {
  func entry(_ l: RawList, _ at: Int, supply: Bool = false) throws -> Props {
    try (l.source ?? doc.message).withUnsafeBytes { raw in
      guard l.end <= raw.count, let b = raw.bindMemory(to: UInt8.self).baseAddress else { throw FigError.truncated }
      var r = Reader(b, count: l.end, pos: at); sawLinks = false; partly = true; defer { partly = false }; var p = try props(&r, l.source); guard supply, sawLinks else { return p }
      let f = try fields("NodeChange", Data(bytes: b + at, count: r.pos - at)), add = try supplied(f)
      // The value comes from the variable, so it doesn't take its place. A copy with one link of its own repeats all those of its component, without the values.
      if !add.isEmpty { let tied = p.binds; p.merge(try read(rewrite("NodeChange", Data([0]), add.mapValues { .some($0) })) { try props(&$0, nil) }); p.binds = tied }
      if let z = try sized(f), let w = z.w ?? p.size?.width, let h = z.h ?? p.size?.height { let said = try f["size"] == nil ? nil : p.size; p.size = CGSize(width: w, height: h); p.sizeStands = true; p.sizeSaid = said }; return p }
  }
  func entryData(_ l: RawList, _ at: Int) throws -> Data {
    try (l.source ?? doc.message).withUnsafeBytes { raw in
      guard l.end <= raw.count, let b = raw.bindMemory(to: UInt8.self).baseAddress else { throw FigError.truncated }
      var r = Reader(b, count: l.end, pos: at); _ = try props(&r, l.source); return Data(bytes: b + at, count: r.pos - at) } }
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
