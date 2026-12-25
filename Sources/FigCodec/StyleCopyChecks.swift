import Foundation
import CoreGraphics
import ImageIO

/// Styles copied in one design and pasted in others: made, taken along with their picture and variables, saved, opened again and taken back. For figtool.
public enum StyleCopyChecks {
  public static func run(_ dir: URL) throws -> Bool {
    var good = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { good += 1 } else { bad += 1; print("FAIL", w, more()) } }
    func refused(_ w: String, _ f: () throws -> Void) { do { try f(); check(w, false, "was not refused") } catch { check(w, error is Refusal, "\(error)") } }
    let files = (0..<4).map { _ in dir.appendingPathComponent("copied-\(UUID().uuidString).fig") }; defer { for f in files { try? FileManager.default.removeItem(at: f) } }
    let kinds = [StyleKind.text, .fill, .effect, .grid]; func names(_ s: Scene, _ k: StyleKind) -> [String] { s.sharedStyles(k).map(\.name) }
    func all(_ s: Scene) -> [Int: Data] { s.doc.edits.filter { !$0.value.isEmpty } }
    func near(_ a: [CGFloat], _ b: [CGFloat]) -> Bool { a.count >= b.count && zip(a, b).allSatisfy { abs($0 - $1) < 0.003 } }

    let maps = ["variableConsumptionMap", "parameterConsumptionMap"]; func bound(_ s: Scene, _ i: Int) throws -> Bool { try s.own(i).keys.contains { maps.contains($0) } }
    // The file they are from: a style of each kind, one with a picture, and some that follow variables.
    try Blank.write(to: files[0]); let g = try Engine(files[0]), s = g.scene, page = try s.page(0), m = s.modes; s.shown = page; defer { g.stop() }
    func make(_ s: Scene, _ k: StyleKind, _ name: String, _ c: StyleChange...) throws -> SharedStyle { var d = try s.draft(k); d.name = name; for x in c { d = try s.draft(d, x) }; return try s.newStyle(d).1 }
    _ = try make(s, .fill, "Brand/Red", .paint(.color(0, [1, 0, 0])), .note("For the logo")); _ = try make(s, .fill, "Brand/Blue", .paint(.color(0, [0, 0, 1])), .paint(.opacity(0, 0.5))); _ = try make(s, .fill, "Plain", .paint(.color(0, [0, 1, 0])))
    _ = try make(s, .effect, "Shade", .effect(.radius(0, 30)), .effect(.add(2))); _ = try make(s, .text, "Title", .text(.size(24)), .text(.line(.init(32, 1)))); var cols = LayoutGrid(.columns); cols.count = 12; _ = try make(s, .grid, "Page", .grid(.add(cols)), .grid(.remove(0)))
    func box(_ s: Scene, _ p: Node, _ n: String, _ at: CGFloat) throws -> Node { var x: Node!; _ = try s.recorded { x = try s.create("ROUNDED_RECTANGLE", name: n, in: p, frame: CGRect(x: at, y: 0, width: 100, height: 100)) }; return x }
    let set = try m.addSet("Base").1, l = try m.add([.init("red", .color, [.color([1, 0, 0, 1])]), .init("half", .color, [.color([0, 0, 1, 0.5])]), .init("title", .number, [.number(24)]), .init("only here", .color, [.color([0, 1, 1, 1])])], to: set).1
    let photo = try Photo(picture(), name: "Image"), a = try box(s, page, "A", 0), b = try box(s, page, "B", 200); _ = try s.fill([a], with: photo, .fills, at: 0, g.archive); _ = try s.newStyle("Photo", from: a, .fill)
    func tied(_ name: String, _ e: [Edit]) throws -> SharedStyle { _ = try s.change([(b, e)]); let r = try s.newStyle(name, from: b, .fill).1; _ = try s.leave([b], .fill); return r }
    let one = try tied("Tied", [.paint(.fills, .color(0, [0, 0, 0])), .paint(.fills, .follow(0, l[0]))]), slope = try tied("Slope", [.paint(.fills, .follow(0, nil)), .paint(.fills, .kind(0, 1)), .paint(.fills, .followStop(0, 0, l[0])), .paint(.fills, .followStop(0, 1, l[3]))]), lost = try tied("Lost", [.paint(.fills, .kind(0, 0)), .paint(.fills, .follow(0, l[3]))])
    _ = try s.change([(b, [.effect(.add(1)), .effect(.follow(0, l[1]))])]); _ = try s.newStyle("Glow", from: b, .effect); check("they follow", s.sharedStyles(.fill).first { $0.id == one.id }?.paints[0].colorLink == l[0] && s.sharedStyles(.effect).last?.effects[0].colorLink == l[1])
    do { var x: Node!; _ = try s.recorded { var t = TextModel(); t.replace(0..<0, with: "Words", style: 0); t.autoSize = 1; x = try s.createText(t, in: page, at: CGPoint(x: 0, y: 300)) }; _ = try s.bind([x], Bound.fontSize, to: l[2]); let d = try s.own(x.index).filter { maps.contains($0.key) }, st = try s.newStyle("Big", from: x, .text).1
      // A text style that follows a variable, as files have it: with the same list a layer has.
      _ = try s.recorded { s.note(st.node, s.recorder!); try s.patch(st.node, d.mapValues { .some($0) }) }; check("a size that follows", try bound(s, st.node)) }
    let from = all(s)
    func copied(_ k: StyleKind, _ n: [String]? = nil) throws -> CopiedStyles { try s.copied(styles: s.sharedStyles(k).filter { n?.contains($0.name) != false }.map { .style($0.id) }, k) }
    refused("nothing chosen") { _ = try s.copied(styles: [], .fill) }; refused("what isn't there") { _ = try s.copied(styles: [.style(77)], .fill) }; check("a folder", try s.copied(styles: [.folder(["Brand"])], .fill).count == 2)

    // In the same file: once more, at the end, under the same name.
    do { let c = try copied(.fill, ["Brand/Red", "Tied"]), was = all(s), r = try s.paste(styles: c, g.archive); check("pasted here", names(s, .fill).suffix(2) == ["Brand/Red", "Tied"] && names(s, .fill).count == 9 && r.new.count == 2 && r.lost == 0, "\(names(s, .fill))"); check("the same values", r.new[0].paints[0].color == [1, 0, 0, 1] && r.new[0].note == "For the logo" && r.new[0].isOwn && r.new[1].paints[0].colorLink == l[0]); check("their own ids", Set(s.sharedStyles(.fill).map(\.id)).count == 9)
      let back = s.revert(r.step, g.archive); check("one undo", all(s) == was); _ = s.revert(back, g.archive); check("and again", names(s, .fill).count == 9); _ = try s.delete(styles: r.new.map { .style($0.id) }, .fill) }

    // In another file, that has one style already and none of the variables.
    try Blank.write(to: files[1]); let h = try Engine(files[1]), t = h.scene, sheet = try t.page(0); t.shown = sheet; defer { h.stop() }; _ = try make(t, .fill, "Brand/Red", .paint(.color(0, [0, 0, 0]))); let begin = all(t); var steps: [Step] = []
    do { let c = try copied(.fill); refused("not made ready") { _ = try t.paste(styles: c, h.archive) }; check("nothing of it stays", all(t) == begin) }
    var many: [StyleKind: CopiedStyles] = [:]; for k in kinds { many[k] = try copied(k); try many[k]!.pack(g.archive) }
    for k in kinds { let c = many[k]!, was = all(t), r = try t.paste(styles: c, h.archive), now = all(t); steps.append(r.step); check("\(k): all of them", r.new.count == c.count && r.new.allSatisfy(\.isOwn) && names(t, k).suffix(c.count) == names(s, k)[...], "\(names(t, k))"); let back = t.revert(r.step, h.archive); check("\(k): one undo", all(t) == was); steps[steps.count - 1] = t.revert(back, h.archive); check("\(k): done again", all(t) == now) }
    check("a name that is taken stays", names(t, .fill).filter { $0 == "Brand/Red" }.count == 2 && t.sharedStyles(.fill)[0].paints[0].color.prefix(3) == [0, 0, 0]); check("the first file is as it was", all(s).filter { from[$0.key] != nil } == from)
    func look(_ t: Scene, _ k: StyleKind, _ n: String) -> SharedStyle { t.sharedStyles(k).last { $0.name == n }! }
    func plain(_ t: Scene) { check("colors", near(look(t, .fill, "Brand/Red").paints[0].color, [1, 0, 0]) && look(t, .fill, "Brand/Red").note == "For the logo" && abs(look(t, .fill, "Brand/Blue").paints[0].opacity - 0.5) < 0.01); check("effects", look(t, .effect, "Shade").effects.map(\.type) == [1, 2] && look(t, .effect, "Shade").effects[0].radius == 30); check("text", look(t, .text, "Title").text.size == 24 && look(t, .text, "Title").text.line == .init(32, 1)); check("guides", look(t, .grid, "Page").grids == [cols]) }
    plain(t); check("a picture", look(t, .fill, "Photo").paints[0].image != nil && h.archive.added.count >= 1); check("no variables came", t.records(of: "VARIABLE").isEmpty)
    check("their colors stay", near(look(t, .fill, "Tied").paints[0].color, [1, 0, 0]) && look(t, .fill, "Tied").paints[0].colorLink == nil && near(look(t, .fill, "Lost").paints[0].color, [0, 1, 1])); check("along a gradient too", { let p = look(t, .fill, "Slope").paints[0]; return near(p.stops[0].0, [1, 0, 0]) && near(p.stops[1].0, [0, 1, 1]) && p.stopVars == nil }()); check("of a shadow", near(look(t, .effect, "Glow").effects[0].color, [0, 0, 1, 0.5]) && look(t, .effect, "Glow").effects[0].colorLink == nil)
    check("no link is left behind", try t.sharedStyles(.fill).allSatisfy { try !t.items("Paint", t.own($0.node)["fillPaints"]).contains { try t.fields("Paint", $0)["colorVar"] != nil || t.fields("Paint", $0)["stopsVar"] != nil } }); check("of the text", try !bound(t, look(t, .text, "Big").node) && look(t, .text, "Big").text.size == 24)
    check("how many are missing", try t.paste(styles: many[.fill]!, h.archive).lost == 2)     // red and "only here"; taken away again below
    _ = try t.delete(styles: Array(t.sharedStyles(.fill).suffix(many[.fill]!.count)).map { .style($0.id) }, .fill)
    let c1 = try box(t, sheet, "C", 0); _ = try t.wear([c1], .fill, look(t, .fill, "Photo")); check("a layer can use it", c1.p.fills?.first?.image != nil); t.finishStyles()
    try t.export(from: h.archive, to: files[2]); do { let e = try Engine(files[2]); defer { e.stop() }; plain(e.scene); check("saved, with the picture", { guard let n = look(e.scene, .fill, "Photo").paints[0].image else { return false }; return (try? e.archive.view(n)) != nil || (try? e.archive.view("images/" + n)) != nil }(), look(e.scene, .fill, "Photo").paints[0].image ?? ""); check("in order", kinds.allSatisfy { names(e.scene, $0) == names(t, $0) }) }

    // In a file that has the variables, under the same names but worth something else.
    try Blank.write(to: files[3]); let i = try Engine(files[3]), u = i.scene, w = u.modes; let leaf = try u.page(0); u.shown = leaf; defer { i.stop() }; let there = try w.addSet("Base").1, k = try w.add([.init("title", .number, [.number(40)]), .init("half", .color, [.color([0, 1, 0, 0.25])]), .init("red", .color, [.color([0.5, 0, 0, 1])]), .init("only here", .number, [.number(3)])], to: there).1
    do { let was = all(u), r = try u.paste(styles: many[.fill]!, i.archive), e = try u.paste(styles: many[.effect]!, i.archive), x = try u.paste(styles: many[.text]!, i.archive); check("only one has no variable here", r.lost == 1 && e.lost == 0 && x.lost == 0, "\(r.lost) \(e.lost) \(x.lost)")
      func holds(_ u: Scene) { let p = look(u, .fill, "Tied").paints[0], q = look(u, .fill, "Slope").paints[0], o = look(u, .effect, "Glow").effects[0], z = look(u, .text, "Big")
        check("it follows the one here", p.colorLink == k[2] && near(p.color, [0.5, 0, 0]), "\(p.color)"); check("another kind is not the same variable", look(u, .fill, "Lost").paints[0].colorLink == nil && near(look(u, .fill, "Lost").paints[0].color, [0, 1, 1])); check("one color along a gradient", q.link(stop: 0) == k[2] && q.link(stop: 1) == nil && near(q.stops[0].0, [0.5, 0, 0]) && near(q.stops[1].0, [0, 1, 1]), "\(q.stops) \(q.stopVars ?? [])")
        check("a shadow", o.colorLink == k[1] && near(o.color, [0, 1, 0, 0.25]), "\(o.color)"); check("a text", z.text.size == 40 && (try? bound(u, z.node)) == true, "\(z.text.size)") }
      holds(u); let y = try box(u, leaf, "Y", 0); _ = try u.wear([y], .fill, look(u, .fill, "Tied")); _ = try w.assign(.color([0, 0, 1, 1]), to: k[2], mode: w.modes(of: there)[0].id); Relook.all(u, leaf); check("a change there reaches it", near(look(u, .fill, "Tied").paints[0].color, [0, 0, 1]) && near(y.p.fills![0].color, [0, 0, 1]), "\(y.p.fills![0].color)"); _ = was
      _ = try w.assign(.color([0.5, 0, 0, 1]), to: k[2], mode: w.modes(of: there)[0].id); try u.export(from: i.archive, to: files[2], changes: u.doc.changes); let f = try Engine(files[2]); defer { f.stop() }; holds(f.scene) }

    // A variable of a library is known by its key, whatever it is called there.
    do { let x = u.byGUID[k[2]]!; _ = try s.recorded { let i = s.byGUID[l[0]]!; s.note(i, s.recorder!); try s.patch(i, ["key": encoded(text: "c0ffee")]) }; _ = try u.recorded { u.note(x, u.recorder!); try u.patch(x, ["key": encoded(text: "c0ffee"), "name": encoded(text: "called otherwise")]) }
      let c = try copied(.fill, ["Tied"]); try c.pack(g.archive); let r = try u.paste(styles: c, i.archive); check("by the key of its library", r.lost == 0 && r.new[0].paints[0].colorLink == k[2], "\(r.lost)") }

    // Cut: copied, then deleted. They come along although they are gone here.
    do { let c = try copied(.grid), r = try s.delete(styles: s.sharedStyles(.grid).map { .style($0.id) }, .grid); try c.pack(g.archive); check("gone here", names(s, .grid).isEmpty); let p = try t.paste(styles: c, h.archive); check("there now", p.new.map(\.name) == ["Page"] && p.new[0].grids == [cols]); _ = s.revert(r.0, g.archive); check("undo brings it back", names(s, .grid) == ["Page"]) }
    _ = slope; _ = lost
    if let more = ProcessInfo.processInfo.environment["TERN_FILES"] { try real(more.split(separator: ":").map { URL(fileURLWithPath: String($0)) }, h, dir, check) }
    print("styles copied: \(good) passed, \(bad) failed"); return bad == 0
  }
  /// Every style of real files taken to a new design and to each other. Only numbers are printed.
  private static func real(_ l: [URL], _ blank: Engine, _ dir: URL, _ check: (String, Bool, @autoclosure () -> String) -> Void) throws {
    for (n, f) in l.enumerated() { let e = try Engine(f); defer { e.stop() }; let to = [blank] + (try l.enumerated().filter { $0.offset != n }.prefix(1).map { try Engine($0.element) }); defer { for x in to.dropFirst() { x.stop() } }
      for k in [StyleKind.text, .fill, .effect, .grid] { let all = e.scene.sharedStyles(k).filter(\.isOwn); guard !all.isEmpty else { continue }; let c = try e.scene.copied(styles: all.map { .style($0.id) }, k), t0 = Date(); try c.pack(e.archive)
        for (q, h) in to.enumerated() { let was = h.scene.sharedStyles(k).count, r = try h.scene.paste(styles: c, h.archive), took = Int(Date().timeIntervalSince(t0) * 1000)
          let same = zip(SharedStyle.arranged(all), r.new).filter { alike($0, $1) }.count
          check("file \(n + 1), \(k), to \(q == 0 ? "a new design" : "another file")", r.new.count == all.count && h.scene.sharedStyles(k).count == was + all.count && same == all.count, "\(all.count) styles, \(same) the same"); print("file \(n + 1) \(k): \(all.count) styles, \(r.lost) variables not there, \(took) ms")
          let out = dir.appendingPathComponent("copied-real-\(UUID().uuidString).fig"); defer { try? FileManager.default.removeItem(at: out) }; if q == 0 { try h.scene.export(from: h.archive, to: out); let o = try Engine(out); defer { o.stop() }; check("file \(n + 1), \(k), saved and opened", o.scene.sharedStyles(k).count == was + all.count, "") }
          _ = h.scene.revert(r.step, h.archive) } } } }
  private static func alike(_ a: SharedStyle, _ b: SharedStyle) -> Bool {
    guard a.name == b.name, a.note == b.note, a.paints.count == b.paints.count, a.grids == b.grids else { return false }
    guard a.effects.map(\.type) == b.effects.map(\.type) else { return false }; return a.text.size == b.text.size && a.text.fontName == b.text.fontName }
  /// A small picture, in four colors.
  private static func picture() -> Data {
    let c = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    for x in 0..<2 { for y in 0..<2 { c.setFillColor(red: CGFloat(x), green: CGFloat(y), blue: 0.5, alpha: 1); c.fill(CGRect(x: x * 4, y: y * 4, width: 4, height: 4)) } }
    let d = NSMutableData(), o = CGImageDestinationCreateWithData(d, "public.png" as CFString, 1, nil)!; CGImageDestinationAddImage(o, c.makeImage()!, nil); CGImageDestinationFinalize(o); return d as Data }
}
