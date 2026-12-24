import Foundation

/// Keeps the bytes of an open design there even when its file is overwritten, cut short, or on a disk that is pulled out.
/// Reading a mapped file whose bytes are gone ends the app, so what is read later comes from a copy that belongs to nobody else.
/// On the same disk the copy is made at once and takes no room. From another disk it is copied in the background, if there is room.
enum Holding {
  /// Maps a file that is already open.
  static func map(_ f: Int32, _ n: Int) -> Data? {
    guard n > 0, let p = mmap(nil, n, PROT_READ, MAP_PRIVATE, f, 0), p != MAP_FAILED else { return nil }
    return Data(bytesNoCopy: p, count: n, deallocator: .custom { p, n in munmap(p, n) }) }
  private static func same(_ a: stat, _ b: stat) -> Bool { a.st_size == b.st_size && a.st_ino == b.st_ino && a.st_mtimespec.tv_sec == b.st_mtimespec.tv_sec && a.st_mtimespec.tv_nsec == b.st_mtimespec.tv_nsec }
  /// A copy without a name of the open file `f`, or nil. It goes away when nothing reads it any more, also after a crash.
  static func copy(_ f: Int32) -> Data? {
    let name = NSTemporaryDirectory() + "tern-" + UUID().uuidString; guard fclonefileat(f, AT_FDCWD, name, 0) == 0 else { return nil }
    let g = open(name, O_RDONLY); unlink(name); guard g >= 0 else { return nil }; defer { close(g) }
    var s = stat(); guard fstat(g, &s) == 0 else { return nil }; return map(g, Int(s.st_size)) }
  /// The same, byte by byte. Reading this way fails with an error, not a crash, when the disk goes away.
  static func slowCopy(_ f: Int32, _ size: Int, _ going: () -> Bool) -> Data? {
    let dir = NSTemporaryDirectory(), free = (try? URL(fileURLWithPath: dir).resourceValues(forKeys: [.volumeAvailableCapacityKey]))?.volumeAvailableCapacity ?? 0; guard free > size + 2 << 30 else { return nil }
    var name = Array((dir + "tern-XXXXXXXX").utf8CString); let g = mkstemp(&name); guard g >= 0 else { return nil }; unlink(name); defer { close(g) }
    let part = 1 << 20, b = UnsafeMutableRawPointer.allocate(byteCount: part, alignment: 16384); defer { b.deallocate() }; var at = 0
    while at < size { guard going() else { return nil }; let k = pread(f, b, min(part, size - at), off_t(at)); guard k > 0 else { return nil }; var i = 0
      while i < k { let w = write(g, b + i, k - i); guard w > 0 else { return nil }; i += w }; at += k }
    return map(g, size) }

  /// Whether nothing was written to the open file since `then`.
  static func untouched(_ f: Int32, since then: stat) -> Bool { var s = stat(); return fstat(f, &s) == 0 && same(s, then) }
}
