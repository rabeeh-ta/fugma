import Foundation
import CoreGraphics

/// The rules of slots: read from the property, obeyed when layers come in, counted, and never changed by the way. For figtool.
/// They are put in as the schema describes them, as no real file with one was there to compare with.
public enum SlotRuleChecks {
  public static func run(_ dir: URL) throws -> Bool {
    var good = 0, bad = 0; func check(_ w: String, _ b: Bool, _ more: @autoclosure () -> String = "") { if b { good += 1 } else { bad += 1; print("FAIL", w, more()) } }
    let files = (0..<2).map { _ in dir.appendingPathComponent("slotrules-\(UUID().uuidString).fig") }; defer { for f in files { try? FileManager.default.removeItem(at: f) } }
    try Blank.write(to: files[0]); let g = try Engine(files[0]), s = g.scene, page = try s.page(0); s.shown = page; defer { g.stop() }
    func all() -> [Int: Data] { s.doc.edits.filter { !$0.value.isEmpty } }
    func whole(_ w: String, _ f: () throws -> Step) throws { let was = all(), st = try f(), now = all(); check(w + ": changes something", now != was); let back = s.revert(st, g.archive); check(w + ": one undo", all() == was); _ = s.revert(back, g.archive); check(w + ": done again", all() == now) }
    func made(_ f: () throws -> Node) throws -> Node { var n: Node!; _ = try s.recorded { n = try f() }; return n }
    func box(_ n: String, _ p: Node, _ w: CGFloat = 40, _ h: CGFloat = 20) throws -> Node { try made { try s.create("ROUNDED_RECTANGLE", name: n, in: p, frame: CGRect(x: 0, y: 0, width: w, height: h)) } }
    /// A main component with one empty slot that arranges its layers.
    func card(_ name: String, _ lane: Int, _ x: CGFloat) throws -> (main: Node, id: GUID) {
      let f = try made { try s.create("FRAME", name: name, in: page, frame: CGRect(x: x, y: 0, width: 300, height: 200)) }, q = try made { try s.create("FRAME", name: "Area", in: f, frame: CGRect(x: 10, y: 10, width: 280, height: 160)) }
      _ = try s.change([(q, [.flow(.direction(lane)), .flow(.size(0, .fixed)), .flow(.size(1, .fixed))])]); let m = try s.makeComponent([f]).1; return (m, try s.makeProperty(m.children[0], .slot, name: "Content").1) }
    /// Rules, written into the property of a component.
    func rule(_ m: Node, _ id: GUID, _ f: [String: Data], _ prefer: [Data]? = nil) throws {
      _ = try s.recorded { s.note(m.index, s.recorder!); try s.patch(m.index, ["componentPropDefs": encoded(list: try s.items("ComponentPropDef", s.own(m.index)["componentPropDefs"]).map { d in guard try s.read(s.fields("ComponentPropDef", d)["id"]!, { try $0.guid() }) == id else { return d }
        var ch: [String: Data?] = ["slotPropConfig": try s.rewrite("SlotPropConfig", Data([0]), f.mapValues { .some($0) })]; if let prefer { ch["preferredValues"] = try s.rewrite("ComponentPropPreferredValues", Data([0]), ["instanceSwapValues": encoded(list: prefer)]) }; return try s.rewrite("ComponentPropDef", d, ch) })]) } }
    func copy(_ m: Node, _ y: CGFloat) throws -> Node { try s.placeCopy(of: m.index, in: page, at: CGPoint(x: 1000, y: y)).1 }
    /// What the app does with every change: the change, and then the rules of the slot.
    func act(_ f: () throws -> Step) throws -> Step { let st = try f(); try s.fillSlots(st); return st }
    func slot(_ n: Node) -> Node { s.slots(of: n)[0] }

    let down = try card("Down", 2, 0), across = try card("Across", 1, 400), free = try card("Free", 0, 800); check("no rules at first", s.slotRules(down.main.children[0]) == SlotRules() && s.slotSettings(down.main, down.id).preferred == 0)
    try rule(down.main, down.id, ["stretchChildOnInsert": Data([1]), "minChildren": encoded(2), "maxChildren": encoded(3)]); try rule(across.main, across.id, ["stretchChildOnInsert": Data([1]), "displayByDefault": Data([1])]); try rule(free.main, free.id, ["stretchChildOnInsert": Data([1])])
    let r = s.slotSettings(down.main, down.id).rules; check("read from the property", r.fills && !r.showsEmpty && r.least == 2 && r.most == 3 && !r.onlyPreferred, "\(r)"); let a = try copy(down.main, 0), b = try copy(across.main, 400), c = try copy(free.main, 800); check("the same in a copy", s.slotRules(slot(a)) == r && s.slotRules(slot(b)).showsEmpty)

    // Layers that come in fill the slot across its flow.
    let main = s.digest(down.main); let one = try box("One", page); try whole("a layer moved in") { try act { try s.move([one], into: slot(a), at: 0) } }
    check("down: it fills the width", one.p.flow?.alignSelf == 3 && one.p.size?.width == 280 && one.p.size?.height == 20, "\(String(describing: one.p.flow?.alignSelf)) \(one.p.size ?? .zero)"); check("and doesn't grow along the flow", (one.p.flow?.grow ?? 0) == 0)
    let two = try box("Two", page); _ = try act { try s.move([two], into: slot(b), at: 0) }; check("across: it fills the height", two.p.flow?.alignSelf == 3 && two.p.size?.height == 160 && two.p.size?.width == 40, "\(two.p.size ?? .zero)")
    let three = try box("Three", page); _ = try act { try s.move([three], into: slot(c), at: 0) }; check("without auto layout it keeps its size", three.p.size == CGSize(width: 40, height: 20)); check("the component is untouched", s.digest(down.main) == main)
    var badge: Node!; _ = try s.recorded { badge = try s.makeComponent([try s.create("FRAME", name: "Badge", in: page, frame: CGRect(x: 0, y: 900, width: 30, height: 30))]).1 }
    var put: Node!; try whole("an instance put in") { try act { let q = try s.placeCopy(of: badge.index, in: slot(a), at: .zero); put = q.1; return q.0 } }; put = slot(a).children.last!; check("fills too", put.p.size?.width == 280 && put.p.size?.height == 30, "\(put.p.size ?? .zero)")
    _ = try act { try s.change([(put, [.flow(.size(0, .fixed)), .resize(CGSize(width: 50, height: 30))])]) }; _ = try act { try s.reorder([put], up: false, all: true) }; check("one that is there already keeps what it was given", put.p.size?.width == 50, "\(put.p.size ?? .zero)")
    let four = try box("Four", page); _ = try act { try s.move([four], into: down.main.children[0], at: 0) }; check("in the main component as well", four.p.flow?.alignSelf == 3 && four.p.size?.width == 280)
    let five = try box("Five", page); _ = try s.change([(across.main.children[0], [.flow(.size(1, .hug))])]); let hug = try copy(across.main, 1500); _ = try act { try s.move([five], into: slot(hug), at: 0) }; check("a slot as high as its layers has nothing to fill", five.p.size?.height == 20 && slot(hug).hugs(1), "\(five.p.size ?? .zero)")

    // Limits.
    func said(_ n: Node) -> String { s.slotReports(n).map { "\($0.name) \($0.count): " + $0.limits.map { "\($0.kind) \($0.met)" }.joined(separator: ", ") }.joined(separator: " | ") }
    check("two of them are enough", said(a) == "Content 2: least(2) true, most(3) true", said(a)); check("the same for the slot itself", said(slot(a)) == said(a)); check("no limits, no report", s.slotReports(b).isEmpty && s.slotReports(c).isEmpty && s.slotReports(one).isEmpty)
    let six = try box("Six", page), ok = try act { try s.move([six], into: slot(a), at: 0) }; check("three are fine", s.slotTrouble(ok).isEmpty && said(a).hasSuffix("least(2) true, most(3) true")); let seven = try box("Seven", page), over = try act { try s.move([seven], into: slot(a), at: 0) }
    check("a fourth goes in and is told about", said(a) == "Content 4: least(2) true, most(3) false" && s.slotTrouble(over).first?.limits.map(\.met) == [true, false], said(a)); let tint = try act { try s.change([(seven, [.opacity(0.5)])]) }; check("a change that isn't about it stays quiet", s.slotTrouble(tint).isEmpty)
    let gone = try act { try s.delete([one, six, seven]) }; check("too few are told about too", s.slotTrouble(gone).first?.limits.map(\.met) == [false, true], said(a))
    // Preferred ones.
    let id = "0123456789abcdef0123456789abcdef01234567"; _ = try s.recorded { s.note(badge.index, s.recorder!); try s.patch(badge.index, ["componentKey": encoded(text: id)]) }
    try rule(free.main, free.id, ["allowPreferredValuesOnly": Data([1])], [try s.rewrite("InstanceSwapPreferredValue", Data([0]), ["type": s.enumeration("InstanceSwapPreferredValueType", "COMPONENT"), "key": encoded(text: id)])]); let d = try copy(free.main, 2000)
    check("an empty slot is fine", said(d) == "Content 0: preferred true", said(d)); _ = try s.placeCopy(of: badge.index, in: slot(d), at: .zero); check("a preferred one is fine", said(d) == "Content 1: preferred true", said(d)); let other = try box("Other", page); _ = try s.move([other], into: slot(d), at: 0)
    check("another layer isn't", said(d) == "Content 2: preferred false" && s.slotReports(d)[0].strangers.map(\.index) == [other.index], said(d)); check("where to look for them", s.slotSource(slot(d)).map { s.preferred($0.part, $0.def) } == [badge.index]); check("how many there are", s.slotSettings(free.main, free.id).preferred == 1)

    // What is written about it, and a new name, leave the rules alone.
    func config(_ m: Node) throws -> [Data?] { try s.items("ComponentPropDef", s.own(m.index)["componentPropDefs"]).map { try s.fields("ComponentPropDef", $0)["slotPropConfig"] } }
    let was = try config(down.main); try whole("words about it") { try s.describeProperty(down.main, down.id, "Rows of the card") }; check("read again", s.slotSettings(down.main, down.id).note == "Rows of the card"); check("the same words change nothing", try s.describeProperty(down.main, down.id, "Rows of the card").isEmpty)
    _ = try s.renameProperty(down.main, down.id, to: "Rows"); check("the rules stay", try config(down.main) == was); check("the new name", said(a).hasPrefix("Rows 1")); try whole("no words") { try s.describeProperty(down.main, down.id, "") }; check("gone", s.slotSettings(down.main, down.id).note == "")

    // Where slots are.
    let e = try copy(across.main, 2400), l = s.slotBoxes(around: slot(e)); check("around the slot of a copy", l.count == 1 && l[0].size == slot(e).p.size && l[0].toPage == slot(e).toPage, "\(l)"); check("from the copy, and from the component", s.slotBoxes(around: e) == l && s.slotBoxes(around: across.main).count == 1); check("none around another layer", s.slotBoxes(around: three.parent === page ? three : page).isEmpty)
    let ids = s.slotsAlwaysShown {}; check("one is always shown", ids.contains(across.id) && ids.count == 1, "\(ids.count)"); let seen = s.emptySlots(on: s.pages[0], ids) {}; check("its empty slots", seen.count == 2 && seen.contains(l[0]), "\(seen.count)"); _ = try s.placeCopy(of: badge.index, in: slot(e), at: .zero); check("a filled one isn't empty", s.emptySlots(on: s.pages[0], ids) {}.count == 1)

    // Preferred instances of a property that swaps an instance, and of a slot: named by the key that a library gives a component. A name that this file can't resolve stays.
    do { let host = try made { try s.create("FRAME", name: "Host", in: page, frame: CGRect(x: 2000, y: 0, width: 100, height: 60)) }, icon = try s.placeCopy(of: badge.index, in: host, at: CGPoint(x: 30, y: 30)).1; let hm = try s.makeComponent([host]).1; _ = icon; let swap = try s.makeProperty(hm.children[0], .component, name: "Icon").1
      let far = Scene.Preferred(key: "fedcba9876543210fedcba9876543210fedcba98", isSet: true, part: nil); check("none to begin with", s.preferredParts(hm, swap).isEmpty); check("only one with a key can be named", s.asPreferred(other.index) == nil && s.asPreferred(badge.index)?.part == badge.index && s.asPreferred(badge.index)?.isSet == false)
      let one = s.asPreferred(badge.index)!, was = s.doc.edits, st = try s.setPreferred(hm, swap, [one, far]); check("both are named", s.preferredParts(hm, swap) == [one, far], "\(s.preferredParts(hm, swap))"); check("and the one here comes first when swapping", s.preferred(hm.index, swap) == [badge.index])
      let back = s.revert(st, g.archive); check("one undo", s.preferredParts(hm, swap).isEmpty && s.doc.edits == was); _ = s.revert(back, g.archive); check("the same again is no step", try s.setPreferred(hm, swap, [one, far, one]).isEmpty)
      let raw = try s.items("InstanceSwapPreferredValue", s.fields("ComponentPropPreferredValues", s.items("ComponentPropDef", s.own(hm.index)["componentPropDefs"]).map { try s.fields("ComponentPropDef", $0) }.first { $0["preferredValues"] != nil }!["preferredValues"]!)["instanceSwapValues"]).map { try s.fields("InstanceSwapPreferredValue", $0) }
      check("written as Figma does", raw.map { Set($0.keys) } == [["type", "key"], ["type", "key"]] && raw[0]["type"] == Data([0]) && raw[1]["type"] == Data([1]), "\(raw.map(\.keys))"); _ = try s.setPreferred(hm, swap, [far]); check("one taken off, the unknown one stays", s.preferredParts(hm, swap) == [far] && s.preferred(hm.index, swap).isEmpty)
      let had = s.preferredParts(down.main, down.id); _ = try s.setPreferred(down.main, down.id, had + [far]); check("a slot too, with its rules as they were", s.preferredParts(down.main, down.id) == had + [far] && s.slotSettings(down.main, down.id).rules == r); _ = try s.setPreferred(down.main, down.id, had) }

    if let k = ProcessInfo.processInfo.environment["TERN_KEEP"], k.hasSuffix(".fig") { try s.export(from: g.archive, to: URL(fileURLWithPath: k), changes: s.doc.changes) }     // to look at in the app
    try s.export(from: g.archive, to: files[1]); let o = try Engine(files[1]); defer { o.stop() }; let p2 = try o.scene.page(0), a2 = p2.children.first { $0.index != a.index && o.scene.guid(of: $0.index) == s.guid(of: a.index) } ?? p2.children.first { o.scene.guid(of: $0.index) == s.guid(of: a.index) }!
    check("saved and opened", o.scene.slotReports(a2).first?.limits == s.slotReports(a).first?.limits && o.scene.slotReports(a2).first?.limits.isEmpty == false)
    print("slot rules: \(good) passed, \(bad) failed"); return bad == 0
  }
}
