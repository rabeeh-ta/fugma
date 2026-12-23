import Foundation
import CoreGraphics
import ImageIO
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
  case "bordersides":   // figtool file bordersides : how far stored border outlines reach in and out of boxes, in border widths
    let nd = doc.schema.index["NodeChange"]!; var n: [String: Int] = [:]
    for i in doc.nodes.indices { try autoreleasepool { let d = try doc.message.withUnsafeBytes { raw in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: doc.nodes[i].upperBound, pos: doc.nodes[i].lowerBound); return try plain(doc.schema, nd, &r) as! Dict }
      guard let g = d["strokeGeometry"] as? [Dict], !g.isEmpty, let z = d["size"] as? Dict, let w = d["strokeWeight"].map({ _ in d.num("strokeWeight") }), w > 0, let kind = d["type"] as? String else { return }
      var lo = CGFloat.infinity, hi = -CGFloat.infinity, inner = -CGFloat.infinity; let W = CGFloat(z.num("x")), H = CGFloat(z.num("y"))
      for q in g { guard let k = q["commandsBlob"] as? Int, let b = doc.outlineBytes(k).map([UInt8].init) else { continue }; var i = 0; let need = [0, 8, 8, 16, 24]
        while i < b.count, Int(b[i]) < 5 { let c = need[Int(b[i])]; i += 1; guard i + c <= b.count else { break }
          for o in stride(from: 0, to: c, by: 8) { func f(_ i: Int) -> CGFloat { CGFloat(Float(bitPattern: UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24)) }
            let x = f(i + o), y = f(i + o + 4); lo = min(lo, x, y, W - x, H - y); if y > H * 0.4, y < H * 0.6 || H < 30 { hi = max(hi, min(x, W - x)) }; inner = max(inner, min(x, y, W - x, H - y)) }
          i += c } }
      let own = (d["borderStrokeWeightsIndependent"] as? Bool) == true
      n["\(kind) \(d["strokeAlign"] as? String ?? "none")\(own ? " sides" : "") out \(String(format: "%.1f", -lo / CGFloat(w))) in \(String(format: "%.1f", min(inner / CGFloat(w), 9)))", default: 0] += 1 } }
    for (k, v) in n.sorted(by: { $0.value > $1.value }).prefix(60) { print(v, k) }
  case "sums":   // figtool file sums page... : a checksum of every screen's picture, to find what a change of the drawing alters
    for p in a[1...].compactMap(Int.init) { for i in try scene.emptyPage(p).1 { try autoreleasepool {
      scene.trim(); let q = Painter(scene, zip), pg = try scene.emptyPage(p).0; pg.children = [try scene.layer(i)]
      func go(_ k: Node, _ path: String) { if k.p.visible == false { return }; if k.p.type == "SECTION" { for (j, c) in k.children.enumerated() { go(c, path + " \(j)") }; return }
        let f = k.pageFrame; guard f.width > 8, f.height > 8, let im = q.render(pg, f, scale: min(1, 1000 / max(f.width, f.height))) else { return }
        var h: UInt64 = 0xcbf29ce484222325; for b in bytes(im) { h = (h ^ UInt64(b)) &* 0x100000001b3 }; print(p, path, String(h, radix: 16), "#\(k.index)") }
      let at = try scene.emptyPage(p).1.firstIndex(of: i)!; go(pg.children[0], "\(at)") } } }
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
/// figtool pictures one.png other.png [out.png] : where two pictures differ, by blocks of 40 pixels, and a picture of the differences made stronger
func pictures(_ a: String, _ b: String, _ out: String?) throws {
  func load(_ p: String) -> CGImage? { CGImageSourceCreateWithURL(URL(fileURLWithPath: p) as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }.map(plainCopy) }
  guard let x = load(a), let y = load(b), x.width == y.width, x.height == y.height else { print("sizes differ or not readable"); return }
  let p = bytes(x), q = bytes(y), row = x.bytesPerRow; var levels = [Int](repeating: 0, count: 256), blocks: [Int: Int] = [:]
  var d = [UInt8](repeating: 255, count: p.count)
  for v in 0..<x.height { for u in 0..<x.width { let o = v * row + u * 4; var m = 0; for k in 0..<3 { let e = abs(Int(p[o + k]) - Int(q[o + k])); m = max(m, e); d[o + k] = UInt8(max(0, 255 - e * 8)) }; levels[m] += 1; if m > 8 { blocks[v / 40 * 1000 + u / 40, default: 0] += 1 } } }
  print("same:", levels[0], "| by 1-2:", levels[1] + levels[2], "| 3-8:", levels[3...8].reduce(0, +), "| more:", levels[9...].reduce(0, +), "| worst", levels.lastIndex { $0 > 0 } ?? 0)
  if !blocks.isEmpty { print("blocks (x,y):", blocks.keys.sorted().prefix(40).map { "\($0 % 1000 * 40),\($0 / 1000 * 40)" }.joined(separator: " ")) }
  if let out, let g = CGDataProvider(data: Data(d) as CFData), let im = CGImage(width: x.width, height: x.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row, space: x.colorSpace!, bitmapInfo: x.bitmapInfo, provider: g, decode: nil, shouldInterpolate: false, intent: .defaultIntent) { save(im, out) }
}
