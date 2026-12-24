import Foundation
import CoreGraphics
import FigCodec

/// figtool file painttest out.fig : effects, gradients and lines, what each change writes, export and reopen
func paintTest(_ zip: Archive, _ doc: FigDocument, _ scene: Scene, _ out: String) throws {
  let t = Arranging.Tally(), every = Set(doc.schema.defs[doc.schema.index["NodeChange"]!].fields.map(\.name))
  func text(_ i: Int) -> [String: String] { ((try? scene.fields(i, every)) ?? [:]).mapValues { "\($0 as? NSObject ?? NSNull())" } }
  var steps: [Step] = [], touched: Set<String> = []
  func apply(_ what: String, _ l: [Node], _ e: [Edit], _ only: [String]) throws {
    let was = l.map { text($0.index) }, s = try scene.change(l.map { ($0, e) }); steps.append(s)
    let k = Set(Swift.zip(l, was).flatMap { n, a in let b = text(n.index); return Set(a.keys).union(b.keys).filter { a[$0] != b[$0] } }); t.check("\(what) writes \(k.sorted().joined(separator: ", "))", k.isSubset(of: only)); l.forEach { touched.insert(Scene.name(scene.guid(of: $0.index))) } }
  func find(_ what: String, _ f: (Node) -> Bool) -> Node? {
    for p in scene.pages.indices { guard let page = try? scene.page(p) else { continue }; var hit: Node?
      func go(_ n: Node, _ d: Int) { if hit != nil || d > 6 || n.insideInstance { return }; for k in n.children where !k.insideInstance { if !touched.contains(Scene.name(scene.guid(of: k.index))), k.p.type != "INSTANCE", scene.obstacle(k) == nil, f(k) { hit = k; return }; go(k, d + 1) } }
      go(page, 0); if let hit { print(what, "on layer", hit.index); return hit } }
    print("none with", what); return nil }
  let box = { (n: Node) in ["FRAME", "ROUNDED_RECTANGLE", "RECTANGLE", "ELLIPSE"].contains(n.p.type ?? "") }
  if let a = find("no effects", { box($0) && $0.p.effects?.isEmpty != false }) {
    for k in EffectChange.order { try apply("add \(EffectChange.names[k]!)", [a], [.effect(.add(k))], ["effects"]) }; t.check("every kind of effect", a.p.effects?.map(\.type) == EffectChange.order)
    try apply("numbers", [a], [.effect(.offset(0, x: 3, y: nil)), .effect(.offset(0, x: nil, y: 9)), .effect(.radius(0, 21)), .effect(.spread(0, 2)), .effect(.color(0, [1, 0, 0])), .effect(.alpha(0, 0.4))], ["effects"])
    let e = a.p.effects![0]; t.check("numbers kept", e.offset == CGPoint(x: 3, y: 9) && e.radius == 21 && e.spread == 2 && e.color[0] == 1 && abs(e.color[3] - 0.4) < 1e-6)
    try apply("hide and remove", [a], [.effect(.visible(1, false)), .effect(.remove(2))], ["effects"]); t.check("one fewer, one hidden", a.p.effects?.count == EffectChange.order.count - 1 && a.p.effects?[1].visible == false) }
  if let a = find("a shadow", { $0.p.effects?.contains { $0.type < 2 } == true }), let i = a.p.effects!.firstIndex(where: { $0.type < 2 }) { let was = a.p.effects!; try apply("move a real shadow", [a], [.effect(.offset(i, x: 7, y: nil))], ["effects"])
    t.check("the rest is kept", a.p.effects!.count == was.count && a.p.effects![i].color == was[i].color && a.p.effects![i].radius == was[i].radius) }
  if let a = find("a colour", { box($0) && $0.p.fills?.count == 1 && $0.p.fills![0].type == 0 }) {
    let c = a.p.fills![0].color
    for k in 1...4 { try apply("to kind \(k)", [a], [.paint(.fills, .kind(0, k))], ["fillPaints", "styleIdForFill"]) }; t.check("colour kept", a.p.fills![0].stops.first.map { Array($0.0.prefix(3)) == Array(c.prefix(3)) } == true)
    try apply("stops", [a], [.paint(.fills, .stops(0, [([1, 0, 0, 1], 0), ([0, 1, 0, 0.5], 0.3), ([0, 0, 1, 1], 1)]))], ["fillPaints", "styleIdForFill"])
    var g = GradientLine(a.p.fills![0]); g.turn(a.p.size!, to: CGPoint(x: 0.9, y: 0.8)); try apply("handles", [a], [.paint(.fills, .transform(0, g.transform(4)!))], ["fillPaints", "styleIdForFill"])
    let h = GradientLine(a.p.fills![0]); t.check("handles come back", hypot(h.to.x - 0.9, h.to.y - 0.8) < 1e-4 && hypot(h.side.x - g.side.x, h.side.y - g.side.y) < 1e-4) }
  if let a = find("a colour to and fro", { box($0) && $0.p.fills?.count == 1 && $0.p.fills![0].type == 0 }) { let c = a.p.fills![0].color
    try apply("there and back", [a], [.paint(.fills, .kind(0, 1)), .paint(.fills, .kind(0, 0))], ["fillPaints", "styleIdForFill"]); t.check("same colour again", Array(a.p.fills![0].color.prefix(3)) == Array(c.prefix(3)) && a.p.fills![0].type == 0) }
  if let a = find("a real gradient", { $0.p.fills?.contains { $0.isGradient } == true }), let i = a.p.fills!.firstIndex(where: \.isGradient) { var s = a.p.fills![i].stops; let m = a.p.fills![i].transform; s[0].1 = 0.1
    try apply("a real stop", [a], [.paint(.fills, .stops(i, s))], ["fillPaints", "styleIdForFill"]); t.check("direction kept", a.p.fills![i].transform == m) }
  if let a = find("a stroke", { box($0) && $0.p.strokes?.count == 1 && $0.p.strokes![0].type == 0 }) { try apply("stroke to a gradient", [a], [.paint(.strokes, .kind(0, 1))], ["strokePaints", "styleIdForStrokeFill", "fillGeometry", "strokeGeometry"]) }
  if let a = find("a real line", { $0.p.type == "LINE" && ($0.p.strokeWeight ?? 0) > 0 }) { let w = a.p.size!.width
    // What the file already has for its own lines, next to what Tern would write.
    if let was = Painter(scene, zip).storedOutline(a) { let o = Scene.lineOutline(a, scene).boundingBox, q = was.boundingBox; print("real outline", q, "ours", o); t.check("same outline as the file", abs(o.minX - q.minX) < 0.1 && abs(o.maxX - q.maxX) < 0.1 && abs(o.minY - q.minY) < 0.1 && abs(o.maxY - q.maxY) < 0.1) }
    try apply("weight of a line", [a], [.strokeWeight(3)], ["strokeWeight", "strokeGeometry", "borderStrokeWeightsIndependent"]); try apply("different ends", [a], [.line(.caps(start: 14, end: 3))], ["strokeCap", "strokeGeometry", "vectorData"])
    t.check("ends read back", scene.caps(a.index) == (14, 3) && a.p.size!.width == w); try apply("equal ends", [a], [.line(.caps(start: 1, end: 1))], ["strokeCap", "strokeGeometry", "vectorData"]); t.check("equal ends read back", scene.caps(a.index) == (1, 1)) }
  // Every line in the file, next to what Tern would draw for it.
  var fit = 0, off: [String: Int] = [:]; let eyes = Painter(scene, zip)
  for p in scene.pages.indices { guard let q = try? scene.page(p) else { continue }
    func go(_ n: Node) { if n.p.type == "INSTANCE" { return }
      if n.p.type == "LINE", let was = eyes.storedOutline(n) { let a = was.boundingBoxOfPath, b = Scene.lineOutline(n, scene).boundingBoxOfPath
        if abs(a.minX - b.minX) + abs(a.maxX - b.maxX) + abs(a.minY - b.minY) + abs(a.maxY - b.maxY) < 0.2 { fit += 1 } else { off["\(a) not \(b) dash \(n.p.dash ?? []) cap \(n.p.strokeCap ?? 0)", default: 0] += 1 } }
      n.children.forEach(go) }; go(q) }
  print("lines drawn as the file has them", fit, "others", off.values.reduce(0, +)); off.sorted { $0.value > $1.value }.prefix(6).forEach { print("   ", $1, $0) }
  let page = try scene.page(0); var made: [Node] = []
  steps.append(try scene.recorded { made.append(try scene.createLine(in: page, from: CGPoint(x: 0, y: 0), to: CGPoint(x: 300, y: 0))); made.append(try scene.createLine(in: page, from: CGPoint(x: 10, y: 10), to: CGPoint(x: -110, y: 170), end: .arrow)) })
  let e = Scene.ends(made[1]); t.check("ends of a slanted line", hypot(e.0.x - 10, e.0.y - 10) < 1e-3 && hypot(e.1.x + 110, e.1.y - 170) < 1e-3); t.check("its length", abs(made[1].p.size!.width - 200) < 1e-3)
  let names = made.map { Scene.name(scene.guid(of: $0.index)) }
  try scene.export(from: zip, to: URL(fileURLWithPath: out)); let d2 = try FigDocument(canvas: Archive(URL(fileURLWithPath: out)).read("canvas.fig")!), s2 = try Scene(d2), again = try s2.page(0).children.filter { names.contains(Scene.name(s2.guid(of: $0.index))) }
  t.check("lines reopened", again.count == 2 && again[1].p.type == "LINE" && s2.caps(again[1].index) == (0, 3) && again[1].p.strokeGeo?.count == 1); print("touched", touched.count, "layers, added", names.count)
  for s in steps.reversed() { _ = scene.revert(s) }; t.check("nothing left to export", !doc.hasChanges); print("ok", t.ok, "failed", t.bad)
}
