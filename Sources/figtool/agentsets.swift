import Foundation
import CoreGraphics
import FigCodec

/// Part of agenttest: what agents hear about sets of variables, and one exchanged for another the way they ask for it.
func agentSetTest(_ dir: URL, _ note: (String, Bool) -> Void) throws {
  func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { note(w + (b ? "" : " " + more()), b) }
  func refused(_ w: String, _ part: String, _ f: () throws -> Void) { do { try f(); check(w, false, "was not refused") } catch { check(w, (error as? Refusal)?.message.contains(part) == true, "\(error)") } }
  let u = dir.appendingPathComponent("sets-\(UUID().uuidString).fig"); defer { try? FileManager.default.removeItem(at: u) }; try Blank.write(to: u); let g = try Engine(u), s = g.scene, m = s.modes, p = try s.page(0); s.shown = p; defer { g.stop() }
  let a = try m.addSet("Kit", modes: ["Light", "Dark"]).1, b = try m.addSet("Kit", modes: ["Light", "Dark"]).1, third = try m.addSet("Other", modes: ["Plain"]).1; _ = try m.add([.init("space", .number, [.number(1)])], to: third)
  let ids = try m.add([.init("text/main", .color, [.color([0, 0, 0, 1])]), .init("line", .color, [.color([0.5, 0.5, 0.5, 1])]), .init("space", .number, [.number(8)]), .init("only here", .number, [.number(1)])], to: a).1, (ink, line) = (ids[0], ids[1])
  let other = try m.add([.init("text/main", .color, [.color([1, 1, 1, 1])]), .init("line", .color, [.color([0, 1, 0, 1]), .color([0.5, 0.5, 0.5, 1])]), .init("space", .number, [.number(8)])], to: b).1, c = m.compare(a, b)
  let box = try s.create("FRAME", name: "Box", in: p, frame: CGRect(x: 0, y: 0, width: 200, height: 100)), words = try s.create("ROUNDED_RECTANGLE", name: "Line", in: p, frame: CGRect(x: 0, y: 200, width: 50, height: 5))

  // What agents hear.
  let all = m.groups(items: true, empty: true); refused("two sets of one name", "2 sets are called") { _ = try m.set(called: "kit", all) }; refused("no such set", "There is no set") { _ = try m.set(called: "Nope", all) }; check("by id and by name", try m.set(called: Scene.name(b), all).id == b && m.set(called: "Other", all).id == third)
  check("a variable by its set", try m.variable(called: "Other/space", all).name == "space"); refused("a name in two sets", "Several sets") { _ = try m.variable(called: "line", all) }
  _ = try s.edit(box, .paint(.fills, .follow(0, ink))); _ = try s.edit(words, .paint(.fills, .follow(0, line))); let search = VariableSearch(s), n = search.count(), sets = m.usage(n, all); check("a list of sets", sets.count == 3 && (sets[0]["used_by"] as? [String: Any])?["layers"] as? Int == 2 && sets[0]["unused_variables"] as? Int == 2, "\(sets.first ?? [:])")
  check("only what nothing uses", m.usage(n, in: all.first { $0.id == a }!, unused: true).compactMap { $0["name"] as? String } == ["space", "only here"], "\(m.usage(n, in: all.first { $0.id == a }!, unused: true))"); let at = m.places(search.find([ink])); check("the layer", at.count == 1 && at[0]["id"] as? String == s.id(box) && at[0]["name"] as? String == "Box" && at[0]["page"] as? String == s.id(p), "\(at)")
  let say = m.answer(c, limit: 1); check("a comparison in pieces", say["different"] as? Int == 2 && (say["differences"] as? [Any])?.count == 1 && say["next_cursor"] as? String == "1" && m.answer(c, limit: 5, from: 1)["next_cursor"] == nil && JSONSerialization.isValidJSONObject(say), "\(say)")

  // One set for another, as an agent asks for it.
  let late = try VariableSwap.work(g, a, b); _ = try s.edit(box, .rename("Renamed meanwhile")); refused("something changed meanwhile", "Something else changed") { _ = try s.apply(late) }; check("and is still there", box.p.name == "Renamed meanwhile")
  refused("nothing in common", "Nothing in the other collection") { _ = try VariableSwap.work(g, a, a) }; let before = s.doc.edits, w = try VariableSwap.work(g, a, b), step = try s.apply(w), told = m.answer(w, page: false); check("exchanged", s.doc.edits != before); let after = VariableSearch(s).count(); check("the frame follows the other one", after[other[0]].layers == 1)
  check("everything follows the other one", after.ofSet(a).onPages == 0 && after.ofSet(b).layers == 2, "\(after.ofSet(a)) \(after.ofSet(b))"); check("told", (told["now_follow_the_new_set"] as? [String: Any])?["layers"] as? Int == 2 && told["with_another_value"] as? Int == 2 && told["variables_exchanged"] as? Int == 3 && told["not_in_the_other_set"] as? [String] == ["only here"] && JSONSerialization.isValidJSONObject(told), "\(told)")
  _ = s.revert(step, g.archive); check("one step back", s.doc.edits == before); let one = try VariableSwap.work(g, a, b, page: s.pages[0]); check("on one page", one.uses.layers == 2 && one.left.none && m.answer(one, page: true)["counted"] != nil, "\(m.answer(one, page: true))")
}
