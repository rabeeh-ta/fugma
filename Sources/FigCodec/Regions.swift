import Foundation
import CoreGraphics
import simd

/// A closed part of a drawing that can have a fill of its own: https://help.figma.com/hc/en-us/articles/360039957634
public struct Region {
  /// The lines around it, then those around each hole.
  public let loops: [[Int]]
  /// What it covers, in the units of the points, with rounded corners as they show.
  public let path: CGPath, box: CGRect, size: CGFloat
  public let lines: Set<Int>
  public func contains(_ p: CGPoint) -> Bool { box.contains(p) && path.contains(p) }
}

extension Network {
  /// All closed parts, whether or not they are filled. Lines that lead nowhere have no part in them. A line that crosses another without a point there doesn't divide anything.
  public func regions(_ look: StrokeLook = StrokeLook()) -> [Region] {
    guard !pieces.isEmpty else { return [] }; let one = CGSize(width: 1, height: 1), bridge = bridges()
    // Every line is walked in both directions: way 2i from its start, 2i + 1 from its end.
    func start(_ h: Int) -> Int { h & 1 == 0 ? pieces[h >> 1].a : pieces[h >> 1].b }; func end(_ h: Int) -> Int { start(h ^ 1) }
    var ways = [[Int]](repeating: [], count: points.count); for i in pieces.indices where !bridge[i] { ways[pieces[i].a].append(2 * i); ways[pieces[i].b].append(2 * i + 1) }
    // Where more than two meet they are put in order around the point, seen from a little way off.
    for p in ways.indices where ways[p].count > 2 {
      let all = ways[p].map { h -> Curve in let c = curve(h >> 1, one, from: pieces[h >> 1].a); return h & 1 == 0 ? c : c.back }, near = (all.map(\.length).min() ?? 0) * 0.05
      let turn = all.map { c -> CGFloat in let q = c.at(c.t(after: near)); return atan2(q.y - c.a.y, q.x - c.a.x) }; ways[p] = ways[p].indices.sorted { turn[$0] < turn[$1] }.map { ways[p][$0] } }
    var after = [Int](repeating: -1, count: pieces.count * 2); for l in ways { for (k, h) in l.enumerated() { after[h ^ 1] = l[(k + 1) % l.count] } }
    // Each round goes along one part, with that part always on the same side. The largest round of lines that hang together goes the other way: it is their outer edge.
    var used = [Bool](repeating: false, count: pieces.count * 2), whole = [Int](repeating: -1, count: points.count), rounds: [(ways: [Int], size: CGFloat)] = [], groups: [[Int]] = []
    func area(_ l: [Int]) -> CGFloat { var s: CGFloat = 0; for h in l { let c = h & 1 == 0 ? curve(h >> 1, one, from: pieces[h >> 1].a) : curve(h >> 1, one, from: pieces[h >> 1].a).back; var p = c.a; let n = c.straight ? 1 : 12
      for i in 1...n { let q = i == n ? c.b : c.at(CGFloat(i) / CGFloat(n)); s += p.x * q.y - q.x * p.y; p = q } }; return s / 2 }
    for i in pieces.indices where !bridge[i] && whole[pieces[i].a] < 0 {     // the points that hang together
      var rest = [pieces[i].a]; whole[rest[0]] = groups.count; while let p = rest.popLast() { for h in ways[p] where whole[end(h)] < 0 { whole[end(h)] = groups.count; rest.append(end(h)) } }; groups.append([]) }
    for h in used.indices where !bridge[h >> 1] && !used[h] { var l: [Int] = [], at = h; while !used[at] { used[at] = true; l.append(at); at = after[at] }; groups[whole[start(h)]].append(rounds.count); rounds.append((l, area(l))) }
    func loop(_ r: Int) -> [Int] { rounds[r].ways.map { $0 >> 1 } }
    var out: [(outer: Int, holes: [Int], path: CGPath, box: CGRect, size: CGFloat, group: Int)] = [], edges: [(round: Int, group: Int)] = []
    // The outer edge is the round against the sense of all others, so the one that differs most from their sum.
    for (g, l) in groups.enumerated() { let edge = l.max { abs(rounds[$0].size) == abs(rounds[$1].size) ? rounds[$0].size > rounds[$1].size : abs(rounds[$0].size) < abs(rounds[$1].size) }!; edges.append((edge, g))
      for r in l where r != edge { let a = Area(loops: [loop(r)]), p = fill(a, one, look), b = p.boundingBoxOfPath; guard !b.isNull, b.width > 1e-4, b.height > 1e-4 else { continue }; out.append((r, [], p, b, abs(rounds[r].size), g)) } }
    // What lies apart from other lines but within them is a hole in the smallest part around it.
    if groups.count > 1 { for (r, g) in edges { let h = rounds[r].ways[0], c = curve(h >> 1, one, from: pieces[h >> 1].a).at(0.5); var best: Int?
      for i in out.indices where out[i].group != g && out[i].box.contains(c) && out[i].size > abs(rounds[r].size) && out[i].path.contains(c) && best.map({ out[i].size < out[$0].size }) ?? true { best = i }; if let best { out[best].holes.append(r) } } }
    return out.map { x in var l = [loop(x.outer)], p = x.path, s = x.size; if !x.holes.isEmpty { let way = rounds[x.outer].size
      for h in x.holes { l.append((rounds[h].size < 0) == (way < 0) ? rounds[h].ways.reversed().map { $0 >> 1 } : loop(h)); s -= abs(rounds[h].size) }; p = fill(Area(loops: l), one, look) }; return Region(loops: l, path: p, box: x.box, size: s, lines: Set(l.joined())) } }

  /// Lines that are on no way round.
  private func bridges() -> [Bool] {
    var out = [Bool](repeating: false, count: pieces.count), ways = [[Int32]](repeating: [], count: points.count); for (i, s) in pieces.enumerated() { ways[s.a].append(Int32(i)); ways[s.b].append(Int32(i)) }
    var seen = [Int](repeating: -1, count: points.count), low = seen, now = 0
    for root in points.indices where seen[root] < 0 { var stack = [(p: root, by: -1, next: 0)]; seen[root] = now; low[root] = now; now += 1
      while let t = stack.last { if t.next < ways[t.p].count { stack[stack.count - 1].next += 1; let i = Int(ways[t.p][t.next]); if i == t.by { continue }; let q = pieces[i].other(t.p)
          if q == t.p { continue }; if seen[q] < 0 { seen[q] = now; low[q] = now; now += 1; stack.append((q, i, 0)) } else { low[t.p] = min(low[t.p], seen[q]) } }
        else { stack.removeLast(); if let up = stack.last { low[up.p] = min(low[up.p], low[t.p]); if low[t.p] > seen[up.p] { out[t.by] = true } } } } }
    for (i, s) in pieces.enumerated() where s.a == s.b && s.isStraight { out[i] = true }; return out }
}

extension CGPath {
  /// A place well inside, on the fill.
  func inside(_ rule: CGPathFillRule = .winding) -> CGPoint? {
    let b = boundingBoxOfPath; guard !b.isNull, b.width > 0, b.height > 0 else { return nil }; var best: (p: CGPoint, wide: Int)?
    // Not at halves or quarters, where edges like to be.
    for f in [0.4973, 0.3119, 0.6883, 0.1307, 0.8691, 0.0413, 0.9587] as [CGFloat] { let y = b.minY + b.height * f; var from: Int?
      for i in 0...96 { let on = i < 96 && contains(CGPoint(x: b.minX + b.width * (CGFloat(i) + 0.5) / 96, y: y), using: rule); if on, from == nil { from = i }; if !on, let s = from { from = nil; if i - s > best?.wide ?? 0 { best = (CGPoint(x: b.minX + b.width * CGFloat(i + s) / 192, y: y), i - s) } } }
      if let w = best?.wide, w > 24 { break } }
    return best?.p }
}

extension Shape {
  /// The fills of the regions: which part of the points' own list covers a place on top of the others.
  func area(at p: CGPoint) -> Int? { let one = CGSize(width: 1, height: 1); return net.areas.indices.last { net.fill(net.areas[$0], one, look).contains(p, using: net.areas[$0].evenOdd ? .evenOdd : .winding) } }
  /// Gives a region a style of its own, or takes its fill away with nil. Areas that hold several regions are divided first. False when that can't be done.
  @discardableResult mutating func paint(_ r: Region, _ style: UInt32?, of all: [Region]) -> Bool {
    net.nameAreas(); let one = CGSize(width: 1, height: 1); guard let spot = r.path.inside() else { return false }
    func rule(_ a: Network.Area) -> CGPathFillRule { a.evenOdd ? .evenOdd : .winding }
    var spots: [CGPoint?]?, out: [Network.Area] = [], at: Int?, over = false
    for a in net.areas {
      if Set(a.loops.joined()) == r.lines { if let k = at { out.remove(at: k) }; at = out.count; over = false; out.append(a); continue }
      let p = net.fill(a, one, look); guard p.contains(spot, using: rule(a)) else { out.append(a); continue }
      if spots == nil { spots = all.map { $0.path.inside() } }; let within = all.indices.filter { k in spots![k].map { p.contains($0, using: rule(a)) } ?? false }, whole = Self.size(p, rule(a))
      // One that is more than the regions in it can't be divided. A new fill lies over it.
      guard within.count > 1, abs(within.reduce(0) { $0 + all[$1].size } - whole) < max(whole * 0.01, 1e-3) else { if style == nil { return false }; over = true; out.append(a); continue }
      out += within.filter { all[$0].lines != r.lines }.map { Network.Area(style: a.style, loops: all[$0].loops) }; if let k = at { out.remove(at: k) }; at = out.count; over = false; out.append(Network.Area(style: a.style, loops: r.loops)) }
    if let k = at { let own = out.remove(at: k); if let style { out.insert(Network.Area(style: style, evenOdd: own.evenOdd, loops: own.loops), at: over ? out.count : k) } } else if let style { out.append(Network.Area(style: style, loops: r.loops)) }
    net.areas = out; return true }
  /// How much an outline covers.
  static func size(_ p: CGPath, _ rule: CGPathFillRule) -> CGFloat {
    var s: CGFloat = 0, from = CGPoint.zero, at = from
    func to(_ b: CGPoint) { s += at.x * b.y - b.x * at.y; at = b }
    func bend(_ a: CGPoint, _ c: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint { let u: CGFloat = 1 - t, x: CGFloat = u * u * a.x + 2 * u * t * c.x + t * t * b.x, y: CGFloat = u * u * a.y + 2 * u * t * c.y + t * t * b.y; return CGPoint(x: x, y: y) }
    p.normalized(using: rule).applyWithBlock { (e: UnsafePointer<CGPathElement>) -> Void in let q = e.pointee.points
      switch e.pointee.type { case .moveToPoint: at = q[0]; from = at; case .addLineToPoint: to(q[0]); case .closeSubpath: to(from)
        case .addQuadCurveToPoint: let a = at, c = q[0], b = q[1]; for i in 1...12 { to(bend(a, c, b, CGFloat(i) / 12)) }
        case .addCurveToPoint: let k = Curve(a: at, c: q[0], d: q[1], b: q[2], straight: false); for i in 1...12 { to(i == 12 ? q[2] : k.at(CGFloat(i) / 12)) }
        @unknown default: break } }
    return abs(s) / 2 }
}

/// A fill that belongs to no layer yet, such as the one the Paint tool gives to regions.
public struct LooseFill: Equatable, Sendable {
  /// As it is written in a file with this schema, and what that shows.
  public internal(set) var data: Data; let shown: Shown
  final class Shown: @unchecked Sendable { let paint: Paint; init(_ p: Paint) { paint = p } }
  /// The shared style it follows: which one, how a layer points at it, and all it paints with.
  struct Worn: Sendable { let id: GUID, link: Data, values: Data }
  var worn: Worn?
  /// How see-through the variable of its color was where it was taken. What someone chose on top of that stays in another mode.
  var strength: CGFloat?
  /// The picture it shows, as long as that may not be in the file yet.
  public internal(set) var photo: Photo?
  public var paint: Paint { shown.paint }
  public var style: GUID? { worn?.id }
  public static func == (a: LooseFill, b: LooseFill) -> Bool { a.style == b.style && (a.style != nil || a.data == b.data || a.paint.looks(like: b.paint)) }
}
extension Paint {
  /// Whether two fills can't be told apart, here and in every mode: colors that follow a variable are the same when the variable is.
  func looks(like o: Paint) -> Bool {
    guard type == o.type, visible == o.visible, abs(opacity - o.opacity) < 0.002, max(blend, 1) == max(o.blend, 1), colorVar == o.colorVar, image == o.image else { return false }
    func same(_ a: [CGFloat], _ b: [CGFloat]) -> Bool { a.count == b.count && Swift.zip(a, b).allSatisfy { abs($0 - $1) < 0.002 } }
    if type == 0 { return colorVar != nil || same(color, o.color) }; func parts(_ t: CGAffineTransform) -> [CGFloat] { [t.a, t.b, t.c, t.d, t.tx, t.ty] }
    if type == 5 { return scaleMode == o.scaleMode && abs(scale - o.scale) < 0.002 && adjust == o.adjust && same(parts(transform), parts(o.transform)) }
    if type == 8, let a = pattern, let b = o.pattern { return a.source == b.source && a.kind == b.kind && a.across == b.across && a.down == b.down && abs(scale - o.scale) < 0.002 && same([a.gap.x, a.gap.y], [b.gap.x, b.gap.y]) }
    guard type < 5 else { return false }
    return stops.count == o.stops.count && stops.indices.allSatisfy { k in link(stop: k) == o.link(stop: k) && (link(stop: k) != nil || same(stops[k].0, o.stops[k].0)) && abs(stops[k].1 - o.stops[k].1) < 0.002 } && Swift.zip(parts(transform), parts(o.transform)).allSatisfy { abs($0 - $1) < 0.002 } }
}

extension Props {
  /// What regions with a fill of their own are painted with.
  var regionFills: [Paint] { let p = self; guard p.type != "TEXT", let t = p.styleTable, !t.isEmpty, let l = p.fillGeo else { return [] }; var o: [Paint] = []; for g in l where g.style != 0 { o += t[Int(g.style)] ?? [] }; return o }
  /// All fills of a layer, those of its regions too.
  public var allFills: [Paint] { let p = self, own = regionFills; return own.isEmpty ? p.fills ?? [] : (p.fills ?? []) + own }
  /// The fills of one of its outlines.
  func fills(of g: PathRef) -> [Paint] { let p = self; return (g.style == 0 ? nil : p.styleTable?[Int(g.style)]) ?? p.fills ?? [] }
}
extension Painter {
  func paints(_ n: Node, _ g: PathRef) -> [Paint] { n === bare ? [] : n.p.fills(of: g) }
  /// Whether a fill hides what is behind the whole layer.
  func hidesBehind(_ n: Node) -> Bool { guard n !== bare else { return false }; if n.p.styleTable == nil || n.isWords { return paints(n).contains(where: \.solid) }; return fillGeometry(n)?.allSatisfy { n.p.fills(of: $0).contains(where: \.solid) } ?? paints(n).contains(where: \.solid) }
}

extension Scene {
  public func looseFill(_ data: Data) throws -> LooseFill { LooseFill(data: data, shown: .init(try read(data) { try self.paint(&$0) })) }
  public func looseFill(color c: [CGFloat], opacity: CGFloat = 1) throws -> LooseFill {
    try looseFill(rewrite("Paint", Data([0]), ["type": encoded(0), "color": encoded(c[0], c[1], c[2], 1), "opacity": encoded(opacity), "visible": Data([1]), "blendMode": encoded(1)])) }
  /// A shared color style as a fill to go on with.
  public func looseFill(style st: SharedStyle) throws -> LooseFill {
    let v = try own(st.node)[st.kind.field] ?? Data([0]), l = v == Data([0]) ? [] : try items("Paint", v); guard st.kind == StyleSlot.fill.kind, !l.isEmpty else { throw Refusal(message: "This style has no color") }
    var f = try looseFill(l.last { d in (try? read(d) { try self.paint(&$0) })?.visible == true } ?? l[l.count - 1]); f.worn = .init(id: st.id, link: try link(st), values: v); return f }
  /// The first fill of a layer that shows, or its style, as one to go on with.
  public func looseFill(of n: Node) -> LooseFill? {
    if case .one(let st)? = styleUses(n)[.fill], let f = try? looseFill(style: st) { return f }
    guard let l = n.p.fills, let i = l.firstIndex(where: \.visible), let raw = try? rawPaints(n, .fills), raw.count == l.count, var f = try? looseFill(raw[i]) else { return nil }; f.strength = f.paint.colorLink.flatMap { strength($0, n) }; return f }
  private func strength(_ g: GUID, _ n: Node?) -> CGFloat? { guard let n, case .color(let c)? = modes.worth(g, at: n) else { return nil }; return c.count > 3 ? c[3] : 1 }
  /// The fill as it is now for this layer: what its style paints with, and its variables in the mode there.
  func renewed(_ f: LooseFill, on n: Node) throws -> LooseFill {
    if let w = f.worn { return try styleRecord(w.link).flatMap(style(at:)).map { try looseFill(style: $0) } ?? f }
    if let g = f.paint.colorLink, let a = strength(g, n) { let was = f.strength ?? a, o = was > 0.001 ? min(f.paint.opacity / was * a, 1) : a, q = try change(f, .follow(0, g), on: n); return abs(q.paint.opacity - o) < 0.0005 ? q : try change(q, .opacity(0, o)) }
    var q = f; for (k, g) in f.paint.stopVars ?? [] where strength(g, n) != nil { q = try change(q, .followStop(0, k, g), on: n) }; return q }
  /// Changes such a fill. It no longer follows a style then. `n` is the layer it is meant for: a variable has the value of the mode there, and no layer repeats itself.
  public func change(_ f: LooseFill, _ c: PaintChange, on n: Node? = nil) throws -> LooseFill {
    func here() throws -> Node { guard let n else { throw Refusal(message: "Select a shape first") }; return n }; var ch: [String: Data?]
    switch c {
    case .color(_, let v): ch = try f.paint.type == 0 ? [:] : gradient(f.data, f.paint, .kind(0, 0)); ch.merge(["color": encoded(v[0], v[1], v[2], 1), "colorVar": nil as Data?, "authoredColor": nil as Data?]) { $1 }
    case .opacity(_, let v): ch = ["opacity": encoded(min(max(v, 0), 1)), "authoredColor": nil as Data?]
    case .blend(_, let v): ch = ["blendMode": encoded(min(max(v, 1), 18))]
    case .follow(_, let g): ch = try tinted(g, f.paint, here())
    case .followStop(_, let k, let g): ch = try tinted(stop: k, g, f.data, f.paint, here())
    case .pattern(_, let p): ch = try woven(f.paint, p, here())
    case .kind, .stops, .transform: ch = try gradient(f.data, f.paint, c)
    default: throw Refusal(message: "A region takes one fill") }
    var q = try looseFill(rewrite("Paint", f.data, ch.filter { knows("Paint", $0.key) })); if q.paint.type == 5 { q.photo = f.photo }; if q.paint.colorLink != nil { q.strength = f.strength; if case .follow(_, let g?) = c { q.strength = strength(g, n) } }; return q }
  /// Another picture for it, or how that lies in the layer.
  public func change(_ f: LooseFill, picture c: PictureChange, on n: Node) throws -> LooseFill {
    guard let ch = try pictured(f.data, f.paint, c, in: n.p.size ?? .zero) else { return f }; var q = try looseFill(rewrite("Paint", f.data, ch.filter { knows("Paint", $0.key) })); if case .use(let p) = c { q.photo = p } else { q.photo = f.photo }; return q }
  /// Does something that shows a picture, as one step with putting that picture in the file.
  public func with<T>(_ p: Photo?, _ a: Archive, _ f: () throws -> (Step, T)) throws -> (Step, T) {
    guard let p else { return try f() }; var out: T?; let s = try recorded(a) { addImage("images/" + p.hash, p.data, recorder!, a); out = try f().1 }; return (s, out!) }

  private func styleID(_ d: Data?) -> GUID? { if case .one(let s) = use(d) { s.id } else { nil } }
  private func styleID(of n: Node) -> GUID? { if case .one(let s)? = styleUses(n)[.fill] { s.id } else { nil } }
  /// The shared style a region follows.
  public func style(_ s: Shape, _ r: Region, on n: Node) -> GUID? {
    var q = s; q.net.nameAreas(); guard let p = r.path.inside(), let i = q.area(at: p) else { return nil }; let id = q.net.areas[i].style; if id == 0 { return styleID(of: n) }
    return q.table.first { $0.id == id }.flatMap { try? fields("NodeChange", $0.data)["styleIdForFill"] }.flatMap { styleID($0) } }
  /// The style by which a region gets this fill. 0 is the fill of the layer itself.
  func style(_ s: inout Shape, _ f: LooseFill, on n: Node) throws -> UInt32 {
    let f = try renewed(f, on: n)
    if let l = n.p.fills, styleID(of: n) == f.style, f.style != nil || l.count == 1 && l[0].looks(like: f.paint) { return 0 }
    for (id, d) in s.table { let e = try fields("NodeChange", d); guard e["fillPaints"] != nil, e.keys.allSatisfy({ ["styleID", "styleIdForFill", "fillPaints"].contains($0) }) else { continue }
      if f.style != nil { if styleID(e["styleIdForFill"]) == f.style { return id }; continue }
      guard !isLinked(e), let l = try? items("Paint", e["fillPaints"]), l.count == 1, let q = try? looseFill(l[0]), q == f else { continue }; return id }
    let id = (s.table.map(\.id).max() ?? 0) + 1
    s.table.append((id, try rewrite("NodeChange", Data([0]), ["styleID": encoded(Int(id)), "styleIdForFill": f.worn?.link ?? nobody(), "fillPaints": f.worn?.values ?? encoded(list: [f.data])]))); return id }
  public func fillEntriesForTests(_ s: Shape) throws -> Int { try s.table.filter { try fields("NodeChange", $0.data)["fillPaints"] != nil }.count }
  private func isLinked(_ e: [String: Data]) -> Bool { guard let v = e["styleIdForFill"] else { return false }; return v != (try? nobody()) }
  /// Lets a layer show these fills of its regions.
  func setRegions(_ n: Node, _ s: Shape) { let t = s.table.isEmpty ? [:] : regionPaints(s); n.p.styleTable = t.isEmpty ? nil : t }
  /// What each entry of the table paints with. Entries that only say something about points aren't among them.
  func regionPaints(_ s: Shape) -> [Int: [Paint]] { var o: [Int: [Paint]] = [:]; for (id, d) in s.table { if let q = try? read(d, { try self.props(&$0, d) }), let l = styled(q.fillStyle) ?? q.fills { o[Int(id)] = l } }; return o }
  /// The fills a region shows now. nil when it has none, or only hidden ones.
  public func fills(_ s: Shape, _ r: Region, on n: Node) -> [Paint]? {
    var q = s; q.net.nameAreas(); guard let p = r.path.inside(), let i = q.area(at: p) else { return nil }; let id = Int(q.net.areas[i].style), l = (id == 0 ? nil : regionPaints(q)[id]) ?? n.p.fills ?? []; return l.contains { $0.visible && $0.opacity > 0 } ? l : nil }
  /// Whether a region already looks as this fill would make it.
  public func wears(_ s: Shape, _ r: Region, _ f: LooseFill, on n: Node) -> Bool { guard let l = fills(s, r, on: n), style(s, r, on: n) == f.style else { return false }; let f = (try? renewed(f, on: n)) ?? f; return f.style != nil || l.count == 1 && l[0].looks(like: f.paint) }

  /// Gives a region a fill, or takes its fill away with nil. False when nothing changed.
  @discardableResult public func fill(_ s: inout Shape, _ r: Region, _ f: LooseFill?, of all: [Region], on n: Node) throws -> Bool {
    let was = s; var q = s; q.net.nameAreas()
    // Regions that only say that they are empty are no longer needed next to others.
    let hidden = Set(try q.table.filter { try isEmpty($0.data) }.map(\.id)); if let f {
      let id = try style(&q, f, on: n); guard q.paint(r, id, of: all) else { return false }; if q.net.areas.contains(where: { !hidden.contains($0.style) }) { q.net.areas.removeAll { hidden.contains($0.style) } } }
    else { guard fills(s, r, on: n) != nil, q.paint(r, nil, of: all) else { return false }
      // Without any region every closed line would be filled again. So the last one stays, with a fill that is hidden.
      if q.net.areas.isEmpty { let id = (q.table.map(\.id).max() ?? 0) + 1, none = try rewrite("Paint", looseFill(color: [0.85, 0.85, 0.85]).data, ["visible": Data([0])])
        q.table.append((id, try rewrite("NodeChange", Data([0]), ["styleID": encoded(Int(id)), "styleIdForFill": try nobody(), "fillPaints": encoded(list: [none])]))); q.net.areas = [.init(style: id, loops: r.loops)] } }
    q.tidyTable(); s = q; return s.net != was.net || s.table.map(\.data) != was.table.map(\.data) }
  private func isEmpty(_ d: Data) throws -> Bool { let q = try read(d) { try self.props(&$0, d) }; guard let l = q.fills, !l.isEmpty else { return false }; return !l.contains(where: \.visible) }
  /// The same for a layer, as one step.
  public func fill(_ n: Node, at p: CGPoint, _ f: LooseFill?) throws -> (Step, Node)? {
    var s = try points(of: n); let all = s.net.regions(s.look); guard let r = all.filter({ $0.contains(p) }).min(by: { $0.size < $1.size }), try fill(&s, r, f, of: all, on: n) else { return nil }; return try setPoints(n, Settled(s)) }
}
extension Scene {
  /// Another color, or one that follows a variable, for the regions of a vector that have a fill of their own. nil when none of them has the old one.
  func regions(_ d: Data, _ n: Node, _ c: ColourSurvey.Colour, _ to: [CGFloat]?, _ follow: GUID?) throws -> Data? {
    let from = SwapFinder.bytes(c.rgb), used = Set((n.p.fillGeo ?? []).map { Int($0.style) }); var l = try items("NodeChange", fields("VectorData", d)["styleOverrideTable"]), hit = false
    for i in l.indices { let f = try fields("NodeChange", l[i]); guard let own = f["fillPaints"], used.contains(number(int: f["styleID"]) ?? 0) else { continue }
      guard follow != nil else { let (ch, k) = try recolored(f, from, to!, !c.apart || c.source != nil, inside: true); if k > 0 { l[i] = try rewrite("NodeChange", l[i], ch); hit = true }; continue }
      var paints = try items("Paint", own), mine = false
      for k in paints.indices { let p = try read(paints[k]) { try self.paint(&$0) }; guard p.visible, p.opacity > 0 else { continue }
        if p.type == 0, SwapFinder.same(p.color, from) { let a = p.opacity; paints[k] = try rewrite("Paint", paints[k], tinted(follow, p, n).filter { knows("Paint", $0.key) }); if a < 0.999 { paints[k] = try rewrite("Paint", paints[k], ["opacity": encoded(a)]) }; mine = true }
        else if p.isGradient, p.stops.contains(where: { SwapFinder.same($0.0, from) }) { throw Refusal(message: "A gradient of a region gets its colors one by one, with the Paint tool") } }
      if mine { l[i] = try rewrite("NodeChange", l[i], ["fillPaints": encoded(list: paints), "styleIdForFill": try nobody()]); hit = true } }
    return hit ? try rewrite("VectorData", d, ["styleOverrideTable": encoded(list: l)]) : nil }
}
extension Shape {
  /// Whether both look alike in every detail.
  public func same(as o: Shape) -> Bool { net == o.net && table.count == o.table.count && Swift.zip(table, o.table).allSatisfy { $0.id == $1.id && $0.data == $1.data } }
  /// Entries nothing uses any more go.
  mutating func tidyTable() { let used = Set(net.points.map(\.style)).union(net.pieces.map(\.style)).union(net.areas.map(\.style)); table.removeAll { !used.contains($0.id) } }
}
