import Foundation
import CZstd

/// A buffer that one thread fills with decompressed bytes while another reads the part that is ready.
final class Inflow: @unchecked Sendable {
  let base: UnsafeMutablePointer<UInt8>, total: Int
  private let cond = NSCondition(); private var ready = 0, failure: Error?, cancelled = false, finished = false
  init(total: Int) throws {
    guard let p = malloc(max(total, 1)) else { throw FigError.decompress("not enough memory for \(total) bytes") }
    self.total = total; base = p.assumingMemoryBound(to: UInt8.self)
  }
  /// Waits until at least `n` bytes, or everything, can be read. Returns how many are ready.
  func wait(for n: Int) throws -> Int {
    cond.lock(); defer { cond.unlock() }
    while ready < min(n, total) && failure == nil { cond.wait() }
    if let f = failure { throw f }
    return ready
  }
  private func publish(_ n: Int) -> Bool { cond.lock(); defer { cond.unlock() }; ready = n; cond.signal(); return !cancelled }
  /// Blocks until the filling thread no longer touches the buffer. Throws if it failed.
  func finish(cancel: Bool) throws {
    cond.lock(); defer { cond.unlock() }
    if cancel { cancelled = true }
    while !finished { cond.wait() }
    if let f = failure, !cancel { throw f }
  }
  func fill(_ src: Data) {
    Thread.detachNewThread { [self] in
      Thread.current.qualityOfService = .userInteractive
      var err: Error?
      do { try decompress(src) } catch { err = error }
      cond.lock(); failure = err; finished = true; cond.signal(); cond.unlock()
    }
  }
  private func decompress(_ src: Data) throws {
    guard let z = ZSTD_createDCtx() else { throw FigError.decompress("zstd") }
    defer { ZSTD_freeDCtx(z) }
    // Write straight into the final buffer instead of through a window (ZSTD_d_stableOutBuffer).
    guard ZSTD_isError(ZSTD_DCtx_setParameter(z, ZSTD_d_experimentalParam2, 1)) == 0 else { throw FigError.decompress("zstd option") }
    try src.withUnsafeBytes { raw in
      var out = ZSTD_outBuffer(dst: base, size: total, pos: 0), input = ZSTD_inBuffer(src: raw.baseAddress, size: 0, pos: 0), left = 1, told = 0
      while left != 0 {
        let before = (input.pos, out.pos)
        input.size = min(raw.count, input.pos + 1 << 18)
        left = ZSTD_decompressStream(z, &out, &input)
        guard ZSTD_isError(left) == 0, left == 0 || input.pos > before.0 || out.pos > before.1 else { throw FigError.decompress("zstd") }
        if out.pos - told >= 1 << 20 { told = out.pos; if !publish(told) { return } }
      }
      guard out.pos == total, input.pos == raw.count else { throw FigError.decompress("zstd size") }
      _ = publish(total)
    }
  }
}

/// Back-to-back records in the message, stored as one offset each.
public struct Spans: RandomAccessCollection {
  var starts: [UInt32] = [0]
  public var startIndex: Int { 0 }
  public var endIndex: Int { starts.count - 1 }
  public subscript(i: Int) -> Range<Int> { @inline(__always) get { Int(starts[i])..<Int(starts[i + 1]) } }
}
/// What the first pass learns about every node.
struct Columns {
  static let missing = UInt32.max
  var guid: [GUID] = [], parent: [GUID] = [], type: [Int32] = [], order: [UInt32] = [], name: [UInt32] = [], keys: [(at: UInt32, node: Int32)] = []
}
