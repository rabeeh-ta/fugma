import Foundation
import CoreGraphics
import FigCodec

/// One design alone, with other sizes and modes: what is tried can be taken back, and the file never hears of it.
func focusTest(_ t: DevCheck) throws {
  try focusSample(t)
  let (g, s, p) = try t.open("focus"); defer { g.stop() }; let m = s.modes; var set: GUID = 0, dense: GUID = 0, v: [GUID] = [], gap: GUID = 0
  _ = try s.recorded { set = try m.addSet("Theme", modes: ["Light", "Dark"]).1; v = try m.add([.init("Ground", .color, [.color([1, 1, 1, 1]), .color([0, 0, 0.2, 1])])], to: set).1; dense = try m.addSet("Density", modes: ["Roomy", "Tight"]).1; gap = try m.add([.init("Gap", .number, [.number(20), .number(4)])], to: dense).1[0]; _ = try m.addSet("Unused", modes: ["A", "B"]) }
  // Bars that go along with the width, a dot at the right, and a row with auto layout
  let f = try t.make(s, "FRAME", "Card", 100, 50, 300, 200, in: p), bar = try t.make(s, "FRAME", "Bar", 20, 20, 260, 40, in: f), dot = try t.make(s, "ROUNDED_RECTANGLE", "Dot", 270, 80, 10, 10, in: f), row = try t.make(s, "FRAME", "Row", 20, 120, 260, 40, in: f)
  for i in 0..<3 { _ = try t.make(s, "ROUNDED_RECTANGLE", "In \(i)", 10 + CGFloat(i) * 40, 10, 20, 20, in: row) }
  _ = try s.change([(bar, [.flow(.hold(across: 3, down: 0))]), (dot, [.flow(.hold(across: 2, down: 0))]), (row, [.flow(.start)]), (f, [.paint(.fills, .follow(0, v[0]))])]); _ = try s.bind([row], Bound.gap, to: gap)
  let (_, night) = try s.wrapInSection([f]); _ = try m.choose(m.modes(of: set)[1].id, for: set, on: [night]); let more = try t.make(s, "FRAME", "Beside", 500, 0, 50, 50, in: p)
  let e = Engine(beside: g); defer { e.stop() }; let d = try FocusDesign(e, f.index); let quick = try d.look(); t.check("shown before its modes are known", quick.choices.isEmpty && d.sets == nil && quick.box.size == CGSize(width: 300, height: 200)); d.know(FocusDesign.choices(e, f.index))
  func at(_ l: FocusDesign.Look, _ way: String...) -> CGRect { var n = l.root; for w in way { guard let c = n.children.first(where: { $0.p.name == w }) else { return .null }; n = c }; return n.pageFrame.offsetBy(dx: -l.box.minX, dy: -l.box.minY) }
  func shot(_ l: FocusDesign.Look) -> Data? { try? Painter(e.scene, g.archive).raster(l.root, scale: 1).photo.data }

  let l = try d.look(), first = shot(l); t.check("alone on its page", l.page.children.count == 1 && l.root.p.name == "Card" && l.box.size == CGSize(width: 300, height: 200) && d.size == l.box.size && d.resizes)
  t.check("the sets it follows, with their modes", l.choices.map(\.name).sorted() == ["Density", "Theme"], "\(l.choices.map(\.name))"); func choice(_ l: FocusDesign.Look, _ n: String) -> FocusDesign.Choice? { l.choices.first { $0.name == n } }; func now(_ l: FocusDesign.Look, _ n: String) -> String { choice(l, n).flatMap { c in c.modes.first { $0.id == c.now }?.name } ?? "" }
  t.check("the mode of the section around it", now(l, "Theme") == "Dark" && now(l, "Density") == "Roomy", now(l, "Theme") + now(l, "Density")); func ground(_ l: FocusDesign.Look) -> [CGFloat] { l.root.p.fills?.first?.color.prefix(3).map { ($0 * 100).rounded() / 100 } ?? [] }; t.check("in its colors", ground(l) == [0, 0, 0.2], "\(ground(l))")
  func inner(_ l: FocusDesign.Look) -> CGFloat { let r = l.root.children.first { $0.p.name == "Row" }?.children.map(\.pageFrame) ?? []; return r.count == 3 ? r[1].minX - r[0].maxX : -1 }; t.check("with its distances", inner(l) == 20, "\(inner(l))")

  let w = try d.look(.init(width: 400, height: 220)); t.check("wider", w.box.size == CGSize(width: 400, height: 220) && w.tries.width == 400 && w.tries.height == 220, "\(w.box)"); t.check("what holds on to both sides goes along", at(w, "Bar").width == 360 && at(w, "Dot").minX == 370 && at(w, "Row").minX == 20, "\(at(w, "Bar")) \(at(w, "Dot"))")
  t.check("the look before stays as it was", l.box.width == 300 && l.root.children.first { $0.p.name == "Bar" }?.p.size?.width == 260); let b2 = at(try d.look(.init(width: 180, height: 200)), "Bar"), w3 = try d.look(.init(width: 400, height: 220)); t.check("sizes don't add up", b2.width == 140 && at(w3, "Bar") == at(w, "Bar") && at(w3, "Dot") == at(w, "Dot"), "\(b2) \(at(w3, "Bar"))")
  t.check("limits", try d.look(.init(width: -5, height: 1e9)).box.size == CGSize(width: 1, height: 100_000)); t.check("its own size is no try", try d.look(.init(width: 300, height: 200)).tries.isEmpty)

  let light = m.modes(of: set)[0].id, tight = m.modes(of: dense)[1].id; let a = try d.look(.init(modes: [set: light])); t.check("another mode", ground(a) == [1, 1, 1] && now(a, "Theme") == "Light" && choice(a, "Theme")?.own == m.modes(of: set)[1].id, "\(ground(a)) \(now(a, "Theme"))")
  let b = try d.look(.init(width: 400, height: 200, modes: [set: light, dense: tight])); t.check("a size and two modes at once", ground(b) == [1, 1, 1] && inner(b) == 4 && at(b, "Bar").width == 360, "\(ground(b)) \(inner(b)) \(at(b, "Bar"))"); t.check("a mode that isn't there is no try", try d.look(.init(modes: [set: 12345, 777: light])).tries.isEmpty); t.check("nor the one it has", try d.look(.init(modes: [set: m.modes(of: set)[1].id])).tries.isEmpty)
  // One whose height comes from what is inside: only its width is tried, and it goes on fitting.
  let pile = try t.make(s, "FRAME", "Pile", 900, 0, 100, 300, in: p); for i in 0..<3 { _ = try t.make(s, "ROUNDED_RECTANGLE", "P\(i)", 0, CGFloat(i) * 60, 100, 40, in: pile) }; _ = try s.change([(pile, [.flow(.start)])]); _ = try s.change([(pile, [.flow(.size(1, .hug))])]); _ = try s.bind([pile], Bound.gap, to: gap); let edits = s.doc.edits, count = s.heads.count, saved = try bytes(g, t); let e1 = Engine(beside: g); defer { e1.stop() }; let u = try FocusDesign(e1, pile.index), y = try u.look(.init(width: 250, modes: [dense: tight]))
  t.check("a height that fits what is inside", u.size.height == 160 && y.box.size == CGSize(width: 250, height: 128) && y.tries.height == nil, "\(u.size) \(y.box.size)"); let y2 = try u.look(.init(height: 500)); t.check("until it is tried itself", y2.box.size == CGSize(width: 100, height: 500), "\(y2.box.size)")
  let z = try d.look(); t.check("back to how it was, to the pixel", z.box == l.box && first != nil && shot(z) == first && ground(z) == ground(l) && inner(z) == 20 && now(z, "Theme") == "Dark")
  t.check("the file never heard of it", s.doc.edits == edits && s.heads.count == count && f.p.size == CGSize(width: 300, height: 200) && bar.p.size?.width == 260); t.check("nor what is saved", try bytes(g, t) == saved)

  // Other kinds of designs
  let sec = try FocusDesign(e, night.index), q = try sec.look(.init(width: 900, height: 900)); t.check("a section keeps its size", !sec.resizes && q.tries.isEmpty && q.root.children.count == 1 && FocusDesign.choices(e, night.index).contains { $0.name == "Theme" })
  _ = try s.change([(more, [.visible(false)])]); let e2 = Engine(beside: g); defer { e2.stop() }; let h = try FocusDesign(e2, more.index).look(); t.check("a hidden one can be seen", h.root.p.visible != false && h.choices.isEmpty && more.p.visible == false)
  let main = try s.makeComponent([more]).1, copy = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 700, y: 0)).1; let e3 = Engine(beside: g); defer { e3.stop() }; for (n, i) in [("a main component", main.index), ("an instance", copy.index)] { let k = try FocusDesign(e3, i); let r = try k.look(.init(width: 80, height: 60)); t.check(n + " can be tried", k.resizes && r.box.size == CGSize(width: 80, height: 60)) }
  t.refused("one that isn't there") { _ = try FocusDesign(e3, s.heads.count + 9) }; _ = try s.delete([copy]); let e4 = Engine(beside: g); defer { e4.stop() }; t.refused("one that was deleted") { _ = try FocusDesign(e4, copy.index) }

  // A large one: time for one try
  let wide = try t.make(s, "FRAME", "Wide", 0, 2000, 4000, 1000, in: p); _ = try s.recorded { for i in 0..<3000 { _ = try s.create("ROUNDED_RECTANGLE", name: "Tile \(i)", in: wide, frame: CGRect(x: CGFloat(i % 100) * 40, y: CGFloat(i / 100) * 30, width: 30, height: 20)) } }
  let e5 = Engine(beside: g); defer { e5.stop() }; var from = Date(); let big = try FocusDesign(e5, wide.index); _ = try big.look(); let open = Date().timeIntervalSince(from) * 1000; from = Date(); for k in 0..<5 { _ = try big.look(.init(width: 3000 + CGFloat(k) * 100)) }; let each = Date().timeIntervalSince(from) * 200; print("   3000 layers: there in \(Int(open)) ms, another size in \(Int(each)) ms"); t.check("a large one", open < 3000 && each < 1500, "\(open) \(each)")
}
private func bytes(_ g: Engine, _ t: DevCheck) throws -> Data { let u = t.dir.appendingPathComponent("focus-bytes.fig"); try? FileManager.default.removeItem(at: u); try g.scene.export(from: g.archive, to: u); defer { try? FileManager.default.removeItem(at: u) }; return try Archive(u).view("canvas.fig").map { Data($0) } ?? Data() }

/// Designs to look at by hand: on the first page one in a dark section, one with notes and a main component, and on the second page a page of a site. All of them give way to other sizes.
func focusSample(_ t: DevCheck) throws {
  let (g, s, p) = try t.open("focus-app"); defer { g.stop() }; let m = s.modes; var set: GUID = 0, v: [GUID] = [], dense: GUID = 0, gap: GUID = 0
  _ = try s.recorded { set = try m.addSet("Theme", modes: ["Light", "Dark"]).1; v = try m.add([.init("Ground", .color, [.color([1, 1, 1, 1]), .color([0.12, 0.13, 0.16, 1])]), .init("Text", .color, [.color([0.1, 0.1, 0.12, 1]), .color([0.95, 0.95, 0.97, 1])]), .init("Field", .color, [.color([0.95, 0.95, 0.97, 1]), .color([0.2, 0.21, 0.25, 1])])], to: set).1
    dense = try m.addSet("Density", modes: ["Roomy", "Compact"]).1; gap = try m.add([.init("Space", .number, [.number(16), .number(6)])], to: dense).1[0] }
  func words(_ w: String, _ size: CGFloat, _ c: GUID?, in f: Node, _ x: CGFloat, _ y: CGFloat) throws -> Node { var n: Node!; _ = try s.recorded { var x0 = TextModel(); x0.base.size = size; x0.autoSize = 1; x0.replace(0..<0, with: w, style: 0); n = try s.createText(x0, in: f, at: CGPoint(x: x, y: y)); _ = try s.change([(n, [c.map { .paint(.fills, .follow(0, $0)) } ?? .paint(.fills, .color(0, [1, 1, 1]))])]) }; return n }
  func box(_ name: String, _ r: CGRect, _ c: GUID?, _ round: CGFloat, in f: Node) throws -> Node { let n = try t.make(s, "FRAME", name, r.minX, r.minY, r.width, r.height, in: f); _ = try s.change([(n, [c.map { .paint(.fills, .follow(0, $0)) } ?? .paint(.fills, .color(0, [0.2, 0.35, 0.95])), .radius(round)])]); return n }
  func screen(_ name: String, _ x: CGFloat, _ wide: CGFloat = 360, in p: Node) throws -> (Node, [String: Node]) {
    let f = try box(name, CGRect(x: x, y: 0, width: wide, height: 520), v[0], 16, in: p); var l: [String: Node] = [:]; l["Title"] = try words("Checkout", 24, v[1], in: f, 24, 32); l["Total"] = try words("$48.00", 15, v[1], in: f, wide - 80, 40); _ = try s.change([(l["Total"]!, [.flow(.hold(across: 2, down: 0))])])
    let list = try box("Lines", CGRect(x: 24, y: 96, width: wide - 48, height: 200), v[0], 0, in: f); for (i, k) in ["Address", "Delivery", "Payment"].enumerated() { let q = try box(k, CGRect(x: 0, y: CGFloat(i) * 64, width: wide - 48, height: 48), v[2], 8, in: list); _ = try words(k, 13, v[1], in: q, 16, 16); l[k] = q }
    _ = try s.change([(list, [.flow(.start)])]); _ = try s.change([(list, [.flow(.size(1, .hug)), .flow(.hold(across: 3, down: 0))])]); _ = try s.bind([list], Bound.gap, to: gap); _ = try s.change(list.children.map { ($0, [.flow(.size(0, .fill))]) })
    let b = try box("Pay", CGRect(x: 24, y: 448, width: wide - 48, height: 48), nil, 8, in: f), w = try words("Pay now", 14, nil, in: b, (wide - 48) / 2 - 28, 15); _ = try s.change([(b, [.flow(.hold(across: 3, down: 2))]), (w, [.flow(.hold(across: 1, down: 1))])]); l["Pay"] = b; return (f, l) }
  let (a, l) = try screen("Checkout", 0, in: p); _ = try s.mark([a], .ready); _ = try s.mark(a, note: "Prices come from the server. Keep the button at the bottom."); _ = try s.change(notes: l["Pay"]!, .add(LayerNote(text: "Shows a spinner while it waits", pins: ["HEIGHT", "CORNER_RADIUS"]))); _ = try s.change(notes: l["Title"]!, .add(LayerNote(text: "A heading of level 1")))
  let (b, _) = try screen("Checkout night", 460, in: p); let (_, night) = try s.wrapInSection([b]); _ = try m.choose(m.modes(of: set)[1].id, for: set, on: [night]); _ = try s.mark([b], .ready)
  let chip = try box("Chip", CGRect(x: 0, y: -160, width: 160, height: 40), nil, 20, in: p); _ = try words("New", 13, nil, in: chip, 66, 12); let main = try s.makeComponent([chip]).1; _ = try s.mark([main], .done); _ = try t.make(s, "FRAME", "Not marked", 940, 0, 200, 200, in: p)
  _ = try s.addPage("Site", at: 1); let q = try s.page(1); let (c, _) = try screen("Checkout wide", 0, 1200, in: q); _ = try s.mark([c], .ready); let (r, _) = try screen("Old checkout", 1300, 700, in: q); _ = try s.mark([r], .done)
  let big = try box("Wide", CGRect(x: 0, y: 800, width: 4000, height: 1000), v[0], 0, in: q); _ = try s.recorded { for i in 0..<3000 { _ = try s.create("ROUNDED_RECTANGLE", name: "Tile \(i)", in: big, frame: CGRect(x: CGFloat(i % 100) * 40, y: CGFloat(i / 100) * 30, width: 30, height: 20)) } }; _ = try s.mark([big], .ready)
  try t.again(g, "focus-app").stop()
}

/// How long the focus view needs for the largest designs of a file. Prints numbers only, and changes nothing.
func focusTimes(_ u: URL) throws {
  let g = try Engine(u); defer { g.stop() }; let s = g.scene; var l: [(Int, CGFloat)] = []
  for p in s.pages.indices { let kids = try g.sync { try s.page(p).children }; l += kids.compactMap { k in guard ["FRAME", "SYMBOL", "INSTANCE"].contains(k.p.type ?? ""), let z = k.p.size else { return nil }; return (k.index, z.width * z.height) } }
  var open: [Double] = [], modes: [Double] = [], tries: [Double] = [], refused = 0, wrong = 0, sets = 0; let before = s.doc.edits, count = s.heads.count, z = l.sorted { $0.1 > $1.1 }.prefix(60)
  for (i, _) in z {
    let t0 = CFAbsoluteTimeGetCurrent(), e = Engine(beside: g); defer { e.stop() }
    do {
      let d = try e.sync { let d = try FocusDesign(e, i); _ = try d.look(); return d }; open.append((CFAbsoluteTimeGetCurrent() - t0) * 1000); let t2 = CFAbsoluteTimeGetCurrent(), y = Engine(beside: g); defer { y.stop() }; sets += y.sync { FocusDesign.choices(y, i) }.isEmpty ? 0 : 1; modes.append((CFAbsoluteTimeGetCurrent() - t2) * 1000); guard d.resizes else { refused += 1; continue }
      let t1 = CFAbsoluteTimeGetCurrent(); let w = d.size.width + 100, x = try e.sync { try d.look(.init(width: w)) }; tries.append((CFAbsoluteTimeGetCurrent() - t1) * 1000); if abs(x.box.width - w) > 0.5 { wrong += 1 } } catch { refused += 1 } }
  func say(_ l: [Double]) -> String { let k = l.sorted(); return k.isEmpty ? "none" : String(format: "middle %.1f ms, slowest %.1f ms", k[k.count / 2], k[k.count - 1]) }
  print("\(l.count) designs, \(z.count) opened: \(say(open)); wider: \(say(tries)); finding modes: \(say(modes)); \(sets) follow modes, \(refused) can’t change size, \(wrong) got another width; file \(s.doc.edits == before && s.heads.count == count ? "untouched" : "CHANGED")") }
