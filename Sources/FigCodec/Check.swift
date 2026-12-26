import Foundation
import CoreGraphics

/// Draws made-up layers and looks at the pixels. Used by `figtool <file> fidelity`.
extension Painter {
  public static func checks(_ scene: Scene, _ archive: Archive) -> [(String, Bool)] {
    let painter = Painter(scene, archive); var out: [(String, Bool)] = []
    func solid(_ c: [CGFloat], _ o: CGFloat = 1) -> Paint { var p = Paint(); p.color = c; p.opacity = o; return p }
    let red: [CGFloat] = [1, 0, 0, 1], blue: [CGFloat] = [0, 0, 1, 1], white: [CGFloat] = [1, 1, 1, 1], black: [CGFloat] = [0, 0, 0, 1]
    func layer(_ r: CGRect, _ type: String = "ROUNDED_RECTANGLE", _ fills: [Paint] = [], _ kids: [Node] = [], _ more: (inout PropsData) -> Void = { _ in }) -> Node {
      var d = PropsData(); d.type = type; d.size = r.size; d.transform = CGAffineTransform(translationX: r.minX, y: r.minY); d.fills = fills; more(&d)
      let n = Node(Props(d), 0); if !kids.isEmpty { n.children = kids }; return n }
    /// Draws the layers on a white 100 x 100 page and gives access to its pixels.
    func look(_ kids: [Node], _ ground: [CGFloat] = [1, 1, 1, 1]) -> (Int, Int) -> [Int] {
      let page = layer(.zero, "CANVAS", [], kids) { $0.background = ground }
      guard let im = painter.render(page, CGRect(x: 0, y: 0, width: 100, height: 100), scale: 1), let d = im.dataProvider?.data as Data? else { return { _, _ in [0, 0, 0] } }
      return { x, y in let o = y * im.bytesPerRow + x * 4; return [Int(d[o + 2]), Int(d[o + 1]), Int(d[o])] } }
    func near(_ a: [Int], _ b: [Int], _ by: Int = 6) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) <= by } }
    func shade(_ c: [Int]) -> Int { c.reduce(0, +) / 3 }
    let full = CGRect(x: 0, y: 0, width: 100, height: 100), mid = CGRect(x: 30, y: 30, width: 40, height: 40)

    var px = look([], [0.2, 0.4, 0.6, 1]); out.append(("page background colour", near(px(50, 50), [51, 102, 153], 1)))
    func gradient(_ t: Int) -> Paint { var p = Paint(); p.type = t; p.stops = [(black, 0), (white, 1)]; return p }
    px = look([layer(full, "RECTANGLE", [gradient(3)])])
    out.append(("angular gradient turns clockwise from the right", px(95, 53)[0] < 20 && abs(px(50, 95)[0] - 64) < 14 && abs(px(5, 50)[0] - 128) < 14 && abs(px(50, 5)[0] - 191) < 14))
    px = look([layer(full, "RECTANGLE", [gradient(4)])])
    out.append(("diamond gradient has straight sides", abs(px(75, 50)[0] - 128) < 8 && abs(px(62, 62)[0] - 128) < 8 && abs(px(50, 25)[0] - 128) < 8 && px(90, 90)[0] > 250))
    func effect(_ t: Int, _ r: CGFloat, _ f: (inout Effect) -> Void = { _ in }) -> Effect { var e = Effect(); e.type = t; e.radius = r; e.color = black; f(&e); return e }
    px = look([layer(mid, "RECTANGLE", [solid(black)]) { $0.effects = [effect(2, 10)] }])
    out.append(("layer blur softens edges", abs(px(30, 50)[0] - 128) < 16 && px(24, 50)[0] < 254 && px(50, 50)[0] < 12 && px(5, 50)[0] == 255))
    px = look([layer(mid, "RECTANGLE", [solid(black)]) { $0.effects = [effect(2, 20) { let x = EffectExtra(); x.progressive = true; $0.extra = x }] }])
    out.append(("progressive blur grows from start to end", px(28, 33)[0] - px(31, 33)[0] > 150 && px(28, 66)[0] - px(31, 66)[0] < 100))
    let half = layer(CGRect(x: 0, y: 0, width: 50, height: 100), "RECTANGLE", [solid(black)])
    px = look([half, layer(mid, "RECTANGLE", [solid(white, 0.01)]) { $0.effects = [effect(3, 10)] }])
    out.append(("background blur only inside the layer", abs(px(50, 50)[0] - 128) < 24 && px(47, 10)[0] == 0 && px(53, 10)[0] == 255 && px(46, 50)[0] > 20))
    px = look([layer(mid, "RECTANGLE", [solid(white)]) { $0.effects = [effect(1, 0) { $0.offset = CGPoint(x: 10, y: 0); $0.color = red }, effect(1, 0) { $0.offset = CGPoint(x: 0, y: 10); $0.color = blue }] }])
    out.append(("several drop shadows", near(px(75, 50), [255, 0, 0]) && near(px(50, 75), [0, 0, 255]) && near(px(50, 50), [255, 255, 255])))
    px = look([layer(mid, "RECTANGLE", [solid(white)]) { $0.effects = [effect(1, 0) { $0.spread = 8 }] }])
    out.append(("shadow spread", near(px(24, 50), [0, 0, 0]) && near(px(18, 50), [255, 255, 255])))
    func glassy(_ behind: Bool) -> Int { shade(look([layer(mid, "RECTANGLE", [solid(white, 0.5)]) { $0.effects = [effect(1, 0) { $0.offset = CGPoint(x: 5, y: 0); $0.behind = behind }] }])(50, 50)) }
    out.append(("shadow hidden or shown behind a see-through layer", glassy(false) > 250 && glassy(true) < 220))
    px = look([layer(mid, "FRAME", [], [layer(CGRect(x: 0, y: 0, width: 10, height: 10), "RECTANGLE", [solid(red)])]) { $0.effects = [effect(1, 0) { $0.offset = CGPoint(x: 15, y: 0) }] }])
    out.append(("frame without a fill casts the shadow of its contents", near(px(50, 35), [0, 0, 0]) && near(px(35, 35), [255, 0, 0]) && near(px(60, 60), [255, 255, 255])))
    px = look([layer(mid, "RECTANGLE", [solid(white)]) { $0.effects = [effect(0, 0) { $0.spread = 6 }] }])
    out.append(("inner shadow with spread", near(px(33, 50), [0, 0, 0]) && near(px(50, 50), [255, 255, 255]) && near(px(28, 50), [255, 255, 255])))
    px = look([layer(full, "RECTANGLE", [solid(white)]) { $0.effects = [effect(7, 0) { let x = EffectExtra(); x.grain = CGPoint(x: 1, y: 1); x.density = 1; $0.extra = x }] }])
    let dots = (0..<100).reduce(0) { $0 + (px($1, 50)[0] < 128 ? 1 : 0) }; out.append(("full noise covers about half", dots > 30 && dots < 70))

    func masked(_ mask: Node, _ type: UInt8?) -> (Int, Int) -> [Int] { mask.p.mask = true; mask.p.maskType = type; return look([layer(full, "FRAME", [], [mask, layer(full, "RECTANGLE", [solid(black)])])]) }
    px = masked(layer(mid, "RECTANGLE", [solid(red, 0.5)]), nil); out.append(("mask by opacity", abs(px(50, 50)[0] - 128) < 3 && px(10, 10)[0] == 255))
    px = masked(layer(full, "FRAME", [], [layer(mid, "RECTANGLE", [solid(red)])]), nil); out.append(("mask made from a group", px(50, 50)[0] == 0 && px(10, 10)[0] == 255))
    px = masked(layer(full, "FRAME", [], [layer(mid, "RECTANGLE", [solid(red, 0.2)])]), 1); out.append(("mask by outline ignores opacity", px(50, 50)[0] == 0 && px(10, 10)[0] == 255))
    px = masked(layer(full, "FRAME", [solid(black)], [layer(mid, "RECTANGLE", [solid(white)])]), 2); out.append(("mask by brightness", px(50, 50)[0] < 3 && px(10, 10)[0] > 252))

    // View > Mask outlines: green around every mask that has something to show, over all that is in view, and cut off by the frames it is in.
    func rimmed(_ kids: [Node], rims: CGFloat? = 2) -> (Int, Int) -> [Int] {
      guard let im = painter.draft(layer(.zero, "CANVAS", [], kids) { $0.background = [1, 1, 1, 1] }, full, scale: 1, rims: rims)?.image, let d = im.dataProvider?.data as Data? else { return { _, _ in [0, 0, 0] } }
      return { x, y in let o = y * im.bytesPerRow + x * 4; return [Int(d[o + 2]), Int(d[o + 1]), Int(d[o])] } }
    func mask(_ r: CGRect, _ type: UInt8? = nil) -> Node { layer(r, "RECTANGLE", [solid(red)]) { $0.mask = true; $0.maskType = type } }
    func green(_ c: [Int]) -> Bool { c[1] > c[0] + 60 && c[1] > c[2] + 40 }
    func inked(_ kids: [Node]) -> Bool { let q = rimmed(kids); return green(q(30, 50)) && green(q(50, 69)) }
    let shown = [layer(full, "FRAME", [], [mask(mid), layer(full, "RECTANGLE", [solid(black)])]), layer(CGRect(x: 0, y: 40, width: 100, height: 20), "RECTANGLE", [solid(blue)])]
    px = rimmed(shown); out.append(("mask outlines lie over everything", green(px(30, 35)) && green(px(30, 50)) && green(px(69, 50)) && green(px(50, 30)) && px(50, 35)[0] == 0 && near(px(50, 50), [0, 0, 255])))
    px = rimmed(shown, rims: nil); let plain = look(shown); out.append(("no mask outlines unless asked for", !green(px(30, 35)) && !green(px(30, 50)) && !green(plain(30, 35)) && !green(plain(30, 50))))
    out.append(("mask outlines for every kind of mask", inked([layer(full, "FRAME", [], [mask(mid, 1), layer(full, "RECTANGLE", [solid(black)])])]) && inked([layer(full, "FRAME", [], [mask(mid, 2), layer(full, "RECTANGLE", [solid(black)])])])))
    out.append(("no mask outline when nothing masked can be seen", !inked([layer(full, "FRAME", [], [mask(mid), layer(full, "RECTANGLE", [solid(black)]) { $0.visible = false }, layer(full, "RECTANGLE", [solid(black)]) { $0.opacity = 0 }])]) && !inked([layer(full, "FRAME", [], [mask(mid)])])))
    out.append(("what the next mask hides doesn't count for the first", !inked([layer(full, "FRAME", [], [mask(mid), mask(CGRect(x: 0, y: 0, width: 10, height: 10)), layer(full, "RECTANGLE", [solid(black)])])])))
    px = rimmed([layer(CGRect(x: 20, y: 20, width: 30, height: 60), "FRAME", [], [mask(CGRect(x: 10, y: 10, width: 40, height: 40)), layer(full, "RECTANGLE", [solid(black)])]) { $0.noClip = false }])
    out.append(("a mask outline is cut off by its frame", green(px(30, 50)) && green(px(45, 30)) && !green(px(60, 30)) && near(px(70, 50), [255, 255, 255])))

    func bordered(_ f: @escaping (inout PropsData) -> Void) -> (Int, Int) -> [Int] { look([layer(mid, "FRAME", [solid(white)]) { $0.strokes = [solid(black)]; $0.strokeWeight = 4; f(&$0) }]) }
    let inside = bordered { _ in }, centre = bordered { $0.strokeAlign = 0 }, outside = bordered { $0.strokeAlign = 2 }
    out.append(("stroke inside, centred and outside", inside(33, 50)[0] == 0 && inside(28, 50)[0] == 255 && centre(29, 50)[0] == 0 && centre(33, 50)[0] == 255 && outside(27, 50)[0] == 0 && outside(31, 50)[0] == 255))
    // A stored outline reaches a full border width to both sides, whatever side the border is on.
    painter.stores.allPaths[-7] = CGPath(rect: CGRect(origin: .zero, size: mid.size), transform: nil).copy(strokingWithWidth: 8, lineCap: .butt, lineJoin: .miter, miterLimit: 4); defer { painter.stores.allPaths[-7] = nil }
    let stored: (inout PropsData) -> Void = { var g = PathRef(); g.blob = -7; $0.strokeGeo = [g] }
    let within = bordered { stored(&$0); $0.strokeAlign = 1 }, beyond = bordered { stored(&$0); $0.strokeAlign = 2 }, bare = bordered { stored(&$0); $0.strokeAlign = 1; $0.fills = []; $0.effects = [effect(1, 0) { $0.offset = CGPoint(x: 0, y: 20) }] }
    out.append(("stored outline of a border inside and outside", within(33, 50)[0] == 0 && within(28, 50)[0] == 255 && beyond(27, 50)[0] == 0 && beyond(31, 50)[0] == 255))
    out.append(("shadow of a border alone", bare(50, 88)[0] < 128 && bare(50, 92)[0] > 250))
    px = bordered { $0.sided = true; $0.sides = [0, 0, 6, 0] }; out.append(("stroke on one side only", px(50, 66)[0] == 0 && px(33, 50)[0] == 255 && px(50, 33)[0] == 255))
    px = bordered { $0.strokeAlign = 0; $0.dash = [5, 5] }; let row = (30..<70).map { px($0, 30)[0] < 128 }; out.append(("dashed stroke", row.contains(true) && row.contains(false)))
    px = bordered { $0.strokeAlign = 2; $0.strokeWeight = 10; $0.strokeJoin = 2 }; out.append(("round stroke corners", px(21, 21)[0] == 255 && px(21, 50)[0] == 0))
    px = look([layer(mid, "ELLIPSE", [solid(black)]) { $0.arc = [0, .pi, 0.5] }]); out.append(("half ring", px(50, 65)[0] == 0 && px(50, 35)[0] == 255 && px(50, 52)[0] == 255))
    func area(_ s: CGFloat) -> Int {
      let b = Painter.box(CGRect(x: 0, y: 0, width: 80, height: 80), [20, 20, 20, 20], s); var n = 0
      for y in 0..<80 { for x in 0..<80 where b.contains(CGPoint(x: Double(x) + 0.5, y: Double(y) + 0.5)) { n += 1 } }; return n }
    out.append(("smooth corners take a little more off", area(0) - area(1) > 20 && area(0) - area(1) < 200 && abs(area(0) - 6057) < 12))
    px = look([half, layer(mid, "RECTANGLE", [solid([0.5, 0.5, 0.5, 1])]) { $0.blend = 3 }]); out.append(("multiply", px(40, 50)[0] == 0 && abs(px(60, 50)[0] - 128) < 3))
    let g = painter.surface(CGRect(x: 0, y: 0, width: 1, height: 1))!; g.setFillColor(painter.color([0.5, 0.5, 0.5, 1])); g.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
    var v = [Float](repeating: 0, count: 10); v[4] = 0.5; let lit = painter.adjusted(g.makeImage()!, v).dataProvider!.data! as Data; out.append(("image exposure", lit[0] > 217 && lit[0] < 227))
    return out
  }
}
