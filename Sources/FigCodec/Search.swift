import Foundation

/// Finds layers by name and by their words on every page, straight from the message bytes. Nothing is decoded into layers,
/// and no lock is held: the message never changes, and edits are taken as a copy.
public final class FileSearch: @unchecked Sendable {
  public enum Kind: UInt8, Sendable { case screen, layer, text }
  public struct Hit: Sendable { public let node: Int, kind: Kind; let at: UInt32, rank: UInt8 }
  /// All matches of one page. `hits` stops at `most`; `total` does not.
  public struct Group: Sendable { public let page: Int; public var hits: [Hit] = [], total = 0 }
  public static let most = 1000

  let scene: Scene; private let message: Data, columns: Columns, pages: [Int]
  private var map: GUIDMap, heads: Scene.Heads
  private var pageOf: [Int16]                                  // index into `pages`, or -1 when not on a page people can see
  private var words: [(node: Int32, at: UInt32)] = []          // every piece of text, in node order
  private let text, instance, screenTypes: Set<Int32>
  /// Edited and added layers, whose bytes are not in the message.
  private var own: [Int: (name: String, texts: [String], page: Int16)] = [:]
  private(set) var edits: [Int: Data] = [:]
  public private(set) var ready = false

  /// Call with the document to yourself. Then call `prepare` anywhere.
  public init(_ s: Scene) {
    scene = s; message = s.doc.message; columns = s.doc.columns; pages = s.pages; map = s.byGUID; heads = s.heads; edits = s.doc.edits; pageOf = []
    func types(_ n: Set<String>) -> Set<Int32> { Set(s.typeNames.filter { n.contains($0.value) }.map { Int32(truncatingIfNeeded: $0.key) }) }
    text = types(["TEXT"]); instance = types(["INSTANCE"]); screenTypes = types(["FRAME"])
  }
  /// Takes in the edits made since. Call with the document to yourself, and not while a search runs.
  public func refresh() { map = scene.byGUID; heads = scene.heads; edits = scene.doc.edits; if ready { readEdits() } }

  private let reading = DispatchGroup()
  /// Afterwards places and pages can be asked for. The words are still being read; `find` waits for them.
  public func prepare() {
    guard !ready else { return }
    let n = columns.guid.count
    pageOf = [Int16](repeating: -2, count: n)
    for i in pageOf.indices where columns.parent[i] == 0 { pageOf[i] = -1 }
    for (k, p) in pages.enumerated() where p < n { pageOf[p] = Int16(clamping: k) }
    let canvas = Set(scene.typeNames.filter { $0.value == "CANVAS" || $0.value == "DOCUMENT" }.map { Int32(truncatingIfNeeded: $0.key) })
    for i in 0..<n where pageOf[i] == -2 && canvas.contains(columns.type[i]) { pageOf[i] = -1 }
    var way: [Int] = [], last: GUID?, lastUp = -1
    for i in 0..<n where pageOf[i] == -2 {
      var k = i; way.removeAll(keepingCapacity: true)
      while k >= 0, pageOf[k] == -2, way.count < 4096 { way.append(k); let g = columns.parent[k]; if g != last { last = g; lastUp = map[g] ?? -1 }; k = lastUp }
      let p = k >= 0 && pageOf[k] != -2 ? pageOf[k] : -1; for w in way { pageOf[w] = p }
    }
    // Where each piece of text starts. Read on several cores.
    let homes = pageOf; DispatchQueue.global(qos: .userInitiated).async(group: reading) { [self] in readWords(n, homes) }
    ready = true; readEdits()
  }
  private func readWords(_ n: Int, _ pageOf: [Int16]) {
    let step = 8192, parts = (n + step - 1) / step, lock = NSLock(); var found = [[(node: Int32, at: UInt32)]](repeating: [], count: parts)
    DispatchQueue.concurrentPerform(iterations: parts) { c in
      var out: [(node: Int32, at: UInt32)] = []
      for i in (c * step)..<min(n, (c + 1) * step) where pageOf[i] >= 0 && (text.contains(columns.type[i]) || instance.contains(columns.type[i])) {
        try? scene.node(i) { f, r in try self.texts(f, &r) { out.append((Int32(i), UInt32($0))) } } }
      lock.lock(); found[c] = out; lock.unlock()
    }
    words = Array(found.joined())
  }
  /// Calls `note` with the place of every text in one field of a layer.
  private func texts(_ f: F, _ r: inout Reader, _ note: (Int) -> Void) throws {
    func data(_ r: inout Reader) throws -> Bool { var got = false
      try scene.each(.TextData, &r) { f, r in if f == .characters { if r.pos < r.count, r.base[r.pos] != 0 { note(r.pos); got = true } } }; return got }
    switch f {
    case .textData: _ = try data(&r)
    case .symbolData: try scene.each(.SymbolData, &r) { f, r in if f == .symbolOverrides { for _ in 0..<(try r.varuint()) { try self.scene.each(.NodeChange, &r) { f, r in if f == .textData { _ = try data(&r) } } } } }
    case .componentPropAssignments:
      for _ in 0..<(try r.varuint()) { var got = false
        try scene.each(.ComponentPropAssignment, &r) { f, r in
          if got { return }
          if f == .value { try self.scene.each(.ComponentPropValue, &r) { f, r in if f == .textValue { got = try data(&r) } } }
          else if f == .varValue { try self.scene.each(.VariableData, &r) { f, r in if f == .value { try self.scene.each(.VariableAnyValue, &r) { f, r in
            if f == .textDataValue { got = try data(&r) } else if f == .textValue, r.pos < r.count, r.base[r.pos] != 0 { note(r.pos); got = true } } } } } } }
    default: break }
  }
  private func readEdits() {
    own = [:]
    for (i, d) in edits {
      var name = "", list: [String] = []
      if d.isEmpty { own[i] = ("", [], -1); continue }     // removed
      d.withUnsafeBytes { raw in guard let b = raw.bindMemory(to: UInt8.self).baseAddress else { return }; var r = Reader(b, count: raw.count)
        try? scene.each(.NodeChange, &r) { f, r in if f == .name { name = try r.string() } else { try self.texts(f, &r) { at in var q = Reader(b, count: raw.count, pos: at); if let s = try? q.string() { list.append(s) } } } } }
      var k = i, p: Int16 = -1, steps = 0
      while steps < 512 { steps += 1; if let q = pages.firstIndex(of: k) { p = Int16(clamping: q); break }; guard let up = map[heads[k].parent] else { break }; k = up }
      own[i] = (name, list, p)
    }
  }

  // Matching
  private struct Needle { let low: [UInt8], up: [UInt8] }
  private static let fold: [UInt8] = { var t = [UInt8](0...255); for i in 65...90 { t[i] = UInt8(i + 32) }; return t }()
  /// Place of the match in a zero-terminated text, or -1. A and a are the same; other letters match either case as a whole.
  @inline(__always) private static func find(_ n: Needle, _ s: UnsafePointer<UInt8>, _ f: UnsafePointer<UInt8>) -> Int {
    let a = n.low[0], b = n.up[0]; var i = 0
    while s[i] != 0 {
      let c = f[Int(s[i])]
      if c == a { var k = 1; while k < n.low.count, f[Int(s[i + k])] == n.low[k] { k += 1 }; if k == n.low.count { return i } }
      if c == b, a != b || n.low != n.up { var k = 1; while k < n.up.count, f[Int(s[i + k])] == n.up[k] { k += 1 }; if k == n.up.count { return i } }
      i += 1 }
    return -1
  }
  private static func rank(_ ns: [Needle], _ s: UnsafePointer<UInt8>, _ f: UnsafePointer<UInt8>) -> UInt8? {
    var best: UInt8 = ns.isEmpty ? 0 : 3
    for (k, n) in ns.enumerated() { let i = find(n, s, f); if i < 0 { return nil }
      if k == 0 { let whole = i == 0 && n.low.count == n.up.count && s[n.low.count] == 0; best = whole ? 0 : i == 0 ? 1 : f[Int(s[i - 1])] < 48 ? 2 : 3 } }
    return best
  }
  public static func split(_ q: String) -> [String] { q.split(whereSeparator: \.isWhitespace).map(String.init) }

  /// Every word of `query` has to appear. With `only`, other kinds are left out, and an empty query then lists all of that kind. Groups come in page order with `first` ahead. nil when `live` turned false.
  /// `page` keeps to one page, and `kinds` to those layers: with either `only` or `kinds` an empty query lists them all.
  public func find(_ query: String, only: Kind? = nil, kinds: Set<LayerKind> = [], page: Int? = nil, first: Int, live: @escaping () -> Bool) -> [Group]? {
    guard ready else { return nil }; reading.wait()
    let ns = Self.split(query).map { w in Needle(low: w.lowercased().utf8.map { Self.fold[Int($0)] }, up: w.uppercased().utf8.map { Self.fold[Int($0)] }) }
    guard !ns.isEmpty || only != nil || !kinds.isEmpty else { return [] }
    let n = columns.guid.count, step = 16384, parts = (n + step - 1) / step, lock = NSLock()
    var out = pages.indices.map { Group(page: $0) }, stopped = false
    func add(_ p: Int16, _ h: Hit, _ g: inout [Int: Group]) { if let only, h.kind != only { return }; if !kinds.isEmpty, !fits(h, kinds) { return }; let k = Int(p); if g[k] == nil { g[k] = Group(page: k) }; g[k]!.total += 1; if g[k]!.hits.count < 4 * Self.most || h.kind == .screen { g[k]!.hits.append(h) } }
    func isScreen(_ i: Int, _ parent: GUID, _ type: Int32) -> Bool { guard screenTypes.contains(type), let up = map[parent] else { return false }
      if pages.contains(up) { return true }; let t = scene.typeNames[heads[up].type]; return t == "SECTION" }
    func merge(_ g: [Int: Group]) { lock.lock(); for (k, v) in g { out[k].total += v.total; out[k].hits += v.hits }; lock.unlock() }
    message.withUnsafeBytes { raw in Self.fold.withUnsafeBufferPointer { fold in
      guard let b = raw.bindMemory(to: UInt8.self).baseAddress, let f = fold.baseAddress else { return }
      DispatchQueue.concurrentPerform(iterations: parts) { c in
        guard live() else { lock.lock(); stopped = true; lock.unlock(); return }
        let range = (c * step)..<min(n, (c + 1) * step); var g: [Int: Group] = [:]
        var lo = 0, hi = words.count; while lo < hi { let m = (lo + hi) / 2; if Int(words[m].node) < range.lowerBound { lo = m + 1 } else { hi = m } }
        for i in range where pageOf[i] >= 0 && (page == nil || Int(pageOf[i]) == page) && !pages.contains(i) {
          if !own.isEmpty, own[i] != nil { continue }
          // A text layer usually carries its own words as its name: show the words once.
          var hit: Hit?
          while lo < words.count, Int(words[lo].node) < i { lo += 1 }
          var k = lo
          while k < words.count, Int(words[k].node) == i { if hit == nil, let r = Self.rank(ns, b + Int(words[k].at), f) { hit = Hit(node: i, kind: .text, at: words[k].at, rank: r) }; k += 1 }
          let at = columns.name[i]
          if at != Columns.missing, hit == nil || instance.contains(columns.type[i]), let r = Self.rank(ns, b + Int(at), f) {
            if let h = hit { add(pageOf[i], h, &g) }
            hit = Hit(node: i, kind: isScreen(i, columns.parent[i], columns.type[i]) ? .screen : .layer, at: .max, rank: r) }
          if let h = hit { add(pageOf[i], h, &g) }
        }
        merge(g)
      }
      var g: [Int: Group] = [:]
      for (i, o) in own where o.page >= 0 && (page == nil || Int(o.page) == page) && !pages.contains(i) {
        func rank(_ s: String) -> UInt8? { var u = Array(s.utf8); u.append(0); return u.withUnsafeBufferPointer { Self.rank(ns, $0.baseAddress!, f) } }
        if let r = rank(o.name) { add(o.page, Hit(node: i, kind: isScreen(i, heads[i].parent, Int32(heads[i].type)) ? .screen : .layer, at: .max, rank: r), &g) }
        else if let (k, r) = o.texts.enumerated().lazy.compactMap({ k, s in rank(s).map { (k, $0) } }).first { add(o.page, Hit(node: i, kind: .text, at: UInt32(k), rank: r), &g) }
      }
      merge(g)
    } }
    if stopped || !live() { return nil }
    for k in out.indices { out[k].hits.sort { ($0.kind.rawValue, $0.rank, $0.node) < ($1.kind.rawValue, $1.rank, $1.node) }; if out[k].hits.count > Self.most { out[k].hits = Array(out[k].hits.prefix(Self.most)) } }
    return out.filter { $0.total > 0 }.sorted { ($0.page == first ? 0 : 1, $0.page) < ($1.page == first ? 0 : 1, $1.page) }
  }

  // Showing a match
  public func name(_ i: Int) -> String { own[i]?.name ?? heads[i].name }
  public func title(_ h: Hit) -> String { h.kind != .text ? name(h.node) : own[h.node].map { $0.texts.indices.contains(Int(h.at)) ? $0.texts[Int(h.at)] : $0.name } ?? scene.doc.text(at: h.at) }
  public func type(_ i: Int) -> String { scene.typeNames[heads[i].type] ?? "" }
  /// Node indices from the page's own layer down to `i`.
  public func path(_ i: Int) -> [Int] {
    var out = [i], k = i
    while out.count < 512, let up = map[heads[k].parent], !pages.contains(up), type(up) != "CANVAS" { out.append(up); k = up }
    return out.reversed()
  }
  public func page(_ i: Int) -> Int? { let p = own[i]?.page ?? (i < pageOf.count ? pageOf[i] : -1); return p < 0 ? nil : Int(p) }
  /// The screen a layer sits in, skipping sections. nil when the layer is a screen itself.
  public func screen(of i: Int) -> String? { path(i).dropLast().first { type($0) != "SECTION" }.map(name) }
}
