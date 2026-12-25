import Foundation
import CoreGraphics
import FigCodec

/// figtool folder endstest : how each open end of a vector looks: one of two, some of several, swapped, all alike, with dashes, and while its points change.
func endsTest(_ dir: URL) throws -> Bool {
  let x = try PaintLab(dir, "ends"), s = x.s; _ = try x.box(CGRect(x: -100, y: -100, width: 1600, height: 1200), [1, 1, 1])
  func net(_ p: [(Float, Float)], _ l: [(Int, Int)]) -> Settled { var q = Shape(); q.look.weight = 8; q.net.points = p.map { .init(at: SIMD2($0.0, $0.1)) }; q.net.pieces = l.map { .init(a: $0.0, b: $0.1) }; return Settled(q) }
  func make(_ q: Settled, _ at: CGPoint) throws -> Node { var n: Node!; _ = try s.recorded { n = try s.create(q, in: x.page, pen: PenLook(8)) }; _ = try s.change([(n, [.move(at)])]); return n }
  func caps(_ n: Node) -> [Int] { s.openEnds(n).map(\.cap) }; func look(_ n: Node) -> String { "\(caps(n)) \(n.p.strokeCap ?? 0) \(n.p.dash ?? [])" }
  let bend = [(Float(0), Float(0)), (100, 0), (100, 100)], n = try make(net(bend, [(0, 1), (1, 2)]), CGPoint(x: 100, y: 100)), ends = s.openEnds(n).map(\.point)
  x.check("two ends, the first drawn first", ends == [0, 2], "\(ends)"); x.check("plain at first", caps(n) == [0, 0])
  // Each kind on one end only: that end changes, the other doesn't.
  let near = CGRect(x: 60, y: 60, width: 60, height: 80), far = CGRect(x: 160, y: 160, width: 80, height: 80), a0 = x.shot(near, 2), b0 = x.shot(far, 2)
  for c in LineCap.allCases where c != .none { try x.whole("start: \(c.title)", n, look) { try s.change([(n, [.shape(.ends([0: c.rawValue]))])]) }; x.check("start: \(c.title) alone", caps(n) == [c.rawValue, 0], look(n)); x.check("start: \(c.title) is drawn", PaintLab.apart(a0, x.shot(near, 2)) > 100); x.check("start: \(c.title), the end stays", PaintLab.apart(b0, x.shot(far, 2)) <= 1, "\(PaintLab.apart(b0, x.shot(far, 2)))") }
  try x.set(n, .shape(.ends([0: 0]))); x.check("plain again", caps(n) == [0, 0] && PaintLab.apart(a0, x.shot(near, 2)) <= 1, look(n))
  try x.set(n, .shape(.ends([0: LineCap.arrow.rawValue, 2: LineCap.circle.rawValue]))); let mixed = x.shot(far, 2); x.check("two kinds", caps(n) == [LineCap.arrow.rawValue, LineCap.circle.rawValue]); try x.whole("swapped", n, look) { try s.change([(n, [.shape(.ends([0: LineCap.circle.rawValue, 2: LineCap.arrow.rawValue]))])]) }; x.check("swapped is drawn", PaintLab.apart(mixed, x.shot(far, 2)) > 100)
  try x.set(n, .shape(.ends([2: LineCap.circle.rawValue]))); x.check("both alike are one value of the layer", n.p.strokeCap == UInt8(LineCap.circle.rawValue), look(n)); try x.set(n, .shape(.cap(1)), .shape(.ends([2: 2]))); x.check("round and square", caps(n) == [1, 2], look(n)); try x.set(n, .shape(.cap(2))); x.check("all at once", caps(n) == [2, 2])
  // Dashes between ends of their own
  try x.set(n, .look(.dash([10, 12])), .shape(.dashCap(1))); try x.whole("an arrow on dashes", n, look) { try s.change([(n, [.shape(.ends([2: LineCap.arrow.rawValue]))])]) }; x.check("the dashes keep theirs", n.p.strokeCap == 1 && caps(n)[1] == LineCap.arrow.rawValue, look(n)); try x.set(n, .look(.dash([]))); x.check("solid again", caps(n)[1] == LineCap.arrow.rawValue, look(n))
  // A point is moved, and the layer made larger.
  try x.set(n, .shape(.ends([0: LineCap.diamond.rawValue, 2: LineCap.triangle.rawValue]))); let kept = caps(n); var q = try s.shape(n.index)!; q.net.points[1].at.x += 20; let moved = try s.setPoints(n, Settled(q)).1; x.check("ends stay when points move", caps(moved) == kept, look(moved)); try x.set(moved, .resize(CGSize(width: 160, height: 160))); x.check("and when it grows", caps(moved) == kept, look(moved))
  // Several ends, a meeting point, and none
  let y = try make(net([(0, 0), (50, 50), (100, 0), (50, 110)], [(0, 1), (1, 2), (1, 3)]), CGPoint(x: 400, y: 100)), yends = s.openEnds(y).map(\.point); x.check("where lines meet is no end", Set(yends) == [0, 2, 3], "\(yends)")
  try x.whole("one of three", y, look) { try s.change([(y, [.shape(.ends([3: LineCap.arrow.rawValue]))])]) }; x.check("the others stay", s.openEnds(y).allSatisfy { $0.cap == ($0.point == 3 ? LineCap.arrow.rawValue : 0) }, look(y))
  let two = try make(net([(0, 0), (60, 0), (0, 40), (60, 40)], [(0, 1), (2, 3)]), CGPoint(x: 700, y: 100)); x.check("two lines have four ends", s.openEnds(two).count == 4); try x.set(two, .shape(.ends(Dictionary(uniqueKeysWithValues: s.openEnds(two).map { ($0.point, 1) })))); x.check("all four", caps(two) == [1, 1, 1, 1] && two.p.strokeCap == 1)
  let ring = try make(net([(0, 0), (80, 0), (40, 60)], [(0, 1), (1, 2), (2, 0)]), CGPoint(x: 900, y: 100)); x.check("a closed line has none", s.openEnds(ring).isEmpty); let still = look(ring); try x.set(ring, .shape(.ends([0: 3]))); x.check("and takes none", look(ring) == still)
  let tail = try make(net([(0, 0), (60, 0), (30, 50), (120, 0)], [(0, 1), (1, 2), (2, 0), (1, 3)]), CGPoint(x: 1100, y: 100)); x.check("a loop with a tail has one end", s.openEnds(tail).map(\.point) == [3], "\(s.openEnds(tail))"); try x.whole("the one end", tail, look) { try s.change([(tail, [.shape(.ends([3: LineCap.triangle.rawValue]))])]) }; x.check("the tail ends in a triangle", caps(tail) == [LineCap.triangle.rawValue], look(tail))
  // Nothing sits where lines meet, whether all ends are alike or not.
  for (w, m, at, one) in [("a fork", y, CGPoint(x: 450, y: 150), [0, 2, 3]), ("a loop with a tail", tail, CGPoint(x: 1160, y: 100), [3])] { let r = CGRect(x: at.x - 12, y: at.y - 12, width: 24, height: 24), was = caps(m); try x.set(m, .shape(.cap(0))); let plain = x.shot(r, 2)
    for c in LineCap.allCases where c.rawValue >= 3 { try x.set(m, .shape(.ends(Dictionary(uniqueKeysWithValues: one.map { ($0, c.rawValue) })))); x.check("\(w): \(c.title) not where lines meet", caps(m).allSatisfy { $0 == c.rawValue } && PaintLab.apart(plain, x.shot(r, 2)) <= 1, "\(PaintLab.apart(plain, x.shot(r, 2)))") }
    try x.set(m, .shape(.ends(Dictionary(uniqueKeysWithValues: Swift.zip(one, was).map { ($0, $1) })))); x.check("\(w): as it was", caps(m) == was, look(m)) }
  // Another point than an end is left alone.
  try x.set(y, .shape(.ends([1: 3]))); x.check("a point that is no end", s.openEnds(y).allSatisfy { $0.cap == ($0.point == 3 ? LineCap.arrow.rawValue : 0) }, look(y))
  let all = [moved, y, two, tail].map { ($0.p.transform!, look($0), $0.pageFrame.insetBy(dx: -30, dy: -30).integral) }, shots = all.map { x.shot($0.2) }
  try x.again { e, p in for (k, q) in all.enumerated() { let n = p.children.first { $0.p.transform == q.0 && $0.p.type == "VECTOR" }; x.check("kept \(k)", n.map { "\(e.scene.openEnds($0).map(\.cap)) \($0.p.strokeCap ?? 0) \($0.p.dash ?? [])" } == q.1, "\(n.map { e.scene.openEnds($0).map(\.cap) } ?? [])"); x.check("looks the same \(k)", PaintLab.apart(shots[k], x.shot(q.2, 1, e, p)) <= 1) } }
  return x.done("endstest") }
