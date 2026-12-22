import Foundation
/// Minimal read-only zip reader over a memory-mapped file.
public final class Archive {
  let d: Data
  public private(set) var entries: [String: (offset: Int, size: Int, method: Int)] = [:]
  /// Images added since opening, by entry name. Read from any thread.
  private var more: [String: Data] = [:]; private let lock = NSLock()
  public var added: [String: Data] { get { lock.lock(); defer { lock.unlock() }; return more } set { lock.lock(); more = newValue; lock.unlock() } }
  func u(_ o: Int, _ n: Int) throws -> Int {
    guard o >= 0, o + n <= d.count else { throw FigError.truncated }
    return (0..<n).reduce(0) { $0 | Int(d[o + $1]) << (8 * $1) }
  }
  public init(_ url: URL) throws {
    _ = Painter.warmUp
    d = try Data(contentsOf: url, options: .mappedIfSafe)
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
  public func read(_ name: String) throws -> Data? { try view(name).map { $0.startIndex == 0 ? $0 : Data($0) } }
  /// Like `read`, but stored entries come back as a slice of the mapped file, without a copy. Slices do not start at index 0.
  public func view(_ name: String) throws -> Data? {
    guard let e = entries[name] else { return added[name] }
    let s = e.offset + 30 + (try u(e.offset + 26, 2)) + (try u(e.offset + 28, 2))
    guard s + e.size <= d.count else { throw FigError.truncated }
    let raw = d[s..<s + e.size]
    return e.method == 0 || e.size == 0 ? raw : try inflateRaw(raw)
  }
}
