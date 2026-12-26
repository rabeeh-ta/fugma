import Foundation
import CoreGraphics

/// Goes through the tree of an SVG and says which layers it makes, lowest first.
final class SVGReader {
  /// What paints an area or a line. A pattern may name a colour to use without it.
  enum Ink { case none, color([CGFloat]), shade(SVGElement), pattern([CGFloat]?) }
  /// What things take over from what is around them.
  struct Pen { var fill = Ink.color([0, 0, 0, 1]), stroke = Ink.none, color: [CGFloat] = [0, 0, 0, 1], weight: CGFloat = 1, cap = 0, join = 0, miter: CGFloat = 4, dash: [CGFloat] = [], evenOdd = false, clipOdd = false, fillFaint: CGFloat = 1, strokeFaint: CGFloat = 1, hidden = false, marked = false
    var families = ["sans-serif"], size: CGFloat = 16, bold = 400, italic = false, anchor = 0, spacing: CGFloat = 0
    /// From here into the drawing, and the size that parts in percent are of.
    var at = CGAffineTransform.identity, view = CGSize.zero, clipping = false
    var scale: CGFloat { sqrt(abs(at.a * at.d - at.b * at.c)) } }
  private(set) var size = CGSize.zero, left = Set<String>()
  private var tree: SVGTree!, open = Set<ObjectIdentifier>(), visits = 0, shapes = 0, level = 0, photos: [ObjectIdentifier: Photo?] = [:], own: [ObjectIdentifier: Pen] = [:], colours: [ObjectIdentifier: [([CGFloat], CGFloat)]] = [:], paths: [ObjectIdentifier: CGPath] = [:], work = 0, dots: CGFloat = 0
  /// How many things are gone through, how many layers are made, and how many characters are read, counting again what is used again. A small file can ask for a very large drawing.
  static let mostVisits = 150_000, mostShapes = 10_000, mostWork = 40_000_000
  /// Shown, and nothing to say about: they describe something that is used elsewhere, or only make sense in a browser.
  private static let quiet: Set<String> = ["#text", "defs", "clipPath", "mask", "symbol", "pattern", "linearGradient", "radialGradient", "filter", "marker", "style", "title", "desc", "metadata", "script", "view", "cursor", "font", "font-face", "stop"]
  private static let shapeTags: Set<String> = ["path", "rect", "circle", "ellipse", "line", "polyline", "polygon"], moving: Set<String> = ["animate", "animateTransform", "animateMotion", "animateColor", "set"]
  static let blends = ["darken": 2, "multiply": 3, "color-burn": 5, "lighten": 6, "screen": 7, "plus-lighter": 8, "color-dodge": 9, "overlay": 10, "soft-light": 11, "hard-light": 12, "difference": 13, "exclusion": 14, "hue": 15, "saturation": 16, "color": 17, "luminosity": 18]

  func read(_ s: String) throws -> [SVGLayer] {
    tree = try SVGTree(s); let e = tree.look(tree.root!); var pen = Pen(); inherit(e, &pen)
    let w = SVGValue.pixels(e.a["width"]), h = SVGValue.pixels(e.a["height"])
    if let b = SVGValue.box(e["viewBox"]) { let z = CGSize(width: w ?? (h.map { $0 * b.width / b.height } ?? b.width), height: h ?? (w.map { $0 * b.height / b.width } ?? b.height)); size = z; pen.at = SVGValue.fit(b, CGRect(origin: .zero, size: z), e["preserveAspectRatio"]); pen.view = b.size }
    else { size = CGSize(width: w ?? SVGValue.length(e.a["width"]) ?? 0, height: h ?? SVGValue.length(e.a["height"]) ?? 0); pen.view = size }
    if let t = e["transform"] { pen.at = SVGValue.transform(t).concatenating(pen.at) }
    var l = try e["display"] == "none" ? [] : inside(e, pen); l = try dress(l, e, pen); l = try Self.shallow(l, 1)
    guard !l.isEmpty else { throw Refusal(message: left.isEmpty ? "There are no shapes in this SVG" : "Nothing in this SVG can be shown as shapes") }
    if size.width < 1 || size.height < 1 { let b = extent(l, .identity, lines: false); size = CGSize(width: max(b.maxX, 1), height: max(b.maxY, 1)) }
    size = CGSize(width: min(size.width, 1e6), height: min(size.height, 1e6)); return l }

  /// Very deep groups that change nothing go, since a design shows only so many layers inside each other.
  private static func shallow(_ l: [SVGLayer], _ deep: Int) throws -> [SVGLayer] {
    guard deep < 56 else { throw SVGTree.tooDeep }
    return try l.flatMap { k -> [SVGLayer] in guard case .group(let i) = k.kind else { return [k] }; if deep > 32, k.isPlain, i.first?.mask == nil { return try shallow(i, deep) }; k.kind = .group(try shallow(i, deep + 1)); return [k] } }

  // MARK: What is around things

  /// Takes over what an element says about itself and what is in it.
  private func inherit(_ e: SVGElement, _ pen: inout Pen) {
    if let c = e["color"] { pen.color = SVGValue.color(c, pen.color) ?? pen.color }
    if let c = e["fill"] { pen.fill = ink(c, pen.fill, pen) }; if let c = e["stroke"] { pen.stroke = ink(c, pen.stroke, pen) }
    if let f = e["font-family"], f != "inherit" { pen.families = f.split(separator: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " '\"")) } }; if let z = SVGValue.length(e["font-size"], font: pen.size, whole: pen.size), z > 0 { pen.size = z }
    if let w = e["font-weight"], w != "inherit" { pen.bold = ["normal": 400, "bold": 700, "lighter": 300, "bolder": 700][w] ?? Int(w) ?? 400 }
    if let i = e["font-style"], i != "inherit" { pen.italic = i != "normal" }; if let t = e["text-anchor"], t != "inherit" { pen.anchor = ["middle": 1, "end": 2][t] ?? 0 }; if let l = SVGValue.length(e["letter-spacing"], font: pen.size) { pen.spacing = l }
    if let w = SVGValue.length(e["stroke-width"], font: pen.size, whole: Self.across(pen.view)) { pen.weight = max(w, 0) }; if let c = e["stroke-linecap"], c != "inherit" { pen.cap = ["round": 1, "square": 2][c] ?? 0 }; if let j = e["stroke-linejoin"], j != "inherit" { pen.join = ["bevel": 1, "round": 2][j] ?? 0 }
    if let m = e["stroke-miterlimit"].flatMap(Double.init), m >= 1, m < 1000 { pen.miter = m }
    if let d = e["stroke-dasharray"], d != "inherit" { let v = d.split { " ,\n\t".contains($0) }.prefix(64).map { SVGValue.length(String($0), font: pen.size, whole: Self.across(pen.view)) ?? -1 }; pen.dash = v.contains { $0 < 0 } || !v.contains { $0 > 0 } ? [] : v.count % 2 == 1 ? v + v : v }
    if let r = e["fill-rule"], r != "inherit" { pen.evenOdd = r == "evenodd" }; if let r = e["clip-rule"], r != "inherit" { pen.clipOdd = r == "evenodd" }
    if let o = SVGValue.part(e["fill-opacity"]) { pen.fillFaint = o }; if let o = SVGValue.part(e["stroke-opacity"]) { pen.strokeFaint = o }
    if let v = e["visibility"], v != "inherit" { pen.hidden = v != "visible" }; for k in ["marker", "marker-start", "marker-mid", "marker-end"] { if let m = e[k], m != "inherit" { pen.marked = SVGValue.link(m) != nil } } }
  private static func across(_ z: CGSize) -> CGFloat { hypot(z.width, z.height) / 2.0.squareRoot() }
  /// What things inside a clip path or a mask take over: what is around it, not what is around the layers that use it.
  private func around(_ e: SVGElement) -> Pen {
    if let p = own[ObjectIdentifier(e)] { return p }; var l = [e], p = Pen(); while let u = l.last!.up, l.count < 256 { l.append(u) }
    for k in l.reversed() { inherit(tree.look(k), &p) }; own[ObjectIdentifier(e)] = p; return p }
  private func ink(_ s: String, _ now: Ink, _ pen: Pen) -> Ink {
    let t = SVGValue.plain(s); switch t.lowercased() { case "inherit": return now; case "none", "transparent": return .none; case "currentcolor": return .color(pen.color); default: break }
    guard t.hasPrefix("url(") else { return .color(SVGValue.color(t, pen.color) ?? [0, 0, 0, 1]) }
    let rest = t.firstIndex(of: ")").map { t[t.index(after: $0)...].trimmingCharacters(in: .whitespaces) } ?? "", other = rest.isEmpty || rest == "none" ? nil : SVGValue.color(rest, pen.color)
    guard let e = SVGValue.link(t).flatMap({ tree.named[$0] }) else { return rest == "none" ? .none : .color(other ?? [0.5, 0.5, 0.5, 1]) }
    if e.tag == "pattern" { return .pattern(other) }; guard e.tag.hasSuffix("Gradient") else { return .color(other ?? [0.5, 0.5, 0.5, 1]) }; return .shade(e) }

  // MARK: The tree

  /// A step further in. Things that use each other could go on without end.
  private func into<T>(_ f: () throws -> T) throws -> T { level += 1; defer { level -= 1 }; guard level < 500 else { throw SVGTree.tooDeep }; return try f() }
  private func inside(_ e: SVGElement, _ pen: Pen) throws -> [SVGLayer] { try into { try e.kids.flatMap { try walk($0, pen) } } }
  private func group(_ name: String?, _ l: [SVGLayer], _ pen: Pen) -> SVGLayer { SVGLayer(name.flatMap { $0.isEmpty ? nil : $0 } ?? "Group", .group(l), SVGValue.turn(pen.at)) }

  private func walk(_ raw: SVGElement, _ up: Pen) throws -> [SVGLayer] {
    if Self.quiet.contains(raw.tag) { return [] }; if Self.moving.contains(raw.tag) { left.insert("animation"); return [] }
    try visit(raw); let e = tree.look(raw); if e["display"] == "none" { return [] }
    var pen = up; inherit(e, &pen); if let t = e["transform"] { pen.at = SVGValue.transform(t, about: e["transform-origin"].map { origin($0, pen) }).concatenating(pen.at) }
    let d = pen.at.a * pen.at.d - pen.at.b * pen.at.c; guard d.isFinite, abs(d) > 1e-12, pen.at.tx.isFinite, pen.at.ty.isFinite else { return [] }
    let l: [SVGLayer]
    switch e.tag {
    case "g", "a": let k = try inside(e, pen); if k.isEmpty { return [] }; l = [group(e.a["id"], k, pen)]
    case "svg": l = try view(e, e, pen, e.a["id"])
    case "switch": guard let k = e.kids.first(where: { $0.tag != "#text" && $0.tag != "foreignObject" && $0.a["requiredExtensions"] == nil && ($0.a["systemLanguage"]?.contains("en") ?? true) }) else { if !e.kids.isEmpty { left.insert("web content") }; return [] }; l = try into { try walk(k, pen) }
    case "use": l = try use(e, pen)
    case "image": l = try image(e, pen)
    case "text": l = try text(e, pen)
    case "foreignObject": guard let k = try web(e, pen) else { left.insert("web content"); return [] }; l = k
    default: guard Self.shapeTags.contains(e.tag) else { left.insert(e.tag); return [] }; l = try shape(e, pen) }
    return try dress(l, e, pen) }
  private func visit(_ e: SVGElement) throws { visits += 1; work += e.long; if visits > Self.mostVisits || work > Self.mostWork { throw SVGTree.tooLarge } }
  private func origin(_ s: String, _ pen: Pen) -> CGPoint {
    let l = s.split(separator: " ").map(String.init); func one(_ i: Int, _ whole: CGFloat) -> CGFloat { guard l.indices.contains(i) else { return whole == 0 ? 0 : whole / 2 }; return ["left": 0, "top": 0, "center": whole / 2, "right": whole, "bottom": whole][l[i]] ?? SVGValue.length(l[i], font: pen.size, whole: whole) ?? 0 }
    return CGPoint(x: one(0, pen.view.width), y: one(1, pen.view.height)) }

  /// Another drawing inside this one, or a symbol, which has a box of its own. `by` is the element that says where it goes.
  private func view(_ e: SVGElement, _ by: SVGElement, _ pen: Pen, _ name: String?) throws -> [SVGLayer] {
    func n(_ k: String, _ whole: CGFloat, _ d: CGFloat) -> CGFloat { SVGValue.length(by[k], font: pen.size, whole: whole) ?? (by === e ? nil : SVGValue.length(e[k], font: pen.size, whole: whole)) ?? d }
    // Where a symbol is used has been moved there already.
    let o = by === e ? CGPoint(x: n("x", pen.view.width, 0), y: n("y", pen.view.height, 0)) : .zero, r = CGRect(x: o.x, y: o.y, width: n("width", pen.view.width, pen.view.width), height: n("height", pen.view.height, pen.view.height)); guard r.width > 0, r.height > 0 else { return [] }
    var p = pen; if let b = SVGValue.box(e["viewBox"]) { p.at = SVGValue.fit(b, r, e["preserveAspectRatio"]).concatenating(pen.at); p.view = b.size } else { p.at = CGAffineTransform(translationX: o.x, y: o.y).concatenating(pen.at); p.view = r.size }
    let l = try inside(e, p); guard !l.isEmpty else { return [] }; let g = group(name, l, pen); if pen.clipping || ["visible", "auto"].contains(e["overflow"] ?? "") { return [g] }
    // What lies outside the box is hidden. Where nothing does, a clip path would only be in the way.
    return [try held(g, r, pen)] }
  /// The same layer inside a box, with a clip path only where something reaches out of it.
  private func held(_ g: SVGLayer, _ r: CGRect, _ pen: Pen) throws -> SVGLayer {
    let b = extent([g], pen.at, lines: true), slack = max(r.width, r.height) * 0.004; if b.isNull || r.insetBy(dx: -slack, dy: -slack).contains(b) { return g }
    var m = pen.at; let box = SVGLayer("Vector", .shape(.init(path: CGPath(rect: r, transform: &m), name: "Vector", fill: [0, 0, 0, 1], stroke: nil, weight: pen.scale, cap: 0, join: 0, evenOdd: false)), SVGValue.turn(pen.at)); try count()
    let c = group("Clip path", [box], pen); c.mask = 1; return group("Clip path group", [c, g], pen) }
  private func count() throws { shapes += 1; if shapes > Self.mostShapes { throw SVGTree.tooLarge } }

  private func use(_ e: SVGElement, _ pen: Pen) throws -> [SVGLayer] {
    guard let t = tree.find(e.link) else { if let l = e.link, !l.hasPrefix("#") { left.insert("linked files") }; return [] }
    let id = ObjectIdentifier(t); guard open.insert(id).inserted else { return [] }; defer { open.remove(id) }        // something that shows itself
    var p = pen; p.at = CGAffineTransform(translationX: SVGValue.length(e["x"], font: pen.size, whole: pen.view.width) ?? 0, y: SVGValue.length(e["y"], font: pen.size, whole: pen.view.height) ?? 0).concatenating(pen.at)
    let l: [SVGLayer] = try into {
      guard t.tag == "symbol" || t.tag == "svg" else { return try walk(t, p) }; if t["display"] == "none" { return [] }; inherit(t, &p); return try dress(try view(t, e, p, e.a["id"] ?? t.a["id"]), t, p) }
    if l.count == 1 { if let n = e.a["id"], !n.isEmpty { l[0].name = String(n.prefix(200)) }; return l }; return l.isEmpty ? [] : [group(e.a["id"] ?? t.a["id"], l, pen)] }

  // MARK: What is drawn

  /// A piece of a web page that is only an empty box with a gradient around its middle, or one that blurs what is behind it. Anything else is left out.
  private func web(_ e: SVGElement, _ pen: Pen) throws -> [SVGLayer]? {
    func n(_ k: String, _ whole: CGFloat) -> CGFloat { SVGValue.length(e[k], font: pen.size, whole: whole) ?? 0 }
    let r = CGRect(x: n("x", pen.view.width), y: n("y", pen.view.height), width: n("width", pen.view.width), height: n("height", pen.view.height)), kids = e.kids.filter { $0.tag != "#text" }
    guard !pen.hidden, !pen.clipping, r.width > 0, r.height > 0, kids.count == 1, case let box = tree.look(kids[0]), box.tag == "div", box.kids.allSatisfy({ $0.tag == "#text" && $0.text.allSatisfy(\.isWhitespace) }), let found = SVGWeb.read(box, r, pen.color) else { return nil }
    try count(); var at = pen.at, path = CGPath(rect: r, transform: nil), odd = false; let turn = SVGValue.turn(pen.at)
    if let c = box["clip-path"], c != "none" { guard let k = SVGValue.link(c).flatMap({ tree.find("#" + $0) }), k.tag == "clipPath", k.kids.filter({ $0.tag != "#text" }).count == 1, let one = k.kids.first(where: { $0.tag != "#text" }).map(tree.look), let p = outline(one, pen) else { return nil }
      var to = (one["transform"].map { SVGValue.transform($0) } ?? .identity).concatenating(k["transform"].map { SVGValue.transform($0) } ?? .identity).concatenating(CGAffineTransform(translationX: r.minX, y: r.minY)); path = p.copy(using: &to) ?? path; odd = one["clip-rule"] == "evenodd" }
    guard let placed = path.copy(using: &at) else { return nil }; var piece = SVGDrawing.Piece(path: placed, name: "Vector", fill: nil, stroke: nil, weight: pen.scale, cap: 0, join: 0, evenOdd: odd)
    switch found {
    case .shade(var g, let c): g.from = g.from.applying(pen.at); g.to = g.to.applying(pen.at); g.side = g.side.applying(pen.at); piece.fill = [c[0], c[1], c[2], 1]; piece.fillShade = g; return [SVGLayer("Vector", .shape(piece), turn)]
    case .blur(let v): var f = Effect.plain; f.type = 3; f.radius = v * 2 * pen.scale; f.visible = true; let l = SVGLayer("Vector", .shape(piece), turn); l.effects = [f]; return [l] } }

  private func shape(_ e: SVGElement, _ pen: Pen) throws -> [SVGLayer] {
    guard !pen.hidden, let path = outline(e, pen), !path.isEmpty else { return [] }; var at = pen.at
    guard let placed = path.copy(using: &at) else { return [] }; let b = placed.boundingBoxOfPath; guard [b.minX, b.minY, b.maxX, b.maxY].allSatisfy({ $0.isFinite && abs($0) < 1e8 }) else { return [] }
    let name = e.a["id"].flatMap { $0.isEmpty ? nil : $0 } ?? "Vector", turn = SVGValue.turn(pen.at); try count()
    if pen.clipping { return e.tag == "line" ? [] : [SVGLayer(name, .shape(.init(path: placed, name: name, fill: [0, 0, 0, 1], stroke: nil, weight: pen.scale, cap: 0, join: 0, evenOdd: pen.clipOdd)), turn)] }
    if pen.marked, ["path", "line", "polyline", "polygon"].contains(e.tag) { left.insert("markers") }
    var lost = false
    func paint(_ i: Ink, _ faint: CGFloat) -> (c: [CGFloat], s: SVGDrawing.Shade?)? {
      func solid(_ c: [CGFloat]) -> [CGFloat] { [c[0], c[1], c[2], c[3] * faint] }
      switch i { case .none: return nil; case .color(let c): return (solid(c), nil)
      case .pattern(let c): left.insert("patterns"); lost = true; return c.map { (solid($0), nil) }
      case .shade(let g): let s = stops(g); guard let c = (s.count == 1 ? s.last : s.first)?.0 else { return (solid([0.5, 0.5, 0.5, 1]), nil) }
        return s.count == 1 ? (solid(c), nil) : (solid([c[0], c[1], c[2], 1]), shade(g, s, path.boundingBoxOfPath, pen)) } }
    let fill = e.tag == "line" ? nil : paint(pen.fill, pen.fillFaint), stroke = pen.weight > 0 ? paint(pen.stroke, pen.strokeFaint) : nil; guard fill != nil || stroke != nil || lost else { shapes -= 1; return [] }
    let k = e["vector-effect"] == "non-scaling-stroke" ? 1 : pen.scale
    return [SVGLayer(name, .shape(.init(path: placed, name: name, fill: fill?.c, stroke: stroke?.c, weight: pen.weight * k, cap: pen.cap, join: pen.join, evenOdd: pen.evenOdd, fillShade: fill?.s, strokeShade: stroke?.s, dash: stroke == nil ? [] : pen.dash.map { $0 * k }, miter: pen.miter)), turn)] }

  /// An outline that is used several times is read once.
  private func outline(_ e: SVGElement, _ pen: Pen) -> CGPath? {
    guard e.tag == "path", !open.isEmpty else { return SVGValue.shape(e, pen.view, pen.size) }; let id = ObjectIdentifier(e); if let p = paths[id] { return p }; let p = SVGValue.shape(e, pen.view, pen.size); paths[id] = p; return p }
  /// The colours of a gradient, which can come from another one.
  private func stops(_ g: SVGElement) -> [([CGFloat], CGFloat)] { if let c = colours[ObjectIdentifier(g)] { return c }; let c = found(g); colours[ObjectIdentifier(g)] = c; return c }
  private func found(_ g: SVGElement) -> [([CGFloat], CGFloat)] {
    var e: SVGElement? = g, n = 0
    while let q = e, n < 8 { var out: [([CGFloat], CGFloat)] = []
      for k in q.kids where k.tag == "stop" { let s = tree.look(k); var c = SVGValue.color(s["stop-color"] ?? "black", s["color"].flatMap { SVGValue.color($0, [0, 0, 0, 1]) } ?? [0, 0, 0, 1]) ?? [0, 0, 0, 1]; c[3] *= SVGValue.part(s["stop-opacity"]) ?? 1; out.append((c, max(SVGValue.part(s["offset"]) ?? 0, out.last?.1 ?? 0))); if out.count > 255 { break } }
      if !out.isEmpty { return out }; n += 1; e = tree.find(q.link) }
    return [] }
  /// A gradient as a shape uses it. `b` is the shape's box before it is put in its place.
  private func shade(_ g: SVGElement, _ stops: [([CGFloat], CGFloat)], _ b: CGRect, _ pen: Pen) -> SVGDrawing.Shade? {
    var a = g.a, up = g, n = 0; while n < 8, let q = tree.find(up.link) { n += 1; up = q; a.merge(q.a) { v, _ in v } }       // one gradient can take over what another one says
    let own = a["gradientUnits"] == "userSpaceOnUse", full = own ? pen.view : CGSize(width: 1, height: 1), radial = g.tag == "radialGradient"
    func num(_ k: String, _ d: CGFloat, _ whole: CGFloat) -> CGFloat { SVGValue.length(a[k], font: pen.size, whole: whole) ?? d * whole }
    var from: CGPoint, to: CGPoint, side: CGPoint
    if radial { let r = num("r", 0.5, own ? Self.across(full) : 1); from = CGPoint(x: num("cx", 0.5, full.width), y: num("cy", 0.5, full.height)); to = CGPoint(x: from.x + r, y: from.y); side = CGPoint(x: from.x, y: from.y + r) }
    else { from = CGPoint(x: num("x1", 0, full.width), y: num("y1", 0, full.height)); to = CGPoint(x: num("x2", 1, full.width), y: num("y2", 0, full.height)); side = CGPoint(x: from.x - (to.y - from.y) / 2, y: from.y + (to.x - from.x) / 2) }
    var m = a["gradientTransform"].map { SVGValue.transform($0) } ?? .identity; if !own { m = m.concatenating(CGAffineTransform(a: b.width, b: 0, c: 0, d: b.height, tx: b.minX, ty: b.minY)) }; m = m.concatenating(pen.at)
    from = from.applying(m); to = to.applying(m); side = side.applying(m); guard [from.x, from.y, to.x, to.y, side.x, side.y].allSatisfy(\.isFinite) else { return nil }
    return .init(radial: radial, stops: stops, from: from, to: to, side: side) }

  /// Pictures that are in the drawing itself. Others would have to be fetched, which never happens.
  private func image(_ e: SVGElement, _ pen: Pen) throws -> [SVGLayer] {
    guard !pen.hidden, !pen.clipping, let link = e.link, !link.isEmpty else { return [] }; let id = ObjectIdentifier(e), photo: Photo?
    guard link.prefix(200).trimmingCharacters(in: .whitespacesAndNewlines).prefix(5).lowercased() == "data:" else { left.insert("linked images"); return [] }
    if let p = photos[id] { photo = p } else { photo = Self.photo(link, &dots); photos[id] = .some(photo) }; guard let photo else { left.insert("images"); return [] }
    let w = SVGValue.length(e["width"], font: pen.size, whole: pen.view.width), h = SVGValue.length(e["height"], font: pen.size, whole: pen.view.height), z = photo.size
    var r = CGRect(x: SVGValue.length(e["x"], font: pen.size, whole: pen.view.width) ?? 0, y: SVGValue.length(e["y"], font: pen.size, whole: pen.view.height) ?? 0, width: w ?? h.map { $0 * z.width / z.height } ?? z.width, height: h ?? w.map { $0 * z.height / z.width } ?? z.height); guard r.width > 0, r.height > 0 else { return [] }
    let (x, y, slice, stretch) = SVGValue.ratio(e["preserveAspectRatio"]); var q = SVGLayer.Picture(photo: photo, box: .zero)
    let k = slice ? max(r.width / z.width, r.height / z.height) : min(r.width / z.width, r.height / z.height), shown = CGSize(width: z.width * k, height: z.height * k), same = abs(shown.width - r.width) < r.width * 0.002 && abs(shown.height - r.height) < r.height * 0.002
    let m = pen.at, sx = hypot(m.a, m.b), sy = hypot(m.c, m.d), even = abs(sx - sy) < sx * 0.002
    // In a layer that is squeezed the picture is squeezed with it, which only an exact part of it can say.
    if stretch || same && !even { q.mode = 0 } else if same { q.mode = 2 }
    else if slice { if x == 0.5, y == 0.5, even { q.mode = 2 } else { let a = r.width / shown.width, d = r.height / shown.height; q.mode = 0; q.crop = CGAffineTransform(a: a, b: 0, c: 0, d: d, tx: (1 - a) * x, ty: (1 - d) * y) } }
    else if x == 0.5, y == 0.5, even { q.mode = 1 } else { if !even { q.mode = 0 }; r = CGRect(x: r.minX + (r.width - shown.width) * x, y: r.minY + (r.height - shown.height) * y, width: shown.width, height: shown.height) }
    let o = r.origin.applying(m); guard sx > 1e-9, sy > 1e-9, o.x.isFinite, o.y.isFinite, r.width * sx < 1e8, r.height * sy < 1e8 else { return [] }; q.box = CGSize(width: r.width * sx, height: r.height * sy); try count()
    return [SVGLayer(e.a["id"] ?? "Image", .picture(q), CGAffineTransform(a: m.a / sx, b: m.b / sx, c: m.c / sy, d: m.d / sy, tx: o.x, ty: o.y))] }
  /// `dots` counts what all pictures of the drawing have together. A few bytes can stand for a very large one.
  private static func photo(_ s: String, _ dots: inout CGFloat) -> Photo? {
    guard let c = s.firstIndex(of: ",") else { return nil }; let head = s[..<c].lowercased(), body = String(s[s.index(after: c)...]), text = body.removingPercentEncoding ?? body
    guard head.hasSuffix(";base64"), !head.contains("svg"), let d = Data(base64Encoded: text, options: .ignoreUnknownCharacters), let z = Photo.dots(d), dots + z.width * z.height <= 300_000_000 else { return nil }; dots += z.width * z.height; return try? Photo(d, name: "Image") }

  /// Words, one layer for each line.
  private func text(_ e: SVGElement, _ pen: Pen) throws -> [SVGLayer] {
    var line: (text: String, x: CGFloat, y: CGFloat, pen: Pen, name: String)?, out: [SVGLayer] = []
    func end() throws {
      guard let l = line else { return }; line = nil; let t = l.text.split(whereSeparator: \.isWhitespace).joined(separator: " "), k = l.pen.scale; guard !t.isEmpty, !l.pen.hidden, k > 1e-4, k.isFinite else { return }
      func solid(_ i: Ink, _ faint: CGFloat) -> [CGFloat]? { switch i { case .none: return nil; case .color(let c): return [c[0], c[1], c[2], c[3] * faint]; case .pattern(let c): left.insert("patterns"); return c ?? [0, 0, 0, faint]; case .shade(let g): let s = stops(g); return s.first.map { [$0.0[0], $0.0[1], $0.0[2], (s.count > 1 ? 1 : $0.0[3]) * faint] } ?? [0.5, 0.5, 0.5, faint] } }
      guard let c = l.pen.clipping ? [0, 0, 0, 1] : solid(l.pen.fill, l.pen.fillFaint) ?? solid(l.pen.stroke, l.pen.strokeFaint) else { return }; let m = l.pen.at, o = CGPoint(x: l.x, y: l.y).applying(m); guard o.x.isFinite, o.y.isFinite, abs(o.x) < 1e8, abs(o.y) < 1e8 else { return }; try count()
      let at = CGAffineTransform(a: m.a / k, b: m.b / k, c: m.c / k, d: m.d / k, tx: o.x, ty: o.y)
      out.append(SVGLayer(l.name, .shape(.init(path: CGMutablePath(), name: l.name, fill: c, stroke: nil, weight: 0, cap: 0, join: 0, evenOdd: false, words: .init(text: t, families: l.pen.families, size: l.pen.size * k, weight: l.pen.bold, italic: l.pen.italic, anchor: l.pen.anchor, spacing: l.pen.spacing * k, at: at))), at)) }
    func begin(_ e: SVGElement, _ pen: Pen, first: Bool) throws {
      func n(_ k: String, _ whole: CGFloat) -> CGFloat? { SVGValue.length(e.a[k]?.split { " ,".contains($0) }.first.map(String.init), font: pen.size, whole: whole) }
      let x = n("x", pen.view.width), y = n("y", pen.view.height), dx = n("dx", pen.view.width) ?? 0, dy = n("dy", pen.view.height) ?? 0, was = line, moves = first || x != nil || y != nil || dy != 0
      if moves || line?.text.contains(where: { !$0.isWhitespace }) != true { let text = moves ? "" : line!.text; if moves { try end() }; line = (text, (x ?? was?.x ?? 0) + dx, (y ?? was?.y ?? 0) + dy, pen, e.a["id"] ?? was?.name ?? "") } }
    func go(_ e: SVGElement, _ pen: Pen) throws { try into { for k in e.kids {
      if k.tag == "#text" { line?.text += k.text; work += k.text.utf8.count; continue }; guard ["tspan", "textPath", "a", "tref"].contains(k.tag) else { continue }; try visit(k)
      let q = tree.look(k); if q["display"] == "none" { continue }; if k.tag == "textPath" { left.insert("text on a path") }; var p = pen; inherit(q, &p); try begin(q, p, first: false); try go(q, p) } } }
    try begin(e, pen, first: true); try go(e, pen); try end(); return out }

  // MARK: What is done to a layer as a whole

  /// Shadows and blurs first, then the clip path, the mask, and last how strong all of it is, in the order a browser has it.
  private func dress(_ l: [SVGLayer], _ e: SVGElement, _ pen: Pen) throws -> [SVGLayer] {
    if l.isEmpty { return [] }
    func link(_ k: String) -> SVGElement? { guard let v = e[k], v != "none" else { return nil }; if let i = SVGValue.link(v) { return tree.find("#" + i) }; if v != "inherit", k != "mask" || v.contains("url(") { left.insert(k == "mask" ? "masks" : "clip paths") }; return nil }
    let clip = link("clip-path").flatMap { $0.tag == "clipPath" ? $0 : nil }, mask = pen.clipping ? nil : link("mask").flatMap { $0.tag == "mask" ? $0 : nil }
    if pen.clipping { guard let clip else { return l }; return try cut(l, clip, pen) }
    let faint = SVGValue.part(e["opacity"]) ?? 1, blend = e["mix-blend-mode"].flatMap { Self.blends[$0] } ?? 0
    var fx: [Effect] = []; if let f = e["filter"], f != "none", f != "inherit" { if let v = SVGFilter(tree).effects(f, pen.at, SVGValue.turn(pen.at)) { fx = v } else { left.insert("filters") } }
    guard faint < 1 || blend != 0 || !fx.isEmpty || clip != nil || mask != nil else { return l }
    var one = l.count == 1 && l[0].isPlain ? l[0] : group(e.a["id"], l, pen); one.effects = fx; let first = one
    var known: CGRect?; func box() -> CGRect { if known == nil { known = extent([first], pen.at, lines: false) }; return known! }
    if let clip { guard let o = try clipped(one, clip, pen, box) else { return [] }; one = o }
    if let mask { guard let o = try masked(one, mask, pen, box) else { return [] }; one = o }
    one.opacity = faint; one.blend = blend; return [one] }
  /// A box of a layer that something is measured in. nil: the thing has no size, so nothing shows.
  private static func unit(_ b: CGRect) -> CGAffineTransform? { b.isNull || b.width <= 0 || b.height <= 0 ? nil : CGAffineTransform(a: b.width, b: 0, c: 0, d: b.height, tx: b.minX, ty: b.minY) }

  /// What a clip path covers, and nil when it is of no size.
  private func shapes(of c: SVGElement, _ pen: Pen, _ box: () -> CGRect) throws -> (l: [SVGLayer], pen: Pen)? {
    var p = around(c); p.clipping = true; p.at = pen.at; p.view = pen.view; p.hidden = false; if c["clipPathUnits"] == "objectBoundingBox" { guard let u = Self.unit(box()) else { return nil }; p.at = u.concatenating(p.at) }
    if let t = c["transform"] { p.at = SVGValue.transform(t).concatenating(p.at) }; return (try inside(c, p), p) }
  /// "Clip path group", as such drawings have it in Figma: the clip path as an outline mask, and the layer in front of it.
  private func clipped(_ one: SVGLayer, _ c: SVGElement, _ pen: Pen, _ box: () -> CGRect) throws -> SVGLayer? {
    let id = ObjectIdentifier(c); guard open.insert(id).inserted else { return one }; defer { open.remove(id) }
    guard let (l, _) = try shapes(of: c, pen, box), !l.isEmpty else { return nil }
    let m = group(c.a["id"] ?? "Clip path", l, pen); m.mask = 1; let g = group("Clip path group", [m, one], pen)
    // A clip path can have one of its own.
    if let i = c["clip-path"].flatMap(SVGValue.link), let q = tree.find("#" + i), q.tag == "clipPath" { return try into { try clipped(g, q, pen, box) } }; return g }
  /// A shape in a clip path that is cut off itself: only what both cover is left.
  private func cut(_ l: [SVGLayer], _ c: SVGElement, _ pen: Pen) throws -> [SVGLayer] {
    let id = ObjectIdentifier(c); guard open.insert(id).inserted else { return l }; defer { open.remove(id) }
    guard let (k, _) = try into({ try shapes(of: c, pen) { extent(l, pen.at, lines: false) } }) else { return [] }; let by = Self.outline(k); if by.isEmpty { return [] }
    func go(_ l: [SVGLayer]) -> [SVGLayer] { l.compactMap { q in switch q.kind {
      case .group(let i): let n = go(i); if n.isEmpty { return nil }; q.kind = .group(n)
      case .shape(var p) where p.words == nil: p.path = p.path.normalized(using: p.evenOdd ? .evenOdd : .winding).intersection(by); p.evenOdd = false; if p.path.isEmpty { return nil }; q.kind = .shape(p)
      default: break }; return q } }
    return go(l) }
  private static func outline(_ l: [SVGLayer]) -> CGPath {
    l.reduce(CGMutablePath() as CGPath) { all, k in let p: CGPath; switch k.kind { case .group(let i): p = outline(i); case .shape(let q): p = q.evenOdd ? q.path.normalized(using: .evenOdd) : q.path; case .picture: return all }; return all.isEmpty ? p : all.union(p) } }

  /// The same with a mask, which hides by how bright it is, or with `mask-type: alpha` by how much it covers.
  private func masked(_ one: SVGLayer, _ m: SVGElement, _ pen: Pen, _ box: () -> CGRect) throws -> SVGLayer? {
    let id = ObjectIdentifier(m); guard open.insert(id).inserted else { return one }; defer { open.remove(id) }
    var p = around(m); p.at = pen.at; p.view = pen.view; p.clipping = false; if m["maskContentUnits"] == "objectBoundingBox" { guard let u = Self.unit(box()) else { return nil }; p.at = u.concatenating(p.at) }
    let before = left, l = try inside(m, p); if l.isEmpty { if left != before { left.insert("masks"); return one }; return nil }
    let own = m["maskUnits"] == "userSpaceOnUse", v = pen.view; var r = CGRect(x: own ? -0.1 * v.width : -0.1, y: own ? -0.1 * v.height : -0.1, width: own ? 1.2 * v.width : 1.2, height: own ? 1.2 * v.height : 1.2)
    if let x = SVGValue.length(m["x"], font: pen.size, whole: own ? v.width : 1) { r.origin.x = x }; if let y = SVGValue.length(m["y"], font: pen.size, whole: own ? v.height : 1) { r.origin.y = y }
    if let w = SVGValue.length(m["width"], font: pen.size, whole: own ? v.width : 1) { r.size.width = w }; if let h = SVGValue.length(m["height"], font: pen.size, whole: own ? v.height : 1) { r.size.height = h }
    if !own { guard let u = Self.unit(box()) else { return nil }; r = r.applying(u) }; guard r.width > 0, r.height > 0 else { return nil }
    var k = group(m.a["id"] ?? "Mask", l, pen); let c = r.contains(extent([one], pen.at, lines: true)) ? k : try held(k, r, pen); if c !== k { k = group(m.a["id"] ?? "Mask", [c], pen) }
    k.mask = m["mask-type"] == "alpha" ? 0 : 2; let g = group("Mask group", [k, one], pen)
    if let i = m["mask"].flatMap(SVGValue.link), let q = tree.find("#" + i), q.tag == "mask" { return try into { try masked(g, q, pen, box) } }; return g }

  /// The box around layers, as seen from inside `at`. With `lines` it takes in what is drawn along an outline.
  private func extent(_ l: [SVGLayer], _ at: CGAffineTransform, lines: Bool) -> CGRect {
    var back = at.inverted(); let k = sqrt(abs(back.a * back.d - back.b * back.c))
    func go(_ l: [SVGLayer]) -> CGRect { var r = CGRect.null
      for q in l { visits += 1; switch q.kind {
        case .group(let i): r = r.union(go(i))
        case .picture(let p): r = r.union(CGRect(origin: .zero, size: p.box).applying(q.turn.concatenating(back)))
        case .shape(let p): if let w = p.words { let long = CGFloat(w.text.count) * w.size * 0.55; r = r.union(CGRect(x: -long * CGFloat(w.anchor) / 2, y: -w.size * 0.8, width: long, height: w.size).applying(w.at.concatenating(back))) }
          else if let b = p.path.copy(using: &back)?.boundingBoxOfPath, !b.isNull { r = r.union(lines && p.stroke != nil ? b.insetBy(dx: -p.weight * k / 2, dy: -p.weight * k / 2) : b) } }
        if q.mask != nil { break } }        // it hides what lies outside it
      return r }
    return go(l) }
}
