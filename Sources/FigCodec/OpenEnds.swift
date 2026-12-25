import Foundation
import CoreGraphics

extension Network {
  /// How many lines meet in each point.
  var meets: [Int] { var n = [Int](repeating: 0, count: points.count); for p in pieces { n[Int(p.a)] += 1; n[Int(p.b)] += 1 }; return n }
}
extension Shape {
  /// The points where open lines begin and end, a line after the other, its beginning first. A point where lines meet is no end.
  public var openEnds: [Int] {
    let n = net.meets; var seen = Set<Int>()
    return net.runs().filter { !$0.closed }.flatMap { [$0.corners.first, $0.corners.last].compactMap { $0 } }.filter { n[$0] == 1 && seen.insert($0).inserted } }
}
extension Scene {
  /// The open ends of a vector and what each looks like. Empty for anything else, and when all its lines are closed.
  public func openEnds(_ n: Node) -> [(point: Int, cap: Int)] {
    guard n.p.type == "VECTOR", let q = try? shape(n.index) else { return [] }; return q.openEnds.map { ($0, q.cap(of: $0)) } }
}
