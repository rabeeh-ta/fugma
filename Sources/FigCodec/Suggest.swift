import Foundation
import CoreGraphics

/// Suggest auto layout: looks at where the layers of a frame stand, puts the ones that belong together in frames, and turns auto layout on for all of
/// them, so that nothing moves. How it decides, since no source says:
/// 1. The layers are cut into rows or columns wherever there is a free line all the way through. If both are possible, the wider spaces win, and rows win a tie.
/// 2. Where the spaces differ, the widest ones separate parts, and what stands closer together becomes a frame of its own.
/// 3. A layer behind all others that holds them is the background: it ignores auto layout and stretches with the frame. What sticks out of the frame
///    or stays in place while scrolling, and one small layer that lies on the edge of another, ignore it too. Layers that lie over each other in another way stay together in a plain frame, and
///    where the order from back to front could not stay what it is, everything stays as it is.
/// 4. A space much wider than the padding, between parts that reach both ends, is an automatic gap.
/// 5. A frame with drawn shapes and nothing to read in it is a picture, such as an icon, and stays as it is.
/// 6. What spans the whole width fills it, in a row the widest part with words or all parts that are as wide as each other. Frames that had auto layout already, instances, groups and masks stay as they are.
final class LayoutGuess {
  /// A layer that is `fixed` keeps its place when the design scrolls.
  struct Item { let node: Node, box: CGRect; var fixed = false }
  final class Part {
    /// One layer, or a frame around several. A `way` of 0 is a frame without auto layout.
    var item: Item?, parts: [Part] = [], way = 0, gap: CGFloat = 0, between = false, align = 0, back: Item?, under: [Item] = [], apart: [Item] = [], box: CGRect
    /// Room in front of a layer that doesn't stand on the line of the others.
    var lead: CGFloat = 0, node: Node?, shell: Node?
    init(_ b: CGRect) { box = b }
    /// Puts what goes its own way behind or in front of the rest, so that it looks the same. False if it is between two layers.
    func layer(_ place: (Item) -> Int) -> Bool {
      let flow = parts.flatMap(\.items); var front: [Item] = []
      for i in apart { let near = flow.filter { $0.box.insetBy(dx: 0.5, dy: 0.5).intersects(i.box) }, above = near.contains { place($0) > place(i) }, below = near.contains { place($0) < place(i) }
        if above, below { return false }; if above || back.map({ place($0) > place(i) }) == true { under.append(i) } else { front.append(i) } }
      under.sort { place($0) < place($1) }; front.sort { place($0) < place($1) }; apart = front
      return !under.contains { u in front.contains { place($0) < place(u) && $0.box.intersects(u.box) } } }
    var items: [Item] { under + parts.flatMap(\.items) + apart + (item.map { [$0] } ?? []) } }
  static let near: CGFloat = 1
  /// The parts of a direction (0 across, 1 down) with a free line between them, in order.
  static func bands(_ l: [Item], _ d: Int) -> [[Item]] {
    func lo(_ r: CGRect) -> CGFloat { d == 0 ? r.minX : r.minY }; func hi(_ r: CGRect) -> CGFloat { d == 0 ? r.maxX : r.maxY }
    var out: [[Item]] = [], end = -CGFloat.infinity; for i in l.sorted(by: { (lo($0.box), hi($0.box)) < (lo($1.box), hi($1.box)) }) { if out.isEmpty || lo(i.box) >= end - 0.5 { out.append([i]) } else { out[out.count - 1].append(i) }; end = max(end, hi(i.box)) }; return out }
  static func around(_ l: [Item]) -> CGRect { l.reduce(CGRect.null) { $0.union($1.box) } }
  private static func spaces(_ l: [[Item]], _ d: Int) -> [CGFloat] { let b = l.map(around); return zip(b, b.dropFirst()).map { d == 0 ? $1.minX - $0.maxX : $1.minY - $0.maxY } }

  /// `l` from back to front. `inside` is the frame they are in already, if they are all of its layers.
  static func plan(_ l: [Item], inside: CGRect? = nil) -> Part {
    var l = l, frame = inside, out: Part
    if l.count == 1, inside == nil { let p = Part(l[0].box); p.item = l[0]; return p }
    let order = Dictionary(uniqueKeysWithValues: l.enumerated().map { (ObjectIdentifier($1.node), $0) }); func place(_ i: Item) -> Int { order[ObjectIdentifier(i.node)]! }
    var back: Item?, apart: [Item] = []; func plain() -> Part { let p = Part(frame ?? around(l + apart)); p.parts = (l + apart).sorted { place($0) < place($1) }.map { let q = Part($0.box); q.item = $0; return q }; return p }
    if let f = inside { let out = l.filter { $0.fixed || !f.insetBy(dx: -0.5, dy: -0.5).contains($0.box) }; if out.count == l.count { return plain() }; apart += out; l.removeAll { i in out.contains { $0.node === i.node } } }
    if l.count > 1, l[0].node.p.type != "TEXT", l[0].node.p.type != "INSTANCE", !l[0].node.hasChildren, l.dropFirst().allSatisfy({ l[0].box.insetBy(dx: -0.5, dy: -0.5).contains($0.box) }) {
      // In a frame of its own it only counts as the background when it covers the frame.
      if inside == nil || abs(l[0].box.width - inside!.width) <= near && abs(l[0].box.height - inside!.height) <= near { back = l.removeFirst(); frame = frame ?? back!.box }
      // A card that is smaller than the frame: one frame for all of it.
      else { out = Part(inside!); out.way = 2; out.parts = [plan(l)]; out.apart = apart; out.align = side(out.parts.map(\.box), 0, inside!); guard out.layer(place) else { return plain() }; return out } }
    var rows = bands(l, 1), columns = bands(l, 0)
    // A badge on the corner of a picture: the small one on top goes its own way.
    if rows.count == 1, columns.count == 1, l.count > 1, let k = l.indices.dropFirst().filter({ i in l[..<i].contains { $0.box.intersects(l[i].box) && !$0.box.contains(l[i].box) && l[i].box.width * l[i].box.height * 4 <= $0.box.width * $0.box.height } }).min(by: { l[$0].box.width * l[$0].box.height < l[$1].box.width * l[$1].box.height }) {
      var rest = l; let small = rest.remove(at: k); rows = bands(rest, 1); columns = bands(rest, 0); if rest.count == 1 || rows.count > 1 || columns.count > 1 { apart.append(small); l = rest } }
    out = Part(frame ?? around(l)); out.back = back; out.under = back.map { [$0] } ?? []; out.apart = apart
    guard l.count > 1 else { out.way = l.isEmpty ? 0 : 1; out.parts = l.map { let p = Part($0.box); p.item = $0; return p }; if let f = frame, let b = l.first?.box { out.align = side([b], 1, f) }; guard out.layer(place) else { return plain() }; return out }
    let a = spaces(rows, 1), b = spaces(columns, 0)
    guard let most = [a.max(), b.max()].compactMap({ $0 }).max() else { l = (back.map { [$0] } ?? []) + l; return plain() }     // over each other
    let down = (a.max() ?? -1) >= most - 0.005, list = down ? rows : columns, d = down ? 1 : 0, gaps = down ? a : b; out.way = d + 1; out.gap = max(0, most)
    var parts: [[Item]] = [list[0]]; for (g, x) in zip(gaps, list.dropFirst()) { if g >= most - near { parts.append(x) } else { parts[parts.count - 1] += x } }
    // From back to front again within each part.
    out.parts = parts.map { plan($0.sorted { place($0) < place($1) }) }; guard out.layer(place) else { return plain() }
    // A badge doesn't count for the space beside it, unless the spaces would differ then.
    if out.parts.contains(where: { !$0.apart.isEmpty }) {
      let real = zip(out.parts, out.parts.dropFirst()).map { d == 0 ? $1.box.minX - $0.box.maxX : $1.box.minY - $0.box.maxY }
      if let v = real.max(), v - real.min()! <= near { out.gap = max(0, v) } else { for p in out.parts where !p.apart.isEmpty { p.box = around(p.items) } } }
    let whole = around(l), c = 1 - d; if out.gap == max(0, most) { let even = gaps.filter { $0 >= most - near }; out.gap = max(0, (even.reduce(0, +) / CGFloat(even.count) * 100).rounded() / 100) }; out.align = side(out.parts.map(\.box), c, frame ?? whole)
    // Far apart, and as far from both ends of the frame: the space between them is what gives.
    if let f = frame { let lead = d == 0 ? whole.minX - f.minX : whole.minY - f.minY, tail = d == 0 ? f.maxX - whole.maxX : f.maxY - whole.maxY; out.between = abs(lead - tail) <= near && most > max(48, lead * 3) }
    // What doesn't stand on the line of the others gets room in front of it.
    if out.align == 0 { let line = out.parts.map { c == 0 ? $0.box.minX : $0.box.minY }.min()!; for p in out.parts { let v = (c == 0 ? p.box.minX : p.box.minY) - line; if v > near { p.lead = v } } }
    return out }
  /// The side the boxes line up on: 0 start, 1 middle, 2 end. One alone, or as long as the others, stands where the frame has it.
  private static func side(_ l: [CGRect], _ d: Int, _ f: CGRect) -> Int {
    func far(_ k: (CGRect) -> CGFloat) -> CGFloat { let v = l.map(k); return v.max()! - v.min()! }
    let off = d == 0 ? [far(\.minX), far(\.midX), far(\.maxX)] : [far(\.minY), far(\.midY), far(\.maxY)], best = off.min()!; guard best <= near else { return 0 }
    let all = l.reduce(CGRect.null) { $0.union($1) }, lead = d == 0 ? all.minX - f.minX : all.minY - f.minY, tail = d == 0 ? f.maxX - all.maxX : f.maxY - all.maxY
    // In a row, or with a single layer, the same room on both sides means the middle.
    if off.allSatisfy({ $0 <= near }) { return abs(lead - tail) <= near ? (lead > near && (d == 1 || l.count == 1) ? 1 : 0) : tail < lead - near && tail <= lead / 4 ? 2 : 0 }
    return off[0] <= near ? 0 : off[1] <= near ? 1 : 2 }
}

extension Scene {
  private func plainFrame(_ n: Node) -> Bool { ["FRAME", "SYMBOL"].contains(n.p.type ?? "") && !n.insideInstance && !n.isGroup && !n.isCombined && (n.p.stack ?? 0) == 0 }
  /// Whether there is a frame, or a few layers, that could be arranged.
  public func canSuggest(_ nodes: [Node]) -> Bool {
    let l = tops(nodes); guard !l.isEmpty, !(l.count == 1 && l[0].isGroup && !l[0].insideInstance) else { return !l.isEmpty }; guard l.allSatisfy({ !$0.insideInstance && !["SECTION", "CANVAS"].contains($0.p.type ?? "") }) else { return false }
    func any(_ n: Node) -> Bool { guard n.p.type != "INSTANCE" else { return false }; return !drawing(n) && plainFrame(n) && n.children.contains(where: \.flows) || n.children.contains(where: any) }
    return l.count > 1 || any(l[0]) }
  /// Turns auto layout on for these frames and what is in them, with as many new frames as that needs. Several layers get a frame around them first.
  /// Returns what is selected afterwards, and the frames that were made.
  public func suggestLayout(_ nodes: [Node]) throws -> (Step, Node, [Node]) {
    let l = tops(nodes); if l.count == 1, l[0].arranges, !l[0].insideInstance, l[0].p.type != "INSTANCE", !canSuggest(l) { throw Refusal(message: "Everything here has auto layout already") }
    guard canSuggest(l) else { throw Refusal(message: "Select a frame with layers, or the layers to arrange") }
    var made: [Node] = [], top = l[0]
    let s = try recorded { if l.count > 1 { top = try group(l, frame: true).1; try named(top, &made) }; try suggest(in: top, &made, chosen: true)
      if l.count > 1, (top.p.stack ?? 0) == 0 { throw Self.tangled } }; if s.isEmpty { throw Self.tangled }
    return (s, top, made) }
  private static let tangled = Refusal(message: "These layers lie over each other in a way that auto layout can't keep")
  private func named(_ n: Node, _ made: inout [Node]) throws {
    // Nothing is cut off at its edges: shadows and badges reach over them. The page is searched for the highest number once.
    let v = made.last.flatMap { $0.p.name?.split(separator: " ").last }.flatMap { Int($0) }; try edit(n, .rename(v.map { "Frame \($0 + 1)" } ?? numbered("Frame", near: n))); try setClip(n, false); made.append(n) }
  private func drawing(_ n: Node) -> Bool {
    var shapes = false; func plain(_ n: Node) -> Bool { switch n.p.type { case "TEXT", "INSTANCE", "SYMBOL": return false; case "VECTOR", "BOOLEAN_OPERATION", "STAR", "REGULAR_POLYGON": shapes = true; return true; default: return n.children.allSatisfy(plain) } }
    return n.children.allSatisfy(plain) && shapes }
  private func suggest(in f: Node, _ made: inout [Node], chosen: Bool = false) throws {
    guard f.p.type != "INSTANCE", !drawing(f) else { return }; for k in f.children where k.hasChildren { try suggest(in: k, &made) }
    // A mask cuts what is in front of it, wherever that stands, and a component set arranges its variants.
    guard plainFrame(f) || chosen && f.isGroup && !f.insideInstance, f.p.type != "FRAME" || !f.children.contains(where: { $0.p.type == "SYMBOL" }), let z = f.p.size, z.width > 0, z.height > 0, !f.children.contains(where: { $0.p.mask == true }) else { return }
    let l = f.children.filter(\.flows).map { LayoutGuess.Item(node: $0, box: CGRect(origin: .zero, size: $0.p.size!).applying($0.p.transform ?? .identity), fixed: f.parent?.p.type == "CANVAS" && isPinned($0)) }; guard !l.isEmpty, l.count <= 1000 else { return }
    let plan = LayoutGuess.plan(l, inside: CGRect(origin: .zero, size: z)); guard plan.way > 0 else { return }
    try arrange(f, plan, true, new: f === made.first, &made); try stretch(f, plan) }

  /// Makes the frames of a plan from the inside out, and turns auto layout on in each. Its parts keep the node they became.
  private func arrange(_ f: Node, _ p: LayoutGuess.Part, _ own: Bool, new: Bool = true, _ made: inout [Node]) throws {
    // A new frame is drawn around everything in it, also around what sticks out.
    let was = f.p.size ?? .zero, over = own ? .zero : p.items.reduce(CGRect.null) { $0.union($1.box) }.origin, off = own ? CGPoint.zero : CGPoint(x: p.box.minX - over.x, y: p.box.minY - over.y)
    // What layers did in a frame that had auto layout once doesn't count any more.
    let mine = p.parts.compactMap(\.item?.node), sizes = mine.map { $0.p.size ?? .zero }
    for n in mine + (p.under + p.apart).map(\.node) where (n.p.flow?.grow ?? 0) > 0 || n.p.flow?.alignSelf == 3 { if let r = recorder { note(n, r) }; try write(flow: ["stackChildPrimaryGrow": nil as Data?, "stackChildAlignSelf": nil as Data?], n) }
    for q in p.parts {
      var n: Node; if let i = q.item { n = i.node } else {
        n = try group(q.items.map(\.node), frame: true).1; try named(n, &made); if q.way > 0 { try arrange(n, q, false, &made) }; q.node = n }
      if q.lead > 0 { n = try group([n], frame: true).1; try named(n, &made); q.shell = n; let across = p.way == 2
        _ = try change([(n, [.flow(.direction(1)), .flow(.pads(across ? [q.lead, 0, 0, 0] : [0, q.lead, 0, 0])), .flow(.gap(0)), .flow(.size(0, .hug)), .flow(.size(1, .hug))])]) }
    }
    let loose = p.under + p.apart, spots = loose.map { ($0.node, $0.node.p.transform ?? .identity, $0.node.p.size ?? .zero) }
    let r = p.parts.reduce(CGRect.null) { $0.union($1.box) }, line = [r.minX - p.box.minX, r.minY - p.box.minY, p.box.maxX - r.maxX, p.box.maxY - r.maxY].map { max(0, ($0 * 100).rounded() / 100) }
    let hug = [abs(line[0] - line[2]) <= LayoutGuess.near && !(!new && !f.isGroup && f.parent?.p.type == "CANVAS") && !p.between, abs(line[1] - line[3]) <= LayoutGuess.near && !(p.between && p.way == 2)]
    // On the side the layers line up on it is their distance from the edge that counts, on the other the padding is no larger than that.
    // Something under the stroke stays there: then strokes take no room.
    let c = 2 - p.way, rim = f.p.flow?.borders == false ? [0, 0, 0, 0] : Solver.inner(f), free = zip(line, rim).contains { $0 < $1 - 0.01 }, inner = free ? [0, 0, 0, 0] : rim; func side(_ d: Int) -> (CGFloat, CGFloat) {
      let a = line[d], b = line[d + 2]; if hug[d] || p.between && d == p.way - 1 { return (a, b) }; let k = d == c ? p.align : 0; return k == 2 ? (min(a, b), b) : k == 1 ? (a, b) : (a, min(a, b)) }
    let x = side(0), y = side(1), pads = [x.0 - inner[0], y.0 - inner[1], x.1 - inner[2], y.1 - inner[3]].map { max(0, $0) }
    var e: [Edit] = [.flow(.direction(p.way))]; _ = try change([(f, e)]); if !loose.isEmpty { _ = try change(loose.map { ($0.node, [.flow(.absolute(true))]) }) }
    if !p.under.isEmpty { _ = try move(p.under.map(\.node), into: f, at: 0) }; if !p.apart.isEmpty { _ = try move(p.apart.map(\.node), into: f, at: f.children.count) }
    e = [.flow(.pads(pads)), .flow(.gap(p.gap)), .flow(.align(main: 0, cross: p.align)), .flow(.size(0, hug[0] ? .hug : .fixed)), .flow(.size(1, hug[1] ? .hug : .fixed))]; if p.between { e.append(.flow(.between(true))) }; if free { e.append(.flow(.borders(false))) }
    _ = try change([(f, e)]); let now = f.p.size ?? .zero; if !hug[0] && abs(now.width - was.width) > 0.01 || !hug[1] && abs(now.height - was.height) > 0.01 { _ = try change([(f, [.resize(CGSize(width: hug[0] ? now.width : was.width, height: hug[1] ? now.height : was.height))])]) }
    for (n, z) in zip(mine, sizes) { let now = n.p.size ?? .zero, off = [abs(now.width - z.width), abs(now.height - z.height)]; guard off.max()! > LayoutGuess.near, seated(n) else { continue }
      _ = try change([(n, (0...1).filter { off[$0] > LayoutGuess.near && n.sizings($0).contains(.fixed) }.map { .flow(.size($0, .fixed)) } + [.resize(z)])]) }
    // Back to where they were, held to the sides they stand at.
    for (n, t, z) in spots { let back = n === p.back?.node, at = CGPoint(x: t.tx - off.x, y: t.ty - off.y), mid = CGPoint(x: at.x + z.width / 2, y: at.y + z.height / 2)
      _ = try change([(n, [.resize(z), .move(at), .flow(.hold(across: back ? 3 : mid.x > p.box.width / 2 ? 2 : 0, down: back ? 3 : mid.y > p.box.height / 2 ? 2 : 0))])]) } }

  /// From the outside in: what spans the whole width of a frame with a width of its own fills it, and so does the widest frame or text of a row that reaches both ends.
  private func stretch(_ f: Node, _ p: LayoutGuess.Part) throws {
    guard p.way > 0, f.sizing(0) != .hug else { return }; let r = p.parts.reduce(CGRect.null) { $0.union($1.box) }, line = [r.minX - p.box.minX, p.box.maxX - r.maxX]
    func fill(_ q: LayoutGuess.Part) throws { guard let n = q.shell ?? q.node ?? q.item?.node, n.sizings(0).contains(.fill), obstacle(n) == nil, abs((n.p.transform ?? .identity).b) < 1e-6 else { return }
      _ = try change([(n, [.flow(.size(0, .fill))])]); if q.shell != nil, let m = q.node ?? q.item?.node, m.sizings(0).contains(.fill) { _ = try change([(m, [.flow(.size(0, .fill))])]) }; if let m = q.node {
        if q.way == 1, q.parts.count > 1, !q.between, q.gap > max(48, line[0] * 3) { q.between = true; _ = try change([(m, [.flow(.between(true))])]) }; try stretch(m, q) } }
    // In the middle, the widest layer has the same room on both sides anyway: only a few that are as wide, or little room, say that it spans.
    let wide = p.parts.filter { abs($0.box.width - r.width) <= LayoutGuess.near }.count; if p.way == 2, p.align == 1, wide < 2, !(0.5...32).contains(line[0]) { return }
    if p.way == 2 { for q in p.parts where abs(q.box.maxX - r.maxX) <= LayoutGuess.near && (abs(q.box.minX - r.minX) <= LayoutGuess.near || q.lead > 0) && abs(line[0] - line[1]) <= LayoutGuess.near { try fill(q) } }
    else if !p.between, p.parts.count > 1, abs(line[0] - line[1]) <= LayoutGuess.near {
      // Columns as wide as each other share the row, otherwise the widest one with words takes what is left. Pictures and icons keep their size.
      func words(_ n: Node) -> Bool { n.p.type == "TEXT" || n.children.contains(where: words) }
      let l = p.parts.filter { $0.items.contains { words($0.node) } }, wide = p.parts.map(\.box.width)
      if l.count == p.parts.count, wide.max()! - wide.min()! < 0.5, l.allSatisfy({ $0.lead == 0 }) { for q in l { try fill(q) } }
      else if let q = l.filter({ $0.item?.node.p.type != "INSTANCE" }).max(by: { $0.box.width < $1.box.width }) { try fill(q) } } }
}
