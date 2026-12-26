import Foundation
import CoreGraphics
import FigCodec
import simd

/// figtool folder textpathtest : a text on a path. It is drawn as it is stored, goes back into the file byte for byte, and every change either keeps its words and letters or is refused.
func textPathTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("path.fig"), v = dir.appendingPathComponent("path-two.fig"), w = dir.appendingPathComponent("path-out.fig"); defer { for x in [u, w] { try? fm.removeItem(at: x) } }     // the second is a file to try by hand
  try Blank.write(to: u); do { let g = try Engine(u), s = g.scene, page = try s.page(0); defer { g.stop() }; s.shown = page; var f: Node!, n: Node!, m = TextModel(); m.base.family = "Inter"; m.base.style = "Bold"; m.base.size = 24; m.autoSize = 1; m.replace(0..<0, with: "OXOXOXOX", style: 0)
    _ = try s.recorded { f = try s.create("FRAME", name: "Home", in: page, frame: CGRect(x: 0, y: 0, width: 400, height: 300)); n = try s.createText(m, in: f, at: CGPoint(x: 100, y: 50)); _ = try s.create("ROUNDED_RECTANGLE", name: "Box", in: page, frame: CGRect(x: 600, y: 0, width: 80, height: 80)) }
    try s.onPathForTests(n, radius: 80); try s.export(from: g.archive, to: v) }
  let g = try Engine(v), s = g.scene, page = try s.page(0); defer { g.stop() }; s.shown = page; func home() -> Node { page.children.first { $0.p.name == "Home" }! }; func text() -> Node? { func go(_ k: Node) -> Node? { k.p.type == "TEXT_PATH" ? k : k.children.lazy.compactMap(go).first }; return go(page) }
  guard let first = text() else { print("FAIL no such layer"); return false }; let was = s.pathWordsForTests(first), whole = s.recordForTests(first)

  // Drawn as stored: every X has ink where its lines cross, every O none in its middle, wherever they stand on the circle. The turn is taken as it would be in any drawing here, in radians and clockwise; no file with a turned letter was at hand to compare it with.
  let gl = first.p.glyphs ?? []; check("letters with a place and a turn", gl.count == 8 && Set(gl.map { ($0.rotation * 100).rounded() }).count == 8, "\(gl.map(\.rotation))")
  func inked(_ e: Engine, _ top: Node, _ l: [CGPoint]) -> [Bool] {
    let b = CGRect(x: -20, y: -20, width: 460, height: 360), done = DispatchSemaphore(value: 0); nonisolated(unsafe) var out: CGImage?; e.tile(top, b, scale: 2, live: { true }) { t in if case .final(let i) = t { out = i; done.signal() } }; _ = done.wait(timeout: .now() + 20); guard let i = out else { return [] }; var d = [UInt8](repeating: 0, count: 920 * 720 * 4)
    d.withUnsafeMutableBytes { q in CGContext(data: q.baseAddress, width: 920, height: 720, bitsPerComponent: 8, bytesPerRow: 3680, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: 920, height: 720)) }; return l.map { p in let k = (Int((p.y + 20) * 2) * 920 + Int((p.x + 20) * 2)) * 4; return d[k] < 90 } }
  /// The middle of a letter, `up` from its foot, at its place on the page.
  func middles(_ n: Node) -> [CGPoint] { (n.p.glyphs ?? []).map { g in let half = (g.char % 2 == 0 ? 0.385 : 0.355) * g.size, up = 0.364 * g.size, c = cos(g.rotation), s = sin(g.rotation); return CGPoint(x: g.position.x + half * c + up * s, y: g.position.y + half * s - up * c).applying(n.toPage) } }
  let drawn = inked(g, page, middles(first)); check("they are drawn there, turned", drawn == [false, true, false, true, false, true, false, true], "\(drawn)")
  // A press on a letter picks it, also outside the box of the line, and next to the letters it doesn't.
  let hit = gl.map { g -> Bool in let a = g.rotation, x = g.position.x + 8 * cos(a) + 8 * sin(a), y = g.position.y + 8 * sin(a) - 8 * cos(a); return first.takes(CGPoint(x: x, y: y), near: 5) }
  check("every letter can be clicked", !hit.contains(false), "\(hit)"); check("not beside them", !first.takes(CGPoint(x: 80, y: -30), near: 5) && !first.takes(CGPoint(x: 185, y: 185), near: 5))
  // Untouched, it goes back as it came
  try s.export(from: g.archive, to: w); do { let e = try Engine(w), p = try e.scene.page(0); defer { e.stop() }; let k = p.children.first { $0.p.name == "Home" }!.children[0]; check("byte for byte", e.scene.recordForTests(k) == whole) }

  // What every change does to it
  enum Outcome { case kept, refused, other }
  @discardableResult func tried(_ name: String, _ want: Outcome, _ f: (Node) throws -> Step, _ see: (Node?) -> Bool = { _ in true }) -> Bool {
    func all(_ k: Node) -> [Data] { [s.recordForTests(k)] + (k.p.type == "INSTANCE" ? [] : k.children.flatMap(all)) }; func places(_ k: Node) -> [String] { ["\(k.p.type ?? "") \(k.p.transform ?? .identity) \(k.p.size ?? .zero) \(k.p.glyphs?.count ?? 0)"] + k.children.flatMap(places) }
    let n = text()!, before = all(page), stood = places(page); var got = "", good = false
    do { let st = try f(n), after = text(), kept = after.map(s.pathWordsForTests) == was; got = after == nil ? "is gone" : kept ? "is kept" : "is changed"; good = (want == .kept && kept || want == .other && !kept) && see(after); _ = s.revert(st, g.archive) } catch { got = (error as? Refusal).map { "is refused: " + $0.message } ?? "ERROR \(error)"; good = want == .refused && error is Refusal }
    check(name, good, got); check(name + ": the page as before", all(page) == before && places(page) == stood); return good }
  func change(_ name: String, _ want: Outcome = .kept, _ e: Edit...) { tried(name, want, { try s.change([($0, e)]) }) }
  change("moved", .kept, .move(CGPoint(x: 10, y: 10))); change("turned", .kept, .transform(CGAffineTransform(rotationAngle: 0.3))); change("renamed", .kept, .rename("Other")); change("paler", .kept, .opacity(0.5)); change("another color", .kept, .paint(.fills, .color(0, [1, 0, 0]))); change("a stroke", .kept, .paint(.strokes, .add), .strokeWeight(2)); change("a dash", .kept, .look(.dash([3, 3]))); change("a shadow", .kept, .effect(.add(1))); change("a width profile", .kept, .paint(.strokes, .add), .shape(.rough(.widths(Rough.shapes[1].stops))))
  change("resized", .refused, .resize(CGSize(width: 200, height: 90)))
  tried("larger letters", .refused, { try s.changeTexts([$0]) { _ in .size(40) } }); tried("another font", .refused, { try s.changeTexts([$0]) { _ in .font("Inter", "Regular") } }); tried("other words", .refused, { n in var m = try s.textModel(n); m.replace(0..<2, with: "Hi", style: 0); return try s.changeText(n) { try $0.write(n, m) } })
  tried("cut", .refused, { try s.cut($0, from: CGPoint(x: 180, y: 0), to: CGPoint(x: 180, y: 400))?.step ?? Step() }); tried("erased", .refused, { try s.erase([$0], along: [CGPoint(x: 100, y: 130), CGPoint(x: 300, y: 130)], Eraser())?.0 ?? Step() }); tried("split", .refused, { try s.split([$0]).0 }); tried("points moved", .refused, { n in try s.setPoints(n, Settled(try s.points(of: n))).0 }); tried("width points", .refused, { try s.setWidths([($0, [.init(at: 0.5, up: 1, down: 1)])]).step }); tried("simplified", .refused, { try s.remake($0, .simplify(0.5)).0 }); tried("a brush of it", .refused, { try s.makeBrush($0, scatters: false).0 })
  tried("grouped", .kept, { try s.group([$0], frame: false).0 }); tried("duplicated", .kept, { try s.duplicate([$0], by: CGPoint(x: 20, y: 0)).0 }); tried("auto layout around it", .kept, { try s.autoLayout([$0]).0 }); tried("made a component", .kept, { try s.makeComponent([$0]).0 }); tried("combined with a box", .kept, { n in try s.combine([n, page.children.first { $0.p.name == "Box" }!], .union).0 })
  // In a group after a box, so that the box is changed already when the text says no
  do { var q: Node!; let st = try s.recorded { let b = try s.create("ROUNDED_RECTANGLE", name: "First", in: home(), frame: CGRect(x: 20, y: 20, width: 40, height: 40)); _ = try s.group([b, text()!], frame: false); q = text()!.parent! }; check("a group of two", q.isGroup && q.children.count == 2); tried("resized with its group", .refused, { _ in try s.change([(q, [.resize(CGSize(width: 300, height: 300))])]) }); _ = s.revert(st, g.archive) }
  _ = try s.namedAfterItself(text()!, true); tried("a name of its own", .kept, { try s.change([($0, [.rename("Ring")])]) }) { k in k.map { (try? s.namedAfterItself($0)) == false && $0.p.name == "Ring" } ?? false }
  tried("a name of its own, from the list", .kept, { try s.rename([($0, "Ring")]) }) { k in k.map { (try? s.namedAfterItself($0)) == false && $0.p.name == "Ring" } ?? false }
  tried("other words everywhere", .kept, { _ in let q = FileSearch(s); q.prepare(); var l: [Place] = []; let what = Swap.text("OXO", with: "ABC", matchCase: false, wholeWord: false); SwapFinder(s, q).find(what, only: nil, in: g, live: { true }) { l += $0 }; return l.isEmpty ? Step() : try s.swap(l, what).step })
  // A box behind it shows only through the letters.
  tried("as a mask", .kept, { n in try s.recorded { let b = try s.create("ROUNDED_RECTANGLE", name: "Dark", in: home(), frame: CGRect(x: 0, y: 0, width: 400, height: 300)); _ = try s.change([(b, [.fill([0, 0, 0, 1])])]); _ = try s.useAsMask([n, b]) } }) { k in guard let k else { return false }; let l = inked(g, page, middles(k)); return l == drawn }
  // Its frame changes size: it moves with that, and stays as large as it is.
  for (i, how) in ["left", "center", "right", "stretched", "scaled"].enumerated() { tried("held \(how), the frame twice as wide", .kept, { n in try s.recorded { _ = try s.change([(n, [.flow(.hold(across: i, down: i))])]); _ = try s.change([(home(), [.resize(CGSize(width: 800, height: 600))])]) } }) }
  tried("filling an auto layout", .refused, { n in try s.recorded { _ = try s.autoLayout([n]); _ = try s.change([(n, [.flow(.size(0, .fill))])]) } })
  // Made larger as a whole, with its letters and its line
  tried("scaled", .other, { try s.scale([$0], by: 2, about: .zero).0 }) { k in guard let k else { return false }; let l = k.p.glyphs ?? []; return l.count == 8 && Swift.zip(l, gl).allSatisfy { abs($0.position.x - 2 * $1.position.x) < 0.01 && abs($0.size - 2 * $1.size) < 0.01 && $0.rotation == $1.rotation } && abs((k.p.fontSize ?? 0) - 48) < 0.01 && s.pathWordsForTests(k)[4] == was[4] }
  // Large letters reach far out of the box of the line. They are drawn there too when only that part of the page is asked for.
  do { let st = try s.scale([home()], by: 4, about: .zero).0, k = text()!, f = k.pageFrame, b = CGRect(x: f.minX, y: f.minY - 60, width: f.width, height: 20), done = DispatchSemaphore(value: 0); nonisolated(unsafe) var out: CGImage?; g.tile(page, b.integral, scale: 1, live: { true }) { t in if case .final(let i) = t { out = i; done.signal() } }; _ = done.wait(timeout: .now() + 20)
    var d = [UInt8](repeating: 255, count: 640 * 20 * 4); if let i = out { d.withUnsafeMutableBytes { q in CGContext(data: q.baseAddress, width: 640, height: 20, bitsPerComponent: 8, bytesPerRow: 2560, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: 640, height: 20)) } }; let dark = stride(from: 0, to: d.count, by: 4).filter { d[$0] < 90 }.count; check("letters far outside the box", dark > 100, "\(dark) dark pixels in \(b)"); _ = s.revert(st, g.archive) }
  // Turned into shapes on purpose, it looks the same
  tried("flattened", .other, { try s.flatten([$0]).0 }) { _ in let q = home().children[0]; return q.p.type == "VECTOR" && inked(g, page, middles(first)) == drawn }
  tried("outlined", .other, { try s.outlineStroke([$0]).0 }) { _ in let q = home().children[0]; return q.isGroup && q.children.count == 8 && inked(g, page, middles(first)) == drawn }
  // Copied to another file
  do { try Blank.write(to: w); let e = try Engine(w), o = e.scene, q = try o.page(0); defer { e.stop() }; o.shown = q; let c = try s.parcel(s.copied([home()]), g.archive), l = try o.paste(c, into: q, above: nil, e.archive) { $0 }.1; let k = l[0].children[0]; check("in another file", k.p.type == "TEXT_PATH" && inked(e, q, middles(k)) == drawn, "\(k.p.type ?? "") \(inked(e, q, middles(k)))") }
  try inParts(dir, check)
  print(ok, "passed,", bad, "failed"); return bad == 0
}

/// In components, and with a shared text style: what reaches the text from somewhere else.
private func inParts(_ dir: URL, _ tell: (String, Bool, @autoclosure () -> String) -> Void) throws {
  let u = dir.appendingPathComponent("parts.fig"), v = dir.appendingPathComponent("parts-two.fig"); defer { for x in [u, v] { try? FileManager.default.removeItem(at: x) } }
  func check(_ w: String, _ b: Bool, _ m: String = "") { tell(w, b, m) }
  func label(_ n: Node) -> Node? { n.isWords ? n : n.children.lazy.compactMap(label).first }
  try Blank.write(to: u); do { let g = try Engine(u), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p
    func words(_ t: String, _ y: CGFloat) throws -> Node { var m = TextModel(); m.base.family = "Inter"; m.base.style = "Bold"; m.base.size = 24; m.autoSize = 1; m.replace(0..<0, with: t, style: 0); return try s.createText(m, in: p, at: CGPoint(x: 0, y: y)) }
    let t = try words("OXOXOXOX", 0), other = try words("Plain", 900); let body = try s.newStyle("Body", from: other, .text).1; _ = try s.wear([t], .text, body); _ = try s.newStyle("Other", from: words("Third", 1000), .text)
    let f = try s.autoLayout([t]).1, main = try s.makeComponent([f]).1; _ = try s.change([(main, [.rename("Ring")])]); let id = try s.makeProperty(t, .text, name: "Label").1
    let one = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 400, y: 0)).1, two = try s.placeCopy(of: main.index, in: p, at: CGPoint(x: 800, y: 0)).1; _ = try s.setProperty(two, id, .text("XOX")); check("a copy with words of its own", label(two)?.p.text == "XOX" && label(one)?.p.text == "OXOXOXOX"); let big = try s.addVariant(main).1; try s.onPathForTests(t, radius: 80); try s.onPathForTests(label(big)!, radius: 80); try s.export(from: g.archive, to: v) }
  let g = try Engine(v), s = g.scene, p = try s.page(0); defer { g.stop() }; s.shown = p; let kinds = p.children.first { s.isVariantSet($0) }!.children, main = kinds[0], big = kinds[1], all = p.children.filter { $0.p.type == "INSTANCE" }, one = all.first { label($0)?.p.text == "OXOXOXOX" }!, two = all.first { label($0)?.p.text == "XOX" }!, t = label(main)!, other = p.children.first { $0.p.text == "Plain" }!
  check("on a path in the component and in its copies", [main, one, two].allSatisfy { label($0)?.p.type == "TEXT_PATH" }); let id = s.properties(one).first!.id
  func records() -> [Data] { [main, t, one, two].map(s.recordForTests) }; let was = records(), turns = [main, one, two].map { (label($0)?.p.glyphs ?? []).map(\.rotation) }
  func refused(_ w: String, _ f: () throws -> Step) { do { let st = try f(); check(w, false, "went through"); _ = s.revert(st, g.archive) } catch { check(w, error is Refusal, "\(error)") }; check(w + ": nothing changed", records() == was && [main, one, two].map { (label($0)?.p.glyphs ?? []).map(\.rotation) } == turns) }
  refused("other words in a copy") { try s.setProperty(one, id, .text("Hi")) }; refused("other words for all copies") { try s.setStandard(main, s.mainProperties(main).first!.id, .text("Hi")) }
  let own = s.differences(two); check("the copy says what differs", !own.isEmpty); refused("the words of the component back") { try s.reset(two, own) }
  // The font of a shared style: other texts follow it, this one keeps the letters it has, and the record says the same as they do.
  let l = s.sharedStyles(.text), body = l.first { $0.name == "Body" }!, rest = l.first { $0.name == "Other" }!; check("wears the style", !s.pathWordsForTests(t)[6].isEmpty)
  let st = try s.change(body, .text(.size(40))); s.finishStyles(); check("other texts follow the style", other.p.fontSize == 40, "\(other.p.fontSize ?? 0)"); check("this one stays as it was drawn", s.recordForTests(t) == was[1] && t.p.fontSize == 24); _ = s.revert(st, g.archive); s.finishStyles()
  let (sw, n) = try s.replaceStyle(body, with: rest); s.finishStyles(); check("another style in its place", n > 0 && s.recordForTests(t) == was[1], "\(n)"); _ = s.revert(sw, g.archive)
  _ = try s.change([(other, [.rename("Free")])]); _ = try s.leave([other], .text); do { _ = try s.replaceStyle(body, with: rest); check("only such texts use it", false) } catch { check("only such texts use it", (error as? Refusal)?.message.hasPrefix("Only text on a path") == true, "\(error)") }
  // Another variant, with letters of its own on the line. A copy with other words can't take them along.
  refused("another variant for a copy with its own words") { try s.swap(two, to: big.index) }
  do { let st = try s.swap(one, to: big.index); check("another variant", s.component(of: one) == big.index && label(one)?.p.type == "TEXT_PATH" && label(one)?.p.glyphs?.count == 8); _ = s.revert(st, g.archive); check("and back", records() == was) }
  // From the clipboard, where Figma leaves the letters out
  let parcel = try s.parcel(s.copied([main.parent!, one, two]), g.archive); check("pasted with its letters", try FigmaClip(FigmaClip.html(parcel)).bare == 0); let bare = try FigmaClip.html(parcel, bare: true), clip = try FigmaClip(bare); try bare.write(to: dir.appendingPathComponent("path-clip.html")); check("pasted without them: the one in the component, and the copy with its own words", clip.bare == 2, "\(clip.bare)")
  do { var made: [Node] = []; let put = try s.recorded { made = try s.paste(clip.parcel, into: p, above: nil, g.archive) { $0 }.1 }; check("the copy still says its own words", made.map { label($0)?.p.text ?? "none" }.sorted() == ["OXOXOXOX", "OXOXOXOX", "XOX"], "\(made.map { label($0)?.p.text ?? "none" })"); _ = s.revert(put, g.archive) }
 ; check("other texts have theirs", try FigmaClip(FigmaClip.html(s.parcel(s.copied([other]), g.archive), bare: true)).bare == 0)
}
