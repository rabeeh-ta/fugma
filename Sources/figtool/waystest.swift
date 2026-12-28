import FigCodec
import Foundation

/// The second half of `canvastest`: frames that change size around their layers, views to go back to, kinds of layer, links, swapped paints, drawings with gradients and words.
func waysTest(_ u: URL, _ v: URL, _ check: (String, Bool) -> Void) throws {
  func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
  func near(_ a: CGRect, _ b: CGRect) -> Bool { abs(a.minX - b.minX) < 0.01 && abs(a.minY - b.minY) < 0.01 && abs(a.width - b.width) < 0.01 && abs(a.height - b.height) < 0.01 }
  func near(_ a: CGPoint, _ x: CGFloat, _ y: CGFloat) -> Bool { hypot(a.x - x, a.y - y) < 0.01 }
  func tell(_ n: Node) -> String { "\(n.p.name ?? "") \(n.p.type ?? "") \(n.p.size ?? .zero) \(n.p.transform ?? .identity) \(n.p.fills ?? []) \(n.p.strokes ?? []) \(n.p.fillStyle.map { "\($0)" } ?? "") \(n.p.strokeStyle.map { "\($0)" } ?? "")\n" + n.children.map(tell).joined() }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); s.shown = p
  func agree(_ w: String) throws { let a = tell(p), b = try tell(s.page(0)); check(w + ": what is shown is what the records say", a == b); if a != b { print(a, "\n---\n", b) } }

  // A frame's edge moves past its layers
  var f: Node!, a: Node!, b: Node!
  _ = try s.recorded { f = try s.create("FRAME", name: "Screen", in: p, frame: r(100, 100, 200, 200)); a = try s.create("ROUNDED_RECTANGLE", name: "Left", in: f, frame: r(20, 20, 50, 50)); b = try s.create("ROUNDED_RECTANGLE", name: "Both", in: f, frame: r(20, 100, 160, 50)) }
  _ = try s.change([(b, [.flow(.hold(across: 3, down: 0))])]); let start = tell(p), pa = a.pageFrame, pb = b.pageFrame
  check("a plain frame can leave its layers", s.canStay(f) && !s.canStay(a))
  let alone = try s.resizeAlone(f, to: r(150, 60, 100, 300)); check("the frame has its new box", near(f.pageFrame, r(150, 60, 100, 300))); check("its layers stay on the page", near(a.pageFrame, pa) && near(b.pageFrame, pb)); try agree("resized alone")
  _ = s.revert(alone); check("undone", tell(p) == start)
  _ = try s.change([(f, [.resize(CGSize(width: 300, height: 200))])]); check("otherwise they follow what they hold on to", near(a.pageFrame, pa) && near(b.pageFrame, r(120, 200, 260, 50))); try agree("resized")
  let auto = try s.autoLayout([f]).0; check("a frame that lines up its layers can't", !s.canStay(f)); _ = s.revert(auto)

  // Back and forward
  var t = ViewTrail(); func at(_ x: CGFloat, _ z: CGFloat = 1, page: Int = 0) -> ViewTrail.Place { .init(page: page, origin: CGPoint(x: x, y: 0), zoom: z) }
  check("nowhere to go at first", t.step(-1, from: at(0)) == nil && t.step(1, from: at(0)) == nil)
  t.leave(at(0), at: 1); t.leave(at(100), at: 5); check("back", t.step(-1, from: at(200)) == at(100)); check("and back", t.step(-1, from: at(100)) == at(0)); check("the end", t.step(-1, from: at(0)) == nil)
  check("forward", t.step(1, from: at(0)) == at(100)); check("to the last", t.step(1, from: at(100)) == at(200)); check("no further", t.step(1, from: at(200)) == nil)
  _ = t.step(-1, from: at(200)); t.leave(at(100), at: 20); check("a new jump drops the way forward", t.ahead.isEmpty)
  t = ViewTrail(); for i in 0..<5 { t.leave(at(CGFloat(i) * 100), at: 10 + Double(i) * 0.1) }; check("quick jumps are one", t.back == [at(0)])
  t = ViewTrail(); t.leave(at(0), at: 1); t.leave(at(2), at: 9); check("the same place once", t.back.count == 1); t.leave(at(2, page: 1), at: 20); check("another page is another place", t.back.count == 2)
  for i in 0..<80 { t.leave(at(CGFloat(i) * 50 + 500), at: 100 + Double(i)) }; check("fifty at most", t.back.count == 50)

  // Layers picked from a list
  let room = CGSize(width: 800, height: 600), o = CGPoint(x: 100, y: 100)
  check("in view: nothing moves", Sight.of(r(150, 150, 50, 50), from: o, zoom: 1, room: room) == nil && Sight.of(r(100, 100, 800, 600), from: o, zoom: 1, room: room) == nil)
  if let s = Sight.of(r(2000, 0, 50, 50), from: o, zoom: 1, room: room) { check("out of view: same zoom, in the middle", s.zoom == 1 && s.origin == CGPoint(x: 1625, y: -275)) } else { check("out of view", false) }
  check("half in view comes in whole", Sight.of(r(80, 150, 50, 50), from: o, zoom: 2, room: room)?.zoom == 2)
  if let s = Sight.of(r(0, 0, 1440, 900), from: o, zoom: 1, room: room) { check("too large: out until it fits", s.zoom == 0.5 && Sight.of(r(0, 0, 1440, 900), from: s.origin, zoom: s.zoom, room: room) == nil) } else { check("too large", false) }
  if let s = Sight.of(r(3000, 3000, 394, 360), from: o, zoom: 0.02, room: room) { check("too small to see: closer, in the middle", s.zoom == 1 && s.origin == CGPoint(x: 2797, y: 2880) && Sight.of(r(3000, 3000, 394, 360), from: s.origin, zoom: s.zoom, room: room) == nil) } else { check("too small to see", false) }
  check("a small icon near its real size stays", Sight.of(r(150, 150, 16, 16), from: o, zoom: 0.8, room: room) == nil)
  check("a line without height", Sight.of(r(5000, 5, 40, 0), from: o, zoom: 1, room: room)?.zoom == 1)
  check("a narrow screen keeps a name that fits", Sight.named(width: 59, height: 40, name: 45) && Sight.named(width: 30, height: 20, name: 28)); check("cut names need more", Sight.named(width: 59, height: 40, name: 200) && !Sight.named(width: 30, height: 40, name: 200)); check("none on tiny ones", !Sight.named(width: 400, height: 9, name: 20) && !Sight.named(width: 12, height: 40, name: 10))
  if let v = Sight.whole(r(1000, 2000, 1440, 1656), room: CGSize(width: 800, height: 908)) { check("a link shows all of a screen", v.zoom == 0.5 && v.origin == CGPoint(x: 1720 - 800, y: 2828 - 908)) } else { check("a link shows all of a screen", false) }
  let spot = try s.frame(along: [f.index, a.index]), none = try s.frame(along: []); check("where a layer in a frame is, without building it", near(spot, a.pageFrame) && none.isNull)
  check("a small layer at its real size", Sight.whole(r(0, 0, 20, 20), room: room)?.zoom == 1); check("nothing to look at", Sight.whole(.null, room: room) == nil && Sight.whole(r(0, 0, 40, 0), room: room) == nil)

  // Links
  let id = s.guid(of: a.index), link = LayerLink(file: "/Users/me/My designs/A & B #1?.fig", layer: id); check("a link says the same when read", link.url.flatMap(LayerLink.init) == link); check("without a layer", LayerLink(URL(string: "fugma://open?file=/a.fig")!) == LayerLink(file: "/a.fig", layer: nil))
  do { let p = LayerLink(file: "/Volumes/Work/a.fig", layer: id, plays: true); check("a link that plays", p.plays && p.url.flatMap(LayerLink.init) == p && p != LayerLink(file: "/Volumes/Work/a.fig", layer: id)); check("nothing to play from", !LayerLink(file: "/Volumes/Work/a.fig", layer: nil, plays: true).plays && LayerLink(URL(string: "fugma://open?file=/a.fig&play=1")!)?.plays == false); check("another word isn't play", LayerLink(URL(string: "fugma://open?file=/a.fig&layer=1:2&play=yes")!)?.plays == false) }
  for bad in ["https://open?file=/a.fig", "fugma://open", "fugma://open?file=a.fig", "fugma://open?file=/etc/passwd", "fugma://run?file=/a.fig", "fugma://open?file=~/a.fig"] { check("not a link: " + bad, LayerLink(URL(string: bad)!) == nil) }
  check("no way around with dots", LayerLink(URL(string: "fugma://open?file=/a/../b.fig")!)?.file == "/b.fig")

  // Swapped paints
  let g1 = GradientLine(Paint()); _ = try s.recorded { try s.edit(a, .paint(.fills, .kind(0, 1))); if let m = g1.transform(1) { try s.edit(a, .paint(.fills, .transform(0, m))) }; try s.edit(a, .paint(.strokes, .add)); try s.edit(a, .strokeWeight(6)) }
  let fills = "\(a.p.fills ?? [])", strokes = "\(a.p.strokes ?? [])", before = tell(p); check("two different paints", fills != strokes && a.p.fills?.first?.type == 1)
  let swap = try s.swapPaints([a]); check("a gradient goes to the stroke", "\(a.p.strokes ?? [])" == fills && "\(a.p.fills ?? [])" == strokes && a.p.strokeWeight == 6); try agree("swapped"); _ = s.revert(swap); check("swapped back by undo", tell(p) == before)
  _ = try s.swapPaints([a]); _ = try s.swapPaints([a]); check("twice is once back", tell(p) == before)
  let bare = try s.swapPaints([b]); check("a fill alone becomes a stroke", b.p.fills?.isEmpty != false && b.p.strokes?.count == 1 && (b.p.strokeWeight ?? 0) > 0); try agree("a fill alone"); _ = s.revert(bare)
  var line: Node!; _ = try s.recorded { line = try s.create("LINE", name: "Line", in: p, frame: r(0, 0, 50, 0)) }; do { _ = try s.swapPaints([line]); check("a line has nothing to swap", false) } catch is Refusal { check("a line has nothing to swap", true) }

  // Kinds
  var round: Node!; _ = try s.recorded { round = try s.create("ELLIPSE", name: "Round one", in: f, frame: r(5, 5, 9, 9)) }
  check("shapes, front first", s.sift(p, .shape).nodes.map { $0.p.name ?? "" }.sorted() == ["Both", "Left", "Line", "Round one"]); check("with words", s.sift(p, .shape, "ROUND").nodes.first === round); check("frames", s.sift(p, .frame).nodes.map(\.index) == [f.index]); check("none", s.sift(p, .text).total == 0 && s.sift(p, .image).total == 0 && s.sift(p, .group).total == 0)
  check("a few of many", { let l = s.sift(p, .shape, most: 2); return l.nodes.count == 2 && l.total == 4 }())
  let pic = try s.recorded { try s.edit(round, .paint(.fills, .kind(0, 5))) }; check("a picture put in now counts", s.sift(p, .image).nodes.first === round || round.p.fills?.first?.type != 5); _ = s.revert(pic)
  let gone = try s.delete([round]); check("not what was deleted", s.sift(p, .shape).total == 3); _ = s.revert(gone)
  let grouped = try s.group([a, b], frame: false).0; check("a group is not a frame", s.sift(p, .group).total == 1 && s.sift(p, .frame).total == 1); _ = s.revert(grouped)

  // Drawings with gradients and words
  let code = "<svg width=\"200\" height=\"100\" xmlns=\"http://www.w3.org/2000/svg\"><defs><linearGradient id=\"base\"><stop offset=\"0\" stop-color=\"#f00\"/><stop offset=\"100%\" stop-color=\"#00f\" stop-opacity=\".5\"/></linearGradient><linearGradient id=\"down\" href=\"#base\" x1=\"0\" y1=\"0\" x2=\"0\" y2=\"1\"/><radialGradient id=\"r\" gradientUnits=\"userSpaceOnUse\" cx=\"150\" cy=\"50\" r=\"25\"><stop stop-color=\"#fff\"/><stop offset=\"1\"/></radialGradient></defs><rect x=\"10\" y=\"10\" width=\"80\" height=\"40\" fill=\"url(#down)\" fill-opacity=\".5\"/><circle cx=\"150\" cy=\"50\" r=\"25\" fill=\"url(#r)\" stroke=\"url(#base)\" stroke-width=\"2\"/><text x=\"100\" y=\"80\" font-family=\"Inter\" font-size=\"20\" font-weight=\"700\" text-anchor=\"middle\" fill=\"#0a0\">Hello <tspan>there</tspan><tspan x=\"100\" dy=\"1em\">Below</tspan></text></svg>"
  let d = try SVGDrawing(code); check("two shapes and two lines", d.pieces.count == 4 && d.pieces.compactMap(\.words?.text) == ["Hello there", "Below"])
  if let k = d.pieces[0].fillShade { check("a gradient from another", !k.radial && near(k.from, 10, 10) && near(k.to, 10, 50) && k.stops.count == 2 && k.stops[1].0 == [0, 0, 1, 0.5]) } else { check("a gradient from another", false) }
  if let k = d.pieces[1].fillShade { check("a round one", k.radial && near(k.from, 150, 50) && near(k.to, 175, 50)) } else { check("a round one", false) }; check("on the stroke", d.pieces[1].strokeShade != nil)
  let was = tell(p), (st, n) = try s.place(d, at: CGPoint(x: 700, y: 50), in: p); try agree("placed"); let k = n.children; check("in the file as gradients", k.count == 4 && k[0].p.fills?.first?.type == 1 && k[1].p.fills?.first?.type == 2 && k[1].p.strokes?.first?.type == 1)
  if let q = k.first?.p.fills?.first { let l = GradientLine(q); check("top to bottom", abs(l.from.y) < 0.01 && abs(l.to.y - 1) < 0.01 && abs(l.to.x - l.from.x) < 0.01); check("half as strong", abs((q.opacity ?? 1) - 0.5) < 0.01) }
  if k.count == 4 { let w = k[2], base = w.pageFrame.minY + (w.p.glyphs?.first?.position.y ?? 0); check("words sit on their line", w.p.type == "TEXT" && abs(base - 80) < 0.6 && abs(w.pageFrame.midX - 700) < 1); check("the next line lies below", abs(k[3].pageFrame.minY - w.pageFrame.minY - 20) < 0.6); check("they can be edited", try s.textModel(w).chars.count == 11) }
  let end = tell(p); try s.export(from: g.archive, to: v); check("saved and opened again", try { let w = try Engine(v); return try withExtendedLifetime(w) { try tell(w.scene.page(0)) } }() == end); _ = s.revert(st); check("taken back", tell(p) == was)
}

/// `siftspeed`: how long narrowing the list takes on every page.
func siftSpeed(_ u: URL) throws { let s = try Engine(u).scene
  for i in s.pages.indices { let (p, _) = try s.emptyPage(i); _ = p; let page = try s.page(i); var line = "page \(i):"
    for k in LayerKind.allCases { let from = Date(), l = s.sift(page, k); line += String(format: " %@ %d %.0fms", k.rawValue, l.total, -from.timeIntervalSinceNow * 1000) }; print(line) } }
