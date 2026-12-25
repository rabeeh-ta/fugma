import Foundation
import CoreGraphics
import FigCodec

/// figtool folder tokentest : one mode of a collection into a file and out of one, collections made from files, and which numbers are offered for the opacity of a color.
func tokenTest(_ dir: URL) throws -> Bool {
  setvbuf(stdout, nil, _IOLBF, 0); var ok = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { ok += 1 } else { bad += 1; print("FAIL", w, more()) } }
  func refused(_ w: String, _ f: () throws -> Void) { do { try f(); check(w + ": refused", false) } catch { check(w, error is Refusal, "\(error)") } }
  let fm = FileManager.default; try fm.createDirectory(at: dir, withIntermediateDirectories: true); let u = dir.appendingPathComponent("tokens.fig"), v = dir.appendingPathComponent("tokens-out.fig"), z = dir.appendingPathComponent("tokens.zip"); defer { for x in [u, v, z] { try? fm.removeItem(at: x) } }
  try Blank.write(to: u); let g = try Engine(u), s = g.scene, m = s.modes; defer { g.stop() }; s.shown = try s.page(0); let start = s.doc.edits, heads = s.heads.count; var steps: [Step] = []
  func did<T>(_ r: (Step, T)) -> T { steps.append(r.0); return r.1 }; func did(_ r: Step) { steps.append(r) }
  func hex(_ c: [CGFloat]) -> String { c.map { String(format: "%02x", Int(($0 * 255).rounded())) }.joined() }
  /// All of a collection in words, links by name.
  func look(_ m: Modes, _ set: GUID) -> [String] {
    let all = m.groups(items: true, empty: true), names = Dictionary(all.flatMap { g in g.items.map { ($0.id, g.name + ":" + $0.name) } }, uniquingKeysWith: { a, _ in a })
    func say(_ v: Modes.Value?) -> String { switch v { case .color(let c)?: "#" + hex(c); case .number(let d)?: "\(Float(d))"; case .text(let t)?: "'\(t)'"; case .bool(let b)?: "\(b)"; case .link(let g)?: "@" + (names[g] ?? "gone"); case .formula(let f)?: f.tint.map { say($0.color) + "%" + say($0.percent) } ?? "?"; case .motion?, nil: "none" } }
    guard let g = all.first(where: { $0.id == set }) else { return ["gone"] }; return [g.name + " " + g.modes.map(\.name).joined(separator: "|")] + g.items.map { v in "\(v.name) \(v.kind) " + v.values.map(say).joined(separator: "|") } }
  func line(_ set: GUID, _ n: String, _ m2: Modes? = nil) -> String { look(m2 ?? m, set).first { $0.hasPrefix(n + " ") } ?? "none" }
  /// Does something, takes it back and does it again.
  func whole(_ w: String, _ set: GUID, _ f: () throws -> Step) throws { let was = look(m, set), st = try f(), now = look(m, set); check(w + ": changes something", now != was); let back: Step = s.revert(st, g.archive); check(w + ": one undo", look(m, set) == was, "\(look(m, set))\n\(was)"); steps.append(s.revert(back, g.archive)); check(w + ": done again", look(m, set) == now) }
  func file(_ n: String, _ t: String) throws -> ModeFile { try ModeFile(n, Data(t.utf8)) }
  func id(_ g: GUID) -> String { "\(g >> 32):\(g & 0xffffffff)" }

  // What is written
  let base = did(try m.addSet("Base", modes: ["Mode 1"])), b0 = m.modes(of: base)[0].id, look0 = did(try m.addSet("Theme", modes: ["Light", "Dark/Dim"])), light = m.modes(of: look0)[0].id, dark = m.modes(of: look0)[1].id
  let bi = did(try m.add([.init("gray/900", .color, [.color([CGFloat(Float(0.1)), CGFloat(Float(0.2)), 1, CGFloat(Float(0.8))])]), .init("half", .number, [.number(40)]), .init("size", .number, [.number(4.2)])], to: base)), (gray, half) = (bi[0], bi[1])
  let ti = did(try m.add([.init("bg/page", .color, [.link(gray), .color([1, 1, 1, 1])], note: "Behind \"all\""), .init("bg/card", .color, [.color([1, 0, 0, 1]), .color([0, 0, 0, 1])]), .init("card", .color, []), .init("on", .bool, [.bool(true), .bool(false)]), .init("word", .text, [.text("Hi"), .text("Hey")]), .init("gap", .number, [.number(4.2), .number(-0.5)]), .init("faint", .color, [.formula(.tint(.link(gray), .link(half)))])], to: look0))
  let (page, card, near, on, word, gap, faint) = (ti[0], ti[1], ti[2], ti[3], ti[4], ti[5], ti[6]); did(try m.assign(.link(card), to: near, mode: light)); did(try m.assign(.color([0, 0, 1, 1]), to: near, mode: dark)); did(try m.assign(.color([0, 1, 0, 1]), to: faint, mode: dark))
  did(try m.offer([card], in: ["STROKE", "TEXT_FILL"])); did(try m.offer([gap], in: [])); did(try m.hide([on], true)); did(try m.code(word, "WEB", "--word"))
  let files = try m.files(of: look0), text = String(decoding: files[0].data, as: UTF8.self)
  let want = """
  {
    "bg": {
      "page": {
        "$type": "color",
        "$value": {
          "colorSpace": "srgb",
          "components": [
            0.10000000149011612,
            0.20000000298023224,
            1
          ],
          "alpha": 0.800000011920929,
          "hex": "#1A33FF"
        },
        "$description": "Behind \\"all\\"",
        "$extensions": {
          "com.figma.variableId": "VariableID:\(id(page))",
          "com.figma.scopes": [
            "ALL_SCOPES"
          ],
          "com.figma.aliasData": {
            "targetVariableId": "VariableID:\(id(gray))",
            "targetVariableName": "gray/900",
            "targetVariableSetId": "VariableCollectionId:\(id(base))",
            "targetVariableSetName": "Base"
          }
        }
      },
  """
  check("a mode as a file", text.hasPrefix(want), String(text.prefix(1200))); check("named after the modes", files.map(\.name) == ["Light.tokens.json", "Dark-Dim.tokens.json"], "\(files.map(\.name))")
  check("the mode stands at the end", text.hasSuffix("  \"$extensions\": {\n    \"com.figma.modeName\": \"Light\"\n  }\n}"), String(text.suffix(200)))
  func part(_ from: String, _ to: String) -> String { guard let a = text.range(of: from), let b = text.range(of: to, range: a.upperBound..<text.endIndex) else { return "" }; return String(text[a.lowerBound..<b.lowerBound]) }
  check("a link inside the collection", part("\n  \"card\"", "\n  \"on\"").contains("\"$value\": \"{bg.card}\"") && !part("\n  \"card\"", "\n  \"on\"").contains("aliasData")); check("a switch is a number", part("\n  \"on\"", "\n  \"word\"").contains("\"$type\": \"number\",\n    \"$value\": 1") && part("\n  \"on\"", "\n  \"word\"").contains("\"com.figma.type\": \"boolean\""))
  check("hidden only where it is", part("\n  \"on\"", "\n  \"word\"").contains("\"com.figma.hiddenFromPublishing\": true") && text.components(separatedBy: "hiddenFromPublishing").count == 2); check("a text says so", part("\n  \"word\"", "\n  \"gap\"").contains("\"com.figma.type\": \"string\"")); check("names of scopes", part("\n    \"card\"", "\n  \"card\"").contains("\"STROKE_COLOR\"") && part("\n    \"card\"", "\n  \"card\"").contains("\"TEXT_FILL\""), part("\n    \"card\"", "\n  \"card\""))
  check("offered nowhere", part("\n  \"gap\"", "\n  \"faint\"").contains("4.199999809265137") && !part("\n  \"gap\"", "\n  \"faint\"").contains("scopes")); check("only one mode", try m.files(of: look0, only: dark).map(\.name) == ["Dark-Dim.tokens.json"])

  // The same file again changes nothing, the other mode's file changes all
  let same = try m.bring(ModeFile(files[0].name, files[0].data), to: look0, mode: light); check("its own file changes nothing", same.step.isEmpty && same.matched == 7 && same.changed == 0 && same.left == 0 && same.lost == 0, "\(same.matched) \(same.changed) \(same.left) \(same.lost)")
  let day = look(m, look0); try whole("the other mode's file", look0) { let r = try m.bring(ModeFile(files[1].name, files[1].data), to: look0, mode: light); check("seven changed", r.changed == 7 && r.left == 0, "\(r.changed) \(r.left)"); return r.step }
  check("both modes are the same now", look(m, look0).dropFirst().allSatisfy { l in let p = l.split(separator: " ", maxSplits: 2)[2].split(separator: "|"); return p.count == 2 && p[0] == p[1] }, "\(look(m, look0))")
  // The opacity by a number can't be in a file, so it comes back as the color it was.
  try whole("and back", look0) { try m.bring(ModeFile(files[0].name, files[0].data), to: look0, mode: light).step }; check("as before", look(m, look0).dropLast() == day.dropLast() && line(look0, "faint").hasPrefix("faint color #1a33ff52|"), "\(look(m, look0))\n\(day)"); did(try m.assign(.formula(.tint(.link(gray), .link(half))), to: faint, mode: light))
  check("a worked out color stays", try m.bring(ModeFile(files[0].name, files[0].data), to: look0, mode: light).step.isEmpty && line(look0, "faint").contains("@Base:gray/900%@Base:half"))

  // Names and types that match, and nothing else
  try whole("only what matches", look0) { let r = try m.bring(try file("x.json", """
    {"bg":{"$type":"color","card":{"$value":{"colorSpace":"hsl","components":[120,100,50],"alpha":0.5}},"new":{"$value":{"colorSpace":"srgb","components":[0,0,0]}}},"gap":{"$type":"string","$value":"wide"},"word":{"$type":"fontFamily","$value":"Inter"},"on":{"$type":"number","$value":0,"$extensions":{"com.figma.type":"boolean"}},
     "half":{"$type":"dimension","$value":{"value":1,"unit":"rem"}},"list":{"$type":"fontFamily","$value":["Inter","Arial"]},"wide":{"$type":"color","$value":{"colorSpace":"display-p3","components":[1,0,0],"hex":"#ff0000"}}}
    """), to: look0, mode: light); check("what was done", r.matched == 3 && r.changed == 3 && r.left == 5 && r.lost == 0, "\(r.matched) \(r.changed) \(r.left) \(r.lost)"); return r.step }
  check("hue, saturation and lightness", line(look0, "bg/card") == "bg/card color #00ff0080|#000000ff", line(look0, "bg/card")); check("another type stays", line(look0, "gap") == "gap number 4.2|-0.5"); check("nothing new", !look(m, look0).contains { $0.hasPrefix("bg/new") }); check("a font is a text", line(look0, "word") == "word text 'Inter'|'Hey'"); check("a switch", line(look0, "on") == "on bool false|false")
  check("notes and scopes stay", m.details(card)?.scopes == ["STROKE", "TEXT_FILL"] || Set(m.details(card)?.scopes ?? []) == ["STROKE", "TEXT_FILL"])
  refused("whole shadows only") { _ = try file("x.json", "{\"a\":{\"$type\":\"shadow\",\"$value\":{}}}") }; refused("no JSON") { _ = try file("x.json", "{") }; refused("a list") { _ = try file("x.json", "[1]") }; refused("a mode that is gone") { _ = try m.bring(ModeFile("x", files[0].data), to: look0, mode: b0) }

  // Links
  func to(_ more: String, _ value: String = "{\"colorSpace\":\"srgb\",\"components\":[1,1,0]}") throws -> (Step, Int) { let r = try m.bring(try file("x.json", "{\"card\":{\"$type\":\"color\",\"$value\":\(value),\"$extensions\":{\"com.figma.aliasData\":{\(more)}}}}"), to: look0, mode: dark); return (r.step, r.lost) }
  func leads(_ w: String, _ more: String, _ end: String, lost: Int = 0) throws { let r = try to(more); check(w, line(look0, "card").hasSuffix("|" + end) && r.1 == lost, line(look0, "card") + " \(r.1)"); _ = s.revert(r.0, g.archive) }
  try leads("by its id", "\"targetVariableID\":\"VariableID:\(id(gray))\"", "@Base:gray/900"); try leads("by a name in the collection with an id", "\"targetVariableId\":\"VariableID:9999:1\",\"targetVariableName\":\"gray/900\",\"targetVariableSetId\":\"VariableCollectionId:\(id(base))\",\"targetVariableSetName\":\"Other\"", "@Base:gray/900")
  try leads("by both names", "\"targetVariableId\":\"VariableID:9999:1\",\"targetVariableName\":\"gray/900\",\"targetVariableSetId\":\"VariableCollectionId:9999:2\",\"targetVariableSetName\":\"Base\"", "@Base:gray/900"); try leads("a number of another file", "\"targetVariableId\":\"VariableID:\(id(page))\",\"targetVariableName\":\"gray/900\",\"targetVariableSetName\":\"Base\"", "@Base:gray/900")
  try leads("nowhere: its plain value", "\"targetVariableName\":\"gray/900\",\"targetVariableSetName\":\"Missing\"", "#ffff00ff", lost: 1); try leads("of another type", "\"targetVariableId\":\"VariableID:\(id(half))\"", "#ffff00ff", lost: 1); try leads("to itself", "\"targetVariableId\":\"VariableID:\(id(near))\"", "#ffff00ff", lost: 1)
  try whole("a link by name", look0) { let r = try m.bring(try file("x.json", "{\"bg\":{\"page\":{\"$type\":\"color\",\"$value\":\"{card}\"},\"card\":{\"$type\":\"color\",\"$value\":\"{not.here}\"}},\"word\":{\"$type\":\"string\",\"$value\":\"{gone}\"},\"gone\":{\"$type\":\"string\",\"$value\":\"Bye\"}}"), to: look0, mode: dark); check("two lost", r.lost == 2 && r.changed == 2, "\(r.lost) \(r.changed)"); return r.step }
  check("follows", line(look0, "bg/page").hasSuffix("|@Theme:card") && line(look0, "bg/card").hasSuffix("|#000000ff")); check("the value of a token that is no variable", line(look0, "word").hasSuffix("|'Bye'"), line(look0, "word"))
  // page follows card, and now card shall follow page
  try whole("links that change places", look0) { let r = try m.bring(try file("x.json", "{\"bg\":{\"page\":{\"$type\":\"color\",\"$value\":\"{bg.card}\"}},\"card\":{\"$type\":\"color\",\"$value\":\"{bg.page}\"}}"), to: look0, mode: dark); check("none lost", r.lost == 0, "\(r.lost)"); return r.step }; check("both follow", line(look0, "card").hasSuffix("|@Theme:bg/page") && line(look0, "bg/page").hasSuffix("|@Theme:bg/card"), line(look0, "card") + line(look0, "bg/page"))
  do { let r = try m.bring(try file("x.json", "{\"bg\":{\"page\":{\"$type\":\"color\",\"$value\":\"{card}\"},\"card\":{\"$type\":\"color\",\"$value\":\"{bg.page}\"}},\"card\":{\"$type\":\"color\",\"$value\":\"{bg.card}\"}}"), to: look0, mode: dark); check("a circle is broken", r.lost == 1, "\(r.lost)"); _ = s.revert(r.step, g.archive) }

  // Collections made from files
  let example = """
  { "red": { "$type": "color", "$value": { "colorSpace": "srgb", "components": [ 0.8886906504631042, 0.15790081024169922, 0.15790081024169922 ], "alpha": 1, "hex": "#E32828" } }, "danger": { "$type": "color", "$value": "{red}" }, "border-radius-default": { "$type": "number", "$value": 5 }, "button-text": { "$type": "string", "$value": "Click here" },
    "visibility": { "$type": "number", "$value": 0, "$extensions": { "com.figma.type": "boolean" } }, "padding-default": { "$type": "dimension", "$value": { "value": 16, "unit": "px" } }, "heading-font": { "$type": "fontFamily", "$value": "Inter" }, "transition-duration": { "$type": "duration", "$value": { "value": 0.3, "unit": "s" } } }
  """
  let empty = did(try m.addSet("Tokens")), first = try m.make([file("Day.tokens.json", example)], in: empty); did(first.step)
  check("every type", look(m, empty) == ["Tokens Day", "red color #e32828ff", "danger color @Tokens:red", "border-radius-default number 5.0", "button-text text 'Click here'", "visibility bool false", "padding-default number 16.0", "heading-font text 'Inter'", "transition-duration number 0.3"], "\(look(m, empty))"); check("counted", first.made == 8 && first.left == 0 && first.lost == 0); refused("only an empty one takes them") { _ = try m.make([file("Day.tokens.json", example)], in: empty) }
  let a = "{\"a\":{\"b\":{\"$type\":\"number\",\"$value\":1}},\"a/b\":{\"$type\":\"number\",\"$value\":9},\"c\":{\"$type\":\"number\",\"$value\":2},\"d\":{\"$type\":\"number\",\"$value\":3},\"far\":{\"$type\":\"number\",\"$value\":7,\"$extensions\":{\"com.figma.aliasData\":{\"targetVariableName\":\"half\",\"targetVariableSetName\":\"Base\"}}},\"$extensions\":{\"com.figma.modeName\":\"Named\"}}"
  let b = "{\"a\":{\"b\":{\"$type\":\"number\",\"$value\":\"{d}\"}},\"c\":{\"$type\":\"string\",\"$value\":\"two\"},\"d\":{\"$type\":\"number\",\"$value\":30},\"far\":{\"$type\":\"number\",\"$value\":8},\"e\":{\"$type\":\"number\",\"$value\":4}}"
  let two = try m.make([file("one.tokens.json", a), file("Two.json", b)]); did(two.step); check("a mode for each file, and only what is in all of them", look(m, two.set) == ["Collection Named|Two", "a/b number 1.0|@Collection:d", "d number 3.0|30.0", "far number @Base:half|8.0"], "\(look(m, two.set))"); check("what is left out", two.left == 3, "\(two.left)")
  let twice = try m.make([file("one.json", a), file("one.json", a)], name: "Theme"); did(twice.step); check("names that are taken", look(m, twice.set)[0] == "Theme 2 Named|Named 2", look(m, twice.set)[0]); refused("nothing in common") { _ = try m.make([file("a", a), file("b", "{\"z\":{\"$type\":\"number\",\"$value\":1}}")]) }
  let ring = try m.make([file("Ring.json", "{\"a\":{\"$type\":\"number\",\"$value\":\"{b}\"},\"b\":{\"$type\":\"number\",\"$value\":\"{a}\"},\"c\":{\"$type\":\"number\",\"$value\":\"{c}\"},\"d\":{\"$value\":\"{e}\"},\"e\":{\"$type\":\"string\",\"$value\":\"x\"}}")]); did(ring.step); check("a circle in a file", ring.lost == 2 && look(m, ring.set)[1...].contains("d text @\(look(m, ring.set)[0].dropLast(5)):e"), "\(ring.lost) \(look(m, ring.set))")
  let round = try m.make(m.files(of: look0).map { try ModeFile($0.name, $0.data) }, name: "Round"); did(round.step); func bare(_ l: [String]) -> [String] { l.dropFirst().filter { !$0.hasPrefix("faint") }.map { $0.replacingOccurrences(of: "@Round:", with: "@").replacingOccurrences(of: "@Theme:", with: "@") } }
  check("out and in again", bare(look(m, round.set)) == bare(look(m, look0)) && round.lost == 0, "\(look(m, round.set))\n\(look(m, look0))"); let rl = m.groups(items: true).first { $0.id == round.set }?.items ?? []
  func more(_ n: String) -> Modes.Details? { rl.first { $0.name == n }.flatMap { m.details($0.id) } }; check("with what belongs to them", Set(more("bg/card")?.scopes ?? []) == ["STROKE", "TEXT_FILL"] && more("gap")?.scopes == [] && more("on")?.hidden == true && more("word")?.code == ["WEB": "--word"] && more("bg/page")?.note == "Behind \"all\"" && more("bg/page")?.isEverywhere == true)

  // Whole collections in one file, and files of other programs opened as new collections
  let all = try m.tokens(of: [look0]).data; check("a file with all modes knows them", ModeFile.isWhole(all) && !ModeFile.isWhole(files[0].data)); let t2 = String(decoding: all, as: UTF8.self); check("its switches are numbers too", !t2.contains("\"$type\": \"boolean\"") && t2.contains("\"com.figma.type\": \"boolean\""))
  let darkOf = try ModeFile("all.json", all, for: ("Theme", "Dark/Dim")); check("one mode out of it", darkOf.name == "Dark/Dim" && darkOf.count == 7); check("nothing to change", try m.bring(darkOf, to: look0, mode: dark).step.isEmpty); refused("a mode it doesn't have") { _ = try ModeFile("all.json", all, for: ("Theme", "Neon")) }
  let opened = try TokenFile([("Light.tokens.json", files[0].data)]).apply(to: m); did(opened.step); let os = opened.sets[0]; check("a mode opened as a collection", line(os, "on") == "on bool true" || line(os, "on") == "on bool false", line(os, "on")); check("with its link to another collection", line(os, "bg/page") == "bg/page color @Base:gray/900", line(os, "bg/page")); check("the first of two names counts", try { let r = try TokenFile([("x.json", Data(a.utf8))]).apply(to: m); defer { _ = s.revert(r.step, g.archive) }; return line(r.sets[0], "a/b") == "a/b number 1.0" }())

  // A zip with a file for each mode
  try m.bundle(of: look0).write(to: z); let zip = try Archive(z), inside = try m.files(of: look0); check("all modes in one zip", try Set(zip.entries.keys) == Set(inside.map(\.name)) && inside.allSatisfy { try zip.read($0.name) == $0.data }, "\(zip.entries.keys)")

  // Which numbers are offered for the opacity of a color
  let pct = did(try m.add([.init("any", .number), .init("colors", .number), .init("layers", .number), .init("nowhere", .number)], to: base)); did(try m.offer([pct[1]], in: ["COLOR_OPACITY"])); did(try m.offer([pct[2]], in: ["OPACITY"])); did(try m.offer([pct[3]], in: []))
  func offered(_ m: Modes) -> [String] { (m.groups(items: true).first { $0.id == base }?.items ?? []).filter { $0.kind == .number && m.offered($0.id, for: "COLOR_OPACITY") }.map(\.name) }; check("for the opacity of a color", offered(m) == ["half", "size", "any", "colors"], "\(offered(m))")

  // Many at once
  do { let n = 1500, big = "{" + (0..<n).map { "\"v\($0)\":{\"$type\":\"number\",\"$value\":\($0)}" }.joined(separator: ",") + "}", r = try m.make([file("Big.json", big)]); let f2 = try file("Big.json", big.replacingOccurrences(of: "\"$value\":", with: "\"$value\":1")), t = Date(), q = try m.bring(f2, to: r.set, mode: m.modes(of: r.set)[0].id), ms = Date().timeIntervalSince(t) * 1000; print("   \(n) values in", Int(ms), "ms"); check("many values", q.changed == n && ms < 3000, "\(q.changed) \(ms)"); _ = s.revert(q.step, g.archive); _ = s.revert(r.step, g.archive) }

  // Saved, opened again, and all of it taken back
  let sets = [base, look0, empty, two.set, ring.set, round.set, os], before = sets.map { look(m, $0) }; try s.export(from: g.archive, to: v); do { let e = try Engine(v); defer { e.stop() }; check("all of it is in the file", sets.map { look(e.scene.modes, $0) } == before); check("the scopes too", offered(e.scene.modes) == offered(m)); check("written the same from there", try e.scene.modes.files(of: look0).map(\.data) == m.files(of: look0).map(\.data)) }
  for x in steps.reversed() { _ = s.revert(x, g.archive) }; check("everything taken back", !s.doc.hasChanges && start.allSatisfy { s.doc.edits[$0.key] == $0.value } && s.heads.count >= heads, "\(s.doc.edits.filter { !$0.value.isEmpty }.count)")
  print(bad == 0 ? "PASS" : "FAIL", "checks passed: \(ok) failed: \(bad)"); return bad == 0
}
