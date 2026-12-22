import Foundation
import CoreGraphics
import ImageIO
import FigCodec

func save(_ im: CGImage, _ path: String) { let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil)!; CGImageDestinationAddImage(d, im, nil); CGImageDestinationFinalize(d) }
/// figtool file shot out.png scale margin page child child ... [, out.png scale margin page child ...] : one layer in its place, as it looks on the page
func shots(_ scene: Scene, _ zip: Archive, _ a: [String]) throws {
  let painter = Painter(scene, zip); var at = -1, page: Node!
  for job in a.split(separator: ",").map(Array.init) {
    let scale = CGFloat(Double(job[1])!), pad = CGFloat(Double(job[2])!), p = Int(job[3])!
    if p != at { page = try scene.page(p); at = p }
    var n: Node = page; for i in job[4...] { n = n.children[Int(i)!] }
    let r = n === page ? Painter.bounds(page) : n.pageFrame, s = min(scale, 1800 / max(r.width, r.height)), q = r.insetBy(dx: -pad, dy: -pad); painter.skipped = [:]
    let t = Date(); guard let im = painter.render(page, q, scale: s) else { print("cannot draw", job); continue }
    save(im, job[0]); print(job[0], n.p.type ?? "", "'\(n.p.name ?? "")'", "\(im.width)x\(im.height)", "at \(s)x", ms(t), painter.skipped)
  }
}
/// figtool file thumb page out.png : the part of the page shown in the file's own thumbnail, at the same size
func thumb(_ scene: Scene, _ zip: Archive, _ page: Int, _ out: String) throws {
  let meta = try JSONSerialization.jsonObject(with: zip.read("meta.json")!) as! Dict, m = meta["client_meta"] as! Dict, r = m["render_coordinates"] as! Dict, w = (m["thumbnail_size"] as! Dict).num("width")
  let q = CGRect(x: r.num("x"), y: r.num("y"), width: r.num("width"), height: r.num("height"))
  save(Painter(scene, zip).render(try scene.page(page), q, scale: w / q.width)!, out)
}
func bytes(_ im: CGImage) -> [UInt8] { [UInt8](im.dataProvider!.data! as Data) }
/// Compares two pictures of the same size. Counts pixels that differ by more than `by` in any channel.
func differing(_ a: CGImage, _ b: CGImage, by: Int) -> (count: Int, worst: Int, at: CGPoint) {
  let p = bytes(a), q = bytes(b), row = a.bytesPerRow; var n = 0, worst = 0, at = CGPoint.zero
  for y in 0..<a.height { for x in 0..<a.width { let o = y * row + x * 4; var d = 0; for k in o..<o + 3 { d = max(d, abs(Int(p[k]) - Int(q[k]))) }
    if d > by { n += 1 }; if d > worst { worst = d; at = CGPoint(x: x, y: y) } } }
  return (n, worst, at)
}
/// figtool file fidelity page : the drawing rules on made-up layers, then on real ones: do tiles agree at their edges, and does an edit redraw enough?
func fidelity(_ scene: Scene, _ zip: Archive, _ n: Int) throws {
  var bad = 0; func say(_ ok: Bool, _ s: String) { print(ok ? "pass" : "FAIL", s); if !ok { bad += 1 } }
  for (name, ok) in Painter.checks(scene, zip) { say(ok, name) }
  let page = try scene.page(n), painter = Painter(scene, zip)
  // One layer of each kind, the way it is drawn on the page.
  var found: [String: [Node]] = [:]
  func walk(_ k: Node, _ depth: Int) { guard k.p.visible != false, depth < 24 else { return }
    let f = k.pageFrame; if f.width > 8, f.height > 8, f.width < 3000, f.height < 3000 {
      for e in k.p.effects ?? [] where e.visible && e.radius > 0 || e.visible && e.type == 7 { found["effect \(e.type)\(e.extra?.progressive == true ? " progressive" : "")", default: []].append(k) }
      if k.p.mask == true { found["mask \(k.p.maskType ?? 0)", default: []].append(k.parent!) }
      if (k.p.blend ?? 0) > 1 { found["blend", default: []].append(k) } }
    for c in k.children { walk(c, depth + 1) } }
  for k in page.children { walk(k, 0) }
  for (kind, all) in found.sorted(by: { $0.key < $1.key }) { for scale: CGFloat in [0.5, 2] { for k in [all[0], all[all.count / 2]] {
    let r = k.pageFrame.insetBy(dx: -40, dy: -40), side = 200 / scale   // tiles much smaller than in the app, so that more edges are looked at
    let w = min(Int(ceil(r.width / side)), 5), h = min(Int(ceil(r.height / side)), 5), x0 = floor(r.minX / side) * side, y0 = floor(r.minY / side) * side
    guard let whole = painter.render(page, CGRect(x: x0, y: y0, width: side * CGFloat(w), height: side * CGFloat(h)).insetBy(dx: -1 / scale, dy: -1 / scale), scale: scale)?.cropping(to: CGRect(x: 1, y: 1, width: w * 200, height: h * 200)) else { continue }
    let fresh = Painter(scene, zip); var n = 0, worst = 0, where_ = ""
    for y in 0..<h { for x in 0..<w {
      let one = CGRect(x: x0 + side * CGFloat(x), y: y0 + side * CGFloat(y), width: side, height: side)
      let im = fresh.render(page, one.insetBy(dx: -1 / scale, dy: -1 / scale), scale: scale)!.cropping(to: CGRect(x: 1, y: 1, width: 200, height: 200))!, part = whole.cropping(to: CGRect(x: x * 200, y: y * 200, width: 200, height: 200))!
      let d = differing(plainCopy(im), plainCopy(part), by: 3); n += d.count; if d.worst > worst { worst = d.worst; where_ = ", tile \(x),\(y) at \(Int(d.at.x)),\(Int(d.at.y))" }
      if d.count > 4, let dir = ProcessInfo.processInfo.environment["FIG_DIFF"] { save(im, "\(dir)/d-\(k.index)-\(x)\(y)-tile.png"); save(part, "\(dir)/d-\(k.index)-\(x)\(y)-whole.png") } } }
    say(n <= w * h * 4, "\(kind) at \(scale)x, \(w * h) tiles: \(n) pixels differ, worst \(worst) of 255\(where_), layer #\(k.index)")
  } } }
  // Hide layers behind and inside soft ones: nothing may change outside the part that would be redrawn.
  for kind in ["effect 1", "effect 2", "effect 3"] { for k in (found[kind] ?? []).prefix(4) {
    var top = k; while let u = top.parent, u !== page { top = u }
    let scale: CGFloat = 1, area = k.pageFrame.insetBy(dx: -150, dy: -150)
    guard area.width * area.height < 9_000_000, let before = painter.render(page, area, scale: scale) else { continue }
    // The deepest layer drawn before this one that overlaps it, or the layer itself for shadows and layer blur.
    var target = k; if kind == "effect 3" { var c = k; while let u = c.parent { if let i = u.children.firstIndex(where: { $0 === c }), let b = u.children[..<i].last(where: { $0.p.visible != false && $0.pageFrame.intersects(k.pageFrame) }) { target = b; break }; c = u } }
    if target === k, kind == "effect 3" { continue }
    let was = scene.state(target); let r = painter.affected(target.extent.applying(target.toPage)); try scene.edit(target, .opacity(0.3))
    guard let after = painter.render(page, area, scale: scale) else { continue }; scene.restore(target, was)
    let p = bytes(before), q = bytes(after); var out = 0, changed = 0
    for y in 0..<before.height { for x in 0..<before.width { let o = y * before.bytesPerRow + x * 4
      if (0..<3).contains(where: { abs(Int(p[o + $0]) - Int(q[o + $0])) > 2 }) { changed += 1; if !r.contains(CGPoint(x: area.minX + CGFloat(x) + 0.5, y: area.minY + CGFloat(y) + 0.5)) { out += 1 } } } }
    say(out == 0, "\(kind): change under or in #\(k.index) alters \(changed) pixels, \(out) of them outside the redrawn part")
    let again = painter.render(page, area, scale: scale)!; say(differing(before, again, by: 0).count == 0, "\(kind): undo brings back the same pixels") } }
  print(bad == 0 ? "all passed" : "\(bad) failed")
}
/// The same pixels in their own memory, so rows of different pictures line up.
func plainCopy(_ im: CGImage) -> CGImage {
  let c = CGContext(data: nil, width: im.width, height: im.height, bitsPerComponent: 8, bytesPerRow: im.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
  c.interpolationQuality = .none; c.draw(im, in: CGRect(x: 0, y: 0, width: im.width, height: im.height)); return c.makeImage()!
}
/// figtool file look page depth child child ... : what is inside one layer, with overrides applied
func look(_ scene: Scene, _ a: [String]) throws {
  var n = try scene.page(Int(a[0])!); for i in a[2...] { n = n.children[Int(i)!] }
  func show(_ n: Node, _ d: Int, _ path: String) { let p = n.p, s = p.size ?? .zero, t = p.transform ?? .identity
    print(String(repeating: "  ", count: d) + path, "#\(n.index)", p.type ?? "", "'\((p.name ?? "").prefix(40))'", p.visible == false ? "HIDDEN" : "", "\(Int(s.width))x\(Int(s.height)) at \(Int(t.tx)),\(Int(t.ty))", (p.fills ?? []).filter(\.visible).map { "t\($0.type)" }, (p.effects ?? []).filter(\.visible).map { "e\($0.type)" }, p.fillGeo.map { "geo\($0.count)" } ?? "nogeo")
    if d < Int(a[1])! { for (i, k) in n.children.enumerated() { show(k, d + 1, "\(i)") } } }
  show(n, 0, a[2...].joined(separator: " "))
}
