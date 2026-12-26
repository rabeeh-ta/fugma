import Foundation
import CoreGraphics
import ImageIO
import CoreText

/// What came of a Sketch file.
public struct SketchResult: Sendable {
  public let pages, layers: Int, left: [(kind: SketchLoss, count: Int)]
  /// "3 prototype links, 2 tints and 1 arrowhead", or nil when everything is there.
  public var missing: String? {
    let l = left.map { "\($0.count) \($0.kind.name($0.count))" }; guard let last = l.last else { return nil }
    return l.count == 1 ? last : l.dropLast().joined(separator: ", ") + " and " + last }
}
public enum SketchImport {
  /// Whether a file is one of Sketch's by its name.
  public static func takes(_ u: URL) -> Bool { u.pathExtension.lowercased() == "sketch" }
  /// Makes a new design at `to` from a Sketch file, which stays as it is. Takes a while, so do it away from the main thread. `pause` is told how much is done, from 0 to 1, and stops everything when it answers false.
  public static func convert(_ from: URL, to: URL, _ pause: @escaping (Double) -> Bool = { _ in true }) throws -> SketchResult {
    var last = 0.0; func tell(_ from: Double, _ share: Double) -> (Double) -> Bool { { v in if v >= 0 { last = from + min(v, 1) * share }; return pause(last) } }
    var reader = SketchReader(try SketchParts(Data(contentsOf: from, options: .mappedIfSafe)), tell(0, 0.3)); let d = try reader.read()
    let first = SketchReader.title(d.pages.first?.name ?? ""); try Blank.write(to: to, page: first.isEmpty ? "Page 1" : first)
    let a = try Archive(to); guard let c = try a.view("canvas.fig") else { throw FigError.badHeader }; let s = try Scene(FigDocument(canvas: c))
    do { try SketchBuilder(s, a, d, reader.parts, tell(0.3, 0.6)).build() } catch let e where e is FigError || e is Refusal { throw SketchTrouble.damaged }
    guard pause(0.92) else { throw SketchTrouble.stopped }; try s.export(from: a, to: to); guard pause(1) else { throw SketchTrouble.stopped }
    return SketchResult(pages: max(d.pages.count, 1), layers: d.count, left: SketchLoss.allCases.compactMap { k in d.left[k].map { (k, $0) } }) }
}

/// Writes the layers of a Sketch file in a new design: components first, so that their instances find them, then page by page.
final class SketchBuilder {
  private let s: Scene, a: Archive, d: SketchDesign, parts: SketchParts, pause: (Double) -> Bool, known: Set<String>
  /// A finished component, with the records its layers became.
  private struct Main { let index: Int, size: CGSize, ids: [String: Int], layers: [String: SketchLayer], weight: Int }
  private var mains: [String: Main] = [:], names: [Int: String] = [:]
  /// Instances that are to become different from their component once they are listed, and the layers on the way to them.
  private var posts: [Int: SketchLayer] = [:], ways = Set<Int>()
  private var ids: [String: Int] = [:], photos: [String: Photo?] = [:], fonts: [String: (family: String, style: String)] = [:], step: Step!, ticks = 0

  init(_ s: Scene, _ a: Archive, _ d: SketchDesign, _ p: SketchParts, _ pause: @escaping (Double) -> Bool) {
    self.s = s; self.a = a; self.d = d; parts = p; self.pause = pause; known = Set(s.doc.schema.index["NodeChange"].map { s.doc.schema.defs[$0].fields.map(\.name) } ?? []) }

  /// A layer as it will be written: where it lies in the layer around it, and its size.
  private final class Spot {
    var type: String, name: String, from: SketchLayer?, place: CGAffineTransform, size: CGSize, kids: [Spot] = [], fields: [String: Data?] = [:], base: Data?, post = false, isMask = false
    /// Where the box of a group begins, seen from where its layers are measured.
    var shift = CGPoint.zero
    init(_ t: String, _ v: SketchLayer?, _ p: CGAffineTransform, _ z: CGSize, name: String? = nil) { type = t; from = v; place = p; size = z; self.name = name ?? v?.name ?? "" }
    var box: CGRect { CGRect(origin: .zero, size: size).applying(place) }
  }
  private func tick() throws { ticks += 1; if ticks % 50 == 0, !pause(Double(ticks) / Double(max(d.count, 1))) { throw SketchTrouble.stopped } }

  // MARK: The order of things
  func build() throws {
    let count = d.pages.count; for (i, p) in d.pages.enumerated().dropFirst() { _ = try s.addPage(Self.named(p.name, i), at: s.pages.count) }
    var taken = Set<String>(), away: [SketchLayer] = []
    // Symbols sit on pages. One inside something else goes to the others, and an instance takes its place.
    func hoist(_ l: SketchLayer) { for (i, k) in l.kids.enumerated() { hoist(k); guard k.kind == .main else { continue }
      let c = SketchLayer(); c.kind = .copy; c.id = k.id; c.name = k.name; c.box = k.box; c.turn = k.turn; c.flipX = k.flipX; c.flipY = k.flipY; c.visible = k.visible; c.symbol = k.symbol; c.across = k.across; c.down = k.down; l.kids[i] = c; away.append(k) } }
    func claim(_ l: SketchLayer) { if l.kind == .main, l.symbol.isEmpty || !taken.insert(l.symbol).inserted { l.kind = .frame; l.ground = l.ground ?? [1, 1, 1, 1] } }
    for p in d.pages { for l in p.layers { claim(l); hoist(l) } }; for l in d.foreign where !taken.contains(l.symbol) { hoist(l); away.append(l) }
    away = away.filter { !$0.symbol.isEmpty && taken.insert($0.symbol).inserted }
    // Symbols from libraries come on a page of their own.
    if !away.isEmpty { var at = d.pages.firstIndex { $0.name == "Symbols" } ?? count
      if at == count { if count == 0 { _ = try s.renamePage(s.pages[0], "Symbols") } else { _ = try s.addPage("Symbols", at: s.pages.count) }; d.pages.append(("Symbols", [])); at = d.pages.count - 1 }
      let old = d.pages[at].layers.reduce(CGRect.null) { $0.union($1.box) }; var x: CGFloat = 0, y: CGFloat = 0, tall: CGFloat = 0; let left = old.isNull ? 0 : (old.maxX + 100).rounded(), top = old.isNull ? 0 : old.minY
      for l in away { if x > 0, x + l.box.width > 4000 { x = 0; y += tall + 40; tall = 0 }; l.box.origin = CGPoint(x: left + x, y: top + y); l.turn = 0; l.flipX = false; l.flipY = false; x += (l.box.width + 40).rounded(.up); tall = max(tall, l.box.height.rounded(.up)); d.pages[at].layers.append(l) } }

    let pages = try s.pages.indices.map { try s.page($0) }; var rest: [[(SketchLayer, String)]] = [], all: [String: (layer: SketchLayer, page: Int, key: String)] = [:]
    for (p, page) in d.pages.enumerated() { let l = page.layers, keys = Scene.spread("", nil, l.count); rest.append([]); for (v, key) in Swift.zip(l, keys) { if v.kind == .main { all[v.symbol] = (v, p, key) } else { rest[p].append((v, key)) } } }
    for round in order(all.mapValues(\.layer)) { for (p, page) in pages.enumerated() where p < d.pages.count { let l = round.filter { all[$0]!.page == p }; guard !l.isEmpty else { continue }
      try batch(page) { made in for k in l { let m = all[k]!; ids = [:]; guard let q = try spot(m.layer) else { continue }; let n = made.count; try write([q], home: s.guid(of: page.index), keys: [m.key], &made)
        var own: [String: SketchLayer] = [:]; func note(_ v: SketchLayer) { own[v.id] = v; v.kids.forEach(note) }; note(m.layer); let i = made[n]
        mains[k] = Main(index: i, size: q.size, ids: ids, layers: own, weight: weight(m.layer)); names[i] = k } } } }
    for (p, page) in pages.enumerated() where p < d.pages.count && !rest[p].isEmpty { try batch(page) { made in
      // Layers that a mask hides at the top of a page share the place of the mask.
      let at = Dictionary(rest[p].map { (ObjectIdentifier($0.0), $0.1) }, uniquingKeysWith: { a, _ in a }); for (q, first) in try spots(rest[p].map(\.0), top: true) { try write([q], home: s.guid(of: page.index), keys: [at[ObjectIdentifier(first)]!], &made) } }; s.trim() } }

  static func named(_ s: String, _ i: Int) -> String { let t = SketchReader.title(s).trimmingCharacters(in: .whitespaces); return t.isEmpty ? "Page \(i + 1)" : t }
  /// Writes layers, lists them on their page, and then makes the instances among them different from their components.
  private func batch(_ page: Node, _ f: (inout [Int]) throws -> Void) throws {
    posts = [:]; ways = []; ids = [:]
    _ = try s.recorded(a) { step = s.recorder!; defer { step = nil }; var made: [Int] = []; try f(&made); let tops = try s.include(made, in: page, step); for n in tops { try visit(n) } } }

  /// Symbols in rounds, each of which needs only those before it. Those that need each other come last, and can't have everything they ask for.
  private func order(_ all: [String: SketchLayer]) -> [[String]] {
    var needs: [String: Set<String>] = [:], out: [[String]] = []
    for (k, v) in all { var l = Set<String>(), todo = [v]; while let q = todo.popLast() { todo += q.kids; if q.kind == .copy { l.insert(q.symbol); for c in q.changes { if case .symbol(let x) = c.kind { l.insert(x) } } } }; needs[k] = l.filter { all[$0] != nil } }
    var done = Set<String>(); while done.count < all.count, out.count < 60 { let now = needs.filter { !done.contains($0.key) && $0.value.isSubset(of: done) }.keys.sorted(); if now.isEmpty { break }; out.append(now); done.formUnion(now) }
    for k in all.keys.filter({ !done.contains($0) }).sorted() { out.append([k]) }; return out }
  /// How many layers a symbol has with everything in its instances. A small file can make that number endless.
  private func weight(_ v: SketchLayer) -> Int { var n = 0, todo = [v]; while let q = todo.popLast() { n = min(n + 1 + (q.kind == .copy ? mains[q.symbol]?.weight ?? 0 : 0), 1 << 40); todo += q.kids }; return n }
  private static let heavy = 10_000

  // MARK: Writing
  private func write(_ l: [Spot], home: GUID, keys: [String], from o: CGPoint = .zero, _ made: inout [Int]) throws { _ = try write(l, home, keys, o, &made) }
  private func write(_ l: [Spot], _ home: GUID, _ keys: [String], _ o: CGPoint, _ made: inout [Int]) throws -> Bool {
    let back = CGAffineTransform(translationX: -o.x, y: -o.y), on = Data([1]); var any = false
    for (k, key) in Swift.zip(l, keys) {
      let id = s.fresh(), t = try s.typeID(k.type); var f = k.fields
      f["guid"] = encoded(guid: id); f["phase"] = Data([0]); f["parentIndex"] = s.parentField(home, key); f["type"] = encoded(t); f["name"] = encoded(text: k.name); f["transform"] = s.matrix(Self.neat(k.place.concatenating(back)))
      if f["size"] == nil { f["size"] = encoded(k.size.width, k.size.height) }; f["visible"] = k.from?.visible == false ? Data([0]) : on
      if let v = k.from { f["horizontalConstraint"] = encoded(v.across); f["verticalConstraint"] = encoded(v.down); if v.locked { for (k, d) in s.lock(true) { f[k] = d } }; if !v.exports.isEmpty { f["exportSettings"] = encoded(list: try v.exports.map(s.newRecord)) } }
      let i = s.insert(try s.rewrite("NodeChange", k.base ?? Data([0]), f.filter { known.contains($0.key) }), Scene.Head(guid: id, parent: home, order: key, type: t, name: k.name), step); made.append(i)
      // The look of an instance as a whole counts only as something it has of its own.
      if k.type == "INSTANCE", let l = k.from?.look, l.opacity < 1 || l.blend != 0 || !l.effects.isEmpty { try s.patch(i, k.fields.filter { ["opacity", "blendMode", "effects"].contains($0.key) }) }
      if let v = k.from { if ids[v.id] == nil { ids[v.id] = i }; if k.post { posts[i] = v } }
      var way = k.post; if !k.kids.isEmpty, try write(k.kids, id, Scene.spread("", nil, k.kids.count), k.shift, &made) { way = true }; if way { ways.insert(i); any = true } }
    return any }
  /// Turns by a quarter are written without the dust of the sine.
  private static func neat(_ t: CGAffineTransform) -> CGAffineTransform { func f(_ v: CGFloat) -> CGFloat { abs(v - v.rounded()) < 1e-9 ? v.rounded() + 0 : v }; return CGAffineTransform(a: f(t.a), b: f(t.b), c: f(t.c), d: f(t.d), tx: t.tx, ty: t.ty) }

  // MARK: Layers
  /// From a layer's own box to the layer around it. Angles run against the clock there, about the middle of the box, and a flip comes after the turn.
  static func place(_ v: SketchLayer) -> CGAffineTransform {
    let w = v.box.width / 2, h = v.box.height / 2; if v.turn == 0, !v.flipX, !v.flipY { return CGAffineTransform(translationX: v.box.minX, y: v.box.minY) }
    return neat(CGAffineTransform(translationX: -w, y: -h).concatenating(CGAffineTransform(rotationAngle: -v.turn * .pi / 180)).concatenating(CGAffineTransform(scaleX: v.flipX ? -1 : 1, y: v.flipY ? -1 : 1)).concatenating(CGAffineTransform(translationX: v.box.minX + w, y: v.box.minY + h))) }

  /// Layers next to each other. A mask there reaches up to the next layer that ends it. Here it reaches to the last one, so what it hides goes in a group with it where more follows.
  private func spots(_ l: [SketchLayer], top: Bool = false) throws -> [(Spot, SketchLayer)] {
    var out: [(Spot, SketchLayer)] = [], i = 0
    while i < l.count { let v = l[i]; i += 1
      guard let mode = v.mask, v.kind != .frame, v.kind != .main, v.kind != .slice else { if let q = try spot(v) { out.append((q, v)) }; continue }
      var run: [Spot] = []; let from = i; while i < l.count, !l[i].ends, l[i].mask == nil { i += 1 }; for k in l[from..<i] { if let q = try spot(k) { run.append(q) } }
      guard !run.isEmpty else { if let q = try spot(v) { out.append((q, v)) }; continue }
      // What the outline of a mask is made of is still seen below what it hides.
      var under: Spot?, look = v.look; if mode == 0 { if v.visible, (v.kind != .shape && v.kind != .joined) || !look.fills.isEmpty || !look.borders.isEmpty { under = try spot(v) }; look.borders = []; look.effects = []; look.opacity = 1; look.blend = 0; var p = SketchPaint(); p.color = [0, 0, 0, 1]; look.fills = v.kind == .shape || v.kind == .joined ? [p] : look.fills }
      guard let m = try spot(v, look) else { out += run.map { ($0, v) }; continue }
      m.isMask = true; m.fields["mask"] = Data([1]); m.fields["maskIsOutline"] = Data([mode == 0 ? 1 : 0]); m.fields["maskType"] = encoded(mode == 0 ? 1 : 0); let all = (under.map { [$0] } ?? []) + [m] + run
      if i == l.count, !top { out += all.map { ($0, v) }; continue }
      let g = group(all, .identity, nil, name: "Mask group"); g.fields["horizontalConstraint"] = encoded(v.across); g.fields["verticalConstraint"] = encoded(v.down); out.append((g, v)) }
    return out }
  /// A group is as large as what it holds, whatever the file says. A mask counts for all it hides.
  private func group(_ l: [Spot], _ t: CGAffineTransform, _ v: SketchLayer?, name: String? = nil) -> Spot {
    var r = CGRect.null; for k in l { r = r.union(k.box); if k.isMask { break } }; let q = Spot("FRAME", v, CGAffineTransform(translationX: r.minX, y: r.minY).concatenating(t), r.size, name: name); q.kids = l; q.shift = r.origin
    q.fields = ["frameMaskDisabled": Data([0]), "resizeToFit": Data([1]), "opacity": encoded(1 as CGFloat), "strokeWeight": encoded(1 as CGFloat), "strokeAlign": encoded(1), "strokeJoin": encoded(0)]; return q }

  private func spot(_ v: SketchLayer, _ look: SketchLook? = nil) throws -> Spot? {
    try tick(); let look = look ?? v.look, t = Self.place(v), z = v.box.size
    switch v.kind {
    case .group: let l = try spots(v.kids).map(\.0); guard !l.isEmpty else { d.lose(.combinations); return nil }; let q = group(l, t, v); q.fields.merge(try dress(look, z, z)) { $1 }; return q
    case .frame, .main:
      let q = Spot(v.kind == .main ? "SYMBOL" : "FRAME", v, t, z); q.kids = try spots(v.kids).map(\.0); var l = look; l.fills = v.ground.map { var p = SketchPaint(); p.color = $0; return [p] } ?? []
      q.fields = try dress(l, z, z); if q.fields["fillPaints"] == nil { q.fields["fillPaints"] = encoded(0) }; 
      // What sticks out of an artboard is cut off, but what sticks out of a symbol is seen in its instances.
      q.fields["frameMaskDisabled"] = Data([v.kind == .main ? 1 : 0])
      if !v.grids.isEmpty { var g: [Data] = []; for x in v.grids { try s.turn(&g, .add(x)) }; q.fields["layoutGrids"] = encoded(list: g) }; if !v.guides.isEmpty { q.fields["guides"] = encoded(list: try v.guides.map(s.newRecord)) }
      if v.kind == .main { let n = encoded(text: Scene.name(s.fresh())); q.fields["isSymbolPublishable"] = Data([1]); q.fields["sharedSymbolVersion"] = n; q.fields["userFacingVersion"] = n }
      return q
    case .shape, .joined: guard let q = try shape(v, look, z, .identity) else { d.lose(.combinations); return nil }; q.place = q.place.concatenating(t); return q
    case .picture: let q = Spot("ROUNDED_RECTANGLE", v, t, z); q.fields = try dress(look, z, z); return q
    case .slice: let q = Spot("SLICE", v, t, z); q.fields = ["opacity": encoded(1 as CGFloat)]; return q
    case .words: return try words(v, look, t)
    case .copy:
      var l = look; l.fills = []; l.borders = []; let f = try dress(l, z, z).filter { ["opacity", "blendMode", "effects"].contains($0.key) }
      guard let m = mains[v.symbol] else { d.lose(.symbols); let q = Spot("FRAME", v, t, z); q.fields = f; q.fields["frameMaskDisabled"] = Data([0]); return q }
      let q = Spot("INSTANCE", v, t, z); q.base = try s.copyRecord(of: m.index, named: v.name); q.fields = f; q.fields["mask"] = .some(nil)
      let other = abs(m.size.width - z.width) > 0.005 || abs(m.size.height - z.height) > 0.005, asks = other || !v.changes.isEmpty || abs(v.scale - 1) > 1e-4
      if asks, m.weight > Self.heavy { d.lose(.overrides, v.changes.count + (other ? 1 : 0)) } else if asks { q.post = true; q.fields["size"] = encoded(m.size.width, m.size.height) }
      return q } }

  // MARK: Fills, borders and effects
  /// The look of a layer of size `z`. Gradients are placed in the layer they belong to, of size `box`; `to` leads there from the layer itself.
  private func dress(_ l: SketchLook, _ z: CGSize, _ box: CGSize, _ to: CGAffineTransform = .identity) throws -> [String: Data?] {
    var f: [String: Data?] = ["opacity": encoded(l.opacity), "strokeWeight": encoded(l.borders.isEmpty ? 1 : l.weight), "strokeAlign": encoded(l.borders.isEmpty ? 1 : l.side), "strokeJoin": encoded(l.join)]; if l.blend != 0 { f["blendMode"] = encoded(l.blend) }
    if !l.effects.isEmpty { f["effects"] = encoded(list: try l.effects.map { e in let v: [String: Data?] = ["type": encoded(e.type), "offset": encoded(e.offset.x, e.offset.y), "radius": encoded(e.radius), "visible": Data([1]), "blendMode": encoded(e.blend), "spread": encoded(e.spread), "showShadowBehindNode": Data([0]), "color": encoded(e.color[0], e.color[1], e.color[2], e.color[3])]; return try s.rewrite("Effect", Data([0]), v.filter { s.knows("Effect", $0.key) }) }) }
    let fills = try l.fills.compactMap { try paint($0, z, box, to) }, lines = try l.borders.compactMap { try paint($0, z, box, to) }
    if !fills.isEmpty { f["fillPaints"] = encoded(list: fills) }
    if !lines.isEmpty { f["strokePaints"] = encoded(list: lines); if l.cap != 0 { f["strokeCap"] = encoded(l.cap) }; if l.join == 0, l.miter != 4 { f["miterLimit"] = encoded(l.miter) }; if !l.dash.isEmpty { f["dashPattern"] = encoded(list: l.dash.map { encoded($0) }) } }
    return f }

  private func paint(_ p: SketchPaint, _ z: CGSize, _ box: CGSize, _ to: CGAffineTransform) throws -> Data? {
    var f: [String: Data?] = ["opacity": encoded(p.opacity), "visible": Data([1]), "blendMode": encoded(p.blend == 0 ? 1 : p.blend)], c = p.color
    switch p.kind {
    case .color: break
    case .picture: guard let q = photo(p.picture) else { d.lose(.pictures); return nil }; var mode = p.mode; if mode == 0, z.height > 0, abs(q.size.width / q.size.height / (z.width / z.height) - 1) < 0.01 { mode = 2 }
      f.merge(try s.record(q)) { $1 }; f.merge(["imageScaleMode": encoded(mode), "transform": s.matrix(.identity), "scale": encoded(mode == 3 ? p.tile : 0.5), "rotation": encoded(0)]) { $1 }; return try s.rewrite("Paint", Data([0]), f.filter { $0.value != nil && s.knows("Paint", $0.key) })
    case .line, .round, .swirl:
      func at(_ q: CGPoint) -> CGPoint { CGPoint(x: q.x * box.width, y: q.y * box.height) }; let type = p.kind == .line ? 1 : p.kind == .round ? 2 : 3
      var from = at(p.from), end = at(p.to), k: CGFloat = p.kind == .round && p.ratio > 0 ? p.ratio : 1; if p.kind == .swirl { from = at(CGPoint(x: 0.5, y: 0.5)); end = CGPoint(x: from.x + max(box.width, box.height) / 2, y: from.y); k = 1 }
      let side = CGPoint(x: from.x - (end.y - from.y) * k, y: from.y + (end.x - from.x) * k)
      if z.width > 0.001, z.height > 0.001, abs(to.a * to.d - to.b * to.c) > 1e-9 { let back = to.inverted(); func part(_ q: CGPoint) -> CGPoint { let r = q.applying(back); return CGPoint(x: r.x / z.width, y: r.y / z.height) }; var h = GradientLine(Paint()); h.from = part(from); h.to = part(end); h.side = part(side)
        if let t = h.transform(type) { f["type"] = encoded(type); f["transform"] = s.matrix(t); f["stops"] = encoded(list: p.stops.map { encoded($0.0[0], $0.0[1], $0.0[2], $0.0[3], $0.1) }); return try s.rewrite("Paint", Data([0]), f) } }
      // Without any length there is only its last color.
      c = p.stops.last?.0 ?? c }
    f["type"] = encoded(0); f["color"] = encoded(c[0], c[1], c[2], 1); f["opacity"] = encoded(c[3] * p.opacity); return try s.rewrite("Paint", Data([0]), f) }

  /// A picture of the file, made ready once. One that claims to be enormous isn't opened at all.
  private func photo(_ name: String) -> Photo? {
    if let q = photos[name] { return q }; var out: Photo?
    if !name.isEmpty { autoreleasepool { if let b = (try? parts.read(name, most: SketchParts.picture)) ?? nil, let i = CGImageSourceCreateWithData(b as CFData, nil), let p = CGImageSourceCopyPropertiesAtIndex(i, 0, nil) as? [CFString: Any], let w = (p[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue, let h = (p[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue, w * h <= 200e6 { out = try? Photo(b, name: "image") } } }
    if let q = out { s.addImage("images/" + q.hash, q.data, step, a) }; photos[name] = out; return out }

  // MARK: Shapes
  /// The points of one or more outlines, with the rounding of their corners.
  private struct Outline { var net = Network(), radii: [CGFloat] = [], open = false, smooth = false
    mutating func add(_ o: Outline) { net.add(o.net); radii += o.radii; open = open || o.open; smooth = smooth || o.smooth } }

  /// A shape with this look, placed in its own box. `up` leads from there to the box the look belongs to.
  private func shape(_ v: SketchLayer, _ look: SketchLook, _ box: CGSize, _ up: CGAffineTransform) throws -> Spot? {
    let z = v.box.size
    if v.kind == .joined {
      let l = v.kids.filter { $0.visible && ($0.kind == .shape || $0.kind == .joined) }; d.lose(.layers, v.kids.count - v.kids.filter { $0.kind == .shape || $0.kind == .joined }.count); guard let one = l.first else { return nil }
      if l.count == 1 { let t = Self.place(one); var look = look; look.evenOdd = look.evenOdd || one.look.evenOdd; guard let q = try shape(one, look, box, t.concatenating(up)) else { return nil }; q.place = q.place.concatenating(t); q.from = v; q.name = v.name; return q }
      let mixed = l.dropFirst().contains { $0.how >= 0 }, few = Self.points(v) < 20_000; if mixed, !few { d.lose(.combinations) }
      if mixed, few, let q = try fold(v, l, look, box, up) { return q }
      return try vector(v, look, box, up) { close in var o = Outline(); for k in l { if let q = self.outline(k, close) { o.add(q) } }; return o } }
    if let r = Self.corners(v) { let q = Spot("ROUNDED_RECTANGLE", v, .identity, z); q.fields = try dress(look, z, box, up)
      if r.contains(where: { $0 > 0 }) { if Set(r).count == 1 { q.fields["cornerRadius"] = encoded(r[0]) }; for (k, x) in Swift.zip(["TopLeft", "TopRight", "BottomRight", "BottomLeft"], r) { q.fields["rectangle\(k)CornerRadius"] = encoded(x) }; q.fields["rectangleCornerRadiiIndependent"] = Data([Set(r).count == 1 ? 0 : 1]); if v.smooth { q.fields["cornerSmoothing"] = encoded(Self.smooth) } }
      return q }
    if v.oval { let q = Spot("ELLIPSE", v, .identity, z); q.fields = try dress(look, z, box, up); return q }
    return try vector(v, look, box, up) { close in self.outline(v, close, placed: false) ?? Outline() } }
  /// How much smoother Figma's own setting for such corners is.
  static let smooth: CGFloat = 0.6
  private static func points(_ v: SketchLayer) -> Int { v.points.count + v.kids.reduce(0) { $0 + points($1) } }

  /// The four corners of a plain rectangle, from the top left on, or nil for any other shape.
  static func corners(_ v: SketchLayer) -> [CGFloat]? {
    guard v.closed, v.points.count == 4 else { return nil }; var r: [CGFloat?] = [nil, nil, nil, nil]
    for p in v.points { guard p.out == nil, p.into == nil, p.corner == 0 || p.radius == 0, let i = [(0, 0), (1, 0), (1, 1), (0, 1)].firstIndex(where: { abs(p.at.x - $0.0) < 1e-6 && abs(p.at.y - $0.1) < 1e-6 }) else { return nil }; r[i] = p.radius }
    // Points that run crosswise make another shape.
    let l = r.compactMap { $0 }; guard l.count == 4, let a = v.points.first, let c = v.points.dropFirst(2).first, a.at.x != c.at.x, a.at.y != c.at.y else { return nil }; return l }

  /// Corners that are cut or notched instead of rounded, as points of their own. Points are in the layer's units from here on.
  private static func cut(_ v: SketchLayer) -> [SketchPoint] {
    let z = v.box.size; func scaled(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * z.width, y: p.y * z.height) }
    let l = v.points.map { p in var q = p; q.at = scaled(p.at); q.out = p.out.map(scaled); q.into = p.into.map(scaled); return q }; guard l.contains(where: { $0.corner > 0 && $0.radius > 0 }) else { return l }; var out: [SketchPoint] = []
    for (i, p) in l.enumerated() {
      let a = l[(i + l.count - 1) % l.count], b = l[(i + 1) % l.count], da = hypot(a.at.x - p.at.x, a.at.y - p.at.y), db = hypot(b.at.x - p.at.x, b.at.y - p.at.y)
      guard p.corner > 0, p.radius > 0, v.closed || i > 0 && i < l.count - 1, p.out == nil, p.into == nil, a.out == nil, b.into == nil, da > 0, db > 0 else { out.append(p); continue }
      let r = min(p.radius, da / 2, db / 2), x = CGPoint(x: (a.at.x - p.at.x) / da * r, y: (a.at.y - p.at.y) / da * r), y = CGPoint(x: (b.at.x - p.at.x) / db * r, y: (b.at.y - p.at.y) / db * r); var from = SketchPoint(), to = SketchPoint(); from.at = CGPoint(x: p.at.x + x.x, y: p.at.y + x.y); to.at = CGPoint(x: p.at.x + y.x, y: p.at.y + y.y); let k: CGFloat = 0.5523
      switch p.corner { case 1: from.out = CGPoint(x: from.at.x + y.x * k, y: from.at.y + y.y * k); to.into = CGPoint(x: to.at.x + x.x * k, y: to.at.y + x.y * k); out += [from, to]
      case 3: var m = SketchPoint(); m.at = CGPoint(x: from.at.x + y.x, y: from.at.y + y.y); out += [from, m, to]
      default: out += [from, to] } }
    return out }

  /// The points of a shape, in its own box or placed in the one around it. `close` joins the ends of an open one.
  private func outline(_ v: SketchLayer, _ close: Bool, placed: Bool = true) -> Outline? {
    var o = Outline(); let t = placed ? Self.place(v) : .identity
    if v.kind == .joined { guard let p = area(v) else { return nil }; o.net = Network(p); o.net.transform(t); o.radii = Array(repeating: 0, count: o.net.points.count); return o }
    let l = Self.cut(v); guard l.count > 1 else { return nil }; func f(_ p: CGPoint) -> SIMD2<Float> { SIMD2(Float(p.x), Float(p.y)) }
    o.smooth = v.smooth; o.radii = l.map(\.radius); o.net.points = l.map { .init(at: f($0.at)) }; let round = v.closed && (l.count > 2 || l.contains { $0.out != nil || $0.into != nil })
    for i in 0..<(round ? l.count : l.count - 1) { let a = l[i], b = l[(i + 1) % l.count], j = (i + 1) % l.count; o.net.pieces.append(.init(a: i, out: a.out.map { f($0) - f(a.at) } ?? .zero, b: j, into: b.into.map { f($0) - f(b.at) } ?? .zero)) }
    o.open = !round; if o.open, close, l.count > 2 || !(o.net.pieces.first?.isStraight ?? true) { o.net.pieces.append(.init(a: l.count - 1, b: 0)); o.open = false }
    if !o.open { o.net.areas = [.init(loops: [Array(o.net.pieces.indices)])] }; o.net.transform(t); return o }

  /// What a shape covers, in its own box.
  private func area(_ v: SketchLayer) -> CGPath? {
    let l = v.kind == .joined ? v.kids.filter { $0.visible && ($0.kind == .shape || $0.kind == .joined) } : [], odd = v.look.evenOdd
    if v.kind == .joined, l.dropFirst().contains(where: { $0.how >= 0 }) { var out: CGPath?
      for k in l { var t = Self.place(k); guard let p = area(k)?.copy(using: &t) else { continue }; out = out.map { Self.join($0, p, k.how, odd) } ?? p }; return out }
    var o = Outline(); if v.kind == .joined { for k in l { if let q = outline(k, true) { o.add(q) } } } else { o = outline(v, true, placed: false) ?? o }; guard var q = try? made(o, SketchLook(), odd) else { return nil }
    q.unit = CGSize(width: 1, height: 1); let all = CGMutablePath(); for p in Drawing(q, q.unit).fills { all.addPath(p.path) }; return all.normalized(using: odd ? .evenOdd : .winding) }
  /// In the numbers of the file: -1 the same outline, 0 union, 1 subtract, 2 intersect, 3 exclude.
  private static func join(_ a: CGPath, _ b: CGPath, _ how: Int, _ odd: Bool) -> CGPath {
    switch how { case 1: return a.subtracting(b, using: .winding); case 2: return a.intersection(b, using: .winding); case 3: return a.symmetricDifference(b, using: .winding); case -1 where odd: return a.symmetricDifference(b, using: .winding); default: return a.union(b, using: .winding) } }

  /// Outlines as one shape with its line settings and corners.
  private func made(_ o: Outline, _ look: SketchLook, _ odd: Bool) throws -> Shape {
    var q = Shape(); q.net = o.net; let loops = q.net.areas.flatMap(\.loops); if !loops.isEmpty { q.net.areas = [.init(evenOdd: odd, loops: loops)] }
    q.look.weight = look.weight; q.look.align = o.open ? 0 : look.side; q.look.cap = look.cap; q.look.join = look.join; q.look.miter = look.miter; q.look.dash = look.dash; if o.smooth, o.radii.contains(where: { $0 > 0 }) { q.look.smooth = Self.smooth }
    let kinds = Set(o.radii); if kinds.count == 1 { q.look.radius = o.radii[0] } else { for r in kinds.sorted() where r > 0 { try s.restyle(&q, o.radii.indices.filter { o.radii[$0] == r }, radius: r) } }
    return q }
  private func vector(_ v: SketchLayer, _ look: SketchLook, _ box: CGSize, _ up: CGAffineTransform, _ points: (Bool) -> Outline) throws -> Spot? {
    var o = points(false); guard !o.net.pieces.isEmpty else { return nil }
    if o.open, !look.fills.isEmpty {
      // The border of an open line stays open while its fill is closed, which takes two layers here.
      if !look.borders.isEmpty { var a = look, b = look; a.borders = []; a.effects = []; a.opacity = 1; a.blend = 0; b.fills = []; b.effects = []; b.opacity = 1; b.blend = 0
        let whole = points(true); if !whole.open { var l: [Spot] = []; for (o, k) in [(whole, a), (o, b)] { if let q = try vector(v, o, k, box, up) { q.from = nil; l.append(q) } }; let g = group(l, .identity, v); var own = look; own.fills = []; own.borders = []; g.fields.merge(try dress(own, g.size, box)) { $1 }; return g } }
      o = points(true) }
    return try vector(v, o, look, box, up) }
  private func vector(_ v: SketchLayer, _ o: Outline, _ look: SketchLook, _ box: CGSize, _ up: CGAffineTransform) throws -> Spot? {
    let q = Settled(try made(o, look, look.evenOdd)), z = q.shape.unit, spot = Spot("VECTOR", v, q.place(.identity), z); guard z.width.isFinite, z.height.isFinite else { return nil }
    spot.fields = try dress(look, z, box, q.place(.identity).concatenating(up)); if o.open { spot.fields["strokeAlign"] = encoded(0) }; spot.fields["vectorData"] = try s.pointFields(q, .identity)["vectorData"]
    if q.shape.look.radius > 0 { spot.fields["cornerRadius"] = encoded(q.shape.look.radius) }; if q.shape.look.smooth > 0 { spot.fields["cornerSmoothing"] = encoded(q.shape.look.smooth) }
    spot.fields.merge(try geometry(q.drawing, look)) { $1 }; return spot }
  /// The outlines that go with a shape. There is none for what isn't painted.
  private func geometry(_ g: Drawing, _ look: SketchLook) throws -> [String: Data?] {
    func path(_ c: CGPath, _ odd: Bool, _ style: UInt32) throws -> Data { try s.rewrite("Path", Data([0]), ["windingRule": encoded(odd ? 1 : 0), "commandsBlob": encoded(s.keep(Scene.record(c, 1))), "styleID": encoded(Int(style))]) }
    var f: [String: Data?] = [:]; if !look.fills.isEmpty { let l = try g.fills.filter { !$0.path.isEmpty }.map { try path($0.path, $0.evenOdd, $0.style) }; if !l.isEmpty { f["fillGeometry"] = encoded(list: l) } }
    if !look.borders.isEmpty, let l = g.stroke, !l.isEmpty { f["strokeGeometry"] = encoded(list: [try path(l, false, 0)]) }; return f }

  /// Shapes that are taken in one after the other, each in its own way: every change of way makes another combined shape around those before.
  private func fold(_ v: SketchLayer, _ l: [SketchLayer], _ look: SketchLook, _ box: CGSize, _ up: CGAffineTransform) throws -> Spot? {
    var plain = SketchLook(); var gray = SketchPaint(); gray.color = [0.85, 0.85, 0.85, 1]; plain.fills = [gray]; let odd = look.evenOdd
    func item(_ k: SketchLayer) throws -> (Spot, CGPath)? { let t = Self.place(k); var u = t; guard let q = try shape(k, plain, k.box.size, .identity), let p = area(k)?.copy(using: &u) else { return nil }; q.place = q.place.concatenating(t); return (q, p) }
    guard var now = try item(l[0]) else { return nil }; var i = 1
    while i < l.count { let how = l[i].how; var run = [now.0], p = now.1; while i < l.count, l[i].how == how { if let k = try item(l[i]) { run.append(k.0); p = Self.join(p, k.1, how, odd) }; i += 1 }; if run.count == 1 { continue }
      let code = how < 0 ? (odd ? 3 : 0) : [0, 2, 1, 3][how], r = run.reduce(CGRect.null) { $0.union($1.box) }, last = i == l.count, q = Spot("BOOLEAN_OPERATION", last ? v : nil, CGAffineTransform(translationX: r.minX, y: r.minY), r.size, name: last ? v.name : ["Union", "Intersect", "Subtract", "Exclude"][code])
      let mine = last ? look : plain; q.kids = run; q.shift = r.origin; q.fields = try dress(mine, r.size, last ? box : r.size, last ? CGAffineTransform(translationX: r.minX, y: r.minY).concatenating(up) : .identity); q.fields["booleanOperation"] = encoded(code)
      var t = CGAffineTransform(translationX: -r.minX, y: -r.minY); var o = Outline(); o.net = Network(p.copy(using: &t) ?? p); o.radii = Array(repeating: 0, count: o.net.points.count); var w = try made(o, mine, false); w.unit = r.size; q.fields.merge(try geometry(Drawing(w, r.size), mine)) { $1 }; now = (q, p) }
    return now.0.type == "BOOLEAN_OPERATION" ? now.0 : nil }

  // MARK: Words
  /// Family and style of a font that the file knows by one name only. On this Mac the fonts say it themselves; for others the file does, or the name is taken apart.
  func font(_ name: String) -> (family: String, style: String) {
    if let f = fonts[name] { return f }; let f = Fonts.named(name) ?? { () -> (String, String) in
      let l = name.split(separator: "-", maxSplits: 1).map(String.init), tail = l.count > 1 ? l[1] : "Regular"; return (d.families[name] ?? Self.apart(l.first ?? name), Self.style(tail)) }(); fonts[name] = f; return f }
  /// "OpenSans" is "Open Sans", and "SFProText" is "SF Pro Text".
  static func apart(_ s: String) -> String { let l = Array(s); var out = ""; for (i, c) in l.enumerated() { if i > 0, c.isUppercase, l[i - 1].isLowercase || l[i - 1].isUppercase && i + 1 < l.count && l[i + 1].isLowercase { out += " " }; out.append(c) }; return out }
  /// "SemiBoldItalic" is "SemiBold Italic".
  static func style(_ s: String) -> String { for e in ["Italic", "Oblique"] where s.hasSuffix(e) && s.count > e.count && !s.hasSuffix(" " + e) { return String(s.dropLast(e.count)) + " " + e }; return s.isEmpty ? "Regular" : s }

  private func style(_ f: SketchFace) -> TextStyle {
    var t = TextStyle(); (t.family, t.style) = font(f.font); t.size = f.size; t.line = f.line > 0 ? .init(f.line, 1) : tall(t.family, f).map { .init($0, 1) } ?? .init(100, 2); t.spacing = f.spacing != 0 ? .init(f.spacing, 1) : .init(0, 2); t.textCase = f.letters; t.decoration = f.decoration; t.color = f.color ?? [0, 0, 0, 1]; return t }
  /// The Mac gives a few old fonts lines a fifth taller than the fonts ask for, and so Sketch does.
  private func tall(_ family: String, _ f: SketchFace) -> CGFloat? {
    guard ["Helvetica", "Times", "Courier", "Palatino", "Hoefler Text"].contains(family), Fonts.named(f.font) != nil else { return nil }; let c = CTFontCreateWithName(f.font as CFString, f.size, nil); return ((CTFontGetAscent(c) + CTFontGetDescent(c)) * 1.2).rounded() }
  private func model(_ w: SketchWords) throws -> TextModel {
    var m = TextModel(); let first = w.runs[0].face; m.base = style(first); m.alignH = first.align; m.alignV = w.alignV; m.autoSize = w.size; m.replace(0..<0, with: w.text, style: 0); for x in first.axes { try? s.restyle(&m, nil, .axis(x.tag, x.value)) }; if first.gap > 0 { try s.restyle(&m, nil, .paragraphGap(first.gap)) }
    for (r, f) in w.runs.dropFirst() where f != first && r.upperBound <= m.chars.count && !r.isEmpty { try change(&m, r, from: first, to: f) }; return m }
  /// Gives a stretch another look, or with nil the whole text.
  private func change(_ m: inout TextModel, _ r: Range<Int>?, from a: SketchFace?, to b: SketchFace) throws {
    let t = style(b); func set(_ same: Bool, _ c: TextChange) throws { if a == nil || !same { try s.restyle(&m, r, c) } }
    try set(a?.font == b.font, .font(t.family, t.style)); try set(a?.size == b.size, .size(t.size)); if a?.axes ?? [] != b.axes || a?.font != b.font { for x in b.axes { try? s.restyle(&m, r, .axis(x.tag, x.value)) } }
    try set(a?.line == b.line, .line(t.line)); try set(a?.spacing == b.spacing && a?.size == b.size, .spacing(t.spacing)); try set(a?.letters == b.letters, .textCase(t.textCase)); try set(a?.decoration == b.decoration, .decoration(t.decoration)); if b.color != nil { try set(a?.color == b.color, .color(t.color!)) } }

  /// The same text in a font of this Mac, to show it with until its own font is there. nil when nothing is missing.
  private func standing(_ m: TextModel) -> TextModel? {
    guard !m.missingFonts.isEmpty || m.base.missing, let family = ["Inter", "Helvetica Neue", "Helvetica", "Arial"].first(where: { !Fonts.styles($0).isEmpty }) else { return nil }
    func other(_ t: TextStyle) -> TextStyle { guard t.missing else { return t }; var q = t; q.style = Fonts.nearest(family, to: t.style, of: t.family) ?? "Regular"; q.family = family; q.postscript = ""; q.variations = []; return q }
    var q = m; q.base = other(m.base); q.styles = m.styles.mapValues(other); return q }

  private func words(_ v: SketchLayer, _ look: SketchLook, _ t: CGAffineTransform) throws -> Spot? {
    var w = v.words; let z = CGSize(width: max(v.box.width, 1), height: max(v.box.height, 1)); if !look.fills.isEmpty { w.runs = w.runs.map { r in var f = r.face; f.color = nil; return (r.range, f) } }
    var m = try model(w); m.box = z; var size = z, shown = m, l: TextLayout?
    if var q = standing(m) { l = s.laid(q); shown = q; if m.autoSize == 1, let wide = l?.size.width, wide > z.width + 0.5 { size.width = wide } else { q.autoSize = 0; q.box = z; l = s.laid(q); shown = q } } else { l = s.laid(m); if let l { size = l.size } }
    guard let l else { d.lose(.layers); return nil }; let b = m.base, on = Data([1]), dx = (z.width - size.width) * [0, 0.5, 1, 0][min(m.alignH, 3)]
    let q = Spot("TEXT", v, CGAffineTransform(translationX: dx, y: 0).concatenating(t), size); var f = try dress(look, size, z, CGAffineTransform(translationX: dx, y: 0)); if look.borders.isEmpty { f["strokeAlign"] = encoded(2) }
    if f["fillPaints"] == nil, let c = b.color { var p = SketchPaint(); p.color = c; f["fillPaints"] = encoded(list: [try paint(p, size, z, .identity)].compactMap { $0 }) }
    f.merge(["fontName": encoded(text: b.family) + encoded(text: b.style) + encoded(text: ""), "fontSize": encoded(b.size), "lineHeight": encoded(b.line.value) + encoded(b.line.units), "letterSpacing": encoded(b.spacing.value) + encoded(b.spacing.units), "textTracking": encoded(b.spacing.units == 1 ? b.spacing.value / b.size : b.spacing.value / 100), "fontVersion": encoded(text: ""),
      "textAlignHorizontal": encoded(m.alignH), "textAlignVertical": encoded(m.alignV), "textAutoResize": encoded(m.autoSize), "autoRename": Data([v.autoName ? 1 : 0]), "fontVariantCommonLigatures": on, "fontVariantContextualLigatures": on, "fontVariations": Data([0]),
      "textUserLayoutVersion": encoded(5), "textExplicitLayoutVersion": encoded(1), "textBidiVersion": encoded(1), "emojiImageSet": encoded(s.doc.schema.index["EmojiImageSet"].flatMap { s.doc.schema.defs[$0].id("APPLE") } ?? 0), "textDecorationSkipInk": on]) { $1 }
    if b.textCase != 0 { f["textCase"] = encoded(b.textCase) }; if b.decoration != 0 { f["textDecoration"] = encoded(b.decoration) }; for (k, x) in m.layer { f[k] = x }; if l.isRTL { f["hasHadRTLText"] = on }
    f["textData"] = try s.textData(m, Data([0]), TextModel()); f["derivedTextData"] = try s.derived(shown, l, nil); q.fields = f; return q }

  // MARK: What instances have of their own
  private func visit(_ n: Node) throws {
    guard ways.contains(n.index) else { return }; if let v = posts.removeValue(forKey: n.index) { try tick(); settle(n, v); if n.loaded { try? s.renew(n, fold: true) }; return }
    for k in n.children { try visit(k) } }
  /// The layer that a way of ids leads to. An instance that shows another symbol by now has the layers of that one.
  private func find(_ n: Node, _ way: [String]) -> (node: Node, layer: SketchLayer?)? {
    var k = n, v: SketchLayer?
    for id in way { guard let c = s.component(of: k), let m = names[c].flatMap({ mains[$0] }), let i = m.ids[id] else { return nil }
      var todo = k.children, hit: Node?; while let q = todo.popLast() { if q.index == i { hit = q; break }; if q.p.type != "INSTANCE" { todo += q.children } }; guard let hit else { return nil }; k = hit; v = m.layers[id] }
    return (k, v) }
  /// What can't be done is counted, and the rest of the instance is still made.
  private func settle(_ n: Node, _ v: SketchLayer) {
    func attempt(_ f: () throws -> Bool) { if (try? f()) != true { d.lose(.overrides) } }; let l = v.changes.sorted { $0.way.count < $1.way.count }
    var again = false; for c in l { if case .symbol(let id) = c.kind { attempt { guard let t = find(n, c.way)?.node, t.p.type == "INSTANCE" else { return false }; if id.isEmpty { try s.put(t, ["visible": Data([0])]); try s.renew(n); return true }; guard let m = mains[id], m.weight <= Self.heavy else { return false }; let was = t.p.size ?? .zero; try s.exchange(t, m.index); try s.renew(n)
      // The new symbol takes the place and the size of the old one.
      if let q = find(n, c.way)?.node, let now = q.p.size, abs(now.width - was.width) > 0.005 || abs(now.height - was.height) > 0.005 { let flow = Reflow(s, step); flow.words = true; try flow.resize(q, to: was); try s.renew(n); again = true }; return true } } }
    let k = v.scale, z = CGSize(width: v.box.width / k, height: v.box.height / k), now = n.p.size ?? .zero; if abs(now.width - z.width) > 0.005 || abs(now.height - z.height) > 0.005 { attempt { let flow = Reflow(s, step); flow.words = true; try flow.resize(n, to: z); again = true; return true } }
    for c in l { switch c.kind {
      case .symbol: break
      case .look(let id): attempt { guard let q = d.looks[id], let (t, _) = find(n, c.way) else { return false }; try wear(t, q, n); return true }
      case .picture(let name): attempt { guard let (t, own) = find(n, c.way), var q = own?.look else { return false }; let i = q.fills.firstIndex { $0.kind == .picture }; if let i { q.fills[i].picture = name } else { var p = SketchPaint(); p.kind = .picture; p.picture = name; q.fills.append(p) }
        let z = t.p.size ?? .zero; guard let f = try dress(q, z, z)["fillPaints"] else { return false }; try s.put(t, ["fillPaints": f]); try s.renew(n); return true }
      case .face(let id): attempt { guard let f = d.faces[id], let (t, _) = find(n, c.way), t.p.type == "TEXT" else { return false }; var m = try s.textModel(t); let q = d.looks[id]; var g = f; if q?.fills.isEmpty == false { g.color = nil }; try change(&m, nil, from: nil, to: g); try s.restyle(&m, nil, .alignH(f.align)); try s.restyle(&m, nil, .paragraphGap(f.gap)); try lay(t, m)
        if let q, !q.fills.isEmpty, let t = find(n, c.way)?.node { let z = t.p.size ?? .zero; if let p = try dress(q, z, z)["fillPaints"] { try s.put(t, ["fillPaints": p]); try s.renew(n) } }; return true }
      case .words: break } }
    for c in l { if case .words(let w) = c.kind { attempt { guard let (t, _) = find(n, c.way), t.p.type == "TEXT" else { return false }; if w.isEmpty { try s.put(t, ["visible": Data([0])]); try s.renew(n); return true }
      var m = try s.textModel(t); m.replace(0..<m.chars.count, with: w, style: m.ids.first ?? 0); try lay(t, m); return true } } }
    if again { attempt { try trace(n); return true } }
    if abs(k - 1) > 1e-4 { attempt { _ = try s.scale([n], by: k, about: CGPoint.zero.applying(n.toPage)); return true } } }
  /// Another size stretches the lines around shapes. Their width doesn't change with it, so they are drawn again.
  private func trace(_ n: Node) throws {
    var todo = n.children, all: [([GUID], [String: Data?])] = []
    while let t = todo.popLast() { todo += t.children; guard t.p.type == "VECTOR" || t.p.type == "BOOLEAN_OPERATION", (t.p.strokes ?? []).contains(where: \.visible), all.count < 20_000 else { continue }
      var line = SketchLook(); line.borders = [SketchPaint()]; let f = try geometry(Drawing(try s.points(of: t), t.p.size ?? .zero), line); if !f.isEmpty { all.append((try s.spot(t).path, f)) } }
    if !all.isEmpty { try s.relist(n.index) { _, b in for (way, f) in all { try s.set(&b, way, f) } }; try s.renew(n) } }
  /// Another shared style. Outlines are made again, because the border can be another one.
  private func wear(_ t: Node, _ q: SketchLook, _ n: Node) throws {
    let z = t.p.size ?? .zero; var f = try dress(q, z, z); if t.p.type == "TEXT" { f = f.filter { ["opacity", "blendMode", "effects"].contains($0.key) } } else { for k in ["fillPaints", "strokePaints"] where f[k] == nil { f[k] = encoded(0) } }; if f["effects"] == nil { f["effects"] = encoded(0) }; let shape = t.p.type == "VECTOR" || t.p.type == "BOOLEAN_OPERATION"; try s.put(t, f)
    if shape, var g = t.p.type == "VECTOR" ? try s.shape(t.index) : try s.points(of: t) { g.look.weight = q.borders.isEmpty ? 1 : q.weight; g.look.align = q.side; g.look.cap = q.cap; g.look.join = q.join; g.look.dash = q.dash; let at = try s.spot(t), new = try geometry(Drawing(g, z), q); if !new.isEmpty { try s.relist(at.host.index) { _, b in try s.set(&b, at.path, new) } } }
    try s.renew(n) }
  /// Puts changed words in an instance. In a font that isn't here they are laid out with another one, and keep the name of their own.
  private func lay(_ t: Node, _ m: TextModel) throws {
    guard let q = standing(m) else { return try s.write(t, m) }; guard let l = s.laid(q) else { throw Refusal(message: "There is no font for this text") }
    let f = try s.merged(t); var w = try s.work(m, l, f, s.textModel(f)); w.draft = try s.draft(q, l, s.fontFacts(q, nil)); try s.write(t, m, f, w) }
}
extension Fonts {
  /// Family and style of the font with this PostScript name, if it is on this Mac. The Mac gives another font for a name it doesn't know, so the answer is checked.
  static func named(_ name: String) -> (family: String, style: String)? {
    guard !name.isEmpty, !name.hasPrefix(".") else { return nil }; _ = families; let f = CTFontCreateWithName(name as CFString, 12, nil); guard CTFontCopyPostScriptName(f) as String == name else { return nil }
    let family = CTFontCopyFamilyName(f) as String; guard let style = CTFontCopyName(f, kCTFontStyleNameKey) as String?, has(family, style) else { return nil }; return (family, style) }
}
