import Foundation
import CZstd

/// A buffer that one thread fills with decompressed bytes while another reads the part that is ready.
final class Inflow: @unchecked Sendable {
  let base: UnsafeMutablePointer<UInt8>, total: Int
  private let cond = NSCondition(); private var ready = 0, failure: Error?, cancelled = false, finished = false
  init(total: Int) throws {
    guard let p = Kept.memory(total) else { throw FigError.decompress("not enough memory for \(total) bytes") }
    self.total = total; base = p.assumingMemoryBound(to: UInt8.self)
  }
  /// Waits until at least `n` bytes, or everything, can be read. Returns how many are ready.
  func wait(for n: Int) throws -> Int {
    cond.lock(); defer { cond.unlock() }
    while ready < min(n, total) && failure == nil { cond.wait() }
    if let f = failure { throw f }
    return ready
  }
  private func publish(_ n: Int) -> Bool { cond.lock(); defer { cond.unlock() }; ready = n; cond.broadcast(); return !cancelled }
  /// Blocks until the filling thread no longer touches the buffer. Throws if it failed.
  func finish(cancel: Bool) throws {
    cond.lock(); defer { cond.unlock() }
    if cancel { cancelled = true }
    while !finished || !claimed { cond.wait() }
    if let f = failure, !cancel { throw f }
  }
  /// The Mac hands out memory a page at a time, when it is first used, and clears it. Doing that ahead of the unpacking, on another core, saves it the wait.
  private var claimed = false, seen: UInt8 = 0
  private func claim() {
    let page = Int(getpagesize()), step = 64 * page; var at = 0, sum: UInt8 = 0
    while at < total {
      cond.lock(); let now = ready, quit = cancelled || finished; cond.unlock(); if quit { break }
      at = max(at, now); let end = min(total, at + step); while at < end { sum &+= base[at]; at += page } }
    cond.lock(); seen = sum; claimed = true; cond.broadcast(); cond.unlock()
  }
  func fill(_ src: Data) {
    DispatchQueue.global(qos: .userInteractive).async { [self] in claim() }
    Thread.detachNewThread { [self] in
      Thread.current.qualityOfService = .userInteractive
      var err: Error?
      do { try decompress(src) } catch { err = error }
      cond.lock(); failure = err; finished = true; cond.broadcast(); cond.unlock()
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
  struct Row { var guid: GUID = 0, parent: GUID = 0, type: Int32 = 0, order = missing, name = missing, key = missing }
  var guid: [GUID] = [], parent: [GUID] = [], type: [Int32] = [], order: [UInt32] = [], name: [UInt32] = [], keys: [(at: UInt32, node: Int32)] = []
  mutating func reserve(_ n: Int) { guid.reserveCapacity(n); parent.reserveCapacity(n); type.reserveCapacity(n); order.reserveCapacity(n); name.reserveCapacity(n) }
  mutating func append(_ r: Row) {
    if r.key != Self.missing { keys.append((r.key, Int32(guid.count))) }
    guid.append(r.guid); parent.append(r.parent); type.append(r.type); order.append(r.order); name.append(r.name)
  }
  mutating func append(_ o: Columns, _ r: Range<Int>) {
    let shift = guid.count - r.lowerBound
    for k in o.keys where r.contains(Int(k.node)) { keys.append((k.at, Int32(Int(k.node) + shift))) }
    guid += o.guid[r]; parent += o.parent[r]; type += o.type[r]; order += o.order[r]; name += o.name[r]
  }
}
/// Reads one node's outline and returns where it ends.
struct NodeReader: @unchecked Sendable {
  let plan: Plan, def: Int, variable: Int32, base: Plan.Ptr
  func read(_ s: Plan.Ptr, _ end: Plan.Ptr, _ row: inout Columns.Row) throws -> Plan.Ptr {
    var q = s, key = Columns.missing; row = Columns.Row()
    let text = Plan.Op(kind: .string)
    func id2() throws -> GUID { let a = try Plan.varuint(&q, end); return UInt64(a & 0xffffffff) << 32 | UInt64(try Plan.varuint(&q, end) & 0xffffffff) }
    while true {
      let id = try Plan.varuint(&q, end)
      if id == 0 { if row.type == variable { row.key = key }; return q }
      let op = try plan.op(def, id)
      switch op.tag {
      case .guid: row.guid = try id2()
      case .type: row.type = Int32(truncatingIfNeeded: try Plan.varuint(&q, end))
      case .parentIndex: row.parent = try id2(); row.order = UInt32(q - base); q = try plan.value(text, q, end, 0)
      case .name: row.name = UInt32(q - base); q = try plan.value(text, q, end, 0)
      case .key: key = UInt32(q - base); q = try plan.value(text, q, end, 0)
      default: q = try plan.skip(op, q, end)
      }
    }
  }
}
/// Nodes have no index, so each one's start is known only once the one before it has been read. These workers guess a start in
/// every few megabytes and read on from there. A guess can be wrong: the caller must check that its own position is in `starts`.
/// Reading depends on position alone, so from a shared position onwards both see the same nodes.
final class ReadAhead: @unchecked Sendable {
  struct Part { var starts: [UInt32] = [], columns = Columns() }     // starts has one more entry: where the last node ends
  static let step = 4 << 20
  private let reader: NodeReader, from: Int, total: Int, count: Int, wait: @Sendable (Int) throws -> Int
  private let cond = NSCondition(), group = DispatchGroup()
  private var claimed = 0, taken = 0, done: [Int: Part] = [:], stopped = false
  init(_ r: NodeReader, from: Int, total: Int, wait: @escaping @Sendable (Int) throws -> Int) {
    reader = r; self.from = from; self.total = total; self.wait = wait; count = (total - from + Self.step - 1) / Self.step
    let workers = min(max(ProcessInfo.processInfo.activeProcessorCount - 1, 1), 7, count)
    for _ in 0..<workers { DispatchQueue.global(qos: .userInteractive).async(group: group) { self.work() } }
  }
  /// The next stretch in file order. An empty one means the caller has to read it itself.
  func next() -> Part? {
    cond.lock(); defer { cond.unlock() }
    guard taken < count else { return nil }
    while done[taken] == nil { cond.wait() }
    defer { taken += 1 }; return done.removeValue(forKey: taken)
  }
  /// Returns once no worker touches the buffer.
  func stop() { cond.lock(); stopped = true; cond.unlock(); group.wait() }
  private var isStopped: Bool { cond.lock(); defer { cond.unlock() }; return stopped }
  private func work() {
    while true {
      cond.lock(); let k = claimed; claimed += 1; let quit = stopped; cond.unlock()
      if quit || k >= count { return }
      let part = read(from + k * Self.step, min(total, from + (k + 1) * Self.step))
      cond.lock(); done[k] = part; cond.broadcast(); cond.unlock()
    }
  }
  private func read(_ lo: Int, _ hi: Int) -> Part {
    var out = Part(), row = Columns.Row()
    guard var ready = try? wait(min(total, hi + 1 << 16)) else { return out }
    let base = reader.base; var p = base + lo, end = base + ready
    // Every node starts with its id. Accept a start when the next few nodes can be read from it too.
    func plausible(_ s: Plan.Ptr) -> Bool {
      var q = s
      for _ in 0..<3 {
        guard q < end, let op = try? reader.plan.op(reader.def, Int(q.pointee)), op.tag == .guid, let e = try? reader.read(q, end, &row) else { return false }
        q = e
      }
      return true
    }
    while p < base + hi, !plausible(p) { p += 1; if (p - base) & 0xffff == 0, isStopped { return out } }
    guard p < base + hi else { return out }
    out.starts.append(UInt32(p - base)); out.columns.reserve(8192)
    while p < base + hi {
      do { p = try reader.read(p, end, &row) }
      catch FigError.truncated where ready < total {
        guard let more = try? wait(min(total, ready + max(1 << 20, ready - (p - base)))) else { return out }
        ready = more; end = base + ready; continue
      } catch { return out }
      out.columns.append(row); out.starts.append(UInt32(p - base))
      if out.columns.guid.count & 1023 == 0, isStopped { return out }
    }
    return out
  }
}
