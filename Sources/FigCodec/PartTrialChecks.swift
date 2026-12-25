import Foundation
import CoreGraphics

/// A component tried before it is used: what the window shows, that nothing of it stays in the file, and that the instance is put in as it was tried. For figtool.
public enum PartTrialChecks {
  public static func run(_ dir: URL) throws -> Bool {
    var good = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { good += 1 } else { bad += 1; print("FAIL", w, more()) } }
    let files = (0..<2).map { _ in dir.appendingPathComponent("trial-\(UUID().uuidString).fig") }; defer { for f in files { try? FileManager.default.removeItem(at: f) } }
    try Blank.write(to: files[0]); let g = try Engine(files[0]), s = g.scene, page = try s.page(0), m = s.modes; s.shown = page; defer { g.stop() }
    func all() -> [Int: Data] { s.doc.edits.filter { !$0.value.isEmpty } }
    func made(_ f: () throws -> Node) throws -> Node { var n: Node!; _ = try s.recorded { n = try f() }; return n }
    func box(_ n: String, _ p: Node, _ r: CGRect, _ c: [CGFloat]) throws -> Node { let k = try made { try s.create("ROUNDED_RECTANGLE", name: n, in: p, frame: r) }; _ = try s.change([(k, [.paint(.fills, .color(0, c))])]); return k }
    func frame(_ n: String, _ r: CGRect) throws -> Node { let f = try made { try s.create("FRAME", name: n, in: page, frame: r) }; _ = try s.change([(f, [.paint(.fills, .color(0, [1, 1, 1]))])]); return f }
    /// The color at a place of the picture, from 0 to 1.
    func color(_ im: CGImage?, _ x: CGFloat, _ y: CGFloat) -> [Int] {
      guard let im, let c = CGContext(data: nil, width: im.width, height: im.height, bitsPerComponent: 8, bytesPerRow: im.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
      c.draw(im, in: CGRect(x: 0, y: 0, width: im.width, height: im.height)); let d = c.data!.assumingMemoryBound(to: UInt8.self), at = (min(Int(y * CGFloat(im.height)), im.height - 1) * im.width + min(Int(x * CGFloat(im.width)), im.width - 1)) * 4; return (0..<4).map { Int((CGFloat(d[at + $0]) / 51).rounded()) } }
    func look(_ t: PartTrial, _ sets: [Modes.Group] = [], most: CGSize = CGSize(width: 1000, height: 1000), scale: CGFloat = 1) throws -> (groups: [PartLook.Group], size: CGSize, modes: [(set: Modes.Group, now: GUID)], picture: CGImage?) { let l = try s.look(t, on: page, g.archive, sets: sets), im = s.picture(l, most: most, scale: scale, g.painter); s.forget(l); return (l.groups, l.size, l.modes, im) }

    // A small part with words and a mark that can be hidden, inside a card with two sizes; the mark follows a variable.
    let set = try m.addSet("Theme").1, day = m.modes(of: set)[0].id, night = try m.addMode("Night", to: set).1, tint = try m.add([.init("mark", .color, [.color([1, 0, 0, 1]), .color([0, 0, 1, 1])])], to: set).1[0]; _ = try m.addSet("Other").1
    let f = try frame("Tag", CGRect(x: 0, y: 0, width: 100, height: 40)), mark = try box("Mark", f, CGRect(x: 0, y: 0, width: 40, height: 40), [1, 0, 0]); _ = try s.change([(mark, [.paint(.fills, .follow(0, tint))])])
    let words = try made { var t = TextModel(); t.replace(0..<0, with: "Hello", style: 0); t.autoSize = 1; return try s.createText(t, in: f, at: CGPoint(x: 50, y: 10)) }
    let tag = try s.makeComponent([f]).1, shown = try s.makeProperty(tag.children.first { $0.p.name == "Mark" }!, .visible, name: "Mark").1, label = try s.makeProperty(tag.children.first { $0.p.type == "TEXT" }!, .text, name: "Label").1; _ = words
    func card(_ name: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ c: [CGFloat]) throws -> Node { let q = try frame(name, CGRect(x: x, y: y, width: w, height: 100)); _ = try box("Ground", q, CGRect(x: 0, y: 0, width: w, height: 100), c); let k = try made { try s.placeCopy(of: tag.index, in: q, at: CGPoint(x: x + 60, y: y + 50)).1 }; _ = try s.change([(k, [.rename("Tag")])]); return try s.makeComponent([q]).1 }
    // Made first, but not the one at the top left.
    let large = try card("Large", 0, 400, 300, [0, 1, 0]), small = try card("Small", 0, 200, 200, [1, 1, 0]); for c in [large, small] { _ = try s.expose(c.children.first { $0.p.type == "INSTANCE" }!, true) }
    let cards = try s.combine([large, small]).1; _ = try s.describe(cards, note: "Shows a tag", link: "https://example.com/card")

    let a = s.about(part: cards.index); check("what is written about it", a?.note == "Shows a tag" && a?.link == "https://example.com/card" && a?.variants == 2 && a?.page == s.title(s.pages[0]) && a?.isLibrary == false, "\(String(describing: a))"); check("not about any layer", s.about(part: mark.index) == nil)
    check("the one at the top left", s.standard(of: cards.index).map(s.title)?.contains("Small") == true && s.standard(of: tag.index) == tag.index, s.standard(of: cards.index).map(s.title) ?? "none")
    let sets = s.modeSets(of: cards.index); check("collections that change it", sets.map(\.id) == [set], sets.map(\.name).joined(separator: ", "))

    // Looking changes nothing.
    let was = all(), kids = page.children.map(\.index), listed = s.inside(s.pages[0]), pages = s.pages; var t = PartTrial(cards.index), l = try look(t, sets)
    func same(_ w: String) { check(w + ": the file is as it was", all() == was && page.children.map(\.index) == kids && s.inside(s.pages[0]) == listed && s.pages == pages) }
    same("looked at"); check("its size", l.size == CGSize(width: 200, height: 100) && l.picture?.width == 200, "\(l.size)"); check("its picture", color(l.picture, 0.95, 0.1) == [5, 5, 0, 5] && color(l.picture, 0.1, 0.5) == [5, 0, 0, 5], "\(color(l.picture, 0.95, 0.1)) \(color(l.picture, 0.1, 0.5))")
    check("its variants", l.groups.first?.axes.count == 1 && l.groups[0].axes[0].values.count == 2 && l.groups[0].axes[0].now == "Small", "\(l.groups.first?.axes ?? [])"); check("the copy in it", l.groups.count == 2 && l.groups[1].name == "Tag" && l.groups[1].properties.map(\.name).sorted() == ["Label", "Mark"], "\(l.groups.map(\.name))"); check("its mode", l.modes.count == 1 && l.modes[0].now == day)
    let half = try look(t, most: CGSize(width: 100, height: 100), scale: 2); check("no larger than asked for", half.picture?.width == 200 && half.picture?.height == 100 && half.size.width == 200)

    do { let k = try s.look(t, on: page, g.archive, sets: []), wait = DispatchSemaphore(value: 0); var im: CGImage?; g.draw(k, most: CGSize(width: 100, height: 100), scale: 2, live: { true }) { im = $0; wait.signal() }; let there = wait.wait(timeout: .now() + 20) == .success; s.forget(k)
      check("drawn aside, as large as there is room", there && im?.width == 200 && im?.height == 100, "\(there) \(im?.width ?? 0) x \(im?.height ?? 0)") }

    // With other settings.
    guard l.groups.count == 2, let axis = l.groups[0].axes.first?.name else { print("parts tried: \(good) passed, \(bad + 1) failed"); return false }; let inside = l.groups[1].path
    t.turn(.property(inside, shown, .bool(false))); l = try look(t, sets); same("a part hidden"); check("hidden", color(l.picture, 0.1, 0.5) == [5, 5, 5, 5], "\(color(l.picture, 0.1, 0.5))"); check("the row says so", { if case .bool(false)? = l.groups[1].properties.first(where: { $0.id == shown })?.value { return true }; return false }())
    t.turn(.property(inside, shown, .bool(true))); check("only the last word counts", t.turns.count == 1); t.turn(.property(inside, label, .text("Bye"))); t.turn(.mode(set, night)); l = try look(t, sets); same("in another mode"); check("the other color", color(l.picture, 0.1, 0.5) == [0, 0, 5, 5], "\(color(l.picture, 0.1, 0.5))"); check("said", l.modes[0].now == night)
    t.turn(.variant([], axis, "Large")); l = try look(t, sets); same("another variant"); check("the other one", l.size.width == 300 && l.groups[0].axes[0].now == "Large" && l.picture?.width == 300 && color(l.picture, 0.95, 0.1) == [0, 5, 0, 5], "\(l.size)"); check("what was typed stays", { if case .text("Bye")? = l.groups.last?.properties.first(where: { $0.id == label })?.value { return true }; return false }())

    // Put on the page as it was tried, and taken back in one go.
    let (step, n) = try s.place(t, in: page, at: CGPoint(x: 1000, y: 1000)); check("in the middle of the place", n.parent === page && n.p.size == CGSize(width: 300, height: 100) && n.p.transform?.tx == 850 && n.p.transform?.ty == 950, "\(String(describing: n.p.transform))"); check("as it was tried", s.variantAxes(n).first?.now == "Large" && s.exposed(n).count == 1 && m.own(n)[set] == night, "\(m.own(n))")
    func said(_ n: Node, _ s: Scene) -> String? { s.exposed(n).first.flatMap { k in s.properties(k).first { $0.id == label } }.flatMap { if case .text(let x)? = $0.value { return x }; return nil } }
    check("its words", said(n, s) == "Bye"); let now = all(), back = s.revert(step, g.archive); same("undone"); _ = s.revert(back, g.archive); check("done again", all() == now)
    let (_, plain) = try s.place(PartTrial(cards.index), in: page, at: CGPoint(x: 1000, y: 1400)); check("untouched, it says nothing of its own", m.own(plain).isEmpty && s.variantAxes(plain).first?.now == "Small" && s.differences(plain).isEmpty, "\(s.differences(plain).map(\.what))")
    // Also after many looks and a save.
    let before = all(); for _ in 0..<5 { _ = try look(t, sets) }; check("many looks leave nothing", all() == before); try s.export(from: g.archive, to: files[1]); do { let e = try Engine(files[1]); defer { e.stop() }; let p = try e.scene.page(0); check("saved without them", p.children.count == page.children.count && e.scene.guidsOnce, "\(p.children.count) \(page.children.count)")
      let q = p.children.first { $0.p.type == "INSTANCE" && $0.p.size?.width == 300 }; check("saved as it was tried", q.map { said($0, e.scene) } == "Bye" && q.map { e.scene.modes.own($0)[set] } == night) }

    if let k = ProcessInfo.processInfo.environment["TERN_KEEP"], k.hasSuffix(".fig") { try s.export(from: g.archive, to: URL(fileURLWithPath: k), changes: s.doc.changes) }     // to look at in the app
    _ = try s.delete([cards]); do { _ = try look(PartTrial(cards.index)); check("a deleted one is refused", false) } catch { check("a deleted one is refused", error is Refusal, "\(error)") }; check("nothing about it", s.about(part: cards.index) == nil)
    print("parts tried: \(good) passed, \(bad) failed"); return bad == 0
  }
}
private extension Scene { var guidsOnce: Bool { Set(heads.map(\.guid)).count == heads.count } }

extension PartTrialChecks {
  /// Every component that the list of a real file offers, looked at once as the window does: how many it refuses, how long the slowest takes, and that nothing stays behind. Counts only.
  /// Then the file is written beside the others in the folder for passing files, and each record of it must be the one it was.
  public static func survey(_ file: URL) throws -> Bool {
    let g = try Engine(file), s = g.scene; defer { g.stop() }; let f = FileSearch(s); f.prepare(); let l = s.components(f), page = try s.page(0); s.shown = page
    var blank = 0, refused = 0, wrong = 0, times: [Double] = [], large = CGSize.zero
    for c in l { try autoreleasepool {
      guard s.about(part: c.node) != nil else { blank += 1; return }; let sets = s.modeSets(of: c.node), t = Date()
      do { let k = try s.look(PartTrial(c.node), on: page, g.archive, sets: sets); times.append(Date().timeIntervalSince(t) * 1000); if k.size.width * k.size.height > large.width * large.height { large = k.size }; s.forget(k) } catch is Refusal { refused += 1 }
      if s.doc.edits.contains(where: { !$0.value.isEmpty }) { wrong += 1 } } }
    let copy = FileManager.default.temporaryDirectory.appendingPathComponent("parts-\(UUID().uuidString).fig"); defer { try? FileManager.default.removeItem(at: copy) }
    try s.export(from: g.archive, to: copy, changes: s.doc.changes); let e = try Engine(copy); defer { e.stop() }; let first = try Engine(file); defer { first.stop() }
    let same = e.scene.doc.nodes.count == first.scene.doc.nodes.count && first.scene.doc.nodes.indices.allSatisfy { first.scene.doc.bytes($0) == e.scene.doc.bytes($0) }
    times.sort(); func at(_ p: Double) -> String { times.isEmpty ? "-" : String(format: "%.1f", times[Int(Double(times.count - 1) * p)]) }
    print("components \(l.count), without a window \(blank), refused \(refused), left something behind \(wrong); middle \(at(0.5)) ms, 95 of 100 within \(at(0.95)) ms, slowest \(at(1)) ms; largest \(Int(large.width)) x \(Int(large.height)); written again, every record the same: \(same)")
    return blank + refused + wrong == 0 && same }
}
