import Foundation
import CoreGraphics

extension Rough {
  /// Width points for a line drawn with a pen that feels how hard it is pressed: few of them, none further off than `slack`. Pressed as hard as it can be, the line has its own weight.
  /// `along` says how far each sample lies along the line. Empty when the pressure was always the same.
  public static func pressed(_ l: [(along: CGFloat, force: CGFloat)], slack: CGFloat = 0.06) -> [Stop] {
    guard let end = l.last?.along, end > 0, l.count > 2 else { return [] }; var q: [(CGFloat, CGFloat)] = []
    for s in l { let t = min(max(s.along / end, 0), 1), f = min(max(s.force, 0.02), 1); if let p = q.last, t - p.0 < 1e-4 { q[q.count - 1].1 = max(p.1, f) } else { q.append((t, f)) } }
    guard q.count > 2 else { return [] }
    // A pen trembles, so every sample is mixed with those beside it.
    q = q.indices.map { i in var s: CGFloat = 0, w: CGFloat = 0; for j in max(i - 3, 0)...min(i + 3, q.count - 1) { let k = 4 - CGFloat(abs(i - j)); s += q[j].1 * k; w += k }; return (q[i].0, s / w) }; q[0].0 = 0; q[q.count - 1].0 = 1
    var keep = [Bool](repeating: false, count: q.count); keep[0] = true; keep[q.count - 1] = true; var work = [(0, q.count - 1)]
    while let (a, b) = work.popLast() { guard b - a > 1 else { continue }; var worst: CGFloat = 0, at = a; for i in a + 1..<b { let t = (q[i].0 - q[a].0) / max(q[b].0 - q[a].0, 1e-9), d = abs(q[i].1 - q[a].1 - (q[b].1 - q[a].1) * t); if d > worst { worst = d; at = i } }; if worst > slack { keep[at] = true; work.append((a, at)); work.append((at, b)) } }
    let out = q.indices.filter { keep[$0] }.map { Stop(at: q[$0].0, up: q[$0].1 / 2, down: q[$0].1 / 2) }; guard out.contains(where: { $0.up < 0.45 }) else { return [] }; return out }
}
extension StrokeLook {
  /// The same line with these widths and without dashes, which don't go together.
  public func wide(_ w: [Rough.Stop]) -> StrokeLook { var l = self; let r = Rough(); r.stops = w; l.rough = r; l.dash = []; return l }
}
