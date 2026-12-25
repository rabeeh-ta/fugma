import Foundation
import CoreGraphics

/// Layout guides whose numbers follow variables: read, followed through modes, frames, styles and instances, let go of and saved. For figtool.
/// The links are put in as the schema describes them, as no real file with one was there to compare with.
public enum GuideLinkChecks {
  public static func run(_ dir: URL) throws -> Bool {
    var good = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { good += 1 } else { bad += 1; print("FAIL", w, more()) } }
    func refused(_ w: String, _ f: () throws -> Void) { do { try f(); check(w, false, "was not refused") } catch { check(w, error is Refusal, "\(error)") } }
    let files = (0..<2).map { _ in dir.appendingPathComponent("guides-\(UUID().uuidString).fig") }; defer { for f in files { try? FileManager.default.removeItem(at: f) } }
    try Blank.write(to: files[0]); let g = try Engine(files[0]), s = g.scene, page = try s.page(0), m = s.modes; s.shown = page; defer { g.stop() }
    func all() -> [Int: Data] { s.doc.edits.filter { !$0.value.isEmpty } }
    func whole(_ w: String, _ f: () throws -> Step) throws { let was = all(), st = try f(), now = all(); check(w + ": changes something", now != was); let back = s.revert(st, g.archive); check(w + ": one undo", all() == was); _ = s.revert(back, g.archive); check(w + ": done again", all() == now) }
    let set = try m.addSet("Screen", modes: ["Small", "Large"]).1, small = m.modes(of: set)[0].id, large = m.modes(of: set)[1].id
    let v = try m.add([.init("columns", .number, [.number(4), .number(12)]), .init("margin", .number, [.number(16), .number(80)]), .init("gutter", .number, [.number(8), .number(24)]), .init("width", .number, [.number(60), .number(90)]), .init("other", .number, [.number(33), .number(44)]), .init("ink", .color, [.color([1, 0, 0, 1])])], to: set).1
    func frame(_ n: String, _ at: CGFloat, in p: Node? = nil) throws -> Node { var x: Node!; _ = try s.recorded { x = try s.create("FRAME", name: n, in: p ?? page, frame: CGRect(x: at, y: 0, width: 1000, height: 600)) }; return x }
    /// Lets variables decide numbers of a guide that is there, in its record.
    func tie(_ i: Int, _ k: Int, _ l: [GuideNumber: GUID]) throws { _ = try s.recorded { s.note(i, s.recorder!); var e = try s.items("LayoutGrid", s.own(i)["layoutGrids"]); for (n, id) in l { e[k] = try s.rewrite("LayoutGrid", e[k], [n.link: s.follows(id, "FLOAT")]) }; try s.patch(i, ["layoutGrids": encoded(list: e)]) } }
    func raw(_ n: Node) throws -> [[String: Data]] { try s.items("LayoutGrid", s.own(n.index)["layoutGrids"]).map { try s.fields("LayoutGrid", $0) } }
    let index = ExtraIndex(s); func drawn(_ n: Node) -> [LayoutGrid] { s.extras(page: s.pages[0], index, notes: false, grids: true, guides: false) {}.grids.filter { $0.layer == n.index }.flatMap(\.grids) }
    func words(_ l: [LayoutGrid]) -> String { l.map { "\($0.count) \($0.offset) \($0.size) \($0.gutter)" }.joined(separator: " | ") }

    let f = try frame("F", 0); var cols = LayoutGrid(.columns); cols.count = 5; cols.offset = 10; cols.gutter = 20; var sq = LayoutGrid(.squares); sq.size = 7
    _ = try s.change(grids: f, .add(cols)); _ = try s.change(grids: f, .add(sq)); let plain = try raw(f)
    try tie(f.index, 0, [.count: v[0], .offset: v[1], .gutter: v[2]]); try tie(f.index, 1, [.size: v[3]])
    func now(_ n: Node? = nil) -> [LayoutGrid] { s.grids(n ?? f).list }
    check("which variables", now()[0].links == [.count: v[0], .offset: v[1], .gutter: v[2]] && now()[1].links == [.size: v[3]]); check("what they are worth", now()[0].count == 4 && now()[0].offset == 16 && now()[0].gutter == 8 && now()[1].size == 60, words(now())); check("drawn like that", drawn(f) == now(), words(drawn(f)))
    check("counted as a use", VariableSearch(s).count()[v[2]].layers == 1)

    // Modes: of the page while looking, of a frame, of a frame around it.
    m.show([set: large]); check("the other mode on the page", now()[0].count == 12 && now()[0].offset == 80 && now()[1].size == 90 && drawn(f) == now(), words(drawn(f))); m.show([:]); check("and back", now()[0].count == 4)
    try whole("a mode on the frame") { try m.choose(large, for: set, on: [f]) }; check("the guides follow", now()[0].count == 12 && now()[0].gutter == 24 && drawn(f) == now(), words(now())); _ = try m.choose(nil, for: set, on: [f]); check("no longer", now()[0].count == 4 && drawn(f)[0].count == 4)
    let around = try frame("Around", 2000), inner = try frame("Inner", 0, in: around); _ = try s.change(grids: inner, .add(cols)); try tie(inner.index, 0, [.count: v[0]]); _ = try m.choose(large, for: set, on: [around]); check("a frame around it", now(inner)[0].count == 12 && drawn(inner)[0].count == 12, words(now(inner))); check("not elsewhere", drawn(f)[0].count == 4)
    do { let st = try m.assign(.number(6), to: v[0], mode: small); check("another value", now()[0].count == 6 && drawn(f)[0].count == 6); _ = s.revert(st, g.archive); check("undone", now()[0].count == 4) }
    do { let st = try m.assign(.number(4.6), to: v[0], mode: small); check("whole numbers only", now()[0].count == 5); _ = s.revert(st, g.archive) }

    // Changes by hand. What isn't changed keeps its variable, and its bytes.
    do { let was = try raw(f); var w = now()[0]; w.color = [0, 0, 1, 0.2]; try whole("another color") { try s.change(grids: f, .set(0, w)) }; let r = try raw(f); check("only that", r[0].filter { $0.key != "color" } == was[0].filter { $0.key != "color" } && r[1] == was[1] && r[0]["color"] != was[0]["color"]); check("the variables stay", now()[0].links.count == 3) }
    do { var w = now()[0]; w[.gutter] = 30; w.links[.gutter] = nil; try whole("a number typed over") { try s.change(grids: f, .set(0, w)) }; let r = try raw(f)[0]; check("it has its own number", now()[0].gutter == 30 && now()[0].links == [.count: v[0], .offset: v[1]] && r["gutterSizeVar"] == nil && r["gutterSize"] == encoded(30.0 as CGFloat)) }
    do { var w = now()[0]; w.links[.offset] = nil; try whole("let go of") { try s.change(grids: f, .set(0, w)) }; let r = try raw(f)[0]; check("it keeps what it showed", now()[0].offset == 16 && r["offsetVar"] == nil && r["offset"] == encoded(16.0 as CGFloat) && now()[0].links == [.count: v[0]]) }
    do { let was = try raw(f)[1]["sectionSizeVar"]!; var w = now()[1]; w.links[.size] = v[4]; try whole("another variable") { try s.change(grids: f, .set(1, w)) }; let r = try raw(f)[1]; check("its value too", now()[1].size == 33 && now()[1].links == [.size: v[4]] && r["sectionSize"] == encoded(33.0 as CGFloat), words(now())); check("the link has the same shape", try r["sectionSizeVar"]!.count == was.count && s.fields("VariableData", r["sectionSizeVar"]!)["dataType"] == s.fields("VariableData", was)["dataType"]) }
    do { var w = now()[1]; w.links[.size] = v[5]; refused("a color for a size") { _ = try s.change(grids: f, .set(1, w)) }; w = now()[0]; w.links[.gutter] = v[2]; refused("a link where there was none") { _ = try s.change(grids: f, .set(0, w)) } }
    do { let st = try m.delete([v[4]]); check("a variable that is gone leaves its value", now()[1].size == 33, words(now())); _ = s.revert(st, g.archive) }
    _ = plain

    // Styles, and what uses them.
    var d = try s.draft(.grid, from: f); check("a style begins with them", d.look.grids.map(\.links.count) == [1, 1]); d.name = "Screen"; let st = try s.newStyle(d, for: [f], .grid).1, h = try frame("H", 4000); _ = try s.wear([h], .grid, st)
    check("the style has them", s.sharedStyles(.grid)[0].grids.map(\.links) == [[.count: v[0]], [.size: v[4]]]); _ = try m.choose(large, for: set, on: [h]); check("each frame by its own mode", now(h)[0].count == 12 && now(h)[1].size == 44 && now()[0].count == 4 && drawn(h) == now(h), words(now(h)))
    do { var w = s.sharedStyles(.grid)[0].grids[0]; w[.count] = 3; w.links[.count] = nil; let x = try s.change(s.sharedStyles(.grid)[0], .grid(.set(0, w)), first: [f]); s.finishStyles(); check("changed in the style", now(h)[0].count == 3 && now()[0].count == 3 && now(h)[1].size == 44, words(now(h))); _ = s.revert(x, g.archive); s.finishStyles(); check("and taken back", now(h)[0].count == 12) }

    // A component and its instance in another mode.
    do { let k = try frame("K", 6000); _ = try s.change(grids: k, .add(cols)); try tie(k.index, 0, [.count: v[0]]); let main = try s.makeComponent([k]).1, one = try s.placeCopy(of: main.index, in: page, at: CGPoint(x: 8000, y: 0)).1; check("an instance", now(one)[0].count == 4); _ = try m.choose(large, for: set, on: [one]); check("in its own mode", now(one)[0].count == 12 && drawn(one).first?.count == 12, words(drawn(one))) }

    if let k = ProcessInfo.processInfo.environment["TERN_KEEP"], k.hasSuffix(".fig") { let x = try frame("All", 10_000); _ = try s.change(grids: x, .add(cols)); _ = try s.change(grids: x, .add(sq)); try tie(x.index, 0, [.count: v[0], .offset: v[1], .gutter: v[2]]); try tie(x.index, 1, [.size: v[3]]); try s.export(from: g.archive, to: URL(fileURLWithPath: k), changes: s.doc.changes) }     // to look at in the app
    try s.export(from: g.archive, to: files[1], changes: s.doc.changes); do { let e = try Engine(files[1]); defer { e.stop() }; let x = e.scene, p = try x.page(0); func there(_ n: Node) -> [LayoutGrid] { x.position(s.guid(of: n.index)).map { x.gridsOf($0) } ?? [] }; _ = p; check("saved and opened", there(f) == now() && there(inner)[0].count == 12 && there(f)[0].links == [.count: v[0]], words(there(f))) }
    print("guides with variables: \(good) passed, \(bad) failed"); return bad == 0
  }
}
