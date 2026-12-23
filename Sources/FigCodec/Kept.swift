import Foundation

/// Unpacking a large design takes most of the time to open it, and the unpacked bytes most of the memory. They are kept in the caches folder,
/// so the next time the design opens at once. Because they are in a file, the Mac can also let go of parts that are not in use and read them back later.
/// Everything in the file is checked before use. A design that has changed gets a new one; the ones not used for longest are removed.
public enum Kept {
  /// Where to keep them. nil, the default, keeps nothing. Set it before opening anything.
  nonisolated(unsafe) public static var folder: URL?
  /// The most all of them together may take, and what has to stay free on the disk.
  static let most = 1200 << 20, spare = 4 << 30, least = 8 << 20
  /// Change the number whenever what is written changes.
  private static let magic: UInt64 = 0x3130_5450_454b_4754, page = 16384
  private static let queue = DispatchQueue(label: "kept designs", qos: .utility)

  /// Memory for the unpacked bytes, in whole pages, so that a file can take its place.
  static func memory(_ n: Int) -> UnsafeMutableRawPointer? { let p = mmap(nil, max(n, 1), PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0); return p == MAP_FAILED ? nil : p }
  static func free(_ p: UnsafeMutableRawPointer, _ n: Int) { munmap(p, max(n, 1)) }

  /// Quick to work out and different for any two designs: every byte of a part goes in, the parts on several cores.
  static func sum(_ b: UnsafeRawBufferPointer) -> UInt64 {
    let part = 1 << 20, n = (b.count + part - 1) / part; guard n > 0 else { return 1 }
    var sums = [UInt64](repeating: 0, count: n)
    sums.withUnsafeMutableBufferPointer { o in let o = Out(p: o.baseAddress!)
      DispatchQueue.concurrentPerform(iterations: n) { k in
        let from = b.baseAddress! + k * part, size = min(part, b.count - k * part); var h = SIMD8<UInt64>(repeating: 0x9E37_79B9_7F4A_7C15 &+ UInt64(k)), i = 0
        while i + 64 <= size { h = (h ^ from.loadUnaligned(fromByteOffset: i, as: SIMD8<UInt64>.self)) &* 0x100_0000_01b3; h ^= h &>> 29; i += 64 }
        var t = UInt64(size); while i < size { t = (t ^ UInt64(from.load(fromByteOffset: i, as: UInt8.self))) &* 0x100_0000_01b3; i += 1 }
        for j in 0..<8 { t = (t ^ h[j]) &* 0xff51_afd7_ed55_8ccd; t ^= t >> 32 }; o.p[k] = t } }
    return sums.reduce(UInt64(b.count)) { let h = ($0 ^ $1) &* 0xc4ce_b9fe_1a85_ec53; return h ^ h >> 31 }
  }
  private struct Out: @unchecked Sendable { let p: UnsafeMutablePointer<UInt64> }
  /// The name of the file for a packed design.
  private static func place(_ packed: Data) -> URL? { folder.map { $0.appendingPathComponent(String(packed.withUnsafeBytes(sum), radix: 16) + ".design") } }

  /// What was kept for a packed design, if it is there and whole.
  static func find(_ packed: Data) -> (message: Data, lists: [Data])? {
    guard packed.count > 1 << 20, let u = place(packed) else { return nil }
    let f = Darwin.open(u.path, O_RDONLY); guard f >= 0 else { return nil }; defer { close(f) }
    var s = stat(); guard fstat(f, &s) == 0, s.st_size > page, let p = mmap(nil, Int(s.st_size), PROT_READ, MAP_PRIVATE, f, 0), p != MAP_FAILED else { return nil }
    let size = Int(s.st_size), all = UnsafeRawBufferPointer(start: p, count: size); func no() -> (Data, [Data])? { munmap(p, size); return nil }
    // Head: magic, size of the message, how many lists, the size of each, and a checksum of the head and of the rest.
    let head = (0..<page / 8).map { UInt64(littleEndian: all.load(fromByteOffset: $0 * 8, as: UInt64.self)) }
    guard head[0] == magic, head[2] < 64, let n = Int(exactly: head[1]), n < 4 << 30 else { return no() }
    let count = Int(head[2]), sizes = head[3..<3 + count].compactMap { Int(exactly: $0) }.filter { $0 < 1 << 32 }; guard sizes.count == count, room(page + room(n) + sizes.reduce(0) { $0 + room($1) }) == size else { return no() }
    guard sum(UnsafeRawBufferPointer(rebasing: all[0..<page - 16])) == head[page / 8 - 2], sum(UnsafeRawBufferPointer(rebasing: all[page...])) == head[page / 8 - 1] else { let r = no(); unlink(u.path); return r }
    var at = page + room(n); let lists = sizes.map { k -> Data in defer { at += room(k) }; return Data(bytes: p + at, count: k) }
    // The lists are copied out; only the message stays in the file.
    munmap(p + page + room(n), size - page - room(n)); utimes(u.path, nil); let whole = page + room(n)
    return (Data(bytesNoCopy: p + page, count: n, deallocator: .custom { q, _ in munmap(q - page, whole) }), lists)
  }
  private static func room(_ n: Int) -> Int { (n + page - 1) / page * page }

  /// Writes the unpacked bytes to a file in the background, then lets that file take the place of the memory. `message` must come from `memory`.
  static func keep(_ packed: Data, _ message: Data, _ lists: @escaping @Sendable () -> [Data]) {
    guard packed.count > 1 << 20, message.count > least, message.count < most / 2, let dir = folder, let u = place(packed) else { return }
    queue.async {
      let fm = FileManager.default; try? fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      let free = (try? dir.resourceValues(forKeys: [.volumeAvailableCapacityKey]))?.volumeAvailableCapacity ?? 0; guard free > spare + message.count else { return }
      tidy(dir, room: message.count)
      let temp = dir.appendingPathComponent(UUID().uuidString + ".part"), f = Darwin.open(temp.path, O_RDWR | O_CREAT | O_EXCL, 0o600); guard f >= 0 else { return }
      defer { close(f); unlink(temp.path) }
      _ = fcntl(f, F_NOCACHE, 1)
      let l = lists(), n = message.count; var tail = Data(); for d in l { tail.append(d); tail.append(Data(count: room(d.count) - d.count)) }
      var head = [UInt64](repeating: 0, count: page / 8); head[0] = magic; head[1] = UInt64(n); head[2] = UInt64(l.count); for (i, d) in l.enumerated() { head[3 + i] = UInt64(d.count) }
      func put(_ b: UnsafeRawBufferPointer, _ at: Int) -> Bool { var i = 0; while i < b.count { let k = pwrite(f, b.baseAddress! + i, min(4 << 20, b.count - i), off_t(at + i)); if k <= 0 { return false }; i += k }; return true }
      guard message.withUnsafeBytes({ put($0, page) }), ftruncate(f, off_t(page + room(n) + tail.count)) == 0, tail.withUnsafeBytes({ put($0, page + room(n)) }) else { return }
      let size = page + room(n) + tail.count; guard let p = mmap(nil, size, PROT_READ, MAP_PRIVATE, f, 0), p != MAP_FAILED else { return }
      let all = UnsafeRawBufferPointer(start: p, count: size), same = message.withUnsafeBytes { memcmp($0.baseAddress!, p + page, n) == 0 }     // what was written is what will be read
      head[page / 8 - 1] = sum(UnsafeRawBufferPointer(rebasing: all[page...])); munmap(p, size); guard same else { return }
      head[page / 8 - 2] = head.withUnsafeBytes { sum(UnsafeRawBufferPointer(rebasing: $0[0..<page - 16])) }
      guard head.withUnsafeBytes({ put($0, 0) }), fcntl(f, F_FULLFSYNC) != -1 || fsync(f) == 0, rename(temp.path, u.path) == 0 else { return }
      // The same bytes at the same address, now backed by the file. The change happens in one go for every thread that is reading.
      message.withUnsafeBytes { b in _ = mmap(UnsafeMutableRawPointer(mutating: b.baseAddress!), room(n), PROT_READ, MAP_PRIVATE | MAP_FIXED, f, off_t(page)) }
      Trace.mark("kept")
    }
  }
  /// Removes the ones used longest ago until there is room for another, and what a crash left behind.
  private static func tidy(_ dir: URL, room: Int) {
    let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
    var l = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: Array(keys))) ?? []).compactMap { u in (try? u.resourceValues(forKeys: keys)).map { (u, $0.contentModificationDate ?? .distantPast, $0.fileSize ?? 0) } }
    for q in l where q.0.pathExtension == "part" && q.1.timeIntervalSinceNow < -3600 { unlink(q.0.path) }
    l = l.filter { $0.0.pathExtension == "design" }.sorted { $0.1 < $1.1 }; var sum = l.reduce(room) { $0 + $1.2 }
    for q in l { if sum <= most { break }; unlink(q.0.path); sum -= q.2 }
  }
  /// For tests: waits until everything has been written.
  public static func settle() { queue.sync {} }

  static func bytes<T>(_ a: [T]) -> Data { a.withUnsafeBytes { Data($0) } }
  static func list<T>(_ d: Data, _ t: T.Type) -> [T] { [T](unsafeUninitializedCapacity: d.count / MemoryLayout<T>.stride) { b, n in n = d.count / MemoryLayout<T>.stride; d.copyBytes(to: UnsafeMutableRawBufferPointer(b)) } }
}
extension FigDocument {
  /// What the first pass found, to be written down later on another thread.
  var lists: @Sendable () -> [Data] {
    let c = columns, at = [nodeSection.lowerBound, nodeSection.upperBound, blobSection.lowerBound, blobSection.upperBound], n = nodes.starts, b = blobs.starts
    return { [Kept.bytes(at), Kept.bytes(n), Kept.bytes(b), Kept.bytes(c.guid), Kept.bytes(c.parent), Kept.bytes(c.type), Kept.bytes(c.order), Kept.bytes(c.name), Kept.bytes(c.keys.map(\.at)), Kept.bytes(c.keys.map(\.node))] }
  }
}
