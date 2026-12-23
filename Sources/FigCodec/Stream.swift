import Foundation
import CZstd
import zlib

/// Writing a design out in small pieces, so exporting needs almost no memory of its own.
extension FigDocument {
  /// The whole message in order: untouched stretches of the original as they are, and changed or added records in between.
  func pieces(_ c: Changes, _ send: (UnsafeRawBufferPointer) throws -> Void) throws {
    try message.withUnsafeBytes { raw in
      var at = 0
      func original(to end: Int) throws { if end > at { try send(UnsafeRawBufferPointer(rebasing: raw[at..<end])) }; at = max(at, end) }
      func own(_ d: Data) throws { if !d.isEmpty { try d.withUnsafeBytes(send) } }
      func number(_ v: Int) throws { var n = v, o = Data(); repeat { let b = UInt8(n & 127); n >>= 7; o.append(n > 0 ? b | 128 : b) } while n > 0; try own(o) }
      func putNodes() throws {
        try original(to: nodeSection.lowerBound); at = nodes.isEmpty ? nodeSection.upperBound : nodes[0].lowerBound
        try number(nodes.count + c.added - c.edits.values.filter(\.isEmpty).count)     // empty means removed
        for i in c.edits.keys.filter({ $0 < nodes.count }).sorted() { let r = nodes[i]; try original(to: r.lowerBound); try own(c.edits[i]!); at = r.upperBound }
        try original(to: nodeSection.upperBound)
        for i in nodes.count..<(nodes.count + c.added) { try own(c.edits[i] ?? Data()) }
      }
      func putBlobs() throws {
        guard !c.blobs.isEmpty, !blobSection.isEmpty else { return }
        try original(to: blobSection.lowerBound); at = blobs.isEmpty ? blobSection.upperBound : blobs[0].lowerBound
        try number(blobs.count + c.blobs.count); try original(to: blobSection.upperBound)
        for b in c.blobs { try own(b.isEmpty ? Data([0]) : b) }
      }
      if blobSection.lowerBound < nodeSection.lowerBound { try putBlobs(); try putNodes() } else { try putNodes(); try putBlobs() }
      try original(to: raw.count)
    }
  }
  /// Writes canvas.fig through `send` and returns its size. The size of the compressed part is only known at the end, so its place
  /// (byte offset and value) comes back to be filled in.
  func stream(_ c: Changes, _ send: (Data) throws -> Void) throws -> (size: Int, lengthAt: Int, length: Int) {
    var head = Data("fig-kiwi".utf8); func put(_ v: Int) { for s in 0..<4 { head.append(UInt8(truncatingIfNeeded: v >> (8 * s))) } }
    put(Int(version)); put(schemaChunk.count); head.append(schemaChunk); let at = head.count; put(0); try send(head)
    var total = 0; try pieces(c) { total += $0.count }
    guard let z = ZSTD_createCCtx() else { throw FigError.decompress("zstd memory") }; defer { ZSTD_freeCCtx(z) }
    // The full size goes into the header, because reading needs it.
    for r in [ZSTD_CCtx_setParameter(z, ZSTD_c_compressionLevel, 3), ZSTD_CCtx_setPledgedSrcSize(z, UInt64(total))] where ZSTD_isError(r) != 0 { throw FigError.decompress("zstd compress") }
    let room = max(ZSTD_CStreamOutSize(), 1 << 18); var buffer = [UInt8](repeating: 0, count: room), length = 0
    func feed(_ p: UnsafeRawPointer?, _ n: Int, _ how: ZSTD_EndDirective) throws {
      var i = ZSTD_inBuffer(src: p, size: n, pos: 0)
      while true {
        let (left, made) = buffer.withUnsafeMutableBytes { b in var o = ZSTD_outBuffer(dst: b.baseAddress, size: room, pos: 0); let r = ZSTD_compressStream2(z, &o, &i, how); return (r, o.pos) }
        guard ZSTD_isError(left) == 0 else { throw FigError.decompress("zstd compress") }
        if made > 0 { try autoreleasepool { try send(buffer.withUnsafeBytes { Data(bytes: $0.baseAddress!, count: made) }) }; length += made }
        if how == ZSTD_e_end ? left == 0 : i.pos == i.size { return } }
    }
    try pieces(c) { p in var at = 0; while at < p.count { let n = min(p.count - at, 1 << 22); try feed(p.baseAddress! + at, n, ZSTD_e_continue); at += n } }
    try feed(nil, 0, ZSTD_e_end); return (head.count + length, at, length)
  }
}

/// Checksums of stored files, worked out ahead of when they are needed.
private final class Slots: @unchecked Sendable { var v: [Checksum?]; let lock = NSLock(), group = DispatchGroup(); var stopped = false; init(_ n: Int) { v = Array(repeating: nil, count: n) } }
final class Sums {
  private let slots: Slots, at: [String: Int]; private var waited = false
  init(_ a: Archive, _ names: [String]) {
    let s = Slots(names.count); slots = s; at = Dictionary(names.enumerated().map { ($1, $0) }, uniquingKeysWith: { x, _ in x })
    DispatchQueue.global(qos: .userInitiated).async(group: s.group) { DispatchQueue.concurrentPerform(iterations: names.count) { i in
      s.lock.lock(); let quit = s.stopped; s.lock.unlock(); guard !quit, let d = try? a.view(names[i]) else { return }
      var c = Checksum(); c.add(d); s.lock.lock(); s.v[i] = c; s.lock.unlock() } }
  }
  /// nil when there is none, so it has to be worked out now.
  func take(_ n: String) -> Checksum? { guard let i = at[n] else { return nil }; if !waited { slots.group.wait(); waited = true }; return slots.v[i] }
  /// Returns once the archive is no longer being read.
  func stop() { slots.lock.lock(); slots.stopped = true; slots.lock.unlock(); slots.group.wait() }
}

/// The checksum used in archives, taken a piece at a time.
struct Checksum {
  private var v: uLong = 0; private(set) var count = 0
  var value: Int { Int(v) }
  mutating func add(_ d: Data) { d.withUnsafeBytes { add($0) } }
  mutating func add(_ b: UnsafeRawBufferPointer) { guard let p = b.baseAddress, b.count > 0 else { return }; v = crc32_z(v, p.assumingMemoryBound(to: UInt8.self), b.count); count += b.count }
  /// Takes in what comes after this, whose checksum was made on its own.
  mutating func add(_ o: Checksum) { v = crc32_combine(v, o.v, o.count); count += o.count }
}
