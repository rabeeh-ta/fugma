import Foundation
import CoreGraphics

/// Checks for lists, trimmed lines and shared styles that compare with what the file itself holds. Prints numbers and places, never words or names.
public func styleTool(_ a: [String], _ zip: Archive, _ doc: FigDocument, _ scene: Scene) throws {
  if a.count > 3, a[2] == "styletest" { try stylesTest(URL(fileURLWithPath: a[3]), zip, scene, a.count > 4 ? Int(a[4])! : 0) }
  // Lays out every text with a list or a trimmed line height again and compares each letter with the file.
  guard a.count > 2, a[2] == "listcompare" else { return }
  let types = scene.typeNames; var all = 0, missing = 0, exact = 0, off: [(Int, String)] = [], lists = 0
  for i in doc.nodes.indices where types[Int(doc.columns.type[i])] == "TEXT" {
    let f = try scene.fields("NodeChange", doc.bytes(i)), m = try scene.textModel(f); let list = m.paras.contains { $0.kind != 0 }; guard list || m.snug, let old = f["derivedTextData"] else { continue }
    all += 1; if list { lists += 1 }; guard let l = TextLayout(m) else { missing += 1; continue }
    let d = try scene.fields("DerivedTextData", old), g = try scene.items("Glyph", d["glyphs"]).map { g -> (CGPoint, Int?, CGFloat) in let q = try scene.fields("Glyph", g)
      return (try q["position"].map { try scene.read($0) { try $0.point() } } ?? .zero, try q["firstCharacter"].map { try scene.read($0) { try $0.varuint() } }, try q["advance"].map { try scene.read($0) { try $0.float() } } ?? 0) }
    let size = try d["layoutSize"].map { try scene.read($0) { try $0.point() } } ?? .zero, mine = l.marks.filter { $0.emoji.isEmpty }
    var bad = 0, worst: CGFloat = 0
    if mine.count != g.count { off.append((i, "letters \(mine.count) for \(g.count)")); continue }
    for (x, y) in zip2(mine, g) { let e = max(abs(x.at.x - y.0.x), abs(x.at.y - y.0.y)); worst = max(worst, e); if e > 0.02 || (x.lead ? nil : x.char) != y.1 { bad += 1 } }
    if abs(size.x - l.content.width) > 0.01 || abs(size.y - l.content.height) > 0.01 { off.append((i, "size \(l.content) for \(size)")) }
    else if bad > 0 { off.append((i, "\(bad) of \(g.count) letters, up to \(String(format: "%.3f", worst)), auto \(m.autoSize) lists \(list) trimmed \(m.snug)")) } else { exact += 1 } }
  print("texts with lists or trimmed lines: \(all) (\(lists) with lists), as in the file: \(exact), font missing: \(missing), different: \(off.count)"); for o in off.prefix(20) { print("  #\(o.0)", o.1) }
  exit(off.count > all / 10 ? 1 : 0)
}
private func zip2<A, B>(_ a: [A], _ b: [B]) -> [(A, B)] { a.indices.map { (a[$0], b[$0]) } }
