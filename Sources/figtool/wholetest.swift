import FigCodec
import Foundation

/// Part of canvastest: where layers end when they line up with something on a fraction.
func wholeTest(_ check: (String, Bool) -> Void) {
  func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
  // Whole points while drawing, moving and resizing. The box to meet has its left, middle and right on 100.5, 121 and 141.5.
  let odd = Snapper([r(100.5, 300, 41, 20)], inside: nil), zero = CGPoint(x: 0, y: 0.5), one = CGPoint(x: 1, y: 0.5)
  func met(_ g: [Snapper.Guide], _ v: CGFloat) -> Bool { g.contains { if case .line(let a, let b) = $0 { return a.x == v && b.x == v }; return false } }
  do { let (p, g, x, y) = odd.point(CGPoint(x: 99, y: 3), reach: 6, whole: true); check("a corner meets a fraction on a whole point", p == CGPoint(x: 101, y: 3) && x && !y && met(g, 100.5)) }
  check("exactly there when that is wanted", odd.point(CGPoint(x: 99, y: 3), reach: 6).0.x == 100.5); check("nothing near", odd.point(CGPoint(x: 70, y: 3), reach: 6, whole: true).1.isEmpty)
  do { let a = r(0, 0, 50, 50), (q, g) = odd.move(r(99, 0, 50, 50), from: a, reach: 6, whole: true); check("moved onto it", q == r(101, 0, 50, 50) && met(g, 100.5)); check("or between points", odd.move(r(99, 0, 50, 50), from: a, reach: 6).0 == r(100.5, 0, 50, 50)) }
  check("moved off a fraction", odd.move(r(13.3, 7.3, 50, 50), from: r(3.3, 7.3, 50, 50), reach: 6, whole: true).0 == r(13, 7.3, 50, 50))
  check("only along one way", odd.move(r(13.3, 9.3, 50, 50), from: r(3.3, 7.3, 50, 50), reach: 6, down: false, whole: true).0 == r(13, 9.3, 50, 50))
  do { let a = r(3.5, 7.25, 60, 40.5), (q, g) = odd.resize(r(3.5, 7.25, 95, 40.5), from: a, one, reach: 6, whole: true); check("the right side on a whole point, the rest as it was", q == r(3.5, 7.25, 97.5, 40.5) && met(g, 100.5)) }
  check("the left side", odd.resize(r(143, 0.5, 60.5, 40), from: r(160, 0.5, 43.5, 40), zero, reach: 6, whole: true).0 == r(142, 0.5, 61.5, 40))
  check("a side that wasn't pulled keeps its fraction", odd.resize(r(3.5, 0, 60.25, 40), from: r(3.5, 0, 60.25, 40), one, reach: 6, whole: true).0 == r(3.5, 0, 60.25, 40))
  check("never thinner than one", odd.resize(r(3.6, 0, 1, 40), from: r(3.6, 0, 60, 40), one, reach: 6, whole: true).0.width >= 1 && odd.resize(r(62.6, 0, 1, 40), from: r(3.6, 0, 60, 40), zero, reach: 6, whole: true).0.width >= 1)
  do { let s = Snapper([r(0, 0, 40, 40), r(101, 0, 40, 40)], inside: nil), (q, g) = s.move(r(58, 0, 20, 40), from: r(300, 0, 20, 40), reach: 6, whole: true), l = g.compactMap { g -> String? in if case .gap(_, _, let t) = g { return t }; return nil }; check("even gaps say what they really are", q.minX == 61 && l == ["21", "20"]); if l != ["21", "20"] { print(q, l) } }
}
