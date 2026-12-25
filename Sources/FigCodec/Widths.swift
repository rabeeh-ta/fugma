import Foundation
import CoreGraphics
import simd

/// The way a line goes, for its width points: places are counted from 0 at its start to 1 at its end: https://help.figma.com/hc/en-us/articles/360039957634
public struct WidthWay {
  let ways: [Way]
  /// Where the points of the line lie along it.
  public private(set) var knots: [CGFloat]
  public let weight: CGFloat
  public struct Spot { public let way: Int, at: CGFloat, point: CGPoint, normal: CGPoint, away: CGFloat }
  public init(_ s: Shape) {
    let one = CGSize(width: 1, height: 1); ways = Way.all(s.net.lines(one, s.look)); weight = s.look.weight; var k: [CGFloat] = []
    if let r = s.net.runs().first { let l = r.pieces.enumerated().map { s.net.curve($1, one, from: r.corners[$0]).length }, sum = l.reduce(0, +); var at: CGFloat = 0; if sum > 0 { k = [0]; for v in l { at += v; k.append(at / sum) }; k[k.count - 1] = 1 } }; knots = k
    // Rounded corners make the way a little shorter.
    if k.count > 2, s.look.radius > 0 || !s.look.radii.isEmpty, let r = s.net.runs().first { for i in 1..<k.count - 1 { let p = s.net.points[r.corners[i]].at; if let q = nearest(CGPoint(x: CGFloat(p.x), y: CGFloat(p.y)), only: 0) { k[i] = q.at } }; knots = k } }
  public var count: Int { ways.count }
  /// The nearest place on the line.
  public func nearest(_ p: CGPoint, only: Int? = nil) -> Spot? {
    var best: Spot?; for (i, w) in ways.enumerated() where w.length > 0 && only.map({ $0 == i }) ?? true { for j in 1..<w.p.count { let a = w.p[j - 1], b = w.p[j], d = CGPoint(x: b.x - a.x, y: b.y - a.y), l = d.x * d.x + d.y * d.y; guard l > 0 else { continue }
      let t = min(max(((p.x - a.x) * d.x + (p.y - a.y) * d.y) / l, 0), 1), q = CGPoint(x: a.x + d.x * t, y: a.y + d.y * t), far = hypot(q.x - p.x, q.y - p.y); if far < best?.away ?? .infinity { let s = l.squareRoot(); best = Spot(way: i, at: (w.l[j - 1] + (w.l[j] - w.l[j - 1]) * t) / w.length, point: q, normal: CGPoint(x: -d.y / s, y: d.x / s), away: far) } } }
    return best }
  /// The place that far along, and what points to the right of the way there.
  public func spot(_ way: Int, _ at: CGFloat) -> (point: CGPoint, normal: CGPoint) { let (p, n) = ways[way].at(at * ways[way].length); return (p, n) }
  public func length(_ way: Int) -> CGFloat { ways[way].length }
  /// Whether it ends where it begins.
  public func isClosed(_ way: Int) -> Bool { ways[way].closed }
  /// Places a width point likes to be: at a point of the line, halfway between two of them, and halfway between two other width points.
  public func snaps(_ others: [CGFloat]) -> [CGFloat] { func mids(_ l: [CGFloat]) -> [CGFloat] { let s = l.sorted(); return Swift.zip(s, s.dropFirst()).map { ($0 + $1) / 2 } }; return knots + mids(knots) + mids(others) }
}

extension Shape {
  /// Where the width of the line changes, from its start to its end. None when it has one width.
  public var widths: [Rough.Stop] {
    get { (look.rough?.stops ?? []).sorted { $0.at < $1.at } }
    set { let r = look.rough?.copy() ?? Rough(); r.stops = newValue.isEmpty ? nil : newValue.sorted { $0.at < $1.at }; look.rough = r.counts ? r : nil } }
  /// How far the line reaches to both sides at a place, in parts of its weight.
  public func reach(_ at: CGFloat) -> (up: CGFloat, down: CGFloat) { let w = widths; if w.isEmpty { return (0.5, 0.5) }; let r = Rough.reach(w, at); return (r.0, r.1) }
  /// Why the width of this line can't change along the way. nil when it can.
  public var widthObstacle: Refusal? {
    if net.pieces.isEmpty { return Refusal(message: "Draw a line first") }; if net.forks { return Refusal(message: "A line that branches keeps one width") }
    if !look.dash.isEmpty { return Refusal(message: "A dashed line keeps one width") }; if look.rough?.centred == true { return Refusal(message: "A line made with a brush or drawn by hand keeps one width") }; return nil }
}
extension Scene {
  /// Gives lines other width points, as one step.
  public func setWidths(_ l: [(Node, [Rough.Stop])]) throws -> Step { try change(l.map { ($0.0, [.shape(.rough(.widths($0.1.isEmpty ? nil : $0.1)))]) }) }
}

extension Scene {
  /// A width point as it is written in a file. Nothing else writes one.
  /// `position` runs along the whole line, from 0 to 1: a line in a real file with points on both its pieces looks right that way.
  /// `segmentId` WAITS FOR A SAMPLE. That one file has 0 for points on its first piece and 2 on its second, and what is counted there isn't known. So it is 0, as for the ready-made widths.
  /// What would show it: an open line of four or more pieces with a width point on each, a closed one, and one that was made longer at its start.
  /// A point that is still as it was in the file keeps its record to the last byte, with whatever number it has. One that is only made wider or narrower where it is keeps the number. `old` are those that aren't taken yet.
  func widthPoint(_ t: Rough.Stop, _ old: inout [Data]) throws -> Data {
    func same(_ d: Data, _ l: [(String, CGFloat)]) -> Bool { guard let f = try? fields("VariableWidthPoint", d) else { return false }; return l.allSatisfy { abs((number(f[$0.0]) ?? 0) - $0.1) < 1e-5 } }
    let wide: [String: Data?] = ["ascent": encoded(max(t.up, 0)), "descent": encoded(max(t.down, 0))]
    if let i = old.firstIndex(where: { same($0, [("position", t.at), ("ascent", t.up), ("descent", t.down)]) }) { return old.remove(at: i) }
    if let i = old.firstIndex(where: { same($0, [("position", t.at)]) }) { return try rewrite("VariableWidthPoint", old.remove(at: i), wide) }
    return try rewrite("VariableWidthPoint", Data([0]), wide.merging(["position": encoded(min(max(t.at, 0), 1)), "segmentId": encoded(0)]) { $1 }) }
  public func widthNumbersForTests(_ n: Node) throws -> [Int] { try widthRecordsForTests(n).map { number(int: try fields("VariableWidthPoint", $0)["segmentId"]) ?? -1 } }
  /// For tests: the width points as they are in the file, first with other numbers for `segmentId` if there are some.
  public func widthRecordsForTests(_ n: Node, segments: [Int]? = nil) throws -> [Data] {
    var l = try items("VariableWidthPoint", fields("NodeChange", doc.bytes(n.index))["variableWidthPoints"]); if let segments { for i in l.indices { l[i] = try rewrite("VariableWidthPoint", l[i], ["segmentId": encoded(segments[i])]) }; try patch(n.index, ["variableWidthPoints": encoded(list: l)]) }; return l }
}
