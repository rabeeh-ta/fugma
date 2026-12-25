import Foundation
import CoreGraphics

/// Makes a small design with variables of every kind in it and checks what each mode shows, in the page, in component copies and after saving. For figtool.
public enum ModesCheck {
  public static func run(_ dir: URL) throws -> Bool {
    var good = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { good += 1 } else { bad += 1; print("FAIL", w, more()) } }
    let u = dir.appendingPathComponent("modes-\(UUID().uuidString).fig"), v = dir.appendingPathComponent("modes-\(UUID().uuidString).fig"); defer { for f in [u, v] { try? FileManager.default.removeItem(at: f) } }
    try Blank.write(to: u); let g = try Engine(u), s = g.scene, page = try s.page(0); s.shown = page; defer { g.stop() }
    func str(_ t: String) -> Data { var w = Writer(); w.string(t); return w.d }; func any(_ v: Modes.Value) -> [String: Data?] { switch v { case .color(let c): return ["colorValue": encoded(c[0], c[1], c[2], c[3])]; case .number(let d): return ["floatValue": encoded(CGFloat(d))]; case .text(let t): return ["textValue": str(t)]; case .bool(let b): return ["boolValue": Data([b ? 1 : 0])]
      case .link(let g): return ["alias": try? s.rewrite("VariableID", Data([0]), ["guid": encoded(guid: g)])]; case .formula, .motion: return [:] } }
    func data(_ v: Modes.Value, _ kind: Int) throws -> Data { var t = kind; if case .link = v { t = 3 }; return try s.rewrite("VariableData", Data([0]), ["value": s.rewrite("VariableAnyValue", Data([0]), any(v)), "dataType": encoded(t), "resolvedDataType": encoded(kind)]) }
    let root = s.heads[s.pages[0]].parent
    func record(_ type: String, _ name: String, _ up: GUID, _ order: String, _ f: [String: Data?]) throws -> GUID {
      let id = s.fresh(); _ = try s.step { st in let i = s.insert(try s.rewrite("NodeChange", Data([0]), ["guid": encoded(guid: id), "phase": Data([0]), "parentIndex": s.parentField(up, order), "type": encoded(try s.typeID(type)), "name": str(name)].merging(f) { $1 }), Scene.Head(guid: id, parent: up, order: order, type: try s.typeID(type), name: name), st); s.listRecords([i]) }; return id }
    func set(_ name: String, _ modes: [String]) throws -> (GUID, [GUID]) { let ids = modes.map { _ in s.fresh() }
      return (try record("VARIABLE_SET", name, root, "z" + name, ["variableSetModes": encoded(list: try zip(ids, modes).enumerated().map { k, m in try s.rewrite("VariableSetMode", Data([0]), ["id": encoded(guid: m.0), "name": str(m.1), "sortPosition": str(["b", "c", "d"][k])]) })]), ids) }
    func variable(_ name: String, _ set: (GUID, [GUID]), _ kind: Int, _ l: [Modes.Value]) throws -> GUID {
      try record("VARIABLE", name, set.0, name, ["variableSetID": s.rewrite("VariableSetID", Data([0]), ["guid": encoded(guid: set.0)]), "variableResolvedType": encoded(kind), "variableDataValues": s.rewrite("VariableDataValues", Data([0]), ["entries": encoded(list: zip(set.1, l).map { m, v in try s.rewrite("VariableDataValuesEntry", Data([0]), ["modeID": encoded(guid: m), "variableData": data(v, kind)]) })])]) }
    let light: [CGFloat] = [1, 1, 1, 1], dark: [CGFloat] = [0.125, 0.125, 0.25, 1], red: [CGFloat] = [1, 0, 0, 1], blue: [CGFloat] = [0, 0, 1, 0.5]
    let theme = try set("Theme", ["Light", "Dark"]), size = try set("Size", ["Small", "Large"]), basic = try set("Basic", ["Only"])
    let night = try variable("night", basic, 4, [.color(dark)]), ground = try variable("ground", theme, 4, [.color(light), .link(night)]), accent = try variable("accent", theme, 4, [.color(red), .color(blue)])
    let gap = try variable("gap", size, 1, [.number(10), .number(30)]), letters = try variable("letters", size, 1, [.number(16), .number(32)]), word = try variable("word", size, 2, [.text("Small"), .text("Very large")]), more = try variable("more", size, 0, [.bool(false), .bool(true)]), round = try variable("round", size, 1, [.number(4), .number(12)]), faint = try variable("faint", size, 1, [.number(100), .number(50)])
    func link(_ g: GUID) throws -> Data { try data(.link(g), 4) }
    func paint(_ c: [CGFloat], _ g: GUID) throws -> Data { encoded(list: [try s.rewrite("Paint", Data([0]), ["type": Data([0]), "color": encoded(c[0], c[1], c[2], c[3]), "opacity": encoded(CGFloat(1)), "visible": Data([1]), "blendMode": Data([1]), "colorVar": link(g)])]) }
    func bind(_ l: [(Int, GUID, Int)]) throws -> Data { try s.rewrite("VariableDataMap", Data([0]), ["entries": encoded(list: l.map { f, g, k in try s.rewrite("VariableDataMapEntry", Data([0]), ["variableField": encoded(f), "variableData": data(.link(g), k)]) })]) }
    func patch(_ n: Node, _ f: [String: Data?]) throws { _ = try s.step { st in s.note(n, st); try s.patch(n.index, f) } }
    // A main component that hugs a text and a dot, one copy of it, and a plain frame around everything.
    let frame = try s.create("FRAME", name: "Screen", in: page, frame: CGRect(x: 0, y: 0, width: 400, height: 300)), card = try s.create("SYMBOL", name: "Card", in: frame, frame: CGRect(x: 20, y: 20, width: 200, height: 60))
    var m = TextModel(); m.base.family = Fonts.has("Inter", "Regular") ? "Inter" : "Helvetica"; m.base.size = 16; m.autoSize = 1; m.replace(0..<0, with: "Small", style: 0)
    let text = try s.createText(m, in: card, at: .zero), dot = try s.create("ROUNDED_RECTANGLE", name: "Dot", in: card, frame: CGRect(x: 100, y: 0, width: 20, height: 20)), extra = try s.create("ROUNDED_RECTANGLE", name: "Extra", in: card, frame: CGRect(x: 100, y: 0, width: 24, height: 20))
    try patch(card, ["stackMode": encoded(1), "stackSpacing": encoded(CGFloat(10)), "stackPrimarySizing": encoded(1), "stackCounterSizing": encoded(1), "stackHorizontalPadding": encoded(CGFloat(10)), "stackPaddingRight": encoded(CGFloat(10)), "stackVerticalPadding": encoded(CGFloat(10)), "stackPaddingBottom": encoded(CGFloat(10)), "cornerRadius": encoded(CGFloat(4)), "fillPaints": paint(light, ground), "variableConsumptionMap": bind([(5, gap, 1), (6, gap, 1), (1, round, 1)])])
    try patch(text, ["variableConsumptionMap": bind([(32, letters, 1), (11, word, 2)])]); try patch(dot, ["fillPaints": paint(red, accent), "variableConsumptionMap": bind([(31, faint, 1)])]); try patch(extra, ["visible": Data([0]), "variableConsumptionMap": bind([(10, more, 0)])])
    let r = try s.step { st in let at = "~", id = s.fresh(); var b = try s.copyRecord(of: card.index, named: "Copy"); b = try s.rewrite("NodeChange", b, ["guid": encoded(guid: id), "parentIndex": s.parentField(s.guid(of: frame.index), at), "transform": s.matrix(CGAffineTransform(translationX: 20, y: 160))])
      let i = s.insert(b, Scene.Head(guid: id, parent: s.guid(of: frame.index), order: at, type: try s.typeID("INSTANCE"), name: "Copy"), st); s.listRecords([i]) }; _ = r
    func fresh(_ e: Scene) throws -> Node { e.trim(); return try e.page(0) }
    func state(_ n: Node) -> String { let p = n.p, c = (p.fills?.first).map { q in q.color.map { "\((($0 * 1000).rounded()) / 1000)" }.joined(separator: ",") + "x\(q.opacity)" } ?? "-", z = p.size ?? .zero, t = p.transform ?? .identity
      return "\(p.name ?? "") \(c) \(Int(z.width.rounded()))x\(Int(z.height.rounded())) @\(Int(t.tx.rounded())),\(Int(t.ty.rounded())) r\(p.radii?.first ?? 0) g\(p.gap ?? 0) o\(p.opacity ?? 1) v\(p.visible ?? true) \(p.text ?? "") \(p.glyphs?.count ?? 0)" }
    func all(_ n: Node) -> [String] { [state(n)] + n.children.flatMap(all) }
    let look = s.modes, was = try fresh(s), plain = all(was); s.shown = was; check("nothing on", !look.on)
    func kid(_ p: Node, _ way: Int...) -> Node { way.reduce(p) { $0.children[$1] } }
    // Colours, the second one through another set.
    look.show([theme.0: theme.1[1]]); check("colours only", look.on && !look.numbers); Relook.all(s, was)
    let c = kid(was, 0); check("card is dark", kid(c, 0).p.fills?[0].color == dark, state(kid(c, 0))); check("copy is dark", kid(c, 1).p.fills?[0].color == dark, state(kid(c, 1))); check("dot has the variable's opacity", kid(c, 1, 1).p.fills?[0].color == blue, state(kid(c, 1, 1)))
    let dressed = all(was); check("a page built that way is the same", try all(s.page(0)) == dressed); check("no change to the design", s.doc.edits.count > 0 && look.edited.isEmpty)
    // Numbers, words and switches.
    look.show([size.0: size.1[1]]); check("numbers too", look.numbers); Relook.all(s, was); let l = kid(c, 0), i = kid(c, 1)
    for (n, w) in [(l, "main"), (i, "copy")] { check("\(w): gap, padding and corners", n.p.gap == 30 && n.p.flow?.pads[0] == 30 && n.p.radii?.first == 12, state(n)); check("\(w): words", kid(n, 0).p.text == "Very large" && (kid(n, 0).p.glyphs?.count ?? 0) >= 9, state(kid(n, 0)))
      var m2 = m; m2.replace(0..<5, with: "Very large", style: 0); m2.base.size = 32; let z = TextLayout(m2)?.size ?? .zero; check("\(w): text has the size of large letters", abs((kid(n, 0).p.size?.width ?? 0) - z.width) < 0.1 && abs((kid(n, 0).p.size?.height ?? 0) - z.height) < 0.1, state(kid(n, 0)) + " \(z)")
      check("\(w): opacity and shown", kid(n, 1).p.opacity == 0.5 && kid(n, 2).p.visible == true); check("\(w): fits", abs((n.p.size?.width ?? 0) - (30 + z.width + 30 + 20 + 30 + 24 + 10)) < 0.2, state(n) + " want \(30 + z.width + 114)"); check("\(w): dot moved", abs((kid(n, 1).p.transform?.tx ?? 0) - (60 + z.width)) < 0.2, state(kid(n, 1))) }
    look.show([:]); Relook.all(s, was); check("back to the design", all(was) == plain, "\(zip(all(was), plain).filter { $0 != $1 })"); check("off again", !look.on && !look.numbers)
    // A mode of its own on the frame, on the copy inside it, and taken back.
    let before = s.doc.edits, f = kid(was, 0); let s1 = try look.choose(theme.1[1], for: theme.0, on: [f]); Relook.all(s, was, nodes: [f]); check("frame is dark", all(was).filter { $0.contains("Dot") }.allSatisfy { $0.contains("0.0,0.0,1.0,0.5") }, "\(all(was))")
    if case .some(let l) = look.reach(s1, on: was) { check("reach is the frame", l.count == 1 && l[0] === f) } else { check("reach", false) }
    let s2 = try look.choose(theme.1[0], for: theme.0, on: [kid(f, 1)]); Relook.all(s, was, nodes: [kid(f, 1)]); check("copy is light in a dark frame", kid(f, 1).p.fills?[0].color == light && kid(f, 0).p.fills?[0].color == dark, "\(all(was))"); check("what each says", look.mode(of: theme.0, at: kid(f, 1)) == (theme.1[0], true) && look.mode(of: theme.0, at: kid(f, 0)) == (theme.1[1], false))
    look.show([theme.0: theme.1[0]]); Relook.all(s, was); check("a frame's own mode stays while looking", kid(f, 0).p.fills?[0].color == dark); look.show([:]); Relook.all(s, was)
    // Another change to a dark layer keeps it dark, and gives the same as reading it again.
    let s3 = try s.recorded { try s.edit(kid(f, 0), .opacity(0.5)) }; check("still dark after another change", kid(f, 0).p.fills?[0].color == dark && kid(f, 0).p.opacity == 0.5); check("same as read again", try all(s.page(0)) == all(was))
    let inner = kid(f, 1, 1), s4 = try s.recorded { try s.edit(inner, .opacity(0.25)) }; check("inside the copy", inner.p.opacity == 0.25 && inner.p.fills?[0].color == red, state(inner))
    try s.export(from: g.archive, to: v, changes: s.doc.changes); do { let e = try Engine(v); defer { e.stop() }; let p = try e.scene.page(0); check("saved and opened", all(p) == all(was), "\(zip(all(p), all(was)).filter { $0 != $1 })"); check("on by itself", e.scene.modes.on) }
    for x in [s4, s3, s2, s1] { _ = s.revert(x, g.archive) }; Relook.all(s, was); check("all undone", all(was) == plain && s.doc.edits == before, "\(zip(all(was), plain).filter { $0 != $1 })")
    // Values.
    let green: [CGFloat] = [0, 0.5, 0, 0.25], v1 = try look.assign(.color(green), to: accent, mode: theme.1[0]); Relook.all(s, was); check("a colour changed", kid(f, 0, 1).p.fills?[0].color == green && kid(f, 1, 1).p.fills?[0].color == green, "\(all(was))"); check("only the variable and the note", v1.count == 2)
    let v2 = try look.assign(.number(50), to: gap, mode: size.1[0]); Relook.all(s, was); check("a number changed", kid(f, 1).p.gap == 50 && kid(f, 0).p.gap == 50, "\(all(was))"); let shown = all(was)
    check("the copy grew", (kid(f, 1).p.size?.width ?? 0) > 120, state(kid(f, 1)))
    try s.export(from: g.archive, to: v, changes: s.doc.changes); do { let e = try Engine(v); defer { e.stop() }; let p = try e.scene.page(0); Relook.all(e.scene, p); check("changed values are back", all(p) == shown, "\(zip(all(p), shown).filter { $0 != $1 })") }
    do { _ = try look.assign(.number(1), to: accent, mode: theme.1[0]); check("kinds stay apart", false) } catch { check("kinds stay apart", true) }
    let back2 = s.revert(v2, g.archive), back1 = s.revert(v1, g.archive); Relook.all(s, was); check("values undone", all(was) == plain, "\(zip(all(was), plain).filter { $0 != $1 })")
    _ = s.revert(back1, g.archive); _ = s.revert(back2, g.archive); Relook.all(s, was); check("values redone", all(was) == shown)
    let list = look.groups(items: true); check("the list", list.map(\.name).sorted() == ["Basic", "Size", "Theme"] && list.first { $0.name == "Size" }?.items.count == 6 && list.first { $0.name == "Theme" }?.modes.map(\.name) == ["Light", "Dark"])
    print("made design:", good, "passed,", bad, "failed"); return bad == 0
  }
}
extension FigDocument {
  public func isEdited(_ i: Int) -> Bool { edits[i] != nil }
  public var editedCount: Int { edits.count }
}

extension Scene {
  /// Four variables in a set of their own, for tests: two lengths, one part of a hundred and a colour that is half see-through.
  public func testVariables() throws -> (Step, (small: GUID, large: GUID, faint: GUID, red: GUID)) {
    func word(_ s: String) -> Data { var w = Writer(); w.string(s); return w.d }
    var ids: [GUID] = []; let home = heads[pages[0]].parent
    let s = try step { s in
      let set = fresh(), mode = fresh(), one = try rewrite("VariableSetMode", Data([0]), ["id": encoded(guid: mode), "name": word("Usual"), "sortPosition": word("!")])
      func add(_ type: String, _ g: GUID, _ up: GUID, _ name: String, _ order: String, _ more: [String: Data?]) throws {
        let b = try rewrite("NodeChange", Data([0]), ["guid": encoded(guid: g), "phase": Data([0]), "parentIndex": parentField(up, order), "type": encoded(typeID(type)), "name": word(name)].merging(more) { $1 }); let r = insert(b, Head(guid: g, parent: up, order: order, type: try typeID(type), name: name), s); listRecords([r]) }
      try add("VARIABLE_SET", set, home, "Sizes", "~~", ["variableSetModes": encoded(list: [one])])
      let half = encoded(1.0 as CGFloat, 0, 0, 0.5); for (k, (name, field, kind, d)) in [("small", "floatValue", "FLOAT", encoded(8.0 as CGFloat)), ("large", "floatValue", "FLOAT", encoded(24.0 as CGFloat)), ("faint", "floatValue", "FLOAT", encoded(50.0 as CGFloat)), ("red", "colorValue", "COLOR", half)].enumerated() {
        let g = fresh(); ids.append(g); let v = try rewrite("VariableData", Data([0]), ["value": rewrite("VariableAnyValue", Data([0]), [field: d]), "dataType": enumeration("VariableDataType", kind), "resolvedDataType": enumeration("VariableResolvedDataType", kind)])
        let e = try rewrite("VariableDataValuesEntry", Data([0]), ["modeID": encoded(guid: mode), "variableData": v])
        try add("VARIABLE", g, set, name, "~\(k)", ["variableSetID": rewrite("VariableSetID", Data([0]), ["guid": encoded(guid: set)]), "variableResolvedType": enumeration("VariableResolvedDataType", kind), "variableDataValues": rewrite("VariableDataValues", Data([0]), ["entries": encoded(list: [e])])]) } }
    return (s, (ids[0], ids[1], ids[2], ids[3])) }
}
