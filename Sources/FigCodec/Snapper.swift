import CoreGraphics

/// Lines and gaps that a moving box can line up with. Built once when a drag starts, then only searched.
/// With `whole`, what is dragged ends on whole points: the lines still show what it met, at most half a point away, and distances are the real ones.
public struct Snapper {
  struct Edge { let at: CGFloat, box: Int }
  /// Something to show: a line through edges that match, or a distance.
  public enum Guide { case line(CGPoint, CGPoint), gap(CGPoint, CGPoint, String) }
  private var boxes: [CGRect] = [], x: [Edge] = [], y: [Edge] = [], mx: [Edge] = [], my: [Edge] = []
  private var outer: Int?                      // the parent's own box, which contains the others
  public init(_ siblings: [CGRect], inside parent: CGRect?) {
    boxes = siblings.filter { $0.width.isFinite && $0.height.isFinite && !$0.isNull }; if let parent { outer = boxes.count; boxes.append(parent) }
    for (i, b) in boxes.enumerated() { x += [Edge(at: b.minX, box: i), Edge(at: b.maxX, box: i)]; y += [Edge(at: b.minY, box: i), Edge(at: b.maxY, box: i)]; mx.append(Edge(at: b.midX, box: i)); my.append(Edge(at: b.midY, box: i)) }
    x.sort { $0.at < $1.at }; y.sort { $0.at < $1.at }; mx.sort { $0.at < $1.at }; my.sort { $0.at < $1.at }
  }
  /// Guides count as edges that belong to no box.
  public mutating func add(guides g: (x: [CGFloat], y: [CGFloat])) { x += g.x.map { Edge(at: $0, box: -1) }; y += g.y.map { Edge(at: $0, box: -1) }; x.sort { $0.at < $1.at }; y.sort { $0.at < $1.at } }
  private func near(_ l: [Edge], _ v: CGFloat) -> CGFloat? {
    var lo = 0, hi = l.count; while lo < hi { let m = (lo + hi) / 2; if l[m].at < v { lo = m + 1 } else { hi = m } }
    return [lo - 1, lo].filter(l.indices.contains).map { l[$0].at - v }.min { abs($0) < abs($1) }
  }
  private func best(_ l: [CGFloat?], _ reach: CGFloat) -> CGFloat? { l.compactMap { $0 }.filter { abs($0) <= reach }.min { abs($0) < abs($1) } }
  private func match(_ l: [Edge], _ v: CGFloat) -> [Int] {
    var lo = 0, hi = l.count; while lo < hi { let m = (lo + hi) / 2; if l[m].at < v - 0.01 { lo = m + 1 } else { hi = m } }
    var out: [Int] = []; while lo < l.count, l[lo].at <= v + 0.01 { out.append(l[lo].box); lo += 1 }; return out
  }
  /// Gaps along one direction, seen as if it were left to right.
  private struct Lane { let boxes: [CGRect] }
  private static func turn(_ r: CGRect) -> CGRect { CGRect(x: r.minY, y: r.minX, width: r.height, height: r.width) }
  /// Neighbours in the same row, nearest first on each side: (left of it, right of it).
  private func row(_ r: CGRect, turned: Bool) -> ([CGRect], [CGRect]) {
    var l: [CGRect] = [], g: [CGRect] = []
    for (i, q) in boxes.enumerated() where i != outer { let b = turned ? Self.turn(q) : q; guard b.minY < r.maxY, b.maxY > r.minY else { continue }
      if b.maxX <= r.midX { l.append(b) } else if b.minX >= r.midX { g.append(b) } }
    return (l.sorted { $0.maxX > $1.maxX }, g.sorted { $0.minX < $1.minX })
  }
  /// How far to move so the gaps on both sides match, or match the next gap along.
  private func even(_ r: CGRect, turned: Bool, _ reach: CGFloat) -> CGFloat? {
    let (l, g) = row(r, turned: turned); var out: [CGFloat?] = []
    if let a = l.first, let b = g.first, b.minX - a.maxX > r.width { out.append((a.maxX + b.minX - r.width) / 2 - r.minX) }
    if let a = l.first, let b = l.first(where: { $0.maxX <= a.minX }) { out.append(a.maxX + (a.minX - b.maxX) - r.minX) }
    if let a = g.first, let b = g.first(where: { $0.minX >= a.maxX }) { out.append(a.minX - (b.minX - a.maxX) - r.maxX) }
    return best(out, reach)
  }
  private static func text(_ v: CGFloat) -> String { { let r = (Double(v) * 10).rounded() / 10; return r == r.rounded() && abs(r) < 1e15 ? String(Int(r)) : String(r) }() }

  /// The box after lining it up, and what to show. A direction set to false stays as it is, and so does one it hasn't left its place `from` in.
  public func move(_ r: CGRect, from: CGRect, reach: CGFloat, across: Bool = true, down: Bool = true, whole: Bool = false) -> (CGRect, [Guide]) {
    var o = r, gapX = false, gapY = false
    if across { let a = best([near(x, r.minX), near(x, r.maxX), near(mx, r.midX)], reach), e = even(r, turned: false, reach)
      if let e, a == nil || abs(e) <= abs(a!) + 0.01 { o.origin.x += e; gapX = true } else if let a { o.origin.x += a } }
    if down { let a = best([near(y, r.minY), near(y, r.maxY), near(my, r.midY)], reach), e = even(Self.turn(r), turned: true, reach)
      if let e, a == nil || abs(e) <= abs(a!) + 0.01 { o.origin.y += e; gapY = true } else if let a { o.origin.y += a } }
    var q = o; if whole { if across, abs(o.minX - from.minX) > 0.001 { q.origin.x = o.minX.rounded() }; if down, abs(o.minY - from.minY) > 0.001 { q.origin.y = o.minY.rounded() } }
    return (q, guides(q, [o.minX, o.maxX], o.midX, [o.minY, o.maxY], o.midY, gapX, gapY, across, down, off: (abs(q.minX - o.minX) > 0.01, abs(q.minY - o.minY) > 0.01)))
  }
  /// Lines up only the sides being dragged. The others stay where they are, on a fraction too.
  public func resize(_ r: CGRect, from: CGRect, _ grip: CGPoint, reach: CGFloat, whole: Bool = false) -> (CGRect, [Guide]) {
    var o = r, vx: [CGFloat] = [], vy: [CGFloat] = []
    if grip.x == 0 { if let d = best([near(x, r.minX), near(mx, r.minX)], reach), r.width - d >= 1 { o.origin.x += d; o.size.width -= d }; vx = [o.minX] }
    if grip.x == 1 { if let d = best([near(x, r.maxX), near(mx, r.maxX)], reach), r.width + d >= 1 { o.size.width += d }; vx = [o.maxX] }
    if grip.y == 0 { if let d = best([near(y, r.minY), near(my, r.minY)], reach), r.height - d >= 1 { o.origin.y += d; o.size.height -= d }; vy = [o.minY] }
    if grip.y == 1 { if let d = best([near(y, r.maxY), near(my, r.maxY)], reach), r.height + d >= 1 { o.size.height += d }; vy = [o.maxY] }
    if whole {
      func low(_ v: CGFloat, _ end: CGFloat) -> CGFloat { let q = v.rounded(); return end - q < 1 ? q - 1 : q }
      func high(_ v: CGFloat, _ end: CGFloat) -> CGFloat { let q = v.rounded(); return q - end < 1 ? q + 1 : q }
      if grip.x == 0, abs(o.minX - from.minX) > 0.001 { let end = o.maxX, v = low(o.minX, end); o.origin.x = v; o.size.width = end - v }
      if grip.x == 1, abs(o.maxX - from.maxX) > 0.001 { o.size.width = high(o.maxX, o.minX) - o.minX }
      if grip.y == 0, abs(o.minY - from.minY) > 0.001 { let end = o.maxY, v = low(o.minY, end); o.origin.y = v; o.size.height = end - v }
      if grip.y == 1, abs(o.maxY - from.maxY) > 0.001 { o.size.height = high(o.maxY, o.minY) - o.minY } }
    return (o, guides(o, vx, nil, vy, nil, false, false, true, true))
  }
  /// One corner. A direction without a line to meet stays as it is.
  public func point(_ p: CGPoint, reach: CGFloat, whole: Bool = false) -> (CGPoint, [Guide], Bool, Bool) {
    let dx = best([near(x, p.x), near(mx, p.x)], reach), dy = best([near(y, p.y), near(my, p.y)], reach), q = CGPoint(x: p.x + (dx ?? 0), y: p.y + (dy ?? 0))
    let to = whole ? CGPoint(x: dx == nil ? q.x : q.x.rounded(), y: dy == nil ? q.y : q.y.rounded()) : q
    return (to, guides(CGRect(origin: to, size: .zero), dx == nil ? [] : [q.x], nil, dy == nil ? [] : [q.y], nil, false, false, true, true), dx != nil, dy != nil)
  }
  private func guides(_ r: CGRect, _ vx: [CGFloat], _ cx: CGFloat?, _ vy: [CGFloat], _ cy: CGFloat?, _ gapX: Bool, _ gapY: Bool, _ across: Bool, _ down: Bool, off: (Bool, Bool) = (false, false)) -> [Guide] {
    var out: [Guide] = []
    func along(_ v: CGFloat, _ hits: [Int], turned: Bool) {
      let me = turned ? Self.turn(r) : r; guard !hits.isEmpty else { return }
      func pt(_ a: CGFloat, _ b: CGFloat) -> CGPoint { turned ? CGPoint(x: b, y: a) : CGPoint(x: a, y: b) }
      var lo = me.minY, hi = me.maxY, close: (CGFloat, CGFloat)?
      // The line reaches the nearest match on each side; in a tight grid it would otherwise cross everything.
      let all = hits.filter { $0 >= 0 }.map { (i: $0, b: turned ? Self.turn(boxes[$0]) : boxes[$0]) }, up = all.filter { $0.i != outer && $0.b.maxY <= me.minY }.max { $0.b.maxY < $1.b.maxY }, down = all.filter { $0.i != outer && $0.b.minY >= me.maxY }.min { $0.b.minY < $1.b.minY }
      let near = [up, down].compactMap { $0 } + all.filter { $0.i == outer || ($0.b.maxY > me.minY && $0.b.minY < me.maxY) }
      for (i, b) in near {
        lo = min(lo, b.minY); hi = max(hi, b.maxY); if i == outer { continue }
        let g: (CGFloat, CGFloat)? = b.maxY <= me.minY ? (b.maxY, me.minY) : b.minY >= me.maxY ? (me.maxY, b.minY) : nil
        if let g, close == nil || g.1 - g.0 < close!.1 - close!.0 { close = g } }
      out.append(.line(pt(v, lo), pt(v, hi)))
      if let c = close, c.1 - c.0 >= 0.5, !(turned ? gapX : gapY) { out.append(.gap(pt(v, c.0), pt(v, c.1), Self.text(c.1 - c.0))) }
    }
    if across { for v in vx { along(v, match(x, v) + (cx == nil ? match(mx, v) : []), turned: false) }; if let cx, !vx.allSatisfy({ !match(x, $0).isEmpty }) { along(cx, match(mx, cx), turned: false) } }
    if down { for v in vy { along(v, match(y, v) + (cy == nil ? match(my, v) : []), turned: true) }; if let cy, !vy.allSatisfy({ !match(y, $0).isEmpty }) { along(cy, match(my, cy), turned: true) } }
    func spaces(turned: Bool) {
      let me = turned ? Self.turn(r) : r, (l, g) = row(me, turned: turned); var runs: [(CGFloat, CGFloat, CGFloat)] = [], near: CGFloat = (turned ? off.1 : off.0) ? 1.01 : 0.05     // rounding makes even gaps differ by up to one
      func add(_ a: CGRect, _ b: CGRect) { let lo = max(a.minY, b.minY), hi = min(a.maxY, b.maxY); runs.append((a.maxX, b.minX, lo < hi ? (lo + hi) / 2 : me.midY)) }
      if let a = l.first { add(a, me); if let b = l.first(where: { $0.maxX <= a.minX }) { add(b, a) } }
      if let a = g.first { add(me, a); if let b = g.first(where: { $0.minX >= a.maxX }) { add(a, b) } }
      let mine = [l.first.map { me.minX - $0.maxX }, g.first.map { $0.minX - me.maxX }].compactMap { $0 }
      for r in runs where mine.contains(where: { m in abs(r.1 - r.0 - m) < near && runs.filter { abs($0.1 - $0.0 - m) < near }.count > 1 }) && r.1 - r.0 >= 0.5 {
        out.append(.gap(turned ? CGPoint(x: r.2, y: r.0) : CGPoint(x: r.0, y: r.2), turned ? CGPoint(x: r.2, y: r.1) : CGPoint(x: r.1, y: r.2), Self.text(r.1 - r.0))) }
    }
    if gapX { spaces(turned: false) }; if gapY { spaces(turned: true) }
    return out
  }
}
