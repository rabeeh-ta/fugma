import Foundation

/// Knows whether somebody beside the window is reading the design. Whoever does may hold layers from one turn to the next, and gives them to the window a moment later.
final class Reads: @unchecked Sendable {
  private let lock = NSLock(); private var now = 0, last: UInt64 = 0
  func begin() { lock.lock(); now += 1; lock.unlock() }
  func end() { lock.lock(); now -= 1; last = DispatchTime.now().uptimeNanoseconds; lock.unlock() }
  func busy(_ after: Double) -> Bool { lock.lock(); defer { lock.unlock() }; return now > 0 || last > 0 && Double(DispatchTime.now().uptimeNanoseconds - last) < after * 1e9 }
}
extension Engine {
  /// Whether another thread is reading layers, or has just finished. Until then none may be folded away: see `Folding`.
  public var isRead: Bool { reads.busy(1) }
}
