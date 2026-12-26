import Foundation
import CoreGraphics

/// Makes variables from nothing in a new design, uses them, saves, opens again, and takes everything back. For figtool.
public enum VariablesCheck {
  /// `keep`: also leaves a new design and one with 3,000 variables in the folder, to open in the app.
  public static func run(_ dir: URL, keep: Bool = false) throws -> Bool {
    if keep { let b = dir.appendingPathComponent("blank.fig"); try Blank.write(to: b); let e = try Engine(b); defer { e.stop() }; let set = try e.scene.modes.addSet("Colours", modes: ["Light", "Dark"]).1; _ = try e.scene.modes.add((0..<3000).map { .init("group \($0 / 20)/colour \($0)", .color, [.color([CGFloat($0 % 256) / 255, CGFloat($0 * 7 % 256) / 255, 0.5, 1])]) }, to: set); try e.scene.export(from: e.archive, to: dir.appendingPathComponent("many.fig"), changes: e.scene.doc.changes) }
    var good = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { good += 1 } else { bad += 1; print("FAIL", w, more()) } }
    func refused(_ w: String, _ f: () throws -> Void) { do { try f(); check(w, false, "was not refused") } catch { check(w, error is Refusal, "\(error)") } }
    let u = dir.appendingPathComponent("vars-\(UUID().uuidString).fig"), v = dir.appendingPathComponent("vars-\(UUID().uuidString).fig"); defer { for f in [u, v] { try? FileManager.default.removeItem(at: f) } }
    try Blank.write(to: u); let g = try Engine(u), s = g.scene, page = try s.page(0), m = s.modes; s.shown = page; defer { g.stop() }
    let box = try s.create("ROUNDED_RECTANGLE", name: "Box", in: page, frame: CGRect(x: 0, y: 0, width: 100, height: 100)), start = s.doc.edits, heads = s.heads.count; try s.export(from: g.archive, to: v, changes: s.doc.changes); let first = try canvas(v)
    var steps: [Step] = [], looks: [String] = []
    func look(_ m: Modes) -> String { m.groups(items: true, empty: true).map { g in g.name + "[" + g.modes.map(\.name).joined(separator: ",") + "] " + g.items.map { "\($0.name)=\($0.values)\($0.note)" }.joined(separator: "; ") }.joined(separator: " | ") }
    looks.append(look(m)); func did<T>(_ r: (Step, T)) -> T { steps.append(r.0); looks.append(look(m)); return r.1 }; func did(_ r: Step) { steps.append(r); looks.append(look(m)) }
    // Sets, modes and variables of every kind.
    let theme = did(try m.addSet("Theme", modes: ["Light"])), light = m.modes(of: theme)[0].id; check("an empty set is there", m.groups(items: true, empty: true).map(\.name) == ["Theme"] && m.groups(items: true).isEmpty)
    let red: [CGFloat] = [1, 0, 0, 1], blue: [CGFloat] = [0, 0, 1, 0.5], green: [CGFloat] = [0, 0.5, 0, 1]
    let made = did(try m.add([.init("base/red", .color, [.color(red)], note: "For warnings"), .init("base/blue", .color, [.color(blue)]), .init("gap", .number, [.number(1)]), .init("word", .text, [.text("One")]), .init("more", .bool)], to: theme)); let (r, b, gap, word, more) = (made[0], made[1], made[2], made[3], made[4])
    func item(_ g: GUID) -> Modes.Item? { m.groups(items: true, empty: true).flatMap(\.items).first { $0.id == g } }
    check("all kinds", [r, b, gap, word, more].map { item($0)?.kind } == [.color, .color, .number, .text, .bool]); check("values", [r, b, gap, word, more].map { item($0)?.values[0] } == [.color(red), .color(blue), .number(1), .text("One"), .bool(false)]); check("a description", item(r)?.note == "For warnings")
    let dark = did(try m.addMode("Dark", to: theme)); check("a new mode has the values of the first", item(gap)?.values == [.number(1), .number(1)] && item(b)?.values == [.color(blue), .color(blue)])
    // Following others.
    let accent = did(try m.add([.init("accent", .color, [.link(r), .link(b)])], to: theme))[0]; check("follows", m.shown(accent, set: theme, mode: light) == .color(red) && m.shown(accent, set: theme, mode: dark) == .color(blue))
    let second = did(try m.addSet("Second", modes: ["A", "B", "C"])), twice = did(try m.add([.init("twice", .color, [.link(accent)])], to: second))[0]
    refused("no circle") { _ = try m.assign(.link(twice), to: accent, mode: light) }; refused("not itself") { _ = try m.assign(.link(accent), to: accent, mode: light) }; refused("not another kind") { _ = try m.assign(.link(gap), to: accent, mode: light) }; refused("no second one of a name") { _ = try m.add([.init("gap", .number)], to: theme) }
    refused("the last mode stays") { let q = try m.addSet("x"); defer { _ = s.revert(q.0, g.archive) }; _ = try m.delete(mode: m.modes(of: q.1)[0].id, of: q.1) }; refused("marks in names") { _ = try m.add([.init("a.b", .number)], to: theme) }; check("refusals changed nothing", look(m) == looks.last)
    let ids = (m.nextID(), m.nextID()); refused("no circle among new ones") { _ = try m.add([.init("p", .number, [.link(ids.1)], id: ids.0), .init("q", .number, [.link(ids.0)], id: ids.1)], to: theme) }; check("that left nothing", look(m) == looks.last)
    did(try m.assign(.number(1), to: gap, mode: dark)); did(try m.assign(.number(1.5), to: gap, mode: dark)); check("a number in one mode", item(gap)?.values == [.number(1), .number(1.5)])
    // A layer that uses one.
    did(try s.recorded { try s.edit(box, .fill([0.5, 0.5, 0.5])) }); did(try s.recorded { try s.edit(box, .paint(.fills, .follow(0, twice))) })
    func shows(_ n: Node, _ c: [CGFloat]) -> Bool { guard let p = n.p.fills?.first else { return false }; let a = p.color[3] * p.opacity; return zip(p.color, c).prefix(3).allSatisfy { abs($0 - $1) < 0.002 } && abs(a - c[3]) < 0.002 }
    func text(_ n: Node) -> String { "\(n.p.fills?.first.map { "\($0.color) \($0.opacity)" } ?? "none")" }
    check("tied", shows(box, red), text(box)); m.show([theme: dark]); Relook.all(s, page); check("another mode", shows(box, blue), text(box)); m.show([:]); Relook.all(s, page)
    did(try m.assign(.color(green), to: r, mode: light)); Relook.all(s, page); check("the layer has the new value", shows(box, green), text(box)); did(try m.choose(dark, for: theme, on: [page])); Relook.all(s, page); check("the page in the dark mode", shows(box, blue), text(box))
    // Shadow, stroke and gradient.
    did(try s.recorded { try s.edit(box, .effect(.add(1))) }); did(try s.recorded { try s.edit(box, .effect(.follow(0, b))) }); check("a shadow", (box.p.effects?.first).map { zip($0.color, blue).allSatisfy { abs($0 - $1) < 0.002 } } ?? false, "\(box.p.effects?.first?.color ?? [])")
    did(try s.recorded { try s.edit(box, .paint(.strokes, .add)); try s.edit(box, .paint(.strokes, .follow(0, r))) }); check("a stroke", (box.p.strokes?.first?.color).map { zip($0, red).allSatisfy { abs($0 - $1) < 0.002 } } ?? false, "\(box.p.strokes?.first?.color ?? [])")
    did(try s.recorded { try s.edit(box, .paint(.strokes, .kind(0, 1))); try s.edit(box, .paint(.strokes, .followStop(0, 0, b))) }); check("a colour of a gradient", (box.p.strokes?.first?.stops.first?.0).map { zip($0, blue).allSatisfy { abs($0 - $1) < 0.002 } } ?? false)
    // Names and order.
    did(try m.rename([gap: "space/gap", word: "space / word"])); check("renamed", item(gap)?.name == "space/gap" && item(word)?.name == "space/word"); did(try m.rename(set: theme, to: "Look")); did(try m.rename(mode: dark, of: theme, to: "Night"))
    func order() -> [String] { m.groups(items: true, empty: true).first { $0.id == theme }!.items.map(\.name) }; did(try m.move([more], after: nil)); check("moved to the front", order().first == "more", "\(order())"); did(try m.move([more, r], after: b)); check("moved behind", order() == ["base/blue", "more", "base/red", "space/gap", "space/word", "accent"], "\(order())")
    let copy = did(try m.duplicate(r)); check("a copy behind it", order().prefix(4) == ["base/blue", "more", "base/red", "base/red 2"] && item(copy)?.values == item(r)?.values); did(try m.move(set: second, before: theme)); check("sets in another order", m.groups(items: true, empty: true).map(\.name) == ["Second", "Look"])
    do { func sets() -> [String] { m.groups(items: true, empty: true).map(\.name) }; let ids = m.groups(items: true, empty: true).map { ($0.id, $0.name) }, st = try m.order(sets: ids.sorted { $0.1 < $1.1 }.map(\.0)); check("sets by name", sets() == ["Look", "Second"], "\(sets())"); _ = s.revert(st, g.archive); check("sets as they were", sets() == ["Second", "Look"], "\(sets())") }
    did(try m.move(mode: dark, of: theme, to: 0)); Relook.all(s, page); check("another first mode", m.modes(of: theme).map(\.name) == ["Night", "Light"] && item(gap)?.values == [.number(1.5), .number(1)]); did(try m.describe(gap, "Between things")); check("described", item(gap)?.note == "Between things")
    // Saved and opened.
    let shown = look(m), fill = text(box); try s.export(from: g.archive, to: v, changes: s.doc.changes); do { let e = try Engine(v); defer { e.stop() }; let p = try e.scene.page(0); Relook.all(e.scene, p); check("saved and opened", look(e.scene.modes) == shown, "\(look(e.scene.modes))\nwant \(shown)"); check("the layer too", text(p.children[0]) == fill, text(p.children[0]) + " want " + fill)
      func names(_ g: GUID) throws -> [String] { try e.scene.parts("NodeChange", e.scene.doc.bytes(e.scene.byGUID[g]!)).map(\.name) }
      let base: Set<String> = ["guid", "phase", "parentIndex", "type", "name", "isPublishable", "version", "userFacingVersion"], ofSet = try names(theme), ofOne = try names(b)
      check("fields of a set", Set(ofSet) == base.union(["variableSetModes", "isCollectionExtendable"]), "\(ofSet)"); check("fields of a variable", Set(ofOne) == base.union(["sortPosition", "variableSetID", "variableResolvedType", "variableDataValues", "variableScopes"]), "\(ofOne)")
      check("both on the hidden page", e.scene.heads[e.scene.byGUID[b]!].parent == e.scene.heads[e.scene.byGUID[theme]!].parent && e.scene.title(e.scene.byGUID[e.scene.heads[e.scene.byGUID[b]!].parent]!) == "Internal Only Canvas") }
    // Taking away.
    did(try m.delete([more, word])); check("two gone", order() == ["base/blue", "base/red", "base/red 2", "space/gap", "accent"], "\(order())"); did(try m.delete(mode: dark, of: theme)); Relook.all(s, page); check("a mode gone", m.modes(of: theme).map(\.name) == ["Light"] && item(gap)?.values == [.number(1)]); check("the layer shows the mode that is left", shows(box, green), text(box))
    did(try m.delete(set: second)); check("a set gone", m.groups(items: true, empty: true).map(\.name) == ["Look"]); Relook.all(s, page); check("the layer keeps its colour", shows(box, green), text(box)); did(try s.recorded { try s.edit(box, .paint(.fills, .follow(0, nil))) }); check("let go", box.p.fills?[0].colorVar == nil && shows(box, green), text(box))
    // Back and forth, each step by itself.
    var back: [Step] = []; for k in steps.indices.reversed() { back.append(s.revert(steps[k], g.archive)); check("undo \(k)", look(m) == looks[k], "\(look(m))\nwant \(looks[k])") }
    check("records as at the start", s.doc.edits.filter { $0.key < heads } == start && s.doc.edits.filter { $0.key >= heads }.allSatisfy { $0.value.isEmpty })
    try s.export(from: g.archive, to: v, changes: s.doc.changes); check("the same bytes in the file", try canvas(v) == first)
    for (k, b) in back.reversed().enumerated() { _ = s.revert(b, g.archive); check("redo \(k)", look(m) == looks[k + 1], "\(look(m))\nwant \(looks[k + 1])") }
    print("variables from nothing:", good, "passed,", bad, "failed"); return try big(dir) && bad == 0 }

  /// The design inside a file. Around it are a date and a picture, which are new each time.
  private static func canvas(_ u: URL) throws -> Data { try Archive(u).read("canvas.fig") ?? Data() }
  /// How long things take with thousands of variables. The limits are far above what they should be, for slow computers.
  private static func big(_ dir: URL) throws -> Bool {
    let u = dir.appendingPathComponent("vars-\(UUID().uuidString).fig"); defer { try? FileManager.default.removeItem(at: u) }; try Blank.write(to: u); let g = try Engine(u), s = g.scene, m = s.modes; defer { g.stop() }; s.shown = try s.page(0); var ok = true
    func timed<T>(_ w: String, _ f: () throws -> T) rethrows -> T { let t = DispatchTime.now().uptimeNanoseconds, r = try f(), d = Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6; print(String(format: "  %@: %.1f ms", w, d)); if d > 2000 { ok = false }; return r }
    let set = try m.addSet("Big", modes: ["Light", "Dark"]).1, ids = try timed("3,000 variables made") { try m.add((0..<3000).map { .init("group \($0 / 20)/colour \($0)", .color, [.color([CGFloat($0 % 256) / 255, 0, 0, 1])]) }, to: set).1 }
    _ = timed("the list") { m.groups(items: true) }; _ = timed("the list again") { m.groups(items: true) }
    for k in 0..<2 { _ = try timed("one value") { try m.assign(.color([0, 1, 0, 1]), to: ids[1500 + k], mode: m.modes(of: set)[0].id) } }; _ = try timed("one more") { try m.add([.init("one more", .number)], to: set) }; _ = try timed("a name") { try m.rename([ids[7]: "other"]) }; _ = try timed("a move") { try m.move([ids[7]], after: ids[2000]) }
    let mode = try timed("a mode") { try m.addMode("Third", to: set).1 }; _ = try timed("a mode gone") { try m.delete(mode: mode, of: set) }; let gone = try timed("the set gone") { try m.delete(set: set) }; _ = timed("and back") { s.revert(gone, g.archive) }; return ok }
}
