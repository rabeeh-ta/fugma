import Foundation
import CoreGraphics

/// How the layers of a combined shape make one. The numbers are the format's own.
public enum Combine: Int, CaseIterable { case union = 0, intersect = 1, subtract = 2, exclude = 3
  public var title: String { switch self { case .union: "Union"; case .subtract: "Subtract"; case .intersect: "Intersect"; case .exclude: "Exclude" } } }
/// A pointed corner sharper than this angle is cut off. The file keeps how far a point may reach instead.
public enum Miter {
  public static func limit(_ angle: CGFloat) -> CGFloat { 1 / sin(min(max(angle, 1), 180) * .pi / 360) }
  public static func angle(_ limit: CGFloat) -> CGFloat { 2 * asin(min(1 / max(limit, 1), 1)) * 180 / .pi }
}

public enum ShapeChange { case align(Int), join(Int), miter(CGFloat), cap(Int), dashCap(Int), dash([CGFloat]), combine(Combine), count(Int), inner(CGFloat), arc([CGFloat]), mask(Bool), maskKind(Int), rough(RoughChange)
  /// The open ends of a vector, each with a look of its own, by the number of their point.
  case ends([Int: Int])
  /// New points, in the units they come with.
  case points(Settled) }

extension Node {
  public var isCombined: Bool { p.type == "BOOLEAN_OPERATION" }
  /// Only the box around its layers: a group or a combined shape.
  public var isBundle: Bool { isGroup || isCombined }
  /// Its outline is made from points, so it has to be made again whenever something about it changes.
  public var isShape: Bool { ["VECTOR", "STAR", "REGULAR_POLYGON", "BOOLEAN_OPERATION"].contains(p.type ?? "") }
}

extension Scene {
  // MARK: Outlines
  func outline(_ blob: Int) -> CGPath? {
    if blob < 0 { return centres.path(blob) }
    guard let d = doc.outlineBytes(blob) else { return nil }; let p = CGMutablePath()
    return d.withUnsafeBytes { raw in var at = 0
      func pt() -> CGPoint { defer { at += 8 }; return CGPoint(x: CGFloat(raw.loadUnaligned(fromByteOffset: at, as: Float.self)), y: CGFloat(raw.loadUnaligned(fromByteOffset: at + 4, as: Float.self))) }
      while at < raw.count { let c = raw[at]; at += 1; guard c <= 4, at + [0, 8, 8, 16, 24][Int(c)] <= raw.count, c < 2 || !p.isEmpty else { return nil }
        switch c { case 0: if !p.isEmpty { p.closeSubpath() }; case 1: p.move(to: pt()); case 2: p.addLine(to: pt())
        case 3: let a = pt(); p.addQuadCurve(to: pt(), control: a); default: let a = pt(), b = pt(); p.addCurve(to: pt(), control1: a, control2: b) } }
      return p } }
  /// How the border of a layer is to be drawn.
  public func look(_ n: Node) -> StrokeLook { (try? strokeLook(n.insideInstance ? merged(n, drawn: false) : fields("NodeChange", doc.bytes(n.index)))) ?? StrokeLook() }
  func outlines(_ l: [PathRef], _ k: CGFloat = 1) -> CGPath {
    let all = l.compactMap { g in outline(g.blob).map { g.evenOdd ? $0.normalized(using: .evenOdd) : $0 } }; var t = CGAffineTransform(scaleX: k, y: k)
    let p = all.count == 1 ? all[0] : all.reduce(into: CGMutablePath()) { $0.addPath($1) }; return k == 1 ? p : p.copy(using: &t) ?? p }
  /// The outline of a box, an ellipse or a part of one.
  func boxed(_ n: Node) -> CGPath { let z = n.p.size ?? .zero; return n.p.type == "ELLIPSE" ? Painter.oval(z, n.p.arc ?? []) : Painter.box(CGRect(origin: .zero, size: z), n.p.radii ?? [0, 0, 0, 0], CGFloat(n.p.smoothing ?? 0)) }
  /// The border of a layer as an area, cut to the side it is on.
  func bordered(_ n: Node) -> CGPath? {
    let p = n.p; guard (p.strokes ?? []).contains(where: \.visible) else { return nil }; let align = p.strokeSide ?? 1
    if let g = lineGeo(n), !g.isEmpty { let s = outlines(g, p.geoScale ?? 1); guard align != 0, let f = filled(n), !f.isEmpty else { return s }
      return align == 1 ? s.intersection(f, using: .winding) : s.subtracting(f, using: .winding) }
    if n.isWords { return lettered(n) }
    guard Painter.boxes.contains(p.type ?? ""), let w = p.strokeWeight, w > 0 else { return nil }
    let b = boxed(n); if let l = Painter.dashedSides(p) { return align == 0 ? l.normalized(using: .winding) : align == 1 ? l.intersection(b, using: .winding) : l.subtracting(b, using: .winding) }
    if p.sided == true, let s = p.sides, p.type != "ELLIPSE", s.count == 4 { let z = p.size ?? .zero; return b.subtracting(CGPath(rect: CGRect(x: s[3], y: s[0], width: max(z.width - s[1] - s[3], 0), height: max(z.height - s[0] - s[2], 0)), transform: nil), using: .winding) }
    let d = (p.dash ?? []).contains { $0 > 0 } ? p.dash! : [], line = d.isEmpty ? b : Network.dashed(b, d.count % 2 == 1 ? d + d : d)
    if let r = p.rough, r.counts { let s = r.outline(b, align == 0 ? w : w * 2, unit: w, cap: p.strokeCap == 1 ? .round : p.strokeCap == 2 ? .square : .butt, join: p.strokeJoin == 2 ? .round : p.strokeJoin == 1 ? .bevel : .miter, miter: p.miter ?? 4) { d.isEmpty ? $0 : Network.dashed($0, d.count % 2 == 1 ? d + d : d) }
      return align == 0 ? s.normalized(using: .winding) : align == 1 ? s.intersection(b, using: .winding) : s.subtracting(b, using: .winding) }
    let s = line.copy(strokingWithWidth: align == 0 ? w : w * 2, lineCap: p.strokeCap == 1 ? .round : p.strokeCap == 2 ? .square : .butt, lineJoin: p.strokeJoin == 2 ? .round : p.strokeJoin == 1 ? .bevel : .miter, miterLimit: p.miter ?? 4)
    return align == 0 ? s.normalized(using: .winding) : align == 1 ? s.intersection(b, using: .winding) : s.subtracting(b, using: .winding)
  }
  /// What the fill of a layer covers, whether or not it has a fill.
  func filled(_ n: Node) -> CGPath? {
    if let g = n.p.fillGeo, !g.isEmpty { return outlines(g, n.p.geoScale ?? 1) }
    return Painter.boxes.contains(n.p.type ?? "") ? boxed(n) : nil }
  /// Refuses what can't be done to a text on a path without losing the text, or its letters their places.
  func offPath(_ n: Node) throws { if n.isPathText { throw Refusal.onPath } }
  /// Everything a layer covers, as one area in its own coordinates.
  public func covered(_ n: Node) -> CGPath {
    let p = n.p
    if n.isWords { let all = CGMutablePath(); for g in p.glyphs ?? [] { if let s = outline(g.blob) { all.addPath(s, transform: CGAffineTransform(translationX: g.position.x, y: g.position.y).rotated(by: g.rotation).scaledBy(x: g.size, y: -g.size)) } }; let s = all.normalized(using: .winding); return bordered(n).map { s.union($0, using: .winding) } ?? s }
    if n.isCombined { let f = filled(n) ?? combined(n); guard let line = bordered(n), !line.isEmpty else { return f }; return p.allFills.contains { $0.visible } ? f.union(line, using: .winding) : line }
    var out: CGPath = CGMutablePath(); let paint = p.allFills.contains { $0.visible }, line = bordered(n)
    // A shape with neither fill nor border still counts with its area.
    if let f = filled(n), !f.isEmpty, paint || (line == nil && !n.hasChildren) { out = f }
    if let line { out = out.isEmpty ? line : out.union(line, using: .winding) }
    for k in n.children where k.p.visible != false { var t = k.p.transform ?? .identity; if let s = covered(k).copy(using: &t) { out = out.isEmpty ? s : out.union(s, using: .winding) } }
    if let l = p.copies, !out.isEmpty { let one = out; out = CGMutablePath(); for var t in Copies.all(l, p.size ?? .zero) { if let s = one.copy(using: &t) { out = out.isEmpty ? s : out.union(s, using: .winding) } } }
    return out }
  /// One area made of the layers in a combined shape, the lowest first.
  public func combined(_ n: Node, _ how: Combine? = nil) -> CGPath {
    let how = how ?? operation(n), l = n.children.filter { $0.p.visible != false }.map { k -> CGPath in var t = k.p.transform ?? .identity; let s = covered(k); return s.copy(using: &t) ?? s }
    guard var out = l.first else { return CGMutablePath() }; if l.count == 1 { return out.normalized(using: .winding) }
    for s in l.dropFirst() { switch how { case .union: out = out.union(s, using: .winding); case .subtract: out = out.subtracting(s, using: .winding); case .intersect: out = out.intersection(s, using: .winding); case .exclude: out = out.symmetricDifference(s, using: .winding) } }
    return out }
  public func operation(_ n: Node) -> Combine { (try? fields(n.index, ["booleanOperation"]))?["booleanOperation"].flatMap { v in (v as? String).flatMap { s in ["UNION": Combine.union, "INTERSECT": .intersect, "SUBTRACT": .subtract, "XOR": .exclude][s] } } ?? .union }
  /// How many points a star or a polygon has, and how far in the inner points of a star lie.
  public func points(_ n: Node) -> (count: Int, inner: CGFloat)? {
    guard ["STAR", "REGULAR_POLYGON"].contains(n.p.type ?? ""), let f = try? fields("NodeChange", doc.bytes(n.index)) else { return nil }
    return (number(int: f["count"]) ?? (n.p.type == "STAR" ? 5 : 3), number(f["starInnerScale"]) ?? 0.382) }

  /// The points of any layer, in its own coordinates, with its line settings. Curves of boxes and ellipses become points too.
  public func points(of n: Node) throws -> Shape {
    let z = n.p.size ?? .zero, f = try fields("NodeChange", doc.bytes(n.index)); var s = Shape(); s.look = strokeLook(f); s.unit = z
    switch n.p.type {
    case "VECTOR": if var v = try shape(n.index) { let k = v.scale(z); v.net.transform(CGAffineTransform(scaleX: k.width, y: k.height)); v.unit = z; v.net.nameAreas(); return v }; s.net = Network(outlines(n.p.fillGeo ?? []))
    case "STAR", "REGULAR_POLYGON": let q = points(n)!; s.net = Network(around: z, count: q.count, inner: n.p.type == "STAR" ? q.inner : nil)
    case "LINE": s.net.points = [.init(at: .zero), .init(at: SIMD2(Float(z.width), 0))]; s.net.pieces = [.init(a: 0, b: 1)]
      let c = caps(n.index), own = s.look.cap; if c.start != own { try restyle(&s, [0], cap: c.start) }; if c.end != own { try restyle(&s, [1], cap: c.end) }
    case "BOOLEAN_OPERATION": s.net = Network(combined(n))
    case "TEXT": s.net = Network(covered(n)); s.look.radius = 0
    default:
      if n.hasChildren || !Painter.boxes.contains(n.p.type ?? "") { s.net = Network(covered(n)); s.look.radius = 0; s.look.weight = 0 } else {
        // A plain corner radius stays a radius, so the corner can still be moved as one point.
        let r = n.p.radii ?? [0, 0, 0, 0], same = Set(r).count == 1 && (n.p.smoothing ?? 0) == 0 && n.p.type != "ELLIPSE"
        s.net = Network(same ? CGPath(rect: CGRect(origin: .zero, size: z), transform: nil) : boxed(n)); s.look.radius = same ? r[0] : 0 } }
    if s.net.areas.count == 1, n.p.type != "VECTOR" { s.net.areas[0].evenOdd = false }
    return s
  }
  /// What a shape made of points looks like now.
  func drawing(_ n: Node) throws -> Drawing? {
    guard let z = n.p.size else { return nil }
    if n.p.type == "VECTOR" { return try shape(n.index).map { Drawing($0, z) } }
    return Drawing(try points(of: n), z) }

  /// Whether a border is made with a brush that isn't in this file. Its outline can be kept, but not made again.
  public func isRough(_ n: Node) -> Bool { guard n.p.type == "VECTOR", n.p.strokeGeo?.isEmpty == false, let r = rough(n) else { return false }; return r.hasBrush && r.art == nil }

  // MARK: Writing
  /// Keeps bytes for the step that is being made. What is only tried out goes again when the layer is put back.
  func keep(_ d: Data) -> Int { if let s = making ?? recorder { return addBlob(d, s) }; let i = doc.addBlob(record: d); trials.append(i); return i }
  func dropTrials() { guard !trials.isEmpty else { return }; for i in trials { doc.setBlob(i, Data()) }; trials = [] }
  /// The fields that hold an outline. Like in real files there is none for what isn't painted at all.
  func geometry(_ d: Drawing, _ n: Node) throws -> [String: Data?] {
    func path(_ p: CGPath, _ odd: Bool, _ style: UInt32, _ d: Data? = nil) throws -> (Data, PathRef) { let b = keep(d ?? Self.record(p, 1)); return (try rewrite("Path", Data([0]), ["windingRule": encoded(odd ? 1 : 0), "commandsBlob": encoded(b), "styleID": encoded(Int(style))]), PathRef(blob: b, evenOdd: odd, style: style)) }
    let bare = (n.p.fills ?? []).isEmpty, f = try d.fills.filter { q in !q.path.isEmpty && (!bare || q.style != 0 && n.p.styleTable?[Int(q.style)]?.isEmpty == false) }.map { try path($0.path, $0.evenOdd, $0.style) }, s = try (n.p.strokes ?? []).isEmpty ? [] : d.stroke.flatMap { $0.isEmpty ? nil : [try path($0, false, 0, d.record)] } ?? []
    n.p.fillGeo = f.map(\.1); n.p.strokeGeo = s.map(\.1); n.p.geoScale = nil; try centre(n)
    return ["fillGeometry": f.isEmpty ? nil : encoded(list: f.map(\.0)), "strokeGeometry": s.isEmpty ? nil : encoded(list: s.map(\.0))] }
  func redraw(shape n: Node, _ d: Drawing? = nil) throws { guard let d = try d ?? drawing(n) else { return }; let ch = try geometry(d, n), p = n.p; try patch(n.index, ch); n.p.fillGeo = p.fillGeo; n.p.strokeGeo = p.strokeGeo; n.dirty() }

  /// Fields for new points. The layer takes the size of what they enclose, and its corner moves so that nothing shifts on the page.
  func pointFields(_ q: Settled, _ t: CGAffineTransform) throws -> [String: Data?] {
    let body = q.shape.net.data, z = q.shape.unit
    var v: [String: Data?] = ["vectorNetworkBlob": encoded(keep(encoded(body.count) + body)), "normalizedSize": encoded(z.width, z.height)]; if !q.shape.table.isEmpty { v["styleOverrideTable"] = encoded(list: q.shape.table.map(\.data)) }
    return ["vectorData": try rewrite("VectorData", Data([0]), v), "size": encoded(z.width, z.height), "transform": matrix(q.place(t))] }

  /// Settings of a shape that its outline depends on. Returns false for everything that is not about shapes.
  func shaped(_ n: Node, _ e: Edit) throws -> Bool {
    if case .shape(let c) = e { try reshape(n, c); return true }
    guard n.isShape else { return false }; if n.insideInstance { return try shaped(inside: n, e) }
    switch e { case .radius, .strokeWeight, .look(.side), .look(.dash): if isRough(n) { throw Refusal.rough }; default: break }
    switch e {
    case .resize(let z): try resize(shape: n, CGSize(width: max(z.width, 0), height: max(z.height, 0)))
    case .radius(let r): let v = max(r, 0); try patch(n.index, ["cornerRadius": encoded(v)]); n.p.radii = [v, v, v, v]; try redraw(shape: n)
    case .strokeWeight(let w): try patch(n.index, ["strokeWeight": encoded(max(w, 0))]); n.p.strokeWeight = max(w, 0); try redraw(shape: n)
    case .look(.side(let v)): try reshape(n, .align(min(max(v, 0), 2)))
    case .look(.dash(let d)): try reshape(n, .dash(d.contains { $0 > 0 } ? d.map { max($0, 0) } : []))
    default: return false }
    return true }
  private func reshape(_ n: Node, _ c: ShapeChange) throws {
    let own = n.isShape || n.isWords || Painter.boxes.contains(n.p.type ?? "")
    if n.insideInstance { return try reshape(inside: n, c) }
    // With what shared styles and the component give it, not only with what the record says.
    func set(_ ch: [String: Data?], draw: Bool = true) throws { let was = n.p; try patch(n.index, ch); n.p = try layer(n.index).p; if draw { try centre(n) }; if !n.isShape { return }; n.p.size = was.size; if draw { try redraw(shape: n) } }
    if case .align(let v) = c, v != 0, n.p.centred { throw Refusal.centred }
    switch c { case .align, .join, .miter, .cap, .ends, .dashCap, .dash, .points: if isRough(n) { throw Refusal.rough }; default: break }
    // Boxes keep no outline when something about their border changes.
    let gone: [String: Data?] = n.isShape || n.p.type == "LINE" ? [:] : ["fillGeometry": nil, "strokeGeometry": nil]
    switch c {
    case .align(let v): guard own else { break }; try set(gone.merging(["strokeAlign": encoded(v)]) { $1 })
    case .join(let v): guard own else { break }; try set(gone.merging(["strokeJoin": encoded(v)]) { $1 })
    case .miter(let v): guard own else { break }; try set(gone.merging(["miterLimit": encoded(Miter.limit(v))]) { $1 })
    // Dashes end in the cap of the layer. Ends of an open line that differ from it are kept with their points.
    case .cap(let v): if n.p.type == "LINE" { try change(n, LineChange.caps(start: v, end: v)); return }; guard own else { break }
      let layer = n.p.isDashed ? n.p.dashCap : v; try ends(n) { p, q in q.cap(of: p) != v || layer != v ? v : nil }
      try set(gone.merging(["strokeCap": encoded(layer)]) { $1 })
    case .dashCap(let v): if n.p.type == "LINE" { try change(n, LineChange.dashCap(v)); return }; guard own else { break }
      try ends(n) { p, q in let c = q.cap(of: p); return c != v || q.look.caps[q.net.points[p].style] != nil ? c : nil }; try set(gone.merging(["strokeCap": encoded(v)]) { $1 })
    case .dash(let d): if n.p.type == "LINE" { try change(n, LineChange.dash(d)); return }; guard own else { break }; try set(gone.merging(["dashPattern": d.isEmpty ? nil : encoded(d.count) + d.reduce(into: Data()) { $0.append(encoded($1)) }]) { $1 })
    // Ends that are all alike are written as one value for the layer.
    case .ends(let l): let now = openEnds(n), all = Set(now.map { l[$0.point] ?? $0.cap }); guard !now.isEmpty else { break }
      if all.count == 1, let v = all.first { try reshape(n, .cap(v)); return }; try ends(n) { p, q in l[p].flatMap { $0 == q.cap(of: p) ? nil : $0 } }
    case .combine(let v): guard n.isCombined else { break }; if Combine.allCases.contains(where: { $0.title == n.p.name }) { try edit(n, .rename(v.title)) }; try set(["booleanOperation": encoded(v.rawValue)])
    case .count(let v): guard points(n) != nil else { break }; try set(["count": encoded(min(max(v, 3), 60))])
    case .inner(let v): guard n.p.type == "STAR" else { break }; try set(["starInnerScale": encoded(min(max(v, 0.001), 1))])
    case .arc(let a): guard n.p.type == "ELLIPSE", a.count == 3 else { break }
      // A whole ellipse has no part to remember.
      let whole = abs(abs(a[1] - a[0]) - 2 * .pi) < 1e-4 && a[2] <= 0
      try set(["arcData": try rewrite("ArcData", Data([0]), ["startingAngle": encoded(whole ? 0 : a[0]), "endingAngle": encoded(whole ? 2 * .pi : a[1]), "innerRadius": encoded(min(max(a[2], 0), 1))]), "fillGeometry": nil, "strokeGeometry": nil])
    case .mask(let on): try set(["mask": on ? Data([1]) : nil, "maskIsOutline": on ? Data([0]) : nil, "maskType": on && (try? fieldID("NodeChange", "maskType")) != nil ? encoded(0) : nil], draw: false)
    case .maskKind(let v): try set(["maskType": encoded(v), "maskIsOutline": Data([v == 1 ? 1 : 0])], draw: false)
    case .rough(let c): guard own || n.p.type == "LINE", n.p.type != "BOOLEAN_OPERATION" || n.isShape else { break }; try set(gone.merging(try fields(n, c)) { $1 }); if n.p.type == "LINE" { try redraw(line: n) }
    case .points(let s): guard n.p.type == "VECTOR" else { throw Refusal(message: "Only vectors have points") }
      let t = n.p.transform ?? .identity, f = try pointFields(s, t).merging(widthsMoved(n, to: s.shape)) { $1 }; n.p.size = s.shape.unit; n.p.transform = s.place(t); setRegions(n, s.shape)
      let ch = try geometry(s.drawing, n), p = n.p; try patch(n.index, f.merging(ch) { $1 }); n.p = p }
    n.dirty()
  }
  /// Gives the ends of the open lines of a vector a cap of their own, where `f` names one.
  private func ends(_ n: Node, _ f: (Int, Shape) -> Int?) throws {
    guard n.p.type == "VECTOR", try shape(n.index) != nil else { return }; let was = try points(of: n); var q = was
    for r in was.net.runs() where !r.closed { for p in Set([r.corners.first, r.corners.last].compactMap { $0 }) { if let c = f(p, was) { try restyle(&q, [p], cap: c) } } }
    if q.net.points.map(\.style) != was.net.points.map(\.style) { try reshape(n, .points(Settled(q))) } }
  private func resize(shape n: Node, _ z: CGSize) throws {
    // A vector that is one point has nothing to stretch. Any other shape knows its points at every size, also when it is nothing now.
    let was = n.p.size ?? .zero, thin = Self.thinnest(n), z = CGSize(width: max(z.width, thin), height: max(z.height, thin)); if was == .zero { if n.isCombined { return }; if n.p.type == "VECTOR" { guard let u = try shape(n.index)?.unit, u != .zero else { return } } }
    if n.isCombined { let k = CGSize(width: was.width > 0 ? z.width / was.width : 1, height: was.height > 0 ? z.height / was.height : 1); for c in n.children { try scale(c, k) } }
    if let r = recorder ?? making { note(n, r) }
    // The hand-drawn outline is stretched as it is.
    var d: Drawing?; if isRough(n), let old = n.p.strokeGeo { var t = CGAffineTransform(scaleX: was.width > 0 ? z.width / was.width : 1, y: was.height > 0 ? z.height / was.height : 1); let p = outlines(old, n.p.geoScale ?? 1); n.p.size = z; d = try drawing(n); d?.stroke = p.copy(using: &t) ?? p }
    try patch(n.index, ["size": encoded(z.width, z.height)]); n.p.size = z; try redraw(shape: n, d) }
  /// Stretches a layer and all in it, as a picture would be. Its sides keep a length of one, so the stretch ends up in its size.
  private func scale(_ n: Node, _ k: CGSize) throws {
    if let r = recorder ?? making { note(n, r) }
    var t = n.p.transform ?? .identity; let u = hypot(t.a, t.b), v = hypot(t.c, t.d); t.a *= k.width; t.c *= k.width; t.tx *= k.width; t.b *= k.height; t.d *= k.height; t.ty *= k.height
    let x = hypot(t.a, t.b), y = hypot(t.c, t.d); guard x > 0, y > 0, u > 0, v > 0 else { return }; let m = CGSize(width: x / u, height: y / v); t.a /= m.width; t.b /= m.width; t.c /= m.height; t.d /= m.height
    try patch(n.index, ["transform": matrix(t)]); n.p.transform = t; guard let z = n.p.size, n.p.type != "TEXT", n.p.type != "INSTANCE" else { n.dirty(); return }
    let to = CGSize(width: z.width * m.width, height: z.height * m.height); if n.isShape { try resize(shape: n, to); return }
    for c in n.children { try scale(c, m) }; if n.p.type == "LINE" { try edit(n, .resize(to)); return }
    try patch(n.index, ["size": encoded(to.width, to.height), "fillGeometry": nil, "strokeGeometry": nil]); n.p.size = to; n.p.fillGeo = nil; n.p.strokeGeo = nil; n.dirty() }

  // MARK: Combined shapes
  /// Makes the combined shapes around these layers again, the inner ones first.
  func recombine(around l: [Node], _ s: Step) throws {
    var seen = Set<ObjectIdentifier>(), all: [(Node, Int)] = []
    for n in l { var k: Node? = n, up: [Node] = []; while let q = k { up.append(q); k = q.parent }; for (d, q) in up.reversed().enumerated() where q.isCombined && !q.insideInstance && seen.insert(ObjectIdentifier(q)).inserted { all.append((q, d)) } }
    for (g, _) in all.sorted(by: { $0.1 > $1.1 }) { guard let up = g.parent else { continue }
      if g.children.isEmpty { try drop([g], s); try refitGroups([up], s); continue }
      // Its box is that of what they make together, as in all files: smaller than its layers after taking away, larger with strokes. Where nothing is left, or no layer has a color, it is that of the layers.
      func painted(_ n: Node) -> Bool { n.p.visible != false && (n.p.allFills.contains { $0.visible } || (n.p.strokes ?? []).contains { $0.visible } || n.children.contains(where: painted)) }
      let shape = g.children.contains(where: painted) ? combined(g).boundingBoxOfPath : .null; note(g, s); let r = shape.isNull || shape.isInfinite || shape.width + shape.height < 0.01 ? box(g.children) : shape, z = g.p.size ?? .zero; guard !r.isNull, r.width.isFinite, r.height.isFinite else { continue }
      if abs(r.minX) > 0.002 || abs(r.minY) > 0.002 { for k in g.children { try setTransform(k, (k.p.transform ?? .identity).concatenating(.init(translationX: -r.minX, y: -r.minY)), s) }; try setTransform(g, CGAffineTransform(translationX: r.minX, y: r.minY).concatenating(g.p.transform ?? .identity), s) }
      if abs(r.width - z.width) > 0.002 || abs(r.height - z.height) > 0.002 { try setSize(g, r.size, s) }
      try redraw(shape: g); try refitGroups([up], s) } }
  private func shapes(_ nodes: [Node], _ least: Int) throws -> [Node] {
    let l = tops(nodes); for n in l { if let o = obstacle(n) { throw o }; if n.parent == nil { throw Refusal.instance }; if ["SECTION", "SYMBOL", "CANVAS"].contains(n.p.type ?? "") || !family(n.index).allSatisfy({ kind($0) != "SYMBOL" }) { throw Refusal(message: "Sections and main components can't be combined") } }
    // "You can't apply boolean operations to container elements like sections or frames": https://help.figma.com/hc/en-us/articles/31130266267287
    if least > 1, l.contains(where: { $0.p.type == "FRAME" && !$0.isGroup }) { throw Refusal(message: "Frames can't be combined. Select shapes or groups") }
    guard l.count >= least else { throw Refusal(message: least > 1 ? "Select two or more layers to combine" : "Select a layer first") }; return l }
  static let dress = ["fillPaints", "styleIdForFill", "strokePaints", "styleIdForStrokeFill", "strokeWeight", "strokeAlign", "strokeJoin", "strokeCap", "miterLimit", "dashPattern", "effects", "dynamicStrokeSettings", "strokeBrushGuid", "strokeSeed", "scatterStrokeSettings", "stretchStrokeSettings", "variableWidthPoints", "pathTrim", "styleIdForEffect", "opacity", "blendMode"]
  static let seats = ["horizontalConstraint", "verticalConstraint", "stackPositioning", "stackChildAlignSelf", "stackChildPrimaryGrow", "locked", "lockMode", "exportSettings", "mask", "maskIsOutline", "maskType"]
  /// A new record that looks like another layer but is of some other kind.
  func record(_ type: String, _ name: String, like n: Node, _ keys: [String], in p: Node, above: Node?, _ more: [String: Data?], _ s: Step) throws -> Node {
    let home = holder(p), key = newOrders(in: p, above: above, 1)[0], id = fresh(), t = try typeID(type); var nm = Writer(); nm.string(name)
    var ch: [String: Data?] = ["guid": encoded(guid: id), "phase": Data([0]), "parentIndex": parentField(home, key), "type": encoded(t), "name": nm.d, "visible": Data([1]), "opacity": encoded(1 as CGFloat), "strokeWeight": encoded(1 as CGFloat), "strokeAlign": encoded(1), "strokeJoin": encoded(0)]
    let f = try fields("NodeChange", doc.bytes(n.index)); for k in keys { if let v = f[k] { ch[k] = v } }
    return try include([insert(try rewrite("NodeChange", Data([0]), ch.merging(more) { $1 }), Head(guid: id, parent: home, order: key, type: t, name: name), s)], in: p, s)[0] }

  /// Joins layers into one shape. They stay inside it and can still be changed.
  public func combine(_ nodes: [Node], _ how: Combine) throws -> (Step, Node) {
    if nodes.count == 1, let n = nodes.first, n.isCombined { return (try change([(n, [.shape(.combine(how))])]), n) }
    let l = try shapes(nodes, 2), p = l.last!.parent!; if let o = obstacle(into: p) { throw o }; var made: Node!
    let s = try step { s in try fitted(p, s) {
      // Subtracting shows the look of the lowest layer, everything else that of the highest.
      let r = l.reduce(CGRect.null) { $0.union(CGRect(origin: .zero, size: $1.p.size ?? .zero).applying($1.toPage.concatenating(p.toPage.inverted()))) }, like = how == .subtract ? l[0] : l.last!
      made = try record("BOOLEAN_OPERATION", how.title, like: like, Self.dress, in: p, above: l.last, ["booleanOperation": encoded(how.rawValue), "size": encoded(r.width, r.height), "transform": matrix(CGAffineTransform(translationX: r.minX, y: r.minY))].merging(widthsCopied(like, onto: nil)) { $1 }, s)
      note(list: made, s); let old = l.compactMap(\.parent); try put(l, in: made, at: 0, s); try refitGroups(old, s); try recombine(around: [made], s) } }
    return (s, made) }
  /// Turns layers into one vector. What was combined stays as it looks, but can't be taken apart any more.
  public func flatten(_ nodes: [Node]) throws -> (Step, Node) { try flatten(nodes, upright: true) }
  /// `upright`: one turned layer loses its turn. Without it the layer stays as it is, for tools that go on with its points.
  func flatten(_ nodes: [Node], upright: Bool) throws -> (Step, Node) {
    let l = try shapes(nodes, 1), top = l.last!, p = top.parent!; if let o = obstacle(into: p) { throw o }; var made: Node!
    let turn = top.p.transform ?? .identity, turned = abs(turn.a - 1) + abs(turn.b) + abs(turn.c) + abs(turn.d - 1) > 1e-6; if l.count == 1, top.p.type == "VECTOR", !turned || !upright { throw Refusal(message: "This is a single vector already") }; if l.contains(where: isRough) { throw Refusal.rough }
    // Layers with other fills than the one on top keep theirs, for their regions: https://help.figma.com/hc/en-us/articles/32588834922391
    let parts = try l.flatMap { n -> [FilledPart] in let own = try filledParts(n, n.toPage); return own.count > 1 && own.allSatisfy { $0.fill.looks(like: own[0].fill) } ? [FilledPart(shape: try points(of: n), toPage: n.toPage, size: own[0].size, fill: own[0].fill)] : own }
    let s = try step { s in try fitted(p, s) {
      // The turn goes into the points, so that the box fits the shape: https://help.figma.com/hc/en-us/articles/360040450133. A picture would turn back, so it keeps the turn.
      let stays = l.count == 1 && (!turned || !upright || (top.p.fills ?? []).contains { $0.visible && $0.pictured }), base = stays ? turn : .identity, down = (stays ? top.toPage : p.toPage).inverted(); var all = try points(of: top); all.net = Network(); all.table = []
      let like = top.hasChildren && !top.isCombined || top.p.type == "INSTANCE" ? Self.first(top) ?? top : top; if like !== top { all.look = try points(of: like).look }
      let main = try fillData(merged(like)); var own: [(id: UInt32, fill: FillData, part: Int)] = []
      for (k, part) in parts.enumerated() { var q = part.shape; let shift = UInt32(all.table.map(\.id).max() ?? 0)
        q.net.transform(part.toPage.concatenating(down))
        if parts.count > 1 { let own = q.look.radius != all.look.radius || q.look.cap != all.look.cap; if own { try restyle(&q, Array(q.net.points.indices), radius: q.look.radius, cap: q.look.cap) } }
        for i in q.net.points.indices where q.net.points[i].style > 0 { q.net.points[i].style += shift }; for i in q.net.pieces.indices where q.net.pieces[i].style > 0 { q.net.pieces[i].style += shift }; for i in q.net.areas.indices where q.net.areas[i].style > 0 { q.net.areas[i].style += shift }
        all.table += try q.table.map { ($0.id + shift, try rewrite("NodeChange", $0.data, ["styleID": encoded(Int($0.id + shift))])) }
        // Regions that had a fill of their own before have it still. A layer without a fill has nothing but its lines here.
        for (id, d) in q.table { let f = try fields("NodeChange", d); if f["fillPaints"] != nil { own.append((id + shift, try fillData(f), k)) } }
        if !part.fill.looks(like: main) { if !part.fill.shows { q.net.areas.removeAll { $0.style == 0 } } else {
          let id = (all.table.map(\.id).max() ?? 0) + 1; all.table.append((id, try rewrite("NodeChange", Data([0]), ["styleID": encoded(Int(id)), "styleIdForFill": try part.fill.style ?? nobody(), "fillPaints": part.fill.paints]))); own.append((id, part.fill, k)); for i in q.net.areas.indices where q.net.areas[i].style == 0 { q.net.areas[i].style = id } } }
        all.net.add(q.net) }
      guard !all.net.pieces.isEmpty else { throw Refusal(message: "There is nothing to flatten here") }
      // Gradients are measured by the box of the layer, which is another one now.
      var q = Settled(all), fill = main.paints; let box = CGRect(origin: q.origin, size: q.shape.unit), up = down.inverted(); func way(_ k: Int) -> CGAffineTransform { Self.way(from: box, up.concatenating(parts[k].toPage.inverted()), to: parts[k].size) }
      for o in own where o.fill.style == nil && o.fill.shown.contains(where: \.isGradient) { if let i = all.table.firstIndex(where: { $0.id == o.id }) { all.table[i].data = try rewrite("NodeChange", all.table[i].data, ["fillPaints": moved(o.fill.paints, way(o.part))]) } }
      if main.style == nil, main.shown.contains(where: \.isGradient), let k = parts.lastIndex(where: { $0.fill.looks(like: main) }) { fill = try moved(fill, way(k)) }
      if own.contains(where: { $0.fill.shown.contains(where: \.isGradient) }) { q = Settled(all) }
      let more = try pointFields(q, base).merging(["cornerRadius": all.look.radius > 0 ? encoded(all.look.radius) : nil, "strokeWeight": encoded(all.look.weight), "fillPaints": fill, "styleIdForFill": main.style]) { $1 }.merging(widthsCopied(like, onto: q.shape)) { $1 }
      made = try record("VECTOR", l.count == 1 ? top.p.name ?? "Vector" : "Vector", like: like, Self.dress + (l.count == 1 ? Self.seats : []), in: p, above: top, more, s); setRegions(made, q.shape); try redraw(shape: made, q.drawing)
      let old = l.compactMap(\.parent); try drop(l, s); try refitGroups(old, s); try recombine(around: old, s) } }
    return (s, made) }
  /// The first thing in a group that has a look of its own.
  static func first(_ n: Node) -> Node? { for k in n.children where k.p.visible != false { if !k.hasChildren || k.isCombined { if !(k.p.fills ?? []).isEmpty || !(k.p.strokes ?? []).isEmpty { return k } } else if let f = first(k) { return f } }; return nil }
  /// Turns borders into shapes that are filled the way the borders were, and a text into its letters. A layer that is filled too stays below, without its border.
  public func outlineStroke(_ nodes: [Node]) throws -> (Step, [Node]) {
    let l = try shapes(nodes, 1).filter { $0.isWords || bordered($0) != nil }; guard !l.isEmpty else { throw Refusal(message: "Select a layer with a border") }; if l.contains(where: isRough) { throw Refusal.rough }; var out: [Node] = []
    let s = try step { s in for n in l { let p = n.parent!; try fitted(p, s) {
      if n.isWords { out.append(try letterShapes(n, s)); return }
      let stays = n.p.allFills.contains { $0.visible } && n.p.fillGeo?.isEmpty != true && n.p.type != "LINE" || n.hasChildren
      var q = Shape(); q.net = Network(bordered(n)!.normalized(using: .winding)); guard !q.net.areas.isEmpty else { return }; q.net.areas[0].evenOdd = false; let r = Settled(q), f = try fields("NodeChange", doc.bytes(n.index))
      let made = try record("VECTOR", n.p.name ?? "Vector", like: n, ["opacity", "blendMode"] + (stays ? [] : Self.seats), in: p, above: n, pointFields(r, n.p.transform ?? .identity).merging(["fillPaints": f["strokePaints"], "styleIdForFill": f["styleIdForStrokeFill"]]) { $1 }, s); try redraw(shape: made, r.drawing); out.append(made)
      if stays { note(n, s); try patch(n.index, ["strokePaints": nil, "styleIdForStrokeFill": nil, "strokeGeometry": nil]); let z = n.p; n.p = try layer(n.index).p; n.p.size = z.size } else { try drop([n], s) }
      try recombine(around: [p], s) } } }
    return (s, out) }
  /// The lowest of several layers hides what lies outside it. They go in a group of their own, so that nothing else is hidden.
  public func useAsMask(_ nodes: [Node]) throws -> (Step, Node) {
    let l = tops(nodes); guard let low = l.first else { throw Refusal(message: "Select a layer first") }
    if l.count == 1 { return (try change([(low, [.shape(.mask(low.p.mask != true))])]), low) }; var made: Node!
    let s = try recorded { made = try group(l, frame: false).1; let low = made.children.first!; _ = try change([(low, [.shape(.mask(true))])]); if let m = made { try edit(m, .rename("Mask group")) } }
    return (s, made) }

  // MARK: New shapes
  /// Draws a star or a polygon.
  public func create(_ star: Bool, in parent: Node, frame f: CGRect, count: Int? = nil) throws -> Node {
    let n = try create(star ? "STAR" : "REGULAR_POLYGON", name: star ? "Star" : "Polygon", in: parent, frame: f)
    try patch(n.index, ["count": encoded(count ?? (star ? 5 : 3)), "starInnerScale": star ? encoded(0.382 as CGFloat) : nil, "vectorOperationVersion": nil]); try redraw(shape: n); return n }
  /// A new vector. The points are in the coordinates of `parent`.
  public func create(_ q: Settled, in parent: Node, filled: Bool = false, pen: PenLook = PenLook(1)) throws -> Node { let s = q.shape, c = pen.color ?? [0, 0, 0, 1]
    let n = try create("VECTOR", name: "Vector", in: parent, frame: CGRect(x: 0, y: 0, width: 1, height: 1)), f = try fields("NodeChange", doc.bytes(n.index)), color = try looseFill(of: pen, ink: c).data
    try patch(n.index, ["strokePaints": encoded(list: [color]), "strokeWeight": encoded(pen.weight), "strokeAlign": encoded(0), "strokeCap": s.look.cap == 0 ? nil : encoded(s.look.cap), "strokeJoin": encoded(s.look.join), "fillPaints": filled ? f["fillPaints"] : nil]); n.p = try load(n.index)
    try edit(n, .shape(.points(q))); return n }
  /// Gives a layer new points. A box, an ellipse or a star becomes a vector in the same place, which is then the one to go on with.
  public func setPoints(_ n: Node, _ q: Settled) throws -> (Step, Node) {
    if n.p.type == "VECTOR" { return (try change([(n, [.shape(.points(q))])]), n) }; try offPath(n)
    // The vector sits close around what shows, which for a star is not where the star's own box begins.
    let o = Settled(try points(of: n)).origin; var x = q; if o != .zero { var m = q.shape; m.net.transform(CGAffineTransform(translationX: q.origin.x - o.x, y: q.origin.y - o.y)); x = Settled(m) }
    var made: Node!; let s = try recorded { made = try flatten([n], upright: false).1; _ = try change([(made, [.shape(.points(x))])]) }; return (s, made) }
}
