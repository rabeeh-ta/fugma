import Foundation
import FigCodec

/// figtool file samples : how lines, pages, effects and gradients are stored in a real file
func samples(_ doc: FigDocument, _ scene: Scene) throws {
  let nc = doc.schema.index["NodeChange"]!; var lines = 0, shapes: [String: (Int, Int)] = [:], pages = 0, seen = Set<Int>()
  func count(_ k: String, _ i: Int) { shapes[k] = (shapes[k].map { $0.0 + 1 } ?? 1, shapes[k]?.1 ?? i) }
  for i in doc.nodes.indices { try autoreleasepool {
    let type = scene.kind(i)
    var names: [String] = [], fx = false, grad = false
    try doc.visit(i) { f, r in names.append(f.name)
      if f.name == "strokeCap" { count("cap \(type) \(try plain(doc.schema, f.type, &r))", i); return }
      if f.name == "vectorData" { let v = try plain(doc.schema, f.type, &r) as? Dict ?? [:]; for s in v.list("styleOverrideTable") { if let c = s["strokeCap"] { count("vertex cap \(type) \(c) {\(s.keys.sorted().joined(separator: " "))}", i) } }; return }
      guard ["effects", "fillPaints", "strokePaints"].contains(f.name) else { return }
      for _ in 0..<(try r.varuint()) {
        let v = try plain(doc.schema, f.type, &r) as? Dict ?? [:]
        if f.name == "effects" { fx = true; count("effect \(v["type"] ?? "?") {\(v.keys.sorted().joined(separator: " "))} blend \(v["blendMode"] ?? "-") blur \(v["blurOpType"] ?? "-")", i) }
        else if let t = v["type"] as? String, t.hasPrefix("GRADIENT") { grad = true; count("\(f.name) \(t) {\(v.keys.sorted().joined(separator: " "))}", i) } } }
    if type == "LINE" { lines += 1; count("LINE {\(names.sorted().joined(separator: " "))}", i) }
    if type == "CANVAS" { pages += 1; count("CANVAS {\(names.sorted().joined(separator: " "))}", i); if seen.insert(i).inserted { let k = doc.schema.defs[nc]; _ = k; print("page #\(i)", try scene.dump(node: i, skip: ["pluginData"]).prefix(700)) } }
    _ = fx; _ = grad } }
  print("lines", lines, "pages", pages); for (k, v) in shapes.sorted(by: { $0.value.0 > $1.value.0 }) { print(v.0, "first #\(v.1)", k) }
}
