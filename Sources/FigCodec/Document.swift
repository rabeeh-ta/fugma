import Foundation
import Compression
import CZstd

/// `most` is the largest result that makes sense here. A few bytes can claim to hold gigabytes.
func inflateRaw(_ d: Data, most: Int = 1 << 28) throws -> Data {
  var cap = min(max(d.count * 8, 1 << 16), most)
  while cap <= most {
    var out = Data(count: cap)
    let n = out.withUnsafeMutableBytes { o in d.withUnsafeBytes { i in
      compression_decode_buffer(o.bindMemory(to: UInt8.self).baseAddress!, cap, i.bindMemory(to: UInt8.self).baseAddress!, d.count, nil, COMPRESSION_ZLIB) } }
    if n == 0 { throw FigError.decompress("deflate") }
    if n < cap { out.count = n; return out }
    if cap == most { break }; cap = min(cap * 2, most)
  }
  throw FigError.decompress("deflate output too large")
}
func deflateRaw(_ d: Data) throws -> Data {
  var out = Data(count: d.count + d.count / 8 + 1024)
  let n = out.withUnsafeMutableBytes { o in d.withUnsafeBytes { i in compression_encode_buffer(o.bindMemory(to: UInt8.self).baseAddress!, o.count, i.bindMemory(to: UInt8.self).baseAddress!, d.count, nil, COMPRESSION_ZLIB) } }
  guard n > 0 else { throw FigError.decompress("deflate") }; out.count = n; return out }
func zstdSize(_ d: Data, most: Int = 4 << 30) throws -> Int {
  let size = d.withUnsafeBytes { ZSTD_getFrameContentSize($0.baseAddress, d.count) }
  // Real files unpack to 4 to 12 times their size. Large claims far beyond that would only fill the memory.
  guard size < most, size <= max(256 << 20, UInt64(d.count) * 200) else { throw FigError.decompress("zstd size \(size)") }
  return Int(size)
}
func unzstd(_ d: Data, most: Int = 4 << 30) throws -> Data {
  let size = try zstdSize(d, most: most)
  return try d.withUnsafeBytes { i in
    var out = Data(count: size)
    let n = out.withUnsafeMutableBytes { ZSTD_decompress($0.baseAddress, size, i.baseAddress, d.count) }
    guard ZSTD_isError(n) == 0, n == size else { throw FigError.decompress("zstd") }
    return out
  }
}
func zstd(_ d: Data) throws -> Data {
  var out = Data(count: ZSTD_compressBound(d.count))
  let cap = out.count
  let n = out.withUnsafeMutableBytes { o in d.withUnsafeBytes { ZSTD_compress(o.baseAddress, cap, $0.baseAddress, d.count, 3) } }
  guard ZSTD_isError(n) == 0 else { throw FigError.decompress("zstd compress") }
  out.count = n; return out
}

/// Keeps the original bytes and only indexes them. Untouched nodes are exported verbatim.
public final class FigDocument {
  public let version: UInt32
  public let schema: Schema
  let schemaChunk: Data
  public let message: Data
  public private(set) var nodes = Spans(), blobs = Spans()
  var columns = Columns()
  /// Replacement bytes for edited nodes, keyed by node index.
  public var edits: [Int: Data] = [:] { didSet { turn &+= 1 } }
  /// Goes up with every change, whoever makes it.
  public private(set) var turn = 0
  var nodeSection = 0..<0, blobSection = 0..<0
  /// Who is inside whom is worked out while the rest is still being read.
  private var ahead: TreeAhead?
  func takeTree() -> (map: GUIDMap, tree: Tree) { let t = (ahead ?? TreeAhead(message, guid: columns.guid, parent: columns.parent, order: columns.order)).take(); ahead = nil; return t }
  /// Outlines added since opening, as whole records. They are numbered after the ones in the file; an empty one is not written unless a later one needs its place.
  /// Drawing reads them from several threads.
  private var newBlobs: [Data] { get { blobLock.lock(); defer { blobLock.unlock() }; return blobList } _modify { blobLock.lock(); defer { blobLock.unlock() }; yield &blobList } }
  private var blobList: [Data] = []; private let blobLock = NSLock()
  func blobRecord(_ i: Int) -> Data? { if i < blobs.count { return i < 0 ? nil : message.subdata(in: blobs[i]) }; let l = newBlobs; return i - blobs.count < l.count ? l[i - blobs.count] : nil }
  func blobSize(_ i: Int) -> Int { if i < 0 { return 0 }; if i < blobs.count { return blobs[i].count }; let l = newBlobs; return i - blobs.count < l.count ? l[i - blobs.count].count : 0 }
  func addBlob(record d: Data) -> Int { newBlobs.append(d); return blobs.count + newBlobs.count - 1 }
  func setBlob(_ i: Int, _ d: Data) { newBlobs[i - blobs.count] = d }

  /// The same bytes and changes once more, for work the first must not hear of. Nothing is copied until one of the two changes.
  init(beside d: FigDocument) {
    version = d.version; schema = d.schema; schemaChunk = d.schemaChunk; message = d.message; nodes = d.nodes; blobs = d.blobs; columns = d.columns; edits = d.edits; nodeSection = d.nodeSection; blobSection = d.blobSection; added = d.added; blobList = d.newBlobs; used = d.used }

  public init(canvas: Data) throws {
    Trace.mark("document start")
    // `canvas` may be a slice of the mapped file, so index it from its own start and never copy the large part.
    let d = canvas, o = d.startIndex
    guard d.count > 16, d.prefix(8) == Data("fig-kiwi".utf8) else { throw FigError.badHeader }
    func u32(_ at: Int) -> Int { (0..<4).reduce(0) { $0 | Int(d[o + at + $1]) << (8 * $1) } }
    version = UInt32(u32(8))
    var pos = 12, chunks: [Data] = []
    while pos + 4 <= d.count, chunks.count < 2 {
      let n = u32(pos); pos += 4
      guard n <= d.count - pos else { throw FigError.truncated }
      chunks.append(d[(o + pos)..<(o + pos + n)]); pos += n
    }
    guard chunks.count == 2 else { throw FigError.badHeader }
    func isZstd(_ c: Data) -> Bool { c.prefix(4) == Data([0x28, 0xb5, 0x2f, 0xfd]) }
    schemaChunk = Data(chunks[0])
    schema = try Schema(isZstd(schemaChunk) ? unzstd(schemaChunk, most: 16 << 20) : inflateRaw(schemaChunk, most: 16 << 20))
    Trace.mark("schema")
    let spot = chunks[1].count > 1 << 20 ? Kept.place(chunks[1]) : nil
    if let k = Kept.find(chunks[1], spot), k.lists.count == 10 {     // checked, and made by this same code
      let l = k.lists, at = Kept.list(l[0], Int.self); message = k.message; var c = Columns()
      nodes = Spans(starts: Kept.list(l[1], UInt32.self)); blobs = Spans(starts: Kept.list(l[2], UInt32.self)); nodeSection = at[0]..<at[1]; blobSection = at[2]..<at[3]
      c.guid = Kept.list(l[3], GUID.self); c.parent = Kept.list(l[4], GUID.self); c.type = Kept.list(l[5], Int32.self); c.order = Kept.list(l[6], UInt32.self); c.name = Kept.list(l[7], UInt32.self)
      ahead = TreeAhead(message, guid: c.guid, parent: c.parent, order: c.order); c.keys = zip(Kept.list(l[8], UInt32.self), Kept.list(l[9], Int32.self)).map { ($0, $1) }; columns = c; Trace.mark("taken from the caches folder"); return
    }
    let size = isZstd(chunks[1]) ? try zstdSize(chunks[1]) : 0
    guard size > 1 << 16 else {
      message = try isZstd(chunks[1]) ? unzstd(chunks[1]) : inflateRaw(chunks[1])
      guard message.count < 4 << 30 else { throw FigError.decompress("size") }
      let all = message.count
      try message.withUnsafeBytes { raw in
        guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { throw FigError.truncated }
        try buildIndex(base, all) { _ in all } }
      return
    }
    // Index the message while it is still being decompressed.
    let flow = try Inflow(total: size)
    message = Data(bytesNoCopy: flow.base, count: flow.total, deallocator: .custom { p, n in Kept.free(p, n) })
    flow.fill(chunks[1])
    do { try buildIndex(flow.base, flow.total) { try flow.wait(for: $0) } } catch { try? flow.finish(cancel: true); ahead?.wait(); throw error }
    Trace.mark("indexed \(nodes.count) nodes \(blobs.count) blobs, \(flow.total) bytes")
    try flow.finish(cancel: false)
    Kept.keep(chunks[1].count, spot, message, lists)
  }

  /// Records added since opening come after the ones in the file. Their bytes are always in `edits`.
  private var added = 0
  /// The ids this file uses, for new ones.
  lazy var used = UsedIDs(message, nodes, schema.plan, (try? schema.plan.def(.NodeChange)) ?? 0)
  /// The first half for new ids, above that of every layer and one that nothing else in the file has either.
  func freeSession() -> UInt64 { var s = (columns.guid.lazy.map { $0 >> 32 }.max() ?? 0) + 1; let u = used.all.union(UsedIDs.inside(edits.values, schema.plan, (try? schema.plan.def(.NodeChange)) ?? 0)); while u.contains(Int(s)) { s += 1 }; return s }
  /// Current bytes of a record, including edits.
  func bytes(_ i: Int) -> Data { edits[i] ?? message.subdata(in: nodes[i]) }
  /// False again once every change has been undone. A layer that was added and then undone does not count.
  public var hasChanges: Bool { edits.contains { !($0.key >= nodes.count && $0.value.isEmpty) } }
  func addSlot() -> Int { added += 1; return nodes.count + added - 1 }

  /// One pass over the message: where every node and blob starts, and the few fields the document tree needs.
  /// `wait` returns how many bytes can be read, at least as many as asked for unless that is everything.
  private func buildIndex(_ base: Plan.Ptr, _ total: Int, _ wait: @escaping @Sendable (Int) throws -> Int) throws {
    guard let msg = schema.index["Message"], schema.defs[msg].kind == .message else { throw FigError.badSchema("Message") }
    let plan = schema.plan, nc = try plan.def(.NodeChange)
    guard let nt = schema.index["NodeType"] else { throw FigError.badSchema("NodeType") }
    let variable = Int32(truncatingIfNeeded: schema.defs[nt].fields.first { $0.name == "VARIABLE" }?.id ?? -1)
    func field(_ name: String) -> Int { schema.defs[msg].fields.first { $0.name == name && $0.isArray }?.id ?? -1 }
    let nodeField = field("nodeChanges"), blobField = field("blobs")
    var p = Plan.Ptr(base), end = base + (try wait(1)), c = Columns()
    // A record can run past what is ready: wait for twice as much and read it again.
    func step(_ body: (Plan.Ptr, Plan.Ptr) throws -> Plan.Ptr) throws {
      while true {
        do { p = try body(p, end); return }
        catch FigError.truncated where end < base + total { let have = end - p; end = base + (try wait(end - base + max(have, 1 << 16))) }
      }
    }
    func number() throws -> Int { var v = 0; try step { var q = $0; v = try Plan.varuint(&q, $1); return q }; return v }
    while true {
      let id = try number(); if id == 0 { break }
      let op = try plan.op(msg, id)
      guard id == nodeField || id == blobField else { try step { try plan.skip(op, $0, $1) }; continue }
      let start = p - base, n = try number(), room = min(n, 1 << 20) + 1
      var list: [UInt32] = []; list.reserveCapacity(room); list.append(UInt32(p - base))
      guard n <= total else { throw FigError.truncated }
      if id == blobField {
        let one = plan.one(schema.defs[msg].byID[id]!.type)
        for _ in 0..<n { try step { try plan.value(one, $0, $1, 0) }; list.append(UInt32(p - base)) }
        blobs = Spans(starts: list); blobSection = start..<(p - base); continue
      }
      guard schema.defs[msg].byID[id]!.type == nc else { throw FigError.badSchema("nodeChanges") }
      let reader = NodeReader(plan: plan, def: nc, variable: variable, base: base)
      c = Columns(); c.reserve(room)
      func plainStep() throws { var row = Columns.Row(); try step { try reader.read($0, $1, &row) }; c.append(row); list.append(UInt32(p - base)) }
      if n > 20_000 {
        // Read ahead on other cores from guessed starting points. Only positions this thread reaches itself are used.
        let ahead = ReadAhead(reader, from: p - base, total: total, wait: wait); defer { ahead.stop() }
        while c.guid.count < n, let part = ahead.next() {
          var k = 0
          while c.guid.count < n, k < part.starts.count {
            let at = UInt32(p - base)
            while k < part.starts.count, part.starts[k] < at { k += 1 }
            guard k < part.starts.count else { break }
            if part.starts[k] > at { try plainStep(); continue }
            let take = min(part.columns.guid.count - k, n - c.guid.count)
            guard take > 0 else { break }
            c.append(part.columns, k..<k + take); list += part.starts[(k + 1)...(k + take)]
            p = base + Int(list.last!); break
          }
        }
        end = base + (try wait(p - base + 1))
      }
      while c.guid.count < n { try plainStep() }
      nodes = Spans(starts: list); nodeSection = start..<(p - base)
      ahead = n > 20_000 ? TreeAhead(message, guid: c.guid, parent: c.parent, order: c.order) : nil
    }
    columns = c
  }
  /// Text that the first pass has already found to end inside the message.
  func text(at o: UInt32) -> String {
    guard o != Columns.missing else { return "" }
    return message.withUnsafeBytes { raw in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: raw.count, pos: Int(o)); return (try? r.string()) ?? "" }
  }

  /// Visits the fields of one node without materialising the others.
  public func visit(_ i: Int, _ body: (Field, inout Reader) throws -> Void) throws {
    let def = schema.index["NodeChange"]!
    try message.withUnsafeBytes { raw in
      var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: nodes[i].upperBound, pos: nodes[i].lowerBound)
      while true {
        let id = try r.varuint(); if id == 0 { return }
        let f = try schema.field(def, id)
        let start = r.pos; try body(f, &r); if r.pos == start { try schema.skip(f, &r) }
      }
    }
  }

  /// When records were changed since the file was opened, in seconds since 1970.
  var touched: [Int: UInt32] = [:]
  /// Everything that has changed. Taking one is instant, and it can be written out while editing goes on.
  public struct Changes: Sendable { let edits: [Int: Data], added: Int, blobs: [Data]
    /// When each record was changed, in seconds since 1970.
    var touched: [Int: UInt32] = [:] }
  public var changes: Changes { var b = hasChanges ? newBlobs : []; while b.last?.isEmpty == true { b.removeLast() }; return Changes(edits: edits, added: added, blobs: b, touched: touched) }
  public func encodeMessage(_ c: Changes? = nil) -> Data {
    var out = Data(capacity: message.count); try? pieces(c ?? changes) { out.append(contentsOf: $0) }; return out
  }
  public func encodeCanvas(_ c: Changes? = nil) throws -> Data {
    var out = Data("fig-kiwi".utf8)
    func put(_ v: Int) { for s in 0..<4 { out.append(UInt8(truncatingIfNeeded: v >> (8 * s))) } }
    put(Int(version)); put(schemaChunk.count); out.append(schemaChunk)
    let body = try zstd(encodeMessage(c)); put(body.count); out.append(body)
    return out
  }
}
