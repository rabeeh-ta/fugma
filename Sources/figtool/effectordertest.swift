import Foundation
import CoreGraphics
import FigCodec

/// Layer blur, noise and texture lie over the rest of a layer, one after the other as they stand in the list.
func effectOrderTest(_ u: URL) throws -> Bool {
  try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); let file = u.appendingPathComponent("order.fig"), out = u.appendingPathComponent("order-out.fig"); try Blank.write(to: file)
  let g = try Engine(file); defer { g.stop() }; let s = g.scene, page = try s.page(0); s.shown = page
  var right = 0, wrong = 0; func check(_ t: String, _ ok: Bool, _ more: String = "") { if ok { right += 1 } else { wrong += 1; print("  FAILED", t, more) } }
  let white: [CGFloat] = [1, 1, 1], box = CGRect(x: 0, y: 0, width: 200, height: 200), dense: [Edit] = [.effect(.add(7)), .effect(.set(0, .noise(1))), .effect(.set(0, .grain(x: 4, y: 4))), .effect(.set(0, .density(0.5)))]
  /// How many of the points of a part are clearly darker or lighter than the ones beside them, from 0 to 1, and how many are painted at all.
  func look(_ r: CGRect, in p: Node, painter: Painter? = nil, step: Int = 90) -> (rough: Double, painted: Double) {
    guard let im = (painter ?? g.painter).render(p, r, scale: 2), let d = im.dataProvider?.data as Data? else { return (-1, -1) }; let w = im.width, h = im.height, row = im.bytesPerRow; var rough = 0, all = 0, seen = 0, ground = 0
    func at(_ x: Int, _ y: Int) -> Int { Int(d[y * row + x * 4]) + Int(d[y * row + x * 4 + 1]) + Int(d[y * row + x * 4 + 2]) }; ground = 3 * 237
    for y in 0..<h { for x in 1..<w { all += 1; if abs(at(x, y) - at(x - 1, y)) > step { rough += 1 }; if abs(at(x, y) - ground) > 12 { seen += 1 } } }; return (Double(rough) / Double(max(all, 1)), Double(seen) / Double(max(all, 1))) }
  func made(_ e: [Edit], _ kind: String = "ROUNDED_RECTANGLE") throws -> (Node, Step) { var n: Node!; let st = try s.recorded { n = try s.create(kind, name: "Box", in: page, frame: box); _ = try s.change([(n, (kind == "FRAME" ? [] : [.fill(white)]) + e)]) }; return (n, st) }
  func ground() -> Bool { let e = look(CGRect(x: 1000, y: 1000, width: 40, height: 40), in: page); return e.painted == 0 }; check("the ground is known", ground())

  // Over the border.
  let line: [Edit] = [.paint(.strokes, .add), .paint(.strokes, .color(0, [0.9, 0.9, 0.9, 1])), .strokeWeight(20), .shape(.align(1))], band = CGRect(x: 30, y: 4, width: 140, height: 12)
  var (_, st) = try made(line); let bare = look(band, in: page).rough; _ = s.revert(st, g.archive); (_, st) = try made(line + dense); let over = look(band, in: page).rough, inside = look(CGRect(x: 60, y: 60, width: 80, height: 80), in: page).rough
  check("a border alone is even", bare == 0, "\(bare)"); check("noise lies over the border", over > 0.03, "\(over)"); check("and over the fill", inside > 0.03, "\(inside)"); check("but not outside", look(CGRect(x: -12, y: 40, width: 10, height: 100), in: page).painted == 0); _ = s.revert(st, g.archive)

  // Before or after a blur.
  let beside = CGRect(x: -9, y: 60, width: 8, height: 80), mid = CGRect(x: 60, y: 60, width: 80, height: 80)
  func pair(_ first: Int, _ then: Int) throws -> (mid: Double, beside: Double, node: Node, step: Step) { var e: [Edit] = []
    for (i, t) in [first, then].enumerated() { e.append(.effect(.add(t))); if t == 7 { e += [.effect(.set(i, .noise(1))), .effect(.set(i, .grain(x: 4, y: 4))), .effect(.set(i, .density(0.5)))] } else { e.append(.effect(.radius(i, 24))) } }
    let (n, st) = try made(e); return (look(mid, in: page).rough, look(beside, in: page).rough, n, st) }
  let early = try pair(7, 2); check("in the file the noise comes first", early.node.p.effects?.map(\.type) == [7, 2], "\(early.node.p.effects?.map(\.type) ?? [])"); check("a blur over noise makes it smooth", early.mid < 0.01 && early.beside < 0.01, "\(early.mid) \(early.beside)"); _ = s.revert(early.step, g.archive)
  var soft: Node!; let alone = try s.recorded { soft = try s.create("ROUNDED_RECTANGLE", name: "Box", in: page, frame: box); _ = try s.change([(soft, [.effect(.add(2)), .effect(.radius(0, 24))])]) }
  check("a blur alone is smooth beside the edge", look(beside, in: page, step: 30).rough == 0); _ = s.revert(alone, g.archive)
  let late = try pair(2, 7); check("noise over a blur stays sharp", late.mid > 0.03, "\(late.mid)"); let faint = look(beside, in: page, step: 30).rough; check("and goes as far as the blur does", faint > 0.005, "\(faint)")   // a blurred edge covers only a part, and so does the noise on it
  // Drawn in parts it is the same as whole.
  func bytes(_ r: CGRect) -> [UInt8] { g.painter.render(page, r, scale: 2)?.dataProvider?.data.map { [UInt8]($0 as Data) } ?? [] }
  let whole = bytes(CGRect(x: -32, y: 0, width: 64, height: 64)), left = bytes(CGRect(x: -32, y: 0, width: 32, height: 64)); var far = 0; for y in 0..<128 { for x in 0..<64 * 4 { let a = Int(whole[y * (whole.count / 128) + x]), b = Int(left[y * (left.count / 128) + x]); far = max(far, abs(a - b)) } }; check("in parts as in one piece", far <= 6, "\(far)")
  // Saved and opened again.
  try s.export(from: g.archive, to: out); do { let h = try Engine(out); defer { h.stop() }; let q = try h.scene.page(0); h.scene.shown = q; let e = look(mid, in: q, painter: h.painter); check("the order is kept in the file", q.children.first?.p.effects?.map(\.type) == [2, 7] && abs(e.rough - late.mid) < 0.02, "\(e.rough)") }
  _ = s.revert(late.step, g.archive)
  // A texture that isn't clipped spreads the edge, and noise after it follows; one that is clipped keeps the edge.
  for (clip, name) in [(false, "a loose texture"), (true, "a clipped texture")] { let (n, st) = try made([.effect(.add(6)), .effect(.radius(0, 16)), .effect(.set(0, .grain(x: 4, y: 4))), .effect(.set(0, .clip(clip))), .effect(.add(7)), .effect(.set(1, .noise(1))), .effect(.set(1, .grain(x: 4, y: 4))), .effect(.set(1, .density(1)))])
    let e = look(beside, in: page); check("\(name) and noise beside the edge", clip ? e.painted == 0 : e.painted > 0.05, "\(e.painted) \(n.p.effects?.map(\.type) ?? [])"); _ = s.revert(st, g.archive) }
  // A frame without a fill: only what is in it.
  var kid: Node!, up: Node!; st = try s.recorded { up = try s.create("FRAME", name: "Holder", in: page, frame: box); for i in (up.p.fills ?? []).indices.reversed() { _ = try s.change([(up, [.paint(.fills, .remove(i))])]) }; kid = try s.create("ROUNDED_RECTANGLE", name: "Kid", in: up, frame: CGRect(x: 20, y: 20, width: 60, height: 60)); _ = try s.change([(kid, [.fill(white)]), (up, dense)]) }
  let on = look(CGRect(x: 30, y: 30, width: 40, height: 40), in: page), off = look(CGRect(x: 110, y: 110, width: 60, height: 60), in: page); check("noise on a frame without a fill lies on what is in it", on.rough > 0.03, "\(on)"); check("and not between", off.painted == 0, "\(off)"); _ = s.revert(st, g.archive)
  check("all taken back", page.children.isEmpty); print("order of effects: \(right) passed, \(wrong) failed"); return wrong == 0 }
