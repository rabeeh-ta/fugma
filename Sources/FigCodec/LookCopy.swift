import Foundation
import CoreGraphics

/// How a layer looks, taken from it to be put on others: fills, strokes, effects, corners, how see-through it is, and how its text is set.
/// Its size, place, words and name are not part of it.
public final class LayerLook {
  enum Kind { case text, line, group, box }
  let kind: Kind; weak var scene: Scene?
  /// Fields as they are written in the file, and the shared styles they came from.
  var fields: [String: Data] = [:], links: [String: Data] = [:], words: [String: Data]?
  var radii: [CGFloat]?, smoothing: CGFloat = 0, weight: CGFloat = 1, side = 1, dash: [CGFloat] = [], sides: [CGFloat]?, opacity: CGFloat = 1
  init(_ k: Kind, _ s: Scene) { kind = k; scene = s }
  /// The same for a file other than the one it was taken from, where styles and variables have become plain values.
  private var parcel: Parcel?
  /// Call with the file it came from to yourself, before putting it on layers of another one.
  public func pack(_ a: Archive) throws {
    guard parcel == nil else { return }; guard let s = scene else { throw Refusal(message: "That file is closed. Open it and copy the look again") }
    let all = fields.merging(words ?? [:]) { a, _ in a }, id: GUID = 1 << 32 | 1, record = try s.rewrite("NodeChange", Data([0]), all.mapValues { .some($0) })
    parcel = try s.parcel(Scene.Copied(records: [(index: 0, bytes: record, head: Scene.Head(guid: id, parent: 0, order: "", type: 0, name: ""))], roots: []), a) }
  /// Whether it can be put on layers of `s` as it is.
  public func isFrom(_ s: Scene) -> Bool { scene === s }
  func moved(to s: Scene, _ a: Archive) throws -> LayerLook {
    if scene === s { return self }; guard let p = parcel else { throw Refusal(message: "That file is closed. Open it and copy the look again") }
    let k = LayerLook(kind, s), f = try s.fields("NodeChange", s.unpacked(p, a))
    k.fields = f.filter { fields[$0.key] != nil }; if let w = words { k.words = f.filter { w[$0.key] != nil && fields[$0.key] == nil } }
    k.radii = radii; k.smoothing = smoothing; k.weight = weight; k.side = side; k.dash = dash; k.sides = sides; k.opacity = opacity; return k }
}

extension Scene {
  private func many(_ d: Data?) -> Bool { d != nil && d != Data([0]) }
  private func kind(of n: Node) -> LayerLook.Kind { n.p.type == "TEXT" ? .text : n.p.type == "LINE" ? .line : n.isGroup ? .group : .box }

  /// Takes the look of a layer. What it has from a shared style comes along as that style and as the values.
  public func look(copied n: Node) throws -> LayerLook {
    guard !["CANVAS", "SECTION"].contains(n.p.type ?? "") else { throw Refusal(message: "Only layers have a look to copy") }
    let k = LayerLook(kind(of: n), self), f = try merged(n)
    for slot in [StyleSlot.fill, .stroke, .effect] {
      if k.kind == .group, slot != .effect || k.kind == .line && slot == .fill { continue }
      var v = f[slot.values]; if let i = styleRecord(f[slot.link]), let d = try own(i)[slot.kind == .effect ? "effects" : "fillPaints"] { v = d; k.links[slot.link] = f[slot.link] }
      k.fields[slot.values] = v ?? Data([0]) }
    // Lengths go along as large as they are drawn. What a style decides stays the style's.
    if n.insideInstance, n.isScaled { if (try? measurable(n)) == nil { k.fields["effects"] = nil; k.links["styleIdForEffect"] = nil } else if k.links["styleIdForEffect"] == nil, let e = k.fields["effects"], e != Data([0]) { k.fields["effects"] = try grow(["effects": e], by: n.grown)["effects"] } }
    if let b = f["blendMode"] { k.fields["blendMode"] = b }; if let j = f["strokeJoin"] { k.fields["strokeJoin"] = j }
    k.opacity = n.p.opacity ?? 1; k.weight = n.p.strokeWeight ?? 1; k.side = Int(n.p.strokeSide ?? 1); k.dash = n.p.dash ?? []; if n.p.sided == true { k.sides = n.p.sides }
    if k.kind == .box, n.p.type != "ELLIPSE" { let r = n.p.radii ?? [0, 0, 0, 0]; k.radii = r.count == 4 ? r : [0, 0, 0, 0]; k.smoothing = CGFloat(n.p.smoothing ?? 0) }
    if k.kind == .text {
      // Text whose letters all have the same style of their own is set in that one.
      var own = f; let m = try textModel(f); if let id = m.ids.first, id != 0, m.ids.allSatisfy({ $0 == id }), let raw = m.raw[id] {
        let e = try fields("NodeChange", raw); own = try settled(f); for (k, v) in try settled(e) { own[k] = v }; if let s = e["styleIdForText"], styleRecord(s) != nil { own["styleIdForText"] = s }
        if let p = e["fillPaints"] { k.fields["fillPaints"] = p; k.links["styleIdForFill"] = nil } }
      var w = try settled(own); if let z = n.p.fontSize { w["fontSize"] = encoded(z) }; if let t = own["textTracking"] { w["textTracking"] = t }; k.words = w
      if let l = own["styleIdForText"], styleRecord(l) != nil { k.links["styleIdForText"] = l } }
    return k
  }

  /// Puts a look on layers, as one step. Layers that can't take it stay as they were, and the reasons are given back.
  public func wear(_ look: LayerLook, on l: [Node], _ a: Archive) throws -> (step: Step, refused: [Refusal]) {
    var no: [Refusal] = []
    let s = try recorded(a) {
      let k = try look.moved(to: self, a)
      for n in l { do { _ = try step(a) { try self.give(k, to: n, $0) } } catch let r as Refusal { no.append(r) } }
      if no.count == l.count, let r = no.first { throw r } }
    return (s, no)
  }

  private func give(_ k: LayerLook, to n: Node, _ s: Step) throws {
    let to = kind(of: n); guard !["CANVAS", "SECTION"].contains(n.p.type ?? "") else { throw Refusal(message: "Sections keep their own look") }
    if to == .text, let w = k.words { try setWords(w, k, n, s) }
    // Between unlike layers only what is there goes over: a frame without a fill must not make text disappear.
    let alike = k.kind == to; var ch: [String: Data?] = [:]
    for slot in [StyleSlot.fill, .stroke, .effect] {
      guard let v = k.fields[slot.values], many(v) || alike || slot == .effect, slot == .effect || to != .group, slot != .fill || to != .line else { continue }
      if slot == .effect { if !many(v), (n.p.effects ?? []).isEmpty { continue }; try measurable(n) }
      ch[slot.values] = slot == .effect && k.links[slot.link] == nil ? try written([slot.values: v], for: n, in: n)[slot.values] ?? v : v; ch[slot.link] = .some(k.links[slot.link]) }
    if to != .text, k.fields["blendMode"] != nil || n.p.blend != nil { ch["blendMode"] = k.fields["blendMode"] ?? Data([1]) }
    let stroked = many(k.fields["strokePaints"]) && ch["strokePaints"] != nil, around = [n.parent, n].compactMap { $0 }
    let was = (radii: n.p.radii, weight: n.p.strokeWeight, sides: n.p.sides, opacity: n.p.opacity ?? 1)
    /// A variable no longer decides a number that got another value.
    func free(_ n: Node, _ was: (radii: [CGFloat]?, weight: CGFloat?, sides: [CGFloat]?, opacity: CGFloat)) throws {
      var c = Set<Int>(); if n.p.radii != was.radii { c.formUnion(Bound.corners) }; if n.p.strokeWeight != was.weight { c.insert(4) }; if (n.p.sides ?? []).map({ $0.isNaN ? -1 : $0 }) != (was.sides ?? []).map({ $0.isNaN ? -1 : $0 }) { c.formUnion([18, 19, 20, 21]) }; if n.p.opacity ?? 1 != was.opacity { c.insert(31) }
      c.formIntersection(try beneath(n)); if !c.isEmpty { try link(n, c, nil); for k in c { n.p.binds?[UInt8(k)] = nil }; if n.insideInstance, let h = n.outer { try renew(h) } } }
    func go() throws {
      note(n, s)
      if to == .text, ch["fillPaints"] != nil { try oneColour(n, s) }
      if n.isShape || to == .line {
        // Shapes in a component copy keep their outline; only their colours change.
        if !n.insideInstance {
          func set(_ e: Edit, _ differs: Bool) throws { if differs { try edit(n, e) } }
          if stroked { try set(.strokeWeight(k.weight), k.weight != n.p.strokeWeight ?? 1); if n.isShape, !n.p.centred { try set(.look(.side(k.side)), k.side != Int(n.p.strokeAlign ?? 1)) }; try set(to == .line ? .line(.dash(k.dash)) : .look(.dash(k.dash)), k.dash != n.p.dash ?? []) }
          if let r = k.radii?.max(), n.p.type != "BOOLEAN_OPERATION", n.isShape { try set(.radius(r), r != n.p.radii?.max() ?? 0) } }
      } else {
        var v = to == .group ? [:] : try lengths(k, n, stroked); if k.opacity != n.p.opacity ?? 1 { v["opacity"] = encoded(k.opacity) }
        if !v.isEmpty { try put(n, v) } }
      if n.isShape || to == .line, k.opacity != n.p.opacity ?? 1 { try edit(n, .opacity(k.opacity)) }
      if n.insideInstance { for slot in [StyleSlot.fill, .stroke, .effect] where ch.keys.contains(slot.link) && ch[slot.link]! == nil { if try merged(n)[slot.link] != nil { ch[slot.link] = try nobody() } } }
      try place(n, ch, s); try free(n, was)
      if !n.insideInstance { if n.isShape { try redraw(shape: n) } else if to == .line { try redraw(line: n) } } }
    if n.insideInstance { try go() } else { try fitted(around, s, go) }
  }
  /// Corners, and how a border is drawn, for a box or a text.
  private func lengths(_ k: LayerLook, _ n: Node, _ stroked: Bool) throws -> [String: Data?] {
    var ch: [String: Data?] = [:]; let copy = n.insideInstance || n.p.type == "INSTANCE"
    if let r = k.radii, n.isBox, n.p.type != "ELLIPSE", r != n.p.radii ?? [0, 0, 0, 0] || k.smoothing != CGFloat(n.p.smoothing ?? 0) {
      ch["cornerRadius"] = encoded(r[0]); for (q, v) in zip(["TopLeft", "TopRight", "BottomRight", "BottomLeft"], r) { ch["rectangle\(q)CornerRadius"] = encoded(v) }
      ch["rectangleCornerRadiiIndependent"] = Data([Set(r).count > 1 ? 1 : 0]); ch["cornerSmoothing"] = encoded(k.smoothing) }
    if stroked {
      ch["strokeWeight"] = encoded(k.weight); ch["strokeAlign"] = encoded(n.p.centred ? 0 : k.side)
      if k.dash != n.p.dash ?? [] { try measurable(n); ch["dashPattern"] = .some(!k.dash.isEmpty ? encoded(list: k.dash.map { encoded($0) }) : copy ? encoded(0) : nil) }
      if n.isBox {
        // A copy keeps a border per side only where its record has room for that.
        let own = k.sides.map { $0.count == 4 && (n.p.type != "INSTANCE" || Self.looks.contains("borderTopWeight")) } == true
        if own || n.p.sided == true { ch["borderStrokeWeightsIndependent"] = Data([own ? 1 : 0]) }
        if own { for (q, v) in zip(["Top", "Right", "Bottom", "Left"], k.sides!) { ch["border\(q)Weight"] = encoded(v.isNaN ? 0 : v) } }
        if n.p.type != "INSTANCE", let j = k.fields["strokeJoin"] { ch["strokeJoin"] = j } } }
    if !ch.isEmpty, n.isBox { ch["fillGeometry"] = .some(nil); ch["strokeGeometry"] = .some(nil) }
    return ch
  }
  /// Sets a whole text the way another one is. Lines under single words and links stay.
  private func setWords(_ w: [String: Data], _ k: LayerLook, _ n: Node, _ s: Step) throws {
    var m = try textModel(n); let v = w.filter { Self.textFields.contains($0.key) }
    if try settled(merged(n)).filter({ Self.textFields.contains($0.key) }) == v, m.raw.isEmpty, k.links["styleIdForText"] == m.sharedID { return }
    try clothe(&m, v, k.links["styleIdForText"], track: w["textTracking"]); try fit(n, m, s)
  }
  /// Stretches of a text let go of colours of their own.
  private func oneColour(_ n: Node, _ s: Step) throws {
    var m = try textModel(n), hit = false
    for (id, raw) in m.raw { let f = try fields("NodeChange", raw); if f["fillPaints"] != nil || f["styleIdForFill"] != nil { m.raw[id] = try rewrite("NodeChange", raw, ["fillPaints": nil as Data?, "styleIdForFill": nil as Data?]); m.styles[id]?.color = nil; hit = true } }
    if hit { try fit(n, m, s) }
  }
}
