import Foundation
import CoreGraphics

/// Vectors, stars, polygons and combined shapes in an instance: their stroke and corners can differ from the component.
/// "Change the fill or stroke of any layers": https://help.figma.com/hc/en-us/articles/360039150733
/// As for lines, the settings are among the overrides, and the outline that is painted is kept beside them, as large as it is drawn. Points stay the component's.
extension Scene {
  /// What decides the outline of a shape or a line besides its points.
  static let shapedBy = Set(["strokeWeight", "strokeAlign", "strokeCap", "strokeJoin", "miterLimit", "dashPattern", "cornerRadius"] + roughNames)
  static let shaped: Set<String> = ["LINE", "VECTOR", "STAR", "REGULAR_POLYGON", "BOOLEAN_OPERATION"]
  private static let ends = Refusal(message: "The ends of a line in an instance can't be changed one by one")

  /// What such a shape looks like in this instance.
  func drawing(inside n: Node) throws -> Drawing? {
    guard let z = n.p.size else { return nil }; let k = n.grown; var s = Shape(), l = try strokeLook(merged(n, drawn: false)); l.weight *= k; l.dash = l.dash.map { $0 * k }; l.radius *= k; s.unit = z
    switch n.p.type {
    case "VECTOR": guard let v = try shape(n.index) else { return nil }; l.caps = v.look.caps; l.joins = v.look.joins; l.smooths = v.look.smooths; l.radii = v.look.radii.mapValues { $0 * k }; s = v
    case "STAR", "REGULAR_POLYGON": let q = points(n)!; s.net = Network(around: z, count: q.count, inner: n.p.type == "STAR" ? q.inner : nil)
    default: s.net = Network(combined(n)) }
    if s.net.areas.count == 1, n.p.type != "VECTOR" { s.net.areas[0].evenOdd = false }
    s.look = l; return Drawing(s, z) }

  /// Writes the outlines that belong to a shape as this instance shows it.
  func redraw(inside n: Node) throws {
    if n.p.type == "LINE" { return try redraw(lineInside: n) }
    guard n.isShape else { return }; try centre(n); guard let d = try drawing(inside: n) else { return }; let at = try spot(n), bare = (n.p.fills ?? []).isEmpty
    func path(_ p: CGPath, _ odd: Bool, _ style: UInt32) throws -> (Data, PathRef) { let b = keep(Self.record(p, 1)); return (try rewrite("Path", Data([0]), ["windingRule": encoded(odd ? 1 : 0), "commandsBlob": encoded(b), "styleID": encoded(Int(style))]), PathRef(blob: b, evenOdd: odd, style: style)) }
    let f = try d.fills.filter { q in !q.path.isEmpty && (!bare || q.style != 0 && n.p.styleTable?[Int(q.style)]?.isEmpty == false) }.map { try path($0.path, $0.evenOdd, $0.style) }
    let s = try (n.p.strokes ?? []).isEmpty ? [] : d.stroke.flatMap { $0.isEmpty ? nil : [try path($0, false, 0)] } ?? []
    let ch: [String: Data?] = ["fillGeometry": f.isEmpty ? nil : encoded(list: f.map(\.0)), "strokeGeometry": s.isEmpty ? nil : encoded(list: s.map(\.0))]
    try relist(at.host.index) { _, b in try set(&b, at.path, ch) }; n.p.fillGeo = f.map(\.1); n.p.strokeGeo = s.map(\.1); n.p.geoScale = nil; n.dirty()
    // A combined shape around it is made of its outline.
    if let up = n.parent, up.isCombined, up.insideInstance { try redraw(inside: up) } }

  /// Whether the ends of an open line in an instance can get another look: all of them together, where none has one of its own.
  public func endsTogether(_ n: Node) -> Bool {
    guard n.insideInstance, !n.p.isDashed, !(n.p.strokes ?? []).isEmpty else { return false }; if n.p.type == "LINE" { return same(line: n) }
    return n.p.type == "VECTOR" && (try? shape(n.index)).flatMap { $0 }.map { q in !q.openEnds.isEmpty && !q.openEnds.contains { q.look.caps[q.net.points[$0].style] != nil } } == true }
  private func same(line n: Node) -> Bool { let e = shownCaps(n); return e.start == e.end && e.start == Int(n.p.strokeCap ?? 0) }

  /// Settings that any layer has, for a shape in an instance. False for everything else.
  func shaped(inside n: Node, _ e: Edit) throws -> Bool {
    switch e { case .radius, .strokeWeight, .look(.side), .look(.dash): try measurable(n); if let r = n.p.rough, r.hasBrush, r.art == nil, n.p.strokeGeo?.isEmpty == false { throw Refusal.rough }; default: return false }
    switch e {
    case .radius(let r): let r = max(r, 0); try put(n, ["cornerRadius": encoded(r)]); n.p.radii = [r, r, r, r]
    case .strokeWeight(let v): let w = max(v, 0); try put(n, ["strokeWeight": encoded(w)]); n.p.strokeWeight = w
    case .look(.side(let v)): let v = min(max(v, 0), 2); if v != 0, n.p.centred { throw Refusal.centred }; try put(n, ["strokeAlign": encoded(v)]); n.p.strokeAlign = UInt8(v)
    // An empty pattern has to be spelled out, or the component's own would show.
    case .look(.dash(let raw)): let d = raw.map { max($0, 0) }, on = d.contains { $0 > 0 }; try put(n, ["dashPattern": on ? encoded(list: d.map { encoded($0) }) : encoded(0)]); n.p.dash = on ? d : nil
    default: return false }
    try redraw(inside: n); return true }

  /// Settings of a stroke, for any layer in an instance. How many points a shape has, how shapes are combined, and points themselves belong to the component.
  func reshape(inside n: Node, _ c: ShapeChange) throws {
    let box = Painter.boxes.contains(n.p.type ?? ""), line = n.p.type == "LINE"; guard box || line || n.isShape || n.isWords else { return }
    /// An open line whose ends look like the layer says, so that they can only change together.
    func one() throws { if line { guard same(line: n) else { throw Self.ends } } else if n.p.type == "VECTOR", let q = try shape(n.index), !q.openEnds.isEmpty, q.openEnds.contains(where: { q.look.caps[q.net.points[$0].style] != nil }) { throw Self.ends } }
    func open() throws -> Bool { try line || n.p.type == "VECTOR" && shape(n.index)?.openEnds.isEmpty == false }
    func write(_ ch: [String: Data?]) throws { if box { try put(n, ch.merging(["fillGeometry": nil, "strokeGeometry": nil]) { a, _ in a }); n.p.fillGeo = nil; n.p.strokeGeo = nil } else { try put(n, ch) } }
    switch c {
    case .align(let v): try edit(n, .look(.side(v))); return
    case .dash(let d): try edit(n, .look(.dash(d))); return
    case .join(let v): try write(["strokeJoin": encoded(v)]); n.p.strokeJoin = UInt8(clamping: v)
    case .miter(let v): let m = Miter.limit(v); try write(["miterLimit": encoded(m)]); n.p.miter = m
    // The dashes of an open line end like the line itself, so inside an instance one can't change without the other.
    case .cap(let v), .dashCap(let v): try one(); if n.p.isDashed, try open() { throw Self.ends }; if case .cap = c, n.p.isDashed { return }; if case .dashCap = c, try open() { throw Self.ends }; try write(["strokeCap": encoded(v)]); n.p.strokeCap = UInt8(clamping: v)
    case .rough(let r): try measurable(n); try write(fields(n, r)); n.p.rough = rough(try merged(n, drawn: false)); try centre(n)
    case .ends: throw Self.ends
    default: throw Refusal(message: "Points and forms of a shape in an instance belong to its component") }
    if !box, !n.isWords { try redraw(inside: n) } }

  /// The outlines of shapes and lines in an instance that have a stroke or corners of their own, worked out anew. For when what they are based on is another one now.
  func reoutline(_ h: Node, only keys: Set<GUID>? = nil) throws {
    guard h.p.type == "INSTANCE", !h.insideInstance else { return }
    let paths = Set(try overrides(own(h.index)).filter { e in try (keys == nil || e.path.last.map { keys!.contains($0) } == true) && parts("NodeChange", e.data).contains { Self.shapedBy.contains($0.name) } }.map(\.path)); guard !paths.isEmpty else { return }
    for n in below(h) where Self.shaped.contains(n.p.type ?? "") { if let at = try? spot(n), at.host === h, paths.contains(at.path) { try redraw(inside: n) } } }
}
