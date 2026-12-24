import Foundation
import CoreGraphics

/// Formulas, uses, exchanging sets, details and token files: made in a new design, saved, opened again and taken back. For figtool.
public enum VariablesMore {
  public static func run(_ dir: URL) throws -> Bool {
    let told = ProcessInfo.processInfo.environment["VARIABLES_TOLD"] != nil
    var good = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if told { FileHandle.standardError.write(Data((w + "\n").utf8)) }; if b { good += 1 } else { bad += 1; print("FAIL", w, more()) } }
    func refused(_ w: String, _ f: () throws -> Void) { do { try f(); check(w, false, "was not refused") } catch { check(w, error is Refusal, "\(error)") } }
    let u = dir.appendingPathComponent("more-\(UUID().uuidString).fig"), v = dir.appendingPathComponent("more-\(UUID().uuidString).fig"); defer { for f in [u, v] { try? FileManager.default.removeItem(at: f) } }
    try Blank.write(to: u); let g = try Engine(u), s = g.scene, page = try s.page(0), m = s.modes; s.shown = page; defer { g.stop() }
    func near(_ a: [CGFloat], _ b: [CGFloat]) -> Bool { a.count == b.count && zip(a, b).allSatisfy { abs($0 - $1) < 0.003 } }
    func fill(_ n: Node) -> [CGFloat] { guard let p = n.p.fills?.first else { return [] }; return Array(p.color.prefix(3)) + [p.color[3] * p.opacity] }
    func value(_ g: GUID, _ k: Int = 0) -> Modes.Value? { m.groups(items: true).flatMap(\.items).first { $0.id == g }?.values[k] }
    let start = s.doc.edits, heads = s.heads.count; var steps: [Step] = []; func did<T>(_ r: (Step, T)) -> T { steps.append(r.0); return r.1 }; func did(_ r: Step) { steps.append(r) }
    let red: [CGFloat] = [1, 0, 0, 1], blue: [CGFloat] = [0, 0, 1, 1], half: [CGFloat] = [0, 0.5, 0, 0.5]

    // Colours at an opacity.
    let own = did(try m.addSet("Own", modes: ["Light", "Dark"])), light = m.modes(of: own)[0].id, dark = m.modes(of: own)[1].id
    let ids = did(try m.add([.init("base/one", .color, [.color(red), .color(blue)]), .init("base/two", .color, [.color(half)]), .init("faint", .number, [.number(20)])], to: own)), (one, two, faint) = (ids[0], ids[1], ids[2])
    let soft = did(try m.add([.init("soft", .color, [.formula(.tint(.link(one), .number(50)))]), .init("softer", .color, [.formula(.tint(.link(two), .number(50)))]), .init("deep", .color, [.link(one)]), .init("by number", .color, [.formula(.tint(.link(one), .link(faint)))])], to: own)), tint = soft[0], softer = soft[1], deep = soft[2], counted = soft[3]
    func worth(_ g: GUID, _ mode: GUID) -> [CGFloat] { if case .color(let c)? = m.shown(g, set: own, mode: mode) { c } else { [] } }
    check("half of a colour", near(worth(tint, light), [1, 0, 0, 0.5]) && near(worth(tint, dark), [0, 0, 1, 0.5])); check("half of what is see-through already", near(worth(softer, light), [0, 0.5, 0, 0.25])); check("by a number", near(worth(counted, light), [1, 0, 0, 0.2]))
    check("in words", m.about(tint)?.source == "base/one at 50%" && m.about(counted)?.source == "base/one at faint", "\(m.about(tint)?.source ?? "") \(m.about(counted)?.source ?? "")"); check("written the same twice", try m.rewritesSame(tint))
    refused("no circle through a formula") { _ = try m.assign(.formula(.tint(.link(tint), .number(10))), to: one, mode: light) }; refused("an opacity over 100") { _ = try m.assign(.formula(.tint(.link(one), .number(120))), to: two, mode: light) }; refused("only for colours") { _ = try m.assign(.formula(.tint(.link(one), .number(20))), to: faint, mode: light) }
    let box = did(try { var n: Node!; let t = try s.recorded { n = try s.create("ROUNDED_RECTANGLE", name: "Box", in: page, frame: CGRect(x: 0, y: 0, width: 100, height: 100)); try s.edit(n, .paint(.fills, .follow(0, tint))) }; return (t, n!) }())
    check("a layer at half", near(fill(box), [1, 0, 0, 0.5]), "\(fill(box))"); m.show([own: dark]); Relook.all(s, page); check("in the other mode", near(fill(box), [0, 0, 1, 0.5]), "\(fill(box))"); m.show([:]); Relook.all(s, page)
    let green: [CGFloat] = [0, 1, 0, 1]; did(try m.assign(.color(green), to: one, mode: light)); Relook.all(s, page); check("the colour under it changed", near(fill(box), [0, 1, 0, 0.5]), "\(fill(box))")
    did(try m.assign(.formula(.tint(.link(one), .number(30))), to: tint, mode: light)); Relook.all(s, page); check("another opacity", near(fill(box), [0, 1, 0, 0.3]), "\(fill(box))")
    let by = did(try { var n: Node!; let t = try s.recorded { n = try s.create("ROUNDED_RECTANGLE", name: "Counted", in: page, frame: CGRect(x: 200, y: 0, width: 100, height: 100)); try s.edit(n, .paint(.fills, .follow(0, counted))) }; return (t, n!) }())
    did(try m.assign(.number(70), to: faint, mode: light)); Relook.all(s, page); check("the number under it changed", near(fill(by), [0, 1, 0, 0.7]), "\(fill(by))")
    func opened(_ f: (Scene, Node) throws -> Void) throws { try s.export(from: g.archive, to: v, changes: s.doc.changes); let e = try Engine(v); defer { e.stop() }; let p = try e.scene.page(0); Relook.all(e.scene, p); try f(e.scene, p) }
    func named(_ p: Node, _ n: String) -> Node? { var todo = p.children; while let k = todo.popLast() { if k.p.name == n { return k }; todo += k.children }; return nil }
    try opened { e, p in check("saved and opened", near(fill(named(p, "Box")!), [0, 1, 0, 0.3]) && near(fill(named(p, "Counted")!), [0, 1, 0, 0.7]), "\(fill(named(p, "Box")!)) \(fill(named(p, "Counted")!))"); check("the formula too", e.modes.about(tint)?.source == "base/one at 30%") }

    // Words, fonts and switches.
    let more = did(try m.add([.init("title", .text, [.text("Hello"), .text("Good night")]), .init("shown", .bool, [.bool(false), .bool(true)]), .init("size", .number, [.number(30), .number(40)]), .init("font", .text, [.text("Helvetica Neue")]), .init("weight", .text, [.text("Bold")])], to: own)), (title, shown, size, font, weight) = (more[0], more[1], more[2], more[3], more[4])
    var words: Node!; did(try s.recorded { var t = TextModel(); t.base.size = 14; t.autoSize = 1; t.replace(0..<0, with: "Start", style: 0); words = try s.createText(t, in: page, at: CGPoint(x: 0, y: 200)); try s.patch(words.index, ["name": encoded(text: "Words")]); words.p.name = "Words" })
    did(try s.bind([words], Bound.words, to: title)); check("words from a variable", words.p.text == "Hello" && s.bindings(words)[11] == title, "\(words.p.text ?? "")"); did(try s.bind([words], Bound.fontSize, to: size)); did(try s.bind([words], Bound.family, to: font)); did(try s.bind([words], Bound.style, to: weight))
    let t = try s.textModel(words); check("a font and its weight", t.base.family == "Helvetica Neue" && t.base.style == "Bold" && t.base.size == 30, "\(t.base.family) \(t.base.style) \(t.base.size)"); check("all four stay", s.bindings(words) == [11: title, 32: size, 28: font, 29: weight], "\(s.bindings(words))")
    did(try s.bind([by], Bound.visible, to: shown)); check("a switch hides it", by.p.visible == false && s.bindings(by)[10] == shown); refused("a colour for words") { _ = try s.bind([words], Bound.words, to: one) }; refused("words for a box") { _ = try s.bind([box], Bound.words, to: title) }
    m.show([own: dark]); Relook.all(s, page); check("all of it in the other mode", words.p.text == "Good night" && by.p.visible == true, "\(words.p.text ?? "") \(by.p.visible ?? true)"); m.show([:]); Relook.all(s, page)
    try opened { e, p in let w = p.children.first { $0.p.type == "TEXT" }!; check("words saved and opened", w.p.text == "Hello" && e.bindings(w) == s.bindings(words), "\(w.p.text ?? "") \(e.bindings(w))") }
    did(try s.changeText(words) { s in var t = try s.textModel(words); t.replace(0..<1, with: "J", style: 0); try s.write(words, t) }); check("typing lets go of the words only", s.bindings(words) == [32: size, 28: font, 29: weight] && words.p.text == "Jello", "\(s.bindings(words))")

    // What else there is to say about one.
    check("everywhere at first", m.details(one)?.isEverywhere == true && m.offered(one, for: "STROKE")); did(try m.offer([one], in: ["ALL_FILLS"])); check("only for fills", m.offered(one, for: "TEXT_FILL") && !m.offered(one, for: "STROKE")); refused("a colour has no corners") { _ = try m.offer([one], in: ["CORNER_RADIUS"]) }
    did(try m.offer([two], in: [])); check("nowhere", !m.offered(two, for: "FRAME_FILL") && m.details(two)?.scopes == []); did(try m.code(one, "WEB", "--one")); did(try m.code(one, "iOS", "Color.one")); check("names in code", m.details(one)?.code == ["WEB": "--one", "iOS": "Color.one"]); did(try m.code(one, "iOS", "")); check("one taken away", m.details(one)?.code == ["WEB": "--one"])
    did(try m.hide([one], true)); check("hidden", m.details(one)?.hidden == true); did(try m.describe(one, "First")); let f = try s.own(s.byGUID[one]!); check("described in both places", f["description"] == f["symbolDescription"] && m.details(one)?.note == "First")
    let again = did(try m.duplicate(one)); check("a copy has all of it", m.details(again) == m.details(one)); did(try m.delete([again]))
    let set2 = did(try m.duplicate(set: own)), l2 = m.members(set2), new = Dictionary(uniqueKeysWithValues: l2.map { ($0.v.name, $0.id) }); check("a second set", m.name(set2) == "Own 2" && l2.map(\.v.name) == m.members(own).map(\.v.name) && m.modes(of: set2).map(\.name) == ["Light", "Dark"]); check("follows inside itself", value(new["soft"]!)?.leads == [new["base/one"]!] && m.details(new["base/one"]!) == m.details(one))

    // Uses.
    var main: Node!, copy: Node!; did(try s.recorded { main = try s.create("FRAME", name: "Main", in: page, frame: CGRect(x: 400, y: 0, width: 200, height: 200)); let k = try s.create("ROUNDED_RECTANGLE", name: "Part", in: main, frame: CGRect(x: 10, y: 10, width: 50, height: 50)); try s.edit(k, .paint(.fills, .follow(0, one))) })
    main = did(try s.makeComponent([main])); copy = did(try s.placeCopy(of: main.index, in: page, at: CGPoint(x: 700, y: 0)))
    func tally() -> UseTally { VariableSearch(s).count() }; var n = tally(); check("counted", n[one].layers == 1 && n[one].changes == 0 && n[one].variables == 3 && n[tint].layers == 1 && n[title].none, "\(n[one]) \(n[tint]) \(n[title])")
    did(try s.recorded { try s.edit(copy.children[0], .paint(.fills, .follow(0, tint))) }); n = tally(); check("a change in a copy", n[tint].layers == 1 && n[tint].changes == 1, "\(n[tint])"); check("a set counts a layer once", n.ofSet(own).layers == 4 && n.ofSet(own).changes == 1, "\(n.ofSet(own))")
    let found = VariableSearch(s).find([tint]), where0 = s.layers(found, on: page); check("found on the page", Set(where0.map { $0.p.name ?? "" }) == ["Box", "Part"] && where0.count == 2 && where0.contains { $0 === copy.children[0] }, "\(where0.map { $0.p.name ?? "" })")

    // One set for another.
    let match = m.match(own, set2); check("all names match", match.count == m.members(own).count && match.missing.isEmpty && match.differ == 0, "\(match.count) \(match.missing) \(match.differ)")
    did(try m.assign(.color([1, 1, 0, 1]), to: new["base/one"]!, mode: m.modes(of: set2)[0].id)); did(try m.rename([new["title"]!: "heading"])); did(try m.choose(dark, for: own, on: [copy])); Relook.all(s, page); let other = m.match(own, set2); check("one doesn't", other.missing == ["title"] && other.differ >= 4, "\(other.missing) \(other.differ)")
    let before = s.doc.edits, was = tally(), swap = try VariableSwap(s, other); try swap.run(); try swap.finish(); swap.tell(); check("said the way the list says it", swap.uses.onPages == was.ofSet(own).onPages && swap.left.none, "\(swap.uses) \(swap.left) \(was.ofSet(own))"); let step = try s.apply(swap); Relook.all(s, page); n = tally()
    check("everything moved", n.ofSet(own).onPages == 0 && n[new["soft"]!].layers == was[tint].layers && n[new["soft"]!].changes == was[tint].changes, "\(n.ofSet(own)) \(n[new["soft"]!])"); check("the layers show it", near(fill(box), [1, 1, 0, 0.3]) && near(fill(main.children[0]), [1, 1, 0, 1]), "\(fill(box)) \(fill(main.children[0]))")
    check("the same mode of the other set", copy.p.modes?[set2] == m.modes(of: set2)[1].id && near(fill(copy.children[0]), [0, 0, 1, 0.5]), "\(copy.p.modes ?? [:]) \(fill(copy.children[0]))"); check("the numbers of a text", s.bindings(words)[32] == new["size"]!)
    try opened { e, p in check("saved and opened after it", near(fill(named(p, "Box")!), [1, 1, 0, 0.3]) && VariableSearch(e).count().ofSet(own).onPages == 0, "\(fill(named(p, "Box")!))") }
    let back = s.revert(step, g.archive); Relook.all(s, page); check("one step back", s.doc.edits == before && near(fill(box), [0, 1, 0, 0.3]), "\(fill(box))"); _ = s.revert(back, g.archive); Relook.all(s, page); check("and forth", near(fill(box), [1, 1, 0, 0.3]) && tally().ofSet(own).onPages == 0); steps.append(step)
    refused("nothing in common") { _ = try VariableSwap(s, m.match(own, own)) }

    // Token files.
    let file = try m.tokens(of: [own, set2]).data, text = String(decoding: file, as: UTF8.self); check("a token file", text.contains("\"$type\": \"color\"") && text.contains("{Own.base.one}") && text.contains("--one"), String(text.prefix(600)))
    let e = try Engine(u); defer { e.stop() }; let q = e.scene.modes, r = try TokenFile([("x.json", file)]).apply(to: q); check("read into an empty design", r.sets.count == 2 && r.made == m.members(own).count + l2.count && r.lost == 0, "\(r)")
    func all(_ m: Modes) -> String { m.groups(items: true).map { g in "\(g.name) \(g.modes.map(\.name)) " + g.items.map { v in let d = m.details(v.id)!; return "\(v.name) \(v.values.map { $0.map(m.say) ?? "-" }) \(v.note) \(d.scopes) \(d.code) \(d.hidden)" }.joined(separator: "\n") }.joined(separator: "\n") }
    check("everything came along", all(q) == all(m), "\(all(q))\nwant\n\(all(m))"); check("the same file again", try q.tokens(of: r.sets).data == file); _ = e.scene.revert(r.step); check("taken back", q.groups(items: true, empty: true).isEmpty)
    let alone = try TokenFile([("Theme.json", try m.tokens(of: [set2]).data)]).apply(to: m, into: set2); check("nothing new in the same set", alone.made == 0 && alone.changed == 0 && alone.step.isEmpty, "\(alone.made) \(alone.changed)")
    let w3c = """
    {"space":{"$type":"dimension","s":{"$value":{"value":4,"unit":"px"}},"m":{"$value":"1.5rem"},"l":{"$value":"{space.s}"}},"brand":{"$type":"color","$root":{"$value":"#ff8000"},"soft":{"$value":{"colorSpace":"srgb","components":[1,0.5,0],"alpha":0.5}},"alias":{"$value":"{brand.$root}"}},"on":{"$type":"boolean","$value":true},"face":{"$type":"fontFamily","$value":["Inter","Arial"]},"shadow":{"$type":"shadow","$value":{}},"lost":{"$type":"color","$value":"{no.where}"}}
    """
    let tf = try TokenFile([("Brand.tokens.json", Data(w3c.utf8))]), k = try tf.apply(to: q), items = q.groups(items: true).first?.items ?? []; func it(_ n: String) -> Modes.Value? { items.first { $0.name == n }?.values[0] }
    check("tokens of others", tf.skipped == ["shadow"] && k.made == 9 && k.lost == 1 && q.name(k.sets[0]) == "Brand" && it("space/s") == .number(4) && it("space/m") == .number(24) && it("on") == .bool(true) && it("face") == .text("Inter"), "\(tf.skipped) \(k) \(items)"); check("links in them", it("brand/alias")?.leads.first == items.first { $0.name == "brand" }?.id && it("space/l")?.leads.count == 1); check("in their order", items.prefix(4).map(\.name) == ["space/s", "space/m", "space/l", "brand"], "\(items.map(\.name))")
    let two2 = try TokenFile([("Day.tokens.json", Data("{\"a\":{\"$type\":\"number\",\"$value\":1}}".utf8)), ("Night.tokens.json", Data("{\"a\":{\"$type\":\"number\",\"$value\":2}}".utf8))]).apply(to: q); check("a file for each mode", q.modes(of: two2.sets[0]).map(\.name) == ["Day", "Night"] && q.members(two2.sets[0]).first?.v.values.map(\.value) == [.number(1), .number(2)])
    refused("not JSON") { _ = try TokenFile([("x.json", Data("{\"a\":".utf8))]) }; refused("no tokens") { _ = try TokenFile([("x.json", Data("{\"a\":1}".utf8))]) }; refused("too deep") { _ = try TokenValue(Data(String(repeating: "[", count: 5000).utf8)) }

    // All of it back.
    for t in steps.reversed() { _ = s.revert(t, g.archive) }; check("records as at the start", s.doc.edits.filter { $0.key < heads } == start && s.doc.edits.filter { $0.key >= heads }.allSatisfy { $0.value.isEmpty })
    print("more of variables:", good, "passed,", bad, "failed"); return bad == 0 }

  /// On a real design, without writing to it: counts, finds, exchanges a set and compares every record that shouldn't change.
  public static func real(_ file: URL) throws -> Bool {
    var bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { print(b ? "ok  " : "FAIL", w, b ? "" : more()); if !b { bad += 1 } }
    func ms(_ t: Date) -> String { String(format: "%.0f ms", Date().timeIntervalSince(t) * 1000) }; func memory() -> Int { var i = task_vm_info_data_t(), c = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4); _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(c)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &c) } }; return Int(i.phys_footprint >> 20) }
    let g = try Engine(file); defer { g.stop() }; let s = g.scene, m = s.modes; var t = Date(); let sets = m.groups(items: true, empty: true); print("sets read in", ms(t), "memory", memory(), "MB")
    t = Date(); let search = VariableSearch(s); print("ready to search in", ms(t)); t = Date(); let n = search.count(); print("counted in", ms(t), "memory", memory(), "MB"); t = Date(); _ = VariableSearch(s).count(); print("again in", ms(t))
    for (i, x) in sets.enumerated() { let c = n.ofSet(x.id), used = x.items.filter { !n[$0.id].none }.count; print("  set", i, x.library ? "library" : "own", x.items.count, "variables,", used, "used,", c.layers, "layers,", c.changes, "in copies,", c.away, "out of sight,", c.styles, "styles,", c.variables, "variables") }
    // Counted a second time from whole records.
    var slow: [GUID: Int] = [:]; let ids = Dictionary(uniqueKeysWithValues: s.varKeys.map { ($0.value, Data($0.key.utf8)) }), few = sets.flatMap(\.items).filter { n[$0.id].layers + n[$0.id].changes + n[$0.id].away > 0 && ids[$0.id] != nil }.prefix(12)
    for v in few { var c = 0; for i in s.doc.nodes.indices where s.doc.message.range(of: ids[v.id]!, in: s.doc.nodes[i]) != nil { c += 1 }; slow[v.id] = c }; check("nothing counted where the key doesn't stand", few.allSatisfy { v in let u = n[v.id]; return u.layers + u.away <= slow[v.id]! })
    for (i, x) in sets.enumerated() where n.ofSet(x.id).onPages > 0 { let l = m.partners(of: x.id).map { q in "set \(sets.firstIndex { $0.id == q.set } ?? -1): \(q.match.count), \(q.match.differ) differ" }; print("  set", i, "has names in common with", l.isEmpty ? "none" : l.joined(separator: "; ")) }
    guard let pair = sets.enumerated().flatMap({ i, x in m.partners(of: x.id).map { (x.id, $0.set, $0.match, i) } }).filter({ n.ofSet($0.0).layers + n.ofSet($0.0).away > 0 }).max(by: { ($0.2.count, n.ofSet($0.0).away) < ($1.2.count, n.ofSet($1.0).away) }) else { print("no two sets with the same names"); return bad == 0 }
    t = Date(); let w = try VariableSwap(s, pair.2); print("set", pair.3, "for another:", pair.2.count, "match,", pair.2.missing.count, "don't,", pair.2.differ, "differ, set up in", ms(t)); t = Date(); try w.run(); print("worked out in", ms(t)); t = Date(); try w.finish(); print("colours in", ms(t)); w.tell()
    t = Date(); let step = try s.apply(w); print("put in place in", ms(t), w.records, "records, memory", memory(), "MB"); let now = VariableSearch(s).count(), gone = pair.2.pairs.keys.filter { now[$0].layers + now[$0].changes + now[$0].away + now[$0].styles > 0 }
    check("none left behind", gone.isEmpty, "\(gone.count)"); check("all arrived", pair.2.pairs.allSatisfy { a, b in now[b].away >= n[a].away && now[b].styles >= n[a].styles }); check("every record can be read", s.doc.edits.allSatisfy { i, d in d.isEmpty || (try? s.fields("NodeChange", d)) != nil })
    t = Date(); _ = s.revert(step, g.archive); print("back in", ms(t)); check("nothing left changed", s.doc.edits.isEmpty, "\(s.doc.edits.count)"); let back = VariableSearch(s).count(); check("counts as before", back.variables == n.variables && back.sets == n.sets)
    // What the panel asks about a selection, for texts deep in copies.
    let sized = s.pages.indices.map { k in (k, s.everything(in: s.pages[k]).count) }.filter { $0.1 < 60_000 }, last = sized.max { $0.1 < $1.1 }?.0 ?? 0, small = try s.page(last); var deep: [Node] = [], todo = small.children; while deep.count < 20, let n = todo.popLast() { if n.p.type == "TEXT", n.insideInstance { deep.append(n) }; todo += n.children }
    t = Date(); for n in deep { _ = s.bindings(n) }; print("links of", deep.count, "texts in copies in", ms(t)); let hits = VariableSearch(s).find(Set(sets.max { n.ofSet($0.id).onPages < n.ofSet($1.id).onPages }!.items.map(\.id))).filter { $0.page == last }; t = Date(); let nodes = s.layers(hits, on: small); print("found", nodes.count, "of", hits.count, "layers on one page in", ms(t))
    let made = try m.tokens(of: sets.map(\.id)); let read = try TokenFile([("x.json", made.data)]), want = sets.reduce(0) { $0 + $1.items.count }; check("tokens written and read", read.count + read.skipped.count == want, "\(read.count) and \(read.skipped.count) left out of \(want)")
    // Names are private, so only their shape is told.
    for (k, x) in sets.enumerated() { var seen = Set<String>(); for v in x.items { let n = v.name.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "/"); if !seen.insert(n).inserted { print("  a name twice in set", k, String(n.map { $0.isLetter ? "x" : $0 })) } } }; return bad == 0 }
}
