import Foundation
import CoreGraphics
import ImageIO
import FigCodec

/// figtool folder slicetest : slices, what they show on the canvas and what a file made from one holds.
func sliceTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("slice.fig"), out = dir.appendingPathComponent("slice2.fig"); defer { try? fm.removeItem(at: u); try? fm.removeItem(at: out) }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p
  func box(_ name: String, _ r: CGRect, in f: Node? = nil, type: String = "FRAME", _ c: [CGFloat]) throws -> Node { var n: Node!; _ = try s.recorded { n = try s.create(type, name: name, in: f ?? p, frame: r); try s.edit(n, .paint(.fills, .color(0, c))) }; return n }
  func slice(_ r: CGRect, in f: Node) throws -> (Step, Node) { var n: Node!; let t = try s.recorded { n = try s.createSlice(in: f, frame: r) }; return (t, n) }
  /// The color of a point of a file, as red, green, blue and opacity from 0 to 255.
  func dot(_ d: Data, _ x: Int, _ y: Int) -> [Int] {
    guard let q = CGImageSourceCreateWithData(d as CFData, nil), let im = CGImageSourceCreateImageAtIndex(q, 0, nil), x < im.width, y < im.height else { return [] }; var b = [UInt8](repeating: 0, count: 4)
    guard let c = CGContext(data: &b, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
    c.draw(im, in: CGRect(x: -x, y: y - im.height + 1, width: im.width, height: im.height)); return b.map(Int.init) }
  func near(_ a: [Int], _ b: [Int]) -> Bool { a.count == b.count && Swift.zip(a, b).allSatisfy { abs($0 - $1) < 4 } }
  let red: [CGFloat] = [1, 0, 0, 1], blue: [CGFloat] = [0, 0, 1, 1], green: [CGFloat] = [0, 1, 0, 1]
  let a = try box("A", CGRect(x: 0, y: 0, width: 200, height: 200), red), k = try box("K", CGRect(x: 20, y: 20, width: 60, height: 60), in: a, type: "ROUNDED_RECTANGLE", blue), over = try box("Over", CGRect(x: 100, y: 0, width: 50, height: 200), type: "ROUNDED_RECTANGLE", green)
  let (step, c) = try slice(CGRect(x: 10, y: 10, width: 120, height: 80), in: a); check("a slice", c.isSlice && c.p.name == "Slice 1" && c.parent === a && c.p.size == CGSize(width: 120, height: 80), c.p.name ?? "")
  check("without color or line", c.p.fills?.isEmpty != false && c.p.strokes?.isEmpty != false); check("the next one counts on", try slice(CGRect(x: 0, y: 0, width: 5, height: 5), in: a).1.p.name == "Slice 2")
  var refused = false; do { _ = try s.change([(c, [.paint(.fills, .add)])]) } catch { refused = true }; check("takes no fill", refused && c.p.fills?.isEmpty != false)

  // What a file holds
  let painter = Painter(s, g.archive); var one = ExportSpec(.png); one.alone = true; let e = try painter.export(c, one); check("its size", e.size == CGSize(width: 120, height: 80), "\(e.size)")
  check("what is under it", near(dot(e.data, 20, 20), [0, 0, 255, 255]) && near(dot(e.data, 80, 40), [255, 0, 0, 255]), "\(dot(e.data, 20, 20)) \(dot(e.data, 80, 40))"); check("not what lies over the frame", near(dot(e.data, 100, 40), [255, 0, 0, 255]), "\(dot(e.data, 100, 40))")
  check("no dashed line in it", near(dot(e.data, 0, 0), [255, 0, 0, 255]) && near(dot(e.data, 60, 0), [255, 0, 0, 255]) && (0..<12).allSatisfy { near(dot(e.data, $0, 0), [255, 0, 0, 255]) })
  one.alone = false; let all = try painter.export(c, one); check("with the layers that overlap", near(dot(all.data, 100, 40), [0, 255, 0, 255]) && near(dot(all.data, 20, 20), [0, 0, 255, 255]), "\(dot(all.data, 100, 40))")
  let (_, d) = try slice(CGRect(x: 80, y: 80, width: 60, height: 60), in: p); one.alone = true; let e2 = try painter.export(d, one); one.alone = false; let e3 = try painter.export(d, one); check("on the page the setting changes nothing", e2.data == e3.data && near(dot(e2.data, 30, 30), [0, 255, 0, 255]), "\(dot(e2.data, 30, 30))")
  one.size = .times(2); check("larger", try painter.export(d, one).size == CGSize(width: 120, height: 120)); for f in [ExportSpec.Format.svg, .pdf] { let v = try painter.export(c, ExportSpec(f)); check("as \(f)", v.size == CGSize(width: 120, height: 80) && v.data.count > 200, "\(v.size) \(v.data.count)") }
  let whole = try painter.export(a, ExportSpec(.png)); check("the frame doesn't show it", near(dot(whole.data, 10, 10), [255, 0, 0, 255]) && near(dot(whole.data, 60, 10), [255, 0, 0, 255]) && whole.size == CGSize(width: 200, height: 200), "\(whole.size)")
  let wide = try box("G", CGRect(x: 400, y: 0, width: 40, height: 40), blue), (_, far) = try slice(CGRect(x: -20, y: -20, width: 100, height: 100), in: wide); _ = far; let w2 = try painter.export(wide, ExportSpec(.png)); check("doesn't make what it is in larger", w2.size == CGSize(width: 40, height: 40), "\(w2.size)")

  // In auto layout it takes no room
  let row = try box("Row", CGRect(x: 0, y: 400, width: 300, height: 100), red), r1 = try box("R1", CGRect(x: 0, y: 0, width: 40, height: 40), in: row, type: "ROUNDED_RECTANGLE", blue); _ = try s.change([(row, [.flow(.direction(1))])]); let x = r1.pageFrame, (_, q) = try slice(CGRect(x: 5, y: 5, width: 30, height: 30), in: row)
  check("auto layout stays as it was", r1.pageFrame == x && q.p.transform?.tx == 5 && q.p.transform?.ty == 5, "\(r1.pageFrame) \(q.pageFrame)")

  // Undo, saving, moving and resizing
  _ = try s.change([(c, [.move(CGPoint(x: 30, y: 30)), .resize(CGSize(width: 50, height: 50))])]); check("moved and resized", c.p.size == CGSize(width: 50, height: 50) && c.p.transform?.tx == 30)
  try s.export(from: g.archive, to: out); let h = try Engine(out), hp = try h.scene.page(0); defer { h.stop() }; let back = hp.children.first { $0.p.name == "A" }?.children.first { $0.isSlice }; check("saved and opened", back?.p.size == CGSize(width: 50, height: 50) && back?.p.fills?.isEmpty != false && back?.p.name == "Slice 1", "\(String(describing: back?.p.size))")
  _ = step; _ = k; _ = over; print("slicetest: \(ok) checks passed, \(bad) failed"); return withExtendedLifetime((g, p, h, hp)) { bad == 0 } }
