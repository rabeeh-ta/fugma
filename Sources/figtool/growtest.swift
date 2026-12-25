import Foundation
import CoreGraphics
import FigCodec

/// figtool folder growtest : scaling main components, their copies, sections and frames with rows and columns. A layer scaled by two has to look like the same layer drawn twice as large.
func growTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("grow.fig"), out = dir.appendingPathComponent("grow2.fig"); defer { try? fm.removeItem(at: u); try? fm.removeItem(at: out) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0), painter = Painter(s, g.archive); defer { g.stop() }; s.shown = p
  func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
  func box(_ name: String, _ f: CGRect, in home: Node, _ c: [CGFloat], type: String = "ROUNDED_RECTANGLE") throws -> Node { var n: Node!; _ = try s.recorded { n = try s.create(type, name: name, in: home, frame: f); _ = try s.change([(n, [.fill(c)])]) }; return n }
  /// How far two pictures are apart: 0 the same, 1 black and white.
  func apart(_ a: CGImage?, _ b: CGImage?) -> Double {
    guard let a, let b, abs(a.width - b.width) < 2, abs(a.height - b.height) < 2 else { return 1 }; let w = min(a.width, b.width), h = min(a.height, b.height)
    func dots(_ i: CGImage) -> [UInt8] { var d = [UInt8](repeating: 0, count: w * h * 4); let c = CGContext(data: &d, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; c.draw(i, in: CGRect(x: 0, y: h - i.height, width: i.width, height: i.height)); return d }
    let x = dots(a), y = dots(b); return Double(x.indices.reduce(0) { $0 + abs(Int(x[$1]) - Int(y[$1])) }) / Double(x.count) / 255 }
  func look(_ n: Node, _ k: CGFloat) -> CGImage? { painter.picture(n, scale: k) }
  /// Scales, compares, takes it back, and does it again.
  func grows(_ w: String, _ l: [Node], also others: [Node] = [], by k: CGFloat = 2) throws -> [Node] {
    let all = l + others, was = all.map { look($0, k) }, ids = all.map(\.index), old = ids.map { try! s.digest(s.layer($0)) }, f = l.map(\.pageFrame), sizes = others.map(\.pageFrame), at = f[0].origin
    let (step, new) = try s.scale(l, by: k, about: at); var now = try ids.map { try s.layer($0) }
    for (i, n) in now.enumerated() { let d = apart(was[i], look(n, 1)); check("\(w): \(n.p.name ?? "") looks the same, larger", d < 0.006, "\(d)") }
    for (n, q) in Swift.zip(new, f) { check("\(w): its size and place", abs(n.pageFrame.width - q.width * k) < 0.01 && abs(n.pageFrame.height - q.height * k) < 0.01 && abs(n.pageFrame.minX - (at.x + (q.minX - at.x) * k)) < 0.01, "\(n.pageFrame) \(q)") }
    for (n, q) in Swift.zip(others.map { n in try! s.layer(n.index) }, sizes) { check("\(w): a copy elsewhere grows where it is", abs(n.pageFrame.width - q.width * k) < 0.01 && abs(n.pageFrame.minX - q.minX) < 0.01, "\(n.pageFrame) \(q)") }
    let after = try ids.map { try s.digest(s.layer($0)) }, back = s.revert(step, g.archive); check("\(w): one undo", try ids.map { try s.digest(s.layer($0)) } == old); _ = s.revert(back, g.archive); now = try ids.map { try s.layer($0) }; check("\(w): and again", try now.map { s.digest($0) } == after)
    return Array(now[..<l.count]) }

  // Rows and columns
  let grid = try box("Grid", r(0, 0, 200, 120), in: p, [0.9, 0.9, 0.9], type: "FRAME"); for i in 0..<4 { _ = try box("Cell \(i)", r(CGFloat(i % 2) * 100, CGFloat(i / 2) * 60, 40, 30), in: grid, [CGFloat(i) / 4, 0.3, 0.6]) }
  _ = try s.change([(grid, [.flow(.grid)])]); _ = try s.change([(grid, [.flow(.track(row: false, 0, .fixed, 60)), .flow(.gridGap(row: 8, column: 12))])]); let fixed = grid.gridColumns.count; check("a grid", grid.p.stack == 3 && fixed > 1 && grid.gridColumns[0].value == 60, "\(fixed)")
  let g2 = try grows("grid", [grid])[0]; check("its first column", g2.gridColumns[0].value == 120 && g2.gridColumns[0].kind == .fixed, "\(g2.gridColumns)"); check("its cells", g2.children.allSatisfy { ($0.p.size?.width ?? 0) >= 79 }, "\(g2.children.map { $0.p.size ?? .zero })")

  // A section with what lies in it
  let part = try box("Part", r(0, 1000, 400, 300), in: p, [1, 1, 1], type: "SECTION"); _ = try box("Inside", r(50, 60, 100, 80), in: part, [0.8, 0.2, 0.2], type: "FRAME"); let p2 = try grows("section", [part])[0]; check("what is in it", p2.children.first?.p.size == CGSize(width: 200, height: 160) && p2.children.first?.p.transform?.tx == 100)

  // A component, its copies, and both together
  let card = try box("Card", r(0, 2000, 160, 100), in: p, [0.2, 0.4, 0.9], type: "FRAME"); _ = try box("Dot", r(20, 20, 40, 40), in: card, [1, 1, 0]); var t = TextModel(); t.base.size = 14; t.autoSize = 1; t.replace(0..<0, with: "Words", style: 0); _ = try s.createText(t, in: card, at: CGPoint(x: 70, y: 30))
  _ = try s.change([(card.children[0], [.paint(.strokes, .add), .strokeWeight(2)])]); let main = try s.makeComponent([card]).1
  let a = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 700, y: 2000)).1; let (_, new) = try s.scale([a], by: 1.5, about: a.pageFrame.origin); let b = new[0]; let plain = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 1300, y: 2000)).1
  check("a copy scaled before", abs(b.pageFrame.width - 240) < 0.01); let m2 = try grows("component", [main], also: [plain, b]); check("still a component", m2[0].p.type == "SYMBOL")
  let home = try box("Kit", r(0, 4000, 900, 400), in: p, [1, 1, 1], type: "SECTION"), pill = try box("Pill", r(20, 20, 120, 60), in: home, [0.1, 0.6, 0.3], type: "FRAME"); _ = try box("Mark", r(10, 10, 30, 30), in: pill, [1, 1, 1]); let pm = try s.makeComponent([pill]).1
  let c = try s.placeCopy(of: pm.index, in: home, at: CGPoint(x: 300, y: 4060)).1; _ = try s.change([(c.children[0], [.fill([0, 0, 0])])]); _ = c; let k2 = try grows("section with a component and its copy", [home])[0]
  check("the copy grew once", k2.children.last?.p.size == CGSize(width: 240, height: 120) && k2.children.last?.children.first?.p.size == CGSize(width: 60, height: 60), "\(k2.children.last?.p.size ?? .zero) \(k2.children.last?.children.first?.p.size ?? .zero)")
  var refused = false; do { _ = try s.scale([k2.children.last!.children[0]], by: 2, about: .zero) } catch { refused = true }; check("not a layer in a copy", refused)

  // What layers take
  let w = s.weights(under: p.index), kit = p.children.first { $0.p.name == "Kit" }!; check("a page weighs what is on it", p.children.allSatisfy { w[$0.index] > 0 } && w[p.index] > p.children.reduce(0) { $0 + w[$1.index] })
  check("a layer weighs more than what is in it", w[kit.index] > kit.children.reduce(0) { $0 + w[$1.index] } && kit.children.count == 2)
  let twin = try s.duplicate([kit], by: CGPoint(x: 1000, y: 0)).1[0], w2 = s.weights(under: p.index); check("a second one weighs about the same", abs(w2[twin.index] - w2[kit.index]) < w2[kit.index] / 4 && w2[p.index] > w[p.index], "\(w2[twin.index]) \(w2[kit.index])"); _ = try s.delete([twin]); check("nothing is left of it", s.weights(under: p.index)[p.index] < w2[p.index])

  // Saved
  let names = ["Grid", "Part", "Card", "Kit"], was = names.map { n in p.children.first { $0.p.name == n }.flatMap { look($0, 1) } }; try s.export(from: g.archive, to: out); let e = try Engine(out); defer { e.stop() }; let q = try e.scene.page(0), pe = Painter(e.scene, e.archive)
  for (n, w) in Swift.zip(names, was) { let d = apart(w, q.children.first { $0.p.name == n }.flatMap { pe.picture($0, scale: 1) }); check("\(n) looks the same after saving", d < 0.001, "\(d)") }
  print("growtest \(ok) right, \(bad) wrong"); return withExtendedLifetime((g, e)) { bad == 0 }
}
