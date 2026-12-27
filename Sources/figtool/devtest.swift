import Foundation
import CoreGraphics
import ImageIO
import FigCodec

/// figtool folder devtest : what Dev Mode shows and writes: marks with their notes.
func devTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let t = DevCheck(dir)
  for (name, f) in [("marks", markTest), ("assets", assetTest), ("links", linkTest), ("units", unitTest), ("variables", variableTest), ("ready", readyTest), ("categories", categoryTest), ("view code", viewCodeTest), ("tryout", tryoutTest), ("carry", carryTest), ("pair", pairTest), ("focus", focusTest)] { let was = (t.ok, t.bad); try f(t); print("\(name): \(t.ok - was.0) passed, \(t.bad - was.1) failed") }
  print("dev mode: \(t.ok) checks passed, \(t.bad) failed"); return t.bad == 0
}

/// A new file for each part, and the checks they share.
final class DevCheck {
  let dir: URL; var ok = 0, bad = 0
  init(_ d: URL) { dir = d }
  func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  func refused(_ w: String, _ f: () throws -> Void) { do { try f(); check(w + ": refused", false) } catch { check(w, error is Refusal, "\(error)") } }
  func open(_ name: String) throws -> (Engine, Scene, Node) { let u = dir.appendingPathComponent(name + ".fig"); try? FileManager.default.removeItem(at: u); try Blank.write(to: u); let g = try Engine(u), p = try g.scene.page(0); g.scene.shown = p; return (g, g.scene, p) }
  /// Writes the file and opens it again.
  func again(_ g: Engine, _ name: String) throws -> Engine { let v = dir.appendingPathComponent(name + "-out.fig"); try? FileManager.default.removeItem(at: v); try g.scene.export(from: g.archive, to: v); return try Engine(v) }
  func make(_ s: Scene, _ type: String = "FRAME", _ name: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat = 100, _ h: CGFloat = 100, in home: Node) throws -> Node { var n: Node!; _ = try s.recorded { n = try s.create(type, name: name, in: home, frame: CGRect(x: x, y: y, width: w, height: h)) }; return n }
}
/// Found by its id: records that were made and taken back aren't written, so numbers can change.
func node(_ e: Engine, _ i: GUID) -> Node? { (try? e.scene.page(0)).flatMap { p in func go(_ n: Node) -> Node? { e.scene.guid(of: n.index) == i ? n : n.insideInstance ? nil : n.children.lazy.compactMap(go).first }; return go(p) } }

private func markTest(_ t: DevCheck) throws {
  let (g, s, p) = try t.open("marks"); defer { g.stop() }
  let a = try t.make(s, "FRAME", "A", 0, 0, in: p), b = try t.make(s, "FRAME", "B", 200, 0, in: p), inner = try t.make(s, "FRAME", "Inner", 10, 10, 50, 50, in: a), box = try t.make(s, "ROUNDED_RECTANGLE", "Box", 400, 0, in: p)
  let (ss, sec) = try s.wrapInSection([b]); _ = ss; let (os, outer) = try s.wrapInSection([sec]); _ = os; t.check("a section in a section", sec.parent === outer && b.parent === sec)
  func raw(_ n: Node) throws -> [String: Any]? { let l = ((try s.fields(s.pages[0], ["handoffStatusMap"]))["handoffStatusMap"] as? [String: Any])?["entries"] as? [[String: Any]] ?? []; return l.first { ($0["guid"] as? String).flatMap { Scene.guid($0) } == s.guid(of: n.index) }?["handoffStatus"] as? [String: Any] }
  func own(_ n: Node) throws -> [String: Any]? { (try s.fields(n.index, ["sectionStatusInfo"]))["sectionStatusInfo"] as? [String: Any] }
  func one(_ w: String, _ f: () throws -> Step) throws { let was = [a, b, sec, outer].map { s.handoffMark($0) }, st = try f(), now = [a, b, sec, outer].map { s.handoffMark($0) }; t.check(w + ": something changed", !st.isEmpty); let back = s.revert(st, g.archive); t.check(w + ": undone", [a, b, sec, outer].map { s.handoffMark($0) } == was); _ = s.revert(back, g.archive); t.check(w + ": done again", [a, b, sec, outer].map { s.handoffMark($0) } == now) }

  t.check("nothing is marked", s.handoffMark(a) == .init()); t.refused("a note without a mark") { _ = try s.mark(a, note: "Hello") }
  try one("ready") { try s.mark([a], .ready) }; t.check("it is ready, and says since when", s.handoff(a) == .ready && abs(s.handoffMark(a).time?.timeIntervalSinceNow ?? 99) < 30); try t.check("what it was before", raw(a)?["prevStatus"] as? String == "NONE" && raw(a)?["status"] as? String == "BUILD" && raw(a)?["description"] == nil)
  try t.check("the same again is nothing", s.mark([a], .ready).isEmpty)
  try one("a note") { try s.mark(a, note: "  New buttons, “Save” & <b>\nand a second line 🙂 \n") }; t.check("as it was typed, without the spaces around it", s.handoffMark(a).note == "New buttons, “Save” & <b>\nand a second line 🙂", s.handoffMark(a).note)
  try t.check("a note doesn't touch the status before", raw(a)?["prevStatus"] as? String == "NONE"); try t.check("the same note is nothing", s.mark(a, note: "New buttons, “Save” & <b>\nand a second line 🙂").isEmpty)
  try one("completed") { try s.mark([a], .done) }; try t.check("the note stays", s.handoffMark(a).note.hasPrefix("New buttons") && raw(a)?["status"] as? String == "COMPLETED" && raw(a)?["prevStatus"] as? String == "BUILD")
  try one("no note") { try s.mark(a, note: " ") }; try t.check("the field is gone", raw(a)?["description"] == nil && s.handoff(a) == .done); try one("another note") { try s.mark(a, note: "Second") }
  try one("not marked") { try s.mark([a], .none) }; try t.check("the note goes with the mark", s.handoffMark(a).note == "" && raw(a)?["description"] == nil); try t.check("nothing to take away", s.mark([a, b], .none).isEmpty)
  try one("ready once more") { try s.mark([a], .ready) }; t.check("an old note doesn't come back", s.handoffMark(a).note == "")

  // Where a mark can be
  t.refused("a rectangle") { _ = try s.mark([box], .ready) }; t.refused("a frame in a frame") { _ = try s.mark([inner], .ready) }; t.refused("the page") { _ = try s.mark([p], .ready) }; t.refused("a good one and a bad one") { _ = try s.mark([b, box], .ready) }; t.check("the good one stayed as it was", s.handoff(b) == .none)
  let (gs, group) = try s.group([a, box], frame: false); t.refused("a group") { _ = try s.mark([group], .ready) }; t.check("a frame that went into a group keeps its mark, and it can be taken away", s.handoff(a) == .ready && !s.canMark(a)); _ = s.revert(try s.mark([a], .none), g.archive); _ = s.revert(gs, g.archive); t.check("not in a group any more", a.parent === p)
  try one("a frame in a section in a section") { try s.mark([b], .ready) }; _ = try s.mark(b, note: "Inside")
  try one("a section around a marked frame") { try s.mark([outer], .ready) }; t.check("what is in it keeps its own", s.handoff(b) == .ready && s.handoffMark(b).note == "Inside" && s.handoff(sec) == .none); t.refused("a section in a marked one") { _ = try s.mark([sec], .ready) }; t.refused("another mark inside a marked one") { _ = try s.mark([b], .done) }
  try one("a mark inside a marked one is taken away") { try s.mark([b], .none) }; try one("the outer one is taken away") { try s.mark([outer], .none) }
  try one("a section with what is in it") { try s.mark([b, sec, a], .done) }; t.check("only the section, and the other frame", s.handoff(sec) == .done && s.handoff(b) == .none && s.handoff(a) == .done)
  _ = try s.mark(sec, note: "For the section"); try t.check("a section says it in both places", own(sec)?["description"] as? String == "For the section" && raw(sec)?["description"] as? String == "For the section" && own(sec)?["status"] as? String == "COMPLETED"); try t.check("a frame only on the page", own(a) == nil)

  // Copies, components
  let twin = try s.duplicate([sec], by: CGPoint(x: 900, y: 0)).1[0]; try t.check("a copy isn't marked", s.handoff(twin) == .none && own(twin) == nil && s.handoff(sec) == .done)
  let main = try s.makeComponent([try t.make(s, "FRAME", "Part", 0, 900, in: p)]).1; t.check("a component", s.canMark(main)); try one("a component is marked") { try s.mark([main], .ready) }; _ = try s.mark(main, note: "Main"); try t.check("in both places too", own(main)?["description"] as? String == "Main" && s.handoffMark(main).note == "Main")

  // Written and opened again, and what the entry had stays
  let e = try t.again(g, "marks"); defer { e.stop() }; func same(_ n: Node) -> Bool { node(e, s.guid(of: n.index)).map { e.scene.handoffMark($0) } == s.handoffMark(n) }; t.check("the same when opened again", [a, b, sec, outer, main].allSatisfy(same) && node(e, s.guid(of: sec.index)).map { e.scene.handoffMark($0).note } == "For the section")
  let was = s.doc.edits[s.pages[0]]; _ = s.revert(try s.mark([a], .none), g.archive); t.check("undo brings back the very bytes", was != nil && s.doc.edits[s.pages[0]] == was)
}

private func assetTest(_ t: DevCheck) throws {
  let (g, s, p) = try t.open("assets"); defer { g.stop() }; func sample(_ w: Int, _ h: Int, _ kind: String, _ c: CGColor) -> Data {
    let x = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!; x.setFillColor(c); x.fill(CGRect(x: 0, y: 0, width: w, height: h)); let d = NSMutableData(), o = CGImageDestinationCreateWithData(d, kind as CFString, 1, nil)!; CGImageDestinationAddImage(o, x.makeImage()!, nil); CGImageDestinationFinalize(o); return d as Data }
  let png = try Photo(sample(80, 40, "public.png", CGColor(red: 1, green: 0, blue: 0, alpha: 1)), name: "Red"), jpg = try Photo(sample(64, 64, "public.jpeg", CGColor(red: 0, green: 0, blue: 1, alpha: 1)), name: "Blue"), gif = try Photo(sample(20, 20, "com.compuserve.gif", CGColor(red: 0, green: 1, blue: 0, alpha: 1)), name: "Green")
  t.check("endings", [("public.png", "png"), ("public.jpeg", "jpg"), ("com.compuserve.gif", "gif"), ("public.tiff", "tiff"), ("com.microsoft.bmp", "bmp"), ("public.heic", "heic")].allSatisfy { fileEnding(of: sample(30, 30, $0.0, CGColor(gray: 0.5, alpha: 1))) == $0.1 }); t.check("no ending for something else", fileEnding(of: Data("hello".utf8)) == nil && fileEnding(of: Data()) == nil)
  let home = try t.make(s, "FRAME", "Home", 0, 0, 800, 600, in: p), black: [CGFloat] = [0, 0, 0, 1]
  func list(_ l: [Node], icons: Bool = true, most: Int = 20_000) -> AssetSurvey { g.shared { pause in s.assets(in: l, g.archive, icons: icons, most: most, pause) } ?? AssetSurvey() }
  func told(_ v: AssetSurvey) -> [String] { v.list.map { "\($0.picture == nil ? "icon" : $0.picture == png.hash ? "red" : $0.picture == jpg.hash ? "blue" : "green") \($0.name) \($0.uses)\($0.missing ? " missing" : "")" } }
  t.check("nothing in an empty frame", list([home]).list.isEmpty)
  // Pictures
  func put(_ x: Photo, _ name: String, _ at: CGPoint, in n: Node) throws -> Node { let l = try s.place([x], at: at, in: n, g.archive).1; _ = try s.change([(l[0], [.rename(name)])]); return l[0] }
  let one = try put(png, "Cover", CGPoint(x: 60, y: 60), in: home); _ = try put(png, "Cover again", CGPoint(x: 160, y: 60), in: home); let blue = try put(jpg, "", CGPoint(x: 300, y: 60), in: home)
  t.check("each picture once", told(list([home])) == ["red Cover 2", "blue  1"], "\(told(list([home])))"); t.check("one of several layers", told(list([one, blue])) == ["red Cover 1", "blue  1"])
  let ring = try t.make(s, "FRAME", "Ring", 400, 300, in: home); _ = try s.change([(ring, [.paint(.strokes, .add), .strokeWeight(6)])]); _ = try s.fill([ring], with: gif, .strokes, at: 0, g.archive); t.check("a picture as a stroke", told(list([ring])) == ["green Ring 1"], "\(told(list([ring])))")
  _ = try s.change([(blue, [.visible(false)])]); t.check("not what is hidden", !told(list([home])).contains { $0.hasPrefix("blue") }); t.check("but when it is what was chosen", told(list([blue])) == ["blue  1"]); _ = try s.change([(blue, [.visible(true)])])
  t.check("the bytes are what was put in", try g.archive.read("images/" + png.hash) == png.data); g.archive.added["images/" + jpg.hash] = nil; t.check("a picture the file doesn't have", told(list([blue])) == ["blue  1 missing"]); g.archive.added["images/" + jpg.hash] = jpg.data
  // Icons
  func path(_ k: CGFloat) -> CGPath { let q = CGMutablePath(); q.move(to: CGPoint(x: 2, y: 2)); q.addLine(to: CGPoint(x: k - 2, y: k / 2)); q.addLine(to: CGPoint(x: 2, y: k - 2)); q.closeSubpath(); return q }
  func shape(_ k: CGFloat, _ name: String, _ x: CGFloat, _ y: CGFloat, in n: Node, _ c: [CGFloat]? = nil) throws -> Node { var v: Node!; _ = try s.recorded { v = try s.createVector(path(k), evenOdd: false, fill: c ?? black, stroke: nil, weight: 1, cap: 0, join: 0, name: name, in: n, at: CGPoint(x: x, y: y)) }; return v }
  func icon(_ name: String, _ x: CGFloat, _ y: CGFloat, in n: Node, _ c: [CGFloat]? = nil) throws -> Node { let f = try t.make(s, "FRAME", name, x, y, 24, 24, in: n); _ = try s.change([(f, [.paint(.fills, .remove(0))])]); _ = try shape(20, "Path", 2, 2, in: f, c); return f }
  let tools = try t.make(s, "FRAME", "Tools", 0, 700, 600, 200, in: p), play = try icon("play", 10, 10, in: tools); t.check("a frame around a shape", told(list([tools])) == ["icon play 1"], "\(told(list([tools])))"); t.check("the icon itself", told(list([play])) == ["icon play 1"]); t.check("switched off", list([tools], icons: false).list.isEmpty)
  let button = try t.make(s, "FRAME", "Button", 60, 10, 40, 40, in: tools), in1 = try icon("star", 8, 8, in: button); t.check("not the button around it", told(list([button])) == ["icon star 1"], "\(told(list([button])))"); _ = in1
  let row = try t.make(s, "FRAME", "Row", 120, 10, 60, 24, in: tools); _ = try s.change([(row, [.paint(.fills, .remove(0))])]); _ = try icon("left", 0, 0, in: row); _ = try icon("right", 30, 0, in: row); t.check("each icon of a row", told(list([row])) == ["icon left 1", "icon right 1"] || told(list([row])) == ["icon right 1", "icon left 1"], "\(told(list([row])))")
  let words = try t.make(s, "FRAME", "Badge", 200, 10, 40, 24, in: tools); _ = try s.change([(words, [.paint(.fills, .remove(0))])]); _ = try s.recorded { var m = TextModel(); m.base.size = 12; m.autoSize = 1; m.replace(0..<0, with: "New", style: 0); _ = try s.createText(m, in: words, at: .zero) }; t.check("no icon with words in it", list([words]).list.isEmpty)
  let art = try t.make(s, "FRAME", "Art", 300, 10, 200, 150, in: tools); for k in 0..<7 { _ = try shape(30, "Leaf \(k)", CGFloat(k) * 25, 20, in: art) }; t.check("the parts of a large drawing are no icons", list([art]).list.isEmpty, "\(told(list([art])))"); t.check("one part, chosen itself", list([art.children[0]]).list.count == 1)
  let large = try shape(200, "Large", 0, 1000, in: p); t.check("nothing large", list([large]).list.isEmpty)
  // The same component several times is one icon, in another color or size it is another one.
  let main = try s.makeComponent([icon("bell", 0, 1300, in: p)]).1; let copies = try (0..<3).map { k in try s.placeCopy(of: main.index, in: tools, at: CGPoint(x: 10 + CGFloat(k) * 40, y: 80)).1 }; let bells = told(list(copies)); t.check("copies of a component are one", bells == ["icon bell 3"], "\(bells)")
  let inside = copies[2].children[0]; _ = try s.change([(inside, [.paint(.fills, .color(0, [1, 0, 0, 1]))])]); let again = tools.children.filter { $0.p.type == "INSTANCE" }; t.check("in another color it is another one", told(list(again)).count == 2, "\(told(list(again)))")
  t.check("only so many layers", list([home, tools], most: 5).cut); t.check("ended from outside", s.assets(in: [home], g.archive, { false }) == nil || home.children.count < 32)
  // Files
  let e = try t.again(g, "assets"); defer { e.stop() }; let h2 = node(e, s.guid(of: home.index))!, l2 = e.shared { pause in e.scene.assets(in: [h2], e.archive, pause) }; t.check("the same when opened again", l2.map(told) == told(list([home])), "\(l2.map(told) ?? [])"); t.check("its bytes too", try e.archive.read("images/" + png.hash) == png.data)
  t.check("names", ExportSpec.path("").file == "Layer" && ExportSpec.path("a/b").folders == ["a"] && ExportSpec.path("../x").folders.isEmpty)
}

private func linkTest(_ t: DevCheck) throws {
  let (g, s, p) = try t.open("links"); defer { g.stop() }; let a = try t.make(s, "FRAME", "A", 0, 0, in: p), inner = try t.make(s, "ROUNDED_RECTANGLE", "Inner", 10, 10, 40, 40, in: a)
  // What counts as a page
  for (w, x) in [("https://example.com/a?b=c#d", "https://example.com/a?b=c#d"), ("  example.com/docs ", "https://example.com/docs"), ("HTTP://Example.com", "HTTP://Example.com"), ("localhost:3000/x", "https://localhost:3000/x")] { t.check("a page: \(w)", DevLink.page(w)?.absoluteString == x, "\(DevLink.page(w)?.absoluteString ?? "none")") }
  for w in ["", " ", "javascript:alert(1)", "file:///etc/passwd", "mailto:someone", "ftp://example.com", "data:text/html,hi", "x-something://open", "https://", "two words.com", "word", "tel:12345", String(repeating: "a", count: 5000) + ".com"] { t.check("no page: \(w.prefix(20))", DevLink.page(w) == nil); t.refused("not added: \(w.prefix(20))") { _ = try s.add(devLink: w, to: a) } }
  t.check("a link from a file needs all of it", DevLink.page("example.com", plain: false) == nil && DevLink.page("https://example.com", plain: false) != nil)
  // On a layer
  func l(_ n: Node) -> [String] { s.devLinks(n).map { $0.url + ($0.home == .main ? " main" : $0.home == .set ? " set" : "") } }
  let one = try s.add(devLink: "example.com/one", to: a); t.check("one", l(a) == ["https://example.com/one"]); let two = try s.add(devLink: "https://example.com/two/", name: " Second ", to: a); t.check("two, in the order they came", l(a) == ["https://example.com/one", "https://example.com/two/"]); t.check("titles", s.devLinks(a).map(\.title) == ["example.com/one", "Second"])
  t.refused("the same twice") { _ = try s.add(devLink: "https://example.com/one", to: a) }; let back = s.revert(two, g.archive); t.check("undone", l(a).count == 1); _ = s.revert(back, g.archive); t.check("done again", l(a).count == 2); try t.check("not there, nothing to delete", s.remove(devLink: "https://example.com/nine", from: a).isEmpty)
  _ = try s.add(devLink: "https://example.com/shape", to: inner); t.check("on any layer", l(inner) == ["https://example.com/shape"] && l(a).count == 2); t.refused("the page") { _ = try s.add(devLink: "https://example.com", to: p) }
  let gone = try s.remove(devLink: "https://example.com/one", from: a); t.check("deleted", l(a) == ["https://example.com/two/"]); _ = s.revert(gone, g.archive); t.check("and back", l(a).count == 2)
  let free = try t.make(s, "FRAME", "Free", 0, 200, in: p); for (w, ok) in try s.checkDevLinks(on: free, g.archive) { t.check(w, ok) }
  // Components
  let main = try s.makeComponent([try t.make(s, "FRAME", "Part", 0, 400, in: p)]).1, part = try t.make(s, "ROUNDED_RECTANGLE", "In part", 5, 5, 20, 20, in: main); _ = try s.add(devLink: "https://example.com/main", to: main); _ = try s.add(devLink: "https://example.com/part", to: part); let copy = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 300, y: 400)).1
  t.check("a copy has the links of its component", l(copy) == ["https://example.com/main main"], "\(l(copy))"); t.check("and not as its own", try (s.fields(copy.index, ["pluginData"]))["pluginData"] == nil); _ = try s.add(devLink: "https://example.com/copy", to: copy); t.check("its own come first", l(copy) == ["https://example.com/copy", "https://example.com/main main"] && l(main) == ["https://example.com/main"])
  t.check("nothing to delete that is the component's", try s.remove(devLink: "https://example.com/main", from: copy).isEmpty); let deep = copy.children[0]; t.check("a layer in a copy", l(deep) == ["https://example.com/part main"]); t.refused("not on a layer in a copy") { _ = try s.add(devLink: "https://example.com/x", to: deep) }
  let twin = try s.makeComponent([try t.make(s, "FRAME", "Other", 0, 600, in: p)]).1, set = try s.combine([main, twin]).1; _ = try s.add(devLink: "https://example.com/set", to: set); let c2 = p.children.first { $0.p.type == "INSTANCE" }!; t.check("and those of the component set", l(c2) == ["https://example.com/copy", "https://example.com/main main", "https://example.com/set set"], "\(l(c2))"); t.check("a component has those of its set", l(set.children.first { $0.p.name?.contains("Part") == true || $0.index == main.index }!).contains("https://example.com/set set"))
  // Out and in again
  let e = try t.again(g, "links"); defer { e.stop() }; for n in [a, inner, c2, set] { t.check("the same when opened again", node(e, s.guid(of: n.index)).map { e.scene.devLinks($0) } == s.devLinks(n)) }
  _ = one }

private func unitTest(_ t: DevCheck) throws {
  let (g, s, p) = try t.open("units"); defer { g.stop() }; let row = try t.make(s, "FRAME", "Row", 0, 0, 200, 100, in: p); _ = try s.change([(row, [.flow(.start)])]); _ = try s.change([(row, [.flow(.gap(12)), .flow(.pads([16, 8, 16, 8])), .radius(6), .paint(.strokes, .add), .strokeWeight(1), .effect(.add(1))])]); _ = try s.change([(row, [.resize(CGSize(width: 201, height: 100))])])
  _ = try t.make(s, "ROUNDED_RECTANGLE", "One", 0, 0, 20, 20, in: row); _ = try t.make(s, "ROUNDED_RECTANGLE", "Two", 0, 0, 20, 20, in: row); let x = try s.specs(row), css = x.code(.css), rem = x.code(.css, in: .init("rem"))
  t.check("nothing changes without a choice", css == x.code(.css, in: .init("px")) && x.code(.swiftUI) == x.code(.swiftUI, in: .init("pt")) && x.code(.compose) == x.code(.compose, in: .init("dp"))); t.check("pixels", css.contains("gap: 12px") && css.contains("padding: 8px 16px") && css.contains("border-radius: 6px"), css)
  t.check("rem", rem.contains("gap: 0.75rem") && rem.contains("padding: 0.5rem 1rem") && rem.contains("border-radius: 0.375rem") && !rem.contains("px"), rem); t.check("rem on a page with another size", x.code(.css, in: .init("rem", 10)).contains("gap: 1.2rem"))
  let pt = x.code(.swiftUI, in: .init("pt", 2)); t.check("points of a design drawn twice as large", pt.contains("spacing: 6") && pt.contains("cornerRadius: 3") && pt.contains(".padding(.horizontal, 8)") && pt.contains("width: 100.5"), pt); t.check("colors and opacity aren't lengths", Set(pt.split(separator: "\n").filter { $0.contains("background") }).allSatisfy { x.code(.swiftUI).contains($0.split(separator: "(").last!) })
  let dp = x.code(.compose, in: .init("dp", 2)), px = x.code(.compose, in: .init("px")); t.check("dp", dp.contains("spacedBy(6.dp") && dp.contains("RoundedCornerShape(3.dp)"), dp); t.check("px in Compose says what to do", px.contains("spacedBy(12.px") && px.contains("LocalDensity") && !px.contains(".dp"), px)
  var words: Node!; _ = try s.recorded { var m = TextModel(); m.base.size = 14; m.autoSize = 1; m.replace(0..<0, with: "Hello", style: 0); words = try s.createText(m, in: p, at: CGPoint(x: 0, y: 300)) }; let w = try s.specs(words); t.check("text in rem and sp", w.code(.css, in: .init("rem")).contains("font-size: 0.875rem") && w.code(.compose, in: .init("dp", 2)).contains("fontSize = 7.sp") && w.code(.css, in: .init("rem")).contains("font-weight: 400"), w.code(.css, in: .init("rem")))
  t.check("a list and the canvas", Specs.length(12, nil) == "12" && Specs.length(12, .init("px")) == "12" && Specs.length(12, .init("pt")) == "12" && Specs.length(12, .init("rem")) == "0.75 rem" && Specs.length(13, .init("rem")) == "0.8125 rem" && Specs.length(12, .init("pt", 3)) == "4 pt" && Specs.length(0, .init("rem")) == "0 rem")
  t.check("no odd scales", [0, -1, .nan, .infinity, 1e9].allSatisfy { Specs.Unit("rem", $0).per == 16 && Specs.Unit("dp", $0).per == 1 } && Specs.Unit("px", 3).per == 1); t.check("units of each language", Specs.Code.allCases.allSatisfy { $0.units.count == 2 && $0.units.contains("px") }) }

private func variableTest(_ t: DevCheck) throws {
  t.check("names in CSS", Specs.cssName("🔵 Blue 0000FF") == "--Blue-0000FF" && Specs.cssName("Thin-100") == "--Thin-100" && Specs.cssName("spacer/3") == "--spacer-3" && Specs.cssName("Background/Positive/Default") == "--Background-Positive-Default")
  let (g, s, p) = try t.open("variables"); defer { g.stop() }; let m = s.modes; var base: GUID = 0, theme: GUID = 0, green: GUID = 0, positive: GUID = 0, gap: GUID = 0, thin: GUID = 0, word: GUID = 0
  _ = try s.recorded {
    base = try m.addSet("Primitives").1; theme = try m.addSet("Theme", modes: ["Light", "Dark"]).1; green = try m.add([.init("Green/500", .color, [.color([20 / 255, 174 / 255, 92 / 255, 1])])], to: base).1[0]
    positive = try m.add([.init("Background/Positive/Default", .color, [.link(green), .color([0, 0, 0, 0.5])], note: "Behind good news")], to: theme).1[0]; let l = try m.add([.init("Space 3", .number, [.number(12), .number(16)]), .init("Thin-100", .number, [.number(100), .number(100)]), .init("Thin", .text, [.text("Thin"), .text("Thin")])], to: theme).1; (gap, thin, word) = (l[0], l[1], l[2]) }
  let row = try t.make(s, "FRAME", "Row", 0, 0, 200, 100, in: p); _ = try s.change([(row, [.flow(.start)])]); _ = try s.change([(row, [.paint(.fills, .follow(0, positive))])]); _ = try s.bind([row], Bound.gap, to: gap); let x = try s.specs(row), css = x.code(.css)
  t.check("variables in CSS", css.contains("background: var(--Background-Positive-Default, #14AE5C)") && css.contains("gap: var(--Space-3, 12px)"), css); t.check("and in rem", x.code(.css, in: .init("rem")).contains("var(--Space-3, 0.75rem)")); t.check("their names in the code", Set(x.mentions(.css).map(\.id)) == [positive, gap] && x.mentions(.css).allSatisfy { css.contains($0.text) } && x.code(.swiftUI).contains("Background/Positive/Default"))
  // Names given for each platform.
  _ = try s.recorded { _ = try m.code(positive, "WEB", "--bg-ok"); _ = try m.code(positive, "iOS", "Color.bgOK"); _ = try m.code(positive, "ANDROID", "Theme.colors.bgOk"); _ = try m.code(gap, "WEB", "$space-3"); _ = try m.code(gap, "iOS", "Space.three"); _ = try m.code(gap, "ANDROID", "Space.Three") }
  let y = try s.specs(row); t.check("a name for the web", y.code(.css).contains("background: var(--bg-ok, #14AE5C)") && y.code(.css).contains("gap: $space-3;"), y.code(.css)); _ = try m.code(positive, "WEB", "var(--bg-ok)"); t.check("one that is written out is left alone", try s.specs(row).code(.css).contains("background: var(--bg-ok);")); t.check("names for apps", y.code(.swiftUI).contains(".background(Color.bgOK)") && y.code(.swiftUI).contains("spacing: Space.three") && y.code(.compose).contains(".background(Theme.colors.bgOk") && y.code(.compose).contains("spacedBy(Space.Three"), y.code(.swiftUI) + y.code(.compose))
  t.check("every name can be found", Specs.Code.allCases.allSatisfy { c in y.code(c).isEmpty == false && y.mentions(c).contains { $0.id == positive && y.code(c).contains($0.text) } })
  // Weight: only a number is named.
  var words: Node!; _ = try s.recorded { var x = TextModel(); x.base.size = 14; x.autoSize = 1; x.replace(0..<0, with: "Hello", style: 0); words = try s.createText(x, in: p, at: CGPoint(x: 0, y: 300)) }
  _ = try s.bind([words], [29], to: thin); let told = try s.specs(words).code(.css); t.check("a weight that is a number", told.contains("font-weight: var(--Thin-100, "), told); _ = try s.bind([words], [29], to: word); t.check("a weight that is a word", try !s.specs(words).code(.css).contains("font-weight: var("))
  // What there is to say about one.
  let a = m.story(positive, at: row)!; t.check("its set and modes", a.name == "Background/Positive/Default" && a.collection == "Theme" && a.modes.map(\.name) == ["Light", "Dark"] && a.mode == a.modes[0].id && a.note == "Behind good news" && !a.library); t.check("the way to its value", a.chain.map(\.name) == ["Green/500"] && a.chain[0].mode == nil && a.text == "#14AE5C", a.text); t.check("where and how", a.scopes == ["Everywhere"] && a.code.map(\.title) == ["Web", "Android", "iOS"] && a.code[0].text == "var(--bg-ok)")
  let d = m.story(positive, mode: a.modes[1].id, at: row)!; t.check("another mode", d.mode == a.modes[1].id && d.chain.isEmpty && d.text == "#000000 50%", d.text); t.check("a mode it doesn't have", m.story(positive, mode: 1, at: row)?.mode == a.mode); t.check("without a name for code", m.story(green)?.code.map(\.text) == ["var(--Green-500)"]); t.check("not a variable", m.story(1) == nil)
  _ = try m.offer([positive], in: []); t.check("offered nowhere", m.story(positive)?.scopes == ["Nowhere"]); _ = try m.offer([positive], in: ["FRAME_FILL", "STROKE"]); t.check("offered in places", m.story(positive)?.scopes == ["Frame fill", "Stroke"])
  // A variable that is gone.
  let gone = try m.delete([green]); let lost = m.story(positive, at: row)!; t.check("a link to nothing", lost.chain.last?.name == "Missing variable" || lost.chain.isEmpty, lost.chain.map(\.name).joined()); _ = s.revert(gone, g.archive); t.check("back again", m.story(positive, at: row)?.chain.map(\.name) == ["Green/500"])
  // Which could stand in.
  func names(_ v: Modes.Value, _ u: String?) -> [String] { m.suggestions(for: v, use: u, at: row).map(\.about.name) }; let ink = Modes.Value.color([20.0 / 255.0, 174.0 / 255.0, 92.0 / 255.0, 1])
  t.check("the same color", names(ink, "FRAME_FILL") == ["Green/500", "Background/Positive/Default"], names(ink, "FRAME_FILL").joined(separator: ", ")); t.check("only where it is offered", names(ink, "TEXT_FILL") == ["Green/500"]); t.check("exactly", names(.color([21.0 / 255.0, 174.0 / 255.0, 92.0 / 255.0, 1]), nil).isEmpty && names(.color([20.0 / 255.0, 174.0 / 255.0, 92.0 / 255.0, 0.5]), nil).isEmpty); t.check("a number", names(.number(12), "GAP") == ["Space 3"] && names(.number(12.1), "GAP").isEmpty); t.check("places of fields", Modes.use(field: "STACK_PADDING_TOP") == "GAP" && Modes.use(field: "RECTANGLE_TOP_LEFT_CORNER_RADIUS") == "CORNER_RADIUS" && Modes.use(field: "WIDTH") == "WIDTH_HEIGHT" && Modes.use(field: "SOMETHING") == nil)
  let before = s.doc.edits.count; _ = m.story(positive); _ = names(ink, nil); t.check("looking changes nothing", s.doc.edits.count == before) }
