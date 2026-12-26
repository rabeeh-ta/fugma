import Foundation
import CoreGraphics
import ImageIO
import FigCodec

/// figtool folder profiletest : what the numbers of colors mean. The profile a file names and the pictures drawn in it, giving it another one with the same numbers or the same look, undo, saving, new files, and the profile of exported files.
func profileTest(_ dir: URL) throws -> Bool {
  let x = try PaintLab(dir, "profile"), s = x.s, g = x.g, black: [CGFloat] = [0, 0, 0, 1]
  func close(_ a: [CGFloat]?, _ b: [CGFloat], _ by: CGFloat = 0.003) -> Bool { a.map { $0.count >= 3 && Swift.zip($0.prefix(3), b.prefix(3)).allSatisfy { abs($0 - $1) <= by } } ?? false }
  func bytes(_ c: [CGFloat]) -> [Int] { c.prefix(3).map { Int(($0 * 255).rounded()) } }
  func alike(_ a: [Int], _ b: [Int], _ by: Int = 2) -> Bool { Swift.zip(a, b).allSatisfy { abs($0 - $1) <= by } }
  /// The same color by the Mac's own way of turning colors, to check ours against.
  func mac(_ c: [CGFloat], _ a: ColorProfile, _ b: ColorProfile) -> [CGFloat] { CGColor(colorSpace: a.space, components: Array(c.prefix(3)) + [1])!.converted(to: b.space, intent: .relativeColorimetric, options: nil)!.components!.map { min(max($0, 0), 1) } }

  // MARK: Numbers
  let pink: [CGFloat] = [1, 11.0 / 255, 113.0 / 255, 1], shown = ColorProfile.p3.turned(pink, into: .srgb); x.check("the example in Figma's help: #FF0B71 in Display P3 is #FF0070 in sRGB", ColourCode.hex(shown) == "FF0070", ColourCode.hex(shown))
  for c in [[0.8, 0.4, 0.3], [0.2, 0.5, 0.9], [0.1, 0.7, 0.4], [0.05, 0.02, 0.6]] as [[CGFloat]] { let p = ColorProfile.srgb.turned(c + [0.5], into: .p3); x.check("sRGB to P3 as the Mac does it", close(p, mac(c, .srgb, .p3)), "\(p) \(mac(c, .srgb, .p3))"); x.check("opacity stays", p.count == 4 && p[3] == 0.5)
    x.check("and back", close(ColorProfile.p3.turned(p, into: .srgb), c, 0.0005)); x.check("nothing to turn", ColorProfile.p3.turned(c, into: .p3) == c) }
  for v in [0, 0.25, 0.5, 0.93, 1] as [CGFloat] { x.check("grays stay exactly", ColorProfile.srgb.turned([v, v, v, 1], into: .p3) == [v, v, v, 1] && ColorProfile.p3.turned([v, v, v, 1], into: .srgb) == [v, v, v, 1]) }
  x.check("held within sRGB", ColorProfile.p3.turned([0, 1, 0, 1], into: .srgb).allSatisfy { (0...1).contains($0) })
  func code(_ t: String, _ p: ColorProfile) -> [CGFloat] { ColourCode.parse(t, in: p)?.rgb ?? [-1, -1, -1] }
  x.check("display-p3 keeps its numbers in a P3 file", close(code("color(display-p3 1 0.2 0.1)", .p3), [1, 0.2, 0.1], 1e-6)); x.check("srgb is turned there", close(code("color(srgb 0.8 0.4 0.3)", .p3), mac([0.8, 0.4, 0.3], .srgb, .p3)))
  x.check("oklch too", close(code("oklch(0.6 0.1 30)", .p3), mac(code("oklch(0.6 0.1 30)", .srgb), .srgb, .p3))); x.check("a green that only P3 has", code("oklch(0.7 0.23 145)", .srgb)[0] == 0 && close(code("oklch(0.7 0.23 145)", .p3), [0.318, 0.743, 0.272], 0.002), "\(code("oklch(0.7 0.23 145)", .p3))")
  for t in ["#CC6640", "rgb(204, 102, 64)", "hsl(16, 58%, 53%)", "tomato"] { x.check(t + " is the same number in both", code(t, .p3) == code(t, .srgb)) }

  // MARK: What the file says
  x.check("a new design says sRGB", s.ownProfile == .srgb && s.profile == .srgb && s.canHaveProfile)
  let warm: [CGFloat] = [0.8, 0.4, 0.3, 1], cool: [CGFloat] = [0.2, 0.5, 0.9, 1], leaf: [CGFloat] = [0.1, 0.7, 0.4, 1]
  let a = try x.box(CGRect(x: 0, y: 0, width: 40, height: 40), warm, [.opacity(0.5)]), solid = try x.box(CGRect(x: 60, y: 0, width: 40, height: 40), warm)
  let fade = try x.box(CGRect(x: 120, y: 0, width: 40, height: 40), warm); try x.set(fade, .paint(.fills, .kind(0, 1))); try x.set(fade, .paint(.fills, .stops(0, [(warm, 0), ([0.2, 0.5, 0.9, 0.4], 1)])))
  let gray = try x.box(CGRect(x: 180, y: 0, width: 40, height: 40), [0.5, 0.5, 0.5]), cast = try x.box(CGRect(x: 240, y: 0, width: 40, height: 40), [1, 1, 1], [.effect(.add(1)), .effect(.radius(0, 12)), .effect(.color(0, Array(warm.prefix(3))))])
  let line = try x.box(CGRect(x: 300, y: 0, width: 40, height: 40), [1, 1, 1], [.paint(.strokes, .add), .paint(.strokes, .color(0, cool)), .strokeWeight(6)])
  let styled = try x.box(CGRect(x: 360, y: 0, width: 40, height: 40), warm); let style = try s.newStyle("Warm", from: styled, .fill).1
  let set = try s.modes.addSet("Theme", modes: ["Light"]).1, ink = try s.modes.add([.init("ink", .color, [.color(warm)])], to: set).1[0], bound = try x.box(CGRect(x: 420, y: 0, width: 40, height: 40), black); try x.set(bound, .paint(.fills, .follow(0, ink))); x.check("follows the variable", close(bound.p.fills?.first?.color, warm))
  var m = TextModel(); m.base.size = 40; m.autoSize = 1; m.replace(0..<0, with: "MMMM", style: 0); var text: Node!; _ = try s.recorded { text = try s.createText(m, in: x.page, at: CGPoint(x: 0, y: 60)) }; try x.set(text, .fill(Array(cool.prefix(3)))); _ = try s.changeText(text) { k in var m = try k.textModel(text); try k.restyle(&m, 2..<4, .color(leaf)); try k.write(text, m) }
  let part = try x.box(CGRect(x: 0, y: 140, width: 40, height: 40), warm), main = try s.makeComponent([part]).1, copy = try s.placeCopy(of: main.index, in: x.page, at: CGPoint(x: 60, y: 140)).1; let plainCopy = try s.placeCopy(of: main.index, in: x.page, at: CGPoint(x: 120, y: 140)).1
  let inside = copy.children.first ?? copy; try x.set(inside, .fill(Array(leaf.prefix(3)))); x.check("a copy with a color of its own", close(inside.p.fills?.first?.color, leaf) && close((plainCopy.children.first ?? plainCopy).p.fills?.first?.color, warm))
  // A vector with two parts, one of them with a fill of its own.
  var halves = Shape(), vec: Node!; for q in [(0, 0), (20, 0), (40, 0), (40, 40), (20, 40), (0, 40)] as [(Float, Float)] { halves.net.points.append(.init(at: SIMD2(q.0, q.1))) }; for (i, j) in [(0, 1), (1, 2), (2, 3), (3, 4), (4, 5), (5, 0), (1, 4)] { halves.net.connect(i, j) }
  _ = try s.recorded { vec = try s.create(Settled(halves), in: x.page, filled: true) }; try x.set(vec, .move(CGPoint(x: 200, y: 140))); try x.set(vec, .fill(warm)); if let r = try s.fill(vec, at: CGPoint(x: 10, y: 20), try s.looseFill(color: cool)) { vec = r.1 }
  x.check("a part with a color of its own", vec.p.allFills.count == 2 && close(vec.p.allFills.last?.color, cool), "\(vec.p.allFills.map(\.color))")

  let paper: [CGFloat] = [0.95, 0.88, 0.75, 1]; _ = try s.recorded { try s.setPageColor(x.page, paper) }
  let all = CGRect(x: -10, y: -10, width: 480, height: 200)
  func picture(_ e: Engine? = nil, _ p: Node? = nil) -> CGImage? { let done = DispatchSemaphore(value: 0); nonisolated(unsafe) var im: CGImage?; (e ?? g).tile(p ?? x.page, all, scale: 1, live: { true }) { t in if case .draft = t { return }; if case .final(let i) = t { im = i }; done.signal() }; _ = done.wait(timeout: .now() + 60); return im }
  /// The picture with its colors in sRGB, whatever it was drawn in.
  func seen(_ im: CGImage?) -> PaintLab.Shot { guard let im, let c = CGContext(data: nil, width: im.width, height: im.height, bitsPerComponent: 8, bytesPerRow: im.width * 4, space: ColorProfile.srgb.space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return .init(w: 1, h: 1, d: [0, 0, 0, 0]) }; c.draw(im, in: CGRect(x: 0, y: 0, width: im.width, height: im.height)); return PaintLab.plain(c.makeImage()!) }
  /// Where two pictures differ, and how much, in units of the page.
  func spot(_ a: PaintLab.Shot, _ b: PaintLab.Shot) -> String { guard a.d.count == b.d.count else { return "other sizes" }; var r = CGRect.null, k = 0; for y in 0..<a.h { for x in 0..<a.w where a.at(x, y) != b.at(x, y) { r = r.union(CGRect(x: x - 10, y: y - 10, width: 1, height: 1)); k += 1 } }; return "\(k) pixels in \(r), up to \(PaintLab.apart(a, b))" }
  func words(_ n: Node) -> [CGFloat]? { (try? s.textModel(n)).map { $0.color($0.style(at: 3)) } }
  func tones() -> String { [a, solid, fade, gray, cast, line, styled, bound, text, inside, plainCopy.children.first ?? plainCopy, vec].map { n in let q = n.p.allFills + (n.p.strokes ?? []); return q.flatMap { $0.type == 0 ? [$0.color] : $0.stops.map(\.0) }.map { ColourCode.hex($0) }.joined(separator: " ") + ((n.p.effects ?? []).map { " " + ColourCode.hex($0.color) }.joined()) }.joined(separator: ", ") + (words(text).map { " / " + ColourCode.hex($0) } ?? "") }
  let first = picture(), one = PaintLab.plain(first!), before = tones(), edits = s.doc.edits; x.check("drawn in sRGB", ColorProfile.of(first?.colorSpace) == .srgb && one.at(90, 30) == bytes(warm), "\(one.at(90, 30))")

  // One painter for all of it, as in the app: what it keeps from before must not have the old profile.
  let hand = Painter(s, g.archive); func byHand() -> [Int] { g.sync { hand.render(x.page, all, scale: 1).map { PaintLab.plain($0).at(30, 30) } ?? [] } }; let veiled = byHand()

  // MARK: The same numbers in another profile
  func change(_ p: ColorProfile, _ keeps: Bool) throws -> (Step, ProfileChange) { let w = try ProfileChange(s, to: p, keepsLook: keeps); try w.run(); return (try s.apply(w), w) }
  let (st, w) = try change(.p3, false), two = picture(), second = PaintLab.plain(two!); x.check("the file says Display P3", s.ownProfile == .p3 && s.profile == .p3); x.check("nothing else was written", w.colors == 0 && w.records == 0 && s.doc.edits.filter { edits[$0.key] != $0.value }.count == 1)
  x.check("drawn in P3", ColorProfile.of(two?.colorSpace) == .p3); x.check("with the same numbers", PaintLab.apart(one, second) == 0, spot(one, second)); x.check("so it looks different", !alike(seen(two).at(90, 30), bytes(warm), 6), "\(seen(two).at(90, 30))"); x.check("the layers are as they were", tones() == before); x.check("a see-through color has the same numbers from a painter that drew before", !veiled.isEmpty && byHand() == veiled, "\(byHand()) was \(veiled)")
  x.refused("the same again") { _ = try ProfileChange(s, to: .p3, keepsLook: true) }
  try x.again { e, p in x.check("saved and opened: Display P3", e.scene.ownProfile == .p3); let q = PaintLab.plain(picture(e, p)!); x.check("the same picture", PaintLab.apart(q, second) == 0, spot(q, second)) }
  let back = s.revert(st, g.archive); x.check("one undo", s.ownProfile == .srgb && ColorProfile.of(picture()?.colorSpace) == .srgb && s.doc.edits == edits); let again = s.revert(back, g.archive); x.check("done again", s.ownProfile == .p3); _ = s.revert(again, g.archive); x.check("sRGB again", s.ownProfile == .srgb && tones() == before)

  // MARK: The same look in another profile
  Relook.all(s, x.page); let (cv, cw) = try change(.p3, true); Relook.all(s, x.page); let three = picture(), look = seen(three); x.check("written in the numbers of P3", close(solid.p.fills?.first?.color, mac(warm, .srgb, .p3)), "\(solid.p.fills?.first?.color ?? [])"); x.check("how many", cw.colors >= 9 && cw.records >= 8, "\(cw.colors) in \(cw.records)")
  x.check("each end of a gradient", close(fade.p.fills?.first?.stops.first?.0, mac(warm, .srgb, .p3)) && close(fade.p.fills?.first?.stops.last?.0, mac(cool, .srgb, .p3)) && abs((fade.p.fills?.first?.stops.last?.0[3] ?? 0) - 0.4) < 1e-4, "\(fade.p.fills?.first?.stops ?? [])"); x.check("a shadow", close(cast.p.effects?.first?.color, mac(warm, .srgb, .p3))); x.check("a stroke", close(line.p.strokes?.first?.color, mac(cool, .srgb, .p3)))
  x.check("a part of a text", close(words(text), mac(leaf, .srgb, .p3)) && close(text.p.fills?.first?.color, mac(cool, .srgb, .p3)), "\(words(text) ?? [])"); x.check("a component and what a copy changes", close(main.children.first?.p.fills?.first?.color ?? main.p.fills?.first?.color, mac(warm, .srgb, .p3)) && close(inside.p.fills?.first?.color, mac(leaf, .srgb, .p3)), "\(inside.p.fills?.first?.color ?? [])"); x.check("grays keep their numbers", gray.p.fills?.first?.color == [0.5, 0.5, 0.5, 1])
  x.check("styles and variables stay as they are", close(s.sharedStyles(.fill).first { $0.id == style.id }?.paints.first?.color, warm, 1e-4) && close(styled.p.fills?.first?.color, warm, 1e-4) && close(bound.p.fills?.first?.color, warm, 1e-4), "\(styled.p.fills?.first?.color ?? []) \(bound.p.fills?.first?.color ?? [])")
  func same(_ n: Node, _ at: CGPoint = CGPoint(x: 20, y: 20)) -> Bool { let f = n.pageFrame, i = Int(f.minX + at.x + 10), j = Int(f.minY + at.y + 10); return alike(look.at(i, j), one.at(i, j)) }
  func tell(_ n: Node, _ at: CGPoint = CGPoint(x: 20, y: 20)) -> String { let f = n.pageFrame, i = Int(f.minX + at.x + 10), j = Int(f.minY + at.y + 10); return "\(look.at(i, j)) was \(one.at(i, j))" }
  for (w, n) in [("solid", solid), ("gray", gray), ("with a shadow", cast), ("a component", main), ("a copy that differs", copy), ("a copy", plainCopy)] { x.check("\(w) looks the same", same(n), tell(n)) }
  x.check("the part of a vector has new numbers", close(vec.p.allFills.last?.color, mac(cool, .srgb, .p3)) && close(vec.p.allFills.first?.color, mac(warm, .srgb, .p3)), "\(vec.p.allFills.map(\.color))")
  for (w, n, at) in [("a part of a vector", vec!, CGPoint(x: 10, y: 20)), ("its other part", vec!, CGPoint(x: 30, y: 20)), ("the start of a gradient", fade, CGPoint(x: 20, y: 1)), ("a stroke", line, CGPoint(x: 1, y: 20))] { x.check("\(w) looks the same", same(n, at), tell(n, at)) }
  x.check("the page has its color in the new numbers and looks the same", close(x.page.p.background, mac(paper, .srgb, .p3)) && alike(look.at(3, 3), one.at(3, 3)), "\(x.page.p.background ?? []) \(look.at(3, 3)) \(one.at(3, 3))")
  // What is see-through is laid over the page in the numbers of the file, which in P3 comes out a few units from sRGB.
  func over(_ c: [CGFloat], _ o: CGFloat) -> [Int] { let t = mac(c, .srgb, .p3), u = mac(paper, .srgb, .p3); return bytes(mac((0..<3).map { t[$0] * o + u[$0] * (1 - o) }, .p3, .srgb)) }
  x.check("half see-through, mixed in P3", alike(look.at(30, 30), over(warm, 0.5)) && alike(look.at(30, 30), one.at(30, 30), 6), "\(look.at(30, 30)) not \(over(warm, 0.5)), was \(one.at(30, 30))"); x.check("the end of a gradient that fades, mixed in P3", alike(look.at(150, 49), over(cool, 0.4), 4) && alike(look.at(150, 49), one.at(150, 49), 8), "\(look.at(150, 49)) not \(over(cool, 0.4)), was \(one.at(150, 49))")
  x.check("between them a gradient mixes in the numbers of the file, so it differs a little", alike(look.at(150, 30), one.at(150, 30), 8), tell(fade)); x.check("the styled layer looks different", !same(styled) && !same(bound))
  let after = tones(); try x.again { e, p in x.check("saved and opened: the same picture", e.scene.ownProfile == .p3 && PaintLab.apart(PaintLab.plain(picture(e, p)!), PaintLab.plain(three!)) == 0) }
  let undone = s.revert(cv, g.archive); Relook.all(s, x.page); x.check("one undo brings the numbers back", tones() == before && s.ownProfile == .srgb, tones()); let same1 = PaintLab.plain(picture()!); x.check("and the picture", PaintLab.apart(same1, one) == 0, spot(same1, one)); _ = s.revert(undone, g.archive); Relook.all(s, x.page); x.check("done again", tones() == after && s.ownProfile == .p3)

  // MARK: A GIF in such a file
  let film: Node = try x.box(CGRect(x: 0, y: 300, width: 40, height: 40), [1, 1, 1]), reel: [[CGFloat]] = [[0.8, 0.2, 0.2], [0.2, 0.7, 0.3]]; _ = try s.checkGif(film, .fills, 0, makeGif(reel, [0.1, 0.1], CGSize(width: 40, height: 40), rounds: 0), g.archive)
  for k in 0..<2 { _ = g.sync { g.show(film) { _ in k } }; let c = x.shot(CGRect(x: 0, y: 300, width: 40, height: 40)).at(20, 20), want = bytes(mac(reel[k], .srgb, .p3)); x.check("picture \(k + 1) of a GIF in the numbers of P3", alike(c, want), "\(c) not \(want)") }

  // MARK: Exported files
  func file(_ n: Node, _ f: ExportSpec.Format, _ p: ExportSpec.Profile) throws -> Data { var e = ExportSpec(f); e.profile = p; return try g.sync { try Painter(s, g.archive).export(n, e).data } }
  func image(_ d: Data) -> CGImage? { CGImageSourceCreateWithData(d as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) } }
  let was = mac(warm, .srgb, .p3)
  for f in [ExportSpec.Format.png, .jpg] { let by = f == .jpg ? 4 : 1; for (p, want, k) in [(.design, ColorProfile.p3, bytes(was)), (.p3, .p3, bytes(was)), (.srgb, .srgb, bytes(warm))] as [(ExportSpec.Profile, ColorProfile, [Int])] { let im = image(try file(solid, f, p)); x.check("\(f.rawValue) \(p)", im != nil && ColorProfile.of(im!.colorSpace) == want && alike(PaintLab.plain(im!).at(20, 20), k, by), "\(String(describing: im?.colorSpace?.name)) \(im.map { PaintLab.plain($0).at(20, 20) } ?? []) not \(k)") } }
  let svg = String(decoding: try file(solid, .svg, .design), as: UTF8.self), narrow = String(decoding: try file(solid, .svg, .srgb), as: UTF8.self); x.check("SVG in P3 has both colors", svg.contains("color(display-p3") && svg.uppercased().contains("#" + ColourCode.hex(warm)), String(svg.prefix(400))); x.check("SVG in sRGB has one", !narrow.contains("display-p3") && narrow.uppercased().contains("#" + ColourCode.hex(warm)), String(narrow.prefix(300)))
  // Shadows go into an SVG as pictures.
  func shadows(_ p: ExportSpec.Profile) throws -> [CGImage] { String(decoding: try file(cast, .svg, p), as: UTF8.self).components(separatedBy: "data:image/png;base64,").dropFirst().compactMap { Data(base64Encoded: String($0.prefix { $0 != "\"" })).flatMap(image) } }
  let wideOnes = try shadows(.p3), narrowOnes = try shadows(.srgb); x.check("the shadow in an SVG has the profile too", wideOnes.count == 1 && narrowOnes.count == 1 && ColorProfile.of(wideOnes[0].colorSpace) == .p3 && ColorProfile.of(narrowOnes[0].colorSpace) == .srgb, "\(wideOnes.count) \(narrowOnes.count) \(wideOnes.first?.colorSpace?.name as Any) \(narrowOnes.first?.colorSpace?.name as Any)")
  if let a = wideOnes.first, let b = narrowOnes.first { let m = PaintLab.plain(a), n = PaintLab.plain(b), i = a.width / 2, j = a.height * 4 / 5; x.check("and looks the same in both", alike(m.at(i, j), n.at(i, j)) && m.at(i, j) != m.at(0, 0), "\(m.at(i, j)) \(n.at(i, j)) \(m.at(0, 0))") }
  func page(_ d: Data) -> [Int] { guard let p = CGDataProvider(data: d as CFData).flatMap({ CGPDFDocument($0) })?.page(at: 1), let c = CGContext(data: nil, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 160, space: ColorProfile.srgb.space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return [] }; c.drawPDFPage(p); return PaintLab.plain(c.makeImage()!).at(20, 20) }
  for p in [ExportSpec.Profile.design, .srgb, .p3] { let q = page(try file(solid, .pdf, p)); x.check("PDF \(p) looks right", !q.isEmpty && alike(q, bytes(warm), 3), "\(q)") }
  var e1 = ExportSpec(.png), e2 = ExportSpec(.jpg); e1.profile = .p3; e2.profile = .srgb; _ = try s.keep(exports: [e1, e2, ExportSpec(.png)], on: [solid]); x.check("kept with the layer", s.exports(solid).map(\.profile) == [.p3, .srgb, .design], "\(s.exports(solid).map(\.profile))"); let raw = try s.checkField(solid, "exportSettings")
  _ = try s.keep(exports: [e1, e2, ExportSpec(.svg)], on: [solid]); x.check("the others keep their bytes", s.exports(solid).map(\.profile) == [.p3, .srgb, .design]); x.check("something was written", raw != nil); try x.again { e, p in x.check("and saved", e.scene.exports(try e.scene.layer(solid.index)).map(\.profile) == [.p3, .srgb, .design]) }

  // MARK: Other files
  for p in ColorProfile.allCases { let u = dir.appendingPathComponent("new-\(p.rawValue).fig"); defer { try? FileManager.default.removeItem(at: u) }; try Blank.write(to: u, profile: p); let e = try Engine(u); defer { e.stop() }; x.check("a new design in \(p.title)", e.scene.ownProfile == p && !e.scene.doc.hasChanges) }
  do { let u = dir.appendingPathComponent("old.fig"); defer { try? FileManager.default.removeItem(at: u); ColorProfile.preferred = .srgb }; try s.checkWithoutProfile(); try s.export(from: g.archive, to: u); let e = try Engine(u), q = e.scene; defer { e.stop() }; let p = try q.page(0); q.shown = p
    x.check("a file that says nothing", q.ownProfile == nil && q.profile == .srgb); ColorProfile.preferred = .p3; x.check("follows the setting", q.profile == .p3 && ColorProfile.of(picture(e, p)?.colorSpace) == .p3 && !q.doc.hasChanges); let w = try ProfileChange(q, to: .p3, keepsLook: false); try w.run(); let st = try q.apply(w); ColorProfile.preferred = .srgb; x.check("can be given one, whatever is preferred", q.ownProfile == .p3 && q.profile == .p3)
    _ = q.revert(st, e.archive); x.check("undone it says nothing again", q.ownProfile == nil && q.profile == .srgb) }
  return x.done("profiletest") }

/// figtool file profilerun : how long a design takes to get the other profile and back, and that everything in it can be read afterwards. Nothing is written.
func profileRun(_ file: URL) throws -> Bool {
  let g = try Engine(file), s = g.scene; defer { g.stop() }; s.shown = try s.page(0); func ms(_ t: Date) -> String { String(format: "%.0f ms", Date().timeIntervalSince(t) * 1000) }
  guard s.canHaveProfile else { print("too old for a profile"); return true }; print("says", s.ownProfile?.title ?? "nothing", "records", s.doc.nodes.count); var t = Date()
  func turn(_ p: ColorProfile) throws -> (Step, Int, Int) { t = Date(); let w = try ProfileChange(s, to: p, keepsLook: true); let a = ms(t); t = Date(); try w.run(); let b = ms(t); t = Date(); let st = try s.apply(w); print("to \(p.title): prepared in \(a), worked out in \(b), put in place in \(ms(t)); \(w.colors) colors in \(w.records) records"); return (st, w.colors, w.records) }
  let start = s.profile, was = s.doc.edits; let (one, n, k) = try turn(start.other), seen = try s.checkEverything(s.doc.edits.keys.sorted()); print("read again:", seen, "records"); let (two, m, _) = try turn(start); print("back again:", m, "colors")
  t = Date(); _ = s.revert(two, g.archive); _ = s.revert(one, g.archive); print("two undos in", ms(t)); let ok = s.doc.edits == was && seen >= k && m <= n; print(ok ? "PASS" : "FAIL"); return ok }
