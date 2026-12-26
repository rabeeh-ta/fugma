import Foundation
import CoreGraphics

extension Node {
  /// Takes part in the arrangement of the frame around it.
  var flows: Bool { p.visible != false && p.absolute != true && p.size != nil }
  /// Whether the layer works out its own size along a direction (0 across, 1 down) from its contents.
  func hugs(_ d: Int) -> Bool {
    if p.type == "TEXT" { let a = p.flow?.autoSize ?? 0; return a == 1 || a == 2 && d == 1 }
    guard let m = lane else { return false }
    // The format leaves out hugging along the direction of the layers, and a fixed size across it.
    return d == m - 1 ? (p.flow?.sizeMain ?? 1) != 0 : (p.flow?.sizeCross ?? 0) != 0 }
  /// Whether the frame around this layer decides its size along a direction. A layer that is as large as its contents stays that way.
  func fills(_ d: Int) -> Bool {
    guard let m = parent?.lane, p.absolute != true, !hugs(d) else { return false }
    return d == m - 1 ? (p.flow?.grow ?? 0) > 0 : p.flow?.alignSelf == 3 }
}
private extension CGSize {
  subscript(_ d: Int) -> CGFloat { get { d == 0 ? width : height } set { if d == 0 { width = newValue } else { height = newValue } } }
}
private extension CGPoint { subscript(_ d: Int) -> CGFloat { get { d == 0 ? x : y } set { if d == 0 { x = newValue } else { y = newValue } } } }

/// Works out where layers go and how large they are, without changing any of them.
///
/// A layer that nothing has touched, and that is given the size it already has, is taken as it is. So the work follows what
/// changed and is not repeated for the rest of the screen.
public final class Solver {
  /// One layer's place in its parent.
  public struct Seat { public let node: Node; public var size: CGSize, at: CGAffineTransform; var w: CGFloat?, h: CGFloat? }
  struct Answer { var size: CGSize, seats: [Seat]?, shift = CGPoint.zero }        // no seats: the contents stay as they are. `shift` is where a group's corner went
  private struct Key: Hashable { let n: ObjectIdentifier, w: CGFloat?, h: CGFloat?; var open = -1 }
  private var memo: [Key: Answer] = [:], trust: [ObjectIdentifier: Bool] = [:]
  /// Layers that have to be worked out again even if their size is given.
  var touched = Set<ObjectIdentifier>()
  /// Stretched layers whose contents already stick out in the file. They don't push the frame around them open.
  private var spilling = Set<ObjectIdentifier>()
  /// Layers that fill a frame as large as its contents, with a size in the file that doesn't come from what is in them. They keep it.
  private var steady = Set<ObjectIdentifier>()
  /// Work everything out again. Only for tests.
  public var everything = false
  /// Leave frames alone whose places in the file Tern would not have arrived at.
  public var careful = true
  /// Frames that were left alone.
  public private(set) var strangers: [Node] = []
  /// The size of a text layer that has changed or gets another width. nil when its font is missing.
  /// An endless width asks for the text on one line, as wide as its words.
  public var measure: (Node, CGFloat?) -> CGSize? = { _, _ in nil }
  public static let close: CGFloat = 0.05
  /// Whether a layer's contents may be placed.
  public var enter: (Node) -> Bool = { _ in true }
  /// The layout guides of a frame. Its layers follow the column or row they stand in when those stretch with the frame.
  public var guides: (Node) -> [LayoutGrid] = { _ in [] }
  private var guided: [ObjectIdentifier: [LayoutGrid]] = [:]
  public init() {}
  /// Forgets what was worked out, but not which frames were in order.
  func forget() { memo = [:]; touched = []; guided = [:] }
  func insist(_ n: Node) { trust[ObjectIdentifier(n)] = true; strangers.removeAll { $0 === n } }
  func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) <= 0.005 }

  // MARK: What a layer says
  static func pads(_ n: Node) -> [CGFloat] {     // left, top, right, bottom
    var o = n.p.flow?.pads.map { $0 ?? 0 } ?? [0, 0, 0, 0]
    if n.p.flow?.borders == true { let b = edges(n); for i in 0..<4 { o[i] += b[i] } }
    return o }
  /// The room its lines take inside its box: left, top, right, bottom.
  static func edges(_ n: Node) -> [CGFloat] {
    guard (n.p.strokes ?? []).contains(where: \.visible) else { return [0, 0, 0, 0] }
    if n.newLayout { return inner(n) }
    let w = n.p.strokeWeight ?? 0, k: CGFloat = [0.5, 1, 0][min(Int(n.p.strokeSide ?? 0), 2)]
    if n.p.sided == true, let s = n.p.sides { let v = s.map { ($0.isNaN ? 0 : $0) * k }; return [v[3], v[0], v[1], v[2]] }
    return [w * k, w * k, w * k, w * k] }
  /// The room its padding and lines need along a direction.
  static func least(_ n: Node, _ d: Int) -> CGFloat {
    guard n.lane != nil else { return 0 }; let p = n.p.flow?.pads.map { $0 ?? 0 } ?? [0, 0, 0, 0], e = edges(n); return p[d] + p[d + 2] + e[d] + e[d + 2] }
  static func limits(_ n: Node, _ d: Int) -> ClosedRange<CGFloat> {
    let lo = max(0, n.p.flow?.least?[d] ?? 0, floor(n, d)), hi = n.p.flow?.most?[d] ?? 0; return lo...max(lo, hi > 0 ? hi : .infinity) }
  /// The same for a layer that fills: it never gets smaller than its own padding, or than one pixel.
  static func reach(_ n: Node, _ d: Int) -> ClosedRange<CGFloat> { let r = limits(n, d), lo = max(1, least(n, d), r.lowerBound); return lo...max(lo, r.upperBound) }
  static func clamp(_ v: CGFloat, _ r: ClosedRange<CGFloat>) -> CGFloat { min(max(v, r.lowerBound), r.upperBound) }

  // MARK: Turned layers take the room of the box around them
  private static func turn(_ n: Node) -> CGAffineTransform? { guard let t = n.p.transform, abs(t.b) > 1e-6 || abs(t.c) > 1e-6 || t.a < 0 || t.d < 0 else { return nil }; return CGAffineTransform(a: t.a, b: t.b, c: t.c, d: t.d, tx: 0, ty: 0) }
  static func box(_ n: Node, _ z: CGSize) -> CGRect {
    var r = CGRect(origin: .zero, size: z)
    if n.p.type == "LINE", n.parent?.p.flow?.borders == true, n.parent?.newLayout != true { let w = n.p.strokeWeight ?? 0; r = CGRect(x: 0, y: -w, width: z.width, height: w) }     // a line has no height of its own
    r = turn(n).map { r.applying($0) } ?? r; let o = outer(n); return o > 0 ? r.insetBy(dx: -o, dy: -o) : r }
  /// How far a layer's own lines reach out of it, where the frame around it counts strokes. The newer version of auto layout counts only those inside a box.
  static func outer(_ n: Node) -> CGFloat {
    // Real files count them for rectangles, and not for polygons.
    guard ["ROUNDED_RECTANGLE", "RECTANGLE", "FRAME", "SYMBOL", "INSTANCE"].contains(n.p.type ?? ""), n.p.sided != true, let q = n.parent, q.p.flow?.borders == true, !q.newLayout, let m = q.p.stack, m == 1 || m == 2, n.p.absolute != true, (n.p.strokes ?? []).contains(where: \.visible) else { return 0 }
    switch n.p.strokeSide ?? 0 { case 0: return (n.p.strokeWeight ?? 0) / 2; case 2: return n.p.strokeWeight ?? 0; default: return 0 } }
  static func quarter(_ n: Node) -> Bool { turn(n).map { abs($0.a) < 1e-6 && abs($0.d) < 1e-6 } ?? false }

  // MARK: Solving
  func solve(_ n: Node, _ w: CGFloat? = nil, _ h: CGFloat? = nil) -> Answer {
    let now = n.p.size ?? .zero, dirty = everything || touched.contains(ObjectIdentifier(n))
    // Its stored size answers for a direction it decides itself, but not for one its parent stretched it in.
    func fits(_ v: CGFloat?, _ d: Int) -> Bool { v.map { near($0, now[d]) } ?? true }
    let key = Key(n: ObjectIdentifier(n), w: w, h: h); if let a = memo[key] { return a }
    if !dirty, fits(w, 0), fits(h, 1) { return Answer(size: now, seats: nil) }
    let a = work(n, w, h, now, dirty); memo[key] = a; return a
  }
  private func work(_ n: Node, _ w: CGFloat?, _ h: CGFloat?, _ now: CGSize, _ dirty: Bool) -> Answer {
    if n.isGroup, dirty, w == nil, h == nil { return group(n, now) }
    if n.p.type == "TEXT" {
      let a = n.p.flow?.autoSize ?? 0
      guard a != 0, h == nil || !near(h!, now.height) || !near(w ?? now.width, now.width) || dirty else { return Answer(size: CGSize(width: w ?? now.width, height: h ?? now.height), seats: nil) }
      let z = a == 0 ? now : measure(n, w ?? (a == 1 ? nil : now.width)) ?? now
      return Answer(size: CGSize(width: w ?? z.width, height: h ?? z.height), seats: nil) }
    let m = n.p.stack ?? 0
    if m == 1 || m == 2 || m == 3 {
      if !enters(n) || careful && !trusts(n) { return Answer(size: CGSize(width: w ?? now.width, height: h ?? now.height), seats: nil) }
      return m == 3 ? grid(n, w, h) : stack(n, w, h) }
    var z = CGSize(width: w ?? now.width, height: h ?? now.height)
    if m == 0, let r = n.p.flow?.ratio, r.width > 0, r.height > 0 { if w != nil, h == nil { z.height = z.width * r.height / r.width } else if h != nil, w == nil { z.width = z.height * r.width / r.height } }
    guard n.hasChildren, m == 0, n.p.type != "BOOLEAN_OPERATION", enters(n), dirty || !near(z.width, now.width) || !near(z.height, now.height) else { return Answer(size: z, seats: nil) }
    return Answer(size: z, seats: loose(n, n.children, from: now, to: z))
  }

  /// Whether its contents are its own to place. A scaled copy with something in its slots stays as it is.
  private func enters(_ n: Node) -> Bool { !(n.p.type == "INSTANCE" && abs((n.p.factor ?? 1) - 1) > 1e-6 && n.isFilledCopy) && enter(n) }
  /// A group is the box around its layers.
  private func group(_ n: Node, _ now: CGSize) -> Answer {
    var l: [Seat] = [], r = CGRect.null, hidden = false
    for k in n.children { guard k.p.size != nil else { continue }; let a = solve(k), t = CGAffineTransform(translationX: a.shift.x, y: a.shift.y).concatenating(k.p.transform ?? .identity); l.append(Seat(node: k, size: a.size, at: t))
      if k.p.mask == true { hidden = true } else if hidden { continue }; r = r.union(CGRect(origin: .zero, size: a.size).applying(t)) }
    guard !l.isEmpty, r.width.isFinite, r.height.isFinite, r.minX.isFinite, r.minY.isFinite else { return Answer(size: now, seats: nil) }
    let o = abs(r.minX) > 0.002 || abs(r.minY) > 0.002 ? r.origin : .zero
    return Answer(size: r.size, seats: l.map { var s = $0; s.at = s.at.concatenating(.init(translationX: -o.x, y: -o.y)); return s }, shift: o)
  }

  // MARK: Ordinary frames: layers follow the sides they are held to
  /// Where layers go when the box they are in changes size.
  /// `base`: the way from the group that these layers are in to that box.
  private func loose(_ n: Node, _ l: [Node], from a: CGSize, to b: CGSize, base: CGAffineTransform = .identity) -> [Seat] {
    let tracks = l.isEmpty ? [nil, nil] : (0...1).map { near(a[$0], b[$0]) ? nil : stretching(n, $0, a[$0], b[$0]) }, plain = Self.straight(base)
    return l.compactMap { k in guard let z = k.p.size else { return nil }
      let t = k.p.transform ?? .identity, full = t.concatenating(base)
      // A group or a combined shape has no sides to be held by. What is in it is held to the frame, also when the group is turned, and it is the box around that.
      if k.isBundle, k.hasChildren, abs(t.a * t.d - t.b * t.c) > 1e-6 {
        let inner = loose(n, k.children, from: a, to: b, base: full); var r = CGRect.null, hidden = false
        for s in inner { if s.node.p.mask == true { hidden = true } else if hidden { continue }; r = r.union(CGRect(origin: .zero, size: s.size).applying(s.at)) }
        // A combined shape is smaller or larger than the box of its layers. That difference grows with them.
        if k.isCombined, !r.isNull { let u = k.children.reduce(CGRect.null) { $1.p.size == nil ? $0 : $0.union(CGRect(origin: .zero, size: $1.p.size!).applying($1.p.transform ?? .identity)) }, kx = u.width > 0 ? r.width / u.width : 1, ky = u.height > 0 ? r.height / u.height : 1
          if [u.minX, u.minY, u.width, u.height, kx, ky].allSatisfy(\.isFinite) { r = CGRect(x: r.minX - u.minX * kx, y: r.minY - u.minY * ky, width: z.width * kx, height: z.height * ky) } }
        if !r.isNull, [r.minX, r.minY, r.width, r.height].allSatisfy(\.isFinite) {
          let o = CGPoint(x: abs(r.minX) > 0.002 ? r.minX : 0, y: abs(r.minY) > 0.002 ? r.minY : 0)
          memo[Key(n: ObjectIdentifier(k), w: r.width, h: r.height)] = Answer(size: r.size, seats: inner.map { var s = $0; s.at = s.at.concatenating(.init(translationX: -o.x, y: -o.y)); return s })
          return Seat(node: k, size: r.size, at: CGAffineTransform(translationX: o.x, y: o.y).concatenating(t), w: r.width, h: r.height) } }
      let bare = CGAffineTransform(a: full.a, b: full.b, c: full.c, d: full.d, tx: 0, ty: 0); func around(_ z: CGSize) -> CGRect { plain ? Self.box(k, z) : CGRect(origin: .zero, size: z).applying(bare) }
      var want: [CGFloat?] = [nil, nil], at = around(z).offsetBy(dx: full.tx, dy: full.ty)
      let was = at, side = Self.quarter(bare)
      for d in 0...1 where !near(a[d], b[d]) {
        let c = d == 0 ? k.p.flow?.across ?? 0 : k.p.flow?.down ?? 0, lo = d == 0 ? was.minX : was.minY, len = was.size[d]; var s = len
        // The sides it is held to: those of the frame, or of the guide's columns or rows it stands in.
        let (p, q) = tracks[d].map { Self.held(lo, lo + len, $0) } ?? (0...a[d], 0...b[d]), old = p.upperBound - p.lowerBound, new = q.upperBound - q.lowerBound; var o = lo - p.lowerBound
        switch c { case 1: o += (new - old) / 2; case 2, 6: o += new - old; case 3: s = max(0, len + new - old); case 4: let q = old > 0 ? new / old : 1; o *= q; s = len * q; default: break }; o += q.lowerBound
        // What stood on a whole point still does, and a whole length stays one. Only layers that scale get fractions. So it is in all files.
        if tracks[d] == nil { if Self.whole(lo) { if c == 1 { o = lo + Self.up(new / 2) - Self.up(old / 2) } else if c == 2 || c == 6 { o = lo + Self.up(new) - Self.up(old) } }; if c == 3, Self.whole(len) { s = max(0, len + Self.up(new) - Self.up(old)) } }
        if !near(s, len), abs(bare.b) < 1e-6 && abs(bare.c) < 1e-6 || side { want[side ? 1 - d : d] = Self.clamp(s, Self.limits(k, side ? 1 - d : d)) }
        at.origin[d] = o }
      let got = solve(k, want[0], want[1]), box = around(got.size)
      // One side follows the other in a layer that keeps its proportions. The middle, or the far side, stays where the frame holds it by that: 66 in the middle of 66 became 38.333 at -0.167 in a real file.
      if k.p.flow?.ratio != nil { for d in 0...1 where want[side ? 1 - d : d] == nil { let c = d == 0 ? k.p.flow?.across ?? 0 : k.p.flow?.down ?? 0, less = was.size[d] - box.size[d]; at.origin[d] += c == 1 ? less / 2 : c == 2 || c == 6 ? less : 0 } }
      var to = CGAffineTransform(a: bare.a, b: bare.b, c: bare.c, d: bare.d, tx: at.minX - box.minX, ty: at.minY - box.minY)
      if plain { to = CGAffineTransform(a: t.a, b: t.b, c: t.c, d: t.d, tx: to.tx - base.tx, ty: to.ty - base.ty) } else { to = to.concatenating(base.inverted()) }
      to.tx += got.shift.x; to.ty += got.shift.y; return Seat(node: k, size: got.size, at: to, w: want[0], h: want[1]) }
  }
  private static func straight(_ t: CGAffineTransform) -> Bool { abs(t.a - 1) + abs(t.b) + abs(t.c) + abs(t.d - 1) < 1e-5 }
  private static func quarter(_ t: CGAffineTransform) -> Bool { abs(t.a) < 1e-6 && abs(t.d) < 1e-6 }
  private static func whole(_ v: CGFloat) -> Bool { abs(v - v.rounded()) < 0.005 }
  /// To the nearest whole point, a half up.
  private static func up(_ v: CGFloat) -> CGFloat { (v + 0.5001).rounded(.down) }

  /// The columns or rows of a guide that stretches, before and after the frame gets another size. nil when it has none.
  private func stretching(_ n: Node, _ d: Int, _ a: CGFloat, _ b: CGFloat) -> [(ClosedRange<CGFloat>, ClosedRange<CGFloat>)]? {
    guard ["FRAME", "SYMBOL", "INSTANCE"].contains(n.p.type ?? "") else { return nil }; let id = ObjectIdentifier(n), l = guided[id] ?? guides(n); guided[id] = l
    guard let g = l.first(where: { $0.fit == .stretch && $0.shape == (d == 0 ? .columns : .rows) }) else { return nil }; let x = g.strips(a), y = g.strips(b); guard !x.isEmpty, x.count == y.count else { return nil }
    return zip(x, y).map { ($0.at...($0.at + $0.size), $1.at...($1.at + $1.size)) } }
  /// From the track nearest to a layer's start to the one nearest to its end, before and after.
  static func held(_ lo: CGFloat, _ hi: CGFloat, _ l: [(ClosedRange<CGFloat>, ClosedRange<CGFloat>)]) -> (ClosedRange<CGFloat>, ClosedRange<CGFloat>) {
    func far(_ v: CGFloat, _ r: ClosedRange<CGFloat>) -> CGFloat { max(r.lowerBound - v, v - r.upperBound, 0) }
    // Where two tracks touch, a layer starts in the second and ends in the first.
    var i = 0, j = 0; for k in l.indices { if far(lo, l[k].0) <= far(lo, l[i].0) + 0.005 { i = k }; if far(hi, l[k].0) < far(hi, l[j].0) - 0.005 { j = k } }; if j < i { j = i }
    return (l[i].0.lowerBound...l[j].0.upperBound, l[i].1.lowerBound...max(l[j].1.upperBound, l[i].1.lowerBound)) }

  // MARK: Frames that arrange their layers
  private struct Kid { let node: Node, fillMain: Bool, fillCross: Bool, side: Bool; var size = CGSize.zero, box = CGRect.zero, w: CGFloat?, h: CGFloat? }
  private func size(_ k: inout Kid, main d: Int, _ m: CGFloat?, _ c: CGFloat?) {
    var g: [CGFloat?] = [nil, nil]; g[k.side ? 1 - d : d] = m; g[k.side ? d : 1 - d] = c; (k.w, k.h) = (g[0], g[1])
    k.size = solve(k.node, k.w, k.h).size; k.box = Self.box(k.node, k.size) }
  /// The size a filling layer would have if its contents decided along `e`. nil when its own size is the best answer.
  func grows(_ n: Node, _ e: Int, _ other: CGFloat) -> CGFloat? { steady.contains(ObjectIdentifier(n)) ? nil : natural(n, e, other) }
  func natural(_ n: Node, _ e: Int, _ other: CGFloat) -> CGFloat? {
    let m = n.p.stack ?? 0; if spilling.contains(ObjectIdentifier(n)) { return nil }
    if n.p.type == "TEXT" { return e == 1 ? measure(n, other)?.height : nil }
    if m == 0 { return Self.reach(n, e).lowerBound }
    guard m < 3, enters(n), !careful || trusts(n), n.children.contains(where: \.flows) else { return nil }
    if n.p.flow?.wrap == true, e == m - 1 { return Self.reach(n, e).lowerBound }     // it can always wrap once more
    let w = e == 0 ? nil : other, h = e == 1 ? nil : other, key = Key(n: ObjectIdentifier(n), w: w, h: h, open: e)
    let a = memo[key] ?? stack(n, w, h, open: e); memo[key] = a; let v = a.size[e]; return v.isFinite ? Self.clamp(v, Self.reach(n, e)) : nil }
  private func stack(_ n: Node, _ w: CGFloat?, _ h: CGFloat?, open: Int = -1) -> Answer {
    let d = n.p.stack! - 1, now = n.p.size ?? .zero, f = n.p.flow, pad = Self.pads(n)
    let lead = [pad[0], pad[1]], both = [pad[0] + pad[2], pad[1] + pad[3]], given = [w, h]
    /// The size it has before looking at its contents, or nil if they decide.
    func fixed(_ e: Int) -> CGFloat? { (given[e] ?? (n.hugs(e) || e == open ? nil : now[e])).map { max($0, Self.floor(n, e)) } }
    var kids = n.children.filter(\.flows).map { k in let q = Self.quarter(k); return Kid(node: k, fillMain: (k.p.flow?.grow ?? 0) > 0 && !k.hugs(q ? 1 - d : d), fillCross: k.p.flow?.alignSelf == 3 && !k.hugs(q ? d : 1 - d), side: q) }
    var main = fixed(d), cross = fixed(1 - d)
    if kids.isEmpty {     // nothing to go by
      let s = CGSize(width: max(w ?? now.width, Self.floor(n, 0)), height: max(h ?? now.height, Self.floor(n, 1))); return Answer(size: s, seats: held(n, now, s)) }
    let even = n.spreads, new = (f?.version ?? 0) > 0, gap = n.p.gap ?? 0, room = main.map { $0 - both[d] }
    if f?.wrap == true { return wrapped(n, d, kids, main, cross, now) }

    func arrange(_ cross: CGFloat?) {
      let inner = cross.map { max(0, $0 - both[1 - d]) }
      func across(_ k: Kid) -> CGFloat? { k.fillCross ? inner.map { Self.clamp($0 - 2 * Self.outer(k.node), Self.reach(k.node, k.side ? d : 1 - d)) } : nil }
      for i in kids.indices where !kids[i].fillMain || main == nil { size(&kids[i], main: d, nil, across(kids[i])) }
      if main == nil {
        // A text that fills a frame as wide as its contents is as wide as its words. If the frame is held by a limit, it takes what is left there.
        if d == 0 { for i in kids.indices where kids[i].fillMain && !kids[i].side && kids[i].node.p.type == "TEXT" { let k = kids[i]; if let v = measure(k.node, .infinity)?.width { size(&kids[i], main: d, Self.clamp(v, Self.reach(k.node, 0)), across(k)) } } }
        // Filling layers count with what they need too.
        // So does one whose contents have changed: the frame around it grows and shrinks with them. Others keep the size they have.
        if kids.contains(where: { $0.fillMain && (open == d || follows($0.node)) }) { for i in kids.indices where kids[i].fillMain && (open == d || follows(kids[i].node)) { let k = kids[i]; if let v = natural(k.node, k.side ? 1 - d : d, k.side ? k.size[d] : k.size[1 - d]) { size(&kids[i], main: d, v, across(k)) } } }
        let sum = kids.reduce(both[d] + (even ? 0 : gap) * CGFloat(kids.count - 1)) { $0 + $1.box.size[d] }, z = Self.clamp(sum, Self.limits(n, d))
        if near(z, sum) || !kids.contains(where: \.fillMain) { return }
        share(z - both[d], across) } else { share(room!, across) }
    }
    /// Gives the layers that fill an equal part of what the others leave. Newer frames add their padding and lines on top of that part.
    func share(_ room: CGFloat, _ across: (Kid) -> CGFloat?) {
      var open = kids.indices.filter { kids[$0].fillMain }, left = room - (even ? 0 : gap) * CGFloat(kids.count - 1) - kids.reduce(0) { $0 + ($1.fillMain ? 2 * Self.outer($1.node) : $1.box.size[d]) }
      var got: [Int: CGFloat] = [:], own: [Int: CGFloat] = [:]; for i in open { let k = kids[i]; own[i] = new ? Self.least(k.node, k.side ? 1 - d : d) : 0 }
      while !open.isEmpty {
        let each = max(0, left - open.reduce(0) { $0 + own[$1]! }) / CGFloat(open.count), r = open.map { ($0, Self.clamp(each + own[$0]!, Self.reach(kids[$0].node, kids[$0].side ? 1 - d : d))) }, off = r.reduce(0) { $0 + $1.1 - each - own[$1.0]! }
        // Layers held by a limit keep it, and the rest share again.
        let stop = r.filter { let e = each + own[$0.0]!; return off > 0.001 ? $0.1 > e : off < -0.001 ? $0.1 < e : true }
        for (i, v) in stop { got[i] = v; left -= v }; if stop.isEmpty { for (i, v) in r { got[i] = v }; break }; let gone = Set(stop.map(\.0)); open.removeAll(where: gone.contains) }
      for (i, v) in got { size(&kids[i], main: d, v, across(kids[i])) }
    }
    arrange(cross)
    if cross == nil { let top = f?.alignCross == 3 && d == 0 ? kids.map { base($0) }.max()! : nil
      // A stretched layer counts with what its contents need, not with the size it was stretched to, so the frame can shrink again.
      // If all of them are stretched, the frame keeps the size it has, unless what is in one of them changed.
      let own = kids.filter { !$0.fillCross }.map { k in k.box.size[1 - d] + (top == nil ? 0 : top! - base(k)) }.max()
      /// Its smallest size counts too, for a layer that is stretched.
      func needs(_ k: Kid) -> CGFloat { max(need(k), k.fillCross ? Self.limits(k.node, k.side ? d : 1 - d).lowerBound : 0) }
      func need(_ k: Kid) -> CGFloat { let v = k.box.size[1 - d]; guard let own else { return follows(k.node) ? natural(k.node, k.side ? d : 1 - d, k.side ? k.size[1 - d] : k.size[d]) ?? v : v }; guard k.fillCross else { return own }
        return v > own + 0.005 || touched.contains(ObjectIdentifier(k.node)) ? natural(k.node, k.side ? d : 1 - d, k.side ? k.size[1 - d] : k.size[d]) ?? v : v }
      cross = Self.clamp((kids.map(needs).max() ?? 0) + both[1 - d], Self.limits(n, 1 - d)); if kids.contains(where: \.fillCross) { arrange(cross) } }
    let sum = kids.reduce(0) { $0 + $1.box.size[d] }
    if main == nil { main = Self.clamp(sum + both[d] + (even ? 0 : gap) * CGFloat(kids.count - 1), Self.limits(n, d)) }
    let free = main! - both[d] - sum, auto = Self.shares(f?.alignMain, free, kids.count, new), step = auto?.step ?? gap, spare = free - step * CGFloat(kids.count - 1)
    var at = lead[d] + (auto != nil ? auto!.edge : f?.alignMain == 1 ? spare / 2 : f?.alignMain == 2 ? spare : 0); let inner = cross! - both[1 - d]
    let line = f?.alignCross == 3 && d == 0 ? kids.map { base($0) }.max() ?? 0 : 0
    var seats: [Seat] = []
    for k in kids {
      var o = CGPoint.zero; o[d] = at; o[1 - d] = lead[1 - d] + cross0(k, inner - k.box.size[1 - d], f?.alignCross ?? 0, line); at += k.box.size[d] + step
      seats.append(seat(k, o)) }
    var z = CGSize.zero; z[d] = main!; z[1 - d] = cross!
    return Answer(size: z, seats: seats + held(n, now, z))
  }
  private func cross0(_ k: Kid, _ free: CGFloat, _ align: Int, _ line: CGFloat) -> CGFloat {
    let own = k.node.p.flow?.alignSelf ?? 4, a = own < 3 ? own : align
    return a == 1 ? free / 2 : a == 2 ? free : a == 3 && own != 3 ? line - base(k) : 0 }
  private func seat(_ k: Kid, _ o: CGPoint) -> Seat { let t = k.node.p.transform ?? .identity; return Seat(node: k.node, size: k.size, at: CGAffineTransform(a: t.a, b: t.b, c: t.c, d: t.d, tx: o.x - k.box.minX, ty: o.y - k.box.minY), w: k.w, h: k.h) }
  /// Layers placed by hand follow the frame's sides, as in an ordinary frame.
  /// Where the layers of an ordinary frame go that was put in order at size `a` and is as large as `b` now.
  func fitted(_ n: Node, from a: CGSize, to b: CGSize) -> [Seat] { loose(n, n.children, from: a, to: b) }
  func held(_ n: Node, _ a: CGSize, _ b: CGSize) -> [Seat] { loose(n, n.children.filter { $0.p.absolute == true }, from: a, to: b) }
  /// How far down the first line of text sits.
  private func base(_ k: Kid) -> CGFloat { line(k.node) ?? k.box.height }
  private func line(_ n: Node) -> CGFloat? {
    if n.p.type == "TEXT" { return n.p.glyphs?.first?.position.y.rounded() }
    for k in n.children where k.flows { if let b = line(k) { return b + (k.p.transform?.ty ?? 0) } }; return nil }

  /// How an automatic gap shares out what is free: the room in front of the first layer, and between two. It never pushes layers over each other. nil: the gap is a number.
  static func shares(_ how: Int?, _ free: CGFloat, _ count: Int, _ new: Bool) -> (edge: CGFloat, step: CGFloat)? {
    let n = CGFloat(count)
    switch how {
    case 5: let v = max(0, free) / n; return (v / 2, v)
    case 6: let v = max(0, free) / (n + 1); return (v, v)
    case 3, 4: return count > 1 ? (0, max(new || how == 4 ? 0 : -.infinity, free / (n - 1))) : (how == 3 && !new ? free / 2 : 0, 0)
    default: return nil } }

  /// Layers in lines: rows for a frame that runs across, columns for one that runs down. `d` is the direction of a line, `w` the frame's size along it and `h` across it.
  private func wrapped(_ n: Node, _ d: Int, _ list: [Kid], _ w: CGFloat?, _ h: CGFloat?, _ now: CGSize) -> Answer {
    var kids = list; let c = 1 - d, f = n.p.flow, all = Self.pads(n), pad = [all[d], all[c], all[d + 2], all[c + 2]], gap = n.p.gap ?? 0, even = n.spreads, new = (f?.version ?? 0) > 0
    let limit = w ?? (Self.limits(n, d).upperBound), room = limit - pad[0] - pad[2], least = even ? 0 : gap
    for i in kids.indices { size(&kids[i], main: d, nil, nil) }
    func limits(_ k: Kid, _ e: Int) -> ClosedRange<CGFloat> { Self.limits(k.node, k.side ? 1 - e : e) }
    // A filling layer is as long as it must be when lines are made, then takes what is left on its line.
    func width(_ k: Kid) -> CGFloat { k.fillMain ? max(limits(k, d).lowerBound, 0) : k.box.size[d] }
    var rows: [Range<Int>] = [], from = 0, x: CGFloat = 0
    for i in kids.indices { let v = width(kids[i]); if i > from, x + least + v > room + 0.01 { rows.append(from..<i); from = i; x = v } else { x += (i > from ? least : 0) + v } }
    rows.append(from..<kids.count)
    var tall: [CGFloat] = []
    for r in rows {
      let grow = r.filter { kids[$0].fillMain }
      if !grow.isEmpty, room.isFinite { let each = max(0, room - least * CGFloat(r.count - 1) - r.reduce(0) { $0 + (kids[$1].fillMain ? 0 : kids[$1].box.size[d]) }) / CGFloat(grow.count); for i in grow { size(&kids[i], main: d, Self.clamp(each, limits(kids[i], d)), nil) } }
      tall.append(r.map { kids[$0].box.size[c] }.max() ?? 0) }
    let wide = w ?? Self.clamp((rows.map { r in r.reduce(0) { $0 + kids[$1].box.size[d] } + least * CGFloat(r.count - 1) }.max() ?? 0) + pad[0] + pad[2], Self.limits(n, d)), between = n.rowGap
    let sum = tall.reduce(0, +), high = h ?? Self.clamp(sum + between * CGFloat(rows.count - 1) + pad[1] + pad[3], Self.limits(n, c))
    let free = high - pad[1] - pad[3] - sum, apart = f?.spread == 1 && rows.count > 1 ? max(0, free / CGFloat(rows.count - 1)) : between, spare = free - apart * CGFloat(rows.count - 1), letters = f?.alignCross == 3 && d == 0
    var y = pad[1] + (f?.spread == 1 ? 0 : f?.alignCross == 1 ? spare / 2 : f?.alignCross == 2 ? spare : 0), seats: [Seat] = []
    for (r, t) in zip(rows, tall) {
      for i in r where kids[i].fillCross { size(&kids[i], main: d, kids[i].fillMain ? kids[i].box.size[d] : nil, Self.clamp(t, limits(kids[i], c))) }
      // A layer that is alone on a line stands at the start of it. Only one that is alone in the whole frame is in the middle.
      let left = wide - pad[0] - pad[2] - r.reduce(0) { $0 + kids[$1].box.size[d] }, auto = Self.shares(f?.alignMain, left, r.count, new || r.count > 1 || rows.count > 1), step = auto?.step ?? gap, slack = left - step * CGFloat(r.count - 1)
      var x = pad[0] + (auto != nil ? auto!.edge : f?.alignMain == 1 ? slack / 2 : f?.alignMain == 2 ? slack : 0); let line = letters ? r.map { base(kids[$0]) }.max() ?? 0 : 0
      for i in r { var o = CGPoint.zero; o[d] = x; o[c] = y + cross0(kids[i], t - kids[i].box.size[c], letters || f?.alignCross != 3 ? f?.alignCross ?? 0 : 0, line); seats.append(seat(kids[i], o)); x += kids[i].box.size[d] + step }
      y += t + apart }
    var z = CGSize.zero; z[d] = wide; z[c] = high; return Answer(size: z, seats: seats + held(n, now, z))
  }

  // MARK: Checking against the file
  /// Whether arranging a frame again, as the file has it, puts everything where it is now.
  func trusts(_ n: Node) -> Bool {
    let id = ObjectIdentifier(n); if let t = trust[id] { return t }
    let ok = Solver.agrees(n); trust[id] = ok; if ok, let m = n.p.stack, m < 3, n.hugs(2 - m) { let d = m - 1
      for k in n.children where k.flows && k.fills(1 - d) && k.p.stack != nil && !Self.quarter(k) { let s = Solver(); s.careful = false; if let z = k.p.size, let v = s.natural(k, 1 - d, z[d]), v > z[1 - d] + Self.close { spilling.insert(ObjectIdentifier(k)) } } }
    if ok, let m = n.p.stack, m < 3, let z = n.p.size { for d in 0...1 where n.hugs(d) && !(d == m - 1 && n.p.flow?.wrap == true) { let r = Self.limits(n, d)
      for k in n.children where k.flows && k.fills(d) && k.p.stack != nil && !Self.quarter(k) { let s = Solver(); s.careful = false; s.enter = enter
        if let q = k.p.size, let v = s.natural(k, d, q[1 - d]), !(abs(v - q[d]) <= Self.close || v > q[d] && z[d] >= r.upperBound - Self.close || v < q[d] && (z[d] <= r.lowerBound + Self.close || d != m - 1 && n.children.contains { $0 !== k && $0.flows && !$0.fills(d) })) { steady.insert(ObjectIdentifier(k)) } } } }
    if !ok { strangers.append(n) }; return ok }
  /// Whether a layer that fills counts with what its contents need now.
  private func follows(_ n: Node) -> Bool { touched.contains(ObjectIdentifier(n)) && !steady.contains(ObjectIdentifier(n)) }
  /// Remembers frames that were in order before a change, so they can be judged after it.
  func vouch(_ n: Node) { _ = trusts(n) }
  public static func agrees(_ n: Node) -> Bool { off(n) == nil }
  /// What Tern would place differently in one frame, taking the sizes of its contents from the file.
  public static func off(_ n: Node, _ c: CGFloat = close) -> String? {
    if let m = n.p.stack, m > 3 || m == 3 && (n.gridColumns.isEmpty || n.gridRows.isEmpty) { return "grid" }     // not a kind Tern can arrange
    let s = Solver(); s.careful = false; s.touched = [ObjectIdentifier(n)]; let z = n.p.size ?? .zero
    let a = s.solve(n, n.fills(0) || !n.hugs(0) ? z.width : nil, n.fills(1) || !n.hugs(1) ? z.height : nil)
    return s.differs(n, a, c) }
  func differs(_ n: Node, _ a: Answer, _ c: CGFloat) -> String? {
    let z = n.p.size ?? .zero
    func far(_ x: CGFloat, _ y: CGFloat) -> Bool { !(abs(x - y) <= c) }      // also when one is not a number
    if far(a.size.width, z.width) { return "width" }; if far(a.size.height, z.height) { return "height" }
    for s in a.seats ?? [] { let q = s.node.p.size ?? .zero, t = s.node.p.transform ?? .identity
      if far(q.width, s.size.width) { return "layer width" }; if far(q.height, s.size.height) { return "layer height" }
      if far(t.tx, s.at.tx) { return "x" }; if far(t.ty, s.at.ty) { return "y" } }
    return nil }
  /// One frame in words, with where the file has things and where Tern would put them. For tests.
  public static func show(_ n: Node) -> String {
    func num(_ v: CGFloat) -> String { String(format: "%.3f", v) }
    func say(_ n: Node) -> String { let f = n.p.flow ?? Flow(), z = n.p.size ?? .zero, t = n.p.transform ?? .identity
      return "#\(n.index) \(n.p.type ?? "") '\((n.p.name ?? "").prefix(24))' \(num(z.width))x\(num(z.height)) at \(num(t.tx)),\(num(t.ty))\(abs(t.b) > 1e-6 ? " turned" : "") stack=\(n.p.stack ?? 0) gap=\(n.p.gap ?? 0) pads=\(f.pads.map { $0.map { "\($0)" } ?? "-" }.joined(separator: ",")) align=\(f.alignMain ?? 0)/\(f.alignCross ?? 0) size=\(f.sizeMain.map(String.init) ?? "-")/\(f.sizeCross.map(String.init) ?? "-") wrap=\(f.wrap ?? false) cross=\(f.crossGap ?? -1) spread=\(f.spread ?? -1) borders=\(f.borders ?? false) stroke=\((n.p.strokes ?? []).filter(\.visible).count)x\(n.p.strokeWeight ?? 0)/\(n.p.strokeAlign ?? 0)\(n.p.sided == true ? " sides \(n.p.sides ?? [])" : "") grow=\(f.grow ?? 0) self=\(f.alignSelf ?? -1) min=\(f.least ?? .zero) max=\(f.most ?? .zero) hold=\(f.across ?? 0)/\(f.down ?? 0) auto=\(f.autoSize ?? -1) ratio=\(f.ratio ?? .zero) \(n.p.visible == false ? "HIDDEN" : "") \(n.p.absolute == true ? "ABS" : "")" }
    let s = Solver(); s.careful = false; s.touched = [ObjectIdentifier(n)]; let z = n.p.size ?? .zero, a = s.solve(n, n.fills(0) || !n.hugs(0) ? z.width : nil, n.fills(1) || !n.hugs(1) ? z.height : nil)
    var o = say(n) + "\n   -> \(num(a.size.width))x\(num(a.size.height)) in \(n.parent.map(say) ?? "?")"
    for k in n.children { let q = a.seats?.first { $0.node === k }; o += "\n   " + say(k) + (q.map { "\n        -> \(num($0.size.width))x\(num($0.size.height)) at \(num($0.at.tx)),\(num($0.at.ty))" } ?? "") }
    return o }
}
