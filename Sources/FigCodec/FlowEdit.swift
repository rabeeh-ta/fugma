import Foundation
import CoreGraphics

/// How a layer gets its width or height: a set number, from its contents, or from the frame around it.
public enum Sizing: Equatable { case fixed, hug, fill }
/// Between: nothing at the edges. Around: half a gap at each edge. Evenly: as much at the edges as between the layers.
public enum AutoGap: CaseIterable, Sendable { case between, evenly, around
  public var title: String { switch self { case .between: "Between"; case .evenly: "Evenly"; case .around: "Around" } } }
/// One change to how a frame arranges its layers, or how a layer sits in such a frame.
public enum FlowChange {
  /// 0 lets layers be placed by hand again. 1 across, 2 down.
  case direction(Int)
  /// Turns auto layout on, with the direction and distances the layers already have.
  case start
  case gap(CGFloat), crossGap(CGFloat), wrap(Bool), between(Bool), auto(AutoGap)
  /// Whether borders take room, so that the layers start inside them. Whether the first layer lies on top of the next ones.
  case borders(Bool), reversed(Bool)
  /// The newer rules for arranging layers, or the older ones. See `LayoutVersion`.
  case newer(Bool)
  /// Whether wrapped lines share out the free room, instead of standing the gap apart.
  case lines(spread: Bool)
  /// Rows that come and go with the layers; layers in the order of the list; a size for several tracks, where none keeps the size each has now.
  case autoRows(Bool), flowing(Bool), tracks(row: Bool, [Int], Lattice.Kind, CGFloat?)
  /// Turns a frame into rows and columns, and changes how many there are. One row or column by its place: how it gets its size, and how much.
  case grid, columns(Int), rows(Int), track(row: Bool, Int, Lattice.Kind, CGFloat), gridGap(row: CGFloat?, column: CGFloat?)
  /// How many rows and columns a layer in a grid takes, and where in its cell it sits: 0 start, 1 middle, 2 end.
  case span(rows: Int?, columns: Int?), cellSide(across: Int?, down: Int?)
  /// The same number of cells, but reaching back from the last row and column it takes now, which it keeps.
  case reach(rows: Int?, columns: Int?)
  /// left, top, right, bottom. nil keeps a side as it is.
  case pads([CGFloat?])
  /// 0 start, 1 middle, 2 end, along the layers and across them. nil keeps it.
  case align(main: Int?, cross: Int?)
  /// 0 is the width, 1 the height.
  case size(Int, Sizing)
  case absolute(Bool)
  /// What a layer follows when an ordinary frame around it changes size. nil keeps it.
  case hold(across: Int?, down: Int?)
  /// The smallest and largest width (0) or height (1). Zero means no limit.
  case limits(Int, least: CGFloat?, most: CGFloat?)
}

extension Node {
  public func sizing(_ d: Int) -> Sizing { hugs(d) ? .hug : fills(d) ? .fill : .fixed }
  /// The ways a layer can get its width (0) or height (1).
  public func sizings(_ d: Int) -> [Sizing] {
    var o: [Sizing] = [.fixed]; if p.type == "TEXT" || lane != nil || hugs(d) { o.append(.hug) }
    if parent?.lane != nil, p.absolute != true, !isBundle { o.append(.fill) }; return o }     // a group is only the box around its layers
  /// left, top, right, bottom
  public var pads: [CGFloat] { p.flow?.pads.map { $0 ?? 0 } ?? [0, 0, 0, 0] }
  public var spreads: Bool { autoGap != nil }
  /// How a gap that is "Auto" shares out the free room, or nil where the gap is a number.
  public var autoGap: AutoGap? { switch p.flow?.alignMain { case 3, 4: .between; case 5: .around; case 6: .evenly; default: nil } }
}

extension Scene {
  private func number(_ v: CGFloat) -> Data { var w = Writer(); w.float(v); return w.d }
  private func code(_ type: String, _ name: String) throws -> Data {
    guard let i = doc.schema.index[type], let f = doc.schema.defs[i].fields.first(where: { $0.name == name }) else { throw FigError.badSchema(name) }
    var w = Writer(); w.uint(f.id); return w.d }
  private func known(_ ch: [String: Data?]) -> [String: Data?] { ch.filter { (try? fieldID("NodeChange", $0.key)) != nil } }

  /// Whether the gap, the padding and the side its layers sit on can be changed for this copy, or a frame in one. Direction and wrapping stay the component's.
  public func canSpace(_ n: Node) -> Bool { (try? maySpace(n)) != nil }
  private func maySpace(_ n: Node) throws {
    guard n.p.stack == 1 || n.p.stack == 2 else { throw Refusal.instance }; if n.insideInstance, !canTake([n]) { _ = try spot(n) }
    try measurable(n) }
  func mayFlow(_ n: Node, _ c: FlowChange) throws {
    if n.inScaledSlot { throw Refusal.slotted }
    if n.insideInstance || n.p.type == "INSTANCE" { switch c { case .gap, .pads, .align, .between, .auto: return try maySpace(n); default: break } }
    if n.insideInstance { if case .size = c { return try maySize(n) }; throw Refusal.instance }
    switch c {
    case .size, .absolute: if let o = obstacle(n) { throw o }; if case .size(_, .fill) = c, n.isBundle { throw Refusal(message: n.isGroup ? "A group can’t fill the frame around it. Turn it into a frame first" : "A combined shape can’t fill the frame around it") }; if case .absolute = c, n.parent?.arranges != true { throw Refusal(message: "Only layers in a frame with auto layout can be taken out of it") }
    case .hold, .limits: break
    case .newer: if n.p.type == "INSTANCE" { throw Refusal(message: "The layout version of an instance comes from its main component") }; guard canSwitchLayout(n) else { throw Refusal(message: "This frame has no auto layout") }
    case .direction, .start, .grid: if !["FRAME", "SYMBOL"].contains(n.p.type ?? "") || n.p.stack ?? 0 > 3 { throw Refusal(message: "Auto layout works on frames") }
    case .span, .cellSide, .reach: if let o = obstacle(n) { throw o }; guard seated(n), n.parent?.isGrid == true else { throw Refusal(message: "This layer doesn't stand in a grid") }
    case .columns, .rows, .track, .gridGap, .autoRows, .flowing, .tracks: if n.p.type == "INSTANCE" { throw Refusal.instance }; guard n.isGrid else { throw Refusal(message: "This frame has no rows and columns") }
    case .pads where n.isGrid, .borders where n.isGrid, .reversed where n.isGrid: if n.p.type == "INSTANCE" { throw Refusal.instance }
    default: if n.p.type == "INSTANCE" { throw Refusal.instance }; guard n.p.stack == 1 || n.p.stack == 2 else { throw Refusal(message: "This frame has no auto layout") } }
  }
  /// Writes the fields of one change and reads the layer's values back.
  func write(flow ch: [String: Data?], _ n: Node) throws {
    if n.insideInstance { try put(n, known(ch)); n.dirty(); return }
    let keep = n.p; try put(n, known(ch)); let p = try n.p.type == "INSTANCE" ? layer(n.index).p : load(n.index); n.p = keep
    n.p.stack = p.stack; n.p.gap = p.gap; n.p.absolute = p.absolute; n.p.resizeToFit = p.resizeToFit; n.p.flow = p.flow
    n.dirty() }
  func setFlow(_ n: Node, _ c: FlowChange) throws {
    // What a copy leaves out, it takes from the component. So there the usual choice is written down too.
    var ch: [String: Data?] = [:]; let copy = n.insideInstance || n.p.type == "INSTANCE"
    switch c {
    case .direction(let m):
      if m == 0 { for k in ["stackMode", "stackSpacing", "stackHorizontalPadding", "stackVerticalPadding", "stackPaddingRight", "stackPaddingBottom", "stackPrimarySizing", "stackCounterSizing", "stackPrimaryAlignItems", "stackCounterAlignItems", "stackWrap", "stackCounterSpacing", "stackCounterAlignContent", "stackLayoutVersion", "stackReverseZIndex", "bordersTakeSpace"] + (n.isGrid ? Self.gridFields : []) { ch[k] = .some(nil) } }
      else {
        ch["stackMode"] = try code("StackMode", m == 1 ? "HORIZONTAL" : "VERTICAL")
        if n.p.stack != nil, n.p.stack != 0 { ch.merge(try own([n.hugs(0), n.hugs(1)], m, n)) { $1 } } else { ch.merge(newest(n)) { $1 } }
        if n.isGrid { for k in Self.gridFields { ch[k] = .some(nil) }; ch["stackSpacing"] = number(m == 1 ? n.gridGaps.column : n.gridGaps.row) } }
    case .gap(let v): ch["stackSpacing"] = number(v)
    case .crossGap(let v): ch["stackCounterSpacing"] = number(max(0, v))
    case .wrap(let on): ch["stackWrap"] = on ? try code("StackWrap", "WRAP") : nil as Data?; if on, n.p.flow?.crossGap == nil { ch["stackCounterSpacing"] = number(n.p.gap ?? 0) }
    case .between(let on): ch["stackPrimaryAlignItems"] = on ? try code("StackJustify", "SPACE_EVENLY") : copy ? try code("StackJustify", "MIN") : nil as Data?
    case .auto(let g): if g != .between, (try? code("StackJustify", "SPACE_EVENLY_CSS")) == nil { throw Refusal(message: "This file is too old for Around and Evenly. Between works") }; ch["stackPrimaryAlignItems"] = try code("StackJustify", g == .between ? "SPACE_EVENLY" : g == .around ? "SPACE_AROUND" : "SPACE_EVENLY_CSS")
    case .newer(let on): ch["stackLayoutVersion"] = on ? encoded(1) : nil as Data?; if n.p.flow?.borders == nil { ch["bordersTakeSpace"] = Data([0]) }     // what counted before still does
    case .borders(let on): ch["bordersTakeSpace"] = Data([on ? 1 : 0])
    case .reversed(let on): ch["stackReverseZIndex"] = .some(on ? Data([1]) : nil)
    case .lines(let on): ch["stackCounterAlignContent"] = on ? try code("StackCounterAlignContent", "SPACE_BETWEEN") : nil as Data?
    case .pads(let v): for (k, x) in zip(["stackHorizontalPadding", "stackVerticalPadding", "stackPaddingRight", "stackPaddingBottom"], v) { if let x { ch[k] = number(max(0, x)) } }
    case .align(let a, let b): let names = ["MIN", "CENTER", "MAX", "BASELINE"]
      if let a { ch["stackPrimaryAlignItems"] = a == 0 && !copy ? nil as Data? : try code("StackJustify", names[a]) }; if let b { ch["stackCounterAlignItems"] = b == 0 && !copy ? nil as Data? : try code("StackAlign", names[b]) }
    case .absolute(let on): ch["stackPositioning"] = on ? try code("StackPositioning", "ABSOLUTE") : nil as Data?
    case .hold(let a, let b): let names = ["MIN", "CENTER", "MAX", "STRETCH", "SCALE"]
      if let a { ch["horizontalConstraint"] = a == 0 ? nil as Data? : try code("ConstraintType", names[a]) }; if let b { ch["verticalConstraint"] = b == 0 ? nil as Data? : try code("ConstraintType", names[b]) }
    case .limits(let d, let least, let most):
      func pair(_ z: CGSize?, _ v: CGFloat, none: CGFloat) throws -> Data? { var z = z ?? CGSize(width: none, height: none); if z.width <= 0 { z.width = none }; if z.height <= 0 { z.height = none }     // no limit is endless here, but read as 0
        if d == 0 { z.width = v > 0 ? v : none } else { z.height = v > 0 ? v : none }
        if z.width == none, z.height == none, !copy { return nil }; return try rewrite("OptionalVector", Data([0]), ["value": number(z.width) + number(z.height)]) }
      if let least { ch["minSize"] = .some(try pair(n.p.flow?.least, least, none: 0)) }; if let most { ch["maxSize"] = .some(try pair(n.p.flow?.most, most, none: .infinity)) }
    case .size, .start, .grid, .columns, .rows, .track, .gridGap, .span, .cellSide, .reach, .autoRows, .flowing, .tracks: return }
    try write(flow: ch, n); if n.insideInstance { shown(n, c) }
  }
  /// The same on the layer itself, for one in a copy, which has no record of its own to read back.
  private func shown(_ n: Node, _ c: FlowChange) {
    let f = n.p.flow?.copy() ?? Flow()
    switch c {
    case .gap(let v): n.p.gap = v
    case .between(let on): f.alignMain = on ? 3 : 0
    case .auto(let g): f.alignMain = g == .between ? 3 : g == .around ? 5 : 6
    case .align(let a, let b): if let a { f.alignMain = a }; if let b { f.alignCross = b }
    case .pads(let v): for (i, x) in v.enumerated() { if let x { f.pads[i] = max(0, x) } }
    default: return }
    n.p.flow = f; n.dirty() }
  /// Fields that say which sides a frame works out from its contents. The usual choices are left out of the file, except in copies, which would take the component's.
  private func own(_ hugs: [Bool], _ m: Int, _ n: Node) throws -> [String: Data?] {
    let a = hugs[m - 1], b = hugs[2 - m], copy = n.p.type == "INSTANCE", fit = try code("StackSize", "RESIZE_TO_FIT_WITH_IMPLICIT_SIZE"), set = try code("StackSize", "FIXED")
    return ["stackPrimarySizing": a ? (copy ? fit : nil as Data?) : set, "stackCounterSizing": b ? fit : (copy ? set : nil as Data?)] }
  /// Gives a side of a layer a new way to get its size.
  private func size(_ n: Node, _ d: Int, _ how: Sizing, _ s: Step, _ flow: Reflow) throws {
    if how != .fixed { try offPath(n) }
    note(n, s); var ch: [String: Data?] = [:]
    if let m = n.lane { var h = [n.hugs(0), n.hugs(1)]; if h[d] != (how == .hug) { h[d] = how == .hug; ch = try own(h, m, n); flow.look(n) } }
    if let q = n.parent, let m = q.lane {
      if d == m - 1 { ch["stackChildPrimaryGrow"] = how == .fill ? number(1) : nil as Data? } else { ch["stackChildAlignSelf"] = how == .fill ? try code("StackCounterAlign", "STRETCH") : nil as Data? }
      // A layer can't fill a frame that is as large as its layers, so the frame keeps the size it has now.
      if how == .fill, q.hugs(d) { try size(q, d, .fixed, s, flow) } }
    if n.p.type == "TEXT" { let a = n.p.flow?.autoSize ?? 0, to = d == 0 ? (how == .hug ? 1 : a == 1 ? 2 : a) : how == .hug ? max(a, 2) == 2 && a != 1 ? 2 : 1 : 0
      if to != a { try flow.retune(n, to); var w = Writer(); w.uint(to); ch["textAutoResize"] = w.d } }
    if !ch.isEmpty { try write(flow: ch, n) }
  }
  /// A size typed or dragged by hand stays, whatever decided it before.
  func pin(_ n: Node, _ z: CGSize, _ s: Step) throws {
    let was = n.p.size ?? .zero
    for d in 0...1 where n.p.type != "TEXT" || n.fills(d) { if abs(d == 0 ? z.width - was.width : z.height - was.height) > 0.005, n.sizing(d) != .fixed { try size(n, d, .fixed, s, reflow(s)) } } }
  /// A side of a set size goes as far as its limits ask for: "Object size is equal to or greater than the minimum". Sides that hug or fill are worked out with them anyway. https://help.figma.com/hc/en-us/articles/360040451373
  private func within(_ n: Node, _ d: Int, _ s: Step) throws {
    guard n.takesLimits, n.sizing(d) == .fixed, obstacle(n) == nil, var z = n.p.size else { return }; let l = n.limits(d), now = d == 0 ? z.width : z.height, to = max(min(now, l.most ?? .infinity), l.least ?? 0)
    guard abs(to - now) > 0.005 else { return }; if d == 0 { z.width = to } else { z.height = to }; try resize(n, to: z, s) }
  func flowEdit(_ n: Node, _ c: FlowChange, _ s: Step, _ flow: Reflow) throws {
    // A group takes no constraint of its own: the layers in it get it.
    if case .hold = c, n.isBundle { for k in n.held { note(k, s); try setFlow(k, c) }; return }
    switch c {
    case .size(let d, let how) where n.insideInstance: try sizeInside(n, d, how, s, flow)
    case .size(let d, let how): try size(n, d, how, s, flow); if how == .hug, n.arranges { flow.insist(n) }
    case .start: if !n.arranges { try start(n, nil, s, flow) }
    case .direction(let m):
      if m > 0, !n.arranges { try start(n, m, s, flow); return }
      // Layers that filled the width still do.
      if n.isGrid { for k in n.children where k.p.flow?.grid != nil { note(k, s); try write(flow: Dictionary(uniqueKeysWithValues: Self.cellFields.map { ($0, nil as Data?) }), k) } }
      if m > 0, m != n.lane { for k in n.children { let a = (k.p.flow?.grow ?? 0) > 0, b = k.p.flow?.alignSelf == 3; guard a != b else { continue }; note(k, s)
        try write(flow: ["stackChildPrimaryGrow": b ? number(1) : nil as Data?, "stackChildAlignSelf": a ? try code("StackCounterAlign", "STRETCH") : nil as Data?], k) } }
      try setFlow(n, c); if m > 0 { flow.insist(n) }
    // A text has a largest height or a number of lines, never both: https://help.figma.com/hc/en-us/articles/360040451373
    case .limits(1, _, let most?) where most > 0 && n.p.type == "TEXT": var m = try textModel(n); if m.maxLines > 0 { try restyle(&m, nil, .maxLines(0)); try write(n, m) }; try setFlow(n, c); try within(n, 1, s)
    case .limits(let d, _, _): try setFlow(n, c); try within(n, d, s)
    case .hold, .absolute, .newer: try setFlow(n, c)
    case .grid: guard !n.isGrid else { return }; if n.isGroup { note(n, s) }; try setGrid(n, c, s); try seatGrid(n, s); flow.insist(n)
    case .columns, .rows, .track, .gridGap, .autoRows, .flowing, .tracks: try setGrid(n, c, s); try seatGrid(n, s); flow.insist(n)
    case .span, .cellSide, .reach: try setGrid(n, c, s); if let q = n.parent { try seatGrid(q, s); flow.insist(q) }
    default: try setFlow(n, c); flow.insist(n) }
  }

  // MARK: Turning auto layout on
  /// The free room between layers in one direction. Layers that share some of it stand side by side the other way, so they count as one.
  static func spaces(_ l: [CGRect], _ d: Int) -> [CGFloat] {
    var out: [CGFloat] = [], end: CGFloat?
    for r in l.map({ d == 0 ? ($0.minX, $0.maxX) : ($0.minY, $0.maxY) }).sorted(by: { $0.0 < $1.0 }) { if let e = end, r.0 >= e - 1 { out.append(r.0 - e) }; end = max(end ?? r.1, r.1) }; return out }
  /// Whether layers read as a column: the direction with more places between them, or else the one they are spread out more in.
  static func runsDown(_ l: [CGRect]) -> Bool {
    guard l.count > 1 else { return false }; let x = spaces(l, 0), y = spaces(l, 1)
    if x.count != y.count { return y.count > x.count }; if let a = x.min(), let b = y.min(), abs(a - b) > 0.5 { return b > a }
    func far(_ v: [CGFloat]) -> CGFloat { v.max()! - v.min()! }; return far(l.map(\.midY)) > far(l.map(\.midX)) + 0.5 }
  /// The rows that layers stand in, from the top and each from the left, when there are several, one of them has more than one layer, and wrapping gives the same rows again. nil otherwise.
  static func lines(_ l: [CGRect]) -> [[Int]]? {
    guard l.count > 2, l.count <= 500 else { return nil }; var rows: [(ids: [Int], low: CGFloat)] = []
    for i in l.indices.sorted(by: { (l[$0].minY, l[$0].minX) < (l[$1].minY, l[$1].minX) }) { if let r = rows.last, l[i].minY < r.low - 1 { rows[rows.count - 1] = (r.ids + [i], max(r.low, l[i].maxY)) } else { rows.append(([i], l[i].maxY)) } }
    guard rows.count > 1, rows.contains(where: { $0.ids.count > 1 }) else { return nil }; let q = rows.map { $0.ids.sorted { l[$0].minX < l[$1].minX } }
    guard q.allSatisfy({ r in zip(r, r.dropFirst()).allSatisfy { l[$1].minX >= l[$0].maxX - 1 } }) else { return nil }
    let wide = l.reduce(CGRect.null) { $0.union($1) }.width, gap = middle(q.flatMap { r in zip(r, r.dropFirst()).map { l[$1].minX - l[$0].maxX } }), long = q.map { r in r.reduce(0) { $0 + l[$1].width } + gap * CGFloat(r.count - 1) }
    guard long.allSatisfy({ $0 <= wide + 0.5 }), zip(long, q.dropFirst()).allSatisfy({ $0 + gap + l[$1[0]].width > wide + 0.01 }) else { return nil }; return q }
  private static func middle(_ v: [CGFloat]) -> CGFloat { let q = v.sorted(); return q.isEmpty ? 10 : max(0, q[q.count / 2].rounded()) }
  /// Across, onto new lines where the rows were. The width stays, or the lines would become one.
  private func startWrapped(_ n: Node, _ kids: [(Node, CGRect)], _ q: [[Int]], _ s: Step, _ flow: Reflow) throws {
    let order = q.flatMap { $0 }.map { kids[$0].0 }, l = kids.map(\.1), loose = n.isGroup; if !zip(order, kids).allSatisfy({ $0 === $1.0 }) { try put(order, in: n, at: n.children.count, s) }
    let r = l.reduce(CGRect.null) { $0.union($1) }, z = n.p.size ?? .zero, line = n.p.flow?.borders == false ? [0, 0, 0, 0] : Solver.inner(n); func tidy(_ v: CGFloat) -> CGFloat { max(0, (v * 100).rounded() / 100) }
    let tops = q.map { r in r.map { l[$0].minY }.min()! }, lows = q.map { r in r.map { l[$0].maxY }.max()! }, sides = [tidy(r.minX - line[0]), tidy(r.minY - line[1]), tidy(z.width - r.maxX - line[2]), tidy(z.height - r.maxY - line[3])]
    var ch: [String: Data?] = try own([false, loose || abs(sides[3] - sides[1]) <= 1], 1, n); ch["stackMode"] = try code("StackMode", "HORIZONTAL"); ch.merge(newest(n)) { $1 }
    ch["stackWrap"] = try code("StackWrap", "WRAP"); ch["stackSpacing"] = number(Self.middle(q.flatMap { r in zip(r, r.dropFirst()).map { l[$1].minX - l[$0].maxX } })); ch["stackCounterSpacing"] = number(Self.middle(zip(lows, tops.dropFirst()).map { $1 - $0 }))
    ch["stackHorizontalPadding"] = number(sides[0]); ch["stackVerticalPadding"] = number(sides[1]); ch["stackPaddingRight"] = number(sides[2]); ch["stackPaddingBottom"] = number(sides[3]); if loose { ch["resizeToFit"] = .some(nil) }
    try write(flow: ch, n); flow.insist(n) }
  /// Direction, gap, padding and order come from where the layers are now, so little moves.
  func start(_ n: Node, _ want: Int?, _ s: Step, _ flow: Reflow) throws {
    note(n, s); let loose = n.isGroup, kids = n.children.filter { $0.p.visible != false && $0.p.size != nil }.map { ($0, CGRect(origin: .zero, size: $0.p.size!).applying($0.p.transform ?? .identity)) }, z = n.p.size ?? .zero
    let x = Self.spaces(kids.map(\.1), 0), y = Self.spaces(kids.map(\.1), 1), down = want.map { $0 == 2 } ?? Self.runsDown(kids.map(\.1)), d = down ? 1 : 0
    // Layers in several rows keep them: "Since our layers were already arranged into multiple rows, Figma automatically set the Direction to Wrap": https://help.figma.com/hc/en-us/articles/31130329934231
    if want == nil, let q = Self.lines(kids.map(\.1)) { try startWrapped(n, kids, q, s, flow); return }
    let order = kids.sorted { down ? ($0.1.minY, $0.1.minX) < ($1.1.minY, $1.1.minX) : ($0.1.minX, $0.1.minY) < ($1.1.minX, $1.1.minY) }
    if !zip(order, kids).allSatisfy({ $0.0 === $1.0 }) { try put(order.map(\.0), in: n, at: n.children.count, s) }
    let r = kids.reduce(CGRect.null) { $0.union($1.1) }, gaps = (down ? y : x).sorted(), gap = gaps.isEmpty ? 10 : max(0, gaps[gaps.count / 2].rounded())
    func tidy(_ v: CGFloat) -> CGFloat { max(0, (v * 100).rounded() / 100) }
    let line = n.p.flow?.borders == false ? [0, 0, 0, 0] : Solver.inner(n)     // strokes inside the box count on their own
    let empty = kids.isEmpty, l = empty ? 0 : tidy(r.minX - line[0]), t = empty ? 0 : tidy(r.minY - line[1]), right = empty ? 0 : tidy(z.width - r.maxX - line[2]), bottom = empty ? 0 : tidy(z.height - r.maxY - line[3])
    // The side the layers line up on best.
    let spots = kids.map { down ? ($0.1.minX, $0.1.midX, $0.1.maxX) : ($0.1.minY, $0.1.midY, $0.1.maxY) }
    func spread(_ v: [CGFloat]) -> CGFloat { (v.max() ?? 0) - (v.min() ?? 0) }
    let off = [spread(spots.map(\.0)), spread(spots.map(\.1)), spread(spots.map(\.2))], align = kids.count < 2 ? 0 : off[0] <= 0.5 ? 0 : off.firstIndex(of: off.min()!)!
    let hug = loose ? [true, true] : [!empty && abs(right - l) <= 1, !empty && abs(bottom - t) <= 1]
    var ch: [String: Data?] = try own(hug, d + 1, n); ch["stackMode"] = try code("StackMode", down ? "VERTICAL" : "HORIZONTAL"); ch.merge(newest(n)) { $1 }
    ch["stackSpacing"] = number(gap); ch["stackHorizontalPadding"] = number(l); ch["stackVerticalPadding"] = number(t); ch["stackPaddingRight"] = number(min(right, hug[0] ? right : l)); ch["stackPaddingBottom"] = number(min(bottom, hug[1] ? bottom : t))
    ch["stackCounterAlignItems"] = align == 0 ? nil as Data? : try code("StackAlign", ["MIN", "CENTER", "MAX"][align]); if loose { ch["resizeToFit"] = .some(nil) }
    try write(flow: ch, n); flow.insist(n)
  }
  /// Turns auto layout on for a frame just put around layers. Around a single layer it takes over how that layer fills the space.
  /// `room`: "Figma automatically used our Big nudge preference, which is set to 10. If we had an existing frame around the text layer before applying auto layout, Figma would maintain the distance": https://help.figma.com/hc/en-us/articles/30981948843927
  /// Its lessons take that padding away again from frames made around several layers with a text among them (31130329934231, 39989625366423), and never mention any around copies alone.
  func wrap(_ made: Node, _ l: [Node], _ s: Step, room: CGFloat) throws {
    let up = made.parent?.p.stack ?? 0, one = l.count == 1 && (up == 1 || up == 2) ? l[0] : nil
    try start(made, one == nil ? nil : up, s, reflow(s))
    // The layers themselves stay where they are.
    if room > 0, l.count == 1 || l.contains(where: { $0.p.type == "TEXT" }) { let sides = ["stackHorizontalPadding", "stackVerticalPadding", "stackPaddingRight", "stackPaddingBottom"]
      try write(flow: Dictionary(uniqueKeysWithValues: sides.map { ($0, .some(number(room))) }), made); if made.p.flow?.wrap == true, let z = made.p.size { try setSize(made, CGSize(width: z.width + 2 * room, height: z.height + 2 * room), s) }     // rows stay as wide as they were
      if !seated(made) { try setTransform(made, CGAffineTransform(translationX: -room, y: -room).concatenating(made.p.transform ?? .identity), s) } }
    guard let one else { return }
    if (one.p.flow?.grow ?? 0) > 0, !one.hugs(up - 1) { try size(made, up - 1, .fill, s, reflow(s)) }; if one.p.flow?.alignSelf == 3, !one.hugs(2 - up) { try size(made, 2 - up, .fill, s, reflow(s)) } }
  /// Turns auto layout on for a frame, or puts the layers in a new frame that has it. Returns the frame.
  public func autoLayout(_ nodes: [Node], room: CGFloat = 10) throws -> (Step, Node) {
    let l = tops(nodes); guard let n = l.first else { throw Refusal(message: "Select a frame, or the layers to put in one") }
    guard l.count == 1, ["FRAME", "SYMBOL"].contains(n.p.type ?? ""), !n.arranges else { return try group(l, frame: true, stack: true, room: room) }
    if n.insideInstance { throw Refusal.instance }
    return (try change([(n, [.flow(.start)])]), n)
  }
}

// MARK: Dropping layers
extension Scene {
  /// The place among a frame's layers nearest to a point on the page, and the line that shows it.
  public func spot(in p: Node, at page: CGPoint, moving: [Node]) -> (index: Int, line: (CGPoint, CGPoint))? {
    if p.isGrid { return p.gridFlows ? between(in: p, at: page, moving) : cell(in: p, at: page) }
    guard let m = p.p.stack, m == 1 || m == 2, let z = p.p.size else { return nil }
    let up = p.toPage; guard abs(up.a * up.d - up.b * up.c) > 1e-9 else { return nil }
    let across = m == 1, q = page.applying(up.inverted()), pad = p.pads, gap = min(max(p.p.gap ?? 0, 0), 40)
    func lo(_ r: CGRect) -> CGFloat { across ? r.minX : r.minY }; func hi(_ r: CGRect) -> CGFloat { across ? r.maxX : r.maxY }
    var l = p.children.enumerated().filter { k in k.element.flows && !moving.contains { $0 === k.element } }.map { (i: $0.offset, r: CGRect(origin: .zero, size: $0.element.p.size!).applying($0.element.p.transform ?? .identity)) }
    func line(_ v: CGFloat, _ a: CGFloat, _ b: CGFloat) -> (CGPoint, CGPoint) { across ? (CGPoint(x: v, y: a).applying(up), CGPoint(x: v, y: b).applying(up)) : (CGPoint(x: a, y: v).applying(up), CGPoint(x: b, y: v).applying(up)) }
    if l.isEmpty { return (p.children.count, line(across ? pad[0] : pad[1], across ? pad[1] : pad[0], across ? max(z.height - pad[3], pad[1] + 8) : max(z.width - pad[2], pad[0] + 8))) }
    // With several lines, only the nearest one counts.
    if p.p.flow?.wrap == true { func far(_ r: CGRect) -> CGFloat { across ? max(r.minY - q.y, q.y - r.maxY, 0) : max(r.minX - q.x, q.x - r.maxX, 0) }; let near = l.min { far($0.r) < far($1.r) }!.r; l = l.filter { across ? $0.r.minY < near.maxY && $0.r.maxY > near.minY : $0.r.minX < near.maxX && $0.r.maxX > near.minX } }
    let v = across ? q.x : q.y, k = l.firstIndex { v < (lo($0.r) + hi($0.r)) / 2 } ?? l.count, box = l.reduce(CGRect.null) { $0.union($1.r) }
    let at = k == 0 ? lo(l[0].r) - gap / 2 : k == l.count ? hi(l[k - 1].r) + gap / 2 : (hi(l[k - 1].r) + lo(l[k].r)) / 2
    return (k == l.count ? l[k - 1].i + 1 : l[k].i, line(at, across ? box.minY : box.minX, across ? box.maxY : box.maxX))
  }
  /// Puts dragged layers, or copies of them, in a frame. In one that doesn't arrange its layers, or with `free`, they land where they were let go. What stands in it already keeps its group and its order.
  public func drop(_ nodes: [Node], into p: Node, at: Int, by d: CGPoint, copy: Bool, free: Bool = false) throws -> (Step, [Node]) {
    var l = tops(nodes); let from = l.map(\.pageFrame.origin)   // a copy takes a slot of its own first, so its place is counted from the original
    let s = try recorded {
      if p.isGrid, !p.gridFlows, !free { if copy { l = try copies(l, into: p) }; if l.contains(where: { $0.parent !== p }) { _ = try move(l, into: p, at: p.children.count) }; _ = try step { s in watch([p], s); try place(l, in: p, from: at, s); try refit([p], s) }; return }
      var at = at
      if copy { let before = p.children.prefix(at).map(\.index); l = try copies(l, into: p); at = before.last.flatMap { b in p.children.firstIndex { $0.index == b } }.map { $0 + 1 } ?? 0 }
      let hand = free || !p.arranges, new = hand ? l.filter { room($0) !== p } : l; if hand { at = p.children.count }
      if !new.isEmpty { _ = try move(new, into: p, at: at) }
      if free, p.arranges { let l = l.filter { $0.parent === p && $0.p.absolute != true }; if !l.isEmpty { _ = try change(l.map { ($0, [.flow(.absolute(true))]) }) } }
      if hand { var up = p.toPage; up.tx = 0; up.ty = 0; let back = up.inverted(); _ = try change(zip(l, from).map { n, o in let t = n.p.transform ?? .identity, f = n.pageFrame.origin, v = CGPoint(x: o.x + d.x - f.x, y: o.y + d.y - f.y).applying(back); return (n, [.move(CGPoint(x: t.tx + v.x, y: t.ty + v.y))]) }) }
    }
    return (s, l)
  }
}
