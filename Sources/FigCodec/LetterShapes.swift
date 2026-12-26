import Foundation
import CoreGraphics

/// The fill of a part of a layer, as it stands in the file, and what it shows. `style` is the shared style it follows.
struct FillData { var paints: Data?, style: Data?, shown: [Paint]
  var shows: Bool { shown.contains { $0.visible && $0.opacity > 0 } }
  func looks(like o: FillData) -> Bool { style == o.style && shown.count == o.shown.count && Swift.zip(shown, o.shown).allSatisfy { $0.looks(like: $1) } } }
/// A part of a layer that has one fill.
struct FilledPart { var shape: Shape, toPage: CGAffineTransform, size: CGSize, fill: FillData }

extension Scene {
  func fillData(_ f: [String: Data]) throws -> FillData {
    let none = try nobody(), s = f["styleIdForFill"].flatMap { $0 == none ? nil : $0 }; func paints(_ d: Data) throws -> [Paint] { try read(d) { r in try r.list { try self.paint(&$0) } } }
    let own = try f["fillPaints"].map(paints) ?? [], shared = try s.flatMap { styled(try read($0) { try self.style(&$0) }) }; return FillData(paints: f["fillPaints"], style: s, shown: shared ?? own) }
  /// Gradients of a fill for another box, so that they stay where they are. `way` leads from the new box to the old one, both one unit wide and high.
  func moved(_ paints: Data?, _ way: CGAffineTransform) throws -> Data? {
    guard let paints else { return nil }; var l = try items("Paint", paints), some = false
    for i in l.indices { let p = try read(l[i]) { try self.paint(&$0) }; if p.isGradient { l[i] = try rewrite("Paint", l[i], ["transform": matrix(way.concatenating(p.transform))]); some = true } }; return some ? encoded(list: l) : paints }
  /// From a box to another, both as units.
  static func way(from r: CGRect, _ t: CGAffineTransform, to z: CGSize) -> CGAffineTransform {
    CGAffineTransform(scaleX: r.width, y: r.height).concatenating(.init(translationX: r.minX, y: r.minY)).concatenating(t).concatenating(.init(scaleX: 1 / max(z.width, 1e-6), y: 1 / max(z.height, 1e-6))) }
  private func place(_ g: Glyph) -> CGAffineTransform { CGAffineTransform(translationX: g.position.x, y: g.position.y).rotated(by: g.rotation).scaledBy(x: g.size, y: -g.size) }
  private func ruled(_ n: Node, _ d: Decoration) -> (path: CGPath, own: Bool) { let look = n.p.ruled(d.style); if look.kind > 0 { return (Underline.path(d.rects, look.kind), look.paints != nil) }; let p = CGMutablePath(); p.addRects(d.rects); return (p, look.paints != nil) }

  // MARK: Letters
  /// One vector for every letter of a text, together in a group where the text was: https://help.figma.com/hc/en-us/articles/360047239073
  /// Every letter keeps its color and its stroke. What counts for the text as a whole, such as a shadow, goes to the group.
  func letterShapes(_ n: Node, _ s: Step) throws -> Node {
    let p = n.p, home = n.parent!, gs = p.glyphs ?? [], size = p.size ?? .zero, f = try fields("NodeChange", doc.bytes(n.index)), m = try textModel(n.index); var line = strokeLook(f); line.radius = 0
    if gs.contains(where: { !$0.emoji.isEmpty }) { throw Refusal(message: "Emoji can't be turned into shapes") }
    struct Look: Hashable { let blob: Int, size, turn: CGFloat }; var known: [Look: Settled] = [:], all: [(name: String, q: Settled, at: CGPoint, fill: [String: Data?])] = [], fills: [Int: [String: Data?]] = [:]
    func own(_ id: Int) throws -> [String: Data?] { if let v = fills[id] { return v }; let r = try m.raw[id].map { try fields("NodeChange", $0) } ?? [:], from = r["fillPaints"] != nil || r["styleIdForFill"] != nil ? r : f, v: [String: Data?] = ["fillPaints": from["fillPaints"], "styleIdForFill": from["styleIdForFill"]]; fills[id] = v; return v }
    func shape(_ c: CGPath) -> Settled? { var q = Shape(); q.look = line; q.net = Network(c.normalized(using: .winding)); guard !q.net.areas.isEmpty else { return nil }; q.net.areas[0].evenOdd = false; return Settled(q) }
    // The lines under and through the words lie below, as they are drawn.
    for d in p.decorations ?? [] { let l = ruled(n, d); guard let q = shape(l.path) else { continue }; let r = try m.raw[d.style].map { try fields("NodeChange", $0) } ?? [:], own = try l.own ? ["fillPaints": r["textDecorationFillPaints"] ?? f["textDecorationFillPaints"], "styleIdForFill": nil] : own(d.style)
      all.append(((p.lineLooks?[d.style]?.line ?? p.lineLook?.line) == 2 ? "Strikethrough" : "Underline", q, .zero, own)) }
    let starts = Array(Set(gs.map(\.char))).sorted()
    for g in gs { let k = Look(blob: g.blob, size: g.size, turn: g.rotation); if known[k] == nil, let o = outline(g.blob) { var c = g; c.position = .zero; var t = place(c); known[k] = o.copy(using: &t).flatMap(shape) }; guard let q = known[k] else { continue }
      let end = starts.first { $0 > g.char } ?? m.chars.count; var name = String.UnicodeScalarView(); if g.char < end, end <= m.chars.count { name.append(contentsOf: m.chars[g.char..<end]) }; let word = String(name).trimmingCharacters(in: .whitespacesAndNewlines)
      all.append((word.isEmpty ? "Vector" : word, q, g.position, try own(g.char < m.ids.count ? m.ids[g.char] : 0))) }
    guard !all.isEmpty else { throw Refusal(message: "There are no letters to turn into shapes") }
    let seats = all.map { l -> CGRect in let t = l.q.place(.init(translationX: l.at.x, y: l.at.y)); return CGRect(x: t.tx, y: t.ty, width: l.q.shape.unit.width, height: l.q.shape.unit.height) }, box = seats.reduce(CGRect.null) { $0.union($1) }
    let made = try record("FRAME", p.name ?? "Group", like: n, ["opacity", "blendMode", "effects", "styleIdForEffect"] + Self.seats, in: home, above: n, ["size": encoded(box.width, box.height), "transform": matrix(CGAffineTransform(translationX: box.minX, y: box.minY).concatenating(p.transform ?? .identity)),
      "frameMaskDisabled": Data([0]), "resizeToFit": Data([1])], s); note(list: made, s)
    let up = holder(made), keys = newOrders(in: made, above: nil, all.count), type = try typeID("VECTOR"), look = Self.dress.filter { !["fillPaints", "styleIdForFill", "effects", "styleIdForEffect", "opacity", "blendMode", "pathTrim"].contains($0) }; var new: [Int] = []
    var same: [String: Data?] = ["phase": Data([0]), "type": encoded(type), "visible": Data([1]), "opacity": encoded(1 as CGFloat), "strokeWeight": encoded(line.weight), "strokeAlign": encoded(line.align), "strokeJoin": encoded(line.join)]; for k in look { if let v = f[k] { same[k] = v } }
    let blurs = try [f["strokePaints"]].contains { d in try items("Paint", d).contains { try read($0) { try self.paint(&$0) }.isGradient } } && f["styleIdForStrokeFill"].map { $0 == (try? nobody()) } ?? true
    for (i, l) in all.enumerated() { let id = fresh(), way = Self.way(from: seats[i], .identity, to: size); var ch = same; ch["guid"] = encoded(guid: id); ch["parentIndex"] = parentField(up, keys[i]); var nm = Writer(); nm.string(l.name); ch["name"] = nm.d
      ch.merge(l.fill) { $1 }; if let v = l.fill["fillPaints"], let v, try fillData(l.fill.compactMapValues { $0 }).style == nil { ch["fillPaints"] = try moved(v, way) }; if blurs { ch["strokePaints"] = try moved(f["strokePaints"], way) }
      ch.merge(try pointFields(l.q, CGAffineTransform(translationX: l.at.x - box.minX, y: l.at.y - box.minY))) { $1 }; ch.merge(try widthsCopied(n, onto: l.q.shape)) { $1 }
      new.append(insert(try rewrite("NodeChange", Data([0]), ch), Head(guid: id, parent: up, order: keys[i], type: type, name: l.name), s)) }
    for (k, l) in Swift.zip(try include(new, in: made, s), all) { try redraw(shape: k, l.q.drawing) }
    try drop([n], s); return made }

  // MARK: Flatten
  /// What a layer is made of, from the bottom up, each part with its own fill: the letters of one color, the layers in a group, every copy in a repeated group.
  func filledParts(_ n: Node, _ t: CGAffineTransform) throws -> [FilledPart] {
    let p = n.p, z = p.size ?? .zero, shown = n.children.filter { $0.p.visible != false }; func one(_ q: Shape, _ f: [String: Data]) throws -> FilledPart { FilledPart(shape: q, toPage: t, size: z, fill: try fillData(f)) }
    if p.type == "TEXT", !(p.strokes ?? []).contains(where: \.visible), let table = p.styleTable, !table.isEmpty { let f = try fields("NodeChange", doc.bytes(n.index)), raw = try textModel(n.index).raw, ids = p.charStyles ?? []; var runs: [Int: CGMutablePath] = [:]
      func put(_ id: Int, _ c: CGPath, _ t: CGAffineTransform) { let k = table[id] == nil ? 0 : id; if runs[k] == nil { runs[k] = CGMutablePath() }; runs[k]!.addPath(c, transform: t) }
      for g in p.glyphs ?? [] where g.emoji.isEmpty { if let o = outline(g.blob) { put(g.char < ids.count ? ids[g.char] : 0, o, place(g)) } }; for d in p.decorations ?? [] { put(d.style, ruled(n, d).path, .identity) }
      if runs.count > 1 { return try runs.sorted { $0.key < $1.key }.compactMap { id, c in var q = try points(of: n); q.net = Network(c.normalized(using: .winding)); guard !q.net.areas.isEmpty else { return nil }; q.net.areas[0].evenOdd = false; let r = try raw[id].map { try fields("NodeChange", $0) } ?? [:]; return try one(q, r["fillPaints"] != nil || r["styleIdForFill"] != nil ? r : f) } } }
    // Frames that cut off their layers, masks and instances become one part.
    let within = CGRect(origin: .zero, size: z).insetBy(dx: -0.01, dy: -0.01), open = !n.clips || shown.allSatisfy { k in within.contains(CGRect(origin: .zero, size: k.p.size ?? .zero).applying(k.p.transform ?? .identity)) }
    if n.hasChildren, !n.isCombined, ["FRAME", "TRANSFORM"].contains(p.type ?? ""), !shown.isEmpty, open, !shown.contains(where: { $0.p.mask == true }), !(p.strokes ?? []).contains(where: \.visible) { var out: [FilledPart] = []
      if (p.fills ?? []).contains(where: \.visible) { var q = Shape(); q.net = Network(boxed(n)); q.look.weight = 0; out.append(try one(q, fields("NodeChange", doc.bytes(n.index)))) }
      for c in p.copies.map({ Copies.all($0, z) }) ?? [.identity] { for k in shown { out += try filledParts(k, (k.p.transform ?? .identity).concatenating(c).concatenating(t)) } }; return out }
    let like = n.hasChildren && !n.isCombined || p.type == "INSTANCE" ? Self.first(n) ?? n : n; return [try one(points(of: n), merged(like))] }
}
