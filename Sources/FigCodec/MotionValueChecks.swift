import Foundation
import CoreGraphics

/// Timing and easing variables: read, shown, taken along and left as they are. For figtool.
/// They are put in as the schema describes them, as no real file with one was there to compare with.
public enum MotionValueChecks {
  public static func run(_ dir: URL) throws -> Bool {
    var good = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { good += 1 } else { bad += 1; print("FAIL", w, more()) } }
    func refused(_ w: String, _ f: () throws -> Void) { do { try f(); check(w, false, "was not refused") } catch { check(w, error is Refusal, "\(error)") } }
    let files = (0..<3).map { _ in dir.appendingPathComponent("motion-\(UUID().uuidString).fig") }; defer { for f in files { try? FileManager.default.removeItem(at: f) } }
    try Blank.write(to: files[0]); let g = try Engine(files[0]), s = g.scene, page = try s.page(0), m = s.modes; s.shown = page; defer { g.stop() }
    func all() -> [Int: Data] { s.doc.edits.filter { !$0.value.isEmpty } }
    func whole(_ w: String, _ f: () throws -> Step) throws { let was = all(), st = try f(), now = all(); check(w + ": changes something", now != was); let back = s.revert(st, g.archive); check(w + ": one undo", all() == was); _ = s.revert(back, g.archive); check(w + ": done again", all() == now) }
    check("a new design can have them", m.knows(.timing) && m.knows(.easing)); guard m.knows(.timing), m.knows(.easing) else { print("motion values: \(good) passed, \(bad) failed"); return false }

    let set = try m.addSet("Motion", modes: ["Calm", "Quick"]).1, two = m.modes(of: set), v = try m.add([.init("fast", .number, [.number(200), .number(100)]), .init("move/in", .number), .init("move/out", .number), .init("plain", .number, [.number(3)])], to: set).1
    func data(_ any: [String: Data], _ type: String) throws -> Data { try m.full("VariableData", ["value": m.full("VariableAnyValue", any), "dataType": s.enumeration("VariableDataType", type), "resolvedDataType": s.enumeration("VariableResolvedDataType", type)]) }
    func curve(_ name: String, _ more: Data? = nil) throws -> Data { var f = ["easingType": s.enumeration("EasingType", name)]; f["easingValue"] = more; return try data(["easingValue": m.full("EasingData", f)], "EASING") }
    /// Makes a variable one of these, in its record.
    func turn(_ id: GUID, _ type: String, _ l: [Data]) throws { let i = s.byGUID[id]!; _ = try m.work { st in try m.amend(i, ["variableResolvedType": s.enumeration("VariableResolvedDataType", type), "variableDataValues": m.full("VariableDataValues", ["entries": encoded(list: try Swift.zip(two, l).map { q, d in try m.full("VariableDataValuesEntry", ["modeID": encoded(guid: q.id), "variableData": d]) })])], st); return [id] } }
    let own = try m.full("TransitionEasingAnyValue", ["bezierEasing": m.full("BezierHandles", ["p1x": encoded(0.2), "p1y": encoded(0.1), "p2x": encoded(0.7), "p2y": encoded(1.3)])])
    let time = try [data(["floatValue": encoded(0.5)], "TIMING"), data(["floatValue": encoded(0.25)], "TIMING")], ease = try [curve("OUT_CUBIC"), curve("CUSTOM_CUBIC", own)], follows = try [data(["alias": m.pointer(v[1])], "ALIAS"), curve("GENTLE_SPRING")]
    try turn(v[0], "TIMING", time); try turn(v[1], "EASING", ease); try turn(v[2], "EASING", follows)
    func item(_ id: GUID, _ q: Modes? = nil) -> Modes.Item? { (q ?? m).groups(items: true, empty: true).flatMap(\.items).first { $0.id == id } }
    func words(_ id: GUID, _ q: Modes? = nil) -> [String] { let q = q ?? m; return item(id, q)?.values.map { $0.map(q.say) ?? "nothing" } ?? [] }
    /// The values as they are in the record.
    func raw(_ id: GUID, _ q: Modes? = nil) throws -> [Data] { let q = q ?? m; return try q.scene.items("VariableDataValuesEntry", q.scene.fields("VariableDataValues", q.scene.own(q.scene.byGUID[id]!)["variableDataValues"] ?? Data([0]))["entries"]).compactMap { try q.scene.fields("VariableDataValuesEntry", $0)["variableData"] } }

    check("their kinds", item(v[0])?.kind == .timing && item(v[1])?.kind == .easing && item(v[2])?.kind == .easing && item(v[3])?.kind == .number); check("a time as it is stored", words(v[0]) == ["0.5", "0.25"], "\(words(v[0]))")
    check("curves by name", words(v[1]) == ["Ease out", "Custom bezier"], "\(words(v[1]))"); check("one that follows another", words(v[2]) == ["move/in", "Gentle"], "\(words(v[2]))"); check("followed to its value", m.shown(v[2], set: set, mode: two[0].id).map(m.say) == "Ease out")
    check("nowhere to choose for", Modes.places(for: .timing).isEmpty && Modes.places(for: .easing).isEmpty); check("not among the words", !m.choices([.text, .number], at: nil).contains { [v[0], v[1], v[2]].contains($0.about.id) }); check("nothing on the page changes with them", { m.on = false; return m.story(v[0])?.text == "0.5" }())

    // What they hold can't be typed, everything around it can be changed.
    refused("a number for a time") { _ = try m.assign(.number(3), to: v[0], mode: two[0].id) }; refused("words for a curve") { _ = try m.assign(.text("Ease in"), to: v[1], mode: two[0].id) }; refused("a new one") { _ = try m.add([.init("x", .timing, [.number(1)])], to: set) }
    refused("a time that follows a curve") { _ = try m.assign(.link(v[1]), to: v[0], mode: two[0].id) }; refused("a time for a curve") { _ = try m.assign(item(v[0])!.values[0]!, to: v[1], mode: two[0].id) }
    let was = try [v[0], v[1], v[2]].map { try raw($0) }; try whole("another name") { try m.rename([v[1]: "move/enter"]) }; try whole("a note") { try m.describe(v[0], "For small things") }; try whole("a new mode") { try m.addMode("Slow", to: set, from: two[1].id).0 }
    check("their values stayed", try [v[0], v[1], v[2]].map { Array(try raw($0).prefix(2)) } == was); check("the new mode has them", words(v[1]) == ["Ease out", "Custom bezier", "Custom bezier"], "\(words(v[1]))"); check("byte for byte", try raw(v[1])[2] == ease[1])

    // Copies in this file.
    var id: GUID = 0; try whole("one again") { let r = try m.duplicate(v[1]); id = r.1; return r.0 }; check("the copy", item(id)?.kind == .easing && words(id) == words(v[1])); check("the copy, byte for byte", try raw(id) == raw(v[1]))
    var other: GUID = 0; try whole("the collection again") { let r = try m.duplicate(set: set); other = r.1; return r.0 }; let l = m.members(other); check("all of it", l.count == 5 && l.map(\.v.kind) == m.members(set).map(\.v.kind)); check("a copy follows the copy", l.first { $0.v.name == "move/out" }.map { words($0.id).first } == "move/enter" && l.first { $0.v.name == "move/out" }?.v.values[0].value == .link(l.first { $0.v.name == "move/enter" }!.id))
    let far = try m.addSet("Elsewhere", modes: ["Quick"]).1; var ids: [GUID] = []; try whole("pasted") { let r = try m.paste(m.copied([v[0], v[1]]), here: true, to: far); ids = r.1; return r.0 }; check("the mode of that name", words(ids[0]) == ["0.25"] && words(ids[1]) == ["Custom bezier"], "\(ids.map { words($0) })"); check("pasted byte for byte", try raw(ids[1]) == [ease[1]])

    // To another design, and saved.
    try Blank.write(to: files[1]); let h = try Engine(files[1]), q = h.scene.modes; defer { h.stop() }; let there = try q.addSet("Motion", modes: ["Calm", "Quick"]).1, came = try q.paste(m.copied([v[0], v[1], v[2]]), here: false, to: there)
    check("in another design", came.1.map { words($0, q) } == [["0.5", "0.25"], ["Ease out", "Custom bezier"], ["move/enter", "Gentle"]], "\(came.1.map { words($0, q) })"); check("the same bytes there", try raw(came.1[1], q) == ease)
    try s.export(from: g.archive, to: files[2]); let o = try Engine(files[2]); defer { o.stop() }; check("saved and opened", try words(v[1], o.scene.modes) == words(v[1]) && raw(v[0], o.scene.modes) == raw(v[0]) && raw(v[2], o.scene.modes) == raw(v[2]))

    // Files of design tokens have no place for them yet.
    let one = try m.files(of: set); check("left out of a mode's file", one.allSatisfy { !String(decoding: $0.data, as: UTF8.self).contains("move") } && String(decoding: one[0].data, as: UTF8.self).contains("plain")); check("left out of tokens", !String(decoding: try m.tokens(of: [set]).data, as: UTF8.self).contains("enter")); refused("nothing else to export") { _ = try m.files(of: far) }

    // On a link: the number and the curve stay as they are stored, and a variable goes when somebody gives another value.
    var a: Node!, b: Node!; _ = try s.recorded { a = try s.create("FRAME", name: "A", in: page, frame: CGRect(x: 0, y: 0, width: 300, height: 300)); b = try s.create("FRAME", name: "B", in: page, frame: CGRect(x: 400, y: 0, width: 300, height: 300)) }
    var act = Link.Action(kind: .go, target: b.index); act.move = "DISSOLVE"; act.time = 0.5; act.curve = "OUT_CUBIC"; let link = try s.changeLink(a, nil, .add(act)).id; _ = try s.changeLink(a, link, .when(.wait, wait: 0.8, keys: []))
    func inside(_ f: (inout Data, inout Data) throws -> Void) throws {
      var e = try s.items("PrototypeInteraction", s.own(a.index)["prototypeInteractions"]), x = try s.fields("PrototypeInteraction", e[0]), l = try s.items("PrototypeAction", x["actions"]); var event = x["event"]!; try f(&event, &l[0]); x = [:]
      e[0] = try s.rewrite("PrototypeInteraction", e[0], ["event": event, "actions": encoded(list: l)]); _ = try s.recorded { s.note(a.index, s.recorder!); try s.patch(a.index, ["prototypeInteractions": encoded(list: e)]) } }
    func tied() throws -> Set<String> { var o = Set<String>(); try inside { e, x in o = Set(try s.fields("PrototypeEvent", e).keys).union(try s.fields("PrototypeAction", x).keys).filter { $0.hasSuffix("Var") } }; return o }
    let every: Set = ["transitionDurationVar", "easingVar", "transitionTimeoutVar"], to = try data(["alias": m.pointer(v[0])], "ALIAS")
    func tie() throws { try inside { e, x in e = try s.rewrite("PrototypeEvent", e, ["transitionTimeoutVar": to]); x = try s.rewrite("PrototypeAction", x, ["transitionDurationVar": to, "easingVar": data(["alias": m.pointer(v[1])], "ALIAS")]) } }
    try tie(); check("on a link", try tied() == every); func now() -> Link.Action? { if case .does(let x)? = s.linkItems(a).first?.steps.first { x } else { nil } }
    check("counted as a use", VariableSearch(s).count()[v[1]].layers == 1); check("the numbers beside them", now()?.time == 0.5 && now()?.curve == "OUT_CUBIC")
    var next = now()!; next.move = "SMART_ANIMATE"; _ = try s.changeLink(a, link, .step(0, next)); check("another movement keeps them", try tied() == every); next.time = 0.9; _ = try s.changeLink(a, link, .step(0, next)); check("another time lets go of the time", try tied() == every.subtracting(["transitionDurationVar"]))
    next.curve = "LINEAR"; _ = try s.changeLink(a, link, .step(0, next)); check("another curve lets go of the curve", try tied() == ["transitionTimeoutVar"]); _ = try s.changeLink(a, link, .when(.wait, wait: 0.8, keys: [])); check("the same delay keeps it", try tied() == ["transitionTimeoutVar"])
    _ = try s.changeLink(a, link, .when(.wait, wait: 2, keys: [])); check("another delay lets go", try tied().isEmpty)
    if let k = ProcessInfo.processInfo.environment["TERN_KEEP"], k.hasSuffix(".fig") { try s.export(from: g.archive, to: URL(fileURLWithPath: k), changes: s.doc.changes) }     // to look at in the app
    print("motion values: \(good) passed, \(bad) failed"); return bad == 0
  }
}
