import Foundation
import CoreGraphics

/// The fills some layers and everything inside them are painted with, each only once: "Selection colors will display solid colors and gradients applied to layer or stroke fills in the current selection.
/// It will not include pattern, image, or video fills, hidden fills, or masks", https://help.figma.com/hc/en-us/articles/360042553434
public struct SelectionFills {
  /// What tells two fills apart. How a gradient lies in its layer is not part of it.
  struct Mark: Hashable { var type = 0, colors: [Int] = [], places: [Int] = [], links: [GUID?] = [], opacity = 100, blend = 1, source: ColourSource? }
  enum Place { case layer(PaintList, Int), stretch(Int, Int) }
  public struct Fill {
    public let paint: Paint, source: ColourSource?; let mark: Mark, place: Place
    /// The layers that have it, each once.
    public internal(set) var holders: [Node] = []
    public var id: AnyHashable { mark }
    /// The same, for only so many of its layers.
    public init(_ f: Fill, first n: Int) { self = f; holders = Array(f.holders.prefix(n)) }
    init(_ p: Paint, _ m: Mark, _ at: Place) { paint = p; source = m.source; mark = m; place = at } }
  /// Those that follow a variable, then those from a style, then the others; within these the most used first.
  public internal(set) var fills: [Fill] = []
  public internal(set) var seen = 0
  /// There were more layers than are looked at.
  public internal(set) var cut = false

  static func mark(_ p: Paint, style: GUID?) -> Mark? {
    guard p.visible, p.type < 5 else { return nil }; func code(_ c: [CGFloat]) -> Int { let b = SwapFinder.bytes(c); return b[0] << 16 | b[1] << 8 | b[2] }
    // Of a style there is one row, however many layers use it. A variable has one for each color it has in the modes there.
    if let style { return Mark(source: .style(style)) }; var m = Mark(type: p.type, opacity: Int((p.opacity * 100).rounded()), blend: max(p.blend, 1))
    if p.type == 0 { m.colors = [code(p.color)]; m.source = p.colorVar.map { .variable($0) } }
    else { m.colors = p.stops.map { code($0.0) << 8 | Int((($0.0.count > 3 ? $0.0[3] : 1) * 100).rounded()) }; m.places = p.stops.map { Int(($0.1 * 1000).rounded()) }; if p.stopVars?.isEmpty == false { m.links = p.stops.indices.map { p.link(stop: $0) } } }
    return m }
  /// The mark a paint of its own would have.
  public static func id(_ p: Paint) -> AnyHashable? { mark(p, style: nil).map { AnyHashable($0) } }
  public static func id(style: GUID) -> AnyHashable { Mark(source: .style(style)) }
}

/// What happens to a fill wherever the layers have it.
public enum FillTurn {
  case paint([PaintChange]), picture(PictureChange), wear(SharedStyle)
  /// The style or variable lets go, and the look stays.
  case loosen }

extension Scene {
  /// Gathers the fills of `l`, looking at no more than `most` layers. Call through `Engine.shared`. nil if `pause` ended it.
  public func fills(in l: [Node], most: Int = 20_000, _ pause: @escaping () -> Bool) -> SelectionFills? {
    var out = SelectionFills(), at: [SelectionFills.Mark: Int] = [:], ended = false, seen = Set<ObjectIdentifier>(), all: [SelectionFills.Fill] = []; let chosen = Set(l.map(ObjectIdentifier.init))
    walk(l, { if !pause() { ended = true }; return !ended }) { n in
      guard seen.count < most else { out.cut = true; return false }; guard n.p.mask != true || chosen.contains(ObjectIdentifier(n)) else { return false }; guard seen.insert(ObjectIdentifier(n)).inserted else { return false }
      let p = n.p; func note(_ q: Paint, _ style: GUID?, _ place: SelectionFills.Place) {
        guard let m = SelectionFills.mark(q, style: style) else { return }; let i = at[m] ?? { all.append(.init(q, m, place)); at[m] = all.count - 1; return all.count - 1 }(); if all[i].holders.last !== n { all[i].holders.append(n) } }
      if !n.isGroup {
        // Of a style, the row shows what lies on top.
        func many(_ v: [Paint]?, _ style: GUID?, _ list: PaintList) { let v = v ?? []; if style != nil, let i = v.lastIndex(where: { $0.visible && $0.type < 5 }) { note(v[i], style, .layer(list, i)) } else { for (i, q) in v.enumerated() { note(q, nil, .layer(list, i)) } } }
        many(p.fills, p.fillStyle, .fills); many(p.strokes, p.strokeStyle, .strokes)
        if let t = p.styleTable { let used = Set(n.isWords ? p.charStyles ?? [] : (p.fillGeo ?? []).map { Int($0.style) }); for k in used.sorted() where k > 0 { for (i, q) in (t[k] ?? []).enumerated() { note(q, nil, .stretch(k, i)) } } } }
      // "Only colors applied to the combined group will be included."
      return !n.isCombined }
    func rank(_ f: SelectionFills.Fill) -> Int { switch f.source { case .variable: 0; case .style: 1; case nil: 2 } }
    out.seen = seen.count; out.fills = all.enumerated().sorted { let a = $0.element, b = $1.element; return (rank(a), -a.holders.count, $0.offset) < (rank(b), -b.holders.count, $1.offset) }.map(\.element); return ended ? nil : out }

  /// One of them to go on with, as its first layer has it.
  public func looseFill(_ f: SelectionFills.Fill) -> LooseFill? {
    if case .style(let g)? = f.source, let i = byGUID[g], let s = style(at: i) { return try? looseFill(style: s) }
    guard let n = f.holders.first else { return nil }; switch f.place {
    case .layer(let list, let i): guard let l = try? rawPaints(n, list), l.indices.contains(i) else { return nil }; return try? looseFill(l[i])
    case .stretch(let id, let i): guard let l = try? stretches(n).first(where: { $0.id == id })?.paints, l.indices.contains(i) else { return nil }; return try? looseFill(l[i]) } }

  /// Letters, or regions of a vector, with fills of their own: their number, and these fills as written.
  private func stretches(_ n: Node) throws -> [(id: Int, paints: [Data])] {
    let f = try n.insideInstance || n.p.type == "INSTANCE" ? merged(n) : own(n.index); guard let d = n.isWords ? f["textData"] : f["vectorData"] else { return [] }
    return try items("NodeChange", fields(n.isWords ? "TextData" : "VectorData", d)["styleOverrideTable"]).compactMap { let e = try fields("NodeChange", $0); return try worn(e).map { (number(int: e["styleID"]) ?? 0, $0.paints) } } }
  /// What such an entry paints with, and whether that is from a shared style. nil when it says nothing about it.
  private func worn(_ e: [String: Data]) throws -> (paints: [Data], linked: Bool)? {
    if let i = styleRecord(e["styleIdForFill"]), let v = try own(i)["fillPaints"] { return (try items("Paint", v), true) }; return try e["fillPaints"].map { (try items("Paint", $0), false) } }

  /// Changes a fill on every layer that has it, as one step. Styles and variables are let go of, only here. `stayed`: why some layers kept theirs.
  public func change(_ f: SelectionFills.Fill, _ t: FillTurn, _ a: Archive) throws -> (step: Step, count: Int, stayed: [Refusal]) {
    var photo: Photo?; if case .picture(.use(let p)) = t { photo = p }; var count = 0, no: [Refusal] = []
    let s = try with(photo, a) { let r = try repainting(f.holders) { try self.repaint($0, f, t) }; count = r.count; no = r.stayed; return (r.step, ()) }.0; return (s, count, no) }
  /// A new shared style with this fill, for every layer that has it.
  public func newStyle(_ name: String, _ words: String, for f: SelectionFills.Fill, _ a: Archive) throws -> (step: Step, id: GUID, stayed: [Refusal]) {
    guard let k = looseFill(f) else { throw Refusal(message: "That fill isn't there any more") }; var no: [Refusal] = [], id: GUID = 0
    let s = try recorded(a) { var d = try draft(k); d.name = name; d.note = words; let st = try newStyle(d).1; id = st.id; no = try change(f, .wear(st), a).stayed }; return (s, id, no) }
  private func repaint(_ n: Node, _ f: SelectionFills.Fill, _ t: FillTurn) throws -> [String: Data?] {
    let own = try n.insideInstance || n.p.type == "INSTANCE" ? merged(n) : own(n.index); var out: [String: Data?] = [:]
    /// The paints of one place after the change, and the style they are from then. nil when this fill isn't among them.
    func turned(_ raw: [Data], _ shown: [Paint], _ style: GUID?) throws -> (paints: Data, link: Data?)? {
      guard raw.count == shown.count else { return nil }; let hits = shown.indices.filter { SelectionFills.mark(shown[$0], style: style) == f.mark }; guard !hits.isEmpty else { return nil }
      if case .wear(let st) = t { guard st.kind == StyleSlot.fill.kind else { throw Refusal(message: "This style has no color") }; return (try self.own(st.node)["fillPaints"] ?? Data([0]), try link(st)) }
      var l = raw; for i in hits { l[i] = try one(l[i], shown[i]) }; return (encoded(list: l), nil) }
    func one(_ d: Data, _ p: Paint) throws -> Data {
      var q = try looseFill(d); switch t {
      case .paint(let l): for c in l { q = try change(q, c, on: n); if case .follow(_, _?) = c, p.opacity < 0.999 { q = try change(q, .opacity(0, p.opacity), on: n) } }     // how see-through it is stays the layer's
      case .picture(let c): q = try change(q, picture: c, on: n)
      case .loosen: if p.colorVar != nil { q = try change(q, .follow(0, nil), on: n) }
      case .wear: break }
      return q.data }
    for (key, link, shown, look) in [("fillPaints", "styleIdForFill", n.p.fills, n.p.fillStyle), ("strokePaints", "styleIdForStrokeFill", n.p.strokes, n.p.strokeStyle)] {
      guard let shown, !shown.isEmpty else { continue }; let raw = try items("Paint", styleRecord(own[link]).flatMap { try self.own($0)["fillPaints"] } ?? own[key])
      guard let r = try turned(raw, shown, look) else { continue }; out[key] = r.paints; if r.link != nil || own[link] != nil { out[link] = try r.link ?? (n.insideInstance ? nobody() : nil) } }
    let field = n.isWords ? "textData" : "vectorData", type = n.isWords ? "TextData" : "VectorData"; guard n.p.styleTable?.isEmpty == false, let d = own[field] else { return out }
    let used = Set(n.isWords ? n.p.charStyles ?? [] : (n.p.fillGeo ?? []).map { Int($0.style) }); var l = try items("NodeChange", fields(type, d)["styleOverrideTable"]), hit = false
    for i in l.indices { let e = try fields("NodeChange", l[i]); guard used.contains(number(int: e["styleID"]) ?? 0), let w = try worn(e) else { continue }
      guard let r = try turned(w.paints, w.paints.map { try self.read($0) { try self.paint(&$0) } }, nil) else { continue }
      l[i] = try rewrite("NodeChange", l[i], ["fillPaints": r.paints, "styleIdForFill": r.link ?? (e["styleIdForFill"] == nil ? nil : try nobody())]); hit = true }
    if hit { out[field] = try rewrite(type, d, ["styleOverrideTable": encoded(list: l)]) }; return out }
}
