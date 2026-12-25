import Foundation
import CoreGraphics

/// What can be changed about a line's look, see Rough. nil takes the look away.
public enum RoughChange { case drawn((frequency: CGFloat, wiggle: CGFloat, smoothen: CGFloat)?), widths([Rough.Stop]?), trim(CGFloat, CGFloat), brush(GUID?), scatter(Rough.Scatter), backward(Bool), again }

extension Reader {
  /// A number of up to 64 bits.
  mutating func long() throws -> UInt64 {
    var r: UInt64 = 0; for i in 0..<9 { let b = UInt64(try byte()); if i == 8 { return r | b << 56 }; r |= (b & 127) << UInt64(7 * i); if b & 128 == 0 { break } }; return r }
}
extension Writer {
  mutating func long(_ v: UInt64) { var n = v; for i in 0..<9 { if i == 8 { d.append(UInt8(n & 255)); return }; let b = UInt8(n & 127); n >>= 7; d.append(n > 0 ? b | 128 : b); if n == 0 { return } } }
}

extension Scene {
  /// Reads one of the fields that make a line more than a plain one.
  func rough(_ f: F, _ r: inout Reader, _ p: inout PropsData) throws {
    let q = p.rough?.copy() ?? Rough(); var hit = true
    switch f {
    case .dynamicStrokeSettings: var a: CGFloat = 1, b: CGFloat = 0, c: CGFloat = 0
      try each(.DynamicStrokeSettings, &r) { f, r in switch f { case .frequency: a = try r.float(); case .wiggle: b = try r.float(); case .smoothen: c = try r.float(); default: break } }; (q.frequency, q.wiggle, q.smoothen) = (a, b, c)
    case .strokeBrushGuid: let g = try r.guid(); q.brush = g; if g != Rough.none { q.art = brush(g) }
    case .strokeSeed: q.seed = try r.long()
    case .scatterStrokeSettings: q.scatter = try scatter(&r)
    case .stretchStrokeSettings: try each(.StretchStrokeSettings, &r) { f, r in if f == .orientation { q.backward = try r.varuint() == self.backwards } }
    case .variableWidthPoints: q.stops = try r.list { r in var s = Rough.Stop(at: 0, up: 0.5, down: 0.5)
      try self.each(.VariableWidthPoint, &r) { f, r in switch f { case .position: s.at = try r.float(); case .ascent: s.up = try r.float(); case .descent: s.down = try r.float(); default: break } }; return s }
    case .pathTrim: hit = false; try each(.OptionalVector, &r) { f, r in if f == .value { q.trim = try r.point(); hit = true } }
    default: hit = false }
    // A line that shows from start to end says so in some files. That is a plain line.
    if hit, f != .pathTrim || q.isTrimmed || p.rough != nil { p.rough = q } }
  private func scatter(_ r: inout Reader) throws -> Rough.Scatter { var s = Rough.Scatter()
    try each(.ScatterStrokeSettings, &r) { f, r in switch f { case .gap: s.gap = try r.float(); case .wiggle: s.wiggle = try r.float(); case .angularJitter: s.turn = try r.float(); case .rotation: s.rotation = try r.float(); case .sizeJitter: s.sizes = try r.float(); default: break } }; return s }
  /// The number the file uses for a brush that runs from the end to the start.
  private var backwards: Int { doc.schema.index["BrushOrientation"].flatMap { doc.schema.defs[$0].fields.first { ["BACKWARD", "REVERSE"].contains($0.name) }?.id } ?? 1 }
  /// The brush kept in the file under this id.
  func brush(_ g: GUID) -> Rough.Brush? {
    if let b = brushes[g] { return b }; guard let i = byGUID[g], kind(i) == "BRUSH", let f = try? fields("NodeChange", doc.bytes(i)), let d = f["fillGeometry"], let l = try? read(d, { try self.geo(&$0) }), !l.isEmpty else { return nil }
    let b = Rough.Brush(outlines(l), scatters: number(int: f["brushType"]) == 1); brushes[g] = b; return b }
  /// Brushes this file has: their ids, names and kinds.
  public func allBrushes() -> [(id: GUID, name: String, scatters: Bool)] {
    guard let t = try? typeID("BRUSH") else { return [] }
    return heads.indices.filter { heads[$0].type == t && doc.edits[$0]?.isEmpty != true }.sorted { heads[$0].order.utf8.lexicographicallyPrecedes(heads[$1].order.utf8) }.map { i in (heads[i].guid, heads[i].name, (try? fields("NodeChange", doc.bytes(i))).flatMap { number(int: $0["brushType"]) } == 1) } }
  /// How a layer's line looks. nil for a plain one.
  public func rough(_ n: Node) -> Rough? { n.insideInstance ? n.p.rough : rough((try? fields("NodeChange", doc.bytes(n.index))) ?? [:]) }
  func rough(_ f: [String: Data]) -> Rough? {
    let names: [(String, F)] = [("dynamicStrokeSettings", .dynamicStrokeSettings), ("strokeBrushGuid", .strokeBrushGuid), ("strokeSeed", .strokeSeed), ("scatterStrokeSettings", .scatterStrokeSettings), ("stretchStrokeSettings", .stretchStrokeSettings), ("variableWidthPoints", .variableWidthPoints), ("pathTrim", .pathTrim)]
    var p = PropsData(); for (k, t) in names { if let d = f[k] { try? read(d) { try self.rough(t, &$0, &p) } } }; return p.rough }

  static let roughNames = ["dynamicStrokeSettings", "strokeBrushGuid", "strokeSeed", "scatterStrokeSettings", "stretchStrokeSettings", "variableWidthPoints", "pathTrim"]
  /// The fields for a new look of a line.
  func fields(_ n: Node, _ c: RoughChange) throws -> [String: Data?] {
    let now = rough(n) ?? Rough(); func need(_ k: String) throws { guard knows("NodeChange", k) else { throw Refusal(message: "This file is too old for that kind of line") } }
    func seeded(_ ch: [String: Data?]) -> [String: Data?] { guard now.seed == nil else { return ch }; return ch.merging(["strokeSeed": encoded(n.index * 7919 + 13)]) { $1 } }
    switch c {
    case .drawn(let v): try need("dynamicStrokeSettings"); guard let v else { return ["dynamicStrokeSettings": nil] }
      return seeded(["dynamicStrokeSettings": try rewrite("DynamicStrokeSettings", Data([0]), ["frequency": encoded(min(max(v.frequency, 0.01), 20)), "wiggle": encoded(max(v.wiggle, 0)), "smoothen": encoded(min(max(v.smoothen, 0), 1))]), "variableWidthPoints": nil, "strokeBrushGuid": nil, "scatterStrokeSettings": nil, "stretchStrokeSettings": nil])
    case .widths(let l): try need("variableWidthPoints"); guard let l, !l.isEmpty else { return ["variableWidthPoints": nil] }
      if let q = try points(forWidths: n), q.net.forks { throw Refusal(message: "A line that branches keeps one width") }
      let stops: [Data] = try l.sorted { $0.at < $1.at }.map { (t: Rough.Stop) throws -> Data in let at = min(max(t.at, 0), 1), ch: [String: Data?] = ["position": encoded(at), "ascent": encoded(max(t.up, 0)), "descent": encoded(max(t.down, 0)), "segmentId": encoded(0)]; return try rewrite("VariableWidthPoint", Data([0]), ch) }
      return ["variableWidthPoints": encoded(list: stops), "dynamicStrokeSettings": nil, "strokeBrushGuid": nil, "scatterStrokeSettings": nil, "stretchStrokeSettings": nil]
    case .trim(let a, let b): try need("pathTrim"); return ["pathTrim": a <= 0 && b >= 1 ? nil : try rewrite("OptionalVector", Data([0]), ["value": encoded(min(max(a, 0), 1), min(max(b, 0), 1))])]
    case .brush(let g): try need("strokeBrushGuid"); guard let g else { return ["strokeBrushGuid": nil, "scatterStrokeSettings": nil, "stretchStrokeSettings": nil] }
      guard let b = brush(g) else { throw Refusal(message: "That brush isn't in this file") }; var ch: [String: Data?] = ["strokeBrushGuid": encoded(guid: g), "dynamicStrokeSettings": nil, "variableWidthPoints": nil, "scatterStrokeSettings": nil, "stretchStrokeSettings": nil]
      // A brush brings its own way of being laid down.
      if b.scatters { ch["scatterStrokeSettings"] = try byGUID[g].flatMap { try fields("NodeChange", doc.bytes($0))["scatterStrokeSettings"] } ?? encode(Rough.Scatter()) } else { ch["stretchStrokeSettings"] = try rewrite("StretchStrokeSettings", Data([0]), ["orientation": encoded(1 - backwards)]) }; return seeded(ch)
    case .scatter(let s): try need("scatterStrokeSettings"); return ["scatterStrokeSettings": try encode(s)]
    case .backward(let on): try need("stretchStrokeSettings"); return ["stretchStrokeSettings": try rewrite("StretchStrokeSettings", Data([0]), ["orientation": encoded(on ? backwards : 1 - backwards)])]
    case .again: try need("strokeSeed"); return ["strokeSeed": seed()] } }
  private func points(forWidths n: Node) throws -> Shape? { n.p.type == "VECTOR" ? try shape(n.index) : nil }
  private func seed() -> Data { var w = Writer(); w.long(UInt64(UInt32.random(in: 1...UInt32.max))); return w.d }
  private func encode(_ s: Rough.Scatter) throws -> Data { try rewrite("ScatterStrokeSettings", Data([0]), ["gap": encoded(max(s.gap, 0.25)), "wiggle": encoded(max(s.wiggle, 0)), "angularJitter": encoded(min(max(s.turn, -180), 180)), "rotation": encoded(min(max(s.rotation, -180), 180)), "sizeJitter": encoded(min(max(s.sizes, 0), 3))]) }

  /// Simple brushes of our own for files that have none. They are kept in the file the way its own brushes are.
  public static let ownBrushes = ["Pencil", "Marker", "Leaf", "Dots", "Chalk"]
  public func addBrush(_ k: Int, _ s: Step) throws -> GUID {
    guard Self.ownBrushes.indices.contains(k) else { throw Refusal(message: "This file is too old for brushes") }; let name = Self.ownBrushes[k]; if let b = allBrushes().first(where: { $0.name == name }) { return b.id }
    var t: Rough.Scatter?; if k > 2 { t = Rough.Scatter(); t!.gap = k == 3 ? 1.4 : 0.3; t!.turn = k == 3 ? 0 : 180; t!.wiggle = k == 3 ? 0 : 0.08; t!.sizes = k == 3 ? 0 : 0.4 }
    return try addBrush(name, Self.drawBrush(k), scatter: t, s) }
  /// Keeps a brush in the file. Its shape starts at 0, 0. With `scatter` it is repeated along the line, otherwise stretched along it.
  func addBrush(_ name: String, _ p: CGPath, scatter: Rough.Scatter?, _ s: Step) throws -> GUID {
    guard let type = try? typeID("BRUSH"), knows("NodeChange", "brushType") else { throw Refusal(message: "This file is too old for brushes") }
    guard let home = heads.indices.first(where: { kind($0) == "CANVAS" && (try? fields("NodeChange", doc.bytes($0))["internalOnly"]).flatMap { $0 } == Data([1]) }) else { throw Refusal(message: "This file has no place for brushes") }
    let box = p.boundingBoxOfPath, id = fresh(), key = newOrders(inRecord: heads[home].guid, 1)[0], blob = addBlob(Self.record(p, 1), s)
    let black = try rewrite("Paint", Data([0]), ["type": encoded(0), "color": encoded(0, 0, 0, 1), "opacity": encoded(1 as CGFloat), "visible": Data([1]), "blendMode": encoded(1)])
    var ch: [String: Data?] = ["guid": encoded(guid: id), "phase": Data([0]), "parentIndex": parentField(heads[home].guid, key), "type": encoded(type), "name": encoded(text: name), "visible": Data([1]), "opacity": encoded(1 as CGFloat), "size": encoded(box.width, box.height), "transform": matrix(.identity), "strokeWeight": encoded(1 as CGFloat), "fillPaints": encoded(list: [black]),
      "fillGeometry": encoded(list: [try rewrite("Path", Data([0]), ["windingRule": encoded(0), "commandsBlob": encoded(blob), "styleID": encoded(0)])]), "brushType": encoded(scatter == nil ? 0 : 1)]
    let net = Network(p).data, points = addBlob(encoded(net.count) + net, s); ch["vectorData"] = try rewrite("VectorData", Data([0]), ["vectorNetworkBlob": encoded(points), "normalizedSize": encoded(box.width, box.height)])
    if let t = scatter { ch["scatterStrokeSettings"] = try encode(t) }
    let i = insert(try rewrite("NodeChange", Data([0]), ch.filter { knows("NodeChange", $0.key) }), Head(guid: id, parent: heads[home].guid, order: key, type: type, name: name), s); listRecords([i]); return id }
  /// Made from numbers here, not taken from anywhere.
  private static func drawBrush(_ k: Int) -> CGPath {
    let p = CGMutablePath(); var dice = Dice(UInt64(k + 11))
    func strip(_ n: Int, _ half: (CGFloat) -> CGFloat, _ rough: CGFloat) { func edge(_ s: CGFloat) -> [CGPoint] { (0...n).map { i in let t = CGFloat(i) / CGFloat(n); return CGPoint(x: t * 256, y: 8 + s * max(half(t) * (1 + dice.next() * rough), 0)) } }; p.addLines(between: edge(-1) + edge(1).reversed()); p.closeSubpath() }
    switch k {
    case 0: strip(96, { min($0 * 12, (1 - $0) * 8, 1) * 6 }, 0.3)
    case 1: strip(48, { 7 + min($0, 1 - $0) }, 0.06)
    case 2: strip(64, { 8 * sin(.pi * $0) }, 0)
    case 3: p.addEllipse(in: CGRect(x: 0, y: 0, width: 16, height: 16))
    default: for _ in 0..<26 { let a = dice.next() * .pi, r = abs(dice.next()).squareRoot() * 7, s = 0.5 + abs(dice.next()) * 1.4; let c = CGPoint(x: 8 + cos(a) * r, y: 8 + sin(a) * r); p.addLines(between: (0..<5).map { j in let b = CGFloat(j) * 2 * .pi / 5 + a; return CGPoint(x: c.x + cos(b) * s, y: c.y + sin(b) * s * 0.8) }); p.closeSubpath() } }
    let b = p.boundingBoxOfPath; var t = CGAffineTransform(translationX: -b.minX, y: -b.minY); return p.copy(using: &t) ?? p }
  /// Gives lines a brush. One of our own is put in the file first when it isn't there yet.
  public func paint(_ l: [Node], brush: GUID?, own: Int? = nil) throws -> Step { try recorded { let g = try own.map { k -> GUID in var id: GUID = 0; _ = try step { s in id = try addBrush(k, s) }; return id } ?? brush; _ = try change(l.map { ($0, [.shape(.rough(.brush(g)))]) }) } }
}
extension Network {
  /// Whether more than two lines meet anywhere.
  var forks: Bool { var n = [Int: Int](); for p in pieces { n[Int(p.a), default: 0] += 1; n[Int(p.b), default: 0] += 1 }; return n.values.contains { $0 > 2 } }
}
