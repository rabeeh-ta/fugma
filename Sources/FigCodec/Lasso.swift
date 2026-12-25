import Foundation
import CoreGraphics

/// A line drawn around places, closed by the straight way back to where it began. It counts how often it goes around each place,
/// and only looks at what the newest part changes, so a long line around thousands of points is as quick as a short one.
public struct Lasso {
  public private(set) var line: [CGPoint]
  private let places: [CGPoint]; private var turns: [Int32]
  public init(around places: [CGPoint], from p: CGPoint) { self.places = places; line = [p]; turns = [Int32](repeating: 0, count: places.count) }
  /// 1 or -1 when the way from `a` to `b` passes a place on its right, going down or up.
  private static func pass(_ a: CGPoint, _ b: CGPoint, _ q: CGPoint) -> Int32 {
    let down = a.y <= q.y; guard down != (b.y <= q.y) else { return 0 }; let side = (b.x - a.x) * (q.y - a.y) - (q.x - a.x) * (b.y - a.y); return down ? (side > 0 ? 1 : 0) : (side < 0 ? -1 : 0) }
  public mutating func add(_ p: CGPoint) {
    let from = line[0], last = line[line.count - 1]; guard p != last else { return }; line.append(p)
    let low = min(from.y, last.y, p.y), high = max(from.y, last.y, p.y)
    for i in places.indices { let q = places[i]; if q.y < low || q.y > high { continue }; turns[i] += Self.pass(last, p, q) + Self.pass(p, from, q) - Self.pass(last, from, q) } }
  /// The places that lie inside, by their number.
  public var inside: [Int] { turns.indices.filter { turns[$0] != 0 } }
}
