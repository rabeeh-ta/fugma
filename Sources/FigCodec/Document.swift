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
func unzstd(_ d: Data) throws -> Data {
  try d.withUnsafeBytes { i in
    let size = ZSTD_getFrameContentSize(i.baseAddress, d.count)
    guard size < 4 << 30 else { throw FigError.decompress("zstd size \(size)") }
    var out = Data(count: Int(size))
    let n = out.withUnsafeMutableBytes { ZSTD_decompress($0.baseAddress, Int(size), i.baseAddress, d.count) }
    guard ZSTD_isError(n) == 0, n == Int(size) else { throw FigError.decompress("zstd") }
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
  public private(set) var nodes: [Range<Int>] = []
  public private(set) var blobs: [Range<Int>] = []
  /// Replacement bytes for edited nodes, keyed by node index.
  public var edits: [Int: Data] = [:]
  var nodeSection = 0..<0

  public init(canvas: Data) throws {
    let d = Data(canvas)
    guard d.count > 16, d.prefix(8) == Data("fig-kiwi".utf8) else { throw FigError.badHeader }
    func u32(_ o: Int) -> Int { (0..<4).reduce(0) { $0 | Int(d[o + $1]) << (8 * $1) } }
    version = UInt32(u32(8))
    var pos = 12, chunks: [Data] = []
    while pos + 4 <= d.count, chunks.count < 2 {
      let n = u32(pos); pos += 4
      guard n <= d.count - pos else { throw FigError.truncated }
      chunks.append(Data(d[pos..<pos + n])); pos += n
    }
    guard chunks.count == 2 else { throw FigError.badHeader }
    func open(_ c: Data) throws -> Data { c.prefix(4) == Data([0x28, 0xb5, 0x2f, 0xfd]) ? try unzstd(c) : try inflateRaw(c) }
    schemaChunk = chunks[0]
    schema = try Schema(open(chunks[0]))
    message = try open(chunks[1])
    try buildIndex()
  }

  /// Current bytes of a record, including edits.
  func bytes(_ i: Int) -> Data { edits[i] ?? message.subdata(in: nodes[i]) }
  /// False again once every change has been undone. A layer that was added and then undone does not count.
  public var hasChanges: Bool { edits.contains { !(nodes[$0.key].isEmpty && $0.value.isEmpty) } }
  func addSlot() -> Int { nodes.append(0..<0); return nodes.count - 1 }

  private func buildIndex() throws {
    guard let msg = schema.index["Message"] else { throw FigError.badSchema("Message") }
    try message.withUnsafeBytes { raw in
      guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { throw FigError.truncated }
      var r = Reader(base, count: raw.count)
      while true {
        let id = try r.varuint(); if id == 0 { break }
        let f = try schema.field(msg, id)
        if f.isArray, f.name == "nodeChanges" || f.name == "blobs" {
          let start = r.pos, n = try r.varuint()
          var list: [Range<Int>] = []; list.reserveCapacity(min(n, raw.count))
          for _ in 0..<n { let s = r.pos; try schema.skipOne(f.type, &r); list.append(s..<r.pos) }
          if f.name == "blobs" { blobs = list } else { nodes = list; nodeSection = start..<r.pos }
        } else { try schema.skip(f, &r) }
      }
    }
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
    var n = nodes.count - edits.values.filter(\.isEmpty).count   // empty means removed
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
