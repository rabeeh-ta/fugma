import Foundation
import CoreGraphics
import FigCodec

/// Tools for checking by eye that designs look as they were made.
func looks(_ doc: FigDocument, _ scene: Scene, _ zip: Archive, _ a: [String]) throws -> Bool {
  switch a[0] {
  case "screens": try screens(scene)
  case "emoji": try emoji(doc, scene)
  case "paintkinds": try paintKinds(doc)
  case "patterncheck":
    let all = try Painter.patternChecks(scene, zip); for (n, ok) in all { print(ok ? "pass" : "FAIL", n) }
    print(all.allSatisfy(\.1) ? "all passed" : "\(all.filter { !$0.1 }.count) failed")
  case "closeup": try closeup(scene, zip, Array(a[1...]))
  default: return false }
  return true
}
/// figtool file screens : every top layer, looking through sections, with its path and how much it holds
private func screens(_ scene: Scene) throws {
  for p in scene.pages.indices { try autoreleasepool {
    let page = try scene.page(p); print("page \(p)", scene.heads[scene.pages[p]].name)
    func count(_ n: Node) -> (all: Int, kinds: Set<String>) { var c = 1, k = Set<String>(); guard n.p.visible != false else { return (0, []) }
      for f in (n.p.fills ?? []) + (n.p.strokes ?? []) where f.visible { if f.type > 0 { k.insert("fill\(f.type)") } }
      for e in n.p.effects ?? [] where e.visible { k.insert("effect\(e.type)") }
      if n.p.mask == true { k.insert("mask") }; if (n.p.opacity ?? 1) < 1 { k.insert("fade") }; if (n.p.blend ?? 0) > 1 { k.insert("blend") }; if (n.p.glyphs ?? []).contains(where: { !$0.emoji.isEmpty }) { k.insert("emoji") }
      for x in n.children { let r = count(x); c += r.all; k.formUnion(r.kinds) }; return (c, k) }
    func show(_ n: Node, _ path: String) { guard n.p.visible != false else { return }
      if n.p.type == "SECTION" { for (i, k) in n.children.enumerated() { show(k, path + " \(i)") }; return }
      let s = n.p.size ?? .zero, r = count(n); if r.all > 40 { print(path, "'\(n.p.name ?? "")'", "\(Int(s.width))x\(Int(s.height))", r.all, r.kinds.sorted().joined(separator: " "), separator: "\t") } }
    for (i, k) in page.children.enumerated() { show(k, "\(p) \(i)") } }; scene.trim() }
}
/// figtool file emoji : letters drawn as emoji, with the room the file gives them
private func emoji(_ doc: FigDocument, _ scene: Scene) throws {
  let nd = doc.schema.index["NodeChange"]!; var seen = 0
  func walk(_ any: Any, _ node: Int, _ text: String?) {
    if let d = any as? Dict {
      if let gs = d["glyphs"] as? [Dict] { for (i, g) in gs.enumerated() { if let e = g["emojiCodePoints"] as? [Int], !e.isEmpty { seen += 1
        let p = g["position"] as? Dict ?? [:], next = i + 1 < gs.count ? (gs[i + 1]["position"] as? Dict).map { "\($0.num("x")),\($0.num("y"))" } ?? "" : "end"
        print("#\(node)", e.map { String($0, radix: 16) }.joined(separator: " "), "size \(g.num("fontSize")) at \(p.num("x")),\(p.num("y")) advance \(g.num("advance")) next \(next)", "outline \(g["commandsBlob"] ?? "none")", scene.heads[node].type) } } }
      for v in d.values { walk(v, node, text) }
    } else if let l = any as? [Any] { for v in l where v is Dict || v is [Any] { walk(v, node, text) } } }
  for i in doc.nodes.indices { try autoreleasepool { walk(try doc.message.withUnsafeBytes { raw in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: doc.nodes[i].upperBound, pos: doc.nodes[i].lowerBound); return try plain(doc.schema, nd, &r) }, i, nil) } }
  print("emoji stored:", seen)
}
/// figtool file paintkinds : every paint anywhere in the file, in layers, overrides, styles and text, by type
private func paintKinds(_ doc: FigDocument) throws {
  let nd = doc.schema.index["NodeChange"]!; var n: [String: Int] = [:]
  func walk(_ d: Dict, _ key: String) {
    for (k, v) in d { if let l = v as? [Dict] { for x in l { if k.hasSuffix("Paints") || k == "paints" { n["\(k) \(x["type"] as? String ?? "SOLID")", default: 0] += 1 }; walk(x, k) } } else if let x = v as? Dict { if k == "paint" { n["paint \(x["type"] as? String ?? "SOLID")", default: 0] += 1 }; walk(x, k) } }
    if d["patternSpacing"] != nil || d["patternTileType"] != nil { n["has pattern settings", default: 0] += 1 } }
  for i in doc.nodes.indices { try autoreleasepool { walk(try doc.message.withUnsafeBytes { raw in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: doc.nodes[i].upperBound, pos: doc.nodes[i].lowerBound); return try plain(doc.schema, nd, &r) as! Dict }, "") } }
  for (k, v) in n.sorted(by: { $0.key < $1.key }) { print(v, k, separator: "\t") }
  print("records read:", doc.nodes.count)
}
/// figtool file closeup out.png scale x y w h page child child ... [, ...] : part of one layer as it looks on the page. A width of 0 takes all of it.
private func closeup(_ scene: Scene, _ zip: Archive, _ a: [String]) throws {
  let painter = Painter(scene, zip); var at = -1, page: Node!
  for job in a.split(separator: ",").map(Array.init) {
    let v = job[1...5].map { CGFloat(Double($0)!) }, p = Int(job[6])!; if p != at { page = try scene.page(p); at = p }
    var n: Node = page; for i in job[7...] { n = n.children[Int(i)!] }
    let f = n.pageFrame, r = v[3] == 0 ? f : CGRect(x: f.minX + v[1], y: f.minY + v[2], width: v[3], height: v[4]); painter.skipped = [:]
    guard let im = painter.render(page, r, scale: v[0]) else { print("cannot draw", job); continue }
    save(im, job[0]); print(job[0], "\(Int(f.width))x\(Int(f.height))", painter.skipped) }
}
