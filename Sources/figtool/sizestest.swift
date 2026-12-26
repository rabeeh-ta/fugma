import Foundation
import CoreGraphics
import ImageIO
import CryptoKit
import FigCodec

/// figtool file sizesurvey : how constraints, fixed proportions, dashes, eased corners and image fills are stored. Counts and field names only.
func sizeSurvey(_ doc: FigDocument, _ scene: Scene, _ zip: Archive) throws {
  var c: [String: (Int, Int)] = [:]; func add(_ k: String, _ i: Int) { c[k] = ((c[k]?.0 ?? 0) + 1, c[k]?.1 ?? i) }
  let nd = doc.schema.index["NodeChange"]!
  for i in doc.nodes.indices { try autoreleasepool {
    let n = try doc.message.withUnsafeBytes { raw in var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: doc.nodes[i].upperBound, pos: doc.nodes[i].lowerBound); return try plain(doc.schema, nd, &r) as! Dict }, t = n["type"] as? String ?? "?"
    for k in ["fillPaints", "strokePaints"] { for p in n.list(k) where p["type"] as? String == "IMAGE" {
      add("image \(p["imageScaleMode"] ?? "unset") {\(p.keys.filter { $0 != "type" }.sorted().joined(separator: " "))}", i)
      if let r = p["rotation"] { add("image \(p["imageScaleMode"] ?? "unset") rotation \(r)", i) }
      if let f = p["paintFilter"] as? Dict { add("filter {\(f.keys.sorted().joined(separator: " "))}", i) }
      if let m = p["image"] as? Dict { add("image field {\(m.keys.sorted().joined(separator: " "))} thumbnail {\((p["imageThumbnail"] as? Dict ?? [:]).keys.sorted().joined(separator: " "))}", i) } } }
    // What a scaled copy keeps on its own record, next to its component's.
    if t == "INSTANCE", let d = n["symbolData"] as? Dict, let k = d["uniformScaleFactor"] as? Double, k != 1 { add("scaled copy", i); print("scaled", i, k, "stroke", n["strokeWeight"] ?? "-", "radius", n["cornerRadius"] ?? "-", "gap", n["stackSpacing"] ?? "-", "of", (try? scene.layer(i)).flatMap { scene.component(of: $0) }.flatMap { try? scene.layer($0) }.map { "\($0.p.strokeWeight ?? 0) \($0.p.radii ?? []) \($0.p.gap ?? 0)" } ?? "-") }
    if n["targetAspectRatio"] != nil || n["proportionsConstrained"] != nil { let z = (n["targetAspectRatio"] as? Dict)?["value"] as? Dict, s = n["size"] as? Dict; let same = z.flatMap { z in s.map { s in abs(z.num("x") * s.num("y") - z.num("y") * s.num("x")) < 0.01 * max(1, z.num("x") * s.num("y")) } }
      add("ratio \(z == nil ? "none" : z?.num("x") == s?.num("x") ? "is the size" : "another size") fits \(same.map(String.init) ?? "-") constrained \(n["proportionsConstrained"] ?? "unset")", i); add("ratio on \(t)", i) }
    if n.num("cornerSmoothing") > 0 { add("smooth \(n["cornerSmoothing"]!) radius independent \(n["rectangleCornerRadiiIndependent"] ?? "unset") outline \(n["fillGeometry"] != nil)", i) }
    if let d = n["dashPattern"] as? [Any], !d.isEmpty { add("dash \(d) \(t) cap \(n["strokeCap"] ?? "unset") dashCap \(n["strokeDashCap"] ?? "unset") align \(n["strokeAlign"] ?? "unset") outline \(n["strokeGeometry"] != nil)", i) }
    for k in ["horizontalConstraint", "verticalConstraint"] { if let v = n[k] { add("\(k) \(v)", i) } } } }
  var same = 0, other = 0, kinds: [String: Int] = [:]
  for name in zip.entries.keys where name.hasPrefix("images/") { try autoreleasepool { guard let d = try zip.view(name) else { return }
    if Insecure.SHA1.hash(data: d).map({ String(format: "%02x", $0) }).joined() == name.dropFirst(7) { same += 1 } else { other += 1 }
    let s = CGImageSourceCreateWithData(d as CFData, nil); kinds[s.flatMap(CGImageSourceGetType) as String? ?? "?", default: 0] += 1 } }
  print("pictures named after their sha1: \(same), others \(other), kinds \(kinds)")
  for (k, v) in c.sorted(by: { ($0.key.prefix(6), $1.value.0) < ($1.key.prefix(6), $0.value.0) }) { print(v.0, "#\(v.1)", k) }
}

/// A picture to place, made here: four colours, one in each quarter, so that turning and cropping can be told apart.
private func sample(_ w: Int, _ h: Int, _ kind: String, clear: Bool = false) -> Data {
  let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: (clear ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue)!
  for (i, v) in [[1, 0, 0], [0, 1, 0], [0, 0, 1], [1, 1, 0]].enumerated() as EnumeratedSequence<[[CGFloat]]> { c.setFillColor(CGColor(srgbRed: v[0], green: v[1], blue: v[2], alpha: 1))     // top: red, green; bottom: blue, yellow
    if !clear || i > 0 { c.fill(CGRect(x: i % 2 * w / 2, y: i < 2 ? h / 2 : 0, width: w / 2, height: h / 2)) } }
  let d = NSMutableData(), o = CGImageDestinationCreateWithData(d, kind as CFString, 1, nil)!; CGImageDestinationAddImage(o, c.makeImage()!, nil); CGImageDestinationFinalize(o); return d as Data }
/// The colour at a place of a picture, 0 to 1 from the top left, as a letter.
private func dot(_ im: CGImage?, _ x: Double, _ y: Double) -> [UInt8] {
  guard let im else { return [] }; var d = [UInt8](repeating: 0, count: 4); let c = CGContext(data: &d, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  c.draw(im, in: CGRect(x: -x * Double(im.width), y: -(1 - y) * Double(im.height), width: Double(im.width), height: Double(im.height))); return d }
private func hue(_ im: CGImage?, _ x: Double, _ y: Double) -> String {
  let d = dot(im, x, y); if d.isEmpty { return "?" }
  if d[3] < 128 { return "-" }; return d[0] > 128 ? d[1] > 128 ? "Y" : "R" : d[1] > 128 ? "G" : d[2] > 128 ? "B" : "k" }

/// figtool folder sizestest : what layers follow, limits, proportions, dashes, eased corners, pictures and scaling, each made, changed, taken back, exported, opened again and compared
func sizesTest(_ dir: URL) throws {
  var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  func refuses(_ w: String, _ f: () throws -> Void) { do { try f(); check(w, false) } catch { check(w, error is Refusal) } }
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("sizes.fig"), v = dir.appendingPathComponent("sizes out.fig"); defer { for f in [u, v] { try? FileManager.default.removeItem(at: f) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
  func make(_ t: String, _ n: String, _ q: Node, _ f: CGRect) throws -> Node { var o: Node!; _ = try s.recorded { o = try s.create(t, name: n, in: q, frame: f) }; return o }
  func at(_ n: Node) -> [Int] { let f = CGRect(origin: .zero, size: n.p.size ?? .zero).applying(n.p.transform ?? .identity); return [f.minX, f.minY, f.width, f.height].map { Int(($0 * 100).rounded()) } }
  func hundred(_ v: CGFloat...) -> [Int] { v.map { Int(($0 * 100).rounded()) } }
  func near(_ a: CGFloat?, _ b: CGFloat) -> Bool { abs((a ?? -1e9) - b) < 0.001 }
  var todo: [(String, (Node) -> Bool)] = []      // looked at again in the exported file
  func both(_ w: String, _ n: Node, _ f: @escaping (Node) -> Bool) { check(w, f(n)); todo.append((n.p.name! + ": " + w, f)) }
  func back(_ w: String, _ n: Node, _ q: Step, _ f: () -> Bool) { let again = s.revert(q, g.archive); check(w + " taken back", f()); _ = s.revert(again, g.archive) }

  // What layers follow when their frame grows from 200 by 100 to 300 by 200.
  let home = try make("FRAME", "Home", p, r(0, 0, 200, 100)); var kids: [Node] = []
  for k in 0...4 { let n = try make("ROUNDED_RECTANGLE", "Follows \(k)", home, r(20, 10, 60, 40)); kids.append(n); _ = try s.change([(n, [.flow(.hold(across: k, down: k))])]) }
  check("kinds are kept", kids.map { $0.hold(0) } == [0, 1, 2, 3, 4] && kids.map { $0.hold(1) } == [0, 1, 2, 3, 4]); check("can be held", kids.allSatisfy(\.holdable) && !home.holdable)
  let grown = try s.change([(home, [.resize(CGSize(width: 300, height: 200))])]), want = [hundred(20, 10, 60, 40), hundred(70, 60, 60, 40), hundred(120, 110, 60, 40), hundred(20, 10, 160, 140), hundred(30, 20, 90, 80)]
  back("resizing the frame", home, grown) { kids.allSatisfy { at($0) == hundred(20, 10, 60, 40) } }
  for (n, w) in Swift.zip(kids, want) { both("follows its frame", n) { at($0) == w } }
  // A group and a combined shape follow through the layers in them, also a group in a group: one that is held left and one that is held right move apart.
  do { let base = try make("FRAME", "Bundles", p, r(0, 600, 200, 100)); func dot(_ t: String, _ x: CGFloat, _ y: CGFloat, _ k: Int) throws -> Node { let n = try make("ROUNDED_RECTANGLE", t, base, r(x, y, 20, 20)); _ = try s.change([(n, [.flow(.hold(across: k, down: k))])]); return n }
    let left = try dot("Left", 10, 10, 0), right = try dot("Right", 50, 40, 2), mid = try dot("Middle", 90, 40, 1), one = try dot("One", 100, 10, 4), two = try dot("Two", 110, 20, 4)
    let inner = try s.group([right, mid], frame: false).1, outer = try s.group([left, inner], frame: false).1, both2 = try s.combine([one, two], .union).1; func on(_ n: Node) -> [Int] { let f = n.pageFrame; return hundred(f.minX - base.pageFrame.minX, f.minY - base.pageFrame.minY, f.width, f.height) }
    check("held through the group", left.holdable && right.holdable && outer.holdable && one.holdable); check("as they are", on(outer) == hundred(10, 10, 100, 50) && on(both2) == hundred(100, 10, 30, 30), "\(on(outer)) \(on(both2))"); let was = [left, right, mid, inner, outer, one, two, both2].map(on)
    let st = try s.change([(base, [.resize(CGSize(width: 300, height: 200))])])
    check("the layers of a group follow the frame", on(left) == hundred(10, 10, 20, 20) && on(right) == hundred(150, 140, 20, 20) && on(mid) == hundred(140, 90, 20, 20), "\(on(left)) \(on(right)) \(on(mid))"); check("and the groups are the boxes around them", on(inner) == hundred(140, 90, 30, 70) && on(outer) == hundred(10, 10, 160, 150), "\(on(inner)) \(on(outer))")
    check("a combined shape grows in proportion", on(both2) == hundred(150, 20, 45, 60) && on(two) == hundred(165, 40, 30, 40), "\(on(both2)) \(on(two))"); let again = s.revert(st, g.archive); check("one undo", [left, right, mid, inner, outer, one, two, both2].map(on) == was); _ = s.revert(again, g.archive)
    let fresh = try s.layer(base.index); func tell(_ n: Node) -> String { "\(n.p.name ?? "") \(hundred(n.p.transform?.tx ?? 0, n.p.transform?.ty ?? 0, n.p.size?.width ?? 0, n.p.size?.height ?? 0)) " + n.children.map(tell).joined() }; check("written as shown", tell(fresh) == tell(base), "\n\(tell(fresh))\n\(tell(base))")
    _ = try s.change([(outer, [.flow(.hold(across: 3, down: 0))])]); check("a constraint on a group goes to its layers", [left, right, mid].allSatisfy { $0.hold(0) == 3 && $0.hold(1) == 0 } && outer.hold(0) == 0 && inner.hold(0) == 0) }
  // Limits and proportions.
  let row = try make("FRAME", "Row", p, r(400, 0, 200, 100)); _ = try s.change([(row, [.flow(.start)])]); _ = try s.change([(row, [.flow(.size(0, .fixed)), .flow(.size(1, .fixed)), .flow(.limits(0, least: 120, most: 400)), .flow(.limits(1, least: nil, most: 150))])])
  _ = try s.change([(row, [.resize(CGSize(width: 900, height: 900))])]); check("largest size", at(row)[2...] == hundred(400, 150)[...], "\(at(row))"); _ = try s.change([(row, [.resize(CGSize(width: 5, height: 60))])]); both("smallest size", row) { at($0)[2...] == hundred(120, 60)[...] }
  // ⌃ while resizing: the lock doesn't count for that once, stays on, and holds the new sides from then on.
  let once = try make("ROUNDED_RECTANGLE", "Once", p, r(400, 700, 100, 40)); _ = try s.change([(once, [.look(.locked(true))])]); let freed = try s.change([(once, [.look(.locked(false)), .resize(CGSize(width: 160, height: 50)), .look(.locked(true))])])
  check("a locked ratio let go for one change", once.p.size == CGSize(width: 160, height: 50) && once.proportions == CGSize(width: 160, height: 50), "\(once.p.size!) \(String(describing: once.proportions))"); _ = try s.change([(once, [.resize(CGSize(width: 320, height: 50))])]); check("and it holds the new sides", once.p.size == CGSize(width: 320, height: 100), "\(once.p.size!)")
  check("within the limits all the same", s.allowed(once, CGSize(width: 90, height: 70), loose: true) == CGSize(width: 90, height: 70) && s.allowed(once, CGSize(width: 90, height: 100)) == CGSize(width: 90, height: 28.125)); _ = freed
  let shape = try make("ROUNDED_RECTANGLE", "Kept", p, r(400, 300, 200, 100)), lock = try s.change([(shape, [.look(.locked(true))])]); back("proportions", shape, lock) { shape.proportions == nil }
  _ = try s.change([(shape, [.resize(CGSize(width: 300, height: 100))])]); both("in proportion", shape) { at($0)[2...] == hundred(300, 150)[...] && $0.proportions == CGSize(width: 200, height: 100) }
  _ = try s.change([(shape, [.resize(CGSize(width: 300, height: 50))])]); check("the height decides", at(shape)[2...] == hundred(100, 50)[...]); _ = try s.change([(shape, [.resize(CGSize(width: 300, height: 150))])])
  let free = try s.change([(shape, [.look(.locked(false)), .resize(CGSize(width: 10, height: 20))])]); check("let go", at(shape)[2...] == hundred(10, 20)[...]); _ = s.revert(free, g.archive)
  let mixed = try s.change([(shape, [.look(.blend(3))])]); check("blend mode", shape.p.blend == 3); back("blend mode", shape, mixed) { shape.p.blend == nil || shape.p.blend == 0 || shape.p.blend == 1 }
  // Dashes, eased corners and where the stroke goes.
  let box = try make("ROUNDED_RECTANGLE", "Box", p, r(800, 0, 200, 100)); _ = try s.change([(box, [.paint(.strokes, .add), .strokeWeight(4), .radius(30)])]); let solid = g.painter.picture(box, scale: 1)
  let dash = try s.change([(box, [.look(.dash([10, 6]))])]); check("dashes are drawn", (farApart(solid, g.painter.picture(box, scale: 1))?.0 ?? 0) > 0.001); back("dashes", box, dash) { box.p.dash == nil }
  _ = try s.change([(box, [.look(.smoothing(0.6))])]); both("dashes and eased corners", box) { $0.p.dash == [10, 6] && abs(($0.p.smoothing ?? 0) - 0.6) < 1e-4 }
  _ = try s.change([(box, [.look(.side(2))])]); both("stroke outside", box) { $0.p.strokeAlign == 2 }
  let line = try make("ELLIPSE", "Ring", p, r(800, 200, 50, 50)); _ = try s.change([(line, [.look(.dash([4]))])]); both("one length", line) { $0.p.dash == [4] }; refuses("no corners on a circle") { _ = try s.change([(line, [.look(.smoothing(1))])]) }
  // Pictures.
  let png = try Photo(sample(80, 40, "public.png"), name: "Four"), jpg = try Photo(sample(64, 64, "public.jpeg"), name: "Square"); check("kept as it is", png.data == sample(80, 40, "public.png") && png.size == CGSize(width: 80, height: 40) && png.hash.count == 40)
  for k in ["public.tiff", "com.compuserve.gif", "public.heic", "com.microsoft.bmp"] { let t = Date(), q = try? Photo(sample(300, 200, k), name: k), kind = q.flatMap { CGImageSourceCreateWithData($0.data as CFData, nil) }.flatMap(CGImageSourceGetType) as String?; check("turned into another kind: \(k)", kind == (k == "public.heic" ? "public.jpeg" : "public.png") && q?.size == CGSize(width: 300, height: 200), "\(kind ?? "-") \(Date().timeIntervalSince(t))") }
  do { let t = Date(), q = try Photo(sample(6000, 1500, "public.jpeg"), name: "Wide"); check("scaled down", q.size == CGSize(width: 4096, height: 1024), "\(q.size)"); print(String(format: "a picture of 6000 by 1500 took %.0f ms", Date().timeIntervalSince(t) * 1000)) }
  check("see-through stays", hue((try? Photo(sample(60, 60, "public.tiff", clear: true), name: "Clear")).flatMap { CGImageSourceCreateWithData($0.data as CFData, nil) }.flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }, 0.25, 0.25) == "-")
  refuses("not a picture") { _ = try Photo(Data("hello".utf8), name: "Text") }
  func look(_ n: Node) -> String { let i = g.painter.picture(n, scale: 1); return [(0.1, 0.1), (0.9, 0.1), (0.1, 0.9), (0.9, 0.9)].map { hue(i, $0.0, $0.1) }.joined() }
  let (put, two) = try s.place([png, jpg], at: CGPoint(x: 100, y: 600), in: p, g.archive); check("placed", two.map(at) == [hundred(60, 580, 80, 40), hundred(160, 580, 64, 64)], "\(two.map(at))"); check("drawn", two.map(look) == ["RGBY", "RGBY"], "\(two.map(look))")
  check("bytes are with the design", g.archive.added["images/" + png.hash] == png.data); do { let again = s.revert(put, g.archive); check("placing taken back", g.archive.added.isEmpty && !p.children.contains { $0 === two[0] }); _ = s.revert(again, g.archive); check("placed again", g.archive.added.count == 2) }
  let pic = two[0]; func now(_ c: PictureChange) throws { _ = try s.change([(pic, [.look(.picture(.fills, 0, c))])]) }
  _ = try s.change([(pic, [.resize(CGSize(width: 40, height: 40))])]); check("fills", look(pic) == "RGBY"); let filled = g.painter.picture(pic, scale: 4); try now(.mode(0)); check("cropping starts where it was", (farApart(filled, g.painter.picture(pic, scale: 4))?.1 ?? 1) < 0.03, "\(String(describing: farApart(filled, g.painter.picture(pic, scale: 4))))")
  try now(.turn); check("a quarter to the right", look(pic) == "BRYG", look(pic)); for _ in 0..<3 { try now(.turn) }; check("all the way round", look(pic) == "RGBY" && (farApart(filled, g.painter.picture(pic, scale: 4))?.1 ?? 1) < 0.03)
  try now(.mode(1)); check("fits", hue(g.painter.picture(pic, scale: 1), 0.5, 0.05) == "-" && hue(g.painter.picture(pic, scale: 1), 0.2, 0.4) == "R"); try now(.mode(3)); try now(.tile(0.25)); check("tiles", hue(g.painter.picture(pic, scale: 4), 0.05, 0.05) == "R" && hue(g.painter.picture(pic, scale: 4), 0.55, 0.05) == "R")
  try now(.crop(CGAffineTransform(a: 0.5, b: 0, c: 0, d: 0.5, tx: 0.5, ty: 0.5))); check("only the last quarter", look(pic) == "YYYY", look(pic)); try now(.adjust(4, 0.5)); try now(.adjust(8, -0.25)); try now(.adjust(8, 0))
  check("cropped and lighter", { let q = pic.p.fills?.first; return q?.scaleMode == 0 && q?.adjust?[4] == 0.5 && q?.adjust?[8] == 0 }())
  let (_, cut) = try s.place([Photo(png.data, name: "Cut")], at: CGPoint(x: 500, y: 600), in: p, g.archive); _ = try s.change([(cut[0], [.look(.picture(.fills, 0, .crop(CGAffineTransform(a: 0.5, b: 0, c: 0, d: 0.5, tx: 0.5, ty: 0.5)))), .look(.picture(.fills, 0, .adjust(4, 0.5)))])])
  both("cropped and lighter", cut[0]) { let q = $0.p.fills?.first; return q?.scaleMode == 0 && q?.image == png.hash && q?.adjust?[4] == 0.5 && abs((q?.transform.a ?? 0) - 0.5) < 1e-6 }
  _ = try s.fill([pic, box], with: jpg, .fills, at: 0, g.archive); func part(_ n: Node) -> [Double] { n.p.fills?.first.map { [$0.transform.a, $0.transform.d, $0.transform.tx, $0.transform.ty].map { (Double($0) * 1000).rounded() / 1000 } } ?? [] }
  // The crop stays. This picture is half as wide for its height, so the same width of it is half as high a part.
  check("another picture, cropped as the one before", pic.p.fills?.first?.scaleMode == 0 && part(pic) == [0.5, 0.25, 0.5, 0.625] && pic.p.fills?.first?.adjust?[4] == 0.5, "\(part(pic))"); try now(.crop(CGAffineTransform(a: 0.5, b: 0, c: 0, d: 0.25, tx: 0, ty: 0)))
  both("another picture", pic) { $0.p.fills?.count == 1 && $0.p.fills?[0].image == jpg.hash && $0.p.fills?[0].scaleMode == 0 }; both("a picture instead of a colour", box) { $0.p.fills?.map(\.type) == [5] }
  let (_, held) = try s.place([Photo(png.data, name: "Seated")], at: CGPoint(x: 450, y: 30), in: row, g.archive); check("takes its place in a frame that arranges", held[0].parent === row && s.seated(held[0]))
  // Scaling, against the same thing drawn twice as large.
  let card = try make("FRAME", "Card", p, r(0, 1000, 300, 200)), inner = try make("FRAME", "Inner", card, r(20, 20, 200, 120)); _ = try s.change([(card, [.paint(.strokes, .add), .strokeWeight(3), .radius(12), .effect(.add(1))]), (inner, [.look(.smoothing(1)), .radius(8)])])
  for k in 0..<3 { let n = try make("ROUNDED_RECTANGLE", "Tile \(k)", inner, r(10 + CGFloat(k) * 50, 10, 40, 40)); _ = try s.change([(n, [.paint(.strokes, .add), .strokeWeight(2), .look(.dash([5, 3]))])]) }
  _ = try s.change([(inner, [.flow(.start)])]); _ = try s.change([(inner, [.flow(.gap(14)), .flow(.pads([10, 12, 10, 12])), .flow(.limits(0, least: 150, most: nil))])])
  _ = try s.recorded { var m = TextModel(); m.base.size = 14; m.autoSize = 1; m.replace(0..<0, with: "Scaled with everything", style: 0); _ = try s.createText(m, in: card, at: CGPoint(x: 20, y: 160)); _ = try s.createLine(in: card, from: CGPoint(x: 20, y: 150), to: CGPoint(x: 250, y: 190), end: .arrow) }
  let big = g.painter.picture(card, scale: 2), t = Date(), (st, new) = try s.scale([card], by: 2, about: CGPoint(x: 0, y: 1000)), took = Date().timeIntervalSince(t) * 1000, far = farApart(big, g.painter.picture(new[0], scale: 1)); check("looks the same, only larger", (far?.0 ?? 1) < 0.002, "\(String(describing: far))")
  print(String(format: "scaling 8 layers took %.1f ms", took))
  both("all lengths grew", new[0]) { n in let i = n.children[0]; return at(n) == hundred(0, 1000, 600, 400) && near(n.p.strokeWeight, 6) && n.p.radii?.first == 24 && n.p.effects?.first?.radius == 8 && near(i.p.gap, 28) && i.pads == [20, 24, 20, 24] && i.p.flow?.least?.width == 300 && i.children[1].p.dash == [10, 6] && n.children.contains { near($0.p.fontSize, 28) } && s.arranges(i) }
  let undone = s.revert(st, g.archive); check("scaling taken back", p.children.contains { $0 === card } && at(card) == hundred(0, 1000, 300, 200) && near(card.children[0].p.gap, 14)); _ = s.revert(undone, g.archive)
  let half = try s.scale(p.children.filter { $0.p.name == "Card" }, by: 0.5, about: CGPoint(x: 600, y: 1400)); check("about another point", at(half.1[0]) == hundred(300, 1200, 300, 200), "\(at(half.1[0]))"); _ = s.revert(half.0, g.archive)
  let part = try s.scale([make("SECTION", "Part", p, r(3000, 0, 100, 100))], by: 2, about: .zero).1[0]; check("a section grows too", part.pageFrame == r(6000, 0, 200, 200), "\(part.pageFrame)")
  do { let u = dir.appendingPathComponent("links.fig"); try Blank.write(to: u); defer { try? FileManager.default.removeItem(at: u) }; let e = try Engine(u); defer { e.stop() }; for (w, good) in try e.sync({ try e.scene.scaleLinks(on: e.scene.page(0)) }) { check("scaling: " + w, good) } }

  // Out, and in again.
  try s.export(from: g.archive, to: v); let e = try Engine(v), q = try e.scene.page(0); var by: [String: Node] = [:]; func go(_ n: Node) { if let t = n.p.name { by[t] = n }; n.children.forEach(go) }; e.sync { go(q) }
  for (w, f) in todo { let name = String(w.prefix { $0 != ":" }); check("after opening again, " + w, by[name].map { n in e.sync { f(n) } } ?? false) }
  check("pictures are in the file under their sums", try [png, jpg].allSatisfy { try e.archive.read("images/" + $0.hash) == $0.data }); // Its red is lighter by a half, which was measured elsewhere as 255, 173, 175.
  do { let d = by["Four"].map { dot(e.painter.picture($0, scale: 1), 0.1, 0.1) } ?? []; check("drawn from the file", d.count == 4 && abs(Int(d[0]) - 255) < 4 && abs(Int(d[1]) - 173) < 8 && abs(Int(d[2]) - 175) < 8, "\(d)") }
  let a = g.painter.render(p, CGRect(x: -50, y: -50, width: 1200, height: 1700), scale: 0.5), b = e.painter.render(q, CGRect(x: -50, y: -50, width: 1200, height: 1700), scale: 0.5); check("looks the same", (farApart(a, b)?.0 ?? 1) < 0.0005, "\(String(describing: farApart(a, b)))")
  // Unsaved work keeps the pictures too.
  SavedWork.folder = dir.appendingPathComponent("work-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: SavedWork.folder) }
  let w = SavedWork(u, g.archive, saved: nil); _ = try w.save(s.doc.changes, images: g.archive.added); try w.keep(); let z = try Engine(u); if let f = SavedWork.find(u, z.archive).first { try z.scene.restore(f, z.archive); check("pictures of unsaved work are back", z.archive.added == g.archive.added && !z.archive.added.isEmpty) } else { check("unsaved work found", false) }
  z.stop(); e.stop(); g.stop(); print(ok, "passed,", bad, "failed"); if bad > 0 { exit(1) }
}

/// figtool file scaletest page [layers] : scales layers of a real design, compares them with the same layers drawn larger, and takes it back. Numbers only.
func scaleTest(_ scene: Scene, _ zip: Archive, _ page: Int, _ most: Int) throws {
  let painter = Painter(scene, zip), p = try scene.page(page); var l: [Node] = [], seen: [String: Int] = [:]
  func go(_ n: Node, _ deep: Int) { for k in n.children where k.p.visible != false && deep < 7 { let t = k.p.type ?? "", z = k.p.size ?? .zero
    if z.width > 8, z.height > 8, z.width < 900, z.height < 900, seen[t, default: 0] < most, scene.unscalable(k) == nil, !scene.holdsMain(k.index) { seen[t, default: 0] += 1; l.append(k) } else if !k.insideInstance, k.p.type != "INSTANCE" { go(k, deep + 1) } } }
  go(p, 0); var empty = 0, ok = 0, bad = 0, refused = 0, worst = 0.0, slow = 0.0, layers = 0; print("layers", seen)
  for n in l { try autoreleasepool {
    let i = n.index, before = painter.picture(n, scale: 1.5), parent = n.parent!, others = parent.children.filter { $0 !== n }.map { $0.p.transform }, old = scene.doc.edits, count = scene.family(size: i)
    do { let t = Date(), (s, new) = try scene.scale([n], by: 1.5, about: n.pageFrame.origin), took = Date().timeIntervalSince(t) * 1000; if took > slow { slow = took; layers = count }
      // Drawn alone, so what is beside it in a frame that arranges doesn't matter.
      let far = farApart(before, painter.picture(new[0], scale: 1)), good = (far?.0 ?? 1) < 0.004 && (far?.1 ?? 1) < 0.004; worst = max(worst, far?.0 ?? 0)
      if let b = before, let c = CGContext(data: nil, width: b.width, height: b.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), farApart(b, c.makeImage())?.0 == 0 { empty += 1 }
      _ = scene.revert(s, zip); let same = scene.doc.edits == old && parent.children.contains { $0 === n } && zip2(others, parent.children.filter { $0 !== n }.map { $0.p.transform })
      if good, same { ok += 1 } else { bad += 1; print("FAIL #\(i) \(n.p.type ?? "") undone \(same) apart \(far.map { "\($0)" } ?? "another size: \(before.map { "\($0.width)x\($0.height)" } ?? "-") \(painter.picture(n, scale: 1.5).map { "\($0.width)x\($0.height)" } ?? "-")")") }
    } catch let r as Refusal { refused += 1; print("refused #\(i): \(r.message)"); if scene.doc.edits != old { bad += 1; print("FAIL left something behind") } } } }
  // Copies and frames resized and put back.
  var sized = 0, moved = 0, slowest = 0.0
  for n in l where ["INSTANCE", "FRAME"].contains(n.p.type ?? "") && !n.isGroup && n.p.stack != 3 && !scene.seated(n) { let old = scene.doc.edits, z = n.p.size!, was = n.children.map { ($0.p.transform, $0.p.size) }, t = Date()
    func now() -> [(CGAffineTransform?, CGSize?)] { n.children.map { ($0.p.transform, $0.p.size) } }; func same(_ a: [(CGAffineTransform?, CGSize?)], _ b: [(CGAffineTransform?, CGSize?)]) -> Bool { a.count == b.count && Swift.zip(a, b).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 } }
    guard let s = try? scene.change([(n, [.resize(CGSize(width: z.width * 1.25, height: z.height * 1.25))])]) else { continue }
    slowest = max(slowest, Date().timeIntervalSince(t) * 1000); sized += 1; if !same(was, now()) { moved += 1 }; if n.p.size == z { bad += 1; print("FAIL #\(n.index) kept its size") }; _ = scene.revert(s, zip)
    if scene.doc.edits != old || n.p.size != z || !same(was, now()) { bad += 1; print("FAIL #\(n.index) \(n.p.type ?? "") isn't as it was") } }
  print(String(format: "%d copies and frames resized, layers followed in %d, slowest %.1f ms", sized, moved, slowest))
  // Whole screens, for the time it takes.
  var most = (0.0, 0); for n in p.children.prefix(40) where scene.unscalable(n) == nil { let c = scene.family(size: n.index), old = scene.doc.edits, t = Date(); if let (s, _) = try? scene.scale([n], by: 1.5, about: .zero) { let took = Date().timeIntervalSince(t) * 1000; if took > most.0 { most = (took, c) }; _ = scene.revert(s, zip); if scene.doc.edits != old { bad += 1; print("FAIL a screen left something behind") } } }
  print(String(format: "slowest screen %.1f ms for %d layers", most.0, most.1)); print(ok, "passed,", bad, "failed,", refused, "refused,", empty, "drew nothing or only white, worst difference", worst, String(format: "slowest %.1f ms for %d layers", slow, layers))
}
private func zip2(_ a: [CGAffineTransform?], _ b: [CGAffineTransform?]) -> Bool { a.count == b.count && Swift.zip(a, b).allSatisfy { x, y in guard let x, let y else { return x == nil && y == nil }; return abs(x.tx - y.tx) < 0.001 && abs(x.ty - y.ty) < 0.001 } }
