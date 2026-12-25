import CoreGraphics

extension Scene {
  /// The size a layer's contents need along a direction, and the largest size a layer may have. For figtool.
  public func needs(_ n: Node, _ d: Int) -> CGFloat? { let s = Solver(); s.careful = false; return s.natural(n, d, d == 0 ? n.p.size?.height ?? 0 : n.p.size?.width ?? 0) }
  public func most(_ n: Node, _ d: Int) -> CGFloat { Solver.limits(n, d).upperBound }
}
/// How tall the file has layers that fill, in frames that fit their contents along the same direction. For figtool; only counts are told.
public enum FillSurvey {
  public static func run(_ s: Scene) throws -> [String] {
    var n: [String: Int] = [:], ex: [String: [String]] = [:]
    for k in s.pages.indices { try autoreleasepool { let page = try s.page(k)
      func go(_ f: Node) {
        if f.p.visible == false { return }
        if let m = f.p.stack, m == 1 || m == 2, let z = f.p.size { for d in 0...1 where f.hugs(d) && !(f.p.flow?.wrap == true && d == m - 1) && (d == m - 1 || f.children.allSatisfy { !$0.flows || $0.fills(d) }) { let side = d == 0 ? z.width : z.height, r = Solver.limits(f, d)
          for c in f.children where c.flows && c.fills(d) && !Solver.quarter(c) && c.p.type != "TEXT" { let q = c.p.size!, has = d == 0 ? q.width : q.height
            let v = Solver(); v.careful = false; let want = c.lane != nil && c.children.contains(where: \.flows) ? v.natural(c, d, d == 0 ? q.height : q.width) : nil
            let top = r.upperBound.isFinite && side >= r.upperBound - 0.05, low = side <= r.lowerBound + 0.05
            let how = want.map { abs(has - $0) < 0.05 ? "as large as its contents" : has < $0 ? top ? "smaller, frame at its largest" : "SMALLER, frame not at its largest" : low ? "larger, frame at its smallest" : "LARGER" } ?? (c.lane == nil ? "doesn't arrange its layers" : "empty")
            var up = f, order = true, between = 0; while up.insideInstance, let q = up.parent { if q.arranges, !Solver.agrees(q) { order = false }; if up.p.type != "INSTANCE" { between += 1 }; up = q }
            let what = "\(d == m - 1 ? "along" : "sideways") \(d == 0 ? "across" : "down") \(c.isSlot ? c.isFilled ? "own slot" : "slot" : "layer") \(f.insideInstance || f.p.type == "INSTANCE" ? between > 0 ? "in a copy with a frame between" : "right in a copy" : "in a frame"): \(how)\(Solver.agrees(f) ? "" : ", frame not in order")\(order ? "" : ", around it not in order")"
            n[what, default: 0] += 1; if ex[what, default: []].count < 4 { ex[what, default: []].append("#\(f.outer?.index ?? f.index) has \(has) wants \(want ?? -1) frame \(side) limits \(r.lowerBound) \(r.upperBound) others \(f.children.count - 1)") } } } }
        f.children.forEach(go) }
      go(page) } }
    return n.sorted { $0.key < $1.key }.flatMap { ["\($0.value)  \($0.key)"] + ex[$0.key]!.map { "        " + $0 } } }
}
