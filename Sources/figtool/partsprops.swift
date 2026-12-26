import Foundation
import CoreGraphics
import FigCodec

/// figtool folder partsprops [words]: properties, variants, slots of other components, pushing, deleting and restoring, and what is copied with them.
func partsProps(_ dir: URL, _ only: [String]) throws -> Bool {
  let b = try PartsBench("partsprops", dir), k = b.k, s = b.s, p = b.p; func wanted(_ w: String) -> Bool { only.allSatisfy { w.contains($0) } }
  func color(_ n: Node) -> [CGFloat] { (n.p.fills?.first?.color ?? []).prefix(3).map { ($0 * 100).rounded() / 100 } }
  func copy(_ i: Int, _ x: CGFloat, _ y: CGFloat, in q: Node? = nil) throws -> Node { try s.placeCopy(of: i, in: q ?? p, at: CGPoint(x: x, y: y)).1 }
  func icon(_ name: String, _ y: Int, _ c: [CGFloat]) throws -> Node { let f = try k.make("FRAME", name, (0, y, 20, 20)), r = try k.make("ELLIPSE", "Ring", (2, 2, 16, 16), in: f); _ = try s.change([(r, [.fill(c)])]); return try s.makeComponent([f]).1 }
  let sun = try icon("Sun", 0, [1, 0, 0]), moon = try icon("Moon", 40, [0, 0, 1])
  // One button, then a set of four
  let f = try k.make("FRAME", "Button", (0, 100, 160, 40)), label = try k.words("Go", "Label", in: f); let pic = try s.placeCopy(of: sun.index, in: f, at: CGPoint(x: 120, y: 20)).1; _ = try s.change([(pic, [.rename("Icon")])]); _ = try s.change([(f, [.flow(.direction(1)), .fill([0.8, 0.8, 0.8])])])
  let one = try s.makeComponent([f]).1; _ = try s.makeProperty(label, .text, name: "Words"); _ = try s.makeProperty(pic, .visible, name: "Icon"); _ = try s.makeProperty(pic, .component, name: "Which")
  let two = try s.addVariant(one).1, set = one.parent!; _ = try s.renameVariant(set, "Button"); _ = try s.renameAxis(set, "Property 1", to: "Size"); _ = try s.setValue(one, "Size", "Small"); _ = try s.setValue(two, "Size", "Large"); _ = try s.addAxis(set, "State"); _ = try s.setValue(one, "State", "Off"); _ = try s.setValue(two, "State", "Off")
  let three = try s.addVariant(one).1, four = try s.addVariant(two).1; _ = try s.setValue(three, "State", "On"); _ = try s.setValue(three, "Size", "Small"); _ = try s.setValue(four, "State", "On"); _ = try s.setValue(four, "Size", "Large"); _ = try s.change([(two, [.fill([0.4, 0.4, 0.4])])])
  k.check("the names", [one, two, three, four].map { $0.p.name ?? "" } == ["Size=Small, State=Off", "Size=Large, State=Off", "Size=Small, State=On", "Size=Large, State=On"], "\([one, two, three, four].map { $0.p.name ?? "" })")
  // A set gives its properties ids of its own.
  func def(_ n: String) -> GUID { s.mainProperties(set).first { $0.name == n }?.id ?? 0 }; let (words, shown, which) = (def("Words"), def("Icon"), def("Which"))
  let panel = try k.make("FRAME", "Panel", (0, 900, 300, 200)); _ = try copy(one.index, 100, 1000, in: panel); let panelMain = try s.makeComponent([panel]).1
  let a = try copy(one.index, 700, 100), c = try copy(two.index, 700, 300), o = try copy(panelMain.index, 700, 600), big = try s.scale([try copy(one.index, 1000, 100)], by: 2, about: .zero).1[0]
  func id(_ n: Node, _ name: String) -> GUID { s.properties(n).first { $0.name == name }?.id ?? 0 }; func value(_ n: Node, _ name: String) -> Scene.Value? { s.properties(n).first { $0.name == name }?.value }
  b.settle(); k.check("made here: written as in real files", b.known.isEmpty, "\n    " + b.known.map { "\($0.key): \($0.value.joined(separator: "; "))" }.sorted().prefix(12).joined(separator: "\n    "))
  func did(_ w: String, _ f: () throws -> Step, _ then: (() -> [(String, Bool, String)])? = nil) throws {
    guard wanted(w) else { return }; let n = b.refused.count; try b.one(w, keep: true, f); guard b.refused.count == n else { print("  refused", b.refused.last!); return }
    let l = j(); k.check(w + ": the sets hold together", l.isEmpty, "\n    " + l.prefix(5).joined(separator: "\n    ")); if let then { for (q, y, more) in then() { k.check("\(w): \(q)", y, more) } }; _ = s.revert(b.last!, b.g.archive); _ = b.tell() }
  func j() -> [String] { b.j.sets() }; k.check("made here: the sets hold together", j().isEmpty, "\n    " + j().prefix(8).joined(separator: "\n    "))
  func inner() -> Node { b.kid(o, "Button") }

  // Properties of the set
  try did("a property more: yes or no", { try s.addProperty(set, "Extra", .bool(true)).0 }) { [("on instances", value(a, "Extra") == .bool(true) && value(inner(), "Extra") == .bool(true), "\(s.properties(a).map(\.name))")] }
  try did("a property more: words", { try s.addProperty(set, "Extra", .text("Hello")).0 }); try did("a property more: swap", { try s.addProperty(set, "Extra", .component(moon.index)).0 }); try did("a property more: slot", { try s.addProperty(set, "Extra", nil, slot: true).0 })
  try did("a property renamed", { try s.renameProperty(set, words, to: "Title") }) { [("on instances", value(a, "Title") == .text("Go"), "\(s.properties(a).map(\.name))")] }
  try did("a property gone", { try s.deleteProperty(set, words) }) { [("on instances", value(a, "Words") == nil, ""), ("the words stay", b.kid(a, "Label").p.text == "Go", "")] }
  try did("another standard: words", { try s.setStandard(set, words, .text("Start")) }) { [("shown in instances", b.kid(a, "Label").p.text == "Start" && b.kid(inner(), "Label").p.text == "Start" && b.kid(four, "Label").p.text == "Start", "\(b.kid(a, "Label").p.text ?? "")")] }
  try did("another standard: hidden", { try s.setStandard(set, shown, .bool(false)) }) { [("shown in instances", b.kid(a, "Icon").p.visible == false && b.kid(big, "Icon").p.visible == false, "")] }
  try did("another standard: icon", { try s.setStandard(set, which, .component(moon.index)) }) { [("shown in instances", s.component(of: b.kid(a, "Icon")) == moon.index && color(b.kid(a, "Icon", "Ring")) == [0, 0, 1], "")] }
  try did("order of properties", { try s.moveProperty(set, words, by: 1) }); try did("a layer let go of a property", { try s.connect(b.kid(one, "Label"), .text, nil) })
  b.lags = true; try did("the words changed in one variant", { try k.say("Begin", b.kid(one, "Label")) }) { [("in all of them", b.kid(two, "Label").p.text == "Begin" && value(a, "Words") == .text("Begin"), "\(b.kid(two, "Label").p.text ?? "") \(String(describing: value(a, "Words")))")] }
  b.lags = false
  // On instances
  for (where_, n) in [("an instance", { a }), ("one in an instance", inner), ("a scaled one", { big })] as [(String, () -> Node)] {
    try did("\(where_): words", { try s.setProperty(n(), id(n(), "Words"), .text("Something longer")) }) { [("shown", b.kid(n(), "Label").p.text == "Something longer", b.kid(n(), "Label").p.text ?? "")] }
    try did("\(where_): icon hidden", { try s.setProperty(n(), id(n(), "Icon"), .bool(false)) }) { [("hidden", b.kid(n(), "Icon").p.visible == false, "")] }
    try did("\(where_): another icon", { try s.setProperty(n(), id(n(), "Which"), .component(moon.index)) }) { [("shown", color(b.kid(n(), "Icon", "Ring")) == [0, 0, 1], "")] }
    try did("\(where_): another icon by hand", { try s.swap(b.kid(n(), "Icon"), to: moon.index) }) { [("the property says so", value(n(), "Which") == .component(moon.index), "")] }
    try did("\(where_): large", { try s.swap(n(), to: s.variant(n(), "Size", "Large")!) }) { [("shown", s.variantAxes(n()).map(\.now) == ["Large", "Off"] && color(n()) == [0.4, 0.4, 0.4], "\(s.variantAxes(n()).map(\.now)) \(color(n()))")] }
    try did("\(where_): words, icon, color, then large", { try s.recorded { _ = try s.setProperty(n(), id(n(), "Words"), .text("Mine")); _ = try s.setProperty(n(), id(n(), "Which"), .component(moon.index)); _ = try s.change([(b.kid(n(), "Icon", "Ring"), [.fill([0, 1, 0])]), (n(), [.fill([0, 1, 1])])]); _ = try s.swap(n(), to: s.variant(n(), "Size", "Large")!) } }) {
      [("words and icon stay", b.kid(n(), "Label").p.text == "Mine" && s.component(of: b.kid(n(), "Icon")) == moon.index, ""), ("the icon's color stays", color(b.kid(n(), "Icon", "Ring")) == [0, 1, 0], "\(color(b.kid(n(), "Icon", "Ring")))"), ("a color they didn't share goes", color(n()) == [0.4, 0.4, 0.4], "\(color(n()))")] }
    try did("\(where_): color, then on", { try s.recorded { _ = try s.change([(n(), [.fill([0, 1, 1])])]); _ = try s.swap(n(), to: s.variant(n(), "State", "On")!) } }) { [("a color they shared stays", color(n()) == [0, 1, 1], "\(color(n()))")] }
    try did("\(where_): reset after all that", { try s.recorded { _ = try s.setProperty(n(), id(n(), "Words"), .text("Mine")); _ = try s.setProperty(n(), id(n(), "Icon"), .bool(false)); _ = try s.setProperty(n(), id(n(), "Which"), .component(moon.index)); _ = try s.change([(n(), [.radius(9), .opacity(0.5)])]); _ = try s.reset(n(), s.differences(n())) } }) { [("nothing is left", s.differences(n()).isEmpty && b.kid(n(), "Label").p.text == "Go" && color(b.kid(n(), "Icon", "Ring")) == [1, 0, 0] && b.kid(n(), "Icon").p.visible != false, "\(s.differences(n()).map(\.what)) \(b.kid(n(), "Label").p.text ?? "")")] }
  }
  // In the variant that is on, the icon has another color by a change of the variant itself.
  _ = try s.change([(b.kid(three, "Icon", "Ring"), [.fill([1, 1, 0])])]); b.settle()
  try did("an icon's color, then on", { try s.recorded { _ = try s.change([(b.kid(a, "Icon", "Ring"), [.fill([0, 1, 0]), .opacity(0.5)])]); _ = try s.swap(a, to: s.variant(a, "State", "On")!) } }) { [("the color of the variant", color(b.kid(a, "Icon", "Ring")) == [1, 1, 0], "\(color(b.kid(a, "Icon", "Ring")))"), ("what they shared stays", b.kid(a, "Icon", "Ring").p.opacity == 0.5, "")] }
  // Variants
  try did("a variant more", { try s.addVariant(two).0 }); try did("a value renamed", { try s.renameValue(set, "Size", "Small", to: "Tiny") }) { [("on instances", s.variantAxes(a).first?.now == "Tiny", "\(s.variantAxes(a).map(\.now))")] }
  try did("a property of variants renamed", { try s.renameAxis(set, "Size", to: "Scale") }) { [("on instances", s.variantAxes(a).first?.name == "Scale", "")] }; try did("one property of variants more", { try s.addAxis(set, "Tone") }); try did("order of values", { try s.moveValue(set, "Size", "Small", by: 1) }); try did("order of variant properties", { try s.moveAxis(set, "Size", by: 1) })
  try did("the set renamed", { try s.rename([(set, "Action")]) }) { [("instances are called the same", a.p.name == "Action" && c.p.name == "Action" && b.kid(o, "Action").p.name == "Action", "\(a.p.name ?? "") \(c.p.name ?? "")")] }
  try did("a variant gone", { try s.delete([one]) }) { [("its instance stays", b.kid(a, "Label").p.text == "Go" && s.canRestore(a), "")] }; try did("a variant gone and back", { try s.recorded { _ = try s.delete([one]); _ = try s.restore(mainOf: a) } }); try did("the set gone", { try s.delete([set]) }) { [("instances stay", b.kid(a, "Label").p.text == "Go" && b.kid(inner(), "Label").p.text == "Go", "")] }
  try did("the set gone and back", { try s.recorded { _ = try s.delete([set]); _ = try s.restore(mainOf: a) } }); try did("a variant out of its set", { try s.move([four], into: p, at: 0) }); try did("the icon's component gone", { try s.delete([sun]) }) { [("still shown", color(b.kid(a, "Icon", "Ring")) == [1, 0, 0], "")] }
  // The variables behind the new component's look count, but for what the instance has of its own
  do { let m = s.modes, set = try m.addSet("Sizes", modes: ["One", "Two"]).1, v = try m.add([.init("a", .number, [.number(5), .number(6)]), .init("b", .number, [.number(7), .number(8)])], to: set).1
    func tile(_ name: String, _ x: Int, _ g: GUID) throws -> Node { let f = try k.make("FRAME", name, (x, 2000, 100, 60)); let q = try k.make("ROUNDED_RECTANGLE", "Dot", (5, 5, 20, 20), in: f); _ = try s.change([(f, [.flow(.direction(1))])]); _ = try s.bind([f], Bound.gap, to: g); _ = try s.bind([f], Bound.radius, to: g); _ = try s.bind([q], Bound.radius, to: g); _ = try s.bind([q], Bound.opacity, to: g); return try s.makeComponent([f]).1 }
    let x = try tile("X", 0, v[0]), y = try tile("Y", 200, v[1]), n = try copy(x.index, 600, 2000); b.settle(); func all(_ q: Node) -> String { s.bindings(q).sorted { $0.key < $1.key }.map { "\($0.key)\($0.value == v[0] ? "a" : "b")" }.joined(separator: " ") }
    try did("another component with other variables", { try s.recorded { _ = try s.change([(n, [.flow(.gap(30))])]); _ = try s.bind([n], Bound.opacity, to: v[0]); _ = try s.change([(b.kid(n, "Dot"), [.radius(3)])]); _ = try s.bind([b.kid(n, "Dot")], Bound.strokeWidth, to: v[0]); _ = try s.swap(n, to: y.index) } }) {
      [("its own gap and link stay, the rest is the new one's", all(n) == "14b 15b 16b 17b 31a" && n.p.gap == 30, "\(all(n)) \(n.p.gap ?? 0)"), ("in it too", all(b.kid(n, "Dot")) == "4a 31b" && b.kid(n, "Dot").p.radii?.first == 3, "\(all(b.kid(n, "Dot"))) \(b.kid(n, "Dot").p.radii ?? [])")] } }
  // What an instance has beside the look of its component
  _ = try s.recorded { _ = try s.keep(exports: [ExportSpec()], on: [a]); _ = try s.changePlay(a, .start("Begin")) }; func beside(_ n: Node) -> String { "\(s.exports(n).count) \(s.flows(0).filter { $0.screen == n.index }.map { $0.name })" }; b.settle(); let had = beside(a)
  k.check("beside its look: there", had == "1 [\"Begin\"]", had); try did("beside its look: reset", { try s.recorded { _ = try s.change([(a, [.radius(9)])]); _ = try s.reset(a, s.differences(a)) } }) { [("stays", beside(a) == had, beside(a))] }; try did("beside its look: exchanged", { try s.swap(a, to: moon.index) }) { [("stays", beside(a) == had, beside(a))] }
  try did("beside its look: detached", { try s.detach([a]).0 }) { let n = p.children.first { $0.p.name == "Button" && $0.p.type == "FRAME" && !s.isVariantSet($0) }!; return [("stays", beside(n) == had, beside(n))] }
  // To the main component, and away from it
  b.lags = true; try did("pushed: color, words, icon", { try s.recorded { _ = try s.change([(a, [.fill([0, 1, 1]), .radius(9), .flow(.gap(20))]), (b.kid(a, "Icon"), [.opacity(0.5)])]); _ = try s.setProperty(a, id(a, "Words"), .text("Mine")); _ = try s.push(a) } }) { [("the component has them", color(one) == [0, 1, 1] && one.p.gap == 20 && one.p.radii?.first == 9 && b.kid(one, "Label").p.text == "Mine" && b.kid(one, "Icon").p.opacity == 0.5, ""), ("others follow", color(inner()) == [0, 1, 1], ""), ("nothing is left", s.differences(a).isEmpty, "\(s.differences(a).map { "\($0.layer)/\($0.what)" })")] }
  b.lags = false
  /// Everything in a layer as it looks, whatever kind of layer it is.
  func look(_ n: Node) -> String { let f = n.pageFrame, r = { (v: CGFloat) in (v * 10).rounded() / 10 }; return "\(r(f.minX)),\(r(f.minY)) \(r(f.width))x\(r(f.height)) \(color(n)) \(n.p.text ?? "") \(n.p.radii?.map(r) ?? []) \(r(n.p.gap ?? 0)) \(r(n.p.opacity ?? 1)) \(n.p.visible != false)\n" + n.children.map(look).joined() }
  func apart(_ w: String, _ n: @escaping () -> Node, _ f: () throws -> Step) throws {
    try did(w, { var was = ""; return try s.recorded { _ = try f(); was = look(n().outer ?? n()); let r = try s.detach([n()]).1; k.check(w + ": one frame", r.count == 1 && r[0].p.type == "FRAME", "\(r.map { $0.p.type ?? "" })"); var t = r[0]; while let q = t.parent, q !== p { t = q }; k.check(w + ": it looks the same", look(t) == was, "\n" + PartsKit.apart(look(t), was)) } }) }
  func change(_ n: @escaping () -> Node) -> () throws -> Step { { try s.recorded { _ = try s.setProperty(n(), id(n(), "Words"), .text("Mine")); _ = try s.setProperty(n(), id(n(), "Which"), .component(moon.index)); _ = try s.change([(b.kid(n(), "Icon", "Ring"), [.fill([0, 1, 0])]), (n(), [.fill([0, 1, 1]), .flow(.gap(30))])]) } } }
  try apart("detached with changes", { a }, change { a }); try apart("one in an instance detached", inner, change(inner)); try apart("one in one in an instance detached", { b.kid(inner(), "Icon") }, change(inner)); try apart("the scaled one detached with changes", { big }, change { big }); try apart("one in the scaled one detached", { b.kid(big, "Icon") }, change { big })
  try did("detached", { try s.recorded { _ = try s.setProperty(a, id(a, "Words"), .text("Mine")); _ = try s.setProperty(a, id(a, "Which"), .component(moon.index)); _ = try s.detach([a]) } }); try did("detached with one in it", { try s.recorded { _ = try s.setProperty(inner(), id(inner(), "Words"), .text("Mine")); _ = try s.swap(inner(), to: s.variant(inner(), "Size", "Large")!); _ = try s.detach([o]) } })
  try did("the scaled one detached", { try s.detach([big]).0 }); try did("exposed", { try s.expose(b.kid(panelMain, "Button"), true) }); try did("described", { try s.describe(set, note: "For actions", link: "https://example.org") })
  try did("all instances of one component exchanged", { try s.replaceUses(of: sun.index, with: moon.index).step }) { [("shown", color(b.kid(a, "Icon", "Ring")) == [0, 0, 1], "\(color(b.kid(a, "Icon", "Ring")))")] }
  _ = c; return k.end()
}
