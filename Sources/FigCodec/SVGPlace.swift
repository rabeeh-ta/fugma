import Foundation
import CoreGraphics

/// Something from outside that is put in a design as it is: a picture, or a drawing that becomes layers.
public enum Arrival: Sendable { case photo(Photo), drawing(SVGDrawing)
  public var size: CGSize { switch self { case .photo(let p): return p.size; case .drawing(let d): return d.size } } }

extension Scene {
  /// Puts a drawing in a frame of its own size, with its middle at a point of the page. Pictures in it need `a`, where their bytes go; without it they are left out.
  public func place(_ d: SVGDrawing, at c: CGPoint, in parent: Node, _ a: Archive? = nil) throws -> (Step, Node) { let (s, l) = try place([.drawing(d)], at: c, in: parent, a); return (s, l[0]) }
  /// Places pictures and drawings side by side at their own size, the first with its middle at `c` on the page.
  public func place(_ l: [Arrival], at c: CGPoint, in parent: Node, _ a: Archive?) throws -> (Step, [Node]) {
    if let o = obstacle(into: parent) { throw o }; var made: [Node] = []
    let s = try recorded(a) { let r = recorder!; try fitted(parent, r) {
      var x: CGFloat = 0; let down = parent.p.type == "CANVAS" ? .identity : parent.toPage.inverted()
      for (k, v) in l.enumerated() {
        if k == 0 { x = c.x - v.size.width / 2 }; let o = CGPoint(x: x.rounded(), y: (c.y - l[0].size.height / 2).rounded()).applying(down); x += v.size.width + 20
        switch v {
        case .drawing(let d): made.append(try build(d, in: parent, at: o, a, r))
        case .photo(let p): guard let a else { continue }; addImage("images/" + p.hash, p.data, r, a)
          let n = try create("ROUNDED_RECTANGLE", name: p.name.isEmpty ? "Image" : p.name, in: parent, frame: CGRect(origin: o, size: p.size)); note(n, r); try edit(n, .look(.picture(.fills, 0, .use(p)))); made.append(n) } } } }
    return (s, made) }

  /// A layer of a drawing with its place in it and its size, which for a group follow from what it holds.
  private final class Spot { let layer: SVGLayer, kids: [Spot]; var place = CGAffineTransform.identity, size = CGSize.zero, text: Int?, dead = false
    init(_ l: SVGLayer, _ k: [Spot]) { layer = l; kids = k } }

  /// The frame with everything in it. All records are written first and listed together: one by one, a drawing with thousands of shapes would take minutes.
  private func build(_ d: SVGDrawing, in parent: Node, at o: CGPoint, _ a: Archive?, _ s: Step) throws -> Node {
    let frame = try create("FRAME", name: d.name.isEmpty ? numbered("Drawing", near: parent) : d.name, in: parent, frame: CGRect(origin: o, size: CGSize(width: max(d.size.width, 0.01), height: max(d.size.height, 0.01)))); try setClip(frame, true)
    if let f = frame.p.fills { for i in f.indices.reversed() { try edit(frame, .paint(.fills, .remove(i))) } }
    func spots(_ l: [SVGLayer]) -> [Spot] { l.map { Spot($0, spots($0.kids)) } }; let all = spots(d.layers), home = guid(of: frame.index)
    try measure(all, frame, home, a != nil); var made: [Int] = []; try write(all, home, .identity, a, s, &made)
    _ = try include(made, in: frame, s); return frame }

  /// Where everything lies, from the inside out. Words have to be laid out for that, so their layers are made here.
  private func measure(_ l: [Spot], _ frame: Node, _ home: GUID, _ pictures: Bool) throws {
    for k in l { switch k.layer.kind {
      case .group:
        try measure(k.kids, frame, home, pictures); let back = k.layer.turn.inverted(); var r = CGRect.null
        for q in k.kids where !q.dead { r = r.union(CGRect(origin: .zero, size: q.size).applying(q.place.concatenating(back))); if q.layer.mask != nil { break } }       // a mask counts for all it hides
        k.dead = r.isNull || k.kids.contains { $0.dead && $0.layer.mask != nil }; k.size = r.isNull ? .zero : r.size; k.place = CGAffineTransform(translationX: r.isNull ? 0 : r.minX, y: r.isNull ? 0 : r.minY).concatenating(k.layer.turn)
      case .picture(let p): k.place = k.layer.turn; k.size = p.box; k.dead = !pictures
      case .shape(let p):
        guard let w = p.words else { guard let q = k.layer.settled else { k.dead = true; continue }; k.place = q.place(k.layer.turn); k.size = q.shape.unit; continue }
        guard let (family, style) = Self.face(w.families, w.weight, w.italic) else { throw Refusal(message: "There is no font for the words in this SVG") }
        var m = TextModel(); m.base.family = family; m.base.style = style; m.base.size = min(max(w.size, 0.5), 4000); m.base.color = p.fill; if w.spacing != 0 { m.base.spacing = .init(w.spacing, 1) }; m.autoSize = 1; m.replace(0..<0, with: w.text, style: 0)
        let n = try createText(m, in: frame, at: .zero), low = n.p.glyphs?.first?.position.y ?? m.base.size, long = n.p.size?.width ?? 0; if !k.layer.name.isEmpty { try nameText(n, k.layer.name) }
        k.place = CGAffineTransform(translationX: -long * CGFloat(w.anchor) / 2, y: -low).concatenating(w.at); k.size = n.p.size ?? .zero; k.text = n.index; unlist([n.index]); frame.children = [] } } }

  /// Writes the records of these layers and of everything in them. `up` is where the layer around them lies in the drawing.
  private func write(_ l: [Spot], _ home: GUID, _ up: CGAffineTransform, _ a: Archive?, _ s: Step, _ made: inout [Int]) throws {
    let l = l.filter { !$0.dead }, keys = Self.spread("", nil, l.count), back = up.inverted(), on = Data([1])
    for (k, key) in zip(l, keys) {
      let v = k.layer; var f: [String: Data?] = ["transform": matrix(k.place.concatenating(back)), "opacity": encoded(v.opacity)]
      if let c = scales { f["horizontalConstraint"] = c; f["verticalConstraint"] = c }       // they grow with the frame, as in files made elsewhere
      if v.blend != 0 { f["blendMode"] = encoded(v.blend) }; if !v.effects.isEmpty { f["effects"] = encoded(list: try v.effects.map(record)) }
      if let m = v.mask { f["mask"] = on; f["maskIsOutline"] = Data([m == 1 ? 1 : 0]); if knows("NodeChange", "maskType") { f["maskType"] = encoded(m) } }
      if let i = k.text { f["parentIndex"] = parentField(home, key); try patch(i, f); setHeadParent(i, home); setHeadOrder(i, key); made.append(i); continue }
      let id = fresh(); var type = "VECTOR", name = v.name; f["size"] = encoded(k.size.width, k.size.height); f["strokeWeight"] = encoded(1 as CGFloat); f["strokeAlign"] = encoded(1); f["strokeJoin"] = encoded(0)
      switch v.kind {
      case .group: type = "FRAME"; f["frameMaskDisabled"] = Data([0]); f["resizeToFit"] = on
      case .picture(let p): guard let a else { continue }; type = "ROUNDED_RECTANGLE"; if name.isEmpty { name = "Image" }; addImage("images/" + p.photo.hash, p.photo.data, s, a)
        let ch = try self.record(p.photo).merging(["imageScaleMode": encoded(p.mode), "transform": matrix(p.crop), "scale": encoded(0.5), "rotation": encoded(0), "opacity": encoded(1 as CGFloat), "visible": on, "blendMode": encoded(1)]) { $1 }
        f["fillPaints"] = encoded(list: [try rewrite("Paint", Data([0]), ch.filter { $0.value != nil && knows("Paint", $0.key) })])
      case .shape(let p): guard let q = v.settled else { continue }
        f.merge(try pointFields(q, .identity).filter { $0.key == "vectorData" }) { $1 }; f["strokeWeight"] = encoded(p.weight); f["strokeJoin"] = encoded(p.join)
        func path(_ c: CGPath, _ odd: Bool, _ style: UInt32) throws -> Data { try rewrite("Path", Data([0]), ["windingRule": encoded(odd ? 1 : 0), "commandsBlob": encoded(keep(Self.record(c, 1))), "styleID": encoded(Int(style))]) }
        if let c = p.fill { f["fillPaints"] = encoded(list: [try paint(c, p.fillShade, k)]); let l = try q.drawing.fills.filter { !$0.path.isEmpty }.map { try path($0.path, $0.evenOdd, $0.style) }; if !l.isEmpty { f["fillGeometry"] = encoded(list: l) } }
        // Without a fill a layer can still blur what is behind it, inside its outline.
        else if !v.effects.isEmpty { var back = k.place.inverted(); if let o = p.path.copy(using: &back) { f["fillGeometry"] = encoded(list: [try path(o, p.evenOdd, 0)]) } }
        if let c = p.stroke { f["strokePaints"] = encoded(list: [try paint(c, p.strokeShade, k)]); f["strokeAlign"] = encoded(0); if p.cap != 0 { f["strokeCap"] = encoded(p.cap) }; if p.miter != 4 { f["miterLimit"] = encoded(p.miter) }
          if !p.dash.isEmpty { f["dashPattern"] = encoded(list: p.dash.map { encoded($0) }) }; if let l = q.drawing.stroke, !l.isEmpty { f["strokeGeometry"] = encoded(list: [try path(l, false, 0)]) } } }
      f["guid"] = encoded(guid: id); f["phase"] = Data([0]); f["parentIndex"] = parentField(home, key); let t = try typeID(type); f["type"] = encoded(t); f["name"] = encoded(text: name); f["visible"] = on
      made.append(insert(try rewrite("NodeChange", Data([0]), f), Head(guid: id, parent: home, order: key, type: t, name: name), s)); if !k.kids.isEmpty { try write(k.kids, id, k.place, a, s, &made) } } }
  /// The number of "Scale" among the constraints.
  private var scales: Data? { doc.schema.index["ConstraintType"].flatMap { doc.schema.defs[$0].id("SCALE") }.flatMap { knows("NodeChange", "horizontalConstraint") ? encoded($0) : nil } }
  private func record(_ e: Effect) throws -> Data {
    let f: [String: Data?] = ["type": encoded(e.type), "offset": encoded(e.offset.x, e.offset.y), "radius": encoded(e.radius), "visible": Data([1]), "blendMode": encoded(1), "spread": encoded(e.spread), "showShadowBehindNode": Data([e.behind ? 1 : 0]), "color": encoded(e.color[0], e.color[1], e.color[2], e.color[3])]
    return try rewrite("Effect", Data([0]), f.filter { knows("Effect", $0.key) }) }
  /// One colour, or a gradient with its handles where the drawing has them.
  private func paint(_ c: [CGFloat], _ g: SVGDrawing.Shade?, _ k: Spot) throws -> Data {
    var f: [String: Data?] = ["opacity": encoded(c[3]), "visible": Data([1]), "blendMode": encoded(1)]; let z = k.size, back = k.place.inverted(); func part(_ p: CGPoint) -> CGPoint { let q = p.applying(back); return CGPoint(x: q.x / z.width, y: q.y / z.height) }
    if let g, z.width > 0.01, z.height > 0.01 { var h = GradientLine(Paint()); h.from = part(g.from); h.to = part(g.to); h.side = part(g.side); let type = g.kind ?? (g.radial ? 2 : 1)
      if let t = h.transform(type) { f["type"] = encoded(type); f["transform"] = matrix(t); f["stops"] = encoded(list: g.stops.map { encoded($0.0[0], $0.0[1], $0.0[2], $0.0[3], $0.1) }); return try rewrite("Paint", Data([0]), f) } }
    f["type"] = encoded(0); f["color"] = encoded(c[0], c[1], c[2], 1); return try rewrite("Paint", Data([0]), f) }

  /// The first of these families that is there, in the style nearest to a weight.
  static func face(_ families: [String], _ weight: Int, _ italic: Bool) -> (String, String)? {
    let kinds = ["serif": ["Times New Roman", "Georgia"], "monospace": ["Menlo", "Courier New"]], plain = ["Inter", "Helvetica Neue", "Helvetica", "Arial"], list = families.flatMap { f in kinds[f.lowercased()] ?? (["sans-serif", "system-ui", "-apple-system", "ui-sans-serif"].contains(f.lowercased()) ? plain : [f]) } + plain
    let heavy: [CGFloat] = [-0.8, -0.6, -0.4, 0, 0.23, 0.3, 0.4, 0.56, 0.62], want = heavy[min(max(weight / 100, 1), 9) - 1]
    for f in list { let l = Fonts.styles(f); if let s = l.min(by: { abs($0.weight - want) + ($0.italic == italic ? 0 : 2) < abs($1.weight - want) + ($1.italic == italic ? 0 : 2) }) { return (f, s.name) } }; return nil }
}
