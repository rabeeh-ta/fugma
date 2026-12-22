import Foundation
import Compression
import CZstd

func inflateRaw(_ d: Data) throws -> Data {
  var cap = max(d.count * 8, 1 << 16)
  while cap <= 1 << 28 {
    var out = Data(count: cap)
    let n = out.withUnsafeMutableBytes { o in d.withUnsafeBytes { i in
      compression_decode_buffer(o.bindMemory(to: UInt8.self).baseAddress!, cap, i.bindMemory(to: UInt8.self).baseAddress!, d.count, nil, COMPRESSION_ZLIB) } }
    if n == 0 { throw FigError.decompress("deflate") }
    if n < cap { out.count = n; return out }
    cap *= 2
  }
  throw FigError.decompress("deflate output too large")
}
func zstdSize(_ d: Data) throws -> Int {
  let size = d.withUnsafeBytes { ZSTD_getFrameContentSize($0.baseAddress, d.count) }
  guard size < 4 << 30 else { throw FigError.decompress("zstd size \(size)") }
  return Int(size)
}
func unzstd(_ d: Data) throws -> Data {
  let size = try zstdSize(d)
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
  public var edits: [Int: Data] = [:]
  var nodeSection = 0..<0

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
    schema = try Schema(isZstd(schemaChunk) ? unzstd(schemaChunk) : inflateRaw(schemaChunk))
    Trace.mark("schema")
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
    message = Data(bytesNoCopy: flow.base, count: flow.total, deallocator: .free)
    flow.fill(chunks[1])
    do { try buildIndex(flow.base, flow.total, flow.wait) } catch { try? flow.finish(cancel: true); throw error }
    Trace.mark("indexed \(nodes.count) nodes \(blobs.count) blobs, \(flow.total) bytes")
    try flow.finish(cancel: false)
  }

  /// One pass over the message: where every node and blob starts, and the few fields the document tree needs.
  /// `wait` returns how many bytes can be read, at least as many as asked for unless that is everything.
  private func buildIndex(_ base: Plan.Ptr, _ total: Int, _ wait: (Int) throws -> Int) throws {
    guard let msg = schema.index["Message"], schema.defs[msg].kind == .message else { throw FigError.badSchema("Message") }
    let plan = schema.plan, nc = try plan.def(.NodeChange), text = Plan.Op(kind: .string)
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
        blobs = Spans(starts: list); continue
      }
      guard schema.defs[msg].byID[id]!.type == nc else { throw FigError.badSchema("nodeChanges") }
      c = Columns(); c.guid.reserveCapacity(room); c.parent.reserveCapacity(room); c.type.reserveCapacity(room); c.order.reserveCapacity(room); c.name.reserveCapacity(room)
      for i in 0..<n {
        var guid: GUID = 0, parent: GUID = 0, type: Int32 = 0, order = Columns.missing, name = Columns.missing, key = Columns.missing
        try step { s, end in
          var q = s; key = Columns.missing
          func id2() throws -> GUID { let a = try Plan.varuint(&q, end); return UInt64(a & 0xffffffff) << 32 | UInt64(try Plan.varuint(&q, end) & 0xffffffff) }
          while true {
            let id = try Plan.varuint(&q, end); if id == 0 { return q }
            let op = try plan.op(nc, id)
            switch op.tag {
            case .guid: guid = try id2()
            case .type: type = Int32(truncatingIfNeeded: try Plan.varuint(&q, end))
            case .parentIndex: parent = try id2(); order = UInt32(q - base); q = try plan.value(text, q, end, 0)
            case .name: name = UInt32(q - base); q = try plan.value(text, q, end, 0)
            case .key: key = UInt32(q - base); q = try plan.value(text, q, end, 0)
            default: q = try plan.skip(op, q, end)
            }
          }
        }
        list.append(UInt32(p - base))
        c.guid.append(guid); c.parent.append(parent); c.type.append(type); c.order.append(order); c.name.append(name)
        if type == variable, key != Columns.missing { c.keys.append((key, Int32(i))) }
      }
      nodes = Spans(starts: list); nodeSection = start..<(p - base)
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

  public func encodeMessage() -> Data {
    var out = Data(capacity: message.count)
    out.append(message[..<nodeSection.lowerBound])
    var n = nodes.count
    repeat { let b = UInt8(n & 127); n >>= 7; out.append(n > 0 ? b | 128 : b) } while n > 0
    for (i, r) in nodes.enumerated() { out.append(edits[i] ?? message[r]) }
    out.append(message[nodeSection.upperBound...])
    return out
  }
  public func encodeCanvas() throws -> Data {
    var out = Data("fig-kiwi".utf8)
    func put(_ v: Int) { for s in 0..<4 { out.append(UInt8(truncatingIfNeeded: v >> (8 * s))) } }
    put(Int(version)); put(schemaChunk.count); out.append(schemaChunk)
    let body = try zstd(encodeMessage()); put(body.count); out.append(body)
    return out
  }
}
