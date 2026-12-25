import Foundation
import CoreGraphics

public enum LineChange { case caps(start: Int?, end: Int?), dash([CGFloat]), dashCap(Int), ends(CGPoint, CGPoint) }
/// How a line ends. The numbers are the format's own.
public enum LineCap: Int, CaseIterable { case none = 0, round = 1, square = 2, arrow = 3, triangle = 4, reverse = 6, circle = 14, diamond = 5
  public var title: String { switch self { case .none: "None"; case .round: "Round"; case .square: "Square"; case .arrow: "Line arrow"; case .triangle: "Triangle arrow"; case .reverse: "Reverse triangle"; case .circle: "Circle arrow"; case .diamond: "Diamond arrow" } }
}

extension FigDocument {
  /// The contents of an outline or a vector network, without its length.
  public func outlineBytes(_ i: Int) -> Data? {
    guard let d = blobRecord(i) else { return nil }
    return d.withUnsafeBytes { raw in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: raw.count); guard (try? r.varuint()) != nil else { return nil }; return Data(bytes: r.base + r.pos, count: r.count - r.pos) } }
}

/// Lines. A line is a layer of no height: its width is its length, its transform puts it in place, and what is painted is an outline kept with it.
extension Scene {
  private func f(_ v: CGFloat...) -> Data { var w = Writer(); for x in v { w.float(x) }; return w.d }
  private func u(_ v: Int) -> Data { var w = Writer(); w.uint(v); return w.d }

  /// Draws a line from one point of `parent` to another.
  public func createLine(in parent: Node, from a: CGPoint, to b: CGPoint, start: LineCap = .none, end: LineCap = .none) throws -> Node {
    let color = try rewrite("Paint", Data([0]), ["type": u(0), "color": f(0, 0, 0, 1), "opacity": f(1), "visible": Data([1]), "blendMode": u(1)])
    let n = try create("LINE", name: end == .arrow || start == .arrow ? "Arrow" : "Line", in: parent, frame: CGRect(origin: a, size: CGSize(width: 1, height: 0)))
    try patch(n.index, ["fillPaints": nil as Data?, "strokePaints": u(1) + color, "strokeAlign": u(0), "strokeWeight": f(1)]); n.p = try load(n.index)
    try change(n, .ends(a, b)); if start != .none || end != .none { try change(n, .caps(start: start.rawValue, end: end.rawValue)) }
    return n
  }
  /// The ends of a line in its parent.
  public static func ends(_ n: Node) -> (CGPoint, CGPoint) { let t = n.p.transform ?? .identity; return (CGPoint.zero.applying(t), CGPoint(x: n.p.size?.width ?? 0, y: 0).applying(t)) }
  /// What each end looks like. Different ends are kept as styles of the two points of the line, equal ones on the layer.
  public func caps(_ i: Int) -> (start: Int, end: Int) {
    let all = (try? load(i)).flatMap(\.strokeCap).map(Int.init) ?? 0
    guard let have = try? parts("NodeChange", doc.bytes(i)), let v = have.first(where: { $0.name == "vectorData" })?.value, let q = try? parts("VectorData", v), let table = q.first(where: { $0.name == "styleOverrideTable" })?.value,
      let raw = q.first(where: { $0.name == "vectorNetworkBlob" })?.value, let net = network(raw), net.vertices.count == 2, let styles = try? capStyles(table) else { return (all, all) }
    let l = net.vertices.sorted { $0.x < $1.x }; return (styles[l[0].style] ?? all, styles[l[1].style] ?? all)
  }
  private func capStyles(_ d: Data) throws -> [Int: Int] {
    let t = doc.schema.index["NodeChange"]!
    return try d.withUnsafeBytes { raw in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: raw.count), out: [Int: Int] = [:]
      for _ in 0..<(try r.varuint()) { var id = 0, cap: Int?
        while true { let k = try r.varuint(); if k == 0 { break }; let g = try doc.schema.field(t, k); if g.name == "styleID" { id = try r.varuint() } else if g.name == "strokeCap" { cap = try r.varuint() } else { try doc.schema.skip(g, &r) } }
        if let cap { out[id] = cap } }
      return out } }
  private func network(_ field: Data) -> (vertices: [(style: Int, x: Float)], Void)? {
    let n = field.withUnsafeBytes { raw -> Int in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: raw.count); return (try? r.varuint()) ?? -1 }
    guard let d = doc.outlineBytes(n), d.count >= 12 else { return nil }
    return d.withUnsafeBytes { raw in
      let count = Int(raw.loadUnaligned(fromByteOffset: 0, as: UInt32.self)); guard count > 0, count < 1000, d.count >= 12 + count * 12 else { return nil }
      return ((0..<count).map { (Int(raw.loadUnaligned(fromByteOffset: 12 + $0 * 12, as: UInt32.self)), raw.loadUnaligned(fromByteOffset: 16 + $0 * 12, as: Float.self)) }, ()) } }

  func change(_ n: Node, _ c: LineChange) throws {
    guard n.p.type == "LINE" else { throw Refusal(message: "Only lines have ends") }
    switch c {
    case .dash(let d): try patch(n.index, ["dashPattern": d.isEmpty ? nil as Data? : u(d.count) + d.reduce(into: Data()) { $0.append(f($1)) }]); n.p.dash = d.isEmpty ? nil : d
    case .dashCap(let v): try ends(n, caps(n.index), v)
    case .ends(let a, let b):
      let l = max(hypot(b.x - a.x, b.y - a.y), 0.01), k = CGPoint(x: (b.x - a.x) / l, y: (b.y - a.y) / l), flip: CGFloat = (n.p.transform.map { $0.a * $0.d - $0.b * $0.c } ?? 1) < 0 ? -1 : 1
      let t = CGAffineTransform(a: k.x, b: k.y, c: -k.y * flip, d: k.x * flip, tx: a.x, ty: a.y)
      try patch(n.index, ["transform": matrix(t), "size": f(l, 0)]); n.p.transform = t; n.p.size = CGSize(width: l, height: 0)
    case .caps(let s, let e): let was = caps(n.index), a = s ?? was.start, b = e ?? was.end; try ends(n, (a, b), n.p.isDashed ? n.p.dashCap : a == b ? a : 0) }
    try redraw(line: n)
  }
  /// `cap` stays on the layer and is what each dash ends in. Ends that differ from it are kept with the two points.
  private func ends(_ n: Node, _ e: (start: Int, end: Int), _ cap: Int) throws {
    let a = e.start, b = e.end; var ch: [String: Data?] = ["strokeCap": u(cap), "vectorData": nil]
    if a != cap || b != cap { ch["vectorData"] = .some(try rewrite("VectorData", Data([0]), ["vectorNetworkBlob": u(try twoPoints(n)), "normalizedSize": f(n.p.size?.width ?? 1, 0), "styleOverrideTable": u(2) + rewrite("NodeChange", Data([0]), ["styleID": u(1), "strokeCap": u(a)]) + rewrite("NodeChange", Data([0]), ["styleID": u(2), "strokeCap": u(b)])])) }
    try patch(n.index, ch); n.p.strokeCap = UInt8(cap) }
  /// A network of two points with a straight line between them, each point with a style of its own.
  private func twoPoints(_ n: Node) throws -> Int {
    let w = n.p.size?.width ?? 1, y = -(n.p.strokeWeight ?? 1) / 2
    var d = Data(); func i(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }; func g(_ v: CGFloat) { i(Float(v).bitPattern) }
    i(2); i(1); i(0); i(1); g(0); g(y); i(2); g(w); g(y); i(0); i(0); g(0); g(0); i(1); g(0); g(0); return shared(u(d.count) + d)
  }
  /// The same bytes are added to the file only once, however often a line changes back and forth.
  private func shared(_ d: Data) -> Int { if let n = lineBlobs[d], doc.blobRecord(n) == d { return n }; let n = (making ?? recorder).map { addBlob(d, $0) } ?? doc.addBlob(record: d); lineBlobs[d] = n; return n }

  /// Writes the outline that belongs to the line as it is now.
  func redraw(line n: Node) throws {
    let w = n.p.strokeWeight ?? 1, c = caps(n.index); guard w > 0 else { try patch(n.index, ["strokeGeometry": nil as Data?]); n.p.strokeGeo = nil; return }
    let p = Self.outline(length: n.p.size?.width ?? 0, weight: w, start: c.start, end: c.end, dash: n.p.dash ?? [], cap: n.p.dashCap, rough(n)), k = shared(Self.record(p, 1))
    // Points kept for ends of their own move with the line.
    if c.start != Int(n.p.strokeCap ?? 0) || c.end != Int(n.p.strokeCap ?? 0), let v = try parts("NodeChange", doc.bytes(n.index)).first(where: { $0.name == "vectorData" })?.value {
      try patch(n.index, ["vectorData": rewrite("VectorData", Data([0]), ["vectorNetworkBlob": u(twoPoints(n)), "normalizedSize": f(n.p.size?.width ?? 1, 0), "styleOverrideTable": parts("VectorData", v).first { $0.name == "styleOverrideTable" }?.value])]) }
    try patch(n.index, ["strokeGeometry": u(1) + rewrite("Path", Data([0]), ["windingRule": u(0), "commandsBlob": u(k), "styleID": u(0)])]); var g = PathRef(); g.blob = k; n.p.strokeGeo = [g]; n.p.geoScale = nil
  }
  /// The outline Tern would give a line, to compare with the one it has.
  public static func lineOutline(_ n: Node, _ s: Scene) -> CGPath { let c = s.caps(n.index); return outline(length: n.p.size?.width ?? 0, weight: n.p.strokeWeight ?? 1, start: c.start, end: c.end, dash: n.p.dash ?? [], cap: n.p.dashCap) }
  /// The painted shape of a line that runs along x from 0. Arrow heads are close to those of other apps, not the same.
  static func outline(length l: CGFloat, weight w: CGFloat, start: Int, end: Int, dash: [CGFloat], cap dashCap: Int = 0, _ rough: Rough? = nil) -> CGPath {
    let a = LineCap(rawValue: start) ?? .none, b = LineCap(rawValue: end) ?? .none
    // A filled head covers the end of the line, so the line stops inside it.
    func short(_ c: LineCap) -> CGFloat { c == .triangle ? min(w * 2, l / 2) : c == .round ? min(w / 2, l / 2) : 0 }
    let line = CGMutablePath(), x0 = short(a), x1 = l - short(b); line.move(to: CGPoint(x: x0, y: 0)); line.addLine(to: CGPoint(x: x1, y: 0))
    let on = dash.contains { $0 > 0 } ? dash.count % 2 == 1 ? dash + dash : dash : []
    if let rough, rough.counts { let s = CGMutablePath(); s.move(to: .zero); s.addLine(to: CGPoint(x: l, y: 0)); let same = start == end && start < 3; var up = CGAffineTransform(translationX: 0, y: -w / 2)
      let body = rough.outline(s, w, cap: same ? start == 1 ? .round : start == 2 ? .square : .butt : .butt, join: .miter, miter: 4) { on.isEmpty ? $0 : $0.copy(dashingWithPhase: 0, lengths: on) }, way = CGPoint(x: 1, y: 0)
      let ends = same ? [] : rough.isTrimmed ? rough.heads(s, start, end, w) : [head(start, at: .zero, toward: CGPoint(x: -1, y: 0), w), head(end, at: CGPoint(x: l, y: 0), toward: way, w)].compactMap { $0 }
      let whole = ends.reduce(body) { $0.union($1, using: .winding) }; return whole.copy(using: &up) ?? whole }
    let all = CGMutablePath()
    if on.isEmpty { all.addPath(line.copy(strokingWithWidth: w, lineCap: .butt, lineJoin: .miter, miterLimit: 4)) } else {
      var bits: [(CGFloat, CGFloat)] = []; Network.dashed(line, on).applyWithBlock { e in if e.pointee.type == .moveToPoint { bits.append((e.pointee.points[0].x, e.pointee.points[0].x)) } else if e.pointee.type == .addLineToPoint, !bits.isEmpty { bits[bits.count - 1].1 = e.pointee.points[0].x } }
      for (i, q) in bits.enumerated() { all.addRect(CGRect(x: q.0, y: -w / 2, width: q.1 - q.0, height: w))
        if i > 0, let h = Scene.head(dashCap, at: CGPoint(x: q.0, y: 0), toward: CGPoint(x: -1, y: 0), w) { all.addPath(h) }
        if i < bits.count - 1, let h = Scene.head(dashCap, at: CGPoint(x: q.1, y: 0), toward: CGPoint(x: 1, y: 0), w) { all.addPath(h) } } }
    func cap(_ c: LineCap, _ x: CGFloat, _ way: CGFloat) -> CGPath? {
      let p = CGMutablePath(); func at(_ u: CGFloat, _ v: CGFloat) -> CGPoint { CGPoint(x: x + u * w * way, y: v * w) }
      switch c {
      case .none: return nil
      // Round and square ends stay within the length of the line, as these files have them.
      case .round: let r = min(w / 2, l / 2); p.addEllipse(in: CGRect(x: x - way * r - w / 2, y: -w / 2, width: w, height: w))
      case .square: return nil
      case .arrow: p.move(to: at(-3.5, -3.5)); p.addLine(to: at(0, 0)); p.addLine(to: at(-3.5, 3.5)); return p.copy(strokingWithWidth: w, lineCap: .butt, lineJoin: .miter, miterLimit: 4)
      case .triangle: p.addLines(between: [at(0, 0), at(-5, -2.9), at(-5, 2.9)]); p.closeSubpath()
      case .reverse: p.addLines(between: [at(-5, 0), at(0, -2.9), at(0, 2.9)]); p.closeSubpath()
      case .circle: p.addEllipse(in: CGRect(x: x - w * 2, y: -w * 2, width: w * 4, height: w * 4))
      case .diamond: p.addLines(between: [at(2.5, 0), at(0, -2.5), at(-2.5, 0), at(0, 2.5)]); p.closeSubpath() }
      return p }
    let heads = [cap(a, 0, -1), cap(b, l, 1)].compactMap { $0 }; var up = CGAffineTransform(translationX: 0, y: -w / 2)
    // These files keep a line on the upper side of its own axis, whatever its width.
    let whole = heads.reduce(all as CGPath) { $0.union($1, using: .winding) }; return whole.copy(using: &up) ?? whole
  }
}
extension Painter { public func storedOutline(_ n: Node) -> CGPath? { n.p.strokeGeo?.first.flatMap { path(n, $0) } }
  /// The border as the file keeps it, and as it would be drawn anew.
  public func borders(_ n: Node) -> (stored: CGPath, own: CGPath)? {
    guard let g = n.p.strokeGeo, !g.isEmpty, let own = n.p.type == "LINE" ? Scene.lineOutline(n, scene) : n.isShape ? (try? scene.points(of: n)).flatMap({ Drawing($0, n.p.size ?? .zero).stroke }) : border(n)?.path else { return nil }; return (scene.outlines(g, n.p.geoScale ?? 1), own) } }
