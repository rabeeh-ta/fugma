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
/// figtool file blobs n... : the bytes of outlines and vector networks, as numbers
func blobs(_ doc: FigDocument, _ list: [Int]) {
  for n in list {
    guard let d = doc.outlineBytes(n) else { continue }; let r = [UInt8](d)
    // An outline, one part per line.
    if r.count > 9 { func f(_ i: Int) -> String { String(format: "%g", Float(bitPattern: UInt32(r[i]) | UInt32(r[i + 1]) << 8 | UInt32(r[i + 2]) << 16 | UInt32(r[i + 3]) << 24)) }
      let need = [0, 8, 8, 16, 24], names = ["close", "move", "line", "quad", "curve"]; var i = 0, out: [String] = []
      while i < r.count, Int(r[i]) < 5, i + need[Int(r[i])] < r.count { let c = Int(r[i]); i += 1; out.append(names[c] + stride(from: 0, to: need[c], by: 4).map { " " + f(i + $0) }.joined()); i += need[c] }
      if i == r.count { print("blob", n, "outline\n  " + out.joined(separator: "\n  ")); continue } }
    func u(_ i: Int) -> UInt32 { var v: UInt32 = 0; for k in 0..<4 { v |= UInt32(r[i + k]) << UInt32(8 * k) }; return v }
    var words: [String] = [], shifted: [String] = []; var i = 0
    while i + 4 <= min(r.count, 240) { let v = u(i); words.append(v < 100000 ? String(v) : String(Float(bitPattern: v))); i += 4 }
    i = 1; while i + 4 <= min(r.count, 160) { shifted.append(String(Float(bitPattern: u(i)))); i += 4 }
    print("blob", n, "bytes", r.count, "first", r.prefix(1)); print("  words", words.joined(separator: " ")); print("  after one byte", shifted.joined(separator: " ")) }
}
