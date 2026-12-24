import Foundation
import CoreGraphics
import FigCodec

/// figtool file pickertest out.fig : what the colour picker works out (codes, contrast, stops) and what it writes (blend modes, patterns, colours by where they come from)
func pickerTest(_ file: String, _ out: String) throws {
  let t = Arranging.Tally(), white: [CGFloat] = [1, 1, 1], black: [CGFloat] = [0, 0, 0]
  // Codes
  func code(_ s: String, _ hex: String?, _ a: CGFloat? = nil) { let f = ColourCode.parse(s); t.check("“\(s)” is \(f.map { ColourCode.hex($0.rgb) + ($0.alpha.map { " \(Int(($0 * 100).rounded()))%" } ?? "") } ?? "nothing")", f.map { ColourCode.hex($0.rgb) } == hex && (f?.alpha).map { ($0 * 100).rounded() } == a.map { ($0 * 100).rounded() }) }
  code("#abc", "AABBCC"); code("abc8", "AABBCC", 136 / 255); code("abcdef80", "ABCDEF", 128 / 255); code(" #22aa66; ", "22AA66"); code("rgb(255, 0, 128)", "FF0080"); code("rgb(100% 0% 50% / 25%)", "FF0080", 0.25); code("rgba(1,2,3,.5)", "010203", 0.5)
  code("hsl(120, 100%, 25%)", "008000"); code("hsla(0.5turn 100% 50% / 0.1)", "00FFFF", 0.1); code("hsl(-120, 100%, 50%)", "0000FF"); code("hsb(210, 50%, 80%)", "6699CC"); code("Tomato", "FF6347"); code("rebeccapurple 40%", "663399", 0.4); code("22aa66 50%", "22AA66", 0.5); code("transparent", "000000", 0); code("rgb(300, -5, 0)", "FF0000")
  for s in ["", "#", "12", "12345", "#gggggg", "rgb(1,2)", "rgb(1,2,3", "hsl(a,b,c)", "nonsense", "rgb(nan,0,0)", "abc 5 0%", "١٢٣"] { code(s, nil) }
  var wrong = 0, hsb = 0; for v in stride(from: 0, to: 0xFFFFFF, by: 4099) { let c = [CGFloat(v >> 16) / 255, CGFloat(v >> 8 & 255) / 255, CGFloat(v & 255) / 255]; for f in [ColourCode.Format.hex, .rgb, .css] { for a in [1, 0.5] as [CGFloat] { let q = ColourCode.parse(ColourCode.text(c, a, f)); if q.map({ ColourCode.hex($0.rgb) }) != ColourCode.hex(c) || abs((q?.alpha ?? 1) - a) > 0.01 { wrong += 1 } } }
    let k = ColourCode.hsb(c); if ColourCode.hex(ColourCode.rgb(k.h, k.s, k.b)) != ColourCode.hex(c) { hsb += 1 } }
  t.check("what is copied is read back", wrong == 0); t.check("hue, saturation and brightness come back", hsb == 0)

  // Contrast: every place in the square is on the right side of the curves, and the nearest place passes and is nearest
  var off = 0, bad = 0, far = 0, none = 0, tried = 0
  for hue in stride(from: 0, to: 1, by: 0.09) as StrideTo<CGFloat> { for g in [white, black, [0.5, 0.5, 0.5], [0.1, 0.3, 0.7], [0.95, 0.8, 0.2]] as [[CGFloat]] { for least in [3, 4.5, 7] { for alpha in [1, 0.6] as [CGFloat] {
    let f = ContrastField(hue: hue, alpha: alpha, ground: g, least: least)
    for i in 0...10 { let s = CGFloat(i) / 10, e = f.borders(s); for j in 0...20 { let b = CGFloat(j) / 20, pass = b <= (e.dark ?? -1) || b >= (e.light ?? 2), r = f.ratio(s, b); if abs(r - least) > 0.02, pass != (r >= least) { off += 1 } } }
    for (s, b) in [(0.2, 0.9), (0.9, 0.5), (0.5, 0.1), (0.05, 0.5)] as [(CGFloat, CGFloat)] { tried += 1; guard let n = f.nearest(s, b) else { none += 1; for i in 0...20 { for j in 0...20 where f.ratio(CGFloat(i) / 20, CGFloat(j) / 20) > least + 0.05 { bad += 1 } }; continue }
      if !f.passes(ColourCode.parse(ColourCode.hex(ColourCode.rgb(hue, n.s, n.b)))!.rgb) { bad += 1 }; let d = hypot(n.s - s, n.b - b)
      for i in 0...40 { for j in 0...40 { let x = CGFloat(i) / 40, y = CGFloat(j) / 40; if hypot(x - s, y - b) < d - 0.02, f.ratio(x, y) >= least + 0.02 { far += 1 } } } } } } } }
  t.check("the curves part what passes from what fails (\(off) wrong)", off == 0); t.check("the nearest colour passes, also as a code (\(bad) wrong of \(tried), \(none) have none)", bad == 0); t.check("nothing nearer passes (\(far))", far == 0)
  let f = ContrastField(hue: 0, ground: white, least: 4.5), grey = f.nearest(0, 0.9)!; t.check("grey on white moves to 767676 or darker: \(ColourCode.hex(ColourCode.rgb(0, grey.s, grey.b)))", f.passes(ColourCode.rgb(0, grey.s, grey.b))); t.check("and stays grey", grey.s == 0 && ColourCode.hex(ColourCode.rgb(0, 0, grey.b)) == "767676"); t.check("one curve on white", f.curves().count == 1 && f.curves()[0].count == 65)
  t.check("two on a middle grey", ContrastField(hue: 0.6, ground: [0.46, 0.46, 0.46], least: 3).curves().count == 2)
  let from = Date(); for i in 0..<100 { _ = ContrastField(hue: CGFloat(i) / 100, ground: [0.4, 0.4, 0.4], least: 3).curves() }; let ms = Date().timeIntervalSince(from) * 10; t.check(String(format: "curves take %.2f ms", ms), ms < 4)
  let aa = ContrastRule(), aaa = ContrastRule(strict: true); t.check("levels", aa.least(.small) == 4.5 && aaa.least(.small) == 7 && aa.least(.large) == 3 && aaa.least(.large) == 4.5 && aaa.least(.graphics) == 3 && aaa.level(.graphics) == "AA")

  // Names in a narrow place, a point for every letter
  func fit(_ s: String, _ n: Int) -> String { NameFit.short(s, CGFloat(n)) { CGFloat($0.count) } }
  t.check("names keep their group", fit("Base/Dark Grey/2", 20) == "Base/Dark Grey/2" && fit("Base/Dark Grey/2", 13) == "…/Dark Grey/2" && fit("Base/Dark Grey/2", 11) == "Dark Grey/2" && fit("Base/Dark Grey/2", 8) == "Dark…/2" && fit("Base/Dark Grey/2", 3) == "2" && fit("Dark Grey/2", 9) == "Dark G…/2" && fit("Plain", 2) == "Plain")

  // Stops
  let l: [Stops.Stop] = [([1, 0, 0, 1], 0), ([0, 0, 1, 0], 1)], a = Stops.adding(l); t.check("a new stop goes in the widest gap and changes nothing", a.at == 1 && a.stops[1].1 == 0.5 && a.stops[1].0 == [0.5, 0, 0.5, 0.5])
  t.check("two have to stay", Stops.removing(l, 0) == nil && Stops.removing(a.stops, 1)?.stops.count == 2); let m = Stops.moving(a.stops, 0, to: 0.8); t.check("a moved stop stays chosen", m.at == 1 && m.stops.map(\.1) == [0.5, 0.8, 1]); let fl = Stops.flipped(a.stops, 0); t.check("the other way round", fl.at == 2 && fl.stops[2].0 == [1, 0, 0, 1] && fl.stops.map(\.1) == [0, 0.5, 1])
  t.check("a new colour keeps the opacity", Stops.colouring(a.stops, 1, [0, 1, 0])[1].0 == [0, 1, 0, 0.5]); var turn = CGAffineTransform(a: 0.8, b: 0.1, c: -0.2, d: 0.7, tx: 0.1, ty: 0.05); let start = turn; for _ in 0..<4 { turn = Stops.turned(turn) }; t.check("four quarters are a whole turn", abs(turn.a - start.a) + abs(turn.tx - start.tx) + abs(turn.ty - start.ty) < 1e-9)

  // In a file
  let g = try Engine(URL(fileURLWithPath: file)), s = g.scene, page = try s.page(0), count = s.doc.nodes.count, yes = { true }; s.shown = page; var steps: [Step] = []
  let home = try s.create("FRAME", name: "Home", in: page, frame: CGRect(x: 90000, y: 90000, width: 400, height: 300)), one = try s.create("RECTANGLE", name: "One", in: home, frame: CGRect(x: 10, y: 10, width: 80, height: 60)), two = try s.create("RECTANGLE", name: "Two", in: home, frame: CGRect(x: 110, y: 10, width: 80, height: 60)), dot = try s.create("FRAME", name: "Dot", in: page, frame: CGRect(x: 91000, y: 90000, width: 10, height: 10))
  func edit(_ n: Node, _ e: Edit...) throws { steps.append(try s.change([(n, e)])) }
  try edit(home, .fill([0.2, 0.4, 0.6])); try edit(one, .fill([1, 0, 0])); try edit(two, .fill([1, 0, 0])); try edit(dot, .fill([0, 1, 0]))
  let back = Painter(s, g.archive).backdrop(one, yes); t.check("what is behind: \(back.map { ColourCode.hex($0.rgb) } ?? "nothing")", back.map { ColourCode.hex($0.rgb) } == "336699" && back?.varies == false)
  for id in 1...18 { try edit(one, .paint(.fills, .blend(0, id))); if one.p.fills?[0].blend != id { t.check("blend \(id)", false) } }; try edit(one, .paint(.fills, .blend(0, 3))); t.check("blend modes are kept", one.p.fills?[0].blend == 3); t.check("all have a name", Set(Blend.groups.joined().map(\.id)) == Set(1...18))
  let id = s.guid(of: dot.index)
  do { try edit(home, .paint(.fills, .pattern(0, .source(s.guid(of: home.index))))); t.check("not filled with itself", false) } catch let r as Refusal { t.check("refused: \(r.message)", true) }
  try edit(two, .paint(.fills, .pattern(0, .source(id)))); try edit(two, .paint(.fills, .pattern(0, .kind(1))), .paint(.fills, .pattern(0, .scale(2))), .paint(.fills, .pattern(0, .gap(x: 0.5, y: nil))), .paint(.fills, .pattern(0, .across(1))), .paint(.fills, .pattern(0, .down(2))))
  let p = two.p.fills![0]; t.check("a pattern", p.type == 8 && p.pattern?.source == id && p.pattern?.kind == 1 && p.scale == 2 && p.pattern?.gap == CGPoint(x: 0.5, y: 0) && p.pattern?.across == 1 && p.pattern?.down == 2)
  func green() -> Int { let im = Painter(s, g.archive).render(page, two.pageFrame, scale: 1)!, d = im.dataProvider!.data! as Data; var n = 0; for y in 0..<im.height { for x in 0..<im.width { let i = y * im.bytesPerRow + x * 4; if d[i + 1] > 200, d[i] < 60, d[i + 2] < 60 { n += 1 } } }; return n }
  let seen = green(); t.check("it is drawn: \(seen) green points", seen > 1000 && seen < 4800); try edit(two, .paint(.fills, .kind(0, 0))); t.check("back to a colour", two.p.fills?[0].type == 0 && two.p.fills?[0].pattern == nil && green() == 0); try edit(two, .paint(.fills, .kind(0, 1))); t.check("to a gradient", two.p.fills?[0].stops.count == 2)

  try pickThrough(g, page, t)

  // Finding the set for a new variable reads every variable, which is why the app does it beside the window
  let look = Date(), found = s.modes.home(for: .color); print(String(format: "  set for a new colour: %.1f ms, %@", Date().timeIntervalSince(look) * 1000, found == nil ? "none yet" : "found"))

  // Colours by where they come from
  try edit(one, .paint(.fills, .blend(0, 1)), .fill([1, 0, 0])); try edit(two, .paint(.fills, .kind(0, 0)), .fill([1, 0, 0]))
  let (made, set) = try s.modes.addSet("Test set"); steps.append(made); let adding = Date(), (more, ids) = try s.modes.add([.init("test/red", .color, [.color([1, 0, 0, 1])]), .init("test/blue", .color, [.color([0, 0, 1, 1])])], to: set); steps.append(more); print(String(format: "  adding two: %.1f ms", Date().timeIntervalSince(adding) * 1000))
  try edit(two, .paint(.fills, .follow(0, ids[0]))); let q = s.colours(in: [home], apart: true, yes)!.colours.filter { ColourCode.hex($0.rgb) == "FF0000" }; t.check("the same red apart: \(q.count)", q.count == 2 && Set(q.map(\.source)) == [nil, .variable(ids[0])]); t.check("and together", s.colours(in: [home], yes)!.colours.filter { ColourCode.hex($0.rgb) == "FF0000" }.map(\.layers) == [2])
  steps.append(try s.recolour(q.first { $0.source == nil }!, to: [0, 1, 1]).step); t.check("only the plain one changes", ColourCode.hex(one.p.fills![0].color) == "00FFFF" && two.p.fills?[0].colorLink == ids[0])
  steps.append(try s.recolour(q.first { $0.source != nil }!, follow: ids[1]).step); t.check("another variable", two.p.fills?[0].colorLink == ids[1] && ColourCode.hex(two.p.fills![0].color) == "0000FF")
  try edit(one, .paint(.fills, .blend(0, 11))); try edit(two, .paint(.strokes, .add), .paint(.strokes, .pattern(0, .source(id))), .paint(.strokes, .pattern(0, .kind(2))))

  // A real solid paint of the design, when there is one: only its blend mode changes
  func real(_ n: Node, _ d: Int) -> Node? { if n !== page, !n.insideInstance, n.p.type != "INSTANCE", n !== home, n !== dot, s.obstacle(n) == nil, n.p.fills?.count == 1, n.p.fills?[0].type == 0, n.p.fillStyle == nil { return n }; guard d < 6 else { return nil }; for k in n.children where k !== home && k !== dot { if let r = real(k, d + 1) { return r } }; return nil }
  if let r = real(page, 0) { let was = r.p.fills![0]; try edit(r, .paint(.fills, .blend(0, 5))); let now = r.p.fills![0]; t.check("a real paint keeps the rest", now.blend == 5 && now.color == was.color && now.opacity == was.opacity && now.colorLink == was.colorLink) }
  let r = try s.reopened(); print("  \(r.same) of \(count) records byte for byte the same, \(r.changed) changed, \(r.tidied) tidied"); t.check("no other record differs", r.wrong.isEmpty)
  try s.export(from: g.archive, to: URL(fileURLWithPath: out)); let e = try Engine(URL(fileURLWithPath: out)), again = try e.scene.page(0), h = again.children.first { $0.p.name == "Home" && $0.p.transform?.tx == 90000 }
  let x = h?.children.first { $0.p.name == "One" }, y = h?.children.first { $0.p.name == "Two" }; t.check("in the saved file: blend, variable, pattern", x?.p.fills?[0].blend == 11 && y?.p.fills?[0].colorLink == ids[1] && y?.p.strokes?[0].pattern?.source == id && y?.p.strokes?[0].pattern?.kind == 2); e.stop()
  for q in steps.reversed() { _ = s.revert(q, g.archive) }; t.check("undone", one.p.fills?[0].blend == 1 || one.p.fills?.isEmpty != false); g.stop()
  print(t.ok, "passed,", t.bad, "failed")
}
