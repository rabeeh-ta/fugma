import Foundation

/// Many changed records at once, such as after exchanging one set of variables for another. Undo keeps them as long as the file is open, so they are put
/// in a file without a name, which goes away by itself. The Mac reads from it when a record is needed and can forget it when memory is short.
enum Packing {
  static let least = 8 << 20
  private final class Room { let p: UnsafeMutableRawPointer, n: Int; init(_ p: UnsafeMutableRawPointer, _ n: Int) { self.p = p; self.n = n }; deinit { munmap(p, n) } }
  /// The same records, or `l` as it is when they are few or there is no room on the disk.
  static func packed(_ l: [Int: Data]) -> [Int: Data] {
    let size = l.values.reduce(0) { $0 + $1.count }, dir = NSTemporaryDirectory(); guard size >= least else { return l }
    let free = (try? URL(fileURLWithPath: dir).resourceValues(forKeys: [.volumeAvailableCapacityKey]))?.volumeAvailableCapacity ?? 0; guard free > size + 2 << 30 else { return l }
    var name = Array((dir + "tern-XXXXXXXX").utf8CString); let f = mkstemp(&name); guard f >= 0 else { return l }; unlink(name); defer { close(f) }
    var part = Data(); part.reserveCapacity(5 << 20); var places: [(i: Int, at: Int, n: Int)] = [], at = 0
    func out() -> Bool { let ok = part.withUnsafeBytes { b in var k = 0; while k < b.count { let w = write(f, b.baseAddress! + k, b.count - k); guard w > 0 else { return false }; k += w }; return true }; part.removeAll(keepingCapacity: true); return ok }
    for (i, d) in l.sorted(by: { $0.key < $1.key }) { places.append((i, at, d.count)); part.append(d); at += d.count; if part.count > 4 << 20, !out() { return l } }
    guard out(), let p = mmap(nil, size, PROT_READ, MAP_PRIVATE, f, 0), p != MAP_FAILED else { return l }
    let room = Room(p, size); var all: [Int: Data] = [:]; all.reserveCapacity(l.count)
    for (i, at, n) in places { all[i] = n == 0 ? Data() : Data(bytesNoCopy: p + at, count: n, deallocator: .custom { _, _ in withExtendedLifetime(room) {} }) }
    return all }
}
