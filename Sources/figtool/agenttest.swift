import Foundation
import CoreGraphics
import ImageIO
import FigCodec

/// figtool folder agenttest : the engine side of the tools agents build designs with: SVG paths, vectors, sections, corners, gradients
func agentTest(_ dir: URL) throws {
  var ok = 0, bad = 0; func check(_ w: String, _ b: Bool) { if b { ok += 1 } else { bad += 1; print("FAIL", w) } }
  func near(_ a: CGRect, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ e: CGFloat = 0.02) -> Bool { abs(a.minX - x) < e && abs(a.minY - y) < e && abs(a.width - w) < e && abs(a.height - h) < e }
  func box(_ d: String) -> CGRect { (try? SVGPath.read(d))?.boundingBoxOfPath ?? .null }
  func fails(_ d: String) -> Bool { do { _ = try SVGPath.read(d); return false } catch { return error is Refusal } }
  func parts(_ d: String) -> Int { var n = 0; (try? SVGPath.read(d))?.applyWithBlock { _ in n += 1 }; return n }
  check("lines", near(box("M10 10H30V40h-20z"), 10, 10, 20, 30)); check("small letters", near(box("m5,5 l10 0 0 10 -10 0z"), 5, 5, 10, 10)); check("glued numbers", near(box("M.5.5L10.5-9.5"), 0.5, -9.5, 10, 10)); check("powers", near(box("M1e1 0L2E1,1e-1"), 10, 0, 10, 0.1))
  check("more pairs after M are lines", parts("M0 0 10 0 10 10") == 3); check("after z it goes on from the start", near(box("M10 10h5v5zl-10 0"), 0, 10, 15, 5))
  check("circle of arcs", near(box("M0 12A12 12 0 1 1 24 12A12 12 0 1 1 0 12Z"), 0, 0, 24, 24)); check("glued arc switches", near(box("M0 12a12 12 0 1124 0a12 12 0 11-24 0z"), 0, 0, 24, 24))
  check("quarter", near(box("M10 0A10 10 0 0 1 20 10"), 10, 0, 10, 10)); check("the long way", near(box("M10 0A10 10 0 1 0 20 10"), 0, 0, 20, 20) || near(box("M10 0A10 10 0 1 1 20 10"), 10, -10, 20, 20)); check("too small a radius grows", near(box("M0 0A1 1 0 0 1 20 0"), 0, -10, 20, 10))
  check("turned ellipse", near(box("M0 0A20 10 90 0 1 20 0"), 0, -20, 20, 20)); check("smooth", near(box("M0 0C0 10 10 10 10 0S20 -10 20 0"), 0, -7.5, 20, 15)); check("smooth quadratic", near(box("M0 0Q5 10 10 0T20 0"), 0, -5, 20, 10))
  for d in ["", "L0 0", "M", "M0", "M0 0L", "M0 0X1", "M0 0A1 1 0 2 1 5 5", "0 0", "M0 0L1 nan"] { check("refuses “\(d)”", fails(d)) }

  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("made-\(UUID().uuidString).fig"), v = dir.appendingPathComponent("out-\(UUID().uuidString).fig"); defer { try? fm.removeItem(at: u); try? fm.removeItem(at: v) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); var frame: Node!, icon: Node!, line: Node!, sec: Node!, row: Node!
  let step = try s.recorded {
    sec = try s.createSection("Screens", in: p, frame: CGRect(x: -50, y: -50, width: 900, height: 1000), color: nil); frame = try s.create("FRAME", name: "Phone", in: sec, frame: CGRect(x: 50, y: 50, width: 400, height: 800)); try s.setClip(frame, false); try s.setCorners(frame, [1, 2, 3, 4])
    icon = try s.createVector(SVGPath.read("M4 4h16v16h-16zM8 8v8h8v-8z"), evenOdd: true, fill: [1, 0, 0, 0.5], stroke: nil, weight: 1, cap: 0, join: 0, name: "Icon", in: frame, at: CGPoint(x: 100, y: 200))
    line = try s.createVector(SVGPath.read("M0 0L10 10"), evenOdd: false, fill: nil, stroke: [0, 0, 1, 1], weight: 2, cap: 1, join: 2, name: "Line", in: frame, at: CGPoint(x: 10, y: 10))
    try s.setGradient(frame, 0, radial: false, from: Scene.gradientEnds(180, CGSize(width: 400, height: 800)).0, to: Scene.gradientEnds(180, CGSize(width: 400, height: 800)).1, stops: [([1, 0, 0, 1], 0), ([0, 0, 1, 1], 1)])
    row = try s.create("FRAME", name: "Row", in: frame, frame: CGRect(x: 0, y: 300, width: 300, height: 50)); try s.setPageColor(p, [0, 0, 0]) }
  check("place of a vector", near(icon.frameInParent, 104, 204, 16, 16)); check("place of a line", near(line.frameInParent, 10, 10, 10, 10)); check("corners", frame.p.radii == [1, 2, 3, 4])
  let l = GradientLine(frame.p.fills![0]); check("gradient runs down", abs(l.from.x - 0.5) < 1e-4 && abs(l.from.y) < 1e-4 && abs(l.to.y - 1) < 1e-4)
  func pixel(_ n: Node, _ x: CGFloat, _ y: CGFloat) -> [Int] { guard let i = g.sync({ g.painter.render(p, CGRect(x: x, y: y, width: 1, height: 1), scale: 1) }), let d = i.dataProvider?.data as Data?, d.count > 3 else { return [] }; return d.prefix(4).map(Int.init) }
  check("hole in the icon is seen through", pixel(p, 112, 212) != pixel(p, 106, 206)); _ = row
  // A picture on a layer that had no fill at all. Its opacity was once written as a whole number, which hid it and spoiled what came after.
  let red = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; red.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); red.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
  let png = NSMutableData(), to = CGImageDestinationCreateWithData(png, "public.png" as CFString, 1, nil)!; CGImageDestinationAddImage(to, red.makeImage()!, nil); CGImageDestinationFinalize(to); let photo = try Photo(png as Data, name: "Red"); var bare: Node!
  let pics = try s.recorded(g.archive) { bare = try s.create("ROUNDED_RECTANGLE", name: "Bare", in: sec, frame: CGRect(x: 700, y: 50, width: 40, height: 40)); try s.edit(bare, .paint(.fills, .remove(0))); _ = try s.fill([bare], with: photo, .fills, at: 0, g.archive) }
  func whole(_ n: Node?) -> Bool { let f = n?.p.fills ?? []; return f.count == 1 && f[0].type == 5 && f[0].opacity == 1 && f[0].visible && f[0].scaleMode == 2 }
  check("picture on a bare layer", whole(bare)); var shown = pixel(p, 670, 20); for _ in 0..<40 where shown != [255, 0, 0, 255] && shown != [0, 0, 255, 255] { usleep(50_000); shown = pixel(p, 670, 20) }; check("and it is drawn \(shown)", shown == [255, 0, 0, 255] || shown == [0, 0, 255, 255])
  // The picture an agent asks for, from an engine that has never drawn the image: the images are fetched on the way.
  do { try s.export(from: g.archive, to: v, changes: s.doc.changes); let e = try Engine(v), q = try e.scene.page(0), k = e.sync { q.children.last?.children.last }, f = try e.sync { try k.flatMap { try e.scene.lookUp(e.scene.id($0)) } }
    if let f, let pic = StripPicture(e.painter, f, scale: 1) { var n = 0; while e.sync({ pic.step() }), n < 50 { pic.fetch(); n += 1 }
      let im = pic.png().flatMap { CGImageSourceCreateWithData($0 as CFData, nil) }.flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }, c = CGContext(data: nil, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 160, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      if let im { c.draw(im, in: CGRect(x: 0, y: 0, width: 40, height: 40)) }; let b = c.data!.assumingMemoryBound(to: UInt8.self); check("an agent sees the picture", b[20 * 160 + 80] > 200 && b[20 * 160 + 81] < 60 && b[20 * 160 + 83] == 255) } else { check("an agent can ask for it", false) }; e.stop() }
  try s.export(from: g.archive, to: v, changes: s.doc.changes); let e = try Engine(v), q = try e.scene.page(0), back = q.children.first
  check("saved", e.sync { back?.p.type == "SECTION" && back?.children.first?.p.noClip == true && back?.children.first?.p.radii == [1, 2, 3, 4] && back?.children.first?.children.count == 3 && q.p.background?.first == 0 }); 
  check("the picture reads back whole", e.sync { whole(back?.children.last) }); e.stop()
  _ = s.revert(pics, g.archive); _ = s.revert(step, g.archive); check("one step takes all of it back", p.children.isEmpty && !s.doc.hasChanges); g.stop(); try agentSetTest(dir, check); print("agenttest: \(ok) right, \(bad) wrong"); if bad > 0 { exit(1) }
}
private extension Node { var frameInParent: CGRect { CGRect(origin: CGPoint(x: p.transform?.tx ?? 0, y: p.transform?.ty ?? 0), size: p.size ?? .zero) } }
