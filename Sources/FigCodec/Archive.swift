import Foundation
/// Minimal read-only zip reader over a memory-mapped file.
public final class Archive {
  /// The file's bytes. After `hold` they are a copy that nobody else can change.
  var d: Data { lock.lock(); defer { lock.unlock() }; return held }
  private var held = Data(); private let file: Int32, first: stat, owned: Bool
  /// The copy was made on the same disk, so the file itself is just as good while nobody has touched it.
  private var near = false
  public private(set) var entries: [String: (offset: Int, size: Int, method: Int)] = [:]
  /// Images added since opening, by entry name. Read from any thread.
  private var more: [String: Data] = [:]; private let lock = NSLock()
  public var added: [String: Data] { get { lock.lock(); defer { lock.unlock() }; return more } set { lock.lock(); more = newValue; lock.unlock() } }
  /// A picture that is only shown so far, such as one the Paint tool has in hand. It is not in the file, so it is never saved.
  private var onLoan: (name: String, data: Data)?
  public func lend(_ name: String, _ d: Data) { lock.lock(); onLoan = (name, d); lock.unlock() }
  private func lent(_ name: String) -> Data? { lock.lock(); defer { lock.unlock() }; return onLoan.flatMap { $0.name == name ? $0.data : nil } }
  func u(_ o: Int, _ n: Int) throws -> Int { try Self.u(d, o, n) }
  private static func u(_ d: Data, _ o: Int, _ n: Int) throws -> Int {
    guard o >= 0, o + n <= d.count else { throw FigError.truncated }
    return (0..<n).reduce(0) { $0 | Int(d[o + $1]) << (8 * $1) }
  }
  public init(_ url: URL) throws {
    _ = Painter.warmUp
    // From a disk that can be pulled out, the Mac reads the file into memory instead of mapping it.
    file = open(url.path, O_RDONLY); var s = stat(), now = stat(); let there = file >= 0 && fstat(file, &s) == 0; first = s
    do { held = try Data(contentsOf: url, options: .mappedIfSafe) } catch { if file >= 0 { close(file) }; throw error }
    // Replaced just now: then there is no telling whether both are the same file, and it stays as it was read.
    owned = there && stat(url.path, &now) == 0 && now.st_ino == s.st_ino && Int(s.st_size) == held.count; let d = held
    func u(_ o: Int, _ n: Int) throws -> Int { try Self.u(d, o, n) }
    var e = d.count - 22
    while e >= 0, try u(e, 4) != 0x06054b50 { e -= 1; if d.count - e > 70000 { throw FigError.badHeader } }
    guard e >= 0 else { throw FigError.badHeader }
    var p = try u(e + 16, 4)
    for _ in 0..<(try u(e + 10, 2)) {
      guard try u(p, 4) == 0x02014b50 else { throw FigError.badHeader }
      let nl = try u(p + 28, 2), skip = try u(p + 30, 2) + u(p + 32, 2)
      guard p + 46 + nl <= d.count else { throw FigError.truncated }
      entries[String(decoding: d[(p + 46)..<(p + 46 + nl)], as: UTF8.self)] = (try u(p + 42, 4), try u(p + 20, 4), try u(p + 10, 2))
      p += 46 + nl + skip
    }
  }
  /// One without a file, for layers that come from somewhere else.
  init() { file = -1; first = stat(); owned = false }
  deinit { if file >= 0 { close(file) } }
  /// Call once the design has been read, for a file that stays open: from now on its bytes come from a copy of our own.
  /// Not before, because the Mac may still have the file itself in memory, which makes opening quick.
  func hold() {
    let n = d.count; guard owned, n > 0 else { return }
    func take(_ c: Data?) -> Bool { guard let c, c.count == n, Holding.untouched(file, since: first) else { return false }; lock.lock(); held = c; near = true; lock.unlock(); return true }
    if take(Holding.copy(file)) { return }
    DispatchQueue.global(qos: .utility).async { [weak self] in guard let f = self.map({ dup($0.file) }), f >= 0 else { return }; defer { close(f) }
      guard let c = Holding.slowCopy(f, n, { [weak self] in self != nil }), let self, c.count == n, Holding.untouched(f, since: first) else { return }
      lock.lock(); held = c; lock.unlock() }
  }
  /// The bytes of a picture that is about to be decoded. The Mac often still has the file itself in memory, but never the fresh copy, so they come from the file,
  /// by a way of reading that fails instead of crashing. Once the file has been written to, everything comes from the copy.
  func picture(_ name: String) throws -> Data? {
    lock.lock(); let near = near; lock.unlock(); guard near, let e = entries[name], e.method == 0, e.size > 0 else { return try view(name) }; let all = d
    let s = e.offset + 30 + (try Self.u(all, e.offset + 26, 2)) + (try Self.u(all, e.offset + 28, 2)); guard s + e.size <= all.count, let b = malloc(e.size) else { return try view(name) }; var at = 0
    while at < e.size { let k = pread(file, b + at, e.size - at, off_t(s + at)); if k <= 0 { break }; at += k }
    guard at == e.size, Holding.untouched(file, since: first) else { free(b); lock.lock(); self.near = false; lock.unlock(); return try view(name) }
    return Data(bytesNoCopy: b, count: e.size, deallocator: .free) }
  /// For tests: whether a picture reads the same both ways.
  public func readsAlikeForTests(_ name: String) -> Bool { (try? picture(name)) == (try? view(name)) }
  public func read(_ name: String) throws -> Data? { try view(name).map { $0.startIndex == 0 ? $0 : Data($0) } }
  /// Like `read`, but stored entries come back as a slice of the mapped file, without a copy. Slices do not start at index 0.
  public func view(_ name: String) throws -> Data? {
    guard let e = entries[name] else { return added[name] ?? lent(name) }
    let d = d, s = e.offset + 30 + (try Self.u(d, e.offset + 26, 2)) + (try Self.u(d, e.offset + 28, 2))
    guard s + e.size <= d.count else { throw FigError.truncated }
    let raw = d[s..<s + e.size]
    return e.method == 0 || e.size == 0 ? raw : try inflateRaw(raw)
  }
}
